"""
test_fixes.py
Verification suite for targeted fixes (RBAC, unauthenticated prediction, batches/incoming, and audit validation).
"""
import uuid
from datetime import date, timedelta
from fastapi.testclient import TestClient
from main import app
from app.config import settings
from app.core.security import create_access_token
from app.db.schema_migrations import ensure_group4_schema
from app.db.session import SessionLocal, engine
from app.models.models import (
    ProductBatch,
    Product,
    InventorySnapshot,
    WasteLog,
    DismissedRecommendation,
    ReplenishmentOrder,
    OrderItem,
    User,
    Store,
    MasterProduct,
    ChatParticipant,
    ChatThread,
    ChatMessage,
)

ensure_group4_schema(engine)
client = TestClient(app)

def test_rbac_denies():
    # Manager gets 403 on /inventory/audit
    mgr_token = create_access_token(data={"sub": "manager@zerowaste.com", "role": "manager", "role_id": "manager", "branch_id": 1, "store_id": 1})
    res_audit = client.post(
        "/api/v1/inventory/audit",
        json={"store_id": 1, "entries": [{"product_id": 1, "on_hand_qty": 20, "spoiled_qty": 0}]},
        headers={"Authorization": f"Bearer {mgr_token}"}
    )
    assert res_audit.status_code == 403, f"Expected 403 for manager on /inventory/audit, got {res_audit.status_code}"

    # Manager gets 403 on /batches/incoming
    future_date = (date.today() + timedelta(days=10)).isoformat()
    res_incoming = client.post(
        "/api/v1/batches/incoming",
        json={"product_id": 1, "batch_id": "B-TEST-MGR-FORBIDDEN", "quantity": 10, "expiration_date": future_date},
        headers={"Authorization": f"Bearer {mgr_token}"}
    )
    assert res_incoming.status_code == 403, f"Expected 403 for manager on /batches/incoming, got {res_incoming.status_code}"

    # Manager GET inventory and batches of own branch -> 200
    res_own_inv = client.get("/api/v1/stores/1/inventory", headers={"Authorization": f"Bearer {mgr_token}"})
    assert res_own_inv.status_code == 200, f"Expected 200 for manager on own store inventory, got {res_own_inv.status_code}"
    res_own_batches = client.get("/api/v1/products/1/batches", headers={"Authorization": f"Bearer {mgr_token}"})
    assert res_own_batches.status_code == 200, f"Expected 200 for manager on own store product batches, got {res_own_batches.status_code}"

    # Manager GET inventory and batches of another branch -> 403
    res_other_inv = client.get("/api/v1/stores/2/inventory", headers={"Authorization": f"Bearer {mgr_token}"})
    assert res_other_inv.status_code == 403, f"Expected 403 for manager accessing other store inventory, got {res_other_inv.status_code}"
    res_other_batches = client.get("/api/v1/products/27/batches", headers={"Authorization": f"Bearer {mgr_token}"})
    assert res_other_batches.status_code == 403, f"Expected 403 for manager accessing other store product batches, got {res_other_batches.status_code}"

    # Clerk gets 403 on /replenishment/approve
    clerk_token = create_access_token(data={"sub": "clerk@zerowaste.com", "role": "clerk", "role_id": "clerk", "branch_id": 1, "store_id": 1})
    res_approve = client.post(
        "/api/v1/replenishment/approve",
        json={"store_id": 1, "items": [{"product_id": 1, "final_qty": 10}]},
        headers={"Authorization": f"Bearer {clerk_token}"}
    )
    assert res_approve.status_code == 403, f"Expected 403 for clerk on /replenishment/approve, got {res_approve.status_code}"

    # Auditor gets 403 on /batches/incoming and all /replenishment mutation endpoints
    auditor_token = create_access_token(data={"sub": "auditor@zerowaste.com", "role": "auditor", "role_id": "auditor", "branch_id": 1, "store_id": 1})
    aud_headers = {"Authorization": f"Bearer {auditor_token}"}
    res_aud_incoming = client.post(
        "/api/v1/batches/incoming",
        json={"product_id": 1, "batch_id": "B-TEST-AUD-FORBIDDEN", "quantity": 10, "expiration_date": future_date},
        headers=aud_headers
    )
    assert res_aud_incoming.status_code == 403, f"Expected 403 for auditor on /batches/incoming, got {res_aud_incoming.status_code}"
    res_aud_approve = client.post(
        "/api/v1/replenishment/approve",
        json={"store_id": 1, "items": [{"product_id": 1, "final_qty": 10}]},
        headers=aud_headers
    )
    assert res_aud_approve.status_code == 403, f"Expected 403 for auditor on /replenishment/approve, got {res_aud_approve.status_code}"
    res_aud_dismiss = client.post(
        "/api/v1/replenishment/dismiss",
        json={"store_id": 1, "product_id": 1},
        headers=aud_headers
    )
    assert res_aud_dismiss.status_code == 403, f"Expected 403 for auditor on /replenishment/dismiss, got {res_aud_dismiss.status_code}"
    res_aud_custom = client.post(
        "/api/v1/replenishment/custom-order",
        json={"store_id": 1, "product_id": 1, "quantity": 5},
        headers=aud_headers
    )
    assert res_aud_custom.status_code == 403, f"Expected 403 for auditor on /replenishment/custom-order, got {res_aud_custom.status_code}"
    print("[PASS] RBAC denies verified: manager blocked from audit/incoming; clerk blocked from approve; auditor strictly blocked from incoming batches and reorders")

def test_prediction_auth():
    # /predict/demand without a token returns 401
    res_no_tok = client.post(
        "/api/v1/predict/demand",
        json={"store_id": 1, "product_id": 1, "lead_time": 0}
    )
    assert res_no_tok.status_code == 401, f"Expected 401 for /predict/demand without token, got {res_no_tok.status_code}"
    print("[PASS] /predict/demand without a token returns 401")

def test_batches_incoming_validation_and_duplicate():
    clerk_token = create_access_token(data={"sub": "clerk@zerowaste.com", "role": "clerk", "role_id": "clerk", "branch_id": 1, "store_id": 1})
    headers = {"Authorization": f"Bearer {clerk_token}"}
    future_date = (date.today() + timedelta(days=10)).isoformat()
    past_date = (date.today() - timedelta(days=10)).isoformat()

    # 1. Quantity 0 -> 422 or 400
    res_zero = client.post(
        "/api/v1/batches/incoming",
        json={"product_id": 1, "batch_id": "B-TEST-VALID-0", "quantity": 0, "expiration_date": future_date},
        headers=headers
    )
    assert res_zero.status_code in (400, 422), f"Expected 400/422 for qty 0, got {res_zero.status_code}"

    # 2. Past expiration -> 400
    res_past = client.post(
        "/api/v1/batches/incoming",
        json={"product_id": 1, "batch_id": "B-TEST-PAST", "quantity": 10, "expiration_date": past_date},
        headers=headers
    )
    assert res_past.status_code == 400, f"Expected 400 for past expiration, got {res_past.status_code}"

    # 3. Duplicate batch_id -> 409
    unique_bid = f"B-TEST-{uuid.uuid4().hex[:8]}"
    try:
        res_first = client.post(
            "/api/v1/batches/incoming",
            json={"product_id": 1, "batch_id": unique_bid, "quantity": 10, "expiration_date": future_date},
            headers=headers
        )
        assert res_first.status_code == 201, f"Initial batch insert failed: {res_first.status_code} {res_first.text}"

        res_dup = client.post(
            "/api/v1/batches/incoming",
            json={"product_id": 1, "batch_id": unique_bid, "quantity": 10, "expiration_date": future_date},
            headers=headers
        )
        assert res_dup.status_code == 409, f"Expected 409 on duplicate batch_id, got {res_dup.status_code}"
        assert "already exists" in res_dup.json()["detail"].lower()
    finally:
        # Clean up test batch unconditionally
        db = SessionLocal()
        try:
            db.query(ProductBatch).filter(ProductBatch.id.like("B-TEST-%")).delete(synchronize_session=False)
            db.commit()
        finally:
            db.close()

    print("[PASS] /batches/incoming: quantity 0 -> 422/400, past expiration -> 400, duplicate batch_id -> 409")

def test_audit_negative_on_hand_qty():
    auditor_token = create_access_token(data={"sub": "auditor@zerowaste.com", "role": "auditor", "role_id": "auditor", "branch_id": 1, "store_id": 1})
    headers = {"Authorization": f"Bearer {auditor_token}"}

    # Audit with negative on_hand_qty -> 422
    res_neg = client.post(
        "/api/v1/inventory/audit",
        json={"store_id": 1, "entries": [{"product_id": 1, "on_hand_qty": -5, "spoiled_qty": 0}]},
        headers=headers
    )
    assert res_neg.status_code == 422, f"Expected 422 for negative on_hand_qty, got {res_neg.status_code}"
    print("[PASS] audit with negative on_hand_qty -> 422")

def test_strict_branch_isolation_and_seeded_accounts():
    # 1. Verify /stores returns only the assigned branch for clerk/auditor/manager, and all for admin
    for email, expected_store in [
        ("clerk1@zerowaste.com", 1),
        ("auditor2@zerowaste.com", 2),
        ("manager2@zerowaste.com", 2),
        ("clerk3@zerowaste.com", 3),
    ]:
        login_res = client.post("/api/v1/auth/login", json={"email": email, "password": "password123"})
        assert login_res.status_code == 200, f"Login failed for {email}: {login_res.text}"
        data = login_res.json()
        assert data["user"]["store_id"] == expected_store
        assert data["user"]["assigned_stores"] == [expected_store]
        h = {"Authorization": f"Bearer {data['token']}"}

        stores_res = client.get("/api/v1/stores", headers=h)
        assert stores_res.status_code == 200
        stores_list = stores_res.json()
        assert len(stores_list) == 1 and stores_list[0]["id"] == expected_store, (
            f"Expected {email} to receive only store {expected_store}, got {stores_list}"
        )

        # Accessing another branch inventory must fail with 403
        forbidden_store = 2 if expected_store != 2 else 1
        inv_res = client.get(f"/api/v1/stores/{forbidden_store}/inventory", headers=h)
        assert inv_res.status_code == 403, f"Expected 403 for {email} accessing store {forbidden_store}"

        # Messaging threads with another branch query parameter must fail with 403
        msg_res = client.get(f"/api/v1/messages/threads?store_id={forbidden_store}", headers=h)
        assert msg_res.status_code == 403, f"Expected 403 for {email} messages store {forbidden_store}"

    # 2. Verify clerk cannot submit incoming batch for another store's product (403)
    clerk1_token = create_access_token(data={"sub": "clerk1@zerowaste.com", "role": "clerk", "role_id": "clerk", "branch_id": 1, "store_id": 1})
    future_date = (date.today() + timedelta(days=10)).isoformat()
    db = SessionLocal()
    try:
        store2_product = db.query(Product).filter(Product.store_id == 2).first()
        assert store2_product is not None
        store2_prod_id = store2_product.id
    finally:
        db.close()

    res_cross_batch = client.post(
        "/api/v1/batches/incoming",
        json={"product_id": store2_prod_id, "batch_id": "B-CROSS-STORE-403", "quantity": 5, "expiration_date": future_date},
        headers={"Authorization": f"Bearer {clerk1_token}"}
    )
    assert res_cross_batch.status_code == 403, f"Expected 403 for clerk1 on store 2 product, got {res_cross_batch.status_code}"

    # 3. Verify unassigned non-admin user gets 403 on messaging & inventory
    unassigned_token = create_access_token(data={"sub": "unassigned@zerowaste.com", "role": "clerk", "role_id": "clerk"})
    assert client.get("/api/v1/messages/threads", headers={"Authorization": f"Bearer {unassigned_token}"}).status_code == 403
    assert client.get("/api/v1/stores", headers={"Authorization": f"Bearer {unassigned_token}"}).json() == []

    print("[PASS] strict branch isolation (/stores, /messages, /batches/incoming, seeded accounts) verified!")

def test_group2_replenishment_dismiss_and_custom_order():
    mgr1_res = client.post("/api/v1/auth/login", json={"email": "manager1@zerowaste.com", "password": "password123"})
    assert mgr1_res.status_code == 200
    mgr1_headers = {"Authorization": f"Bearer {mgr1_res.json()['token']}"}

    clerk1_res = client.post("/api/v1/auth/login", json={"email": "clerk1@zerowaste.com", "password": "password123"})
    clerk1_headers = {"Authorization": f"Bearer {clerk1_res.json()['token']}"}

    db = SessionLocal()
    try:
        # 1. Dismiss product 1 recommendation on store 1 -> disappears from GET /recommendations on refresh
        inv_res = client.get("/api/v1/stores/1/inventory", headers=mgr1_headers)
        assert inv_res.status_code == 200
        inv_by_id = {p["id"]: p["current_stock"] for p in inv_res.json()["items"]}

        recs_before = client.get("/api/v1/replenishment/recommendations?store_id=1", headers=mgr1_headers)
        assert recs_before.status_code == 200
        rec_items = recs_before.json()["items"]
        for r in rec_items:
            expected_stock = inv_by_id[r["product_id"]]
            assert r["current_stock"] == expected_stock, f"Stock mismatch for {r['product_name']}"
            assert r["recommended_qty"] == max(0, r["predicted_demand"] - expected_stock), (
                f"Order formula mismatch for {r['product_name']}: got {r['recommended_qty']}, expected {max(0, r['predicted_demand'] - expected_stock)}"
            )

        recs_active = client.get(
            "/api/v1/replenishment/recommendations?store_id=1&active_only=true",
            headers=mgr1_headers,
        )
        assert recs_active.status_code == 200
        active_items = recs_active.json()["items"]
        assert all(item["recommended_qty"] > 0 for item in active_items)
        assert len(active_items) <= len(rec_items)

        alerts_res = client.get("/api/v1/alerts?store_id=1", headers=mgr1_headers)
        assert alerts_res.status_code == 200
        for a in alerts_res.json()["items"]:
            assert a["current_stock"] == inv_by_id[a["product_id"]], f"Alerts vs Inventory stock mismatch for {a['product_name']}"

        before_ids = [item["product_id"] for item in rec_items]
        assert 1 in before_ids

        dismiss_res = client.post(
            "/api/v1/replenishment/dismiss",
            json={"store_id": 1, "product_id": 1},
            headers=mgr1_headers
        )
        assert dismiss_res.status_code == 200, dismiss_res.text

        # Refresh: product 1 must NOT reappear
        recs_after = client.get("/api/v1/replenishment/recommendations?store_id=1", headers=mgr1_headers)
        assert recs_after.status_code == 200
        after_ids = [item["product_id"] for item in recs_after.json()["items"]]
        assert 1 not in after_ids, "Dismissed recommendation reappeared on refresh!"

        # Security: clerk gets 403 on dismiss; manager1 gets 403 on store 2 dismiss
        assert client.post("/api/v1/replenishment/dismiss", json={"store_id": 1, "product_id": 2}, headers=clerk1_headers).status_code == 403
        assert client.post("/api/v1/replenishment/dismiss", json={"store_id": 2, "product_id": 16}, headers=mgr1_headers).status_code == 403

        # 2. Custom on-demand order -> 201 and appears in GET /replenishment/orders
        custom_res = client.post(
            "/api/v1/replenishment/custom-order",
            json={"store_id": 1, "product_id": 2, "quantity": 12, "notes": "Weekend promo"},
            headers=mgr1_headers
        )
        assert custom_res.status_code == 201, custom_res.text
        created_order = custom_res.json()
        assert created_order["is_manual"] is True
        assert created_order["quantity"] == 12

        orders_res = client.get("/api/v1/replenishment/orders?store_id=1", headers=mgr1_headers)
        assert orders_res.status_code == 200
        orders_items = orders_res.json()["items"]
        assert any(o["order_id"] == created_order["order_id"] and o["quantity"] == 12 for o in orders_items)

        # Security: clerk gets 403 on custom-order; manager1 gets 403 on store 2 custom-order & orders
        assert client.post("/api/v1/replenishment/custom-order", json={"store_id": 1, "product_id": 2, "quantity": 5}, headers=clerk1_headers).status_code == 403
        assert client.post("/api/v1/replenishment/custom-order", json={"store_id": 2, "product_id": 16, "quantity": 5}, headers=mgr1_headers).status_code == 403
        assert client.get("/api/v1/replenishment/orders?store_id=2", headers=mgr1_headers).status_code == 403
    finally:
        # Cleanup test artifacts cleanly
        db.query(DismissedRecommendation).filter(DismissedRecommendation.store_id == 1, DismissedRecommendation.product_id == 1).delete(synchronize_session=False)
        test_orders = db.query(ReplenishmentOrder).filter(ReplenishmentOrder.store_id == 1).join(OrderItem).filter(OrderItem.xai_reason.like("Manual On-Demand Order%")).all()
        for o in test_orders:
            db.query(OrderItem).filter(OrderItem.order_id == o.id).delete(synchronize_session=False)
            db.delete(o)
        db.commit()
        db.close()

    print("[PASS] Group 2 /replenishment/dismiss, /custom-order, and /orders verified!")


def test_group3_messaging_and_rbac():
    admin_res = client.post("/api/v1/auth/login", json={"email": "admin@zerowaste.com", "password": "admin123"})
    mgr1_res = client.post("/api/v1/auth/login", json={"email": "manager1@zerowaste.com", "password": "password123"})
    mgr2_res = client.post("/api/v1/auth/login", json={"email": "manager2@zerowaste.com", "password": "password123"})
    clk1_res = client.post("/api/v1/auth/login", json={"email": "clerk1@zerowaste.com", "password": "password123"})
    aud1_res = client.post("/api/v1/auth/login", json={"email": "auditor1@zerowaste.com", "password": "password123"})

    for r in (admin_res, mgr1_res, mgr2_res, clk1_res, aud1_res):
        assert r.status_code == 200, r.text

    admin_tok = admin_res.json()["token"]
    mgr1_tok = mgr1_res.json()["token"]
    clk1_tok = clk1_res.json()["token"]
    aud1_tok = aud1_res.json()["token"]

    admin_h = {"Authorization": f"Bearer {admin_tok}"}
    mgr1_h = {"Authorization": f"Bearer {mgr1_tok}"}
    mgr2_h = {"Authorization": f"Bearer {mgr2_res.json()['token']}"}
    clk1_h = {"Authorization": f"Bearer {clk1_tok}"}
    aud1_h = {"Authorization": f"Bearer {aud1_tok}"}

    created_msg_ids = []
    try:
        # 1. Legacy 1-to-1 contacts & direct thread creation endpoints are removed
        assert client.get("/api/v1/messages/contacts", headers=mgr1_h).status_code in (404, 405, 422)
        assert client.post("/api/v1/messages/threads", json={"recipient_user_id": 1}, headers=mgr1_h).status_code in (404, 405)

        # 2. Multi-tier group & Manager-Admin private channel visibility & zero duplicates
        mgr1_threads = client.get("/api/v1/messages/threads", headers=mgr1_h)
        assert mgr1_threads.status_code == 200
        mgr1_data = mgr1_threads.json()
        mgr1_keys = [t["group_key"] for t in mgr1_data]
        assert len(mgr1_keys) == len(set(mgr1_keys)) == 4
        assert set(mgr1_keys) == {
            "branch_1_master",
            "branch_1_admin_manager",
            "branch_1_clerks",
            "branch_1_auditors",
        }

        clk1_data = client.get("/api/v1/messages/threads", headers=clk1_h).json()
        assert {t["group_key"] for t in clk1_data} == {"branch_1_master", "branch_1_clerks"}

        aud1_data = client.get("/api/v1/messages/threads", headers=aud1_h).json()
        assert {t["group_key"] for t in aud1_data} == {"branch_1_master", "branch_1_auditors"}

        admin_data = client.get("/api/v1/messages/threads", headers=admin_h).json()
        assert {t["group_tier"] for t in admin_data}.issubset({"MASTER", "ADMIN_MANAGER"})
        assert {
            "branch_1_master",
            "branch_1_admin_manager",
            "branch_2_master",
            "branch_3_master",
        }.issubset({t["group_key"] for t in admin_data})

        t1_master = next(t for t in mgr1_data if t["group_key"] == "branch_1_master")["id"]
        t1_admin_mgr = next(t for t in mgr1_data if t["group_key"] == "branch_1_admin_manager")["id"]
        t1_clerks = next(t for t in mgr1_data if t["group_key"] == "branch_1_clerks")["id"]
        t1_auditors = next(t for t in mgr1_data if t["group_key"] == "branch_1_auditors")["id"]
        t2_master = next(t for t in admin_data if t["group_key"] == "branch_2_master")["id"]

        # 3. Strict cross-tier, private channel, and cross-branch 403 enforcement
        assert client.get(f"/api/v1/messages/{t1_auditors}", headers=clk1_h).status_code == 403
        assert client.post(f"/api/v1/messages/{t1_auditors}/send", json={"body": "Forbidden"}, headers=clk1_h).status_code == 403
        assert client.get(f"/api/v1/messages/{t1_clerks}", headers=aud1_h).status_code == 403
        assert client.get(f"/api/v1/messages/{t1_admin_mgr}", headers=clk1_h).status_code == 403
        assert client.get(f"/api/v1/messages/{t1_admin_mgr}", headers=aud1_h).status_code == 403
        assert client.get(f"/api/v1/messages/{t1_clerks}", headers=admin_h).status_code == 403
        assert client.get(f"/api/v1/messages/{t1_auditors}", headers=admin_h).status_code == 403
        assert client.get(f"/api/v1/messages/{t2_master}", headers=mgr1_h).status_code == 403

        # 3b. Direct Manager <-> Admin private chat communication
        priv_res = client.post(
            f"/api/v1/messages/{t1_admin_mgr}/send",
            json={"body": "Private oversight note from Store #1 Manager."},
            headers=mgr1_h,
        )
        assert priv_res.status_code == 201, priv_res.text
        created_msg_ids.append(priv_res.json()["id"])
        adm_priv = client.get(f"/api/v1/messages/{t1_admin_mgr}", headers=admin_h)
        assert adm_priv.status_code == 200
        assert any(m["body"] == "Private oversight note from Store #1 Manager." for m in adm_priv.json())

        # 4. Two-way messaging within Clerks Group, Auditors Group & Master Group
        clk_msg = client.post(
            f"/api/v1/messages/{t1_clerks}/send",
            json={"body": "Dock A milk batch received at 3C."},
            headers=clk1_h,
        )
        assert clk_msg.status_code == 201
        created_msg_ids.append(clk_msg.json()["id"])

        aud_msg = client.post(
            f"/api/v1/messages/{t1_auditors}/send",
            json={"body": "Bakery closing count verified."},
            headers=aud1_h,
        )
        assert aud_msg.status_code == 201
        created_msg_ids.append(aud_msg.json()["id"])

        mgr_msgs = client.get(f"/api/v1/messages/{t1_clerks}", headers=mgr1_h)
        assert mgr_msgs.status_code == 200
        assert any(m["body"] == "Dock A milk batch received at 3C." for m in mgr_msgs.json())
        assert client.post(f"/api/v1/messages/{t1_clerks}/read", headers=mgr1_h).status_code == 200

        # 5. Admin circular broadcast to all Master Groups & non-admin 403 protection
        assert client.post(
            "/api/v1/messages/circular",
            json={"body": "Unauthorized circular"},
            headers=mgr1_h,
        ).status_code == 403

        broadcast_res = client.post(
            "/api/v1/messages/circular",
            json={"body": "Circular TEST: Audit bakery trays before 5 PM."},
            headers=admin_h,
        )
        assert broadcast_res.status_code == 201, broadcast_res.text
        created_items = broadcast_res.json()
        assert len(created_items) >= 3
        for item in created_items:
            assert item["is_circular"] is True
            created_msg_ids.append(item["id"])

        # Manager cannot spoof is_circular=True, but can reply normally in Master Group
        assert client.post(
            f"/api/v1/messages/{t1_master}/send",
            json={"body": "Spoofed circular", "is_circular": True},
            headers=mgr1_h,
        ).status_code == 403

        reply_res = client.post(
            f"/api/v1/messages/{t1_master}/send",
            json={"body": "Branch #1 acknowledged circular.", "is_circular": False},
            headers=mgr1_h,
        )
        assert reply_res.status_code == 201
        created_msg_ids.append(reply_res.json()["id"])

        # 6. WebSocket honors JWT & tier isolation
        with client.websocket_connect(f"/api/v1/messages/ws/{t1_clerks}?token={clk1_tok}"):
            pass
    finally:
        if created_msg_ids:
            db = SessionLocal()
            try:
                db.query(ChatMessage).filter(ChatMessage.id.in_(created_msg_ids)).delete(synchronize_session=False)
                db.commit()
            finally:
                db.close()

    print("[PASS] Phase 1 / Group 3 multi-tier branch groups, circulars, WebSocket auth, and RBAC verified!")


def test_group4_admin_control_hub():
    admin_res = client.post("/api/v1/auth/login", json={"email": "admin@zerowaste.com", "password": "admin123"})
    mgr1_res = client.post("/api/v1/auth/login", json={"email": "manager1@zerowaste.com", "password": "password123"})
    assert admin_res.status_code == 200 and mgr1_res.status_code == 200
    admin_h = {"Authorization": f"Bearer {admin_res.json()['token']}"}
    mgr1_h = {"Authorization": f"Bearer {mgr1_res.json()['token']}"}

    # 1. Non-admin gets 403 on all Group 4 admin endpoints
    assert client.get("/api/v1/admin/master-catalog", headers=mgr1_h).status_code == 403
    assert client.get("/api/v1/admin/branches/1/staff", headers=mgr1_h).status_code == 403
    assert client.get("/api/v1/admin/branches/1/catalog", headers=mgr1_h).status_code == 403
    assert client.post("/api/v1/admin/branches", json={"name": "X", "location": "Y"}, headers=mgr1_h).status_code == 403

    created_store_id = None
    created_emails = []
    created_master_id = None
    created_branch_prod_id = None

    try:
        # 2. Create Branch -> auto-seeds 3 default accounts & active master catalog SKUs
        expected_master_count = len(
            client.get("/api/v1/admin/master-catalog", headers=admin_h).json()
        )
        assert expected_master_count >= 15
        branch_res = client.post(
            "/api/v1/admin/branches",
            json={"name": "Test Valley Market", "location": "99 Test Lane", "seed_default_catalog": True},
            headers=admin_h,
        )
        assert branch_res.status_code == 201, branch_res.text
        branch = branch_res.json()
        created_store_id = branch["id"]
        assert branch["staff_count"] == 3
        assert branch["product_count"] == expected_master_count
        creds = branch["generated_accounts"]
        assert {c["role"] for c in creds} == {"manager", "auditor", "clerk"}
        created_emails = [c["email"] for c in creds]

        # Auto-seeded Manager logs in and immediately accesses branch inventory & all 3 branch groups
        new_mgr_cred = next(c for c in creds if c["role"] == "manager")
        new_mgr_login = client.post(
            "/api/v1/auth/login",
            json={"email": new_mgr_cred["email"], "password": new_mgr_cred["default_password"]},
        )
        assert new_mgr_login.status_code == 200, new_mgr_login.text
        new_mgr_h = {"Authorization": f"Bearer {new_mgr_login.json()['token']}"}
        assert client.get(f"/api/v1/stores/{created_store_id}/inventory", headers=new_mgr_h).status_code == 200
        new_mgr_keys = {t["group_key"] for t in client.get("/api/v1/messages/threads", headers=new_mgr_h).json()}
        assert new_mgr_keys == {
            f"branch_{created_store_id}_master",
            f"branch_{created_store_id}_admin_manager",
            f"branch_{created_store_id}_clerks",
            f"branch_{created_store_id}_auditors",
        }

        # 3. Staff Management: inspect & reassign generated clerk to Store 1 as auditor
        staff_res = client.get(f"/api/v1/admin/branches/{created_store_id}/staff", headers=admin_h)
        assert staff_res.status_code == 200 and len(staff_res.json()) == 3
        clerk_row = next(u for u in staff_res.json() if u["role"] == "clerk")
        patch_res = client.patch(
            f"/api/v1/admin/users/{clerk_row['id']}",
            json={"role": "auditor", "store_id": 1},
            headers=admin_h,
        )
        assert patch_res.status_code == 200
        assert patch_res.json()["role"] == "auditor"
        assert patch_res.json()["store_id"] == 1

        # 4. Global Master Catalog + Branch Assortment Customization
        master_res = client.post(
            "/api/v1/admin/master-catalog",
            json={
                "sku": "PRD-G4TST-99",
                "name": "Organic Dragon Fruit",
                "category": "produce",
                "unit_cost": 2.1,
                "unit_price": 4.99,
                "shelf_life_days": 5,
                "safety_stock": 8,
            },
            headers=admin_h,
        )
        assert master_res.status_code == 201, master_res.text
        created_master_id = master_res.json()["id"]

        # Assign new global SKU to Store #1 -> check -> remove from Store #1
        assign_res = client.post(
            "/api/v1/admin/branches/1/catalog",
            json={"master_product_id": created_master_id},
            headers=admin_h,
        )
        assert assign_res.status_code == 201, assign_res.text
        created_branch_prod_id = assign_res.json()["product_id"]

        overview = client.get("/api/v1/admin/branches/1/catalog", headers=admin_h).json()
        assert any(i["product_id"] == created_branch_prod_id for i in overview["assigned_items"])

        del_res = client.delete(
            f"/api/v1/admin/branches/1/catalog/{created_branch_prod_id}",
            headers=admin_h,
        )
        assert del_res.status_code == 200
        created_branch_prod_id = None
    finally:
        db = SessionLocal()
        try:
            if created_branch_prod_id is not None:
                db.query(Product).filter(Product.id == created_branch_prod_id).delete(synchronize_session=False)
            if created_master_id is not None:
                db.query(MasterProduct).filter(MasterProduct.id == created_master_id).delete(synchronize_session=False)
            if created_emails:
                uids = [u.id for u in db.query(User).filter(User.email.in_(created_emails)).all()]
                if uids:
                    db.query(ChatParticipant).filter(ChatParticipant.user_id.in_(uids)).delete(synchronize_session=False)
                    db.query(User).filter(User.id.in_(uids)).delete(synchronize_session=False)
            if created_store_id is not None:
                tids = [t.id for t in db.query(ChatThread).filter(ChatThread.store_id == created_store_id).all()]
                if tids:
                    db.query(ChatMessage).filter(ChatMessage.thread_id.in_(tids)).delete(synchronize_session=False)
                    db.query(ChatParticipant).filter(ChatParticipant.thread_id.in_(tids)).delete(synchronize_session=False)
                    db.query(ChatThread).filter(ChatThread.id.in_(tids)).delete(synchronize_session=False)
                store_uids = [u.id for u in db.query(User).filter(User.store_id == created_store_id).all()]
                if store_uids:
                    db.query(ChatParticipant).filter(ChatParticipant.user_id.in_(store_uids)).delete(synchronize_session=False)
                    db.query(User).filter(User.id.in_(store_uids)).delete(synchronize_session=False)
                pids = [p.id for p in db.query(Product).filter(Product.store_id == created_store_id).all()]
                if pids:
                    db.query(ProductBatch).filter(ProductBatch.product_id.in_(pids)).delete(synchronize_session=False)
                    db.query(Product).filter(Product.id.in_(pids)).delete(synchronize_session=False)
                db.query(Store).filter(Store.id == created_store_id).delete(synchronize_session=False)
            db.commit()
        finally:
            db.close()

    print("[PASS] Group 4 Admin Hub, auto-seeding, staff reassignment, and Master Catalog verified!")


def test_phase2_audit_fefo_deduction():
    auditor_res = client.post("/api/v1/auth/login", json={"email": "auditor1@zerowaste.com", "password": "password123"})
    assert auditor_res.status_code == 200, auditor_res.text
    aud_h = {"Authorization": f"Bearer {auditor_res.json()['token']}"}

    db = SessionLocal()
    temp_prod_id = None
    try:
        prod = Product(
            store_id=1,
            category_id=1,
            sku=f"TST-FEFO-{uuid.uuid4().hex[:6].upper()}",
            name="FEFO Test Berries",
            unit_cost=2.0,
            unit_price=4.5,
            shelf_life_days=5,
            safety_stock=5,
            is_perishable=True,
            is_active=True,
        )
        db.add(prod)
        db.flush()
        temp_prod_id = prod.id

        today = date.today()
        b_early = ProductBatch(
            id=f"B-FEFO-EARLY-{uuid.uuid4().hex[:6]}",
            product_id=temp_prod_id,
            received_date=today - timedelta(days=3),
            expiration_date=today + timedelta(days=1),
            initial_quantity=5,
            remaining_quantity=5,
            current_discount_pct=0.0,
        )
        b_late = ProductBatch(
            id=f"B-FEFO-LATE-{uuid.uuid4().hex[:6]}",
            product_id=temp_prod_id,
            received_date=today - timedelta(days=1),
            expiration_date=today + timedelta(days=4),
            initial_quantity=16,
            remaining_quantity=16,
            current_discount_pct=0.0,
        )
        db.add_all([b_early, b_late])
        db.commit()
        early_id, late_id = b_early.id, b_late.id
    finally:
        db.close()

    try:
        # 1. Explicit adjustment: total 21 -> on_hand=18, spoiled=3 => deduct 3 from earliest batch (5 -> 2)
        res1 = client.post(
            "/api/v1/inventory/audit",
            json={
                "store_id": 1,
                "entries": [{"product_id": temp_prod_id, "on_hand_qty": 18, "spoiled_qty": 3}],
            },
            headers=aud_h,
        )
        assert res1.status_code == 200, res1.text

        batches1 = client.get(f"/api/v1/products/{temp_prod_id}/batches", headers=aud_h).json()
        by_id1 = {b["id"]: b["remaining_qty"] for b in batches1}
        assert by_id1[early_id] == 2, f"Expected early batch=2, got {by_id1}"
        assert by_id1[late_id] == 16, f"Expected late batch=16, got {by_id1}"
        inv1 = next(i for i in client.get("/api/v1/stores/1/inventory", headers=aud_h).json()["items"] if i["id"] == temp_prod_id)
        assert inv1["current_stock"] == 18

        # 2. Unchanged on_hand (18) + spoiled=4 => auto-adjust to 14, deduct 4 in FEFO (early 2->0, late 16->14)
        res2 = client.post(
            "/api/v1/inventory/audit",
            json={
                "store_id": 1,
                "entries": [{"product_id": temp_prod_id, "on_hand_qty": 18, "spoiled_qty": 4}],
            },
            headers=aud_h,
        )
        assert res2.status_code == 200, res2.text

        batches2 = client.get(f"/api/v1/products/{temp_prod_id}/batches", headers=aud_h).json()
        by_id2 = {b["id"]: b["remaining_qty"] for b in batches2}
        assert by_id2[early_id] == 0, f"Expected early batch=0, got {by_id2}"
        assert by_id2[late_id] == 14, f"Expected late batch=14, got {by_id2}"
        inv2 = next(i for i in client.get("/api/v1/stores/1/inventory", headers=aud_h).json()["items"] if i["id"] == temp_prod_id)
        assert inv2["current_stock"] == 14

        # 3. Audit down to 0 => batches all 0 and inventory reports 0 (not safety_stock fallback)
        res3 = client.post(
            "/api/v1/inventory/audit",
            json={
                "store_id": 1,
                "entries": [{"product_id": temp_prod_id, "on_hand_qty": 0, "spoiled_qty": 14}],
            },
            headers=aud_h,
        )
        assert res3.status_code == 200, res3.text
        inv3 = next(i for i in client.get("/api/v1/stores/1/inventory", headers=aud_h).json()["items"] if i["id"] == temp_prod_id)
        assert inv3["current_stock"] == 0
    finally:
        if temp_prod_id is not None:
            db = SessionLocal()
            try:
                db.query(WasteLog).filter(WasteLog.product_id == temp_prod_id).delete(synchronize_session=False)
                db.query(InventorySnapshot).filter(InventorySnapshot.product_id == temp_prod_id).delete(synchronize_session=False)
                db.query(ProductBatch).filter(ProductBatch.product_id == temp_prod_id).delete(synchronize_session=False)
                db.query(Product).filter(Product.id == temp_prod_id).delete(synchronize_session=False)
                db.commit()
            finally:
                db.close()

    print("[PASS] Phase 2 Closing Audit FEFO batch deduction & auto-spoilage reconciliation verified!")


def test_phase3_markdown_clerk_notification():
    mgr_login = client.post(
        "/api/v1/auth/login",
        json={"email": "manager1@zerowaste.com", "password": "password123"},
    ).json()
    mgr_h = {"Authorization": f"Bearer {mgr_login['token']}"}

    clk_login = client.post(
        "/api/v1/auth/login",
        json={"email": "clerk1@zerowaste.com", "password": "password123"},
    ).json()
    clk_h = {"Authorization": f"Bearer {clk_login['token']}"}

    aud_login = client.post(
        "/api/v1/auth/login",
        json={"email": "auditor1@zerowaste.com", "password": "password123"},
    ).json()
    aud_h = {"Authorization": f"Bearer {aud_login['token']}"}

    db = SessionLocal()
    temp_batch_id = f"B-MD-{uuid.uuid4().hex[:6].upper()}"
    created_msg_id = None
    try:
        prod1 = db.query(Product).filter(Product.store_id == 1, Product.is_active.is_(True)).first()
        assert prod1 is not None
        prod1_id = prod1.id
        prod1_name = prod1.name
        db.add(
            ProductBatch(
                id=temp_batch_id,
                product_id=prod1_id,
                received_date=settings.get_effective_today() - timedelta(days=2),
                expiration_date=settings.get_effective_today() + timedelta(days=1),
                initial_quantity=12,
                remaining_quantity=12,
                current_discount_pct=0.0,
            )
        )
        db.commit()
    finally:
        db.close()

    try:
        res = client.post(
            "/api/v1/inventory/markdown",
            json={
                "alert_id": f"ALT-1-{temp_batch_id}",
                "discount_pct": 0.40,
                "action": "accept",
            },
            headers=mgr_h,
        )
        assert res.status_code == 200, res.text
        assert res.json()["status"] == "success"

        # Verify automated task landed in Branch 1 Clerks Group (and NOT Auditors Group)
        clk_threads = client.get("/api/v1/messages/threads", headers=clk_h).json()
        clerks_thread = next(t for t in clk_threads if t["group_key"] == "branch_1_clerks")
        msgs = client.get(f"/api/v1/messages/{clerks_thread['id']}", headers=clk_h).json()
        task_msgs = [
            m for m in msgs
            if temp_batch_id in m["body"] and "Re-price" in m["body"] and "40% markdown" in m["body"]
        ]
        assert len(task_msgs) >= 1, f"Expected clerk task notification in branch_1_clerks, got: {[m['body'] for m in msgs[-3:]]}"
        assert prod1_name in task_msgs[-1]["body"]
        created_msg_id = task_msgs[-1]["id"]

        aud_threads = client.get("/api/v1/messages/threads", headers=aud_h).json()
        aud_thread = next(t for t in aud_threads if t["group_key"] == "branch_1_auditors")
        aud_msgs = client.get(f"/api/v1/messages/{aud_thread['id']}", headers=aud_h).json()
        assert not any(temp_batch_id in m["body"] for m in aud_msgs), "Auditor group must not receive Clerk markdown tasks"
    finally:
        db = SessionLocal()
        try:
            if created_msg_id is not None:
                db.query(ChatMessage).filter(ChatMessage.id == created_msg_id).delete(synchronize_session=False)
            db.query(ProductBatch).filter(ProductBatch.id == temp_batch_id).delete(synchronize_session=False)
            db.commit()
        finally:
            db.close()

    print("[PASS] Phase 3 Markdown acceptance -> automated Clerk Group task notification verified!")


def test_phase4_branch_dashboard_isolation():
    adm_login = client.post(
        "/api/v1/auth/login",
        json={"email": "admin@zerowaste.com", "password": "admin123"},
    ).json()
    adm_h = {"Authorization": f"Bearer {adm_login['token']}"}

    d1_before = client.get("/api/v1/analytics/waste-metrics?store_id=1", headers=adm_h).json()
    d2_before = client.get("/api/v1/analytics/waste-metrics?store_id=2", headers=adm_h).json()
    d3_before = client.get("/api/v1/analytics/waste-metrics?store_id=3", headers=adm_h).json()

    s1 = client.get("/api/v1/analytics/sales-series?store_id=1", headers=adm_h).json()
    s2 = client.get("/api/v1/analytics/sales-series?store_id=2", headers=adm_h).json()
    s3 = client.get("/api/v1/analytics/sales-series?store_id=3", headers=adm_h).json()
    assert len(s1) > 0 and len(s2) > 0 and len(s3) > 0
    sales_totals = {
        round(sum(p["actual"] for p in s), 2)
        for s in (s1, s2, s3)
    }
    assert len(sales_totals) >= 2, f"Expected store-scoped sales series, got totals {sales_totals}"

    cw1 = client.get("/api/v1/analytics/category-waste?store_id=1", headers=adm_h).json()
    cw2 = client.get("/api/v1/analytics/category-waste?store_id=2", headers=adm_h).json()
    cw3 = client.get("/api/v1/analytics/category-waste?store_id=3", headers=adm_h).json()
    waste_sigs = {tuple((c["category"], c["units"]) for c in cw) for cw in (cw1, cw2, cw3)}
    assert len(waste_sigs) >= 2, f"Expected store-scoped category waste, got {waste_sigs}"

    # Mutate ONLY Store #1 with a temporary near-expiry discounted batch and assert Store #2 & #3 stay isolated
    db = SessionLocal()
    temp_batch_id = f"B-ISO-{uuid.uuid4().hex[:6].upper()}"
    try:
        prod1 = db.query(Product).filter(Product.store_id == 1, Product.is_active.is_(True)).first()
        assert prod1 is not None
        db.add(
            ProductBatch(
                id=temp_batch_id,
                product_id=prod1.id,
                received_date=settings.get_effective_today() - timedelta(days=2),
                expiration_date=settings.get_effective_today() + timedelta(days=1),
                initial_quantity=30,
                remaining_quantity=30,
                current_discount_pct=0.0,
            )
        )
        db.commit()
    finally:
        db.close()

    try:
        d1_after = client.get("/api/v1/analytics/waste-metrics?store_id=1", headers=adm_h).json()
        d2_after = client.get("/api/v1/analytics/waste-metrics?store_id=2", headers=adm_h).json()
        d3_after = client.get("/api/v1/analytics/waste-metrics?store_id=3", headers=adm_h).json()
        assert d1_after["units_at_risk"] > d1_before["units_at_risk"], (
            f"Store 1 units_at_risk should increase, got before={d1_before}, after={d1_after}"
        )
        assert d2_after == d2_before, f"Store 2 metrics leaked Store 1 mutation: {d2_before} -> {d2_after}"
        assert d3_after == d3_before, f"Store 3 metrics leaked Store 1 mutation: {d3_before} -> {d3_after}"
    finally:
        db = SessionLocal()
        try:
            db.query(ProductBatch).filter(ProductBatch.id == temp_batch_id).delete(synchronize_session=False)
            db.commit()
        finally:
            db.close()

    print("[PASS] Phase 4 Per-branch dashboard analytics isolation verified!")


def test_phase4_master_catalog_edit_delete_and_sync():
    adm_login = client.post(
        "/api/v1/auth/login",
        json={"email": "admin@zerowaste.com", "password": "admin123"},
    ).json()
    adm_h = {"Authorization": f"Bearer {adm_login['token']}"}

    tag = uuid.uuid4().hex[:6].upper()
    master_sku = f"TST-P4-{tag}"
    updated_sku = f"TST-P4U-{tag}"
    created_master_id = None
    created_branch_prod_id = None

    try:
        create_res = client.post(
            "/api/v1/admin/master-catalog",
            json={
                "sku": master_sku,
                "name": f"Phase4 Master {tag}",
                "category": "produce",
                "unit_cost": 1.25,
                "unit_price": 3.50,
                "shelf_life_days": 6,
                "safety_stock": 8,
            },
            headers=adm_h,
        )
        assert create_res.status_code == 201, create_res.text
        created_master_id = create_res.json()["id"]

        assign_res = client.post(
            "/api/v1/admin/branches/1/catalog",
            json={"master_product_id": created_master_id},
            headers=adm_h,
        )
        assert assign_res.status_code == 201, assign_res.text
        created_branch_prod_id = assign_res.json()["product_id"]
        branch_price_before = assign_res.json()["unit_price"]

        # Customize selling price on branch product to prove PUT master edit does NOT overwrite branch selling price
        db = SessionLocal()
        try:
            bp = db.query(Product).filter(Product.id == created_branch_prod_id).first()
            bp.unit_price = 9.99
            db.commit()
            branch_price_before = 9.99
        finally:
            db.close()

        # PUT edit Master SKU -> syncs name, sku, category, unit_cost onto active branch Product; preserves unit_price
        edit_res = client.put(
            f"/api/v1/admin/master-catalog/{created_master_id}",
            json={
                "sku": updated_sku,
                "name": f"Updated Master {tag}",
                "category": "dairy",
                "unit_cost": 2.10,
                "unit_price": 4.99,
                "shelf_life_days": 10,
                "safety_stock": 12,
            },
            headers=adm_h,
        )
        assert edit_res.status_code == 200, edit_res.text
        edited = edit_res.json()
        assert edited["sku"] == updated_sku
        assert edited["unit_cost"] == 2.10
        assert edited["unit_price"] == 4.99

        db = SessionLocal()
        try:
            bp_after = db.query(Product).filter(Product.id == created_branch_prod_id).first()
            assert bp_after.name == f"Updated Master {tag}"
            assert bp_after.sku.startswith(updated_sku)
            assert abs(bp_after.unit_cost - 2.10) < 1e-6
            assert abs(bp_after.unit_price - branch_price_before) < 1e-6, (
                f"Branch selling price must remain preserved ({branch_price_before}), got {bp_after.unit_price}"
            )
        finally:
            db.close()

        # Soft-delete Master SKU
        del_res = client.delete(f"/api/v1/admin/master-catalog/{created_master_id}", headers=adm_h)
        assert del_res.status_code == 200, del_res.text
        assert del_res.json()["status"] == "deleted"
        master_list = client.get("/api/v1/admin/master-catalog", headers=adm_h).json()
        assert not any(m["id"] == created_master_id for m in master_list)
    finally:
        db = SessionLocal()
        try:
            if created_branch_prod_id is not None:
                db.query(ProductBatch).filter(ProductBatch.product_id == created_branch_prod_id).delete(synchronize_session=False)
                db.query(Product).filter(Product.id == created_branch_prod_id).delete(synchronize_session=False)
            if created_master_id is not None:
                db.query(MasterProduct).filter(MasterProduct.id == created_master_id).delete(synchronize_session=False)
            db.commit()
        finally:
            db.close()

    print("[PASS] Phase 4 Master Catalog edit/delete & branch sync verified!")


def test_phase4_custom_staff_management_and_branch_seed():
    adm_login = client.post(
        "/api/v1/auth/login",
        json={"email": "admin@zerowaste.com", "password": "admin123"},
    ).json()
    adm_h = {"Authorization": f"Bearer {adm_login['token']}"}

    tag = uuid.uuid4().hex[:6].lower()
    custom_email = f"custom.clerk.{tag}@zerowaste.com"
    branch_custom_email = f"branch.aud.{tag}@zerowaste.com"
    created_user_id = None
    created_branch_id = None

    try:
        # 1. Admin creates custom Clerk in Store #1
        u_res = client.post(
            "/api/v1/admin/users",
            json={
                "full_name": f"Custom Clerk {tag}",
                "email": custom_email,
                "password": "secret123",
                "role": "clerk",
                "store_id": 1,
            },
            headers=adm_h,
        )
        assert u_res.status_code == 201, u_res.text
        created_user_id = int(u_res.json()["id"])

        # Custom user can log in and sees Store 1 Clerks + Master groups + profile fields
        custom_login = client.post(
            "/api/v1/auth/login",
            json={"email": custom_email, "password": "secret123"},
        )
        assert custom_login.status_code == 200, custom_login.text
        login_user = custom_login.json()["user"]
        assert login_user["email"] == custom_email
        assert login_user["username"]
        c_h = {"Authorization": f"Bearer {custom_login.json()['token']}"}
        c_keys = {t["group_key"] for t in client.get("/api/v1/messages/threads", headers=c_h).json()}
        assert c_keys == {"branch_1_clerks", "branch_1_master"}, f"Unexpected threads for custom clerk: {c_keys}"

        # 1b. Admin edits custom user's independent profile & credentials (name, username, email, password)
        updated_email = f"updated.clerk.{tag}@zerowaste.com"
        updated_uname = f"uclerk_{tag}"
        edit_res = client.patch(
            f"/api/v1/admin/users/{created_user_id}",
            json={
                "full_name": f"Updated Clerk {tag}",
                "username": updated_uname,
                "email": updated_email,
                "password": "newsecret456",
            },
            headers=adm_h,
        )
        assert edit_res.status_code == 200, edit_res.text
        assert edit_res.json()["email"] == updated_email
        assert edit_res.json()["username"] == updated_uname

        edited_login = client.post(
            "/api/v1/auth/login",
            json={"email": updated_email, "password": "newsecret456"},
        )
        assert edited_login.status_code == 200, edited_login.text
        assert edited_login.json()["user"]["name"] == f"Updated Clerk {tag}"

        # 1c. Signed-in user can update their own profile & upload local avatar file, while email stays locked
        edited_h = {"Authorization": f"Bearer {edited_login.json()['token']}"}
        locked_res = client.patch(
            "/api/v1/auth/profile",
            json={"email": f"hacker.{tag}@zerowaste.com"},
            headers=edited_h,
        )
        assert locked_res.status_code == 403, locked_res.text

        prof_res = client.patch(
            "/api/v1/auth/profile",
            json={
                "full_name": f"Self Updated {tag}",
                "username": f"self_{tag}",
                "avatar_url": "preset:eco",
            },
            headers=edited_h,
        )
        assert prof_res.status_code == 200, prof_res.text
        assert prof_res.json()["name"] == f"Self Updated {tag}"
        assert prof_res.json()["username"] == f"self_{tag}"
        assert prof_res.json()["avatar_url"] == "preset:eco"

        import base64
        tiny_png = base64.b64encode(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR").decode("ascii")
        av_res = client.post(
            "/api/v1/auth/profile/avatar",
            json={"filename": "avatar.png", "content_type": "image/png", "data_base64": tiny_png},
            headers=edited_h,
        )
        assert av_res.status_code == 200, av_res.text
        av_url = av_res.json()["avatar_url"]
        assert av_url and av_url.startswith("/api/v1/auth/avatars/")
        fetch_av = client.get(av_url)
        assert fetch_av.status_code == 200, fetch_av.text

        # 1d. Enterprise Admin can freely update own email (and restore), while secondary admin creation is rejected
        adm_new_email = f"chief.admin.{tag}@zerowaste.com"
        adm_prof = client.patch(
            "/api/v1/auth/profile",
            json={"email": adm_new_email},
            headers=adm_h,
        )
        assert adm_prof.status_code == 200, adm_prof.text
        assert adm_prof.json()["email"] == adm_new_email
        adm_restore = client.patch(
            "/api/v1/auth/profile",
            json={"email": "admin@zerowaste.com"},
            headers=adm_h,
        )
        assert adm_restore.status_code == 200, adm_restore.text

        # Non-admin gets 403; wrong current password gets 400; valid Admin password update persists & restores cleanly
        non_adm_pw = client.post(
            "/api/v1/auth/profile/password",
            json={"current_password": "newsecret456", "new_password": "other999", "confirm_password": "other999"},
            headers=edited_h,
        )
        assert non_adm_pw.status_code == 403, non_adm_pw.text

        bad_pw = client.post(
            "/api/v1/auth/profile/password",
            json={"current_password": "wrong_password", "new_password": "newadmin99", "confirm_password": "newadmin99"},
            headers=adm_h,
        )
        assert bad_pw.status_code == 400, bad_pw.text

        ok_pw = client.post(
            "/api/v1/auth/profile/password",
            json={"current_password": "admin123", "new_password": "newadmin99", "confirm_password": "newadmin99"},
            headers=adm_h,
        )
        assert ok_pw.status_code == 200, ok_pw.text
        try:
            new_adm_login = client.post(
                "/api/v1/auth/login",
                json={"email": "admin@zerowaste.com", "password": "newadmin99"},
            )
            assert new_adm_login.status_code == 200, new_adm_login.text
        finally:
            restore_pw = client.post(
                "/api/v1/auth/profile/password",
                json={"current_password": "newadmin99", "new_password": "admin123", "confirm_password": "admin123"},
                headers=adm_h,
            )
            assert restore_pw.status_code == 200, restore_pw.text

        # Single Enterprise Admin rule: secondary admin creation is rejected
        sec_adm = client.post(
            "/api/v1/admin/users",
            json={
                "full_name": f"Second Admin {tag}",
                "email": f"second.admin.{tag}@zerowaste.com",
                "password": "secret123",
                "role": "admin",
            },
            headers=adm_h,
        )
        assert sec_adm.status_code == 400, sec_adm.text

        # 2. Admin deletes custom user -> soft deleted, blocked from login & removed from branch group chats
        del_u = client.delete(f"/api/v1/admin/users/{created_user_id}", headers=adm_h)
        assert del_u.status_code == 200, del_u.text
        assert del_u.json()["status"] == "deleted"
        staff1 = client.get("/api/v1/admin/branches/1/staff", headers=adm_h).json()
        assert not any(int(s["id"]) == created_user_id for s in staff1)
        deleted_login = client.post(
            "/api/v1/auth/login",
            json={"email": updated_email, "password": "newsecret456"},
        )
        assert deleted_login.status_code == 401

        # 3. Create Branch with inline custom_staff account
        br_res = client.post(
            "/api/v1/admin/branches",
            json={
                "name": f"Phase4 Branch {tag}",
                "location": "North District",
                "seed_default_catalog": False,
                "custom_staff": [
                    {
                        "full_name": f"Extra Auditor {tag}",
                        "email": branch_custom_email,
                        "password": "auditpass123",
                        "role": "auditor",
                    }
                ],
            },
            headers=adm_h,
        )
        assert br_res.status_code == 201, br_res.text
        br_data = br_res.json()
        created_branch_id = br_data["id"]
        assert any(a["email"] == branch_custom_email for a in br_data["generated_accounts"])

        br_aud_login = client.post(
            "/api/v1/auth/login",
            json={"email": branch_custom_email, "password": "auditpass123"},
        )
        assert br_aud_login.status_code == 200, br_aud_login.text
        # Newly created branch group channels start completely empty (no static messages)
        br_h = {"Authorization": f"Bearer {br_aud_login.json()['token']}"}
        br_threads = client.get("/api/v1/messages/threads", headers=br_h).json()
        assert len(br_threads) >= 2
        for bt in br_threads:
            msgs = client.get(f"/api/v1/messages/{bt['id']}", headers=br_h).json()
            assert msgs == [], f"Expected empty clean channel, got {msgs}"

        # 4. Admin deletes the branch via API and confirms it is removed from branch list
        del_br = client.delete(
            f"/api/v1/admin/branches/{created_branch_id}",
            headers=adm_h,
        )
        assert del_br.status_code == 200, del_br.text
        assert del_br.json() == {"status": "deleted", "store_id": created_branch_id}
        branches_after = client.get("/api/v1/admin/branches", headers=adm_h).json()
        assert not any(int(b["id"]) == created_branch_id for b in branches_after)
        created_branch_id = None
    finally:
        db = SessionLocal()
        try:
            if created_user_id is not None:
                from pathlib import Path
                av_dir = Path("uploads/avatars")
                if av_dir.is_dir():
                    for fp in av_dir.glob(f"user_{created_user_id}_*"):
                        fp.unlink(missing_ok=True)
                db.query(ChatParticipant).filter(ChatParticipant.user_id == created_user_id).delete(synchronize_session=False)
                db.query(User).filter(User.id == created_user_id).delete(synchronize_session=False)
            if created_branch_id is not None:
                thread_ids = [t.id for t in db.query(ChatThread).filter(ChatThread.store_id == created_branch_id).all()]
                if thread_ids:
                    db.query(ChatMessage).filter(ChatMessage.thread_id.in_(thread_ids)).delete(synchronize_session=False)
                    db.query(ChatParticipant).filter(ChatParticipant.thread_id.in_(thread_ids)).delete(synchronize_session=False)
                    db.query(ChatThread).filter(ChatThread.id.in_(thread_ids)).delete(synchronize_session=False)
                user_ids = [u.id for u in db.query(User).filter(User.store_id == created_branch_id).all()]
                if user_ids:
                    db.query(ChatParticipant).filter(ChatParticipant.user_id.in_(user_ids)).delete(synchronize_session=False)
                    db.query(User).filter(User.id.in_(user_ids)).delete(synchronize_session=False)
                db.query(Store).filter(Store.id == created_branch_id).delete(synchronize_session=False)
            db.commit()
        finally:
            db.close()

    print("[PASS] Phase 4 Custom Staff management & Branch custom seeding verified!")


if __name__ == "__main__":
    test_rbac_denies()
    test_prediction_auth()
    test_batches_incoming_validation_and_duplicate()
    test_audit_negative_on_hand_qty()
    test_strict_branch_isolation_and_seeded_accounts()
    test_group2_replenishment_dismiss_and_custom_order()
    test_group3_messaging_and_rbac()
    test_group4_admin_control_hub()
    test_phase2_audit_fefo_deduction()
    test_phase3_markdown_clerk_notification()
    test_phase4_branch_dashboard_isolation()
    test_phase4_master_catalog_edit_delete_and_sync()
    test_phase4_custom_staff_management_and_branch_seed()
    print("\nALL TARGETED FIX TESTS PASSED SUCCESSFULLY!")
