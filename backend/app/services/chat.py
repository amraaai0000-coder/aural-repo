import json
import re

import httpx

from app.config import settings

_JSON_BLOCK = re.compile(r"\{.*\}", re.DOTALL)


def _headers() -> dict:
    return {"api-subscription-key": settings.sarvam_api_key}


def _content(resp_json: dict) -> str:
    choices = resp_json.get("choices", [])
    if not choices:
        return ""
    return choices[0].get("message", {}).get("content", "")


async def _chat(messages: list[dict], temperature: float = 0.6) -> str:
    payload = {"model": settings.llm_model, "messages": messages, "temperature": temperature}
    url = f"{settings.llm_base_url}/chat/completions"
    async with httpx.AsyncClient(timeout=60.0) as client:
        resp = await client.post(url, json=payload, headers=_headers())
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
) -> dict:
    """One practice turn. Returns narration (already in native_lang, never to
    be passed through translate) and the English source phrase, which the
    caller translates into target_lang with sarvam-translate:v1."""
    prompt = (
        f"The learner is practicing {target_lang} and speaks {native_lang}. "
        f"The learner's attempt was graded: {verdict}. If it is wrong or close, "
        f"give one short corrective hint instead of praise. "
        f"Give the next phrase to practice in English in target_phrase_en. "
        f"Keep phrases short, everyday, and natural. {level_note}".strip()
    )
    messages = [
        {"role": "system", "content": PRACTICE_SYSTEM},
        *(history or []),
        {"role": "user", "content": prompt},
    ]
    raw = await _chat(messages)
    return _parse_practice_json(raw)


ROLEPLAY_STYLE = (
    "Stay in character. Reply ONLY in the target language code {target_lang}, "
    "never in {native_lang} and never in Hindi unless {target_lang} is Hindi, "
    "one or two short spoken sentences. Emotion tags like <happy>, <sad>, "
    "<whisper> and sound tags like [LAUGH], [SIGH] are allowed. Never switch "
    "languages and never break the scene."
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
    style = ROLEPLAY_STYLE.format(target_lang=target_lang, native_lang=native_lang)
    messages = [
        {"role": "system", "content": f"{system_prompt}\n{style}"},
        *(history or []),
        {"role": "user", "content": user_utterance},
    ]
    return await _chat(messages)
