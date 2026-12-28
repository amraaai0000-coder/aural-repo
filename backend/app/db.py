from sqlalchemy import create_engine, inspect, text
from sqlalchemy.orm import declarative_base, sessionmaker

from app.config import normalize_database_url, settings

DATABASE_URL = normalize_database_url(settings.database_url)

IS_POSTGRES = DATABASE_URL.startswith("postgresql")

engine = create_engine(
    DATABASE_URL,
    pool_pre_ping=True,
    pool_size=5,
    max_overflow=5,
    pool_recycle=300,
    future=True,
)

SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False, future=True)

Base = declarative_base()


def init_db() -> None:
    import app.models as models  # noqa: F401  register tables on Base

    Base.metadata.create_all(bind=engine)

    migrations = {
        "users": (
            ("native_lang", "ALTER TABLE users ADD COLUMN native_lang VARCHAR(8) NULL"),
            ("target_lang", "ALTER TABLE users ADD COLUMN target_lang VARCHAR(8) NULL"),
            ("theme_mode", "ALTER TABLE users ADD COLUMN theme_mode VARCHAR(16) NOT NULL DEFAULT 'dark'"),
            ("font_style", "ALTER TABLE users ADD COLUMN font_style VARCHAR(16) NOT NULL DEFAULT 'noto_serif'"),
            ("needs_level", "ALTER TABLE users ADD COLUMN needs_level BOOLEAN NOT NULL DEFAULT FALSE"),
        ),
        "user_language_levels": (
            ("points", "ALTER TABLE user_language_levels ADD COLUMN points FLOAT NULL"),
        ),
        "chat_sessions": (
            ("research", "ALTER TABLE chat_sessions ADD COLUMN research TEXT NULL"),
            ("quiz_round", "ALTER TABLE chat_sessions ADD COLUMN quiz_round INTEGER NULL"),
            ("quiz_answered", "ALTER TABLE chat_sessions ADD COLUMN quiz_answered INTEGER NULL"),
            ("quiz_right", "ALTER TABLE chat_sessions ADD COLUMN quiz_right INTEGER NULL"),
            ("quiz_first_right", "ALTER TABLE chat_sessions ADD COLUMN quiz_first_right INTEGER NULL"),
            ("session_lang", "ALTER TABLE chat_sessions ADD COLUMN session_lang VARCHAR(8) NULL"),
            ("scene", "ALTER TABLE chat_sessions ADD COLUMN scene VARCHAR(200) NULL"),
            ("ended_at", "ALTER TABLE chat_sessions ADD COLUMN ended_at TIMESTAMP WITH TIME ZONE NULL"),
        ),
        "chat_messages": (
            ("practice_extra", "ALTER TABLE chat_messages ADD COLUMN practice_extra TEXT NULL"),
            ("difficulty", "ALTER TABLE chat_messages ADD COLUMN difficulty INTEGER NULL"),
            ("confidence", "ALTER TABLE chat_messages ADD COLUMN confidence FLOAT NULL"),
            ("audio_id", "ALTER TABLE chat_messages ADD COLUMN audio_id VARCHAR(36) NULL"),
            ("audio_lang", "ALTER TABLE chat_messages ADD COLUMN audio_lang VARCHAR(8) NULL"),
        ),
    }
    inspector = inspect(engine)
    missing_ddls = []
    for table, columns in migrations.items():
        if not inspector.has_table(table):
            continue
        existing = {col["name"] for col in inspector.get_columns(table)}
        missing_ddls += [ddl for column, ddl in columns if column not in existing]
    if missing_ddls:
        with engine.begin() as conn:
            for ddl in missing_ddls:
                conn.execute(text(ddl))


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
