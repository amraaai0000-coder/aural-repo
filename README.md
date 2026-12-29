# Aural

> **Note:** This backend is deployed on AWS Lambda (Mumbai, `ap-south-1`) at https://gmv5nirm5dntkcfmrzhvqubiki0iqkoz.lambda-url.ap-south-1.on.aws. A scheduled ping calls `/health` every 5 minutes to keep it warm; the first request after a long idle gap can still take a second or two.

Aural is a voice-first backend for learning Indian languages by speaking. Learners get guided phrase practice with instant feedback, and can hold spoken conversations with ten roleplay characters such as a job interviewer, a shopkeeper, an auto driver, and close friends. Speech and language features run on Sarvam AI APIs.

## Architecture

Practice mode uses a two-part English-pivot flow so narration and the practiced phrase never mix languages:

1. The coach model (`sarvam-105b-conversations`) returns feedback narration in the learner's native language plus the next phrase to practice in English.
2. `sarvam-translate:v1` translates the English phrase into the target language; this step is skipped automatically when the target language is English.
3. Bulbul TTS (`bulbul:v4-pro`, fallback `bulbul:v4-flash`) streams the narration and the translated phrase as audio cues.

Supporting services:

- Dictate (`dictate-v1-2026-11-05`, mode `codemix`) turns the learner audio into finished text, with the expected phrase words as vocabulary; `saaras:v4` speech-to-text stays as the fallback.
- `sarvam-prism` grades each spoken attempt against the expected phrase and returns a verdict of correct, close, wrong, or other with calibrated probabilities.
- Roleplay mode keeps the coach in character, allows subtle emotion tags such as `<happy>` and sound tags such as `[LAUGH]`, and synthesizes replies with the tags preserved so the voice acts them out.

Roleplay characters and their voices are defined in `backend/app/data/roles.yaml`.

## Languages

Aural supports 11 languages:

| Language | Code |
| --- | --- |
| Hindi | `hi-IN` |
| English | `en-IN` |
| Bengali | `bn-IN` |
| Gujarati | `gu-IN` |
| Kannada | `kn-IN` |
| Malayalam | `ml-IN` |
| Marathi | `mr-IN` |
| Odia | `od-IN` |
| Punjabi | `pa-IN` |
| Tamil | `ta-IN` |
| Telugu | `te-IN` |

## Authentication and accounts

Authentication uses HS256 JWT bearer tokens signed with `JWT_SECRET` (default expiry: 7 days). All `/api/practice/*`, `/api/roleplay/*`, `/api/history/*`, and `/api/progress` routes require an `Authorization: Bearer <access_token>` header and scope sessions, history, and progress to the authenticated user's ID. `/health`, the email OTP and Google login routes, and `/uploads/*` do not require a bearer token.

| Method | Path | Auth | Description |
| --- | --- | --- | --- |
| `POST` | `/api/auth/email/send-code` | No | Accepts `{email}`, generates a 6-digit OTP valid for 10 minutes, sends it via the Brevo HTTP API, and stores its bcrypt hash. |
| `POST` | `/api/auth/email/verify-code` | No | Accepts `{email, code}`, verifies the latest unused unexpired OTP, marks it used, finds or creates the user (`provider="email"`), and returns `{access_token, token_type, user}`. |
| `POST` | `/api/auth/google` | No | Accepts `{id_token}`, verifies it against `GOOGLE_CLIENT_ID` with `google-auth`, finds or creates the user (`provider="google"`), and returns `{access_token, token_type, user}`. |
| `GET` | `/api/auth/me` | Bearer | Returns `id`, `email`, `provider`, `avatar_url`, `has_password`, and `created_at`. |
| `POST` | `/api/auth/update-password` | Bearer | Accepts only `{new_password, confirm_password}` (no current password required). Validates non-blank length (8 characters minimum, 72 bytes maximum) and matching confirmation, then saves the bcrypt hash. |
| `POST` | `/api/auth/avatar` | Bearer | Accepts a multipart image upload (`file`, jpg/jpeg/png/webp, max 5 MB), saves it under `backend/uploads/avatars/`, updates `avatar_url`, and returns `{avatar_url}`. |

Uploaded avatars are served statically at `/uploads/avatars/<filename>`. For deployments on read-only or ephemeral filesystems such as AWS Lambda, configure persistent writable storage if locally uploaded avatars need to persist across instances.

### Brevo HTTP API OTP setup

Email OTP codes are sent over HTTPS using `POST https://api.brevo.com/v3/smtp/email` with the `api-key` header. SMTP is not used.

1. Create a Brevo account and generate an API key in the Brevo dashboard.
2. Verify a sender email address in Brevo.
3. Set `BREVO_API_KEY`, `BREVO_SENDER_EMAIL`, and optionally `BREVO_SENDER_NAME` (defaults to `Aural`).

### Google login setup

1. Create an OAuth 2.0 Client ID in Google Cloud Console for the client flow issuing Google ID tokens.
2. Set `GOOGLE_CLIENT_ID` to that client ID on the backend.
3. Obtain an ID token on the client (for example via browser-mode Google sign-in) and submit it to `POST /api/auth/google`.

## Environment variables

| Variable | Purpose |
| --- | --- |
| `SARVAM_API_KEY` | Required for speech and language routes. Sarvam API subscription key. |
| `DATABASE_URL` | SQLAlchemy database URL. Defaults to `sqlite:///./aural.db`. PostgreSQL `postgres://` prefixes are normalized automatically. |
| `JWT_SECRET` | Required for authentication. Secret used to sign and verify HS256 JWT access tokens. |
| `JWT_EXPIRE_MINUTES` | Optional. Access token lifetime in minutes. Defaults to `10080` (7 days). |
| `BREVO_API_KEY` | Required for email OTP login. Brevo HTTP API key. |
| `BREVO_SENDER_EMAIL` | Required for email OTP login. Verified sender address in Brevo. |
| `BREVO_SENDER_NAME` | Optional. Sender display name for OTP emails. Defaults to `Aural`. |
| `GOOGLE_CLIENT_ID` | Required for Google login. OAuth client ID used to verify Google ID tokens. |
| `TTS_MODEL` | Optional. Defaults to `bulbul:v4-pro`. |
| `TTS_SPEAKER` | Optional. Defaults to `shubh_hi_ads`. |
| `SILENCE_MS` | Optional. Defaults to `600`. |
| `CORS_ORIGINS` | Optional. Comma-separated allowed origins. Defaults to `*`. |

Additional optional overrides live in `backend/app/config.py`. See `backend/.env.example` for a template.

## Local run

```bash
cd backend
pip install -r requirements.txt
cp .env.example .env
# Fill in SARVAM_API_KEY, JWT_SECRET, BREVO_API_KEY, BREVO_SENDER_EMAIL, and GOOGLE_CLIENT_ID in .env
uvicorn app.main:app --reload
```

The API serves at `http://127.0.0.1:8000` with interactive docs at `/docs`. Endpoints cover authentication and account management, practice turns, TTS and STT, roleplay roles and turns, the Bulbul v4-pro voice catalog (`GET /api/voices`, Bearer auth), session history, and progress stats.

## Deploying

### AWS Lambda (Mumbai)

The live deployment is a Lambda function `aural-api` in `ap-south-1`:

- Python 3.12, x86_64, 1024 MB memory, 60 s timeout, handler `run.sh`
- Lambda Web Adapter layer (`LambdaAdapterLayerX86:30`), with `run.sh` starting the app:
  ```bash
  #!/bin/bash
  exec python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
  ```
- Function URL with auth `NONE` and invoke mode `RESPONSE_STREAM`
- EventBridge Scheduler rule `aural-ping` calls `/health` every 5 minutes to keep the function warm

Environment variables: `SARVAM_API_KEY`, `DATABASE_URL` (a PostgreSQL URL, with `?sslmode=require`), `TTS_MODEL=bulbul:v4-pro`, `JWT_SECRET`, `BREVO_API_KEY`, `BREVO_SENDER_EMAIL`, `BREVO_SENDER_NAME`, `GOOGLE_CLIENT_ID`, plus the Lambda Web Adapter settings:

```
AWS_LAMBDA_EXEC_WRAPPER=/opt/bootstrap
AWS_LWA_PORT=8000
AWS_LWA_READINESS_CHECK_PATH=/health
AWS_LWA_INVOKE_MODE=response_stream
```

### Render (alternative)

`render.yaml` is a Render blueprint. Create a service from it, set `SARVAM_API_KEY`, `DATABASE_URL` (point it at a Render PostgreSQL instance), `JWT_SECRET`, `BREVO_API_KEY`, `BREVO_SENDER_EMAIL`, and `GOOGLE_CLIENT_ID`, and Render builds and starts the app. A `/health` endpoint is configured for uptime checks.

## Project layout

```
backend/
  app/
    main.py            FastAPI app, CORS, static uploads mount, lifespan, health
    config.py          settings and env handling
    db.py              engine, session factory, init_db
    models.py          sessions, messages, progress, users, email OTP tables
    data/roles.yaml    ten roleplay characters
    data/voices.yaml   curated Bulbul v4-pro voice catalog (50 voices)
    routers/           auth, practice, roleplay, history, progress, voices
    services/          auth_utils, brevo, chat, translate, tts, stt, prism, chunker
  uploads/avatars/     uploaded user avatars (created at runtime)
  .env.example
  requirements.txt
  render.yaml
```
