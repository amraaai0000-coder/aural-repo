from fastapi import APIRouter, Depends

from app.models import User
from app.services.auth_utils import get_current_user
from app.services.chat import LANG_NAMES

router = APIRouter(prefix="/api", tags=["languages"])


@router.get("/languages")
def list_languages(_: User = Depends(get_current_user)):
    """Return supported languages."""
    return {
        "languages": [
            {"code": code, "name": name} for code, name in LANG_NAMES.items()
        ]
    }
