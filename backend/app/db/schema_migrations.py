"""
app/db/schema_migrations.py
Idempotent SQLite schema upgrades so existing databases gain new columns/tables
without requiring destructive drop_all.
"""
from sqlalchemy import text
from sqlalchemy.engine import Engine

from app.db.base import Base


def ensure_group4_schema(target_engine: Engine) -> None:
    """Creates any missing tables and adds schema upgrades idempotently without data loss."""
    Base.metadata.create_all(bind=target_engine)
    with target_engine.begin() as conn:
        cols = [
            row[1]
            for row in conn.execute(text("PRAGMA table_info(products)")).fetchall()
        ]
        if cols and "is_active" not in cols:
            conn.execute(
                text(
                    "ALTER TABLE products ADD COLUMN is_active BOOLEAN NOT NULL DEFAULT 1"
                )
            )

        thread_cols = [
            row[1]
            for row in conn.execute(text("PRAGMA table_info(chat_threads)")).fetchall()
        ]
        if thread_cols and "group_tier" not in thread_cols:
            conn.execute(
                text("ALTER TABLE chat_threads ADD COLUMN group_tier VARCHAR(20)")
            )
        if thread_cols:
            conn.execute(
                text(
                    "CREATE INDEX IF NOT EXISTS ix_chat_threads_group_tier ON chat_threads (group_tier)"
                )
            )

        mp_cols = [
            row[1]
            for row in conn.execute(text("PRAGMA table_info(master_products)")).fetchall()
        ]
        if mp_cols and "is_active" not in mp_cols:
            conn.execute(
                text(
                    "ALTER TABLE master_products ADD COLUMN is_active BOOLEAN NOT NULL DEFAULT 1"
                )
            )

        user_cols = [
            row[1]
            for row in conn.execute(text("PRAGMA table_info(users)")).fetchall()
        ]
        if user_cols and "avatar_url" not in user_cols:
            conn.execute(
                text("ALTER TABLE users ADD COLUMN avatar_url TEXT")
            )
