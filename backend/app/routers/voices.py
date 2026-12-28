from pathlib import Path
from typing import Literal

import yaml
from fastapi import APIRouter, Depends, HTTPException

from app.models import User
from app.services import storage
from app.services.auth_utils import get_current_user

router = APIRouter(prefix="/api/voices", tags=["voices"])

VOICES_PATH = Path(__file__).resolve().parent.parent / "data" / "voices.yaml"


def load_voices() -> list[dict]:
    """Load the voice catalog from voices.yaml. Kept per request so edits to
    the file are picked up without a restart."""
    with open(VOICES_PATH, encoding="utf-8") as fh:
        data = yaml.safe_load(fh) or {}
    return data.get("voices") or []


@router.get("")
def get_voices(
    mode: Literal["practice", "roleplay"] | None = None,
    current_user: User = Depends(get_current_user),
):
    """Return the voice catalog, or one mode's voices in rank order."""
    voices = load_voices()
    if mode:
        voices = sorted(
            (v for v in voices if mode in v.get("modes", [])),
            key=lambda v: v[f"rank_{mode}"],
        )
    return {"voices": voices}


@router.get("/{voice_id}/preview")
def voice_preview(voice_id: str, current_user: User = Depends(get_current_user)):
    """URL of the stored preview. Never synthesizes; see scripts/generate_previews.py."""
    key = storage.preview_key(voice_id)
    if not voice_id.replace("_", "").isalnum() or not storage.enabled() or not storage.exists(key):
        raise HTTPException(status_code=404, detail="Preview not ready for this voice.")
    return {"url": storage.url(key)}
