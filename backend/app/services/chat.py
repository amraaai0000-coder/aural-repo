import asyncio
import json
import re
import time
from pathlib import Path

from app.config import settings
from app.services import http
from app.services.clean import strip_tool_calls
from app.services.learning import LEVEL_GUIDE
from app.services.spoken import is_pronunciation, without_brackets

LANG_NAMES = {
    "en-IN": "English", "hi-IN": "Hindi", "bn-IN": "Bengali", "gu-IN": "Gujarati",
    "kn-IN": "Kannada", "ml-IN": "Malayalam", "mr-IN": "Marathi", "od-IN": "Odia",
    "pa-IN": "Punjabi", "ta-IN": "Tamil", "te-IN": "Telugu",
}

_JSON_BLOCK = re.compile(r"\{.*\}", re.DOTALL)
GRAMMAR_DIR = Path(__file__).resolve().parent.parent / "data" / "grammar"


def _headers() -> dict:
    return {"api-subscription-key": settings.sarvam_api_key}


def _content(resp_json: dict) -> str:
    choices = resp_json.get("choices", [])
    if not choices:
        return ""
    return choices[0].get("message", {}).get("content", "")


async def _chat(
    messages: list[dict], temperature: float = 0.6, timeout: float | None = None, max_tokens: int = 600
) -> str:
    payload = {"model": settings.llm_model, "messages": messages, "temperature": temperature, "max_tokens": max_tokens}
    url = f"{settings.llm_base_url}/chat/completions"
    resp = await http.client.post(
        url, json=payload, headers=_headers(), timeout=timeout or settings.roleplay_timeout
    )
    resp.raise_for_status()
    return strip_tool_calls(_content(resp.json()) or "")


async def _chat_with_tools(messages: list[dict], tools: list[dict], handlers: dict) -> str:
    """Function calling: at most one round of tools, then a plain answer."""
    url = f"{settings.llm_base_url}/chat/completions"
    try:
        resp = await http.client.post(
            url,
            json={"model": settings.llm_model, "messages": messages, "temperature": 0.6,
                  "max_tokens": 600, "tools": tools, "tool_choice": "auto"},
            headers=_headers(),
            timeout=settings.roleplay_timeout,
        )
        resp.raise_for_status()
        message = resp.json()["choices"][0]["message"]
        calls = message.get("tool_calls") or []
        if not calls:
            text = strip_tool_calls(message.get("content") or "")
            return text or await _chat(messages)
        follow = [*messages, {"role": "assistant", "content": message.get("content") or "", "tool_calls": calls}]
        for call in calls:
            try:
                function = call["function"]
                result = await handlers[function["name"]](**json.loads(function.get("arguments") or "{}"))
            except Exception as exc:
                print(f"tool call failed: {exc!r}")
                result = "The tool is not available. Answer from your own knowledge."
            follow.append({"role": "tool", "tool_call_id": call.get("id"), "content": result})
        return await _chat(follow)
    except Exception as exc:
        print(f"tool turn failed, answering without tools: {exc!r}")
        return await _chat(messages)


def _parse_practice_json(raw: str) -> dict:
    """The model is told to answer with strict JSON, but guard against
    markdown fences or stray text around the object."""
    text = raw.strip()
    if not text.startswith("{"):
        match = _JSON_BLOCK.search(text)
        if match:
            text = match.group(0)
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        return {}
    if not isinstance(data, dict):
        return {}
    out = {
        k: str(data.get(k) or "").strip()
        for k in ("corrected", "meaning_native", "explanation", "next_phrase_en", "scene")
    }
    example = data.get("example") if isinstance(data.get("example"), dict) else {}
    try:
        out["difficulty"] = min(5, max(1, int(data.get("difficulty"))))
    except (TypeError, ValueError):
        out["difficulty"] = None
    out["corrected"] = without_brackets(out["corrected"])
    out["pronunciation"] = str(data.get("pronunciation") or "")
    out["example"] = {k: str(example.get(k) or "").strip() for k in ("present", "past", "future")}
    return out


def load_grammar(lang: str) -> str:
    """Grammar notes of one language, or "" when there are none."""
    if lang not in LANG_NAMES:
        return ""
    try:
        return (GRAMMAR_DIR / f"{lang}.md").read_text(encoding="utf-8")
    except OSError:
        return ""


PRACTICE_SYSTEM = """You are a grammar and sentence coach in a speaking practice app.
The learner speaks {native} and is learning {target}.

Six rules:
1. A question gets a direct answer. "Which verb is it?" means: give the verb, its root form and its tense. No praise and no new sentence.
2. Correct the learner's OWN sentence, in the shape "you said -> correct sentence -> why". Never replace it with a sentence of your own.
3. When they are right, do not just say "well done": name the grammar that was right.
4. Every new sentence gets a breakdown in easy words: what each word or ending does here and which tense it marks. Naming only the word order is not enough.
5. Give one similar example in present, past and future, and say which ending or word marks the tense in each.
6. The learner is in control. Stay on the current sentence until they try it or say "next". Never move on by yourself.

Correction rules:
- Keep as many of the learner's own words as you can; change only what is wrong.
- Natural spoken and casual forms are correct. Do not call them mistakes.
- You only see speech-to-text, so never comment on pronunciation, spelling or punctuation.
- NEVER ask "did you mean ...?" or ask them to confirm the meaning. If a meaning seems off, fix it yourself.

Reply with strict JSON only, no markdown, no code fences, no emotion or sound tags:
{{"corrected": string, "pronunciation": string, "meaning_native": string, "explanation": string, "example": {{"present": string, "past": string, "future": string}}, "next_phrase_en": string, "scene": string, "difficulty": number}}
- Round brackets hold only pronunciation: how the {target} words just before them SOUND, spelled in {native} script. Never a meaning or translation, never {target} script, never Latin letters unless {native} is English. Use brackets for nothing else.
- corrected: the correct sentence in {target}, in its own script, with no brackets and no meaning. It is spoken first.
- pronunciation: the sound of the whole of corrected, spelled in {native} script, without brackets. It is not a translation.
- meaning_native: only the plain meaning of corrected, in {native}.
- explanation: in {native}, easy everyday words, at most 60 words besides the brackets: how the grammar is used, word by word and ending by ending. Shape for every {target} word or ending: WORD (SOUND) means MEANING, or WORD (SOUND) is for JOB. WORD is in {target} script, SOUND is that word's sound in {native} script, everything else is in {native}. Never use the = sign.
- example: present, past and future, each one line. Shape: in this tense we say: SENTENCE (SOUND) — it means MEANING. ENDING (SOUND) is for this tense. SENTENCE and ENDING are in {target} script, SOUND is in {native} script, everything else is in {native}. Empty strings when the task asks for none.
- No headings or labels such as "Present:" or "Explanation:" in any text.
- next_phrase_en: English, only when the task asks for it, otherwise "".
- scene: the situation in 2 to 4 English words.
- difficulty: 1 (very easy) to 5 (hard), for the sentence you give in corrected."""

_TASKS = {
    "correct": "The learner said the current sentence correctly. corrected is the current sentence. explanation names the grammar they got right and says they can ask a question or say next. next_phrase_en is empty.",
    "close": "The learner tried the current sentence with a small mistake. corrected is that sentence, keeping their valid words. explanation: you said ..., the correct form is ..., because ... . Ask them to try again. next_phrase_en is empty.",
    "wrong": "The learner tried the current sentence but the meaning changed or a key part is missing. corrected is the current sentence, keeping their valid words. explanation: you said ..., the correct form is ..., because ... . Ask them to try again. next_phrase_en is empty.",
    "own": "The learner said a sentence of their own. Correct THEIR sentence, keeping their meaning; if they spoke {native}, corrected is its natural {target} form. explanation: what they said, the correct sentence and why; if nothing was wrong, say which grammar is right. next_phrase_en is the English meaning of corrected.",
    "question": "The learner asked a question about the current sentence or the language. Answer it directly in explanation. No praise and no new sentence. corrected and next_phrase_en are empty, example strings are empty.",
    "translate": "The learner asks how to say something in {target}. corrected is only that phrase in {target}, without their question. explanation: only its grammar, do not repeat the whole sentence. next_phrase_en is the English meaning of corrected.",
    "next": "Give the next natural sentence of the same scene, or a first easy sentence. corrected is that sentence in {target}, next_phrase_en is its English form, explanation breaks it down.",
}
NEW_PHRASE_TASKS = {"next"}
CORRECTION_TASKS = {"close", "wrong", "own", "translate"}


def _usable(task: str, data: dict) -> bool:
    if not data.get("explanation"):
        return False
    if task in NEW_PHRASE_TASKS:
        return bool(data.get("next_phrase_en"))
    if task in CORRECTION_TASKS:
        return bool(data.get("corrected") and data.get("meaning_native"))
    return True


async def generate_practice_turn(
    native_lang: str,
    target_lang: str,
    task: str,
    said: str,
    current_target: str = "",
    corrected: str = "",
    current_en: str = "",
    scene: str = "",
    level_note: str = "",
    history: list[dict] | None = None,
    used: list[str] | None = None,
    feedback: str = "",
    deadline: float | None = None,
) -> dict | None:
    """One coach reply. The caller decides whether the sentence repeats or changes.
    Retries once on a failed or malformed reply, or one whose pronunciation is not
    one, within the deadline. None when there is no usable reply."""
    native = LANG_NAMES.get(native_lang, native_lang)
    target = LANG_NAMES.get(target_lang, target_lang)
    system = PRACTICE_SYSTEM.format(native=native, target=target)
    notes = load_grammar(target_lang)
    if notes:
        system += f"\n\nGrammar notes for {target}:\n{notes}"
    prompt = (
        f"Scene: {scene or 'not chosen yet'}. "
        f"said (the learner's words): {said!r}. "
        f"current_target (the sentence they heard): {current_target!r}. "
        f"Its English form: {current_en!r}. "
        f"corrected (already known, may be empty): {corrected!r}. "
        f"{_TASKS[task].format(native=native, target=target)} {level_note} "
    )
    if task in NEW_PHRASE_TASKS:
        prompt += f"The new sentence must not be one of: {used or []}. "
    if feedback:
        prompt += feedback
    messages = [
        {"role": "system", "content": system},
        *(history or []),
        {"role": "user", "content": prompt},
    ]
    spare = None
    for _ in range(2):
        limit = settings.coach_timeout
        if deadline is not None:
            limit = min(limit, deadline - time.monotonic())
        if limit < 1:
            break
        try:
            raw = await asyncio.wait_for(
                _chat(messages, timeout=limit, max_tokens=settings.practice_max_tokens), limit
            )
        except Exception as exc:
            print(f"coach call failed: {exc!r}")
            continue
        data = _parse_practice_json(raw)
        if not _usable(task, data):
            continue
        if task not in NEW_PHRASE_TASKS | CORRECTION_TASKS or is_pronunciation(
            data["pronunciation"], data["meaning_native"], native_lang
        ):
            return data
        spare = spare or data
    return spare


ROLEPLAY_STYLE = (
    "Stay in character. The learner speaks {native} and is practicing {target}. "
    "Reply ONLY in {session}; if the learner asks to change the language, reply in the one they "
    "ask for, {native} or {target}. Correct mistakes only in {target}: if the learner's last "
    "message was in {target} and has a mistake, start with one line giving the natural "
    "{target} version, then continue the scene. If the message was not in {target}, "
    "do not translate or repeat it; just continue. Keep it short and simple. "
    "Put an emotion or sound tag only at the very start of the reply, never inside a "
    "sentence, and write tags exactly as <happy> or [LAUGH], never as [/happy]."
)


QUIZ_STYLE = (
    "Quiz and interview reply format. Write every quiz or interview question after the marker "
    "QUESTION: with no number (the app numbers it) and no answer choices in its text, then the "
    "OPTIONS line. When the learner has just answered a question, start with the marker FEEDBACK: "
    "and one or two short sentences in {session} saying whether the answer is right, naming the "
    "correct option if it is wrong, and always end it with exactly RESULT: right or RESULT: wrong, "
    "in English; then QUESTION: with the next question. FEEDBACK always comes "
    "before QUESTION and never contains the next question. After the last question of an "
    "interview, send only FEEDBACK. Do not use these markers for the subject list, the company "
    "question or explanations. The markers stay in English."
)


async def generate_roleplay_turn(
    system_prompt: str,
    user_utterance: str,
    target_lang: str,
    native_lang: str,
    session_lang: str | None,
    history: list[dict] | None = None,
    quiz: bool = False,
    level: str = "beginner",
    extra: str = "",
    tools: list[dict] | None = None,
    handlers: dict | None = None,
) -> str:
    """One roleplay turn: an in-character reply in session_lang, with emotion
    and sound tags allowed. None: the learner is choosing the language now."""
    session = LANG_NAMES.get(session_lang, session_lang) if session_lang else "the language the learner chose"
    style = ROLEPLAY_STYLE.format(
        target=LANG_NAMES.get(target_lang, target_lang),
        native=LANG_NAMES.get(native_lang, native_lang),
        session=session,
    )
    if quiz:
        style += "\n" + QUIZ_STYLE.format(session=session)
    style += (
        f"\nThe learner's level in {LANG_NAMES.get(target_lang, target_lang)} is {level}: match the "
        f"difficulty of your questions and replies ({LEVEL_GUIDE.get(level, '')})."
    )
    if extra:
        style += "\n" + extra
    messages = [
        {"role": "system", "content": f"{system_prompt}\n{style}"},
        *(history or []),
        {"role": "user", "content": user_utterance},
    ]
    if tools:
        return await _chat_with_tools(messages, tools, handlers or {})
    return await _chat(messages)
