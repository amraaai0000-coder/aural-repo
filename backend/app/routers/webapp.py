"""Serves the Flutter web build kept in S3 under the web/ prefix."""
import mimetypes

from fastapi import APIRouter, Response

from app.services import storage

router = APIRouter(prefix="/web", tags=["web"])

_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".js": "application/javascript; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".wasm": "application/wasm",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".svg": "image/svg+xml",
    ".ico": "image/x-icon",
    ".ttf": "font/ttf",
    ".otf": "font/otf",
    ".woff2": "font/woff2",
    ".mp3": "audio/mpeg",
    ".bin": "application/octet-stream",
}


def _type(path: str) -> str:
    for end, kind in _TYPES.items():
        if path.endswith(end):
            return kind
    return mimetypes.guess_type(path)[0] or "application/octet-stream"


@router.get("")
@router.get("/")
def web_root():
    return _file("index.html")


@router.get("/{path:path}")
def web_file(path: str):
    return _file(path or "index.html")


def _file(path: str) -> Response:
    data = storage.get(f"web/{path}")
    if data is None:
        data = storage.get("web/index.html")
        if data is None:
            return Response("Not found", status_code=404)
        path = "index.html"
    return Response(content=data, media_type=_type(path),
                    headers={"Cache-Control": "no-cache"})
