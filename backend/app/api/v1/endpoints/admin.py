"""
app/api/v1/endpoints/admin.py
System Admin management endpoints: Branch Control Hub, auto-seeding,
staff role/branch assignment, Global Master Catalog, and branch assortment.
"""
from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.core.security import normalize_role, require_roles
from app.db.session import get_db
from app.models.models import Product, ProductBatch, Store, User, WasteLog
from app.schemas.api_schemas import (
    AssignBranchProductRequest,
    BranchCatalogItemResponse,
    BranchCatalogOverviewResponse,
    BranchCreateRequest,
    BranchDetailResponse,
    CreateMasterProductRequest,
    CreateStaffUserRequest,
    GlobalAnalyticsResponse,
    MasterProductResponse,
    StaffUserResponse,
    StoreGlobalSummary,
    UpdateMasterProductRequest,
    UpdateUserAssignmentRequest,
)
from app.services.admin_service import (
    add_master_product_to_branch,
    auto_seed_branch_staff,
    build_branch_detail,
    create_master_product,
    create_staff_user,
    delete_branch,
    delete_master_product,
    delete_staff_user,
    ensure_master_catalog_seeded,
    get_branch_catalog_overview,
    remove_product_from_branch,
    seed_branch_default_catalog,
    serialize_master_product,
    serialize_staff_user,
    sync_user_managers_group_membership,
    update_master_product,
    update_staff_user,
)

router = APIRouter(prefix="/admin", tags=["admin"])


@router.get(
    "/branches",
    response_model=List[BranchDetailResponse],
    status_code=status.HTTP_200_OK,
    summary="List all branches with assigned manager, staff count, and active catalog summary (admin only)",
)
def get_admin_branches(
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    stores = db.query(Store).order_by(Store.id.asc()).all()
    return [build_branch_detail(db, store) for store in stores]


@router.post(
    "/branches",
    response_model=BranchDetailResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Create a new branch, auto-seed Manager/Auditor/Clerk accounts, and optionally seed catalog (admin only)",
)
def create_admin_branch(
    request: BranchCreateRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    name_clean = request.name.strip()
    location_clean = request.location.strip()
    if not name_clean or not location_clean:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Branch name and location cannot be empty.",
        )

    existing_manager: Optional[User] = None
    if request.manager_id:
        user = db.query(User).filter(User.id == request.manager_id).first()
        if not user:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"User with ID {request.manager_id} not found.",
            )
        if normalize_role(user.role) != "manager":
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="User does not have the manager role.",
            )
        if user.store_id is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Manager is already assigned to branch {user.store_id}.",
            )
        existing_manager = user

    new_store = Store(
        name=name_clean,
        location=location_clean,
        lat=request.lat or 0.0,
        lon=request.lon or 0.0,
    )
    db.add(new_store)
    db.flush()

    if existing_manager is not None:
        existing_manager.store_id = new_store.id

    generated_accounts = auto_seed_branch_staff(
        db,
        new_store,
        existing_manager=existing_manager,
        custom_staff=request.custom_staff,
    )

    if request.seed_default_catalog:
        seed_branch_default_catalog(db, new_store.id)

    db.commit()
    db.refresh(new_store)
    return build_branch_detail(db, new_store, generated_accounts=generated_accounts)


@router.delete(
    "/branches/{store_id}",
    status_code=status.HTTP_200_OK,
    summary="Delete a store branch and its associated catalog/staff records (admin only)",
)
def delete_admin_branch(
    store_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    delete_branch(db, store_id)
    return {"status": "deleted", "store_id": store_id}


@router.get(
    "/branches/{store_id}/staff",
    response_model=List[StaffUserResponse],
    status_code=status.HTTP_200_OK,
    summary="List all staff members assigned to a specific branch (admin only)",
)
def get_branch_staff(
    store_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    store = db.query(Store).filter(Store.id == store_id).first()
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Store #{store_id} not found.",
        )

    staff = (
        db.query(User)
        .filter(User.store_id == store_id, User.is_active.is_(True))
        .order_by(User.role.asc(), User.id.asc())
        .all()
    )
    return [serialize_staff_user(u, store.name) for u in staff]


@router.get(
    "/users",
    response_model=List[StaffUserResponse],
    status_code=status.HTTP_200_OK,
    summary="List all active user accounts across branches and Enterprise Admins (admin only)",
)
def list_all_staff_users(
    store_id: Optional[int] = Query(default=None),
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    query = db.query(User).filter(User.is_active.is_(True))
    if store_id is not None:
        query = query.filter(User.store_id == store_id)
    users = query.order_by(User.role.asc(), User.id.asc()).all()
    store_names = {s.id: s.name for s in db.query(Store).all()}
    return [
        serialize_staff_user(
            u,
            store_names.get(u.store_id) if u.store_id is not None else "Global (All Branches)",
        )
        for u in users
    ]


@router.post(
    "/users",
    response_model=StaffUserResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Create a custom staff user assigned to a branch (or Enterprise Admin) and sync group chats (admin only)",
)
def create_branch_staff_user(
    request: CreateStaffUserRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    user = create_staff_user(db, request)
    store = db.query(Store).filter(Store.id == user.store_id).first() if user.store_id is not None else None
    store_name = store.name if store else ("Global (All Branches)" if normalize_role(user.role) == "admin" else None)
    return serialize_staff_user(user, store_name)


@router.patch(
    "/users/{user_id}",
    response_model=StaffUserResponse,
    status_code=status.HTTP_200_OK,
    summary="Update a staff member's profile, credentials, role, or assigned branch (admin only)",
)
def update_user_assignment(
    user_id: int,
    request: UpdateUserAssignmentRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    user = update_staff_user(db, user_id, request)
    store_name = None
    if user.store_id is not None:
        s = db.query(Store).filter(Store.id == user.store_id).first()
        store_name = s.name if s else None
    elif normalize_role(user.role) == "admin":
        store_name = "Global (All Branches)"
    return serialize_staff_user(user, store_name)


@router.delete(
    "/users/{user_id}",
    status_code=status.HTTP_200_OK,
    summary="Deactivate a staff user and remove them from branch group chats (admin only)",
)
def remove_staff_user(
    user_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    delete_staff_user(db, user_id, acting_user_id=current_user.get("id"))
    return {"status": "deleted", "user_id": user_id}


@router.get(
    "/master-catalog",
    response_model=List[MasterProductResponse],
    status_code=status.HTTP_200_OK,
    summary="List all products in the Global Master Catalog (admin only)",
)
def list_master_catalog(
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    masters = ensure_master_catalog_seeded(db)
    return [serialize_master_product(mp) for mp in masters]


@router.post(
    "/master-catalog",
    response_model=MasterProductResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Create a new product SKU in the Global Master Catalog (admin only)",
)
def create_master_catalog_item(
    request: CreateMasterProductRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    mp = create_master_product(db, request)
    return serialize_master_product(mp)


@router.put(
    "/master-catalog/{master_id}",
    response_model=MasterProductResponse,
    status_code=status.HTTP_200_OK,
    summary="Update a Global Master Catalog SKU and propagate core attributes to active branches (admin only)",
)
def update_master_catalog_item(
    master_id: int,
    request: UpdateMasterProductRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    mp = update_master_product(db, master_id, request)
    return serialize_master_product(mp)


@router.delete(
    "/master-catalog/{master_id}",
    status_code=status.HTTP_200_OK,
    summary="Soft-delete a Global Master Catalog SKU (admin only)",
)
def delete_master_catalog_item(
    master_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    delete_master_product(db, master_id)
    return {"status": "deleted", "master_product_id": master_id}


@router.get(
    "/branches/{store_id}/catalog",
    response_model=BranchCatalogOverviewResponse,
    status_code=status.HTTP_200_OK,
    summary="Inspect branch catalog items alongside addable Global Master SKUs (admin only)",
)
def get_branch_catalog(
    store_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    store = db.query(Store).filter(Store.id == store_id).first()
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Store #{store_id} not found.",
        )
    return get_branch_catalog_overview(db, store)


@router.post(
    "/branches/{store_id}/catalog",
    response_model=BranchCatalogItemResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Add a Global Master Catalog SKU to a specific branch assortment (admin only)",
)
def assign_product_to_branch(
    store_id: int,
    request: AssignBranchProductRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    store = db.query(Store).filter(Store.id == store_id).first()
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Store #{store_id} not found.",
        )
    return add_master_product_to_branch(db, store, request.master_product_id)


@router.delete(
    "/branches/{store_id}/catalog/{product_id}",
    status_code=status.HTTP_200_OK,
    summary="Remove or deactivate a product SKU from a branch assortment (admin only)",
)
def remove_branch_product(
    store_id: int,
    product_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    store = db.query(Store).filter(Store.id == store_id).first()
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Store #{store_id} not found.",
        )
    remove_product_from_branch(db, store_id, product_id)
    return {"status": "removed", "store_id": store_id, "product_id": product_id}


@router.get(
    "/analytics/global",
    response_model=GlobalAnalyticsResponse,
    status_code=status.HTTP_200_OK,
    summary="Aggregated enterprise telemetry and branch performance metrics (admin only)",
)
def get_global_analytics(
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    stores = db.query(Store).order_by(Store.id.asc()).all()
    total_stores = len(stores)

    total_products = (
        db.query(func.count(Product.id))
        .filter(Product.is_active.is_(True))
        .scalar()
        or 0
    )
    total_active_stock = (
        db.query(func.sum(ProductBatch.remaining_quantity))
        .join(Product, Product.id == ProductBatch.product_id)
        .filter(Product.is_active.is_(True), ProductBatch.remaining_quantity > 0)
        .scalar()
        or 0
    )

    waste_stats = db.query(
        func.sum(WasteLog.spoiled_quantity),
        func.sum(WasteLog.financial_loss),
    ).first()

    total_spoilage_units = waste_stats[0] or 0 if waste_stats else 0
    total_financial_loss = round(float(waste_stats[1] or 0.0), 2) if waste_stats else 0.0
    total_diverted_kg = round(max(0.0, float(total_active_stock * 0.45)), 1)

    store_summaries = []
    for s in stores:
        p_cnt = (
            db.query(func.count(Product.id))
            .filter(Product.store_id == s.id, Product.is_active.is_(True))
            .scalar()
            or 0
        )
        s_stock = (
            db.query(func.sum(ProductBatch.remaining_quantity))
            .join(Product, Product.id == ProductBatch.product_id)
            .filter(
                Product.store_id == s.id,
                Product.is_active.is_(True),
                ProductBatch.remaining_quantity > 0,
            )
            .scalar()
            or 0
        )
        s_loss = (
            db.query(func.sum(WasteLog.financial_loss))
            .filter(WasteLog.store_id == s.id)
            .scalar()
            or 0.0
        )
        store_summaries.append(
            StoreGlobalSummary(
                store_id=s.id,
                store_name=s.name,
                location=s.location,
                product_count=p_cnt,
                total_stock=s_stock,
                financial_loss=round(float(s_loss), 2),
            )
        )

    return GlobalAnalyticsResponse(
        total_stores=total_stores,
        total_products=total_products,
        total_active_stock=total_active_stock,
        total_spoilage_units=total_spoilage_units,
        total_financial_loss=total_financial_loss,
        total_diverted_kg=total_diverted_kg,
        stores=store_summaries,
    )
