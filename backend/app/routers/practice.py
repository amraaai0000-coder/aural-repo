import asyncio
import json
import struct
import time
import unicodedata
import uuid
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from fastapi.responses import StreamingResponse
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.db import get_db
from app.config import settings
from app.models import ChatMessage, ChatSession, ProgressStat, TurnRecord, User
from app.routers.roleplay import strip_tags
from app.services.auth_utils import get_current_user
from app.services import chat as chat_service
from app.services import learning
from app.services import phrases
from app.services import prism as prism_service
from app.services import stt as stt_service
from app.services import tts as tts_service
from app.services import translate as translate_service
from app.services import reply_format
from app.services.spoken import script_share, without_brackets

router = APIRouter(prefix="/api/practice", tags=["practice"])


class PracticeTurnRequest(BaseModel):
    user_text: str
    expected_phrase: str | None = None
    native_lang: str
    target_lang: str
    session_id: str | None = None
    voice_id: str | None = None
    turn_id: str | None = None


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
        title="Learn",
    )
    db.add(session)
    return session


def _claim_turn(db: Session, key: str) -> dict | None:
    """Reserve a turn_id. Returns the stored reply if this turn already finished."""
    record = db.get(TurnRecord, key)
    if record is not None:
        if record.response:
            return json.loads(record.response)
        created = record.created_at.replace(tzinfo=record.created_at.tzinfo or timezone.utc)
        if datetime.now(timezone.utc) - created < timedelta(seconds=90):
            raise HTTPException(status_code=409, detail="This turn is already being processed.")
        return None
    db.add(TurnRecord(key=key))
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=409, detail="This turn is already being processed.")
    return None


def _similarity(a: str, b: str) -> float:
    """0..1 overlap of two sentences: shared words or shared letter pairs,
    whichever is higher, so word endings do not count as a full mismatch."""
    words_a, words_b = ({w for w in map(_norm, t.split()) if w} for t in (a, b))
    pairs_a, pairs_b = (
        {s[i:i + 2] for i in range(len(s) - 1)} or {s} for s in (_norm(a), _norm(b))
    )
    if not words_a or not words_b:
        return 0.0
    words = len(words_a & words_b) / len(words_a | words_b)
    return max(words, 2 * len(pairs_a & pairs_b) / (len(pairs_a) + len(pairs_b)))


async def _translate(text: str, source: str, target: str, deadline: float) -> str | None:
    """Translation within the turn's time budget, or None."""
    limit = min(settings.translate_timeout, deadline - time.monotonic())
    if limit < 0.5:
        return None
    try:
        return await asyncio.wait_for(translate_service.translate_text(text, source, target), limit)
    except Exception as exc:
        print(f"translation failed: {exc!r}")
        return None


async def _checked(out: dict, coach_args: dict, deadline: float) -> dict:
    """Translate the corrected sentence back and compare it with the meaning.
    On a mismatch ask the coach once more; the learner is never asked."""
    native, target = coach_args["native_lang"], coach_args["target_lang"]
    back = await _translate(out["corrected"], target, native, deadline)
    if back is None:
        return out
    score = _similarity(back, out["meaning_native"])
    if score >= settings.practice_match_threshold or deadline - time.monotonic() < settings.practice_retry_min:
        return out
    second = await chat_service.generate_practice_turn(
        **coach_args,
        feedback=(
            f"Your last answer had corrected={out['corrected']!r} and "
            f"meaning_native={out['meaning_native']!r}, but translating corrected back gives "
            f"{back!r}. The meanings do not match: fix corrected or fix meaning_native."
        ),
    )
    if second is None or (chat_service._review(coach_args["task"], second, target)[1]
                          < chat_service._review(coach_args["task"], out, target)[1]):
        return out  # never trade a complete reply for a poorer one
    back = await _translate(second["corrected"], target, native, deadline)
    if back is None:  # no time left to compare; the retry was asked to fix it
        return second
    return second if _similarity(back, second["meaning_native"]) >= score else out


# What to say next, by (question the app asked, learner's answer). "give" is not
# here: it asks the coach for a sentence.
_SETUP_REPLY = {
    ("help_offer", "yes"): "rules", ("help_offer", "no"): "ask_start",
    ("rules", "understood"): "ask_start", ("rules", "again"): "rules",
    ("ask_start", "self"): "say_yours", ("ask_start", "try"): "try_target",
}


async def _understand(
    expected: str, phrase_en: str, said: str, native_lang: str, target_lang: str, deadline: float,
    said_as: str = "", step: str = "",
) -> tuple[str, str | None, float]:
    """(intent, grade, probability). Grade is set only for an attempt.

    said_as is the current sentence's sound in the learner's script, which is
    how speech-to-text often writes it. step is the setup question last asked."""
    if not _norm(said):
        return "unclear", None, 0.0
    exact = [expected, said_as] + ([phrase_en] if target_lang == "en-IN" else [])
    if any(e and _norm(e) == _norm(said) for e in exact):
        return "attempt", "correct", 1.0
    current_words = {_norm(w) for w in f"{expected} {said_as}".split()}
    if phrases.is_greeting(said) and not {_norm(w) for w in said.split()} <= current_words:
        return "greet", None, 1.0  # no model call needed
    try:
        result = await asyncio.wait_for(
            prism_service.classify(
                expected, said, chat_service.LANG_NAMES.get(target_lang, target_lang),
                step=step if step in prism_service.STEPS else "",
                offered_next=step == "offer_next"),
            min(settings.prism_timeout, deadline - time.monotonic()),
        )
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"prism grading failed: {exc}")
    intent, probability = result["intent"], result["intent_p"]
    reply = result.get("step")
    if (step, reply) in _SETUP_REPLY or (step == "ask_start" and reply == "give"):
        if result.get("step_p", 0.0) >= settings.prism_threshold:
            return f"step:{reply}", None, result["step_p"]
    if intent in ("greet", "help"):
        if expected and max(_similarity(said, expected), _similarity(said, said_as)) >= 0.5:
            intent = "attempt"  # they are saying the current sentence
        elif expected and result["form"] == "right" and result["form_p"] >= settings.prism_threshold:
            return "own_right", None, probability
        else:  # a fixed, harmless reply needs less certainty than a grade
            return (intent if probability >= 0.4 else "chat"), None, probability
    if intent is None or probability < settings.prism_threshold:
        # There are words, so the learner spoke; only an empty transcript is unclear.
        # When unsure, answer talk rather than grade it, unless it is correct target language.
        if intent == "translate":
            return intent, None, probability
        sure_form = result["form"] if result["form_p"] >= settings.prism_threshold else None
        if sure_form != "right":
            if intent in chat_service.ANSWER_TASKS:
                return intent, None, probability
            not_target = sure_form == "other" or (
                script_share(said, native_lang) > script_share(said, target_lang))
            if intent in (None, "own_sentence", "attempt") and not_target:
                return "chat", None, probability
        return "own_sentence", None, probability
    if intent == "attempt" and not expected:
        intent = "own_sentence"
    if intent == "own_sentence" and result["form"] == "right" and result["form_p"] >= settings.prism_threshold:
        return "own_right", None, probability
    if intent != "attempt":
        return intent, None, probability
    if result["grade"] is None or result["grade_p"] < settings.prism_threshold:
        return "attempt", "wrong", result["grade_p"]
    return "attempt", result["grade"], result["grade_p"]


@router.post("/turn")
async def practice_turn(
    body: PracticeTurnRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """One practice turn. A repeated turn_id returns the first reply again."""
    user_id = str(current_user.id)
    key = f"{user_id}:{body.turn_id}"[:120] if body.turn_id else None
    if key:
        stored = _claim_turn(db, key)
        if stored is not None:
            return stored
    try:
        response = await _run_turn(body, user_id, db)
        if key:
            db.get(TurnRecord, key).response = json.dumps(response, ensure_ascii=False)
        db.commit()
    except Exception:
        db.rollback()
        if key:
            record = db.get(TurnRecord, key)
            if record is not None:
                db.delete(record)
                db.commit()
        raise
    return response


async def _run_turn(body: PracticeTurnRequest, user_id: str, db: Session) -> dict:
    """Decide intent, grade an attempt, coach, and check a correction.

    The sentence to compare with is the server's last one; body.expected_phrase
    is ignored. It changes only when the learner says their own sentence or
    asks for the next one.
    """
    deadline = time.monotonic() + settings.practice_budget
    session: ChatSession | None = None
    messages: list[ChatMessage] = []
    if body.session_id:
        session = _get_or_create_session(
            db, body.session_id, user_id, body.native_lang, body.target_lang
        )
        messages = list(db.scalars(
            select(ChatMessage)
            .where(ChatMessage.session_id == session.id)
            .order_by(ChatMessage.id.desc())
            .limit(8)
        ))  # newest first

    replies = [m for m in messages if m.sender == "assistant"]
    same_pair = session is None or session.target_lang == body.target_lang
    last = replies[0] if replies and same_pair else None
    phrase_en = (last.target_en or "") if last else ""
    expected = (last.target_text or phrase_en) if last else ""
    said = body.user_text.strip()

    extra = json.loads(last.practice_extra or "{}") if last else {}
    said_as, step = extra.get("pronunciation", ""), extra.get("step", "")
    intent, grade, confidence = await _understand(
        expected, phrase_en, said, body.native_lang, body.target_lang, deadline, said_as, step
    )
    setup = ""  # key of a fixed setup reply: no coach call for these
    if intent == "step:give":
        intent = "next"
    elif intent.startswith("step:"):
        setup, intent = _SETUP_REPLY[step, intent[5:]], "chat"
    elif intent in ("greet", "help"):
        setup, intent = ("hello" if intent == "greet" else "help_offer"), "chat"
    # A right sentence of their own moves on like a correct attempt, but scores no points.
    own_right = intent == "own_right"
    if own_right:
        intent = "own_sentence"
    task = {"unclear": None, "question": "question", "chat": "chat", "next": "next",
            "own_sentence": "own", "translate": "translate", "attempt": grade}[intent]
    if own_right:
        task = "correct"

    level = learning.level_for(db, user_id, body.target_lang)
    recent = learning.attempts(db, user_id, body.target_lang, limit=10)
    share = learning.accuracy(recent)
    difficulty = last.difficulty if last else None
    wanted = learning.next_difficulty(difficulty, level, recent)
    target_name = chat_service.LANG_NAMES.get(body.target_lang, body.target_lang)
    level_note = f"The learner's level in {target_name} is {level}: {learning.LEVEL_GUIDE[level]}."
    if share is not None:
        level_note += f" Recent accuracy: {round(share * 100)}%."
    attempted = difficulty  # points are for the sentence the learner just said
    if task in chat_service.NEW_PHRASE_TASKS:
        level_note += f" Next phrase difficulty: {wanted} of 5."

    target_phrase_en, target_text = phrase_en, expected
    scene = (session.scene or "") if session else ""
    meaning, example = "", {"present": "", "past": "", "future": ""}
    spoken: list[tuple[str, str]] = []
    feedback = ""
    answering = task in chat_service.ANSWER_TASKS  # no new sentence to show
    unanswered = False  # question or translate with nothing new to show
    sounded: tuple[str, str] | None = None  # (sentence, its sound)
    if task is None:
        narration = phrases.say_again(body.native_lang)
        next_step = step  # noise does not lose the question asked
    elif setup:
        narration = phrases.setup(body.native_lang, setup)
        answering = unanswered = True
        next_step = setup if setup in prism_service.STEPS else ""
    else:
        next_step = ""
        history = []
        for m in reversed(messages):
            if m.sender == "user":
                history.append({"role": "user", "content": m.narration_text or ""})
            elif history:  # the model expects the history to start with the learner
                # Sentence only: an old explanation in the wrong language gets copied.
                history.append({"role": "assistant", "content": json.dumps(
                    {"corrected": m.target_text}, ensure_ascii=False)})
        used = [r.target_en for r in replies if r.target_en]
        coach_args = dict(
            native_lang=body.native_lang,
            target_lang=body.target_lang,
            task=task,
            said=said,
            current_target=expected,
            corrected="",
            current_en=phrase_en,
            scene=scene,
            level_note=level_note,
            history=history,
            used=used,
            deadline=deadline,
        )
        if task == "question" and last:
            coach_args["last_message"] = "\n".join(t for t in (
                extra.get("feedback", ""), last.narration_text or "", *extra.get("lines", [])) if t)
        out = await chat_service.generate_practice_turn(**coach_args)
        if out is not None and task in chat_service.CORRECTION_TASKS | {"correct"}:
            out = await _checked(out, coach_args, deadline)

        if out is None:
            new = task in chat_service.NEW_PHRASE_TASKS
            unanswered = task in chat_service.ASK_TASKS
            answering = answering or unanswered
            fixed = (phrases.carry_on if new else
                     phrases.no_answer if unanswered else
                     phrases.say_again if task in chat_service.ANSWER_TASKS else
                     phrases.try_again)(body.native_lang)
            if task in chat_service.FEEDBACK_TASKS:
                feedback, narration = fixed, ""
            else:
                narration = fixed
            if new:
                target_phrase_en = next(
                    (p for p in phrases.FALLBACK_PHRASES if p not in used), phrases.FALLBACK_PHRASES[0])
                target_text = await _translate(
                    target_phrase_en, "en-IN", body.target_lang, deadline) or ""
                if not chat_service.in_script(target_text, body.target_lang):
                    target_text, target_phrase_en = expected, phrase_en
        else:
            if task in chat_service.NEW_PHRASE_TASKS:
                difficulty = out.get("difficulty") or wanted
            elif task in ("own", "translate", "question"):
                difficulty = out.get("difficulty") or difficulty
            if out["scene"] and (task == "next" or not scene):
                scene = out["scene"][:200]
            if chat_service.gives_sentence(task, out):
                answering = False
            if not answering:
                sentence = without_brackets(strip_tags(out["corrected"]))
                if task in ("own", "next", "translate", "correct", "question"):
                    target_phrase_en = out["next_phrase_en"]
                if not chat_service.in_script(sentence, body.target_lang):  # empty or wrong script
                    if sentence:  # the words describe the rejected sentence
                        out["words"] = []
                    english = out["next_phrase_en"]
                    sentence = await _translate(
                        english, "en-IN", body.target_lang, deadline) if english else None
                if chat_service.in_script(sentence or "", body.target_lang):
                    target_text = sentence
                else:  # keep the last sentence; the new one's details do not belong to it
                    target_text, target_phrase_en = expected, phrase_en
                    if task not in ("close", "wrong"):
                        out["words"], out["example"], out["meaning_native"] = [], {}, ""
                if body.target_lang == "en-IN":
                    target_phrase_en = target_text

            for key in ("intro", "meaning_native"):
                out[key] = strip_tags(out[key])
            out["words"] = [{k: strip_tags(v) for k, v in w.items()} for w in out["words"]]
            out["example"] = {t: {k: strip_tags(v) for k, v in item.items()}
                              for t, item in out["example"].items()}
            if answering:
                out["words"], out["example"] = [], {}
            if answering:
                next_step = "offer_next" if task == "question" and expected else ""
            # The reply's texts and the sentence's sound are fetched together.
            built, heard = await asyncio.gather(
                reply_format.build(
                    out, "" if answering else target_text,
                    body.native_lang, body.target_lang, deadline,
                    said=f"{said} {expected}" if answering else said),
                reply_format.sound(target_text or "", body.target_lang, body.native_lang, deadline))
            sounded = (target_text, heard)
            meaning, spoken = built["meaning"], built["spoken"]
            example = built["example"]
            narration = built["explanation"]
            if task in chat_service.FEEDBACK_TASKS:
                feedback = built["intro"]
            else:
                narration = " ".join(t for t in (built["intro"], narration) if t)
            # A new sentence with its examples needs no "please try again".
            if not (feedback or narration) and (
                    answering or not target_text or task in ("close", "wrong", "correct")):
                fallback = phrases.say_again if answering else phrases.try_again
                narration = fallback(body.native_lang)

    # Also covers an older sentence that was stored in the wrong script.
    if target_text and not chat_service.in_script(target_text, body.target_lang):
        target_text = await _translate(
            target_phrase_en, "en-IN", body.target_lang, deadline) if target_phrase_en else None
        if not chat_service.in_script(target_text or "", body.target_lang):
            target_text = ""

    if not target_text or unanswered:
        pronunciation = ""
    elif sounded and sounded[0] == target_text:
        pronunciation = sounded[1]
    else:
        pronunciation = await reply_format.sound(
            target_text, body.target_lang, body.native_lang, deadline)

    if session is None:
        session = _get_or_create_session(db, None, user_id, body.native_lang, body.target_lang)
    session.native_lang, session.target_lang = body.native_lang, body.target_lang
    session.scene = scene or None
    if said:
        db.add(ChatMessage(
            session_id=session.id, sender="user",
            narration_text=said, target_en=phrase_en or None,
        ))
        db.flush()
    verdict = grade or intent
    reply = ChatMessage(
        session_id=session.id,
        sender="assistant",
        narration_text=narration,
        target_text=target_text,
        target_en=target_phrase_en,
        # Stored as an answer, so history and replay skip the old sentence.
        verdict="question" if unanswered else verdict,
        difficulty=difficulty or wanted,
        confidence=confidence if grade else None,
        practice_extra=json.dumps(
            {"pronunciation": pronunciation or (said_as if unanswered else ""),
             "step": next_step, "feedback": feedback, "spoken": spoken,
             "lines": [v for v in example.values() if v]}, ensure_ascii=False),
    )
    db.add(reply)
    if grade:
        learning.add_points(db, user_id, body.target_lang, grade, attempted or difficulty or wanted, confidence)
    if intent != "unclear":  # noise and empty turns do not count for the streak
        _bump_progress(db, user_id, body.target_lang)
    session.updated_at = datetime.now(timezone.utc)
    db.flush()

    # Screen and voice order: verdict, sentence, explanation, examples.
    corrected = "" if answering else target_text
    shown = f"{corrected} ({pronunciation})" if corrected and pronunciation else corrected
    cues = [(corrected, body.target_lang), (without_brackets(narration), body.native_lang)]
    if feedback:
        cues.insert(0, (without_brackets(feedback), body.native_lang))
        # The app always draws "corrected" first, so send the ordered text as one block.
        narration = "\n".join(t for t in (feedback, shown, narration) if t)
        shown = ""
    cues += spoken
    return {
        "session_id": session.id,
        "message_id": reply.id,
        "intent": intent,
        "verdict": verdict,
        "confidence": confidence,
        "narration": narration,
        # The session keeps the current sentence; it is just not sent again.
        "target_phrase_en": "" if unanswered else target_phrase_en,
        "target_text": "" if unanswered else target_text,
        "corrected": shown,
        "meaning_native": meaning,
        "explanation": narration,
        "example": example,
        "audio_cues": [
            {"chunk": i, "text": text, "lang": lang, "voice_id": body.voice_id, "pace": 1.0}
            for i, (text, lang) in enumerate((c for c in cues if c[0]), start=1)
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


def _dictate_vocabulary(expected_phrase: str) -> list[dict]:
    """Words of the expected phrase as Dictate vocabulary entries."""
    words: list[str] = []
    for raw in (expected_phrase or "").split():
        word = raw.strip(".,!?;:\"'()")
        if len(word) >= 3 and word not in words:
            words.append(word)
    return [{"word": word} for word in words[:40]]


FALLBACK_CHUNK_SECONDS = 25


def _split_wav(audio: bytes, seconds: int = FALLBACK_CHUNK_SECONDS) -> list[bytes]:
    """Cut a WAV into valid WAV files of at most this length. Anything that is
    not a readable WAV is returned unchanged, as one piece."""
    if len(audio) < 12 or audio[:4] != b"RIFF" or audio[8:12] != b"WAVE":
        return [audio]
    fmt = data = None
    offset = 12
    while offset + 8 <= len(audio):
        tag = audio[offset:offset + 4]
        size = struct.unpack_from("<I", audio, offset + 4)[0]
        body = offset + 8
        if tag == b"fmt ":
            fmt = audio[body:body + size]
        elif tag == b"data":
            # Streaming recorders may leave the size as 0 or too large.
            data = audio[body:body + size] if size else audio[body:]
            break
        offset = body + size + size % 2
    if fmt is None or len(fmt) < 16 or not data:
        return [audio]
    channels, rate = struct.unpack_from("<HI", fmt, 2)
    bits = struct.unpack_from("<H", fmt, 14)[0]
    frame = channels * ((bits + 7) // 8)
    step = seconds * rate * frame
    if step <= 0:
        return [audio]
    if len(data) <= step:
        return [audio]
    fmt_chunk = b"fmt " + struct.pack("<I", len(fmt)) + fmt + b"\0" * (len(fmt) % 2)
    pieces = []
    for start in range(0, len(data), step):
        part = data[start:start + step]
        body = b"WAVE" + fmt_chunk + b"data" + struct.pack("<I", len(part)) + part + b"\0" * (len(part) % 2)
        pieces.append(b"RIFF" + struct.pack("<I", len(body)) + body)
    return pieces


def _rest_transcript(result: dict) -> str:
    transcripts = result.get("transcripts") or []
    if transcripts and isinstance(transcripts, list):
        return transcripts[0].get("transcript", "") if isinstance(transcripts[0], dict) else ""
    return result.get("transcript", "")


@router.post("/stt")
async def practice_stt(
    file: UploadFile = File(...),
    language_code: str = Form("unknown"),
    expected_phrase: str = Form(""),
    current_user: User = Depends(get_current_user),
):
    """Turn the learner's clip into finished text with Sarvam Dictate.

    Falls back to the saaras REST endpoint if Dictate fails, sending long WAV
    audio in pieces of at most 25 seconds.
    """
    audio = await file.read()
    if not audio:
        raise HTTPException(status_code=400, detail="empty audio upload")
    lang = "" if language_code in ("", "unknown") else language_code
    try:
        result = await stt_service.dictate_clip(
            audio,
            language_code=lang or None,
            mode="codemix",
            vocabulary=_dictate_vocabulary(expected_phrase) or None,
        )
        text = (result.get("text") or result.get("transcript") or "").strip()
        return {"transcript": text, "raw": result}
    except Exception:
        pass
    results = []
    try:
        for piece in _split_wav(audio):
            results.append(await stt_service.transcribe_rest(
                piece, language_code=language_code, mode="codemix"
            ))
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"stt failed: {exc}")
    texts = (_rest_transcript(result) for result in results)
    transcript = " ".join(text.strip() for text in texts if text and text.strip())
    return {"transcript": transcript, "raw": results[0] if len(results) == 1 else {"chunks": results}}
