from datetime import date, datetime, timezone

from sqlalchemy import Boolean, Date, DateTime, Float, ForeignKey, String, Text, Integer, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db import Base


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class ChatSession(Base):
    __tablename__ = "chat_sessions"

    id: Mapped[str] = mapped_column(String(36), primary_key=True)
    client_id: Mapped[str] = mapped_column(String(64), index=True, default="demo-user")
    mode: Mapped[str] = mapped_column(String(16))  # practice | roleplay
    role_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    voice_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    native_lang: Mapped[str] = mapped_column(String(8), default="en-IN")
    target_lang: Mapped[str] = mapped_column(String(8), default="hi-IN")
    title: Mapped[str] = mapped_column(String(200), default="")
    # Roleplay: NULL = session from before this column, "" = waiting for the choice.
    session_lang: Mapped[str | None] = mapped_column(String(8), nullable=True)
    scene: Mapped[str | None] = mapped_column(String(200), nullable=True)
    # Tech Recruiter: NULL = company not asked, "" = waiting, else JSON of the search.
    research: Mapped[str | None] = mapped_column(Text, nullable=True)
    quiz_round: Mapped[int | None] = mapped_column(Integer, nullable=True)
    quiz_answered: Mapped[int | None] = mapped_column(Integer, nullable=True)
    quiz_right: Mapped[int | None] = mapped_column(Integer, nullable=True)
    quiz_first_right: Mapped[int | None] = mapped_column(Integer, nullable=True)
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)

    messages: Mapped[list["ChatMessage"]] = relationship(
        back_populates="session", cascade="all, delete-orphan"
    )


class ChatMessage(Base):
    __tablename__ = "chat_messages"

    id: Mapped[str] = mapped_column(Integer, primary_key=True, autoincrement=True)
    session_id: Mapped[str] = mapped_column(ForeignKey("chat_sessions.id", ondelete="CASCADE"), index=True)
    sender: Mapped[str] = mapped_column(String(16))  # user | assistant
    narration_text: Mapped[str | None] = mapped_column(Text, nullable=True)
    target_text: Mapped[str | None] = mapped_column(Text, nullable=True)
    target_en: Mapped[str | None] = mapped_column(Text, nullable=True)
    verdict: Mapped[str | None] = mapped_column(String(16), nullable=True)  # correct | close | wrong | other
    difficulty: Mapped[int | None] = mapped_column(Integer, nullable=True)  # 1..5
    confidence: Mapped[float | None] = mapped_column(Float, nullable=True)  # Prism grade
    practice_extra: Mapped[str | None] = mapped_column(Text, nullable=True)  # pronunciation, examples
    audio_id: Mapped[str | None] = mapped_column(String(36), nullable=True)
    audio_lang: Mapped[str | None] = mapped_column(String(8), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

    session: Mapped[ChatSession] = relationship(back_populates="messages")


class ProgressStat(Base):
    __tablename__ = "progress_stats"
    __table_args__ = (
        UniqueConstraint("client_id", "practice_date", name="uq_progress_client_date"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    client_id: Mapped[str] = mapped_column(String(64), index=True, default="demo-user")
    practice_date: Mapped[date] = mapped_column(Date, default=date.today)
    turns_count: Mapped[int] = mapped_column(Integer, default=0)
    languages_json: Mapped[str] = mapped_column(String(500), default="{}")
    streak_days: Mapped[int] = mapped_column(Integer, default=0)


class User(Base):
    __tablename__ = "users"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True, nullable=False)
    password_hash: Mapped[str | None] = mapped_column(String(255), nullable=True)
    provider: Mapped[str] = mapped_column(String(32), nullable=False)  # google | email
    avatar_url: Mapped[str | None] = mapped_column(String(512), nullable=True)
    native_lang: Mapped[str | None] = mapped_column(String(8), nullable=True, default=None)
    target_lang: Mapped[str | None] = mapped_column(String(8), nullable=True, default=None)
    theme_mode: Mapped[str] = mapped_column(String(16), nullable=False, default="dark")
    font_style: Mapped[str] = mapped_column(String(16), nullable=False, default="noto_serif")
    # True only for a new account that has not chosen a level yet.
    needs_level: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)


class EmailOtpCode(Base):
    __tablename__ = "email_otp_codes"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    email: Mapped[str] = mapped_column(String(255), index=True, nullable=False)
    code_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    used: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class TurnRecord(Base):
    """One row per client turn_id, so a repeated request is not processed twice."""

    __tablename__ = "turn_records"

    key: Mapped[str] = mapped_column(String(120), primary_key=True)
    response: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class UserLanguageLevel(Base):
    __tablename__ = "user_language_levels"

    user_id: Mapped[str] = mapped_column(String(64), primary_key=True)
    lang: Mapped[str] = mapped_column(String(8), primary_key=True)
    level: Mapped[str] = mapped_column(String(16), nullable=False)
    points: Mapped[float | None] = mapped_column(Float, nullable=True)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)
