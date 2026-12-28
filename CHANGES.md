# Backend changes (prompt 16)

- Model ab sirf shabd, vaakya aur matlab deta hai. Brackets (native lipi me uchcharan) code jodta hai: Sarvam transliterate, aur fail hone par offline Indic lipi mapping.
- Har native field ki lipi check hoti hai; galat bhasha ho to ek baar translate (seedha, phir English ke raaste). Phir bhi na ho to wo hissa hata diya jata hai.
- History me purani explanation model ko nahi bheji jati (galat bhasha copy hoti thi).
- `pronunciation` hamesha target vaakya se banta hai.
- Koi naya loop nahi: coach call pehle jaisa zyada se zyada 2 attempt.
- Present ka example tabhi aata hai jab wo upar wale vaakya se alag ho (reference image jaisa).
- Frontend me koi badlav nahi. `4dea6cd` wala Prism format_ok wapas nahi joda.
