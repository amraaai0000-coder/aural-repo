from pathlib import Path

import yaml
from fastapi import APIRouter, Depends

from app.models import User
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
def get_voices(current_user: User = Depends(get_current_user)):
    """Return the full Bulbul v4-pro voice catalog."""
    return {"voices": load_voices()}
