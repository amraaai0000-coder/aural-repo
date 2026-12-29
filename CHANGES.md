# Backend changes (prompts 15 to 17)

## Learn (practice) replies
- Code now builds the reply format and adds pronunciation brackets, so it does not depend on the model.
- Wrong-language explanations are translated; target words are masked so they survive translation.
- Verdict comes first on attempts. A correct attempt moves to the next sentence.
- New `chat` intent: questions and small talk get a short answer with no grading.
- Old explanations are no longer sent back to the model, which kept copying the wrong language.
- Session title is now "Learn". API paths and database names are unchanged.

## Accounts and progress
- Only new accounts are asked for a level; older ones default to beginner. Added "advanced".
- Points per language, with level thresholds at 2000, 5000 and 10000.
- Added account deletion. S3 cleanup needs `s3:DeleteObject` on the Lambda role.

## Roleplay
- Broken emotion tags are filtered too, with one Prism check per reply.
- Removed extra Prism calls; reply language is read from the script.

## Deploy
- New database columns are added on startup. Deploy the backend before the app.
