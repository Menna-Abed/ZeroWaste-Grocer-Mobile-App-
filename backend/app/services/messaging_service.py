"""
app/services/messaging_service.py
Business logic, strict multi-tier group RBAC & branch isolation, idempotent
branch-group seeders, legacy circular migration, and WebSocket support.
"""
from datetime import datetime, timedelta
from typing import Any, Dict, List, Optional, Set, Tuple
from fastapi import HTTPException, WebSocket, status
from sqlalchemy.orm import Session

from app.core.security import (
    get_user_assigned_stores,
    normalize_role,
    verify_branch_access,
)
from app.models.models import ChatMessage, ChatParticipant, ChatThread, Store, User
from app.schemas.api_schemas import (
    ChatMessageResponse,
    ChatParticipantSummary,
    ChatThreadResponse,
)

TIER_CLERKS = "CLERKS"
TIER_AUDITORS = "AUDITORS"
TIER_MASTER = "MASTER"
TIER_ADMIN_MANAGER = "ADMIN_MANAGER"
GROUP_TIERS: Tuple[str, ...] = (TIER_MASTER, TIER_ADMIN_MANAGER, TIER_CLERKS, TIER_AUDITORS)
VALID_GROUP_TIERS: Set[str] = set(GROUP_TIERS)
LEGACY_MANAGERS_GROUP_KEY = "managers_group"


class ThreadConnectionManager:
    """In-memory WebSocket connection registry per thread (single-worker support)."""

    def __init__(self) -> None:
        self._connections: Dict[int, List[WebSocket]] = {}

    async def connect(self, thread_id: int, websocket: WebSocket) -> None:
        await websocket.accept()
        self._connections.setdefault(thread_id, []).append(websocket)

    def disconnect(self, thread_id: int, websocket: WebSocket) -> None:
        conns = self._connections.get(thread_id)
        if not conns:
            return
        if websocket in conns:
            conns.remove(websocket)
        if not conns:
            self._connections.pop(thread_id, None)

    async def broadcast(self, thread_id: int, payload: Dict[str, Any]) -> None:
        conns = list(self._connections.get(thread_id, []))
        if not conns:
            return
        stale: List[WebSocket] = []
        for ws in conns:
            try:
                await ws.send_json(payload)
            except Exception:
                stale.append(ws)
        for ws in stale:
            self.disconnect(thread_id, ws)


ws_connection_manager = ThreadConnectionManager()


def branch_group_key(store_id: int, tier: str) -> str:
    return f"branch_{store_id}_{tier.lower()}"


def _tier_title(store_name: str, tier: str) -> str:
    if tier == TIER_ADMIN_MANAGER:
        return f"{store_name} — Manager & Admin"
    if tier == TIER_CLERKS:
        return f"{store_name} — Clerks Group"
    if tier == TIER_AUDITORS:
        return f"{store_name} — Auditors Group"
    return f"{store_name} — Master Group"


def _tier_subtitle(store_name: Optional[str], tier: Optional[str]) -> str:
    branch_label = store_name or "Branch"
    if tier == TIER_ADMIN_MANAGER:
        return f"{branch_label} • Private: Store Manager & Enterprise Admin"
    if tier == TIER_CLERKS:
        return f"{branch_label} • Store Manager & Clerks"
    if tier == TIER_AUDITORS:
        return f"{branch_label} • Store Manager & Auditors"
    return f"{branch_label} • Admin, Manager, Clerks & Auditors"


def is_user_eligible_for_thread(actor: User, thread: ChatThread) -> bool:
    """
    Strictly enforces multi-tier branch group & private channel visibility:
    - ADMIN_MANAGER: Enterprise Admin + Store Manager of the exact branch (private).
    - CLERKS: Store Manager + Clerks of the exact branch.
    - AUDITORS: Store Manager + Auditors of the exact branch.
    - MASTER: Enterprise Admin + Store Manager + Clerks + Auditors of the exact branch.
    Legacy DIRECT and managers_group threads are excluded from active access.
    """
    if (
        not actor.is_active
        or thread.thread_type != "GROUP"
        or thread.store_id is None
        or thread.group_tier not in VALID_GROUP_TIERS
    ):
        return False

    role = normalize_role(actor.role)
    if thread.group_tier == TIER_ADMIN_MANAGER:
        if role == "admin":
            return True
        return role == "manager" and actor.store_id == thread.store_id

    if thread.group_tier == TIER_MASTER:
        if role == "admin":
            return True
        return role in {"manager", "clerk", "auditor"} and actor.store_id == thread.store_id

    if thread.group_tier == TIER_CLERKS:
        return role in {"manager", "clerk"} and actor.store_id == thread.store_id

    if thread.group_tier == TIER_AUDITORS:
        return role in {"manager", "auditor"} and actor.store_id == thread.store_id

    return False


def resolve_user_from_claims(db: Session, current_user: Dict[str, Any]) -> User:
    """
    Resolves the authenticated JWT claims to a persisted DB User and enforces
    non-admin branch assignment rules.
    """
    raw_role = current_user.get("role_id") or current_user.get("role", "")
    canonical_role = normalize_role(str(raw_role))
    assigned = get_user_assigned_stores(current_user)

    user: Optional[User] = None
    raw_id = current_user.get("id") or current_user.get("sub")
    if raw_id is not None and str(raw_id).isdigit():
        user = db.query(User).filter(User.id == int(str(raw_id))).first()

    if user is None:
        lookup_email = str(current_user.get("email") or current_user.get("sub") or "").strip()
        if lookup_email:
            user = (
                db.query(User)
                .filter((User.email == lookup_email) | (User.username == lookup_email))
                .first()
            )

    if canonical_role != "admin" and not assigned and (user is None or user.store_id is None):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="User has no branch assignment.",
        )

    if user is None or not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authenticated user record not found.",
        )

    return user


def _sync_thread_participants(db: Session, thread: ChatThread, active_users: List[User]) -> None:
    """Ensures ChatParticipant rows match eligible active users with zero duplicates."""
    eligible_ids = {u.id for u in active_users if is_user_eligible_for_thread(u, thread)}
    existing_parts = (
        db.query(ChatParticipant)
        .filter(ChatParticipant.thread_id == thread.id)
        .all()
    )
    existing_by_user: Dict[int, ChatParticipant] = {}
    for part in existing_parts:
        if part.user_id in existing_by_user or part.user_id not in eligible_ids:
            db.delete(part)
        else:
            existing_by_user[part.user_id] = part

    for uid in eligible_ids:
        if uid not in existing_by_user:
            db.add(ChatParticipant(thread_id=thread.id, user_id=uid, last_read_at=None))


def ensure_branch_groups_for_store(
    db: Session,
    store: Store,
    active_users: Optional[List[User]] = None,
) -> Dict[str, ChatThread]:
    """
    Idempotently creates or updates the 3 tier group threads (Master, Clerks, Auditors)
    for [store] and syncs participant memberships.
    """
    if active_users is None:
        active_users = db.query(User).filter(User.is_active.is_(True)).all()

    admin_user = next(
        (u for u in active_users if normalize_role(u.role) == "admin"),
        None,
    )
    now = datetime.utcnow()
    result: Dict[str, ChatThread] = {}

    for tier in GROUP_TIERS:
        key = branch_group_key(store.id, tier)
        title = _tier_title(store.name, tier)
        thread = db.query(ChatThread).filter(ChatThread.group_key == key).first()
        if thread is None:
            thread = (
                db.query(ChatThread)
                .filter(
                    ChatThread.thread_type == "GROUP",
                    ChatThread.store_id == store.id,
                    ChatThread.group_tier == tier,
                )
                .first()
            )

        if thread is None:
            thread = ChatThread(
                thread_type="GROUP",
                group_key=key,
                group_tier=tier,
                title=title,
                store_id=store.id,
                created_by_user_id=admin_user.id if admin_user else None,
                created_at=now - timedelta(days=1),
                updated_at=now,
            )
            db.add(thread)
            db.flush()
        else:
            thread.thread_type = "GROUP"
            thread.group_key = key
            thread.group_tier = tier
            thread.store_id = store.id
            thread.title = title

        _sync_thread_participants(db, thread, active_users)
        result[tier] = thread

    db.flush()
    return result


def sync_user_branch_group_memberships(db: Session, user: User) -> None:
    """Updates a user's memberships across all branch group threads after role/branch edits."""
    stores = db.query(Store).order_by(Store.id.asc()).all()
    active_users = db.query(User).filter(User.is_active.is_(True)).all()
    for store in stores:
        ensure_branch_groups_for_store(db, store, active_users=active_users)

    all_tier_threads = (
        db.query(ChatThread)
        .filter(ChatThread.thread_type == "GROUP", ChatThread.group_tier.in_(GROUP_TIERS))
        .all()
    )
    for thread in all_tier_threads:
        existing = (
            db.query(ChatParticipant)
            .filter(ChatParticipant.thread_id == thread.id, ChatParticipant.user_id == user.id)
            .first()
        )
        if is_user_eligible_for_thread(user, thread):
            if existing is None:
                db.add(ChatParticipant(thread_id=thread.id, user_id=user.id, last_read_at=None))
        elif existing is not None:
            db.delete(existing)


def _migrate_legacy_circulars_if_needed(
    db: Session,
    master_thread: ChatThread,
    legacy_circulars: List[ChatMessage],
) -> bool:
    """
    Copies historical circulars from the legacy managers_group thread into an
    empty Branch Master Group without modifying or deleting historical rows.
    """
    if not legacy_circulars:
        return False
    existing_count = (
        db.query(ChatMessage).filter(ChatMessage.thread_id == master_thread.id).count()
    )
    if existing_count > 0:
        return False

    for orig in legacy_circulars:
        db.add(
            ChatMessage(
                thread_id=master_thread.id,
                sender_user_id=orig.sender_user_id,
                body=orig.body,
                is_circular=True,
                created_at=orig.created_at,
            )
        )
    master_thread.updated_at = max(
        master_thread.updated_at, legacy_circulars[-1].created_at
    )
    return True


def _seed_tier_starter_messages_if_empty(
    db: Session,
    store: Store,
    tier_threads: Dict[str, ChatThread],
    active_users: List[User],
) -> None:
    """Group channels start clean and empty so users send real-time messages dynamically."""
    return


def ensure_default_threads_and_seed(db: Session) -> List[ChatThread]:
    """
    Idempotently initializes the 4 multi-tier branch group threads per branch
    (Master Group, Manager & Admin, Clerks Group, Auditors Group) with no pre-seeded messages.
    """
    stores = db.query(Store).order_by(Store.id.asc()).all()
    active_users = db.query(User).filter(User.is_active.is_(True)).all()

    created_threads: List[ChatThread] = []
    for store in stores:
        tier_threads = ensure_branch_groups_for_store(
            db, store, active_users=active_users
        )
        created_threads.extend(tier_threads.values())

    db.commit()
    return created_threads


def verify_thread_access(
    db: Session,
    current_user: Dict[str, Any],
    actor: User,
    thread_id: int,
) -> Tuple[ChatThread, ChatParticipant]:
    """Verifies tier eligibility, branch isolation, and participant membership."""
    thread = db.query(ChatThread).filter(ChatThread.id == thread_id).first()
    if thread is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Thread {thread_id} not found.",
        )

    if thread.thread_type != "GROUP" or thread.group_tier not in VALID_GROUP_TIERS:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Access denied: direct 1-to-1 and legacy threads are disabled.",
        )

    actor_role = normalize_role(actor.role)
    if actor_role != "admin" and thread.store_id is not None:
        verify_branch_access(current_user, thread.store_id)

    if not is_user_eligible_for_thread(actor, thread):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Access denied: your role or branch is not authorized for this group.",
        )

    participant = (
        db.query(ChatParticipant)
        .filter(ChatParticipant.thread_id == thread.id, ChatParticipant.user_id == actor.id)
        .first()
    )
    if participant is None:
        participant = ChatParticipant(
            thread_id=thread.id,
            user_id=actor.id,
            last_read_at=None,
        )
        db.add(participant)
        db.commit()
        db.refresh(participant)

    return thread, participant


def serialize_thread(
    db: Session,
    thread: ChatThread,
    actor: User,
    participant: ChatParticipant,
) -> ChatThreadResponse:
    participants = (
        db.query(ChatParticipant)
        .filter(ChatParticipant.thread_id == thread.id)
        .all()
    )
    seen_uids: Set[int] = set()
    participant_summaries: List[ChatParticipantSummary] = []
    for part in participants:
        if part.user_id in seen_uids:
            continue
        u = db.query(User).filter(User.id == part.user_id, User.is_active.is_(True)).first()
        if not u or not is_user_eligible_for_thread(u, thread):
            continue
        seen_uids.add(u.id)
        participant_summaries.append(
            ChatParticipantSummary(
                user_id=str(u.id),
                name=u.full_name,
                role=normalize_role(u.role),
                store_id=u.store_id,
            )
        )

    store_name: Optional[str] = None
    if thread.store_id is not None:
        store = db.query(Store).filter(Store.id == thread.store_id).first()
        if store:
            store_name = store.name

    last_msg = (
        db.query(ChatMessage)
        .filter(ChatMessage.thread_id == thread.id)
        .order_by(ChatMessage.created_at.desc(), ChatMessage.id.desc())
        .first()
    )
    last_sender_name: Optional[str] = None
    if last_msg and last_msg.sender_user_id:
        sender = db.query(User).filter(User.id == last_msg.sender_user_id).first()
        if sender:
            last_sender_name = sender.full_name

    unread_query = db.query(ChatMessage).filter(
        ChatMessage.thread_id == thread.id,
        (ChatMessage.sender_user_id.is_(None)) | (ChatMessage.sender_user_id != actor.id),
    )
    if participant.last_read_at is not None:
        unread_query = unread_query.filter(ChatMessage.created_at > participant.last_read_at)
    unread_count = unread_query.count()

    return ChatThreadResponse(
        id=thread.id,
        thread_type="GROUP",
        group_key=thread.group_key,
        group_tier=thread.group_tier,
        title=thread.title,
        subtitle=_tier_subtitle(store_name, thread.group_tier),
        store_id=thread.store_id,
        store_name=store_name,
        unread_count=unread_count,
        last_message=last_msg.body if last_msg else None,
        last_message_sender=last_sender_name,
        last_message_at=last_msg.created_at.isoformat() if last_msg else thread.updated_at.isoformat(),
        last_message_is_circular=last_msg.is_circular if last_msg else False,
        participants=participant_summaries,
    )


def serialize_message(db: Session, msg: ChatMessage, actor: User) -> ChatMessageResponse:
    sender = (
        db.query(User).filter(User.id == msg.sender_user_id).first()
        if msg.sender_user_id
        else None
    )
    sender_name = sender.full_name if sender else "System"
    sender_role = normalize_role(sender.role) if sender else "admin"
    return ChatMessageResponse(
        id=msg.id,
        thread_id=msg.thread_id,
        sender_id=str(msg.sender_user_id or ""),
        sender_name=sender_name,
        sender_role=sender_role,
        body=msg.body,
        is_circular=msg.is_circular,
        created_at=msg.created_at.isoformat(),
        is_mine=(msg.sender_user_id == actor.id),
    )


def post_clerk_markdown_task(
    db: Session,
    store_id: int,
    product_name: str,
    batch_id: str,
    discount_pct: float,
) -> Optional[Dict[str, Any]]:
    """
    Posts an automated operational task message into the branch's Clerks Group
    when a Store Manager accepts a spoilage markdown alert.
    Returns broadcast metadata (thread_id, payload) or None if store not found.
    """
    store = db.query(Store).filter(Store.id == store_id).first()
    if store is None:
        return None

    tier_threads = ensure_branch_groups_for_store(db, store)
    clerks_thread = tier_threads.get(TIER_CLERKS)
    if clerks_thread is None:
        return None

    pct_int = int(round(discount_pct * 100))
    now = datetime.utcnow()
    task_body = (
        f"🚨 Task: Re-price {product_name} (Batch {batch_id}) with a "
        f"{pct_int}% markdown. Move to front shelves."
    )
    msg = ChatMessage(
        thread_id=clerks_thread.id,
        sender_user_id=None,
        body=task_body,
        is_circular=False,
        created_at=now,
    )
    db.add(msg)
    clerks_thread.updated_at = now
    db.flush()

    payload = {
        "id": msg.id,
        "thread_id": clerks_thread.id,
        "sender_id": "",
        "sender_name": "System",
        "sender_role": "admin",
        "body": msg.body,
        "is_circular": False,
        "created_at": msg.created_at.isoformat(),
        "is_mine": False,
    }
    return {"thread_id": clerks_thread.id, "payload": payload}
