import json

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import ChatSession, User
from app.services.auth_utils import get_current_user
from app.services.clean import strip_tags, strip_tool_calls
from app.services.options import split_options

router = APIRouter(prefix="/api/history", tags=["history"])


class RenameSessionRequest(BaseModel):
    title: str


def _target_text(m) -> str | None:
    if m.sender != "assistant" or not m.target_text:
        return m.target_text
    extra = json.loads(m.practice_extra or "{}")
    text = strip_tags(split_options(m.target_text)[0], extra.get("tags_left", False))
    said_as = extra.get("pronunciation")
    return f"{text} ({said_as})" if said_as else text


def _narration_text(m) -> str | None:
    """The explanation, then the example lines: what the saved audio says."""
    if m.sender != "assistant" or not m.narration_text:
        return m.narration_text
    examples = json.loads(m.practice_extra or "{}").get("examples") or []
    return "\n\n".join([strip_tool_calls(m.narration_text), *(["\n".join(examples)] if examples else [])])


@router.get("/sessions")
def list_sessions(
    mode: str | None = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """List chat sessions for the current user, newest first, filterable by mode."""
    stmt = select(ChatSession).where(ChatSession.client_id == str(current_user.id))
    if mode:
        stmt = stmt.where(ChatSession.mode == mode)
    stmt = stmt.order_by(ChatSession.updated_at.desc()).limit(limit)
    sessions = db.scalars(stmt).all()
    return {
        "sessions": [
            {
                "id": s.id,
                "mode": s.mode,
                "role_id": s.role_id,
                "voice_id": s.voice_id,
                "native_lang": s.native_lang,
                "target_lang": s.target_lang,
                "title": s.title,
                "created_at": s.created_at,
                "updated_at": s.updated_at,
                "message_count": sum(m.verdict != "feedback" for m in s.messages),
            }
            for s in sessions
            # An opening question or noise alone is not a conversation yet.
            if any(m.sender == "user" for m in s.messages)
        ]
    }


@router.get("/sessions/{session_id}")
def get_session(
    session_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Return one session with its messages in chronological order."""
    session = db.get(ChatSession, session_id)
    if session is None or session.client_id != str(current_user.id):
        raise HTTPException(status_code=404, detail="session not found")
    messages = sorted(session.messages, key=lambda m: (m.created_at, m.id))
    return {
        "id": session.id,
        "mode": session.mode,
        "role_id": session.role_id,
        "voice_id": session.voice_id,
        "native_lang": session.native_lang,
        "target_lang": session.target_lang,
        "session_lang": session.session_lang,
        "title": session.title,
        "created_at": session.created_at,
        "updated_at": session.updated_at,
        "messages": [
            {
                "id": m.id,
                "sender": m.sender,
                "narration_text": _narration_text(m),
                "target_text": _target_text(m),
                "options": split_options(m.target_text)[1] if m.sender == "assistant" else [],
                "target_en": m.target_en,
                "verdict": m.verdict,
                "audio_id": m.audio_id,
                "created_at": m.created_at,
            }
            for m in messages
        ],
    }


@router.patch("/sessions/{session_id}")
def rename_session(
    session_id: str,
    payload: RenameSessionRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Rename a session belonging to the current user."""
    session = db.get(ChatSession, session_id)
    if session is None or session.client_id != str(current_user.id):
        raise HTTPException(status_code=404, detail="session not found")
    title = payload.title.strip()
    if not title or len(title) > 200:
        raise HTTPException(status_code=400, detail="title must be between 1 and 200 characters")
    session.title = title
    db.commit()
    db.refresh(session)
    return {"id": session.id, "title": session.title}


@router.delete("/sessions/{session_id}")
def delete_session(
    session_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Delete a session and, by cascade, all of its messages."""
    session = db.get(ChatSession, session_id)
    if session is None or session.client_id != str(current_user.id):
        raise HTTPException(status_code=404, detail="session not found")
    db.delete(session)
    db.commit()
    return {"deleted": session_id}
