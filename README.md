# Aural

Aural is a voice-first app for learning Indian languages by speaking. You say a
phrase, it tells you what was right and what was off, and then you keep talking
with a roleplay character. 10 Indian languages and English (`en-IN`), 110 language pairs.

Built for the Sarvam Year-End Hackathon (Beta Testers track), on Sarvam models.

## What is in this repo

- `backend/` - FastAPI service on AWS Lambda (Mumbai). See `backend_readme.md`.
- `mobile/` - the Flutter app for Android. See `frontend_readme.md`.
- `Sarvam_Hackathon_Feedback.md` - what we found while testing Sarvam products.
- `CHANGES.md` - recent changes, newest first.

## How a practice turn works

1. The learner speaks. The audio goes to the streaming speech relay, which runs
   Dictate with the expected phrase as vocabulary. Saaras v4 is the fallback.
2. Sarvam Prism reads the intent: an attempt, a question, or just talk. When it
   is an attempt, Prism also grades it (correct, close, wrong).
3. The coach is Sarvam 105B Conversations. It writes the feedback in the
   learner's native language and picks the next phrase.
4. The reply is rebuilt in one fixed format. Pronunciation brackets, the
   language check and the translations happen in code, not in the model.
5. Bulbul v4 Pro speaks the narration and the phrase. In roleplay the emotion
   tags go to the voice and are stripped from the text on screen.

## Sarvam products used

- Sarvam 105B Conversations - the practice coach and the roleplay character.
- Sarvam Prism - intent and grading.
- Saaras v4 - speech to text.
- Dictate - streaming speech to text with the expected phrase as vocabulary.
- Bulbul v4 Pro - text to speech, with Bulbul v4 Flash as the fallback.
- Sarvam Translate - translation of the practiced phrase.
- Token Factory - GLM 5.3 for the Teacher's hard questions.
- Cowork - used in the build, not called from the code.

## Where it runs

- API: https://gmv5nirm5dntkcfmrzhvqubiki0iqkoz.lambda-url.ap-south-1.on.aws
- Web build: the same Lambda serves the Flutter web build under `/web/`.
- Speech relay: a small EC2 box in Mumbai holds the WebSocket.

## What comes next

- Plans and ads. Every learner gets a free daily practice limit. When it runs
  out, they watch a short ad or upgrade the plan (Rs 199, Rs 299, Rs 499). The
  ad inventory is sold to businesses, and the payment side is the same account
  system. Both screens exist in the app, UI only.
- A learner network. People who learn each other's languages can be matched for
  a swap, so the app becomes a chat platform and not just a coach.
- Open gaps: Bulbul v4 Pro reads some emotion tags in the wrong order about two
  times in ten. Options in the wrong script used to leak into quiz questions;
  the check is in `options.py` now, and the report has the details.
