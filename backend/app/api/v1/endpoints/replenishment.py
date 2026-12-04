"""
app/api/v1/endpoints/replenishment.py
AI-recommended replenishment generation and purchase order approval endpoints.
"""
from datetime import date, timedelta
from typing import Optional
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session
from app.config import settings
from app.db.session import get_db
from app.models.models import Store, Product, ReplenishmentOrder, OrderItem, DismissedRecommendation
from app.schemas.api_schemas import (
    RecommendationsResponse,
    ApprovalRequest,
    ApprovalResponse,
    DismissRecommendationRequest,
    DismissRecommendationResponse,
    CustomOrderRequest,
    ApprovedOrderItemResponse,
    ApprovedOrdersResponse
)
from app.services.reorder_service import generate_store_recommendations
from app.core.security import get_current_user, require_roles, verify_branch_access

router = APIRouter(prefix="/replenishment", tags=["replenishment"])

@router.get(
    "/recommendations",
    response_model=RecommendationsResponse,
    status_code=status.HTTP_200_OK,
    summary="Get AI replenishment recommendations with Explainable AI drivers"
)
def get_recommendations(
    store_id: int,
    target_date: Optional[str] = None,
    active_only: bool = False,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("manager", "admin"))
):
    target_store_id = verify_branch_access(current_user, store_id)
    store = db.query(Store).filter(Store.id == target_store_id).first()
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Store with ID {target_store_id} not found"
        )

    if target_date:
        try:
            target_dt = date.fromisoformat(target_date)
        except ValueError:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid target_date format. Expected YYYY-MM-DD."
            )
    else:
        target_dt = settings.get_effective_today()

    effective_today = settings.get_effective_today()
    approved_product_ids = set(
        p_id for (p_id,) in (
            db.query(OrderItem.product_id)
            .join(ReplenishmentOrder, ReplenishmentOrder.id == OrderItem.order_id)
            .filter(
                ReplenishmentOrder.store_id == target_store_id,
                ReplenishmentOrder.order_date == effective_today,
                ReplenishmentOrder.status == "APPROVED"
            )
            .all()
        )
    )

    dismissed_product_ids = set(
        p_id for (p_id,) in (
            db.query(DismissedRecommendation.product_id)
            .filter(
                DismissedRecommendation.store_id == target_store_id,
                DismissedRecommendation.target_date == target_dt
            )
            .all()
        )
    )

    recs = [
        r for r in generate_store_recommendations(db, store_id=target_store_id, target_date=target_dt)
        if r["product_id"] not in dismissed_product_ids
        and (not active_only or r["recommended_qty"] > 0)
    ]
    for r in recs:
        is_app = r["product_id"] in approved_product_ids
        r["approved"] = is_app
        if is_app:
            r["status"] = "approved"

    return RecommendationsResponse(
        store_id=target_store_id,
        target_date=target_dt.isoformat(),
        total_items=len(recs),
        items=recs
    )

@router.post(
    "/approve",
    response_model=ApprovalResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Approve or adjust replenishment order and dispatch to supplier"
)
def approve_recommendations(
    request: ApprovalRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("manager"))
):
    target_store_id = verify_branch_access(current_user, request.store_id)
    store = db.query(Store).filter(Store.id == target_store_id).first()
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Store with ID {target_store_id} not found"
        )

    today = settings.get_effective_today()
    delivery = today + timedelta(days=1)

    already_approved_ids = set(
        p_id for (p_id,) in (
            db.query(OrderItem.product_id)
            .join(ReplenishmentOrder, ReplenishmentOrder.id == OrderItem.order_id)
            .filter(
                ReplenishmentOrder.store_id == target_store_id,
                ReplenishmentOrder.order_date == today,
                ReplenishmentOrder.status == "APPROVED"
            )
            .all()
        )
    )

    total_units = 0
    total_amount = 0.0
    first_order_id = 0
    actually_created_count = 0

    for item in request.items:
        if item.product_id in already_approved_ids:
            continue

        prod = db.query(Product).filter(Product.id == item.product_id).first()
        if not prod:
            continue

        cost = round(prod.unit_cost * item.final_qty, 2)
        total_amount += cost
        total_units += item.final_qty

        order = ReplenishmentOrder(
            store_id=target_store_id,
            order_date=today,
            delivery_date=delivery,
            status="APPROVED",
            total_amount=cost
        )
        db.add(order)
        db.flush()
        if not first_order_id:
            first_order_id = order.id
        actually_created_count += 1
        already_approved_ids.add(item.product_id)

        order_item = OrderItem(
            order_id=order.id,
            product_id=item.product_id,
            predicted_demand=float(item.final_qty),
            recommended_qty=item.final_qty,
            final_approved_qty=item.final_qty,
            xai_reason=item.override_reason or "Approved replenishment quantity"
        )
        db.add(order_item)

    db.commit()

    return ApprovalResponse(
        status="success",
        order_id=first_order_id or 1,
        approved_items_count=actually_created_count,
        total_units=total_units
    )


@router.post(
    "/dismiss",
    response_model=DismissRecommendationResponse,
    status_code=status.HTTP_200_OK,
    summary="Dismiss a replenishment recommendation so it does not reappear on refresh"
)
def dismiss_recommendation(
    request: DismissRecommendationRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("manager"))
):
    target_store_id = verify_branch_access(current_user, request.store_id)
    product = db.query(Product).filter(Product.id == request.product_id).first()
    if not product:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Product with ID {request.product_id} not found."
        )
    verify_branch_access(current_user, product.store_id)

    if request.target_date:
        try:
            target_dt = date.fromisoformat(request.target_date)
        except ValueError:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid target_date format. Expected YYYY-MM-DD."
            )
    else:
        target_dt = settings.get_effective_today()

    existing = (
        db.query(DismissedRecommendation)
        .filter(
            DismissedRecommendation.store_id == target_store_id,
            DismissedRecommendation.product_id == request.product_id,
            DismissedRecommendation.target_date == target_dt
        )
        .first()
    )
    if not existing:
        db.add(
            DismissedRecommendation(
                store_id=target_store_id,
                product_id=request.product_id,
                target_date=target_dt,
                dismissed_by=current_user.get("name") or "Store Manager"
            )
        )
        db.commit()

    return DismissRecommendationResponse(
        status="dismissed",
        store_id=target_store_id,
        product_id=request.product_id,
        target_date=target_dt.isoformat()
    )


@router.post(
    "/custom-order",
    response_model=ApprovedOrderItemResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Submit a manual on-demand replenishment order for any branch SKU"
)
def create_custom_order(
    request: CustomOrderRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("manager"))
):
    target_store_id = verify_branch_access(current_user, request.store_id)
    product = db.query(Product).filter(Product.id == request.product_id).first()
    if not product:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Product with ID {request.product_id} not found."
        )
    verify_branch_access(current_user, product.store_id)

    today = settings.get_effective_today()
    delivery = today + timedelta(days=1)
    cost = round(product.unit_cost * request.quantity, 2)
    note = (request.notes or "").strip()
    reason = f"Manual On-Demand Order: {note}" if note else "Manual On-Demand Order"

    order = ReplenishmentOrder(
        store_id=target_store_id,
        order_date=today,
        delivery_date=delivery,
        status="APPROVED",
        total_amount=cost
    )
    db.add(order)
    db.flush()

    order_item = OrderItem(
        order_id=order.id,
        product_id=product.id,
        predicted_demand=0.0,
        recommended_qty=0,
        final_approved_qty=request.quantity,
        xai_reason=reason
    )
    db.add(order_item)
    db.commit()
    db.refresh(order)

    category_str = product.category.name.lower() if product.category else "produce"
    return ApprovedOrderItemResponse(
        order_id=order.id,
        product_id=product.id,
        product_name=product.name,
        category=category_str,
        quantity=request.quantity,
        order_date=today.isoformat(),
        delivery_date=delivery.isoformat(),
        status=order.status,
        reason=reason,
        is_manual=True
    )


@router.get(
    "/orders",
    response_model=ApprovedOrdersResponse,
    status_code=status.HTTP_200_OK,
    summary="List approved and manual replenishment orders for the branch"
)
def get_approved_orders(
    store_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("manager", "admin"))
):
    target_store_id = verify_branch_access(current_user, store_id)
    store = db.query(Store).filter(Store.id == target_store_id).first()
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Store with ID {target_store_id} not found."
        )

    rows = (
        db.query(OrderItem, ReplenishmentOrder, Product)
        .join(ReplenishmentOrder, ReplenishmentOrder.id == OrderItem.order_id)
        .join(Product, Product.id == OrderItem.product_id)
        .filter(
            ReplenishmentOrder.store_id == target_store_id,
            ReplenishmentOrder.status == "APPROVED"
        )
        .order_by(ReplenishmentOrder.order_date.desc(), OrderItem.id.desc())
        .all()
    )

    items = []
    for oi, ord_obj, prod in rows:
        category_str = prod.category.name.lower() if prod.category else "produce"
        reason = oi.xai_reason or "Approved replenishment quantity"
        items.append(
            ApprovedOrderItemResponse(
                order_id=ord_obj.id,
                product_id=prod.id,
                product_name=prod.name,
                category=category_str,
                quantity=oi.final_approved_qty,
                order_date=ord_obj.order_date.isoformat(),
                delivery_date=ord_obj.delivery_date.isoformat(),
                status=ord_obj.status,
                reason=reason,
                is_manual=(oi.recommended_qty == 0 or reason.startswith("Manual"))
            )
        )

    return ApprovedOrdersResponse(
        store_id=target_store_id,
        total_items=len(items),
        items=items
    )
