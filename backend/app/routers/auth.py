import asyncio
import logging
import re
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

import httpx
from fastapi import APIRouter, Depends, File, HTTPException, Response, UploadFile, status
from google.auth.transport import requests as google_requests
from google.oauth2 import id_token as google_id_token
from pydantic import BaseModel, ConfigDict
from sqlalchemy import delete, select, update
from sqlalchemy.orm import Session

from sqlalchemy.orm import object_session
from app.services import learning
from app.config import settings
from app.db import get_db
from app.models import (
    ChatMessage,
    ChatSession,
    EmailOtpCode,
    ProgressStat,
    TurnRecord,
    User,
    UserLanguageLevel,
)
from app.services.auth_utils import (
    MAX_PASSWORD_BYTES,
    create_access_token,
    get_current_user,
    hash_otp_code,
    hash_password,
    verify_otp_code,
)
from app.services import storage
from app.services.brevo import send_otp_email
from app.services.chat import LANG_NAMES

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/auth", tags=["auth"])

EMAIL_PATTERN = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
OTP_EXPIRE_MINUTES = 10
MIN_PASSWORD_LENGTH = 8
MAX_AVATAR_BYTES = 5 * 1024 * 1024
AVATAR_UPLOAD_DIR = Path(__file__).resolve().parents[2] / "uploads" / "avatars"
ALLOWED_AVATAR_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp"}
ALLOWED_AVATAR_CONTENT_TYPES = {
    "image/jpeg",
    "image/jpg",
    "image/png",
    "image/webp",
}
ALLOWED_THEME_MODES = {"dark", "light", "system"}
ALLOWED_FONT_STYLES = {"noto_serif", "system"}


class EmailSendCodeRequest(BaseModel):
    email: str


class EmailVerifyCodeRequest(BaseModel):
    email: str
    code: str


class GoogleLoginRequest(BaseModel):
    id_token: str


class UpdatePasswordRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    new_password: str
    confirm_password: str


class PreferencesUpdateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    native_lang: str | None = None
    target_lang: str | None = None
    theme_mode: str | None = None
    font_style: str | None = None


def _normalize_email(raw: str) -> str:
    email = raw.strip().lower()
    if not email or len(email) > 254 or not EMAIL_PATTERN.match(email):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid email address",
        )
    return email


def _serialize_user(user: User, ask_level: bool = False) -> dict:
    """An account without a saved level counts as beginner, so the app does not ask.
    ask_level leaves it out: a new account has just chosen its first languages."""
    levels = learning.levels_for(object_session(user), user.id)
    if user.target_lang and not ask_level:
        levels.setdefault(user.target_lang, "beginner")
    return {
        "id": user.id,
        "email": user.email,
        "provider": user.provider,
        "avatar_url": user.avatar_url,
        "has_password": bool(user.password_hash),
        "native_lang": user.native_lang,
        "target_lang": user.target_lang,
        "theme_mode": user.theme_mode or "dark",
        "font_style": user.font_style or "noto_serif",
        "created_at": user.created_at,
        "levels": levels,
    }


def _detect_image_extension(data: bytes) -> str | None:
    if data.startswith(b"\xff\xd8\xff"):
        return ".jpg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return ".png"
    if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return ".webp"
    return None


@router.post("/email/send-code")
async def send_email_code(payload: EmailSendCodeRequest, db: Session = Depends(get_db)):
    """Generate a 6-digit OTP, email it via Brevo, and store its hash."""
    email = _normalize_email(payload.email)

    if not settings.brevo_api_key.strip() or not settings.brevo_sender_email.strip():
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Email service is not configured",
        )

    code = f"{secrets.randbelow(1_000_000):06d}"

    try:
        await send_otp_email(email, code)
    except RuntimeError as exc:
        logger.error("Failed to send OTP email: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Could not send verification email",
        ) from exc
    except httpx.HTTPError as exc:
        logger.error("Brevo HTTP error while sending OTP email: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Could not send verification email",
        ) from exc

    db.execute(
        update(EmailOtpCode)
        .where(EmailOtpCode.email == email, EmailOtpCode.used.is_(False))
        .values(used=True)
    )
    otp = EmailOtpCode(
        email=email,
        code_hash=hash_otp_code(code),
        expires_at=datetime.now(timezone.utc) + timedelta(minutes=OTP_EXPIRE_MINUTES),
        used=False,
    )
    db.add(otp)
    db.commit()

    return {
        "sent": True,
        "email": email,
        "expires_in_minutes": OTP_EXPIRE_MINUTES,
    }


@router.post("/email/verify-code")
def verify_email_code(payload: EmailVerifyCodeRequest, db: Session = Depends(get_db)):
    """Verify the latest unexpired unused OTP and return a bearer token."""
    email = _normalize_email(payload.email)
    code = payload.code.strip()

    if len(code) != 6 or not code.isdigit():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid verification code",
        )

    if not settings.jwt_secret.strip():
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Authentication is not configured",
        )

    otp = db.scalar(
        select(EmailOtpCode)
        .where(EmailOtpCode.email == email, EmailOtpCode.used.is_(False))
        .order_by(EmailOtpCode.created_at.desc(), EmailOtpCode.id.desc())
        .limit(1)
    )
    if otp is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired verification code",
        )

    now = datetime.now(timezone.utc)
    expires_at = otp.expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)
    if expires_at < now:
        otp.used = True
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Verification code has expired",
        )

    if not verify_otp_code(code, otp.code_hash):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid verification code",
        )

    updated = db.execute(
        update(EmailOtpCode)
        .where(EmailOtpCode.id == otp.id, EmailOtpCode.used.is_(False))
        .values(used=True)
    )
    if updated.rowcount != 1:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired verification code",
        )

    user = db.scalar(select(User).where(User.email == email))
    if user is None:
        user = User(email=email, provider="email")
        db.add(user)
        db.flush()
    db.commit()
    db.refresh(user)

    access_token = create_access_token(user.id)
    return {
        "access_token": access_token,
        "token_type": "bearer",
        "user": _serialize_user(user),
    }


@router.post("/google")
def google_login(payload: GoogleLoginRequest, db: Session = Depends(get_db)):
    """Verify a Google ID token and return a bearer token for the user."""
    token = payload.id_token.strip()
    if not token:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Missing Google id_token",
        )

    google_client_id = settings.google_client_id.strip()
    if not google_client_id:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Google login is not configured",
        )

    if not settings.jwt_secret.strip():
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Authentication is not configured",
        )

    try:
        id_info = google_id_token.verify_oauth2_token(
            token,
            google_requests.Request(),
            google_client_id,
        )
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid Google ID token",
        ) from exc
    except Exception as exc:
        logger.error("Google token verification error: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Could not verify Google token",
        ) from exc

    raw_email = (id_info.get("email") or "").strip().lower()
    email_verified = id_info.get("email_verified")
    if not raw_email or not (email_verified is True or email_verified == "true"):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Google account email is not verified",
        )

    email = _normalize_email(raw_email)
    picture = (id_info.get("picture") or "").strip() or None
    if picture and len(picture) > 512:
        picture = None

    user = db.scalar(select(User).where(User.email == email))
    if user is None:
        user = User(email=email, provider="google", avatar_url=picture)
        db.add(user)
        db.commit()
        db.refresh(user)
    elif picture and not user.avatar_url:
        user.avatar_url = picture
        db.commit()
        db.refresh(user)

    access_token = create_access_token(user.id)
    return {
        "access_token": access_token,
        "token_type": "bearer",
        "user": _serialize_user(user),
    }


@router.get("/me")
def get_me(current_user: User = Depends(get_current_user)):
    """Return the authenticated user's profile details."""
    return _serialize_user(current_user)


@router.patch("/preferences")
def update_preferences(
    payload: PreferencesUpdateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Update the authenticated user's language and theme preferences."""
    if payload.native_lang is not None and payload.native_lang not in LANG_NAMES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid native_lang",
        )
    if payload.target_lang is not None and payload.target_lang not in LANG_NAMES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid target_lang",
        )
    if payload.theme_mode is not None and payload.theme_mode not in ALLOWED_THEME_MODES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="theme_mode must be 'dark', 'light' or 'system'",
        )
    if payload.font_style is not None and payload.font_style not in ALLOWED_FONT_STYLES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="font_style must be 'noto_serif' or 'system'",
        )

    effective_native = payload.native_lang or current_user.native_lang
    effective_target = payload.target_lang or current_user.target_lang
    if effective_native and effective_target and effective_native == effective_target:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="native_lang and target_lang must be different",
        )

    first_choice = current_user.target_lang is None and payload.target_lang is not None
    if payload.native_lang is not None:
        current_user.native_lang = payload.native_lang
    if payload.target_lang is not None:
        current_user.target_lang = payload.target_lang
    if payload.theme_mode is not None:
        current_user.theme_mode = payload.theme_mode
    if payload.font_style is not None:
        current_user.font_style = payload.font_style

    db.add(current_user)
    db.commit()
    db.refresh(current_user)
    return _serialize_user(current_user, ask_level=first_choice)


@router.post("/update-password")
def update_password(
    payload: UpdatePasswordRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Set or replace the authenticated user's password."""
    new_password = payload.new_password
    if not new_password.strip():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Password cannot be blank",
        )
    if len(new_password) < MIN_PASSWORD_LENGTH:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Password must be at least {MIN_PASSWORD_LENGTH} characters",
        )
    if len(new_password.encode("utf-8")) > MAX_PASSWORD_BYTES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Password must not exceed {MAX_PASSWORD_BYTES} bytes",
        )
    if new_password != payload.confirm_password:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Passwords do not match",
        )

    current_user.password_hash = hash_password(new_password)
    db.add(current_user)
    db.commit()
    return {"updated": True, "has_password": True}


@router.post("/avatar")
async def upload_avatar(
    file: UploadFile = File(...),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Upload a profile photo and update the authenticated user's avatar URL."""
    try:
        ext = Path(file.filename or "").suffix.lower()
        content_type = (file.content_type or "").split(";")[0].strip().lower()

        if ext and ext not in ALLOWED_AVATAR_EXTENSIONS:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Only jpg, jpeg, png, and webp images are allowed",
            )
        if content_type and content_type != "application/octet-stream":
            if content_type not in ALLOWED_AVATAR_CONTENT_TYPES:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Only jpg, jpeg, png, and webp images are allowed",
                )
        if not ext and content_type not in ALLOWED_AVATAR_CONTENT_TYPES:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Only jpg, jpeg, png, and webp images are allowed",
            )

        content = await file.read(MAX_AVATAR_BYTES + 1)
    finally:
        await file.close()

    if not content:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded file is empty",
        )
    if len(content) > MAX_AVATAR_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            detail="Avatar image must be 5 MB or smaller",
        )

    detected_ext = _detect_image_extension(content)
    if detected_ext is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="File content does not match a supported image format (jpg, jpeg, png, webp)",
        )

    filename = f"{current_user.id}_{uuid.uuid4().hex}{detected_ext}"
    old_url = current_user.avatar_url or ""
    use_s3 = storage.enabled()
    if use_s3:
        await asyncio.to_thread(storage.put, f"avatars/{filename}", content)
        avatar_url = f"/api/auth/avatar/{filename}"
    else:
        AVATAR_UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
        dest = AVATAR_UPLOAD_DIR / filename
        dest.write_bytes(content)
        avatar_url = f"/uploads/avatars/{filename}"

    current_user.avatar_url = avatar_url
    db.add(current_user)
    try:
        db.commit()
    except Exception:
        if not use_s3:
            dest.unlink(missing_ok=True)
        raise

    if old_url.startswith("/uploads/avatars/") and not use_s3:
        old_name = Path(old_url).name
        old_path = AVATAR_UPLOAD_DIR / old_name
        if (
            old_path.is_file()
            and old_path.resolve() != dest.resolve()
            and old_path.parent.resolve() == AVATAR_UPLOAD_DIR.resolve()
        ):
            try:
                old_path.unlink()
            except OSError:
                pass

    return {"avatar_url": avatar_url}


@router.delete("/account")
def delete_account(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Delete the authenticated user and everything stored for them."""
    user_id, email = str(current_user.id), current_user.email
    sessions = select(ChatSession.id).where(ChatSession.client_id == user_id)
    for statement in (
        delete(ChatMessage).where(ChatMessage.session_id.in_(sessions)),
        delete(ChatSession).where(ChatSession.client_id == user_id),
        delete(ProgressStat).where(ProgressStat.client_id == user_id),
        delete(UserLanguageLevel).where(UserLanguageLevel.user_id == user_id),
        delete(TurnRecord).where(TurnRecord.key.startswith(f"{user_id}:", autoescape=True)),
        delete(EmailOtpCode).where(EmailOtpCode.email == email),
        delete(User).where(User.id == current_user.id),
    ):
        db.execute(statement, execution_options={"synchronize_session": False})
    db.commit()

    # The account is gone by now; a file that cannot be removed must not undo that.
    for path in AVATAR_UPLOAD_DIR.glob(f"{user_id}_*"):
        path.unlink(missing_ok=True)
    if storage.enabled():
        for prefix in (f"avatars/{user_id}_", storage.reply_prefix(user_id)):
            try:
                storage.delete_prefix(prefix)
            except Exception as exc:
                logger.error("Could not delete files under %s: %s", prefix, exc)
    return {"deleted": True}


@router.get("/avatar/{filename}")
async def get_avatar(filename: str):
    """Serve a stored avatar image from S3."""
    if not storage.enabled() or "/" in filename or ".." in filename:
        raise HTTPException(status_code=404, detail="avatar not found")
    data = await asyncio.to_thread(storage.get, f"avatars/{filename}")
    if data is None:
        raise HTTPException(status_code=404, detail="avatar not found")
    lower = filename.lower()
    if lower.endswith(".png"):
        media_type = "image/png"
    elif lower.endswith(".webp"):
        media_type = "image/webp"
    else:
        media_type = "image/jpeg"
    return Response(
        content=data,
        media_type=media_type,
        headers={"Cache-Control": "public, max-age=86400"},
    )
