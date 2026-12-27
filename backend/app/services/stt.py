import base64
import json


from app.config import settings
from app.services import http

STT_REST_URL = "https://api.sarvam.ai/speech-to-text"

# Realtime STT socket.
STT_WS_URL = "wss://api.sarvam.ai/speech-to-text-realtime/ws"


def realtime_ws_url(language_code: str, model: str | None = None) -> tuple[str, dict]:
    """Build the saaras:v4 streaming socket URL and headers."""
    params = {"language_code": language_code, "model": model or settings.stt_model}
    query = "&".join(f"{k}={v}" for k, v in params.items())
    url = f"{STT_WS_URL}?{query}"
    headers = {"api-subscription-key": settings.sarvam_api_key}
    return url, headers


async def relay_streaming_stt(
    audio_chunks: bytes | list[bytes],
    language_code: str,
    model: str | None = None,
) -> str:
    """Send audio through the saaras:v4 realtime socket and return the
    final transcript. audio_chunks is raw bytes or a list of PCM frames;
    each frame is base64 encoded into an audio_input event."""
    import websockets

    url, headers = realtime_ws_url(language_code, model)
    chunks = audio_chunks if isinstance(audio_chunks, list) else [audio_chunks]

    transcript = ""
    async with websockets.connect(url, additional_headers=headers) as ws:
        for chunk in chunks:
            if not chunk:
                continue
            event = {
                "event": "audio_input",
                "audio": base64.b64encode(chunk).decode("ascii"),
            }
            await ws.send(json.dumps(event))
        await ws.send(json.dumps({"event": "end"}))

        async for message in ws:
            data = json.loads(message)
            kind = data.get("event")
            if kind == "transcript.final":
                transcript = data.get("text", "")
            elif kind == "session.end":
                break
    return transcript


async def transcribe_rest(
    audio: bytes,
    language_code: str = "unknown",
    model: str | None = None,
    mode: str = "transcribe",
    filename: str = "audio.wav",
) -> dict:
    """REST fallback: POST the audio file to /speech-to-text as multipart."""
    headers = {"api-subscription-key": settings.sarvam_api_key}
    files = {"file": (filename, audio)}
    data = {
        "model": model or settings.stt_model,
        "mode": mode,
        "language_code": language_code,
    }
    resp = await http.client.post(STT_REST_URL, headers=headers, files=files, data=data)
    resp.raise_for_status()
    return resp.json()


async def dictate_clip(
    audio: bytes,
    language_code: str | None = None,
    mode: str = "codemix",
    vocabulary: list[dict] | None = None,
    filename: str = "audio.wav",
) -> dict:
    """Turn a clip of up to 30 seconds into finished text with Sarvam Dictate.

    Returns the Dictate response: text (finished), transcript (raw),
    corrections, degraded and usage.
    """
    headers = {"api-subscription-key": settings.sarvam_api_key}
    files = {"file": (filename, audio)}
    data: dict[str, str] = {"mode": mode, "model": settings.dictate_model}
    if language_code:
        data["language_code"] = language_code
    if vocabulary:
        data["vocabulary"] = json.dumps(vocabulary)
    resp = await http.client.post(
        settings.dictate_url,
        headers=headers,
        files=files,
        data=data,
        timeout=settings.dictate_timeout,
    )
    resp.raise_for_status()
    return resp.json()
