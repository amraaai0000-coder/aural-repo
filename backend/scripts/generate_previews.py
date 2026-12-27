"""Generate every voice preview once and upload it to S3. Run at deploy time:

    S3_BUCKET=... SARVAM_API_KEY=... python scripts/generate_previews.py

Stored previews are skipped; --force regenerates them. Exits 1 if any voice fails.
"""
import asyncio
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.config import settings  # noqa: E402
from app.routers.roleplay import load_roles  # noqa: E402
from app.routers.voices import load_voices  # noqa: E402
from app.services import storage, tts  # noqa: E402


def voices() -> dict[str, str]:
    """voice id -> spoken name, for every voice the app can show."""
    names = {v["id"]: v.get("name", "") for v in load_voices()}
    extra = [settings.tts_speaker, "shubh_hi_ads"]  # the app's default practice voice
    for role in load_roles():
        extra += [role.get("default_voice"), *role.get("voices", [])]
    for voice_id in filter(None, extra):
        names.setdefault(voice_id, "")
    return {
        voice_id: name.split(" - ")[0].strip() or voice_id.split("_")[0].title()
        for voice_id, name in names.items()
    }


async def main(force: bool) -> int:
    if not storage.enabled():
        print("S3_BUCKET is not set")
        return 1
    failed = []
    for voice_id, name in voices().items():
        key = storage.preview_key(voice_id)
        if not force and storage.exists(key):
            print(f"skip  {voice_id}")
            continue
        try:
            audio = bytearray()
            async for chunk in tts.stream_tts_chunks(
                f"I am {name}. Learn with me.", "en-IN", speaker=voice_id
            ):
                audio.extend(chunk)
            if not audio:
                raise RuntimeError("empty audio")
            storage.put(key, bytes(audio))
            print(f"ok    {voice_id}")
        except Exception as exc:
            failed.append(voice_id)
            print(f"FAIL  {voice_id}: {exc}")
    print(f"{len(failed)} failed: {', '.join(failed)}" if failed else "all previews stored")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main("--force" in sys.argv)))
