import httpx

from app.config import settings


async def translate_text(text: str, source_lang: str, target_lang: str) -> str:
    """Translate text with sarvam-translate:v1. Returns the input unchanged
    when the languages match or the text is empty, so no API call is wasted."""
    if not text.strip() or source_lang == target_lang:
        return text

    headers = {"api-subscription-key": settings.sarvam_api_key}
    payload = {
        "input": text,
        "source_language_code": source_lang,
        "target_language_code": target_lang,
        "model": settings.translate_model,
    }
    async with httpx.AsyncClient(timeout=30.0) as client:
        resp = await client.post(settings.translate_url, json=payload, headers=headers)
        resp.raise_for_status()
        data = resp.json()
    return data.get("translated_text", text)
