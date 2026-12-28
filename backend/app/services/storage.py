"""S3 storage for reply audio and voice previews."""
import hashlib
import os
import re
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


def delete_prefix(prefix: str) -> None:
    """Delete every object whose key starts with prefix."""
    pages = _client().get_paginator("list_objects_v2").paginate(
        Bucket=settings.s3_bucket, Prefix=prefix)
    for page in pages:
        keys = [{"Key": item["Key"]} for item in page.get("Contents", [])]
        if keys:
            result = _client().delete_objects(Bucket=settings.s3_bucket, Delete={"Objects": keys})
            if result.get("Errors"):
                raise RuntimeError(f"{len(result['Errors'])} files were not deleted")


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


def question_key(role_id: str, lang: str, voice_id: str, text: str) -> str:
    """Shared by every learner: the same words in the same voice are one file."""
    words = " ".join(re.sub(r"<[^<>\n]*>|\[[^\[\]\n]*\]", " ", text).split())
    slug = hashlib.sha1(words.encode("utf-8")).hexdigest()[:20]
    voice = re.sub(r"\W", "", voice_id)
    return f"roleplay-audio/{role_id}/{lang}/{voice}-{slug}.mp3"


def reply_prefix(user_id: str) -> str:
    return f"{settings.s3_audio_prefix.strip('/')}/{user_id}/"


def reply_key(user_id: str, audio_id: str) -> str:
    return f"{reply_prefix(user_id)}{audio_id}.mp3"
