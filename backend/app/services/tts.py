import re

from app.config import settings
from app.services import chunker, http

_EMOTION_TAGS = re.compile(r"</?(?:happy|sad|angry|fear|confused|lust|whisper|shout)>")
_SOUND_TAGS = re.compile(r"\[(?:LAUGH|CRY|SIGH|COUGH)\]")


def strip_tags(text: str) -> str:
    """Remove emotion tags such as <happy> and sound tags such as [LAUGH]."""
    text = _EMOTION_TAGS.sub(" ", text)
    text = _SOUND_TAGS.sub(" ", text)
    return re.sub(r"\s+", " ", text).strip()


# Odia and Malayalam personas are unreliable on v4-flash; retry on the
# fallback model for those languages.
_FALLBACK_LANGS = {"od-IN", "ml-IN"}


async def _stream_chunk(
    text: str, language_code: str, pace: float, model: str, speaker: str | None = None
):
    headers = {"api-subscription-key": settings.sarvam_api_key, "Accept": "audio/mpeg"}
    payload = {
        "text": text,
        "language_code": language_code,
        "speaker": speaker or settings.tts_speaker,
        "model": model,
        "pace": pace,
    }
    async with http.client.stream(
        "POST", settings.tts_stream_url, json=payload, headers=headers
    ) as resp:
        resp.raise_for_status()
        async for data in resp.aiter_bytes():
            yield data


async def stream_tts_chunks(
    text: str,
    language_code: str,
    pace: float = 1.0,
    use_tags: bool = False,
    speaker: str | None = None,
):
    """Synthesize text chunk by chunk and yield mp3 bytes.

    Text is split with the sentence chunker (<= max_tts_chars per chunk) so
    no request exceeds the API limit. When use_tags is false, emotion and
    sound tags are stripped first because the practice voice reads them
    literally. Falls back to tts_fallback_model when the configured model
    fails or the language is od-IN or ml-IN. speaker overrides the default
    voice when given; roleplay passes the chosen role voice here.
    """
    clean = text if use_tags else strip_tags(text)
    chunks = chunker.split_sentences(clean, max_chars=settings.max_tts_chars)
    if not chunks:
        return

    models = [settings.tts_model]
    if settings.tts_fallback_model not in models:
        models.append(settings.tts_fallback_model)
    if language_code in _FALLBACK_LANGS and models[0] != settings.tts_fallback_model:
        models.insert(0, settings.tts_fallback_model)

    for piece in chunks:
        sent = False
        last_error: Exception | None = None
        for model in models:
            try:
                async for data in _stream_chunk(piece, language_code, pace, model, speaker):
                    sent = True
                    yield data
                break
            except Exception as exc:
                if sent:  # retrying now would replay audio already sent
                    raise
                last_error = exc
        if not sent:
            raise RuntimeError(f"tts failed: {last_error}")
