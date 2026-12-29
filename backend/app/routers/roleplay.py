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
from sqlalchemy import select, update
from sqlalchemy.orm import Session

from app.config import settings
from app.db import get_db
from app.models import ChatMessage, ChatSession, ProgressStat, User
from app.routers.voices import load_voices
from app.services.auth_utils import get_current_user
from app.services import chat as chat_service
from app.services import glm, learning, quiz as quiz_service, research as research_service
from app.services.clean import strip_tool_calls
from app.services.options import (
    options_in,
    plain_question,
    question_number,
    split_options,
    split_quiz,
    with_options,
)
from app.services import phrases
from app.services import prism as prism_service
from app.services import tts as tts_service
from app.services.spoken import lang_code, script_share

router = APIRouter(prefix="/api/roleplay", tags=["roleplay"])

QUIZ_ROLES = ("teacher_tutor", "job_interview", "tech_recruiter")
COMPANY_TYPES = [
    "Software / IT Services", "Software Product (SaaS)", "AI / ML", "Semiconductor", "Deep Tech",
    "Electronics / Hardware", "Telecom", "Cybersecurity", "Cloud / Data", "Fintech", "E-commerce",
]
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


class RoleplayEndRequest(BaseModel):
    session_id: str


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
        if not content:
            continue
        role = "user" if m.sender == "user" else "assistant"
        # Show the model its own quiz format, with check and question as one turn.
        if m.verdict == "feedback":
            content = f"FEEDBACK: {content}"
        elif role == "assistant":
            text, options = split_options(content)
            if options and question_number(text):
                content = with_options(f"QUESTION: {plain_question(text)}", options)
        if role == "assistant" and history and history[-1]["role"] == role:
            history[-1]["content"] += f"\n{content}"
        else:
            history.append({"role": role, "content": content})
    return history


def _next_number(db: Session, session_id: str, question: str) -> int:
    """1 for a new quiz, else one more than the last question asked."""
    rows = db.scalars(
        select(ChatMessage.target_text)
        .where(ChatMessage.session_id == session_id, ChatMessage.sender == "assistant")
        .order_by(ChatMessage.id.desc())
    )
    for stored in rows:
        text, options = split_options(stored)
        if not options:
            continue
        number = question_number(text)
        if number is None:  # a subject list: the quiz starts again
            break
        return number if plain_question(text) == question else number + 1
    return 1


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


def _tool(name: str, description: str, argument: str) -> dict:
    return {"type": "function", "function": {
        "name": name,
        "description": description,
        "parameters": {"type": "object", "properties": {argument: {"type": "string"}}, "required": [argument]},
    }}


def _question_pending(db: Session, session_id: str) -> bool:
    stored = db.scalars(
        select(ChatMessage.target_text)
        .where(ChatMessage.session_id == session_id, ChatMessage.sender == "assistant")
        .order_by(ChatMessage.id.desc())
        .limit(1)
    ).first()
    text, options = split_options(stored or "")
    return bool(options and question_number(text))


@router.get("/roles")
def get_roles(current_user: User = Depends(get_current_user)):
    """Return the full roleplay role catalog."""
    return {"roles": load_roles()}


def _role_and_voice(role_id: str, voice_id: str | None) -> tuple[dict, str]:
    role = next((r for r in load_roles() if r.get("id") == role_id), None)
    if role is None:
        raise HTTPException(status_code=404, detail=f"unknown role_id: {role_id}")
    voice_id = voice_id or role.get("default_voice")
    gender = {"male_friend": "male", "female_friend": "female"}.get(role_id)
    if gender:
        genders = {v.get("id"): v.get("gender") for v in load_voices()}
        if genders.get(voice_id) != gender:
            raise HTTPException(
                status_code=400,
                detail=f"voice_id {voice_id} is not a {gender} voice for role {role_id}",
            )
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


_TAGS = re.compile(r"<[^<>\n]*>|\[[^\[\]\n]*\]")
# Broken tags: "<happy" or "LAUGH]". Two letters or more, so "x<y" stays.
_BROKEN = re.compile(r"[<\[]/?[A-Za-z_]{2,}|(?<![A-Za-z_])/?[A-Za-z_]{2,}[>\]]")


def strip_tags(text: str) -> str:
    """Remove emotion and sound tags, whole or broken, from text shown on screen."""
    text, previous = strip_tool_calls(text), None
    while text != previous:
        previous, text = text, _BROKEN.sub("", _TAGS.sub("", text))
    return re.sub(r"[ \t]{2,}", " ", text).strip()


async def _check_tags(response: dict) -> dict:
    """One Prism look at the whole filtered reply; filter again if it finds a tag."""
    shown = "\n".join(t for t in (response["feedback"], response["reply_text"], *response["options"]) if t)
    try:
        found = bool(shown) and await prism_service.has_tags(shown)
    except Exception as exc:
        print(f"tag check failed: {exc!r}")
        found = False
    if found:
        response["feedback"] = strip_tags(response["feedback"])
        response["reply_text"] = strip_tags(response["reply_text"])
        response["options"] = [strip_tags(o) for o in response["options"]]
    return response


def _reply_language(reply: str, native: str, target: str, current: str) -> str:
    """The language the model answered in, read from its script."""
    text = re.sub(r"\b(FEEDBACK|QUESTION|RESULT)\b", "", split_options(reply)[0])
    text = _TAGS.sub("", text)
    shares = {lang: script_share(text, lang) for lang in (target, native)}
    best = max(shares, key=shares.get)
    other = native if best == target else target
    clear = shares[best] > 0.5 and shares[best] > shares[other]
    return best if clear else (current or target)


def _reply(
    session: ChatSession,
    message: ChatMessage,
    voice_id: str,
    lang: str,
    check: ChatMessage | None = None,
) -> dict:
    text, options = split_options(message.target_text)
    feedback = check.target_text if check else ""
    # Spoken in this order: the check of the last answer, then the question.
    spoken = [feedback, text] if feedback else [text]
    return {
        "session_id": session.id,
        "message_id": message.id,
        "role_id": session.role_id,
        "voice_id": voice_id,
        "session_lang": session.session_lang or None,
        "feedback": strip_tags(feedback),
        "feedback_message_id": check.id if check else None,
        "question_no": question_number(text) if options else None,
        "reply_text": strip_tags(text),
        "options": [strip_tags(o) for o in options],
        "audio_cues": [{
            "chunk": chunk,
            # The arrow in the opening question should not be read aloud.
            "text": part.replace(" → ", " - "),
            "lang": lang,
            "voice_id": voice_id,
            "pace": 1.0,
        } for chunk, part in enumerate(spoken, 1)],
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
        history = _recent_history(db, session.id, limit=60 if body.role_id in QUIZ_ROLES else 12)
        while history and history[0]["role"] == "assistant":
            history.pop(0)

    ended_before = session.ended_at if session else None
    native = session.native_lang if session else body.native_lang
    target = session.target_lang if session else body.target_lang
    session_lang = session.session_lang if session else None
    utterance = body.user_text
    choosing = session_lang == ""  # the learner is answering the opening question
    recruiter = body.role_id == "tech_recruiter"
    asking_company = choosing and recruiter
    if choosing:
        history = []
        then = (
            "ask only which type of company they are preparing for, in one sentence without any list"
            if recruiter else "greet them and begin the scene as your instructions say"
        )
        utterance = (
            f'(You asked which language to talk in. The learner answered: "{body.user_text}". '
            f"Reply in that language and {then}.)"
        )
    reply_lang = lang_code(body.user_text) or session_lang or ("" if choosing else target)
    stored = session.research if session else None
    research = stored
    if recruiter and session and not choosing:
        data = research_service.load(stored)
        if stored == "" or (data and not data.get("results")):
            company = data.get("type") or body.user_text.strip()
            research = research_service.dump(company, await research_service.search(company))
            if stored == "":
                history = []
                utterance = f"(The learner chose the company type: {company}. Ask the first question.)"
    quiz = body.role_id in QUIZ_ROLES and not asking_company

    round_no = (session.quiz_round if session else None) or 1
    answered = (session.quiz_answered if session else None) or 0
    right = (session.quiz_right if session else None) or 0
    first_right = (session.quiz_first_right if session else None) or 0
    pending = quiz and session is not None and _question_pending(db, session.id)

    extra, tools, handlers = "", [], {}
    if quiz:
        extra = quiz_service.note(round_no, answered, right, first_right)
    if body.role_id == "teacher_tutor":
        tools.append(_tool("ask_glm", "Solve a very hard maths or science question.", "question"))
        handlers["ask_glm"] = glm.ask_glm
    if recruiter and research:
        extra += "\n" + research_service.prompt_block(research_service.load(research))

        async def change_company(company_type: str) -> str:
            nonlocal research, round_no, answered, right, pending
            current = research_service.load(research)
            if company_type.strip().casefold() != str(current.get("type", "")).casefold():
                research = research_service.dump(company_type, await research_service.search(company_type))
                round_no, answered, right, pending = 1, 0, 0, False
            return research_service.prompt_block(research_service.load(research))

        tools.append(_tool(
            "research_company_type",
            "Only when the learner asks to switch to a different company type.", "company_type"))
        handlers["research_company_type"] = change_company
    try:
        reply_text = await chat_service.generate_roleplay_turn(
            system_prompt=role["system_prompt"],
            user_utterance=utterance,
            target_lang=target,
            native_lang=native,
            session_lang=reply_lang,
            history=history,
            quiz=quiz,
            level=learning.level_for(db, user_id, target),
            extra=extra,
            tools=tools or None,
            handlers=handlers,
        )
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"roleplay generation failed: {exc}")

    reply_lang = _reply_language(reply_text, native, target, reply_lang)
    if choosing or session_lang:
        session_lang = reply_lang
    if asking_company:
        research = ""
        reply_text = with_options(split_options(reply_text)[0], COMPANY_TYPES)

    result = None
    if quiz:
        reply_text, result = quiz_service.take_result(reply_text)

    if not asking_company:  # the company types are the app's own fixed list
        spoken, options = split_options(reply_text)
        if options:
            reply_text = with_options(spoken, await options_in(options, reply_lang))

    if session is not None:
        db.refresh(session)
        if session.ended_at != ended_before:  # hung up while we were replying
            raise HTTPException(status_code=409, detail="roleplay has ended")

    if session is None:
        session = _new_session(role, user_id, voice_id, native, target, target)
        db.add(session)
        db.flush()
    else:
        # Keep the session header in sync with the turn actually played.
        session.role_id = body.role_id
        session.voice_id = voice_id
        session.session_lang = session_lang
        session.ended_at = None  # continued later from history
    session.research = research

    feedback = ""
    if quiz:
        spoken, options = split_options(reply_text)
        check, question = split_quiz(spoken)
        size = quiz_service.ROUND_SIZE[round_no]
        finished = False
        if pending and result and answered < size:
            answered += 1
            right += result == "right"
            finished = answered == size
        if finished:
            text, choices = quiz_service.summary(reply_lang, round_no, right, answered)
            if round_no == 1:
                first_right = right
            feedback, reply_text = check, with_options(text, [*choices])
        elif question and options:
            if answered >= size:  # the learner accepted the next round
                round_no, answered, right = 2 if round_no == 1 else 1, 0, 0
            question = plain_question(question)
            number = _next_number(db, session.id, question)
            feedback, reply_text = check, with_options(f"{number}) {question}", options)
        else:
            if options:  # a subject or topic list: the next quiz starts fresh
                round_no, answered, right = 1, 0, 0
            if check or question:
                reply_text = with_options(f"{check} {question}".strip(), options)
        session.quiz_round, session.quiz_answered = round_no, answered
        session.quiz_right, session.quiz_first_right = right, first_right

    db.add(ChatMessage(session_id=session.id, sender="user", narration_text=body.user_text))
    db.flush()
    check_message = None
    if feedback:  # its own row, so it has its own audio and replay
        check_message = ChatMessage(
            session_id=session.id,
            sender="assistant",
            target_text=feedback,
            audio_lang=reply_lang,
            verdict="feedback",
        )
        db.add(check_message)
        db.flush()
    message = ChatMessage(
        session_id=session.id, sender="assistant", target_text=reply_text, audio_lang=reply_lang
    )
    db.add(message)
    _bump_roleplay(db, user_id, target)
    session.updated_at = datetime.now(timezone.utc)
    db.commit()
    return await _check_tags(_reply(session, message, voice_id, reply_lang, check_message))


@router.post("/end")
def roleplay_end(
    body: RoleplayEndRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Hang up. The conversation stays in history as it is."""
    session = db.get(ChatSession, body.session_id)
    if session is None or session.client_id != str(current_user.id) or session.mode != "roleplay":
        raise HTTPException(status_code=404, detail="session not found")
    db.execute(
        update(ChatSession)
        .where(ChatSession.id == session.id)
        # Keeping updated_at leaves the history order unchanged.
        .values(ended_at=datetime.now(timezone.utc), updated_at=ChatSession.updated_at)
    )
    db.commit()
    return {"session_id": body.session_id, "ended": True}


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
