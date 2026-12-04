"""
app/db/seed_users.py
Shared idempotent staff user seeder for ZeroWaste Grocer databases.
"""
from sqlalchemy.orm import Session

from app.core.security import get_password_hash
from app.models.models import User

DEFAULT_USER_SPECS = [
    # Legacy Store #1 & Admin accounts (preserved for existing backend test compatibility)
    {"username": "clerk", "email": "clerk@zerowaste.com", "password": "clerk123", "full_name": "Inventory Clerk", "role": "clerk", "store_id": 1},
    {"username": "auditor", "email": "auditor@zerowaste.com", "password": "auditor123", "full_name": "Inventory Auditor", "role": "auditor", "store_id": 1},
    {"username": "manager", "email": "manager@zerowaste.com", "password": "password123", "full_name": "Store Manager", "role": "manager", "store_id": 1},
    {"username": "admin", "email": "admin@zerowaste.com", "password": "admin123", "full_name": "Enterprise Admin", "role": "admin", "store_id": None},

    # Store #1 (Metro Downtown Branch)
    {"username": "manager1", "email": "manager1@zerowaste.com", "password": "password123", "full_name": "Metro Downtown Manager", "role": "manager", "store_id": 1},
    {"username": "auditor1", "email": "auditor1@zerowaste.com", "password": "password123", "full_name": "Metro Downtown Auditor", "role": "auditor", "store_id": 1},
    {"username": "clerk1", "email": "clerk1@zerowaste.com", "password": "password123", "full_name": "Metro Downtown Clerk", "role": "clerk", "store_id": 1},

    # Store #2 (Suburban Supercenter)
    {"username": "manager2", "email": "manager2@zerowaste.com", "password": "password123", "full_name": "Suburban Supercenter Manager", "role": "manager", "store_id": 2},
    {"username": "auditor2", "email": "auditor2@zerowaste.com", "password": "password123", "full_name": "Suburban Supercenter Auditor", "role": "auditor", "store_id": 2},
    {"username": "clerk2", "email": "clerk2@zerowaste.com", "password": "password123", "full_name": "Suburban Supercenter Clerk", "role": "clerk", "store_id": 2},

    # Store #3 (Harbor Organic Market)
    {"username": "manager3", "email": "manager3@zerowaste.com", "password": "password123", "full_name": "Harbor Organic Manager", "role": "manager", "store_id": 3},
    {"username": "auditor3", "email": "auditor3@zerowaste.com", "password": "password123", "full_name": "Harbor Organic Auditor", "role": "auditor", "store_id": 3},
    {"username": "clerk3", "email": "clerk3@zerowaste.com", "password": "password123", "full_name": "Harbor Organic Clerk", "role": "clerk", "store_id": 3},
]


def seed_default_users(db: Session) -> int:
    """Seeds all default and per-branch staff users idempotently. Returns count inserted."""
    inserted = 0
    for spec in DEFAULT_USER_SPECS:
        existing = (
            db.query(User)
            .filter((User.email == spec["email"]) | (User.username == spec["username"]))
            .first()
        )
        if not existing:
            db.add(
                User(
                    username=spec["username"],
                    email=spec["email"],
                    hashed_password=get_password_hash(spec["password"]),
                    full_name=spec["full_name"],
                    role=spec["role"],
                    store_id=spec["store_id"],
                )
            )
            inserted += 1
    db.commit()
    return inserted
