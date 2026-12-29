"""Learner level per language, mastery score and adaptive difficulty."""
from datetime import datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import ChatMessage, ChatSession, UserLanguageLevel

LEVELS = ("beginner", "intermediate", "advanced", "fluent")
LEVEL_POINTS = {"beginner": 0, "intermediate": 2000, "advanced": 5000, "fluent": 10000}
_GAIN = {"correct": 0.5, "close": 0.2}
_PENALTY = 0.5
LEVEL_GUIDE = {
    "beginner": "use short, easy sentences, few words and simple explanations",
    "intermediate": "use slightly longer everyday sentences",
    "advanced": "use longer sentences with varied tenses and everyday idioms",
    "fluent": "use natural, longer sentences with less common phrases",
}
_POINTS = {"correct": 1.0, "close": 0.5, "wrong": 0.0}
_DIFFICULTY_WEIGHT = {1: 0.6, 2: 0.8, 3: 1.0, 4: 1.2, 5: 1.4}
_START_DIFFICULTY = {"beginner": 1, "intermediate": 3, "advanced": 4, "fluent": 4}
MIN_ATTEMPTS = 3


def levels_for(db: Session, user_id) -> dict[str, str]:
    rows = db.scalars(select(UserLanguageLevel).where(UserLanguageLevel.user_id == str(user_id)))
    return {row.lang: row.level for row in rows}


def level_for(db: Session, user_id, lang: str) -> str:
    return levels_for(db, user_id).get(lang, "beginner")


def save_level(db: Session, user_id, lang: str, level: str) -> None:
    """A new level starts from that level's points; the same level keeps them."""
    row = db.get(UserLanguageLevel, (str(user_id), lang))
    if row is None:
        db.add(UserLanguageLevel(user_id=str(user_id), lang=lang, level=level, points=LEVEL_POINTS[level]))
    elif row.level != level:
        row.level, row.points = level, LEVEL_POINTS[level]
    db.commit()


def points_for(db: Session, user_id) -> dict[str, float]:
    rows = db.scalars(select(UserLanguageLevel).where(UserLanguageLevel.user_id == str(user_id)))
    return {r.lang: LEVEL_POINTS.get(r.level, 0) if r.points is None else r.points for r in rows}


def add_points(db: Session, user_id, lang: str, grade: str, difficulty: int | None, confidence: float) -> None:
    """Score one graded attempt. Levels go up with points and are never taken back.
    The caller commits."""
    row = db.get(UserLanguageLevel, (str(user_id), lang))
    if row is None:
        row = UserLanguageLevel(user_id=str(user_id), lang=lang, level="beginner", points=0)
        db.add(row)
    points = LEVEL_POINTS.get(row.level, 0) if row.points is None else row.points
    weight = _DIFFICULTY_WEIGHT.get(difficulty or 3, 1.0)
    if grade in _GAIN:
        delta = _GAIN[grade] * weight * (0.5 + confidence / 2)
    else:
        delta = -_PENALTY * weight * confidence
    row.points = max(0.0, round(points + delta, 2))
    reached = [name for name in LEVELS if row.points >= LEVEL_POINTS[name]][-1]
    if LEVELS.index(reached) > LEVELS.index(row.level if row.level in LEVELS else "beginner"):
        row.level = reached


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
