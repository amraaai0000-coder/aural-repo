# Aural frontend

Flutter 3.47.5, Dart 3.13.4, JDK 17. Android package `com.aural.kirok`,
version 2.4.1+2.

The app talks to the Aural backend (see `backend_readme.md`). Nothing else
needs to be running.

## Screens

- **Splash** - the logo, then the session check.
- **Login** - Google sign-in or email OTP. No password login.
- **Language selection** - native language and the language to learn, out of 11.
- **Level** - beginner, intermediate, advanced, fluent. Saved per language.
- **Learn (Practice)** - the main screen. A large orb at the top, then a few
  lines of text. You speak, the reply types out with the audio, and the
  pronunciation brackets appear whole while the rest of the text follows the
  voice. Each new sentence comes with a word-by-word breakdown and three
  examples (present, past, future), each with a tense label in your language.
- **Roleplay** - 11 characters, each with its own avatar and voice: job
  interview, teacher, tech recruiter, shopkeeper, auto driver, doctor, customer
  care, new neighbour and more. The coach stays in character, and its emotion
  tags are heard in the voice but never shown as text. Quizzes and the
  interview run on a question, a feedback line, then the next question.
- **History** - past sessions, tap one to read the turns and replay the audio.
- **Progress** - points, streak and mastery per language.
- **Account** - avatar, appearance (dark, light, system), Upgrade Plan cards
  (Rs 199, Rs 299, Rs 499), Watch Ad card, font style, language pair, logout,
  delete account.

## Speaking and listening

- Recording is 16 kHz mono 16-bit PCM.
- End of speech is 500 ms of silence (`AppConfig.silenceEndMs`). On a real
  phone people pause longer than that inside a sentence, so 250 ms cut turns
  short.
- Live speech to text streams over a WebSocket to the relay in
  `AppConfig.wsBaseUrl`. The relay is the only part that is not on Lambda.
- Silero VAD runs on device (`assets/models/silero_vad.onnx`).
- Tap the orb while it is speaking to interrupt. The mic is closed during
  playback.

## Build

    flutter pub get
    flutter run \
      --dart-define=API_BASE_URL=https://your-server.example \
      --dart-define=GOOGLE_SERVER_CLIENT_ID=your-web-client-id \
      --dart-define=WS_BASE_URL=wss://your-relay.example

`API_BASE_URL` has no `/api` at the end. It defaults to `http://10.0.2.2:8000`,
the Android emulator host. Google Sign-In needs an Android OAuth client for
`com.aural.kirok` with the signing SHA-1.

Release APK:

    flutter build apk --release --target-platform android-arm64 \
      --dart-define=API_BASE_URL=... --dart-define=GOOGLE_SERVER_CLIENT_ID=... \
      --dart-define=WS_BASE_URL=...

The APK is signed with `android/keystore.p12` (alias `aural`, password
`aural2026`), so the SHA-1 stays the same across builds and Google Sign-In
keeps working. GitHub Actions runs the same build
(`.github/workflows/build-apk.yml`) and uploads the APK as an artifact.

## Checks

    flutter analyze
    flutter test

Six test files cover the models, services, VAD, the voice session, the DB sync
and the UI rules.

## Stored data

Theme, languages, session titles, messages, avatar and progress all come from
the backend. The device keeps only the JWT, in `flutter_secure_storage`.

- `PATCH /api/auth/preferences` saves theme and languages.
- `PATCH /api/history/sessions/{id}` renames a session.

Signed out, the app is always in the dark theme.

## Known gaps

- `READ_MEDIA_IMAGES` is declared for the gallery picker; the Android photo
  picker does not need it.
- The Upgrade Plan and Watch Ad cards are UI only for now. The backend has no
  payment or limit code yet.
- The progress screen shows sessions and turns; the accuracy card needs a
  backend field that the contract does not list.
