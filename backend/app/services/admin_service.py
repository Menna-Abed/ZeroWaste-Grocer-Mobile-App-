"""
app/services/admin_service.py
Business logic for Branch Creation auto-seeding, Staff role/branch management,
Global Master Catalog curation, and branch-specific catalog assignment.
"""
from datetime import date, timedelta
import re
from typing import List, Optional
from fastapi import HTTPException, status
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.core.security import get_password_hash, normalize_role
from app.models.models import (
    AlertAction,
    Broadcast,
    Category,
    ChatMessage,
    ChatParticipant,
    ChatThread,
    DailyExogenous,
    DismissedRecommendation,
    InventorySnapshot,
    MasterProduct,
    ModelFeedback,
    Notification,
    OrderItem,
    Product,
    ProductBatch,
    ReplenishmentOrder,
    Store,
    User,
    WasteLog,
)
from app.schemas.api_schemas import (
    BranchCatalogItemResponse,
    BranchCatalogOverviewResponse,
    BranchDetailResponse,
    BranchManagerInfo,
    CreateMasterProductRequest,
    CreateStaffUserRequest,
    CustomStaffCreateItem,
    GeneratedCredentialResponse,
    MasterProductResponse,
    StaffUserResponse,
    UpdateMasterProductRequest,
    UpdateUserAssignmentRequest,
)
from app.services.messaging_service import (
    ensure_branch_groups_for_store,
    sync_user_branch_group_memberships,
)

DEFAULT_SEEDED_PASSWORD = "password123"


def _resolve_category(db: Session, category_name: str) -> Category:
    cleaned = category_name.strip().lower()
    cats = db.query(Category).all()
    for c in cats:
        if c.name.strip().lower() == cleaned:
            return c
    raise HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail=f"Unknown category '{category_name}'. Allowed: Produce, Dairy, Bakery, Butchery.",
    )


def _canonical_sku(sku: str) -> str:
    return re.sub(r"-S\d+$", "", sku.strip().upper())


def ensure_master_catalog_seeded(db: Session) -> List[MasterProduct]:
    """
    Idempotently seeds master_products from the existing unique canonical catalog SKUs
    if master_products is completely empty, then returns active master products.
    """
    total_count = db.query(MasterProduct).count()
    if total_count > 0:
        return (
            db.query(MasterProduct)
            .filter(MasterProduct.is_active.is_(True))
            .order_by(MasterProduct.id.asc())
            .all()
        )

    seen_skus = set()
    seeded: List[MasterProduct] = []
    products = db.query(Product).order_by(Product.store_id.asc(), Product.id.asc()).all()
    for p in products:
        sku_key = _canonical_sku(p.sku)
        if sku_key in seen_skus:
            continue
        seen_skus.add(sku_key)
        mp = MasterProduct(
            sku=sku_key,
            name=p.name.strip(),
            category_id=p.category_id,
            unit_cost=p.unit_cost,
            unit_price=p.unit_price,
            shelf_life_days=p.shelf_life_days,
            safety_stock=p.safety_stock,
            is_perishable=p.is_perishable,
            is_active=True,
        )
        db.add(mp)
        seeded.append(mp)

    if seeded:
        db.commit()
        for mp in seeded:
            db.refresh(mp)
    return seeded


def _unique_username_and_email(db: Session, prefix: str, store_id: int) -> tuple[str, str]:
    base_username = f"{prefix}_{store_id}"
    candidate_user = base_username
    candidate_email = f"{base_username}@zerowaste.com"
    suffix = 1
    while (
        db.query(User)
        .filter((User.username == candidate_user) | (User.email == candidate_email))
        .first()
        is not None
    ):
        candidate_user = f"{base_username}_{suffix}"
        candidate_email = f"{base_username}_{suffix}@zerowaste.com"
        suffix += 1
    return candidate_user, candidate_email


def auto_seed_branch_staff(
    db: Session,
    store: Store,
    existing_manager: Optional[User] = None,
    custom_staff: Optional[List[CustomStaffCreateItem]] = None,
) -> List[GeneratedCredentialResponse]:
    """
    Automatically provisions Manager, Auditor, and Clerk default accounts
    for a newly created branch (with optional additional custom staff accounts).
    """
    roles_to_create = ["auditor", "clerk"] if existing_manager else ["manager", "auditor", "clerk"]
    credentials: List[GeneratedCredentialResponse] = []

    for role in roles_to_create:
        username, email = _unique_username_and_email(db, role, store.id)
        role_title = role.capitalize()
        full_name = f"{store.name} {role_title}"
        user = User(
            username=username,
            email=email,
            hashed_password=get_password_hash(DEFAULT_SEEDED_PASSWORD),
            full_name=full_name,
            role=role,
            store_id=store.id,
            is_active=True,
        )
        db.add(user)
        db.flush()
        credentials.append(
            GeneratedCredentialResponse(
                role=role,
                username=username,
                email=email,
                default_password=DEFAULT_SEEDED_PASSWORD,
                full_name=full_name,
            )
        )

    for custom in (custom_staff or []):
        created = create_staff_user(
            db,
            CreateStaffUserRequest(
                full_name=custom.full_name,
                email=custom.email,
                password=custom.password,
                role=custom.role,
                store_id=store.id,
            ),
            commit=False,
        )
        credentials.append(
            GeneratedCredentialResponse(
                role=normalize_role(created.role),
                username=created.username,
                email=created.email,
                default_password=custom.password,
                full_name=created.full_name,
            )
        )

    # Sync multi-tier branch group threads cleanly so new staff can message immediately
    ensure_branch_groups_for_store(db, store)
    return credentials


def seed_branch_default_catalog(db: Session, store_id: int) -> int:
    """Clones all Global Master Catalog products into [store_id] with starter stock."""
    masters = ensure_master_catalog_seeded(db)
    today = date.today()
    added = 0
    for mp in masters:
        existing = (
            db.query(Product)
            .filter(Product.store_id == store_id, Product.sku == mp.sku)
            .first()
        )
        if existing:
            if not existing.is_active:
                existing.is_active = True
                added += 1
            continue

        prod = Product(
            store_id=store_id,
            category_id=mp.category_id,
            sku=mp.sku,
            name=mp.name,
            unit_cost=mp.unit_cost,
            unit_price=mp.unit_price,
            shelf_life_days=mp.shelf_life_days,
            safety_stock=mp.safety_stock,
            is_perishable=mp.is_perishable,
            is_active=True,
        )
        db.add(prod)
        db.flush()

        init_qty = max(10, mp.safety_stock + 8)
        db.add(
            ProductBatch(
                id=f"INIT-{store_id}-{mp.id}-{prod.id}",
                product_id=prod.id,
                received_date=today,
                expiration_date=today + timedelta(days=max(2, mp.shelf_life_days)),
                initial_quantity=init_qty,
                remaining_quantity=init_qty,
                current_discount_pct=0.0,
            )
        )
        added += 1

    db.flush()
    return added


def build_branch_detail(
    db: Session,
    store: Store,
    generated_accounts: Optional[List[GeneratedCredentialResponse]] = None,
) -> BranchDetailResponse:
    mgr = (
        db.query(User)
        .filter(User.store_id == store.id, User.role == "manager", User.is_active.is_(True))
        .order_by(User.id.asc())
        .first()
    )
    mgr_info = (
        BranchManagerInfo(
            id=mgr.id,
            username=mgr.username,
            full_name=mgr.full_name,
            email=mgr.email,
        )
        if mgr
        else None
    )
    staff_count = (
        db.query(func.count(User.id))
        .filter(User.store_id == store.id, User.is_active.is_(True))
        .scalar()
        or 0
    )
    prod_count = (
        db.query(func.count(Product.id))
        .filter(Product.store_id == store.id, Product.is_active.is_(True))
        .scalar()
        or 0
    )
    stock_sum = (
        db.query(func.sum(ProductBatch.remaining_quantity))
        .join(Product, Product.id == ProductBatch.product_id)
        .filter(
            Product.store_id == store.id,
            Product.is_active.is_(True),
            ProductBatch.remaining_quantity > 0,
        )
        .scalar()
        or 0
    )
    return BranchDetailResponse(
        id=store.id,
        name=store.name,
        location=store.location,
        lat=store.lat,
        lon=store.lon,
        manager=mgr_info,
        staff_count=staff_count,
        product_count=prod_count,
        active_stock=stock_sum,
        generated_accounts=generated_accounts or [],
    )


def serialize_staff_user(user: User, store_name: Optional[str]) -> StaffUserResponse:
    return StaffUserResponse(
        id=user.id,
        username=user.username,
        email=user.email,
        full_name=user.full_name,
        role=normalize_role(user.role),
        store_id=user.store_id,
        store_name=store_name,
        is_active=user.is_active,
    )


def sync_user_managers_group_membership(db: Session, user: User) -> None:
    """Backward-compatible wrapper that syncs multi-tier branch group memberships."""
    sync_user_branch_group_memberships(db, user)


def _unique_username_from_email(db: Session, email_clean: str) -> str:
    raw_prefix = re.sub(r"[^a-zA-Z0-9_]", "_", email_clean.split("@")[0]).strip("_") or "staff"
    candidate = raw_prefix[:45]
    suffix = 1
    while db.query(User).filter(User.username == candidate).first() is not None:
        candidate = f"{raw_prefix[:40]}_{suffix}"
        suffix += 1
    return candidate


def create_staff_user(
    db: Session,
    request: CreateStaffUserRequest,
    commit: bool = True,
) -> User:
    canonical_role = normalize_role(request.role)
    if canonical_role not in {"manager", "auditor", "clerk"}:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Only one primary Enterprise Admin account is permitted. Allowed operational roles are: manager, auditor, clerk.",
        )

    if request.store_id is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Branch assignment (store_id) is required for branch staff.",
        )
    store = db.query(Store).filter(Store.id == request.store_id).first()
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Target branch #{request.store_id} not found.",
        )
    target_store_id = store.id

    email_clean = request.email.strip().lower()
    name_clean = request.full_name.strip()
    if not email_clean or not name_clean:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Full name and email cannot be empty.",
        )

    existing_email = (
        db.query(User).filter(func.lower(User.email) == email_clean).first()
    )
    if existing_email is not None:
        if existing_email.is_active:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Email '{email_clean}' is already registered.",
            )

    requested_username = (request.username or "").strip()
    if requested_username:
        existing_uname = (
            db.query(User)
            .filter(func.lower(User.username) == requested_username.lower())
            .first()
        )
        if existing_uname is not None and (
            existing_email is None or existing_uname.id != existing_email.id
        ):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Username '{requested_username}' is already taken.",
            )
        username = requested_username
    else:
        username = (
            existing_email.username
            if existing_email is not None
            else _unique_username_from_email(db, email_clean)
        )

    if existing_email is not None and not existing_email.is_active:
        existing_email.username = username
        existing_email.hashed_password = get_password_hash(request.password)
        existing_email.full_name = name_clean
        existing_email.role = canonical_role
        existing_email.store_id = target_store_id
        existing_email.is_active = True
        user = existing_email
    else:
        user = User(
            username=username,
            email=email_clean,
            hashed_password=get_password_hash(request.password),
            full_name=name_clean,
            role=canonical_role,
            store_id=target_store_id,
            is_active=True,
        )
        db.add(user)

    db.flush()
    sync_user_branch_group_memberships(db, user)
    if commit:
        db.commit()
        db.refresh(user)
    return user


def update_staff_user(
    db: Session,
    user_id: int,
    request: UpdateUserAssignmentRequest,
) -> User:
    user = db.query(User).filter(User.id == user_id, User.is_active.is_(True)).first()
    if not user:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"User #{user_id} not found.",
        )

    current_role = normalize_role(user.role)
    next_role = current_role
    if request.role is not None:
        next_role = normalize_role(request.role)
        if next_role not in {"manager", "auditor", "clerk", "admin"}:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Allowed operational roles are: manager, auditor, clerk.",
            )
        if current_role != "admin" and next_role == "admin":
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Only one primary Enterprise Admin account is permitted.",
            )

    if current_role == "admin" and next_role != "admin":
        active_admin_count = (
            db.query(func.count(User.id))
            .filter(User.role == "admin", User.is_active.is_(True))
            .scalar()
            or 0
        )
        if active_admin_count <= 1:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Cannot demote the last active Enterprise Admin.",
            )

    if request.full_name is not None:
        cleaned_name = request.full_name.strip()
        if not cleaned_name:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Full name cannot be empty.",
            )
        user.full_name = cleaned_name

    if request.email is not None:
        email_clean = request.email.strip().lower()
        if not email_clean or "@" not in email_clean:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Please provide a valid email address.",
            )
        dup_email = (
            db.query(User)
            .filter(func.lower(User.email) == email_clean, User.id != user.id)
            .first()
        )
        if dup_email is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Email '{email_clean}' is already registered.",
            )
        user.email = email_clean

    if request.username is not None:
        uname_clean = request.username.strip()
        if not uname_clean:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Username cannot be empty.",
            )
        dup_uname = (
            db.query(User)
            .filter(func.lower(User.username) == uname_clean.lower(), User.id != user.id)
            .first()
        )
        if dup_uname is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Username '{uname_clean}' is already taken.",
            )
        user.username = uname_clean

    if request.password is not None and request.password.strip():
        user.hashed_password = get_password_hash(request.password.strip())

    user.role = next_role
    if next_role == "admin":
        user.store_id = None
    elif request.store_id is not None:
        store = db.query(Store).filter(Store.id == request.store_id).first()
        if not store:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Target branch #{request.store_id} not found.",
            )
        user.store_id = store.id
    elif user.store_id is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Target branch (store_id) is required for branch staff roles.",
        )

    sync_user_branch_group_memberships(db, user)
    db.commit()
    db.refresh(user)
    return user


def delete_staff_user(
    db: Session,
    user_id: int,
    acting_user_id: Optional[str] = None,
) -> None:
    user = (
        db.query(User)
        .filter(User.id == user_id, User.is_active.is_(True))
        .first()
    )
    if not user:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"User #{user_id} not found.",
        )
    if acting_user_id is not None and str(user.id) == str(acting_user_id):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Cannot delete your own currently signed-in account.",
        )
    if normalize_role(user.role) == "admin":
        active_admin_count = (
            db.query(func.count(User.id))
            .filter(User.role == "admin", User.is_active.is_(True))
            .scalar()
            or 0
        )
        if active_admin_count <= 1:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Cannot delete the last active Enterprise Admin account.",
            )
    user.is_active = False
    sync_user_branch_group_memberships(db, user)
    db.commit()


def serialize_master_product(mp: MasterProduct) -> MasterProductResponse:
    cat_name = mp.category.name.lower() if mp.category else "produce"
    return MasterProductResponse(
        id=mp.id,
        sku=mp.sku,
        name=mp.name,
        category=cat_name,
        unit_cost=mp.unit_cost,
        unit_price=mp.unit_price,
        shelf_life_days=mp.shelf_life_days,
        safety_stock=mp.safety_stock,
        is_perishable=mp.is_perishable,
        is_active=mp.is_active,
    )


def create_master_product(
    db: Session,
    request: CreateMasterProductRequest,
) -> MasterProduct:
    ensure_master_catalog_seeded(db)
    sku_clean = request.sku.strip().upper()
    name_clean = request.name.strip()
    if not sku_clean or not name_clean:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Product SKU and name cannot be empty.",
        )

    cat = _resolve_category(db, request.category)
    existing = (
        db.query(MasterProduct)
        .filter(func.upper(MasterProduct.sku) == sku_clean)
        .first()
    )
    if existing:
        if existing.is_active:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"SKU '{sku_clean}' already exists in the Global Master Catalog.",
            )
        # Reactivate soft-deleted master SKU cleanly
        existing.name = name_clean
        existing.category_id = cat.id
        existing.unit_cost = request.unit_cost
        existing.unit_price = request.unit_price
        existing.shelf_life_days = request.shelf_life_days
        existing.safety_stock = request.safety_stock
        existing.is_active = True
        db.commit()
        db.refresh(existing)
        return existing

    mp = MasterProduct(
        sku=sku_clean,
        name=name_clean,
        category_id=cat.id,
        unit_cost=request.unit_cost,
        unit_price=request.unit_price,
        shelf_life_days=request.shelf_life_days,
        safety_stock=request.safety_stock,
        is_perishable=True,
        is_active=True,
    )
    db.add(mp)
    db.commit()
    db.refresh(mp)
    return mp


def update_master_product(
    db: Session,
    master_id: int,
    request: UpdateMasterProductRequest,
) -> MasterProduct:
    ensure_master_catalog_seeded(db)
    mp = (
        db.query(MasterProduct)
        .filter(MasterProduct.id == master_id, MasterProduct.is_active.is_(True))
        .first()
    )
    if not mp:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Master product #{master_id} not found.",
        )

    sku_clean = request.sku.strip().upper()
    name_clean = request.name.strip()
    if not sku_clean or not name_clean:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Product SKU and name cannot be empty.",
        )

    conflict = (
        db.query(MasterProduct)
        .filter(
            MasterProduct.id != master_id,
            func.upper(MasterProduct.sku) == sku_clean,
        )
        .first()
    )
    if conflict:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"SKU '{sku_clean}' is already used by another Master Catalog product.",
        )

    cat = _resolve_category(db, request.category)
    old_canonical_sku = _canonical_sku(mp.sku)
    new_canonical_sku = _canonical_sku(sku_clean)

    mp.sku = sku_clean
    mp.name = name_clean
    mp.category_id = cat.id
    mp.unit_cost = request.unit_cost
    mp.unit_price = request.unit_price
    mp.shelf_life_days = request.shelf_life_days
    mp.safety_stock = request.safety_stock

    # Propagate core attributes (name, sku, category, unit_cost) to active branch products
    # while intentionally preserving each branch's selling unit_price and batch stock levels.
    active_branch_products = (
        db.query(Product).filter(Product.is_active.is_(True)).all()
    )
    for bp in active_branch_products:
        if _canonical_sku(bp.sku) != old_canonical_sku:
            continue
        bp.name = name_clean
        bp.category_id = cat.id
        bp.unit_cost = request.unit_cost
        if new_canonical_sku != old_canonical_sku:
            suffix = f"-S{bp.store_id}"
            target_sku = (
                f"{new_canonical_sku}{suffix}"
                if bp.sku.strip().upper().endswith(suffix)
                else new_canonical_sku
            )
            sku_taken = (
                db.query(Product)
                .filter(
                    Product.store_id == bp.store_id,
                    Product.id != bp.id,
                    func.upper(Product.sku) == target_sku,
                )
                .first()
            )
            if sku_taken is None:
                bp.sku = target_sku

    db.commit()
    db.refresh(mp)
    return mp


def delete_master_product(db: Session, master_id: int) -> None:
    mp = (
        db.query(MasterProduct)
        .filter(MasterProduct.id == master_id, MasterProduct.is_active.is_(True))
        .first()
    )
    if not mp:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Master product #{master_id} not found.",
        )
    mp.is_active = False
    db.commit()


def get_branch_catalog_overview(db: Session, store: Store) -> BranchCatalogOverviewResponse:
    ensure_master_catalog_seeded(db)
    branch_products = (
        db.query(Product)
        .filter(Product.store_id == store.id, Product.is_active.is_(True))
        .order_by(Product.id.asc())
        .all()
    )
    assigned_skus = {_canonical_sku(p.sku) for p in branch_products}

    assigned_items: List[BranchCatalogItemResponse] = []
    for p in branch_products:
        stock = sum(b.remaining_quantity for b in p.batches if b.remaining_quantity > 0)
        assigned_items.append(
            BranchCatalogItemResponse(
                product_id=p.id,
                sku=p.sku,
                name=p.name,
                category=p.category.name.lower() if p.category else "produce",
                unit_cost=p.unit_cost,
                unit_price=p.unit_price,
                shelf_life_days=p.shelf_life_days,
                safety_stock=p.safety_stock,
                current_stock=stock,
                is_active=p.is_active,
            )
        )

    all_masters = (
        db.query(MasterProduct)
        .filter(MasterProduct.is_active.is_(True))
        .order_by(MasterProduct.id.asc())
        .all()
    )
    available = [
        serialize_master_product(mp)
        for mp in all_masters
        if mp.sku.strip().upper() not in assigned_skus
    ]

    return BranchCatalogOverviewResponse(
        store_id=store.id,
        store_name=store.name,
        assigned_items=assigned_items,
        available_master_items=available,
    )


def add_master_product_to_branch(
    db: Session,
    store: Store,
    master_product_id: int,
) -> BranchCatalogItemResponse:
    ensure_master_catalog_seeded(db)
    mp = (
        db.query(MasterProduct)
        .filter(
            MasterProduct.id == master_product_id,
            MasterProduct.is_active.is_(True),
        )
        .first()
    )
    if not mp:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Master product #{master_product_id} not found.",
        )

    mp_sku = _canonical_sku(mp.sku)
    candidate_skus = [mp_sku, f"{mp_sku}-S{store.id}"]
    existing = (
        db.query(Product)
        .filter(
            Product.store_id == store.id,
            func.upper(Product.sku).in_(candidate_skus),
        )
        .first()
    )
    if existing:
        if existing.is_active:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"SKU '{mp.sku}' is already active in branch #{store.id}.",
            )
        existing.is_active = True
        existing.name = mp.name
        existing.category_id = mp.category_id
        existing.unit_cost = mp.unit_cost
        existing.unit_price = mp.unit_price
        existing.shelf_life_days = mp.shelf_life_days
        existing.safety_stock = mp.safety_stock
        db.commit()
        db.refresh(existing)
        stock = sum(b.remaining_quantity for b in existing.batches if b.remaining_quantity > 0)
        return BranchCatalogItemResponse(
            product_id=existing.id,
            sku=existing.sku,
            name=existing.name,
            category=existing.category.name.lower() if existing.category else "produce",
            unit_cost=existing.unit_cost,
            unit_price=existing.unit_price,
            shelf_life_days=existing.shelf_life_days,
            safety_stock=existing.safety_stock,
            current_stock=stock,
            is_active=True,
        )

    prod = Product(
        store_id=store.id,
        category_id=mp.category_id,
        sku=mp.sku,
        name=mp.name,
        unit_cost=mp.unit_cost,
        unit_price=mp.unit_price,
        shelf_life_days=mp.shelf_life_days,
        safety_stock=mp.safety_stock,
        is_perishable=mp.is_perishable,
        is_active=True,
    )
    db.add(prod)
    db.commit()
    db.refresh(prod)
    return BranchCatalogItemResponse(
        product_id=prod.id,
        sku=prod.sku,
        name=prod.name,
        category=prod.category.name.lower() if prod.category else "produce",
        unit_cost=prod.unit_cost,
        unit_price=prod.unit_price,
        shelf_life_days=prod.shelf_life_days,
        safety_stock=prod.safety_stock,
        current_stock=0,
        is_active=True,
    )


def remove_product_from_branch(db: Session, store_id: int, product_id: int) -> None:
    prod = (
        db.query(Product)
        .filter(Product.id == product_id, Product.store_id == store_id)
        .first()
    )
    if not prod:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Product #{product_id} not found in branch #{store_id}.",
        )

    has_history = any([
        db.query(OrderItem.id).filter(OrderItem.product_id == product_id).first() is not None,
        db.query(WasteLog.id).filter(WasteLog.product_id == product_id).first() is not None,
        db.query(ProductBatch.id).filter(ProductBatch.product_id == product_id).first() is not None,
        db.query(InventorySnapshot.id).filter(InventorySnapshot.product_id == product_id).first() is not None,
        db.query(DismissedRecommendation.id).filter(DismissedRecommendation.product_id == product_id).first() is not None,
        db.query(ModelFeedback.id).filter(ModelFeedback.product_id == product_id).first() is not None,
    ])
    if has_history:
        prod.is_active = False
    else:
        db.delete(prod)
    db.commit()


def delete_branch(db: Session, store_id: int) -> None:
    """Deletes a store branch and cleans up all associated records and branch staff."""
    store = db.query(Store).filter(Store.id == store_id).first()
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Branch #{store_id} not found.",
        )

    store_count = db.query(func.count(Store.id)).scalar() or 0
    if store_count <= 1:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Cannot delete the last remaining branch.",
        )

    product_ids = [
        p_id for (p_id,) in db.query(Product.id).filter(Product.store_id == store_id).all()
    ]
    order_ids = [
        o_id
        for (o_id,) in db.query(ReplenishmentOrder.id)
        .filter(ReplenishmentOrder.store_id == store_id)
        .all()
    ]
    thread_ids = [
        t_id for (t_id,) in db.query(ChatThread.id).filter(ChatThread.store_id == store_id).all()
    ]
    branch_user_ids = [
        u_id
        for (u_id,) in db.query(User.id)
        .filter(User.store_id == store_id, func.lower(User.role) != "admin")
        .all()
    ]

    db.query(AlertAction).filter(AlertAction.store_id == store_id).delete(synchronize_session=False)
    db.query(Notification).filter(Notification.store_id == store_id).delete(synchronize_session=False)
    db.query(ModelFeedback).filter(ModelFeedback.store_id == store_id).delete(synchronize_session=False)
    db.query(DismissedRecommendation).filter(DismissedRecommendation.store_id == store_id).delete(
        synchronize_session=False
    )
    db.query(WasteLog).filter(WasteLog.store_id == store_id).delete(synchronize_session=False)
    db.query(DailyExogenous).filter(DailyExogenous.store_id == store_id).delete(
        synchronize_session=False
    )

    if order_ids:
        db.query(OrderItem).filter(OrderItem.order_id.in_(order_ids)).delete(
            synchronize_session=False
        )
        db.query(ReplenishmentOrder).filter(ReplenishmentOrder.id.in_(order_ids)).delete(
            synchronize_session=False
        )

    if product_ids:
        db.query(AlertAction).filter(
            AlertAction.batch_id.in_(
                db.query(ProductBatch.id).filter(ProductBatch.product_id.in_(product_ids))
            )
        ).delete(synchronize_session=False)
        db.query(Notification).filter(
            Notification.batch_id.in_(
                db.query(ProductBatch.id).filter(ProductBatch.product_id.in_(product_ids))
            )
        ).delete(synchronize_session=False)
        db.query(OrderItem).filter(OrderItem.product_id.in_(product_ids)).delete(
            synchronize_session=False
        )
        db.query(ProductBatch).filter(ProductBatch.product_id.in_(product_ids)).delete(
            synchronize_session=False
        )
        db.query(InventorySnapshot).filter(InventorySnapshot.product_id.in_(product_ids)).delete(
            synchronize_session=False
        )
        db.query(WasteLog).filter(WasteLog.product_id.in_(product_ids)).delete(
            synchronize_session=False
        )
        db.query(ModelFeedback).filter(ModelFeedback.product_id.in_(product_ids)).delete(
            synchronize_session=False
        )
        db.query(DismissedRecommendation).filter(
            DismissedRecommendation.product_id.in_(product_ids)
        ).delete(synchronize_session=False)
        db.query(Product).filter(Product.id.in_(product_ids)).delete(synchronize_session=False)

    if thread_ids:
        db.query(ChatMessage).filter(ChatMessage.thread_id.in_(thread_ids)).delete(
            synchronize_session=False
        )
        db.query(ChatParticipant).filter(ChatParticipant.thread_id.in_(thread_ids)).delete(
            synchronize_session=False
        )
        db.query(ChatThread).filter(ChatThread.id.in_(thread_ids)).delete(
            synchronize_session=False
        )

    db.query(Broadcast).filter(Broadcast.target_store_id == store_id).delete(
        synchronize_session=False
    )

    if branch_user_ids:
        db.query(ChatParticipant).filter(ChatParticipant.user_id.in_(branch_user_ids)).delete(
            synchronize_session=False
        )
        db.query(ChatMessage).filter(ChatMessage.sender_user_id.in_(branch_user_ids)).update(
            {ChatMessage.sender_user_id: None}, synchronize_session=False
        )
        db.query(AlertAction).filter(AlertAction.user_id.in_(branch_user_ids)).update(
            {AlertAction.user_id: None}, synchronize_session=False
        )
        db.query(ChatThread).filter(ChatThread.created_by_user_id.in_(branch_user_ids)).update(
            {ChatThread.created_by_user_id: None}, synchronize_session=False
        )
        db.query(User).filter(User.id.in_(branch_user_ids)).delete(synchronize_session=False)

    db.delete(store)
    db.commit()
