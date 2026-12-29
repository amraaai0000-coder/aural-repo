from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from app.config import settings
from app.db import init_db
from app.routers import audio, auth, history, languages, levels, practice, progress, roleplay, voices, webapp


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Create tables on startup. A missing or bad DATABASE_URL must not
    crash the import or the app: quick checks still boot with routes up."""
    try:
        init_db()
    except Exception as exc:
        print(f"database init skipped: {exc}")
    yield


app = FastAPI(title="Aural API", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=[o.strip() for o in settings.cors_origins.split(",") if o.strip()],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(audio.router)
app.include_router(auth.router)
app.include_router(languages.router)
app.include_router(levels.router)
app.include_router(practice.router)
app.include_router(roleplay.router)
app.include_router(history.router)
app.include_router(progress.router)
app.include_router(voices.router)
app.include_router(webapp.router)
app.mount(
    "/uploads",
    StaticFiles(directory=str(auth.AVATAR_UPLOAD_DIR.parent), check_dir=False),
    name="uploads",
)


@app.get("/health")
def health():
    return {"status": "ok"}
