# Aural mobile

Flutter 3.47.5, Dart 3.13.4, JDK 17, package `com.aural.kirok`.

## Run

    flutter pub get
    flutter run \
      --dart-define=API_BASE_URL=https://your-server.example \
      --dart-define=GOOGLE_SERVER_CLIENT_ID=your-web-client-id

`API_BASE_URL` has no `/api` at the end. It defaults to `http://10.0.2.2:8000`
(Android emulator). Google Sign-In also needs an Android OAuth client for
`com.aural.kirok` with your SHA-1.

## Check

    flutter analyze
    flutter test
    flutter build apk --debug --dart-define=API_BASE_URL=https://example.com

These commands have not been run on this code. It was checked by hand.

## Stored data

Theme, languages, session titles, messages, avatar and progress all come from
the backend. The device keeps only the JWT, in `flutter_secure_storage`.

- `PATCH /api/auth/preferences` saves theme and languages.
- `PATCH /api/history/sessions/{session_id}` renames a session.
- History and progress models follow `routers/history.py` and
  `routers/progress.py`. The history list has no verdict, so cards show a turn
  count.

Signed out, the app is always in the dark theme.

## Notes

- End of speech is 250 ms of silence (`AppConfig.silenceEndMs`). Test on a real
  phone; people often pause longer than that inside a sentence.
- Tap the orb while it is speaking to interrupt. The mic is closed during
  playback to avoid hearing itself.
- Progress shows sessions and turns. The mockup's accuracy card needs a backend
  field that the contract does not list.
- The logout button is solid, as the prompt says (the mockup shows an outline).
- `core/api_client.dart` does the job of `api_service.dart`.
- `READ_MEDIA_IMAGES` is declared because the prompt asks for gallery
  permission. The Android photo picker does not need it and Play review may
  question it.
- Changed from the uploaded code: `core/api_client.dart` (patch, delete, byte
  stream, form fields), `core/constants.dart` (Odia added),
  `services/roleplay_service.dart` (rewritten for `/api/roleplay/*`).
