"""Store the fixed Teacher and Job Interview questions in S3 ahead of time.

    S3_BUCKET=... SARVAM_API_KEY=... python scripts/generate_roleplay_audio.py

Default voice of each role; --all-voices does every voice of the role. Stored
files are skipped. Other questions are cached when they are first played.
"""
import asyncio
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.routers.roleplay import load_roles  # noqa: E402
from app.services import storage, tts  # noqa: E402


async def main(all_voices: bool) -> int:
    if not storage.enabled():
        print("S3_BUCKET is not set")
        return 1
    failed = 0
    for role in load_roles():
        for lang, text in role.get("cached_lines", {}).items():
            for voice in role["voices"] if all_voices else [role["default_voice"]]:
                key = storage.question_key(role["id"], lang, voice, text)
                if storage.exists(key):
                    print(f"skip  {key}")
                    continue
                try:
                    audio = bytearray()
                    async for chunk in tts.stream_tts_chunks(text, lang, use_tags=True, speaker=voice):
                        audio.extend(chunk)
                    if not audio:
                        raise RuntimeError("empty audio")
                    storage.put(key, bytes(audio))
                    print(f"ok    {key}")
                except Exception as exc:
                    failed += 1
                    print(f"FAIL  {key}: {exc}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main("--all-voices" in sys.argv)))
