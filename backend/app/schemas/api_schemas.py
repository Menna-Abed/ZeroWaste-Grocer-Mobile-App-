"""
app/schemas/api_schemas.py
Pydantic v2 schemas for ZeroWaste Grocer REST API Contract.
"""
from datetime import date
from typing import Optional, List, Dict, Any, Union
from pydantic import BaseModel, Field

# 1. Auth Schemas
class LoginRequest(BaseModel):
    email: str
    password: str

class UserResponse(BaseModel):
    id: str
    name: str
    username: Optional[str] = None
    email: Optional[str] = None
    avatar_url: Optional[str] = None
    role: str
    role_id: Optional[str] = None
    store_id: Optional[int] = None
    branch_id: Optional[int] = None
    assigned_stores: List[int] = Field(default_factory=list)

class UpdateProfileRequest(BaseModel):
    full_name: Optional[str] = None
    username: Optional[str] = None
    email: Optional[str] = None
    avatar_url: Optional[str] = None

class UploadAvatarRequest(BaseModel):
    filename: str
    data_base64: str
    content_type: Optional[str] = None

class ChangePasswordRequest(BaseModel):
    current_password: str
    new_password: str
    confirm_password: Optional[str] = None

class LoginResponse(BaseModel):
    token: str
    user: UserResponse

# 2. Store Schemas
class StoreCreateRequest(BaseModel):
    name: str
    location: str
    lat: float = 0.0
    lon: float = 0.0

class StoreResponse(BaseModel):
    id: int
    name: str
    location: str

# 3. Inventory & Batches Schemas
class ProductResponse(BaseModel):
    id: int
    sku: str
    name: str
    category: str
    unit_cost: float
    unit_price: float
    shelf_life_days: int
    safety_stock: int
    current_stock: int

class InventoryResponse(BaseModel):
    store_id: int
    store_name: str
    items: List[ProductResponse]

class BatchResponse(BaseModel):
    id: str
    product_id: int
    received_date: str
    expiration_date: str
    remaining_qty: int
    discount_pct: float
    days_to_expiry: Optional[int] = None

class AuditEntrySchema(BaseModel):
    product_id: int
    on_hand_qty: int = Field(..., ge=0, description="Physical on-hand quantity cannot be negative")
    spoiled_qty: int = Field(..., ge=0, description="Spoiled quantity cannot be negative")

class AuditSubmitRequest(BaseModel):
    store_id: int
    entries: List[AuditEntrySchema]

class AuditSubmitResponse(BaseModel):
    status: str = "success"
    updated_count: int
    message: str

# 4. Replenishment Schemas
class XaiDriverSchema(BaseModel):
    label: str
    impact_pct: float

class RecommendationItemSchema(BaseModel):
    product_id: int
    product_name: str
    category: str
    current_stock: int
    safety_stock: int
    predicted_demand: int
    recommended_qty: int
    approved_qty: int
    status: str = "pending"
    xai_reason: str
    xai_drivers: List[XaiDriverSchema]
    sigma_e: Optional[float] = None
    sigma_source: Optional[str] = None
    approved: bool = False

class RecommendationsResponse(BaseModel):
    store_id: int
    target_date: str
    total_items: int
    items: List[RecommendationItemSchema]

class ApprovalItemSchema(BaseModel):
    product_id: int
    final_qty: int
    override_reason: Optional[str] = None

class ApprovalRequest(BaseModel):
    store_id: int
    items: List[ApprovalItemSchema]

class ApprovalResponse(BaseModel):
    status: str = "success"
    order_id: int
    approved_items_count: int
    total_units: int

class DismissRecommendationRequest(BaseModel):
    store_id: int
    product_id: int
    target_date: Optional[str] = None

class DismissRecommendationResponse(BaseModel):
    status: str = "dismissed"
    store_id: int
    product_id: int
    target_date: str

class CustomOrderRequest(BaseModel):
    store_id: int
    product_id: int
    quantity: int = Field(..., gt=0, description="Order quantity must be greater than 0")
    notes: Optional[str] = None

class ApprovedOrderItemResponse(BaseModel):
    order_id: int
    product_id: int
    product_name: str
    category: str
    quantity: int
    order_date: str
    delivery_date: str
    status: str
    reason: str
    is_manual: bool = False

class ApprovedOrdersResponse(BaseModel):
    store_id: int
    total_items: int
    items: List[ApprovedOrderItemResponse]

# 5. Alerts & Markdowns Schemas
class AlertResponse(BaseModel):
    id: str
    batch_id: Optional[str] = None
    product_id: int
    product_name: str
    days_to_expiry: int
    remaining_qty: int
    current_stock: Optional[int] = None
    predicted_demand: int
    suggested_discount_pct: float
    status: str = "open"
    applied_discount_pct: Optional[float] = None

class AlertsListResponse(BaseModel):
    store_id: int
    active_alerts_count: int
    units_at_risk: int
    items: List[AlertResponse]

class MarkdownActionRequest(BaseModel):
    alert_id: str
    action: str  # "accept" | "dismiss"

class MarkdownActionResponse(BaseModel):
    status: str = "success"
    alert_id: str
    current_discount_pct: float
    message: str

# 6. Analytics & Dashboard Schemas
class WasteMetricsResponse(BaseModel):
    units_at_risk: int
    projected_exposure: float
    pending_orders: int
    kg_saved: float
    co2_saved: float

class SalesPointResponse(BaseModel):
    date: str
    actual: float
    predicted: float

class CategoryWasteResponse(BaseModel):
    category: str
    units: int

# 7. Level 3 Notification & Dismiss Schemas
class NotificationSchema(BaseModel):
    id: int
    store_id: int
    type: str
    title: str
    body: str
    batch_id: Optional[str] = None
    created_at: str
    is_read: bool

class NotificationListResponse(BaseModel):
    items: List[NotificationSchema]
    unread_count: int

class NotificationReadResponse(BaseModel):
    id: int
    is_read: bool

class DismissAlertResponse(BaseModel):
    batch_id: str
    dismissed_until: str
    status: str

class RunJobResponse(BaseModel):
    stores_processed: int
    alerts_found: int
    notifications_created: int
    skipped_duplicates: int
    skipped_dismissed: int

# 8. Phase 3: Incoming Batches (Clerk)
class IncomingBatchRequest(BaseModel):
    product_id: int
    batch_id: str
    quantity: int = Field(gt=0, description="Quantity must be greater than 0")
    expiration_date: date

class IncomingBatchResponse(BaseModel):
    status: str = "success"
    batch_id: str
    product_id: int
    product_name: str
    store_id: int
    quantity: int
    expiration_date: str
    current_stock: int
    message: str

# 9. Phase 3 & Group 4: Admin Branch Control Hub, Staff & Master Catalog
class BranchManagerInfo(BaseModel):
    id: Optional[int] = None
    username: Optional[str] = None
    full_name: Optional[str] = None
    email: Optional[str] = None

class GeneratedCredentialResponse(BaseModel):
    role: str
    username: str
    email: str
    default_password: str
    full_name: str

class BranchDetailResponse(BaseModel):
    id: int
    name: str
    location: str
    lat: float = 0.0
    lon: float = 0.0
    manager: Optional[BranchManagerInfo] = None
    staff_count: int = 0
    product_count: int = 0
    active_stock: int = 0
    generated_accounts: List[GeneratedCredentialResponse] = Field(default_factory=list)

class CustomStaffCreateItem(BaseModel):
    full_name: str
    email: str
    password: str = Field(min_length=4)
    role: str

class BranchCreateRequest(BaseModel):
    name: str
    location: str
    lat: float = 0.0
    lon: float = 0.0
    manager_id: Optional[int] = None
    seed_default_catalog: bool = True
    custom_staff: List[CustomStaffCreateItem] = Field(default_factory=list)

class StaffUserResponse(BaseModel):
    id: int
    username: str
    email: str
    full_name: str
    role: str
    store_id: Optional[int] = None
    store_name: Optional[str] = None
    is_active: bool = True

class CreateStaffUserRequest(BaseModel):
    full_name: str
    email: str
    password: str = Field(min_length=4)
    role: str
    store_id: Optional[int] = None
    username: Optional[str] = None

class UpdateUserAssignmentRequest(BaseModel):
    role: Optional[str] = None
    store_id: Optional[int] = None
    full_name: Optional[str] = None
    email: Optional[str] = None
    username: Optional[str] = None
    password: Optional[str] = Field(default=None, min_length=4)

class MasterProductResponse(BaseModel):
    id: int
    sku: str
    name: str
    category: str
    unit_cost: float
    unit_price: float
    shelf_life_days: int
    safety_stock: int
    is_perishable: bool = True
    is_active: bool = True

class CreateMasterProductRequest(BaseModel):
    sku: str
    name: str
    category: str
    unit_cost: float = Field(gt=0)
    unit_price: float = Field(gt=0)
    shelf_life_days: int = Field(ge=1)
    safety_stock: int = Field(ge=1)

class UpdateMasterProductRequest(BaseModel):
    sku: str
    name: str
    category: str
    unit_cost: float = Field(gt=0)
    unit_price: float = Field(gt=0)
    shelf_life_days: int = Field(ge=1)
    safety_stock: int = Field(ge=1)

class BranchCatalogItemResponse(BaseModel):
    product_id: int
    sku: str
    name: str
    category: str
    unit_cost: float
    unit_price: float
    shelf_life_days: int
    safety_stock: int
    current_stock: int
    is_active: bool = True

class AssignBranchProductRequest(BaseModel):
    master_product_id: int

class BranchCatalogOverviewResponse(BaseModel):
    store_id: int
    store_name: str
    assigned_items: List[BranchCatalogItemResponse]
    available_master_items: List[MasterProductResponse]

class StoreGlobalSummary(BaseModel):
    store_id: int
    store_name: str
    location: str
    product_count: int
    total_stock: int
    financial_loss: float

class GlobalAnalyticsResponse(BaseModel):
    total_stores: int
    total_products: int
    total_active_stock: int
    total_spoilage_units: int
    total_financial_loss: float
    total_diverted_kg: float
    stores: List[StoreGlobalSummary]

# 10. Group 3 / Phase 1: Multi-Tier Branch Group Messaging System
class ChatParticipantSummary(BaseModel):
    user_id: str
    name: str
    role: str
    store_id: Optional[int] = None

class ChatMessageResponse(BaseModel):
    id: int
    thread_id: int
    sender_id: str
    sender_name: str
    sender_role: str
    body: str
    is_circular: bool = False
    created_at: str
    is_mine: bool = False

class ChatThreadResponse(BaseModel):
    id: int
    thread_type: str = "GROUP"
    group_key: Optional[str] = None
    group_tier: Optional[str] = None
    title: str
    subtitle: str
    store_id: Optional[int] = None
    store_name: Optional[str] = None
    unread_count: int = 0
    last_message: Optional[str] = None
    last_message_sender: Optional[str] = None
    last_message_at: Optional[str] = None
    last_message_is_circular: bool = False
    participants: List[ChatParticipantSummary] = []

class SendMessageRequest(BaseModel):
    body: str
    is_circular: bool = False

class CircularBroadcastRequest(BaseModel):
    body: str
    store_id: Optional[int] = None

class MarkThreadReadResponse(BaseModel):
    status: str = "ok"
    thread_id: int
    unread_count: int = 0

# 11. Phase 3: AI Ultra Endpoints
class UltraForecastRequest(BaseModel):
    product_id: int
    target_date: Optional[str] = None
    store_id: Optional[int] = None

class UltraForecastResponse(BaseModel):
    product_id: int
    product_name: str
    store_id: int
    target_date: str
    predicted_demand: float
    recommended_order_units: int
    confidence_interval: Dict[str, Any]
    top_drivers: List[Dict[str, Any]]

class UltraFeedbackRequest(BaseModel):
    product_id: int
    feedback_date: Optional[str] = None
    store_id: Optional[int] = None
    predicted_demand: Optional[float] = None
    actual_demand: Optional[float] = None
    spoiled_units: int = 0
    discrepancy: Optional[float] = None
    notes: Optional[str] = None

class UltraFeedbackResponse(BaseModel):
    status: str = "success"
    feedback_id: int
    message: str

