# Backend changes (prompt 15)

- Pronunciation: prompt saaf; `corrected` me sirf native-script pronunciation wala bracket. Galat script ya meaning jaisa ho to ek retry, phir bracket nahi lagta. Grammar explanation 80 words tak, `practice_max_tokens` 1600.
- TTS: brackets kabhi nahi jaate. Examples ka lead-in, Tamil (target) sentence AUR matlab teeno bole jaate hain, taaki screen ki typing audio se match kare. Purana "sirf target vaakya" chahiye to `services/spoken.py` `example_parts` me sirf sentence wala part rakho.
- History: practice reply ke saath example lines bhi aati hain (audio me wo pehle se hain).
- Level: nayi column `users.needs_level` (sirf naye signup par true). Purane account = beginner. `advanced` level add.
- Points: `user_language_levels.points`. correct +0.5, close +0.2 (difficulty 0.6-1.4x, confidence ke hisaab se), wrong -0.5 x difficulty x confidence. Level sirf upar jata hai, points ghatne par neeche nahi. Settings me level badalne par points us level ke start par set hote hain. Purane users apne level ke start points se shuru.
- `DELETE /api/auth/account`. S3 files hatane ke liye Lambda role me `s3:DeleteObject` hona chahiye.
- Tags: filter adhure tags bhi hatata hai; har roleplay reply par ek Prism yes/no check. Note: dobara wahi filter lagane se aam taur par kuch naya nahi hat-ta.
- Prism: `chosen_language`, `requested_switch`, quiz `_verdict` hataye. Reply ki audio bhasha ab reply ki script se tay hoti hai. Hindi+Marathi jaisi same-script jodi me switch pakda nahi jayega. 105B RESULT na likhe to wo jawab quiz me count nahi hota. Tech Recruiter ka company sawaal ab 105B likhta hai.
- DB columns app start par apne aap add hote hain.
