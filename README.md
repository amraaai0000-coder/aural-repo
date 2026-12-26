# Aural

> **Note:** This backend is deployed on AWS Lambda (Mumbai, `ap-south-1`) at https://gmv5nirm5dntkcfmrzhvqubiki0iqkoz.lambda-url.ap-south-1.on.aws. A scheduled ping calls `/health` every 5 minutes to keep it warm; the first request after a long idle gap can still take a second or two.

Aural is a voice-first backend for learning Indian languages by speaking. Learners get guided phrase practice with instant feedback, and can hold spoken conversations with ten roleplay characters such as a job interviewer, a shopkeeper, an auto driver, and close friends. All speech and language work runs on Sarvam AI APIs.

## Architecture

Practice mode uses a two-part English-pivot flow so narration and the practiced phrase never mix languages:

1. The coach model (`sarvam-105b-conversations`) returns feedback narration in the learner's native language plus the next phrase to practice in English.
2. `sarvam-translate:v1` translates the English phrase into the target language; this step is skipped automatically when the target language is English.
3. Bulbul TTS streams the narration and the translated phrase as audio cues.

Supporting services:

- `saaras:v4` speech-to-text transcribes learner audio (streaming WebSocket or REST fallback).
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

## Environment variables

| Variable | Purpose |
| --- | --- |
| `SARVAM_API_KEY` | Required. Sarvam API subscription key. |
| `DATABASE_URL` | SQLAlchemy database URL. Defaults to a local SQLite file. Render supplies a PostgreSQL URL; `postgres://` prefixes are normalized automatically. |

Optional overrides live in `backend/app/config.py` (TTS model, speaker, chunk size, silence threshold).

## Local run

```bash
cd backend
pip install -r requirements.txt
export SARVAM_API_KEY=your_key
uvicorn app.main:app --reload
```

The API serves at `http://127.0.0.1:8000` with interactive docs at `/docs`. Endpoints cover practice turns, TTS and STT, roleplay roles and turns, session history, and progress stats.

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

Environment variables: `SARVAM_API_KEY`, `DATABASE_URL` (a PostgreSQL URL, with `?sslmode=require`), `TTS_MODEL=bulbul:v4-pro`, plus the Lambda Web Adapter settings:

```
AWS_LAMBDA_EXEC_WRAPPER=/opt/bootstrap
AWS_LWA_PORT=8000
AWS_LWA_READINESS_CHECK_PATH=/health
AWS_LWA_INVOKE_MODE=response_stream
```

### Render (alternative)

`render.yaml` is a Render blueprint. Create a service from it, set `SARVAM_API_KEY` and `DATABASE_URL` (point it at a Render PostgreSQL instance), and Render builds and starts the app. A `/health` endpoint is configured for uptime checks.

## Project layout

```
backend/
  app/
    main.py            FastAPI app, CORS, lifespan, health
    config.py          settings and env handling
    db.py              engine, session factory, init_db
    models.py          sessions, messages, progress tables
    data/roles.yaml    ten roleplay characters
    routers/           practice, roleplay, history, progress
    services/          chat, translate, tts, stt, prism, chunker
  requirements.txt
  render.yaml
```
