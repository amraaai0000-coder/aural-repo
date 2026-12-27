import json
import unicodedata
import uuid
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from fastapi.responses import StreamingResponse
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import ChatMessage, ChatSession, ProgressStat, User
from app.services.auth_utils import get_current_user
from app.services import chat as chat_service
from app.services import prism as prism_service
from app.services import stt as stt_service
from app.services import tts as tts_service
from app.services import translate as translate_service

router = APIRouter(prefix="/api/practice", tags=["practice"])


class PracticeTurnRequest(BaseModel):
    user_text: str
    expected_phrase: str | None = None
    native_lang: str
    target_lang: str
    session_id: str | None = None
    voice_id: str | None = None


class TtsRequest(BaseModel):
    text: str
    lang: str
    voice_id: str | None = None
    pace: float = 1.0


def _norm(text: str) -> str:
    """Letters, digits and vowel marks only, so punctuation and case are ignored."""
    return "".join(c for c in text.casefold() if c.isalnum() or unicodedata.category(c)[0] == "M")


def _ist_today() -> date:
    return datetime.now(timezone.utc).astimezone(ZoneInfo("Asia/Kolkata")).date()


def _bump_progress(db: Session, user_id: str, target_lang: str) -> None:
    """Add one practice turn to today's ProgressStat row, creating it if needed."""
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
    row.turns_count += 1
    try:
        langs = json.loads(row.languages_json) if row.languages_json else {}
    except json.JSONDecodeError:
        langs = {}
    if not isinstance(langs, dict):
        langs = {}
    langs[target_lang] = langs.get(target_lang, 0) + 1
    row.languages_json = json.dumps(langs)


def _get_or_create_session(
    db: Session, session_id: str | None, user_id: str, native_lang: str, target_lang: str
) -> ChatSession:
    if session_id:
        session = db.get(ChatSession, session_id)
        if session is None or session.client_id != user_id:
            raise HTTPException(status_code=404, detail="session not found")
        return session
    session = ChatSession(
        id=str(uuid.uuid4()),
        client_id=user_id,
        mode="practice",
        native_lang=native_lang,
        target_lang=target_lang,
        title="Practice",
    )
    db.add(session)
    return session


@router.post("/turn")
async def practice_turn(
    body: PracticeTurnRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """One practice turn: grade, coach, translate, persist, return audio cues.

    1. Grade the spoken text against expected_phrase with sarvam-prism.
    2. Ask the coach model for narration and the next English phrase.
    3. Translate the phrase into target_lang (skipped for en-IN).
    4. Persist session, message, progress.
    5. Return text plus two replayable audio cue descriptors.
    """
    user_id = str(current_user.id)

    existing_session: ChatSession | None = None
    used: list[str] = []
    if body.session_id:
        existing_session = _get_or_create_session(
            db, body.session_id, user_id, body.native_lang, body.target_lang
        )
        used = [
            t for t in db.scalars(
                select(ChatMessage.target_en)
                .where(
                    ChatMessage.session_id == existing_session.id,
                    ChatMessage.sender == "assistant",
                )
                .order_by(ChatMessage.id.desc())
                .limit(8)
            ) if t
        ]

    verdict: dict = {"verdict": "other", "confidence": 0.0, "probabilities": {}}
    if body.expected_phrase and _norm(body.expected_phrase) == _norm(body.user_text):
        verdict = {"verdict": "correct", "confidence": 1.0}  # exact match: skip the API call
    elif body.expected_phrase:
        try:
            verdict = await prism_service.check_answer(body.expected_phrase, body.user_text)
        except HTTPException:
            raise
        except Exception as exc:
            raise HTTPException(status_code=502, detail=f"prism grading failed: {exc}")

    try:
        practice = await chat_service.generate_practice_turn(
            native_lang=body.native_lang,
            target_lang=body.target_lang,
            verdict=verdict["verdict"],
            expected=body.expected_phrase or "",
            said=body.user_text,
            used=used,
        )
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"coach generation failed: {exc}")

    narration = practice["narration"]
    target_phrase_en = practice["target_phrase_en"]

    target_text = target_phrase_en
    if target_phrase_en and body.target_lang != "en-IN":
        try:
            target_text = await translate_service.translate_text(
                target_phrase_en, "en-IN", body.target_lang
            )
        except HTTPException:
            raise
        except Exception as exc:
            raise HTTPException(status_code=502, detail=f"translation failed: {exc}")

    session = existing_session or _get_or_create_session(
        db, None, user_id, body.native_lang, body.target_lang
    )
    if body.user_text:
        db.add(
            ChatMessage(
                session_id=session.id,
                sender="user",
                narration_text=body.user_text,
                target_en=body.expected_phrase,
            )
        )
    db.add(
        ChatMessage(
            session_id=session.id,
            sender="assistant",
            narration_text=narration,
            target_text=target_text,
            target_en=target_phrase_en,
            verdict=verdict["verdict"],
        )
    )
    _bump_progress(db, user_id, body.target_lang)
    session.updated_at = datetime.now(timezone.utc)
    db.commit()
    db.refresh(session)

    return {
        "session_id": session.id,
        "verdict": verdict["verdict"],
        "confidence": verdict["confidence"],
        "narration": narration,
        "target_phrase_en": target_phrase_en,
        "target_text": target_text,
        "audio_cues": [
            {
                "chunk": 1,
                "text": narration,
                "lang": body.native_lang,
                "voice_id": body.voice_id,
                "pace": 1.0,
            },
            {
                "chunk": 2,
                "text": target_text,
                "lang": body.target_lang,
                "voice_id": body.voice_id,
                "pace": 1.0,
            },
        ],
    }


@router.post("/tts")
async def practice_tts(
    body: TtsRequest,
    current_user: User = Depends(get_current_user),
):
    """Stream practice narration audio for one text. Tags are stripped so
    the practice voice never reads emotion markers aloud."""
    async def audio_stream():
        async for chunk in tts_service.stream_tts_chunks(
            text=body.text,
            language_code=body.lang,
            pace=body.pace,
            use_tags=False,
            speaker=body.voice_id,
        ):
            yield chunk

    return StreamingResponse(
        audio_stream(),
        media_type="audio/mpeg",
        headers={"Cache-Control": "no-store"},
    )


@router.post("/stt")
async def practice_stt(
    file: UploadFile = File(...),
    language_code: str = Form("hi-IN"),
    current_user: User = Depends(get_current_user),
):
    """Transcribe an uploaded audio file with the saaras REST endpoint."""
    audio = await file.read()
    if not audio:
        raise HTTPException(status_code=400, detail="empty audio upload")
    try:
        result = await stt_service.transcribe_rest(audio, language_code=language_code)
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"stt failed: {exc}")
    transcripts = result.get("transcripts") or []
    if transcripts and isinstance(transcripts, list):
        transcript = transcripts[0].get("transcript", "") if isinstance(transcripts[0], dict) else ""
    else:
        transcript = result.get("transcript", "")
    return {"transcript": transcript, "raw": result}
