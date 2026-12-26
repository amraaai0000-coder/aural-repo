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


async def _chat(messages: list[dict], temperature: float = 0.6) -> str:
    payload = {"model": settings.llm_model, "messages": messages, "temperature": temperature, "max_tokens": 600}
    url = f"{settings.llm_base_url}/chat/completions"
    resp = await http.client.post(url, json=payload, headers=_headers())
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
        return {"narration": "", "target_phrase_en": ""}
    if not isinstance(data, dict):
        return {"narration": "", "target_phrase_en": ""}
    return {
        "narration": str(data.get("narration", "")).strip(),
        "target_phrase_en": str(data.get("target_phrase_en", "")).strip(),
    }


PRACTICE_SYSTEM = (
    "You are a language coach in a speaking practice app. Reply with strict JSON "
    "only: {\"narration\": string, \"target_phrase_en\": string}. No markdown, no "
    "code fences, no emotion or sound tags, nothing outside the JSON object. "
    "\"narration\" is exactly one short friendly feedback sentence in the user's "
    "native language; never quote or repeat the target phrase inside it. "
    "\"target_phrase_en\" is the exact natural English phrasing of the next "
    "phrase the learner should say."
)


async def generate_practice_turn(
    native_lang: str,
    target_lang: str,
    history: list[dict] | None = None,
    level_note: str = "",
    verdict: str = "",
    expected: str = "",
    said: str = "",
    used: list[str] | None = None,
) -> dict:
    """One practice turn. Returns narration (already in native_lang, never to
    be passed through translate) and the English source phrase, which the
    caller translates into target_lang with sarvam-translate:v1."""
    native = LANG_NAMES.get(native_lang, native_lang)
    target = LANG_NAMES.get(target_lang, target_lang)
    prompt = (
        f"The learner is practicing {target} and speaks {native}. "
        f"Write narration ONLY in {native}. Expected: {expected!r}. Learner said: {said!r}. "
        f"Grade: {verdict}. If correct, praise briefly. Otherwise give one short correction "
        f"based on the words; if they spoke another language or a different sentence, ask them "
        f"to say the expected phrase. You only see text, so never comment on their sounds. "
        f"Give a new short everyday phrase in English in target_phrase_en, not one of: {used or []}. {level_note}"
    )
    messages = [
        {"role": "system", "content": PRACTICE_SYSTEM},
        *(history or []),
        {"role": "user", "content": prompt},
    ]
    raw = await _chat(messages)
    return _parse_practice_json(raw)


ROLEPLAY_STYLE = (
    "Stay in character. The learner speaks {native} and is practicing {target}. "
    "Reply ONLY in {target}. If the learner's last message has a language mistake, or is "
    "not in {target}, start with one line giving the natural {target} version of what they "
    "meant, then continue the scene. If it is already good, do not correct it. "
    "Keep it short and simple."
)

async def generate_roleplay_turn(
    system_prompt: str,
    user_utterance: str,
    target_lang: str,
    native_lang: str,
    history: list[dict] | None = None,
) -> str:
    """One roleplay turn: an in-character reply in target_lang, with emotion
    and sound tags allowed."""
    style = ROLEPLAY_STYLE.format(
        target=LANG_NAMES.get(target_lang, target_lang),
        native=LANG_NAMES.get(native_lang, native_lang),
    )
    messages = [
        {"role": "system", "content": f"{system_prompt}\n{style}"},
        *(history or []),
        {"role": "user", "content": user_utterance},
    ]
    return await _chat(messages)
