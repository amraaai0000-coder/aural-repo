import json
import re


from app.config import settings
from app.services import http

LANG_NAMES = {
    "en-IN": "English", "hi-IN": "Hindi", "bn-IN": "Bengali", "gu-IN": "Gujarati",
    "kn-IN": "Kannada", "ml-IN": "Malayalam", "mr-IN": "Marathi", "od-IN": "Odia",
    "pa-IN": "Punjabi", "ta-IN": "Tamil", "te-IN": "Telugu",
}

_JSON_BLOCK = re.compile(r"\{.*\}", re.DOTALL)


def _headers() -> dict:
    return {"api-subscription-key": settings.sarvam_api_key}


def _content(resp_json: dict) -> str:
    choices = resp_json.get("choices", [])
    if not choices:
        return ""
    return choices[0].get("message", {}).get("content", "")


async def _chat(messages: list[dict], temperature: float = 0.6, timeout: float | None = None) -> str:
    payload = {"model": settings.llm_model, "messages": messages, "temperature": temperature, "max_tokens": 600}
    url = f"{settings.llm_base_url}/chat/completions"
    resp = await http.client.post(
        url, json=payload, headers=_headers(), timeout=timeout or settings.roleplay_timeout
    )
    resp.raise_for_status()
    return _content(resp.json())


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
    return {k: str(data.get(k) or "").strip() for k in ("narration", "target_phrase_en", "scene")}


PRACTICE_SYSTEM = (
    "You are a language coach in a speaking practice app. Reply with strict JSON "
    "only: {\"narration\": string, \"target_phrase_en\": string, \"scene\": string}. "
    "No markdown, no code fences, no emotion or sound tags, nothing outside the JSON "
    "object. \"narration\" is ONE short sentence, at most 15 to 18 words, in the "
    "learner's native language. Use easy everyday spoken words, no difficult words "
    "and no grammar terms. Speak directly, like \"Sahi hai!\" or \"Thoda badal ke "
    "bolo\" in the learner's language. Correct only once, with a tiny example of the "
    "fix and no long explanation. This length limit applies to every task, even if "
    "the task asks for more. Never repeat the next phrase inside narration. "
    "\"target_phrase_en\" is the natural English phrasing of a new phrase for the "
    "learner to say, or an empty string when told to keep the current phrase. "
    "\"scene\" names the current situation in a few English words. You only see "
    "text, so never comment on how the learner sounds."
)

_TASKS = {
    "advance": "The learner said it correctly. Praise briefly and give the next natural line of the same scene.",
    "retry_close": "Same meaning but a small grammar or article error. Give ONE correction and ask them to say the same phrase again. Keep the current phrase.",
    "retry_wrong": "The meaning changed or a key part is missing. Correct it and ask them to say the same phrase again. Keep the current phrase.",
    "easier": "The learner has missed this phrase twice. Correct kindly and give a shorter, easier phrase in the same scene.",
    "help": "The learner asked a question or asked for help. Answer it in one or two sentences, then ask them to say the current phrase. Keep the current phrase.",
    "help_first": "The learner asked a question or asked for help. Answer it in one or two sentences and give a first easy phrase.",
    "new_topic": "The learner said something else. Accept it and give a phrase on that topic. If they spoke {native}, the new phrase must be the English form of what they meant.",
}
NEW_PHRASE_TASKS = {"advance", "easier", "help_first", "new_topic"}


async def generate_practice_turn(
    native_lang: str,
    target_lang: str,
    task: str,
    said: str,
    current_en: str = "",
    scene: str = "",
    level_note: str = "",
    history: list[dict] | None = None,
    used: list[str] | None = None,
) -> dict | None:
    """One coach reply. The caller decides whether the phrase repeats or changes.
    Retries once on a failed or malformed reply, then returns None."""
    native = LANG_NAMES.get(native_lang, native_lang)
    target = LANG_NAMES.get(target_lang, target_lang)
    prompt = (
        f"The learner is practicing {target} and speaks {native}. Write narration ONLY in {native}. "
        f"Scene: {scene or 'not chosen yet'}. Current phrase (English): {current_en!r}. "
        f"Learner said: {said!r}. {_TASKS[task].format(native=native)} {level_note} "
        f"A new phrase must not be one of: {used or []}."
    )
    messages = [
        {"role": "system", "content": PRACTICE_SYSTEM},
        *(history or []),
        {"role": "user", "content": prompt},
    ]
    for _ in range(2):
        try:
            data = _parse_practice_json(await _chat(messages, timeout=settings.coach_timeout))
        except Exception as exc:
            print(f"coach call failed: {exc}")
            continue
        if data.get("narration") and (task not in NEW_PHRASE_TASKS or data.get("target_phrase_en")):
            return data
    return None


ROLEPLAY_STYLE = (
    "Stay in character. The learner speaks {native} and is practicing {target}. "
    "Reply ONLY in {session}. Correct mistakes only in {target}: if the learner's last "
    "message was in {target} and has a mistake, start with one line giving the natural "
    "{target} version, then continue the scene. If the message was not in {target}, "
    "do not translate or repeat it; just continue. Keep it short and simple. "
    "Put an emotion or sound tag only at the very start of the reply, never inside a "
    "sentence, and write tags exactly as <happy> or [LAUGH], never as [/happy]."
)


async def generate_roleplay_turn(
    system_prompt: str,
    user_utterance: str,
    target_lang: str,
    native_lang: str,
    session_lang: str,
    history: list[dict] | None = None,
) -> str:
    """One roleplay turn: an in-character reply in session_lang, with emotion
    and sound tags allowed."""
    style = ROLEPLAY_STYLE.format(
        target=LANG_NAMES.get(target_lang, target_lang),
        native=LANG_NAMES.get(native_lang, native_lang),
        session=LANG_NAMES.get(session_lang, session_lang),
    )
    messages = [
        {"role": "system", "content": f"{system_prompt}\n{style}"},
        *(history or []),
        {"role": "user", "content": user_utterance},
    ]
    return await _chat(messages)
