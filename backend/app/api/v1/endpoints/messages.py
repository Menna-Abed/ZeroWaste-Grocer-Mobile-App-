"""
app/api/v1/endpoints/messages.py
Multi-tier branch group messaging REST + optional WebSocket endpoints enforcing
strict role-tier permissions and branch isolation.
"""
from datetime import datetime
from typing import Dict, List, Optional
from fastapi import (
    APIRouter,
    Depends,
    HTTPException,
    Query,
    WebSocket,
    WebSocketDisconnect,
    status,
)
from sqlalchemy.orm import Session

from app.core.security import (
    get_current_user,
    normalize_role,
    require_roles,
    verify_branch_access,
    verify_token,
)
from app.db.session import SessionLocal, get_db
from app.models.models import ChatMessage, ChatParticipant, ChatThread, Store
from app.schemas.api_schemas import (
    ChatMessageResponse,
    ChatThreadResponse,
    CircularBroadcastRequest,
    MarkThreadReadResponse,
    SendMessageRequest,
)
from app.services.messaging_service import (
    TIER_ADMIN_MANAGER,
    TIER_AUDITORS,
    TIER_CLERKS,
    TIER_MASTER,
    VALID_GROUP_TIERS,
    ensure_default_threads_and_seed,
    is_user_eligible_for_thread,
    resolve_user_from_claims,
    serialize_message,
    serialize_thread,
    verify_thread_access,
    ws_connection_manager,
)

router = APIRouter(prefix="/messages", tags=["messages"])

_TIER_SORT_ORDER: Dict[str, int] = {
    TIER_MASTER: 0,
    TIER_ADMIN_MANAGER: 1,
    TIER_CLERKS: 2,
    TIER_AUDITORS: 3,
}


@router.get(
    "/threads",
    response_model=List[ChatThreadResponse],
    status_code=status.HTTP_200_OK,
    summary="List authorized multi-tier branch group threads for the authenticated user",
)
def list_threads(
    store_id: Optional[int] = None,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    actor = resolve_user_from_claims(db, current_user)
    actor_role = normalize_role(actor.role)
    if actor_role != "admin":
        verify_branch_access(current_user, store_id)

    ensure_default_threads_and_seed(db)

    query = db.query(ChatThread).filter(
        ChatThread.thread_type == "GROUP",
        ChatThread.group_tier.in_(VALID_GROUP_TIERS),
    )
    if store_id is not None:
        query = query.filter(ChatThread.store_id == store_id)

    threads = query.order_by(ChatThread.store_id.asc(), ChatThread.id.asc()).all()

    participants_by_thread = {
        p.thread_id: p
        for p in db.query(ChatParticipant)
        .filter(ChatParticipant.user_id == actor.id)
        .all()
    }

    seen_keys = set()
    results: List[ChatThreadResponse] = []
    for thread in threads:
        if not is_user_eligible_for_thread(actor, thread):
            continue
        dedup_key = thread.group_key or str(thread.id)
        if dedup_key in seen_keys:
            continue
        seen_keys.add(dedup_key)

        participant = participants_by_thread.get(thread.id)
        if participant is None:
            participant = ChatParticipant(
                thread_id=thread.id,
                user_id=actor.id,
                last_read_at=None,
            )
            db.add(participant)
            db.commit()
            db.refresh(participant)

        results.append(serialize_thread(db, thread, actor, participant))

    results.sort(
        key=lambda t: (
            t.store_id or 0,
            _TIER_SORT_ORDER.get(t.group_tier or "", 99),
        )
    )
    return results


@router.post(
    "/circular",
    response_model=List[ChatMessageResponse],
    status_code=status.HTTP_201_CREATED,
    summary="Post an Admin circular to all Branch Master Groups or a specific branch Master Group",
)
async def post_master_circular(
    request: CircularBroadcastRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    body_clean = request.body.strip()
    if not body_clean:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Broadcast message body cannot be empty.",
        )

    actor = resolve_user_from_claims(db, current_user)
    ensure_default_threads_and_seed(db)

    query = db.query(ChatThread).filter(
        ChatThread.thread_type == "GROUP",
        ChatThread.group_tier == TIER_MASTER,
    )
    if request.store_id is not None:
        store = db.query(Store).filter(Store.id == request.store_id).first()
        if store is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Store #{request.store_id} not found.",
            )
        query = query.filter(ChatThread.store_id == request.store_id)

    target_threads = query.order_by(ChatThread.store_id.asc()).all()
    now = datetime.utcnow()
    created_msgs: List[ChatMessage] = []

    for thread in target_threads:
        participant = (
            db.query(ChatParticipant)
            .filter(
                ChatParticipant.thread_id == thread.id,
                ChatParticipant.user_id == actor.id,
            )
            .first()
        )
        if participant is None:
            participant = ChatParticipant(
                thread_id=thread.id,
                user_id=actor.id,
                last_read_at=now,
            )
            db.add(participant)
        else:
            participant.last_read_at = now

        msg = ChatMessage(
            thread_id=thread.id,
            sender_user_id=actor.id,
            body=body_clean,
            is_circular=True,
            created_at=now,
        )
        db.add(msg)
        thread.updated_at = now
        created_msgs.append(msg)

    db.commit()

    responses: List[ChatMessageResponse] = []
    for msg in created_msgs:
        db.refresh(msg)
        serialized = serialize_message(db, msg, actor)
        ws_payload = serialized.model_dump()
        ws_payload["is_mine"] = False
        await ws_connection_manager.broadcast(msg.thread_id, ws_payload)
        responses.append(serialized)

    return responses


@router.get(
    "/{thread_id}",
    response_model=List[ChatMessageResponse],
    status_code=status.HTTP_200_OK,
    summary="Fetch chronological messages for an authorized branch group thread",
)
def get_thread_messages(
    thread_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    actor = resolve_user_from_claims(db, current_user)
    ensure_default_threads_and_seed(db)
    thread, participant = verify_thread_access(db, current_user, actor, thread_id)

    messages = (
        db.query(ChatMessage)
        .filter(ChatMessage.thread_id == thread.id)
        .order_by(ChatMessage.created_at.asc(), ChatMessage.id.asc())
        .all()
    )

    if messages:
        participant.last_read_at = max(datetime.utcnow(), messages[-1].created_at)
    else:
        participant.last_read_at = datetime.utcnow()
    db.commit()

    return [serialize_message(db, m, actor) for m in messages]


@router.post(
    "/{thread_id}/send",
    response_model=ChatMessageResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Send a message (or admin circular in a Branch Master Group) to an authorized thread",
)
async def send_thread_message(
    thread_id: int,
    request: SendMessageRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    body_clean = request.body.strip()
    if not body_clean:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Message body cannot be empty.",
        )

    actor = resolve_user_from_claims(db, current_user)
    ensure_default_threads_and_seed(db)
    thread, participant = verify_thread_access(db, current_user, actor, thread_id)

    actor_role = normalize_role(actor.role)
    if request.is_circular and (
        actor_role != "admin" or thread.group_tier != TIER_MASTER
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only Enterprise Admin can post company broadcasts in Branch Master Groups.",
        )

    now = datetime.utcnow()
    msg = ChatMessage(
        thread_id=thread.id,
        sender_user_id=actor.id,
        body=body_clean,
        is_circular=request.is_circular,
        created_at=now,
    )
    db.add(msg)
    thread.updated_at = now
    participant.last_read_at = now
    db.commit()
    db.refresh(msg)

    serialized = serialize_message(db, msg, actor)
    ws_payload = serialized.model_dump()
    ws_payload["is_mine"] = False
    await ws_connection_manager.broadcast(thread.id, ws_payload)

    return serialized


@router.post(
    "/{thread_id}/read",
    response_model=MarkThreadReadResponse,
    status_code=status.HTTP_200_OK,
    summary="Mark all messages in a thread as read for the current user",
)
def mark_thread_read(
    thread_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    actor = resolve_user_from_claims(db, current_user)
    ensure_default_threads_and_seed(db)
    thread, participant = verify_thread_access(db, current_user, actor, thread_id)

    latest = (
        db.query(ChatMessage)
        .filter(ChatMessage.thread_id == thread.id)
        .order_by(ChatMessage.created_at.desc(), ChatMessage.id.desc())
        .first()
    )
    now = datetime.utcnow()
    participant.last_read_at = max(now, latest.created_at) if latest else now
    db.commit()

    return MarkThreadReadResponse(status="ok", thread_id=thread.id, unread_count=0)


@router.websocket("/ws/{thread_id}")
async def thread_websocket(
    websocket: WebSocket,
    thread_id: int,
    token: Optional[str] = Query(default=None),
):
    """
    Optional JWT-authenticated WebSocket listener for real-time thread updates.
    REST polling remains the primary mobile/web transport.
    """
    auth_token = token
    if not auth_token:
        auth_header = websocket.headers.get("authorization", "")
        if auth_header.lower().startswith("bearer "):
            auth_token = auth_header[7:].strip()

    if not auth_token:
        await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
        return

    db = SessionLocal()
    try:
        claims = verify_token(auth_token)
        actor = resolve_user_from_claims(db, claims)
        verify_thread_access(db, claims, actor, thread_id)
    except HTTPException:
        db.close()
        await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
        return
    finally:
        db.close()

    await ws_connection_manager.connect(thread_id, websocket)
    try:
        while True:
            await websocket.receive_text()
    except WebSocketDisconnect:
        ws_connection_manager.disconnect(thread_id, websocket)
