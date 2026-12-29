from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


def normalize_database_url(url: str) -> str:
    """Fix URLs that Render and Layerbase hand out.

    postgres:// is not accepted by SQLAlchemy; both render and layerbase
    still emit it. Also swap plain postgresql:// to the psycopg2 driver
    so the engine and requirements stay consistent.
    """
    if url.startswith("postgres://"):
        url = url.replace("postgres://", "postgresql://", 1)
    if url.startswith("postgresql://"):
        url = url.replace("postgresql://", "postgresql+psycopg2://", 1)
    return url


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    sarvam_api_key: str = ""
    database_url: str = "sqlite:///./aural.db"

    stt_model: str = "saaras:v4"
    dictate_url: str = "https://api.sarvam.ai/v2/dictate"
    dictate_model: str = "dictate-v1-2026-11-05"
    dictate_timeout: float = 20.0
    prism_url: str = "https://api.sarvam.ai/v2/systemone"
    prism_model: str = "sarvam-prism"
    llm_base_url: str = "https://api.sarvam.ai/v1"
    llm_model: str = "sarvam-105b-conversations"
    # Practice coach routing: these native->target pairs (comma separated) use
    # Gnani, every other pair uses llm_model. Override with FAILED_PAIRS.
    failed_pairs: str = (
        "hi-IN->bn-IN,bn-IN->od-IN,gu-IN->bn-IN,gu-IN->kn-IN,"
        "gu-IN->ml-IN,gu-IN->ta-IN,gu-IN->te-IN,kn-IN->ml-IN,"
        "kn-IN->mr-IN,kn-IN->ta-IN,ml-IN->hi-IN,ml-IN->bn-IN,"
        "mr-IN->pa-IN,od-IN->bn-IN,od-IN->ml-IN,od-IN->mr-IN,"
        "od-IN->pa-IN,od-IN->te-IN,pa-IN->en-IN,pa-IN->hi-IN,"
        "pa-IN->gu-IN,pa-IN->ml-IN,pa-IN->od-IN,pa-IN->ta-IN,"
        "ta-IN->hi-IN,ta-IN->kn-IN,ta-IN->te-IN,te-IN->en-IN"
    )
    gnani_api_key: str = ""
    gnani_api_url: str = ""
    gnani_model: str = ""
    transliterate_url: str = "https://api.sarvam.ai/transliterate"
    translate_url: str = "https://api.sarvam.ai/translate"
    translate_model: str = "sarvam-translate:v1"
    tts_stream_url: str = "https://api.sarvam.ai/text-to-speech/stream"
    tts_rest_url: str = "https://api.sarvam.ai/text-to-speech"
    tts_model: str = "bulbul:v4-pro"
    tts_fallback_model: str = "bulbul:v4-flash"
    tts_speaker: str = "shubh_hi_ads"

    brevo_api_key: str = ""
    brevo_sender_email: str = ""
    brevo_sender_name: str = "Aural"
    google_client_id: str = ""
    jwt_secret: str = ""
    jwt_expire_minutes: int = 10080

    # S3 storage for reply audio and voice previews. Empty bucket disables storage.
    s3_bucket: str = ""
    s3_audio_prefix: str = "reply-audio"
    s3_preview_prefix: str = "voice-previews"

    # Below this top-choice probability the learner is asked to say it again.
    prism_threshold: float = 0.6
    prism_timeout: float = 6.0
    coach_timeout: float = 12.0
    roleplay_timeout: float = 20.0
    translate_timeout: float = 5.0
    # One /practice/turn (Prism, coach, translate and the retry) ends within this,
    # leaving room for speech inside the app's 25 s.
    practice_budget: float = 19.0
    practice_retry_min: float = 6.0
    # Back-translation similarity (0..1) below this asks the coach once more.
    practice_match_threshold: float = 0.35
    practice_max_tokens: int = 1600

    tavily_api_key: str = ""
    tavily_timeout: float = 8.0
    # GLM 5.3 runs on Sarvam Token Factory: the same Sarvam API key, V2 endpoint.
    token_factory_base_url: str = "https://api.sarvam.ai/v2"
    glm_model: str = "glm5.3"
    glm_timeout: float = 40.0

    silence_ms: int = 600
    max_tts_chars: int = 490
    cors_origins: str = "*"


settings = Settings()
