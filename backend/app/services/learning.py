"""Learner level per language, mastery score and adaptive difficulty."""
from datetime import datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import ChatMessage, ChatSession, UserLanguageLevel

LEVELS = ("beginner", "intermediate", "advanced", "fluent")
# Points at which each level starts, per language.
LEVEL_START = {"beginner": 0.0, "intermediate": 2000.0, "advanced": 5000.0, "fluent": 10000.0}
LEVEL_GUIDE = {
    "beginner": "use short, easy sentences, few words and simple explanations",
    "intermediate": "use slightly longer everyday sentences",
    "advanced": "use longer natural sentences with some less common words",
    "fluent": "use natural, longer sentences with less common phrases",
}
_POINTS = {"correct": 1.0, "close": 0.5, "wrong": 0.0}
_DIFFICULTY_WEIGHT = {1: 0.6, 2: 0.8, 3: 1.0, 4: 1.2, 5: 1.4}
_START_DIFFICULTY = {"beginner": 1, "intermediate": 3, "advanced": 4, "fluent": 4}
MIN_ATTEMPTS = 3
# Points for one graded attempt, before difficulty and confidence.
_GAIN = {"correct": 0.5, "close": 0.2}
_MAX_LOSS = 0.5
_MIN_LOSS = 0.1


def levels_for(db: Session, user_id) -> dict[str, str]:
    rows = db.scalars(select(UserLanguageLevel).where(UserLanguageLevel.user_id == str(user_id)))
    return {row.lang: row.level for row in rows}


def level_for(db: Session, user_id, lang: str) -> str:
    return levels_for(db, user_id).get(lang, "beginner")


def save_level(db: Session, user_id, lang: str, level: str) -> None:
    """Choosing a level starts at its first point; choosing the same one keeps the points."""
    row = db.get(UserLanguageLevel, (str(user_id), lang))
    if row is None:
        db.add(UserLanguageLevel(
            user_id=str(user_id), lang=lang, level=level, points=LEVEL_START[level]))
    elif row.level != level:
        row.level, row.points = level, LEVEL_START[level]
    db.commit()


def level_at(points: float) -> str:
    return next(level for level in reversed(LEVELS) if points >= LEVEL_START[level])


def _row_points(row: UserLanguageLevel) -> float:
    """Rows from before the points column start at the first point of their level."""
    return LEVEL_START.get(row.level, 0.0) if row.points is None else row.points


def points_for(db: Session, user_id) -> dict[str, float]:
    rows = db.scalars(select(UserLanguageLevel).where(UserLanguageLevel.user_id == str(user_id)))
    return {row.lang: _row_points(row) for row in rows}


def points_change(verdict: str, difficulty: int | None, confidence: float | None, match: float) -> float:
    """Points won or lost by one graded attempt. Harder sentences win more; a wrong
    answer costs more the less it matches the sentence (match is 0..1)."""
    if verdict == "wrong":
        return -max(_MIN_LOSS, _MAX_LOSS * (1 - match))
    sure = 1.0 if confidence is None else confidence
    return _GAIN[verdict] * _DIFFICULTY_WEIGHT.get(difficulty or 3, 1.0) * (0.5 + sure / 2)


def add_points(db: Session, user_id, lang: str, change: float) -> None:
    """Never below 0. The level follows the points. The caller commits."""
    row = db.get(UserLanguageLevel, (str(user_id), lang))
    if row is None:
        row = UserLanguageLevel(user_id=str(user_id), lang=lang, level="beginner", points=0.0)
        db.add(row)
    row.points = round(max(0.0, _row_points(row) + change), 2)
    row.level = level_at(row.points)


def attempts(db: Session, user_id: str, lang: str, limit: int = 20,
             since: datetime | None = None, until: datetime | None = None) -> list[ChatMessage]:
    """Graded practice attempts, newest first."""
    stmt = (
        select(ChatMessage)
        .join(ChatSession, ChatSession.id == ChatMessage.session_id)
        .where(
            ChatSession.client_id == user_id,
            ChatSession.mode == "practice",
            ChatSession.target_lang == lang,
            ChatMessage.verdict.in_(tuple(_POINTS)),
        )
        .order_by(ChatMessage.id.desc())
        .limit(limit)
    )
    if since is not None:
        stmt = stmt.where(ChatMessage.created_at >= since)
    if until is not None:
        stmt = stmt.where(ChatMessage.created_at < until)
    return list(db.scalars(stmt))


def score(rows: list[ChatMessage]) -> int | None:
    """0..100. Weighted by difficulty, recency (newest 1.0, 20th about 0.5)
    and Prism's confidence in the grade. None with too few attempts."""
    if len(rows) < MIN_ATTEMPTS:
        return None
    total = points = 0.0
    for age, row in enumerate(rows):
        confidence = 1.0 if row.confidence is None else row.confidence
        weight = (
            _DIFFICULTY_WEIGHT.get(row.difficulty or 3, 1.0)
            * (1 - age / 40)
            * (0.5 + confidence / 2)
        )
        total += weight
        points += weight * _POINTS[row.verdict]
    return round(points / total * 100)


def trend(db: Session, user_id: str, lang: str) -> str | None:
    """This week's score against the week before."""
    week_ago = datetime.now(timezone.utc) - timedelta(days=7)
    now = score(attempts(db, user_id, lang, since=week_ago))
    before = score(attempts(db, user_id, lang, since=week_ago - timedelta(days=7), until=week_ago))
    if now is None or before is None or now == before:
        return None
    return "up" if now > before else "down"


def accuracy(rows: list[ChatMessage]) -> float | None:
    return sum(_POINTS[r.verdict] for r in rows) / len(rows) if rows else None


def next_difficulty(current: int | None, level: str, recent: list[ChatMessage]) -> int:
    """One step harder at 80% over the last 10 attempts, easier at 50% or less."""
    current = current or _START_DIFFICULTY.get(level, 1)
    if len(recent) < MIN_ATTEMPTS:
        return current
    share = accuracy(recent)
    step = 1 if share >= 0.8 else -1 if share <= 0.5 else 0
    return min(5, max(1, current + step))
