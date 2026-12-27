"""S3 storage for reply audio and voice previews."""
import os
from functools import lru_cache

from app.config import settings


def enabled() -> bool:
    return bool(settings.s3_bucket)


@lru_cache(maxsize=1)
def _client():
    import boto3
    from botocore.config import Config

    region = os.getenv("AWS_REGION") or os.getenv("AWS_DEFAULT_REGION")
    return boto3.client(
        "s3",
        region_name=region,
        # The regional endpoint keeps presigned URLs from being redirected.
        endpoint_url=f"https://s3.{region}.amazonaws.com" if region else None,
        config=Config(signature_version="s3v4"),
    )


def put(key: str, data: bytes) -> None:
    _client().put_object(Bucket=settings.s3_bucket, Key=key, Body=data, ContentType="audio/mpeg")


def get(key: str) -> bytes | None:
    from botocore.exceptions import ClientError

    try:
        return _client().get_object(Bucket=settings.s3_bucket, Key=key)["Body"].read()
    except ClientError:
        return None


def exists(key: str) -> bool:
    from botocore.exceptions import ClientError

    try:
        _client().head_object(Bucket=settings.s3_bucket, Key=key)
    except ClientError:
        return False
    return True


def url(key: str, expires: int = 3600) -> str:
    return _client().generate_presigned_url(
        "get_object", Params={"Bucket": settings.s3_bucket, "Key": key}, ExpiresIn=expires
    )


def preview_key(voice_id: str) -> str:
    return f"{settings.s3_preview_prefix.strip('/')}/{voice_id}.mp3"


def reply_key(user_id: str, audio_id: str) -> str:
    return f"{settings.s3_audio_prefix.strip('/')}/{user_id}/{audio_id}.mp3"
