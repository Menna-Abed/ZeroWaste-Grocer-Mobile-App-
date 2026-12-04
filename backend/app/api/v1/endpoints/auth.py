"""
app/api/v1/endpoints/auth.py
Authentication endpoints for ZeroWaste Grocer staff.
"""
import base64
import binascii
from pathlib import Path
import re
import uuid
from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.responses import FileResponse
from sqlalchemy import func
from sqlalchemy.orm import Session
from app.db.session import get_db
from app.models.models import Store, User
from app.schemas.api_schemas import (
    ChangePasswordRequest,
    LoginRequest,
    LoginResponse,
    UpdateProfileRequest,
    UploadAvatarRequest,
    UserResponse,
)
from app.core.security import (
    create_access_token,
    get_current_user,
    get_password_hash,
    normalize_role,
    require_roles,
    verify_password,
)

router = APIRouter(prefix="/auth", tags=["auth"])

AVATAR_UPLOAD_DIR = Path(__file__).resolve().parents[4] / "uploads" / "avatars"
ALLOWED_AVATAR_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp", ".gif"}
MAX_AVATAR_BYTES = 5 * 1024 * 1024  # 5 MB


def _resolve_active_user(db: Session, current_user: dict) -> User:
    raw_id = current_user.get("id") or current_user.get("sub")
    user = None
    if raw_id is not None and str(raw_id).isdigit():
        user = db.query(User).filter(User.id == int(str(raw_id)), User.is_active.is_(True)).first()
    if user is None:
        lookup_email = str(current_user.get("email") or current_user.get("sub") or "").strip()
        if lookup_email:
            user = (
                db.query(User)
                .filter((User.email == lookup_email) | (User.username == lookup_email), User.is_active.is_(True))
                .first()
            )
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Authenticated user not found.",
        )
    return user


def _serialize_auth_user(db: Session, user: User) -> UserResponse:
    canonical_role = normalize_role(user.role)
    if canonical_role == "admin":
        assigned_stores = [s_id for (s_id,) in db.query(Store.id).order_by(Store.id.asc()).all()]
    elif user.store_id is not None:
        assigned_stores = [user.store_id]
    else:
        assigned_stores = []
    return UserResponse(
        id=str(user.id),
        name=user.full_name,
        username=user.username,
        email=user.email,
        avatar_url=user.avatar_url,
        role=canonical_role,
        role_id=canonical_role,
        store_id=user.store_id,
        branch_id=user.store_id,
        assigned_stores=assigned_stores,
    )

@router.post(
    "/login",
    response_model=LoginResponse,
    status_code=status.HTTP_200_OK,
    summary="Staff authentication"
)
def login(request: LoginRequest, db: Session = Depends(get_db)):
    if not request.email or not request.password:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Email and password are required"
        )

    email_clean = request.email.strip()
    user = (
        db.query(User)
        .filter((User.email == email_clean) | (User.username == email_clean))
        .first()
    )

    if user:
        if not user.is_active:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Account is deactivated"
            )
        if not verify_password(request.password, user.hashed_password):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid username or password"
            )
        user_id = str(user.id)
        name = user.full_name
        canonical_role = normalize_role(user.role)
        store_id = user.store_id
    else:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid credentials"
        )

    if canonical_role == "admin":
        assigned_stores = [s_id for (s_id,) in db.query(Store.id).order_by(Store.id.asc()).all()]
    elif store_id is not None:
        assigned_stores = [store_id]
    else:
        assigned_stores = []

    token_payload = {
        "sub": user_id,
        "id": user_id,
        "name": name,
        "username": user.username,
        "role": canonical_role,
        "role_id": canonical_role,
        "store_id": store_id,
        "branch_id": store_id,
        "assigned_stores": assigned_stores,
        "email": user.email,
    }
    token = create_access_token(data=token_payload)

    return LoginResponse(
        token=token,
        user=UserResponse(
            id=user_id,
            name=name,
            username=user.username,
            email=user.email,
            avatar_url=user.avatar_url,
            role=canonical_role,
            role_id=canonical_role,
            store_id=store_id,
            branch_id=store_id,
            assigned_stores=assigned_stores
        )
    )


@router.patch(
    "/profile",
    response_model=UserResponse,
    status_code=status.HTTP_200_OK,
    summary="Update signed-in user's independent profile; only Enterprise Admin can modify email",
)
def update_own_profile(
    request: UpdateProfileRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    user = _resolve_active_user(db, current_user)
    is_admin = normalize_role(user.role) == "admin"

    if request.email is not None:
        cleaned_email = request.email.strip().lower()
        if cleaned_email != (user.email or "").strip().lower():
            if not is_admin:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Login email address is locked and cannot be changed.",
                )
            if not cleaned_email or "@" not in cleaned_email:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Enter a valid email address.",
                )
            dup_email = (
                db.query(User)
                .filter(func.lower(User.email) == cleaned_email, User.id != user.id)
                .first()
            )
            if dup_email is not None:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail=f"Email '{cleaned_email}' is already registered.",
                )
            user.email = cleaned_email

    if request.full_name is not None:
        cleaned_name = request.full_name.strip()
        if not cleaned_name:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Full name cannot be empty.",
            )
        user.full_name = cleaned_name

    if request.username is not None:
        cleaned_uname = request.username.strip()
        if not cleaned_uname or " " in cleaned_uname:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Username cannot be empty or contain spaces.",
            )
        dup_uname = (
            db.query(User)
            .filter(func.lower(User.username) == cleaned_uname.lower(), User.id != user.id)
            .first()
        )
        if dup_uname is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Username '{cleaned_uname}' is already taken.",
            )
        user.username = cleaned_uname

    if request.avatar_url is not None:
        cleaned_avatar = request.avatar_url.strip()
        user.avatar_url = cleaned_avatar or None

    db.commit()
    db.refresh(user)
    return _serialize_auth_user(db, user)


@router.post(
    "/profile/avatar",
    response_model=UserResponse,
    status_code=status.HTTP_200_OK,
    summary="Upload a local profile picture file for the signed-in user",
)
def upload_own_avatar(
    request: UploadAvatarRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    user = _resolve_active_user(db, current_user)

    ext = Path(request.filename or "avatar.png").suffix.lower()
    if ext not in ALLOWED_AVATAR_EXTENSIONS:
        mime = (request.content_type or "").lower()
        if "jpeg" in mime or "jpg" in mime:
            ext = ".jpg"
        elif "webp" in mime:
            ext = ".webp"
        elif "gif" in mime:
            ext = ".gif"
        elif "png" in mime:
            ext = ".png"
        else:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Unsupported image format. Allowed: PNG, JPG, JPEG, WEBP, GIF.",
            )

    raw_b64 = request.data_base64.strip()
    if "," in raw_b64 and raw_b64.lower().startswith("data:"):
        raw_b64 = raw_b64.split(",", 1)[1]

    try:
        image_bytes = base64.b64decode(raw_b64, validate=True)
    except (binascii.Error, ValueError):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid base64 image data.",
        )

    if not image_bytes or len(image_bytes) > MAX_AVATAR_BYTES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Image file must be between 1 byte and 5 MB.",
        )

    AVATAR_UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    saved_name = f"user_{user.id}_{uuid.uuid4().hex[:12]}{ext}"
    target_path = AVATAR_UPLOAD_DIR / saved_name
    target_path.write_bytes(image_bytes)

    user.avatar_url = f"/api/v1/auth/avatars/{saved_name}"
    db.commit()
    db.refresh(user)
    return _serialize_auth_user(db, user)


@router.post(
    "/profile/password",
    status_code=status.HTTP_200_OK,
    summary="Update Enterprise Admin password after verifying current password",
)
def change_admin_password(
    request: ChangePasswordRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_roles("admin")),
):
    user = _resolve_active_user(db, current_user)
    if not verify_password(request.current_password or "", user.hashed_password):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Current password is incorrect.",
        )

    new_pass = (request.new_password or "").strip()
    if len(new_pass) < 4:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="New password must be at least 4 characters.",
        )

    if (
        request.confirm_password is not None
        and request.confirm_password.strip() != new_pass
    ):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="New password and confirmation do not match.",
        )

    user.hashed_password = get_password_hash(new_pass)
    db.commit()
    return {"status": "updated", "message": "Password updated successfully"}


@router.get(
    "/avatars/{filename}",
    summary="Serve an uploaded user profile avatar image",
)
def get_uploaded_avatar(filename: str):
    if not re.fullmatch(r"[A-Za-z0-9_.-]+", filename):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Invalid filename.")
    file_path = (AVATAR_UPLOAD_DIR / filename).resolve()
    if file_path.parent != AVATAR_UPLOAD_DIR.resolve() or not file_path.is_file():
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Avatar not found.")
    return FileResponse(file_path)
