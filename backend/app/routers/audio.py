"""One audio file per AI message: synthesized once, then replayed from S3."""
import asyncio
import json
import uuid

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import Response, StreamingResponse
from pydantic import BaseModel
from sqlalchemy.orm import Session

from app.config import settings
from app.db import SessionLocal, get_db
from app.models import ChatMessage, User
from app.services import storage
from app.services import tts as tts_service
from app.services.auth_utils import get_current_user
from app.services.options import split_options
from app.services.spoken import without_brackets

router = APIRouter(prefix="/api/audio", tags=["audio"])


class MessageAudioRequest(BaseModel):
    voice_id: str | None = None


@router.post("/{message_id}")
async def message_audio(
    message_id: int,
    body: MessageAudioRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    user_id = str(current_user.id)
    message = db.get(ChatMessage, message_id)
    if message is None or message.sender != "assistant" or message.session.client_id != user_id:
        raise HTTPException(status_code=404, detail="message not found")
    headers = {"Cache-Control": "no-store"}

    if message.audio_id and storage.enabled():
        data = await asyncio.to_thread(storage.get, storage.reply_key(user_id, message.audio_id))
        if data:
            return Response(data, media_type="audio/mpeg", headers=headers)

    session = message.session
    if session.mode == "roleplay":
        lang = message.audio_lang or session.target_lang
        text = split_options(message.target_text)[0].replace(" → ", " - ")
        parts, use_tags = [(text, lang)], True
    else:
        # Target sentence first, then the explanation; a question only gets the answer.
        parts = [
            (message.target_text, session.target_lang),
            (without_brackets(message.narration_text), session.native_lang),
        ]
        if message.verdict in ("question", "chat"):
            parts = parts[1:]
        extra = json.loads(message.practice_extra or "{}")
        if extra.get("feedback"):
            parts.insert(0, (without_brackets(extra["feedback"]), session.native_lang))
        if "spoken" in extra:
            parts += [(text, lang) for text, lang in extra["spoken"]]
        else:  # messages saved before examples were read in full
            parts += [(sentence, session.target_lang) for sentence in extra.get("examples", [])]
        use_tags = False
    parts = [(text, lang) for text, lang in parts if text]
    voice = body.voice_id or session.voice_id or settings.tts_speaker

    shared_key = None
    if session.role_id in ("teacher_tutor", "job_interview") and parts and storage.enabled():
        shared_key = storage.question_key(session.role_id, parts[0][1], voice, parts[0][0])
        data = await asyncio.to_thread(storage.get, shared_key)
        if data:
            return Response(data, media_type="audio/mpeg", headers=headers)

    async def audio_stream():
        merged = bytearray()
        for text, lang in parts:
            async for chunk in tts_service.stream_tts_chunks(
                text=text, language_code=lang, use_tags=use_tags, speaker=voice
            ):
                merged.extend(chunk)
                yield chunk
        if merged and shared_key:
            try:
                await asyncio.to_thread(storage.put, shared_key, bytes(merged))
            except Exception as exc:  # playback already succeeded
                print(f"saving question audio failed: {exc}")
        elif merged and storage.enabled():
            audio_id = str(uuid.uuid4())
            try:
                await asyncio.to_thread(storage.put, storage.reply_key(user_id, audio_id), bytes(merged))
                with SessionLocal() as own:
                    own.get(ChatMessage, message_id).audio_id = audio_id
                    own.commit()
            except Exception as exc:  # playback already succeeded
                print(f"saving reply audio failed: {exc}")

    return StreamingResponse(audio_stream(), media_type="audio/mpeg", headers=headers)
