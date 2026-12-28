import json
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, Query
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import ChatMessage, ChatSession, ProgressStat, User
from app.services import learning
from app.services.auth_utils import get_current_user

router = APIRouter(prefix="/api/progress", tags=["progress"])


@router.get("")
def get_progress(
    target_lang: str | None = Query(default=None),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Practice totals and per-language breakdown for one user.

    Counts chat sessions by target language and sums the saved per-day
    stats rows; the per-language map covers both practice and roleplay.
    """
    user_id = str(current_user.id)

    stmt = (
        select(ChatSession.target_lang, func.count(ChatSession.id))
        .where(ChatSession.client_id == user_id)
        .group_by(ChatSession.target_lang)
    )
    if target_lang:
        stmt = stmt.where(ChatSession.target_lang == target_lang)
    by_lang = {lang: count for lang, count in db.execute(stmt).all()}

    stat_rows = db.scalars(
        select(ProgressStat)
        .where(ProgressStat.client_id == user_id)
        .order_by(ProgressStat.practice_date.desc())
        .limit(200)
    ).all()

    langs_json: dict[str, int] = {}
    for row in stat_rows:
        try:
            day_langs = json.loads(row.languages_json) if row.languages_json else {}
        except json.JSONDecodeError:
            day_langs = {}
        if not isinstance(day_langs, dict):
            day_langs = {}
        for lang, count in day_langs.items():
            langs_json[lang] = langs_json.get(lang, 0) + int(count)

    if target_lang:
        langs_json = {target_lang: langs_json.get(target_lang, 0)}

    total_turns = sum(langs_json.values())
    # The newest row holds the running streak. It is still alive if that day
    # is today or yesterday (IST, the same calendar the turn routers write).
    today = datetime.now(timezone.utc).astimezone(ZoneInfo("Asia/Kolkata")).date()
    latest = stat_rows[0] if stat_rows else None
    alive = latest is not None and latest.practice_date >= today - timedelta(days=1)
    streak = latest.streak_days if alive else 0
    levels = learning.levels_for(db, user_id)
    points = learning.points_for(db, user_id)
    # Every chosen language has a box, even before its first session.
    chosen = {*levels, *([current_user.target_lang] if current_user.target_lang else [])}
    if target_lang:
        chosen &= {target_lang}
    languages = {
        lang: {
            "level": levels.get(lang, "beginner"),
            "points": points.get(lang, 0.0),
            "mastery": learning.score(learning.attempts(db, user_id, lang)),
            "trend": learning.trend(db, user_id, lang),
        }
        for lang in {*by_lang, *langs_json, *chosen}
    }
    return {
        "languages": languages,
        "user_id": user_id,
        "total_turns": total_turns,
        "total_sessions": sum(by_lang.values()),
        "per_language": by_lang,
        "practice_turns": langs_json,
        "streak_days": streak,
    }
