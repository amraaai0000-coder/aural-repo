from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import User
from app.services import learning
from app.services.auth_utils import get_current_user
from app.services.chat import LANG_NAMES

router = APIRouter(prefix="/api/levels", tags=["levels"])


class LevelRequest(BaseModel):
    lang: str
    level: str


@router.get("")
def get_levels(current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return {"levels": learning.levels_for(db, current_user.id)}


@router.put("")
def put_level(
    body: LevelRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if body.lang not in LANG_NAMES or body.level not in learning.LEVELS:
        raise HTTPException(status_code=400, detail="invalid lang or level")
    current_user.needs_level = False
    learning.save_level(db, current_user.id, body.lang, body.level)
    return {"levels": learning.levels_for(db, current_user.id)}
