"""
app/services/stock_service.py
Single Source of Truth helper for product current_stock calculation across
Catalog, Reorder Replenishment, and Spoilage Alerts.
"""
from sqlalchemy.orm import Session

from app.models.models import InventorySnapshot, Product


def compute_product_current_stock(db: Session, product: Product) -> int:
    """
    Computes exact real-time stock for [product] by summing all active
    ProductBatch remaining quantities. Falls back to the latest
    InventorySnapshot closing_stock only when the product has no batches.
    """
    active_batches = [b for b in (product.batches or []) if b.remaining_quantity > 0]
    stock = sum(b.remaining_quantity for b in active_batches)
    if stock == 0 and not product.batches:
        latest_snap = (
            db.query(InventorySnapshot)
            .filter(InventorySnapshot.product_id == product.id)
            .order_by(InventorySnapshot.snapshot_date.desc())
            .first()
        )
        stock = latest_snap.closing_stock if latest_snap else 0
    return int(stock)
