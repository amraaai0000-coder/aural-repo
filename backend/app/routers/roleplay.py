import json
import re
import uuid
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

import yaml
from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import ChatMessage, ChatSession, ProgressStat, User
from app.routers.voices import load_voices
from app.services.auth_utils import get_current_user
from app.services import chat as chat_service
from app.services import phrases
from app.services import prism as prism_service
from app.services import tts as tts_service

router = APIRouter(prefix="/api/roleplay", tags=["roleplay"])

ROLES_PATH = Path(__file__).resolve().parent.parent / "data" / "roles.yaml"


def load_roles() -> list[dict]:
    """Load the role catalog from roles.yaml. Kept per request so edits to
    the file are picked up without a restart."""
    with open(ROLES_PATH, encoding="utf-8") as fh:
        data = yaml.safe_load(fh) or {}
    return data.get("roles", [])


class RoleplayTurnRequest(BaseModel):
    role_id: str
    user_text: str
    native_lang: str
    target_lang: str
    voice_id: str | None = None
    session_id: str | None = None


class RoleplayStartRequest(BaseModel):
    role_id: str
    native_lang: str
    target_lang: str
    voice_id: str | None = None


class TtsRequest(BaseModel):
    text: str
    lang: str
    voice_id: str | None = None
    pace: float = 1.0


def _recent_history(db: Session, session_id: str, limit: int = 12) -> list[dict]:
    """Fetch the last messages of a session, oldest first, for LLM context."""
    messages = db.scalars(
        select(ChatMessage)
        .where(ChatMessage.session_id == session_id)
        .order_by(ChatMessage.id.desc())
        .limit(limit)
    ).all()
    messages = list(reversed(messages))
    history = []
    for m in messages:
        content = m.target_text if m.sender == "assistant" else m.narration_text
        if content:
            history.append({"role": "user" if m.sender == "user" else "assistant", "content": content})
    return history


def _ist_today() -> date:
    return datetime.now(timezone.utc).astimezone(ZoneInfo("Asia/Kolkata")).date()


def _bump_roleplay(db: Session, user_id: str, target_lang: str) -> None:
    """Track one roleplay turn in today's progress row."""
    today = _ist_today()
    row = db.scalars(
        select(ProgressStat).where(
            ProgressStat.client_id == user_id,
            ProgressStat.practice_date == today,
        )
    ).first()
    if row is None:
        yesterday = db.scalars(
            select(ProgressStat).where(
                ProgressStat.client_id == user_id,
                ProgressStat.practice_date == today - timedelta(days=1),
            )
        ).first()
        row = ProgressStat(
            client_id=user_id,
            practice_date=today,
            turns_count=0,
            languages_json="{}",
            streak_days=yesterday.streak_days + 1 if yesterday else 1,
        )
        db.add(row)
    try:
        langs = json.loads(row.languages_json) if row.languages_json else {}
    except json.JSONDecodeError:
        langs = {}
    if not isinstance(langs, dict):
        langs = {}
    langs[target_lang] = langs.get(target_lang, 0) + 1
    row.languages_json = json.dumps(langs)
    row.turns_count += 1


@router.get("/roles")
def get_roles(current_user: User = Depends(get_current_user)):
    """Return the full roleplay role catalog."""
    return {"roles": load_roles()}


def _role_and_voice(role_id: str, voice_id: str | None) -> tuple[dict, str]:
    role = next((r for r in load_roles() if r.get("id") == role_id), None)
    if role is None:
        raise HTTPException(status_code=404, detail=f"unknown role_id: {role_id}")
    voice_id = voice_id or role.get("default_voice")
    if voice_id not in role.get("voices", []):
        catalog = {v.get("id") for v in load_voices() if isinstance(v, dict)}
        if voice_id not in catalog:
            raise HTTPException(
                status_code=400,
                detail=f"voice_id {voice_id} not available for role {role_id}",
            )
    return role, voice_id


def _new_session(role: dict, user_id: str, voice_id: str, native: str, target: str, session_lang: str) -> ChatSession:
    return ChatSession(
        id=str(uuid.uuid4()),
        client_id=user_id,
        mode="roleplay",
        role_id=role.get("id"),
        voice_id=voice_id,
        native_lang=native,
        target_lang=target,
        session_lang=session_lang,
        title=role.get("title", role.get("id")),
    )


_TAGS = re.compile(r"<[^<>\n]*>|\[[^\[\]\n]*\]", re.IGNORECASE)


def strip_tags(text: str) -> str:
    """Remove <happy> and [LAUGH] style tags from text shown on screen."""
    return re.sub(r"[ \t]{2,}", " ", _TAGS.sub("", text or "")).strip()


def _reply(session: ChatSession, message: ChatMessage, voice_id: str, lang: str) -> dict:
    return {
        "session_id": session.id,
        "message_id": message.id,
        "role_id": session.role_id,
        "voice_id": voice_id,
        "session_lang": session.session_lang or None,
        "reply_text": strip_tags(message.target_text),
        "audio_cues": [{
            "chunk": 1,
            # The arrow in the opening question should not be read aloud.
            "text": (message.target_text or "").replace(" → ", " - "),
            "lang": lang,
            "voice_id": voice_id,
            "pace": 1.0,
        }],
    }


@router.post("/start")
def roleplay_start(
    body: RoleplayStartRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Open a new session by asking which language to talk in. Fixed text, no model call."""
    role, voice_id = _role_and_voice(body.role_id, body.voice_id)
    native = current_user.native_lang or body.native_lang
    target = current_user.target_lang or body.target_lang
    session = _new_session(role, str(current_user.id), voice_id, native, target, "")
    db.add(session)
    db.flush()
    message = ChatMessage(
        session_id=session.id,
        sender="assistant",
        target_text=phrases.opening_question(native, target),
        audio_lang=native,
    )
    db.add(message)
    db.commit()
    return _reply(session, message, voice_id, native)


@router.post("/turn")
async def roleplay_turn(
    body: RoleplayTurnRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """One roleplay turn: stay in character, reply in the session language,
    persist, and return reply text plus tts cue metadata."""
    user_id = str(current_user.id)
    role, voice_id = _role_and_voice(body.role_id, body.voice_id)

    session = None
    history: list[dict] = []
    if body.session_id:
        session = db.get(ChatSession, body.session_id)
        if session is None or session.client_id != user_id:
            raise HTTPException(status_code=404, detail="session not found")
        history = _recent_history(db, session.id, limit=30 if body.role_id == "job_interview" else 12)
        while history and history[0]["role"] == "assistant":
            history.pop(0)

    native = session.native_lang if session else body.native_lang
    target = session.target_lang if session else body.target_lang
    native_name = chat_service.LANG_NAMES.get(native, native)
    target_name = chat_service.LANG_NAMES.get(target, target)

    session_lang = session.session_lang if session else None
    utterance = body.user_text
    reply_text = ""
    if session_lang == "":  # the learner is answering the opening question
        try:
            choice = await prism_service.chosen_language(body.user_text, native_name, target_name)
        except Exception as exc:
            raise HTTPException(status_code=502, detail=f"language check failed: {exc}")
        if choice is None:
            reply_text = phrases.opening_question(native, target)
        else:
            session_lang = native if choice == "native" else target
            history = []
            utterance = "(The learner is ready. Greet them and begin the scene as your instructions say.)"
    elif session_lang:
        try:
            switch = await prism_service.requested_switch(body.user_text, native_name, target_name)
        except Exception as exc:
            print(f"language switch check failed: {exc}")
            switch = None
        if switch:
            session_lang = native if switch == "native" else target

    reply_lang = native if reply_text else (session_lang or target)
    if not reply_text:
        try:
            reply_text = await chat_service.generate_roleplay_turn(
                system_prompt=role["system_prompt"],
                user_utterance=utterance,
                target_lang=target,
                native_lang=native,
                session_lang=reply_lang,
                history=history,
            )
        except HTTPException:
            raise
        except Exception as exc:
            raise HTTPException(status_code=502, detail=f"roleplay generation failed: {exc}")

    if session is None:
        session = _new_session(role, user_id, voice_id, native, target, target)
        db.add(session)
        db.flush()
    else:
        # Keep the session header in sync with the turn actually played.
        session.role_id = body.role_id
        session.voice_id = voice_id
        session.session_lang = session_lang

    db.add(ChatMessage(session_id=session.id, sender="user", narration_text=body.user_text))
    db.flush()
    message = ChatMessage(
        session_id=session.id, sender="assistant", target_text=reply_text, audio_lang=reply_lang
    )
    db.add(message)
    _bump_roleplay(db, user_id, target)
    session.updated_at = datetime.now(timezone.utc)
    db.commit()
    return _reply(session, message, voice_id, reply_lang)


@router.post("/tts")
async def roleplay_tts(
    body: TtsRequest,
    current_user: User = Depends(get_current_user),
):
    """Stream roleplay reply audio. Emotion and sound tags are preserved so
    the voice expresses them, and the chosen role voice is used as speaker."""
    async def audio_stream():
        async for chunk in tts_service.stream_tts_chunks(
            text=body.text,
            language_code=body.lang,
            pace=body.pace,
            use_tags=True,
            speaker=body.voice_id,
        ):
            yield chunk

    return StreamingResponse(
        audio_stream(),
        media_type="audio/mpeg",
        headers={"Cache-Control": "no-store"},
    )
