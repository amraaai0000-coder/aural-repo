# Aural backend

FastAPI service, Python 3.12. Deployed on AWS Lambda (Mumbai, ap-south-1) behind
the Lambda Web Adapter, so the same FastAPI app runs locally and in the cloud.

Live URL: https://gmv5nirm5dntkcfmrzhvqubiki0iqkoz.lambda-url.ap-south-1.on.aws

## How a practice turn works

1. `POST /api/practice/stt` takes the learner's audio. Dictate
   (`dictate-v1-2026-11-05`, mode `codemix`) transcribes it with the expected
   phrase words as vocabulary. Saaras v4 stays as the fallback.
2. `POST /api/practice/turn` runs the coach:
   - Prism (`sarvam-prism`) gives the intent and, for an attempt, the grade.
   - `sarvam-105b-conversations` writes the feedback in the native language
     and the next phrase in English.
   - `sarvam-translate:v1` turns that phrase into the target language.
   - `reply_format.py` rebuilds the reply: pronunciation brackets in the
     learner's script, the language check, and the translation of a wrong
     field. The model never writes brackets itself.
   - Bulbul (`bulbul:v4-pro`, fallback `bulbul:v4-flash`) streams the audio.
3. `POST /api/audio/{message_id}` replays the stored audio of a message.

Roleplay uses the same coach with a role from `app/data/roles.yaml` (11
characters: job interview, teacher, tech recruiter, shopkeeper, auto driver,
doctor and more). Emotion tags like `<happy>` and sound tags like `[LAUGH]` go
to Bulbul and are stripped from the text shown on screen.

## Flow that keeps it fast

- Two retries at most per turn, inside a deadline. A reply that repeats the
  sentence already on screen, or has examples that repeat, is asked again once
  and then dropped, never shown.
- Coach calls for a failed pair can be routed to Gnani. `FAILED_PAIRS` lists
  the native->target pairs; without Gnani settings every pair stays on Sarvam.
- Chunked TTS keeps each piece under 490 characters and drops chunks with no
  letters or digits.

## Endpoints

| Method | Path | What it does |
| --- | --- | --- |
| POST | `/api/auth/email/send-code` | Send an OTP by email (Brevo) |
| POST | `/api/auth/email/verify-code` | Verify the OTP, return a JWT |
| POST | `/api/auth/google` | Sign in with a Google ID token |
| GET | `/api/auth/me` | The signed-in user |
| PATCH | `/api/auth/preferences` | Save theme and language pair |
| POST | `/api/auth/avatar` | Upload the profile photo (goes to S3) |
| GET | `/api/auth/avatar/{filename}` | Serve the profile photo |
| POST | `/api/auth/update-password` | Change the password |
| DELETE | `/api/auth/account` | Delete the account |
| GET | `/api/languages` | The 11 languages |
| GET, PUT | `/api/levels` | The learner's level per language |
| POST | `/api/practice/turn` | One practice turn |
| POST | `/api/practice/stt` | Speech to text for practice |
| POST | `/api/practice/tts` | Text to speech for practice |
| GET | `/api/roleplay/roles` | The roleplay characters |
| POST | `/api/roleplay/start` | Start a roleplay session |
| POST | `/api/roleplay/turn` | One roleplay turn |
| POST | `/api/roleplay/tts` | Text to speech for roleplay |
| POST | `/api/roleplay/end` | End the session |
| GET | `/api/history/sessions` | Past sessions |
| GET, PATCH, DELETE | `/api/history/sessions/{id}` | Read, rename, delete |
| GET | `/api/progress` | Points, streak, mastery |
| GET | `/api/voices` | The Bulbul voice catalog |
| GET | `/api/voices/{id}/preview` | A short preview of a voice |
| POST | `/api/audio/{message_id}` | Replay a message's audio |
| GET | `/web/` | The Flutter web build |

## Files

- `app/main.py` - the app, CORS, static uploads, health.
- `app/config.py` - every setting, read from the environment.
- `app/models.py`, `app/db.py` - SQLAlchemy models and the session factory.
- `app/routers/` - auth, practice, roleplay, history, progress, voices,
  languages, levels, audio, webapp.
- `app/services/` - chat (coach), prism, tts, stt, translate, chunker,
  reply_format, options, spoken, phrases, learning, quiz, research, glm,
  storage (S3), clean, http.
- `app/data/roles.yaml` - the 11 roleplay characters.
- `app/data/voices.yaml` - the curated voice catalog.
- `app/data/grammar/*.md` - grammar notes per language, added to the prompt.

## Environment

Required: `SARVAM_API_KEY`, `JWT_SECRET`, `DATABASE_URL` (Postgres,
`?sslmode=require`), `GOOGLE_CLIENT_ID`, `BREVO_API_KEY`,
`BREVO_SENDER_EMAIL`, `BREVO_SENDER_NAME`.

Storage: `S3_BUCKET`, `S3_AUDIO_PREFIX=reply-audio`,
`S3_PREVIEW_PREFIX=voice-previews`. Empty bucket turns storage off.

Models: `LLM_MODEL=sarvam-105b-conversations`, `TTS_MODEL=bulbul:v4-pro`,
`TTS_FALLBACK_MODEL=bulbul:v4-flash`, `STT_MODEL=saaras:v4`,
`PRISM_MODEL=sarvam-prism`, `TRANSLATE_MODEL=sarvam-translate:v1`.

Optional: `TAVILY_API_KEY` (Tech Recruiter research), `GNANI_API_KEY`,
`GNANI_API_URL`, `GNANI_MODEL`, `FAILED_PAIRS`, `CORS_ORIGINS`.

Lambda: `AWS_LAMBDA_EXEC_WRAPPER=/opt/bootstrap`, `AWS_LWA_PORT=8000`,
`AWS_LWA_READINESS_CHECK_PATH=/health`, `AWS_LWA_INVOKE_MODE=response_stream`.

## Deploy

1. Build the zip: the `app/` tree plus the packages in `requirements.txt`.
   Keep `botocore/data` intact, including `endpoints.json`, `partitions.json`,
   `_retry.json` and `sdk-default-configuration.json`.
2. `aws lambda update-function-code --function-name aural-api --zip-file fileb://lambda.zip --region ap-south-1`.
3. Check `GET /health`.

The zip is about 40 MB. Bigger uploads fail with an SSL EOF error.

## Known gaps

- Prism and the coach disagree on borderline attempts now and then.
- Roleplay audio is cached in S3 by content hash; a changed reply makes a new
  object and the old one is left in place.
- The web build lives only on the Lambda and the S3 bucket, not in the repo.
