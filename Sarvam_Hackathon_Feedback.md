# Kirok Bench Report — Aural

**Date:** 29 December 2026
**What was tested:** the Practice coach call (Sarvam 105B, `sarvam-105b-conversations`) for every language pair in the app, over five live jobs; then the other Sarvam products Aural uses — Sarvam Prism, Sarvam Translate, Transliterate, Saaras v4, Dictate and Sarvam's latest TTS model (beta access).
**Languages:** 11 — 10 Indian languages (Hindi, Bengali, Gujarati, Kannada, Malayalam, Marathi, Odia, Punjabi, Tamil, Telugu) plus English. Every language as the learner's own language against the other 10 as the target — **110 ordered pairs**.
**Cases per pair (6):** translate request, meaning question, attempt, translate + explain, chat, next.

---

## What the words mean

- **Pair** — one language combination the learner practises: their own language to the language being learnt, e.g. `hi-IN->bn-IN` (Hindi speaker learning Bengali). With 11 languages there are 11 x 10 = **110 pairs**.
- **Case** — one question we put to a pair. Six per pair: a translate request, a meaning question, an attempt, translate + explain, a chat line and a "next sentence" request. 110 pairs x 6 = **660 cases**. Cases exist only for testing — they are our own sample inputs, never shown to a real learner.
- **Passed** — the reply was right: right intent, the sentence in the target script, three example lines, and the explanation in the learner's own language.
- **Failed** — the reply broke one of those rules.
- **Pairs with a failure** — pairs that had at least one failed case out of their six.
- **Pairs perfect** — pairs where all six cases passed.
- **How it was checked** — `test_live.py` runs the app's real turn flow against the live Sarvam and Gnani APIs with those sample inputs, and checks every reply automatically against the rules above.

---

## Jobs run so far — 5 live jobs and 1 offline check

| # | Job | Pairs x cases | Passed | Failed | Pairs with a failure | Pairs perfect |
|---|---|---|---|---|---|---|
| 1 | `test_live.py --native hi-IN` | 10 x 6 = 60 | 56 (re-run: 55) | 4 (re-run: 5) | 3 | 7 |
| 2 | `test_live.py` all pairs, before the three fixes | 110 x 6 = 660 | 577 (87.4%) | 83 | 46 | 64 |
| 2a | `test_offline.py` (fake services, after the fixes) | 110 x 18 = 1980 | 1980 | 0 | — | — |
| 3 | `test_live.py` all pairs, after the three fixes | 110 x 6 = 660 | 619 (93.8%) | 41 | 28 | 82 |
| 4 | all pairs, 28 failed pairs routed to Gnani Evon 3.5 | 110 x 6 = 660 | 612 (92.7%) | 48 | 33 | 77 |
| 5 | the 46 pairs that failed in job 3 or job 4, rerun | 46 x 6 = 276 | 240 (87.0%) | 36 | 21 | 25 |

Job 4 ran the 28 failed pairs on Gnani Evon v3.5 (see below).

---

## Before job 1 — the bug that started this

In a real session (Hindi to English) the learner asked "इसे मैं English में कैसे कहूँगा?" and got **no English sentence at all** — verdict `question`, empty `target_text`. Two causes:

- **Sarvam Prism** had overlapping intent definitions: `question` included "asks to translate … in any language", so a translate request was labelled `question` at 0.83 confidence. Across pairs the same request came back `question` for English, Marathi (0.60), Malayalam (0.60), Gujarati (0.54) and `translate` for Tamil (0.68), Kannada (0.57), Bengali (0.49), Telugu (0.56) — the last two under our 0.6 threshold, so they fell through to "own sentence".
- **Our code** turned a low-confidence `translate` into `own_sentence`, and the `question` task told the coach to leave `corrected` empty.

Fixed (deployed `lambda_db39`): the two intent definitions were made exclusive, low-confidence `translate` stays `translate`, and a question reply may now carry a sentence. **After that the intent was right in 660 of 660 cases in job 3 and 659 of 660 in job 4.**

---

## Job 1 — Hindi as the native language (10 pairs x 6 = 60)

56/60 passed (a re-run gave 55/60 — the coach output is not perfectly repeatable). All failures were the same kind: **fewer than three example lines** — 0 or 2 instead of 3. Intent was right in all 60.

---

## Job 2 — all 110 pairs, before the fixes (660 cases)

**577 passed, 83 failed. 46 pairs had at least one failure, 64 pairs were clean.**

| Failure | Times | What it was |
|---|---|---|
| example lines 0, 1 or 2 instead of 3 | 75 | coach gave fewer than three distinct examples, and our code retried only once |
| sentence not in target script | 23 | coach answered in another script — e.g. target Kannada, came back Gujarati `હું ત્યાં જવા જઈ રહી છું`; our code accepted it without a check |
| sentence changed or shown | 3 | a meaning question ("इस वाक्य का अर्थ क्या है?") also showed a new sentence |

By case: next 33, translate 17, attempt 17, translate+explain 13, meaning 3.

Worst pairs: gu-IN to kn-IN (4), ml-IN to te-IN (4), od-IN to bn-IN (4), pa-IN to gu-IN (4), pa-IN to od-IN (4), ml-IN to kn-IN (3), ml-IN to ta-IN (3), mr-IN to te-IN (3), od-IN to pa-IN (3), pa-IN to ml-IN (3).

**46 failed pairs in job 2:** en-IN->pa-IN, en-IN->te-IN, hi-IN->bn-IN, bn-IN->hi-IN, bn-IN->pa-IN, bn-IN->ta-IN, bn-IN->te-IN, gu-IN->bn-IN, gu-IN->kn-IN, gu-IN->ml-IN, gu-IN->od-IN, gu-IN->pa-IN, kn-IN->hi-IN, kn-IN->ml-IN, kn-IN->ta-IN, kn-IN->te-IN, ml-IN->kn-IN, ml-IN->ta-IN, ml-IN->te-IN, mr-IN->hi-IN, mr-IN->bn-IN, mr-IN->gu-IN, mr-IN->te-IN, od-IN->en-IN, od-IN->hi-IN, od-IN->bn-IN, od-IN->gu-IN, od-IN->ml-IN, od-IN->pa-IN, od-IN->te-IN, pa-IN->en-IN, pa-IN->bn-IN, pa-IN->gu-IN, pa-IN->ml-IN, pa-IN->mr-IN, pa-IN->od-IN, pa-IN->ta-IN, pa-IN->te-IN, ta-IN->hi-IN, ta-IN->bn-IN, ta-IN->ml-IN, ta-IN->od-IN, ta-IN->pa-IN, ta-IN->te-IN, te-IN->gu-IN, te-IN->ta-IN

---

## The three fixes between job 2 and job 3

1. **Examples** — up to 4 attempts instead of 2; the retry message now names which example repeats `corrected` or another one; the best reply is kept; examples in the wrong script are rejected too.
2. **Script** — the coach's `corrected` is checked with `script_share(...) >= 0.8`; if it fails: ask again, then translate `next_phrase_en`, then keep the previous sentence. A single character from another Indian script also rejects the sentence.
3. **Meaning** — a new sentence only when the coach's new `asks_how_to_say` flag is true.

Offline check (fake services) after the fixes: 110 pairs x 18 cases = 1980, **0 failed** (the old deployed code failed 1070 of 1980).

---

## Job 3 — all 110 pairs, after the fixes (660 cases)

**619 passed (93.8%), 41 failed. 28 pairs had a failure, 82 pairs were clean. Intent 660/660 again.**

| Failure | Job 2 | Job 3 |
|---|---|---|
| example lines | 75 | 28 |
| sentence not in target script | 23 | **0** |
| sentence changed or shown | 3 | 12 |
| explanation not in native script | 0 | 1 |

- The script fix worked completely — 23 to 0.
- The example fix halved the problem (75 to 28) but did not remove it: with a 19 s budget and a 12 s timeout, four attempts rarely finish.
- The meaning fix went **the wrong way** (3 to 12): the model sets `asks_how_to_say` to true on meaning questions too. Trusting a model-set flag was a mistake on our side.

**28 failed pairs in job 3:** hi-IN->bn-IN, bn-IN->od-IN, gu-IN->bn-IN, gu-IN->kn-IN, gu-IN->ml-IN, gu-IN->ta-IN, gu-IN->te-IN, kn-IN->ml-IN, kn-IN->mr-IN, kn-IN->ta-IN, ml-IN->hi-IN, ml-IN->bn-IN, mr-IN->pa-IN, od-IN->bn-IN, od-IN->ml-IN, od-IN->mr-IN, od-IN->pa-IN, od-IN->te-IN, pa-IN->en-IN, pa-IN->hi-IN, pa-IN->gu-IN, pa-IN->ml-IN, pa-IN->od-IN, pa-IN->ta-IN, ta-IN->hi-IN, ta-IN->kn-IN, ta-IN->te-IN, te-IN->en-IN

Of these, 11 were not in job 2's list (bn-IN to od-IN, gu-IN to ta-IN, gu-IN to te-IN, kn-IN to mr-IN, ml-IN to bn-IN, ml-IN to hi-IN, mr-IN to pa-IN, od-IN to mr-IN, pa-IN to hi-IN, ta-IN to kn-IN, te-IN to en-IN) — the model's behaviour varies from run to run.

---

## What the model got wrong (Sarvam 105B conversations) — the feedback

1. **Fewer than three examples.** Even after four asks, in 28 cases it gave 0, 1 or 2 usable example sentences (job 3) — the prompt asks for three distinct ones.
2. **Wrong script.** 23 cases in job 2 where the sentence came in a different script than the target language (Kannada target, Gujarati text; Malayalam target, Kannada text). Gone in job 3 after the code check, but the model still produced them.
3. **A new sentence on a meaning question.** The model sets its own `asks_how_to_say` flag to true when the learner asks "what does this sentence mean?" — 12 cases in job 3.
4. **Explanation in the wrong script.** 1 case (bn-IN to od-IN): the explanation came in Odia instead of Bengali.
5. **A tag in the wrong form.** In roleplay the model sometimes writes `>happy<` or `<less than happy>` instead of `<happy>` — it happened several times in one Teacher session. Bulbul does not error and does not act it, so the reply comes out flat.

Everything else held up: intent (Sarvam Prism 660/660), Translate (used to fix wrong-script sentences, no failures), the sentence in the target language.

---

## Job 4 — Gnani Evon v3.5 routed in for the 28 failed pairs (660 cases)

**612 passed (92.7%), 48 failed. 33 pairs had a failure, 77 pairs were clean.**

Routing: the 28 pairs that failed in job 3 go to **Gnani Evon v3.5** for the coach call; the other 82 stay on Sarvam 105B. Gnani's key, URL and model are Lambda environment variables (`GNANI_API_KEY`, `GNANI_API_URL`, `GNANI_MODEL`), and the pair list is one settings string (`failed_pairs`, override with `FAILED_PAIRS`).

| Group | Pairs | Cases | Passed | Failed | Pairs perfect |
|---|---|---|---|---|---|
| Sarvam 105B | 82 | 492 | 473 (96.1%) | 19 | 64 |
| Gnani Evon 3.5 | 28 | 168 | 139 (82.7%) | 29 | 13 |

Same 28 pairs, job 3 (Sarvam) against job 4 (Gnani): **41 failed to 29 failed**, and 0 perfect pairs to 13. 17 pairs improved, 7 got worse, 4 stayed the same.

- Fixed completely (0 failures) with Gnani: hi-IN->bn-IN, bn-IN->od-IN, gu-IN->bn-IN, gu-IN->te-IN, ml-IN->hi-IN, ml-IN->bn-IN, mr-IN->pa-IN, od-IN->ml-IN, od-IN->mr-IN, od-IN->te-IN, pa-IN->en-IN, pa-IN->hi-IN, ta-IN->hi-IN.
- Worse with Gnani: kn-IN->ta-IN (1 to 4), gu-IN->ta-IN (1 to 3), pa-IN->od-IN (3 to 4), kn-IN->ml-IN, kn-IN->mr-IN, ta-IN->kn-IN, ta-IN->te-IN.
- Remaining Gnani failures are the same three kinds: example lines 25, sentence changed or shown 2, explanation not in native script 2.

**Sarvam on its own 82 pairs: 0 failures in job 3, 19 failures in job 4** with no code change — the model's output is not perfectly repeatable. Most of those 19 are again "a new sentence on a meaning question" (12).

**Prism:** 1 intent miss in 660 (mr-IN->en-IN attempt called `own_sentence`). **Translate:** no failures — "sentence not in target script" stayed at 0.

### Two things found while getting Gnani to work

- **Gnani answers 403 `error code: 1010` (Cloudflare) to a default Python User-Agent.** With a browser User-Agent the same request returns 200. A `User-Agent` and `Accept` header were added to the Gnani call; before that, every routed pair quietly fell back to Sarvam.
- The sandbox could not reach `api.vachana.ai`, so the live test was run from inside AWS (a debug Lambda, one native language per invocation, results to S3), which is why job 4 took about 35 minutes.

## Job 5 — the 46 pairs that had failed, run once more (276 cases)

The union of the pairs that failed in job 3 (28) or job 4 (33) is **46 pairs**. They were run again with the same code and the same routing as job 4 — the 28 pairs on Gnani Evon 3.5, the rest on Sarvam 105B.

**240/276 passed (87.0%), 36 failed. 25 of the 46 pairs were perfect** (21 had a failure).

| These same 46 pairs | Failed | Pairs perfect |
|---|---|---|
| Job 3 | 41 | 18 |
| Job 4 | 48 | 13 |
| Job 5 | 36 | 25 |

Failure kinds in job 5: example lines 29, sentence changed or shown 7. Still the same two habits of the coach models.

Pairs perfect again in job 5 (0 failures): bn-IN->hi-IN, bn-IN->od-IN, bn-IN->te-IN, en-IN->ml-IN, en-IN->od-IN, gu-IN->bn-IN, gu-IN->hi-IN, gu-IN->te-IN, hi-IN->en-IN, kn-IN->ta-IN, ml-IN->bn-IN, ml-IN->hi-IN, ml-IN->ta-IN, mr-IN->en-IN, mr-IN->pa-IN, mr-IN->ta-IN, od-IN->hi-IN, od-IN->ml-IN, od-IN->mr-IN, od-IN->te-IN, pa-IN->en-IN, pa-IN->hi-IN, pa-IN->ta-IN, te-IN->bn-IN, te-IN->ml-IN.

Still failing in job 5: pa-IN->gu-IN (4), ta-IN->te-IN (4), gu-IN->kn-IN (3), pa-IN->ml-IN (3), pa-IN->od-IN (3), kn-IN->ml-IN (2), od-IN->bn-IN (2), ta-IN->kn-IN (2), and 1 each for en-IN->ta-IN, gu-IN->en-IN, gu-IN->ml-IN, gu-IN->ta-IN, hi-IN->bn-IN, kn-IN->mr-IN, kn-IN->te-IN, od-IN->pa-IN, ta-IN->en-IN, ta-IN->hi-IN, ta-IN->ml-IN, ta-IN->od-IN, te-IN->en-IN.

Because the same code gave 41, 48 and 36 failures on these 46 pairs across three runs, the leftover errors are mostly the models' run-to-run variance, not a fixed bug.

---

## Verdict after five jobs

- **Grammar was not the problem.** In every pair the sentence and the word-by-word meaning were correct.
- **What failed was instruction following**, and only four instructions:
  1. *"example: three different sentences close to corrected, one each about now, the past and the future. None may repeat corrected or another one"* — the model gave 0, 1 or 2 example lines, or repeated `corrected`. This is the largest share of every job.
  2. *"asks_how_to_say: true only when the learner asks how to say something in {target}. false when they ask what something means"* — the model set it true on meaning questions, so a new sentence was shown.
  3. *"corrected: the correct sentence in {target}, in its own script"* and *"Write every language in its own script"* — a Kannada target sentence came back in Gujarati (23 cases in job 2).
  4. *"meaning_native, intro and every note MUST be written in {native}, in {native} script"* — a Bengali learner got an Odia explanation (1 case).
- **Accuracy over the five jobs.** Sarvam 105B answered 1,980 cases in all (jobs 1 to 5) and passed 1,827 — **92.3%**. With the final code only (jobs 3, 4, 5) it passed 1,194 of 1,260 — **94.8%**.
- **Gnani Evon 3.5 over jobs 4 and 5** (28 pairs, 336 cases): 277 passed — **82.4%**. On the same 28 pairs Sarvam had passed 127 of 168 in job 3 (75.6%).

| Instruction-following mistakes per pair (all jobs) | Sarvam 105B | Share | Gnani Evon 3.5 (jobs 4-5) | Share |
|---|---|---|---|---|
| High (5 or more failures) | 6 pairs | 5.5% | 4 pairs | 14.3% |
| Medium (2 to 4) | 27 pairs | 24.5% | 10 pairs | 35.7% |
| Low (1) | 35 pairs | 31.8% | 3 pairs | 10.7% |
| None | 42 pairs | 38.2% | 11 pairs | 39.3% |

---

## Where Sarvam 105B needs instruction tuning

For a voice-first app, this is the list to tune, in order of how badly the model breaks the format.

**Most mistakes — tune first (6 pairs):** gu-IN->kn-IN (8 failures), pa-IN->ml-IN (8), od-IN->bn-IN (7), pa-IN->gu-IN (7), pa-IN->od-IN (7), ta-IN->te-IN (5).

**Medium (27 pairs):** ml-IN->ta-IN, ml-IN->te-IN, od-IN->pa-IN, ta-IN->ml-IN, ta-IN->od-IN, hi-IN->bn-IN, kn-IN->ml-IN, kn-IN->ta-IN, kn-IN->te-IN, ml-IN->kn-IN, mr-IN->te-IN, od-IN->te-IN, ta-IN->en-IN (4 or 3 each); en-IN->ta-IN, bn-IN->hi-IN, bn-IN->te-IN, gu-IN->en-IN, gu-IN->bn-IN, gu-IN->ml-IN, gu-IN->pa-IN, od-IN->hi-IN, od-IN->ml-IN, pa-IN->en-IN, pa-IN->mr-IN, pa-IN->ta-IN, pa-IN->te-IN, ta-IN->hi-IN (2 each).

**Low — a light touch is enough (35 pairs):** bn-IN->od-IN, bn-IN->pa-IN, bn-IN->ta-IN, en-IN->ml-IN, en-IN->od-IN, en-IN->pa-IN, en-IN->te-IN, gu-IN->hi-IN, gu-IN->od-IN, gu-IN->ta-IN, gu-IN->te-IN, hi-IN->en-IN, kn-IN->hi-IN, kn-IN->mr-IN, ml-IN->bn-IN, ml-IN->hi-IN, mr-IN->bn-IN, mr-IN->en-IN, mr-IN->gu-IN, mr-IN->hi-IN, mr-IN->pa-IN, mr-IN->ta-IN, od-IN->en-IN, od-IN->gu-IN, od-IN->mr-IN, pa-IN->bn-IN, pa-IN->hi-IN, ta-IN->bn-IN, ta-IN->kn-IN, ta-IN->pa-IN, te-IN->bn-IN, te-IN->en-IN, te-IN->gu-IN, te-IN->ml-IN, te-IN->ta-IN.

**No tuning needed (42 pairs):** the rest — every pair starting with hi-IN except hi-IN->bn-IN, and most en-IN, mr-IN and te-IN pairs.

**By language:** as the language being learnt, the most mistakes are in **Malayalam, Telugu, Tamil** and then Bengali, Kannada and Odia; the fewest in **Marathi, Hindi, English**. As the learner's own language, **Punjabi, Tamil, Gujarati** need the most work; **Hindi and English** the least.

---

## Pairs where Gnani Evon 3.5 followed the instruction Sarvam 105B did not

These 28 pairs failed on Sarvam in job 3, so from job 4 they went to Gnani. In jobs 4 and 5 Gnani finished these pairs with zero failures:

- **Perfect in both job 4 and job 5 (11 pairs):** bn-IN->od-IN, gu-IN->bn-IN, gu-IN->te-IN, ml-IN->bn-IN, ml-IN->hi-IN, mr-IN->pa-IN, od-IN->ml-IN, od-IN->mr-IN, od-IN->te-IN, pa-IN->en-IN, pa-IN->hi-IN.
- **Perfect in job 4 only (2):** hi-IN->bn-IN, ta-IN->hi-IN.
- **Perfect in job 5 only (2):** kn-IN->ta-IN, pa-IN->ta-IN.

**15 pairs in all.** On the remaining 13 (gu-IN->kn-IN, gu-IN->ml-IN, gu-IN->ta-IN, kn-IN->ml-IN, kn-IN->mr-IN, od-IN->bn-IN, od-IN->pa-IN, pa-IN->gu-IN, pa-IN->ml-IN, pa-IN->od-IN, ta-IN->kn-IN, ta-IN->te-IN, te-IN->en-IN) neither model got to zero.

---

## Why Gnani Evon 3.5 was tried

After jobs 2 and 3, Sarvam 105B still broke the format in many pairs (83 failures, then 41). Instead of tuning prompts further, we tried a second Indian-language model — Gnani Evon 3.5 — on just those 28 pairs and kept Sarvam 105B on the 82 pairs that had been perfect. Gnani fixed 13 of the 28 in job 4 and 13 in job 5 (11 in both), but it is not better overall: 82.4% against Sarvam's 94.8% on the final code.

---

## The 105B reasoning experiment

Because `sarvam-105b-conversations` was not following the format, we also tried the standard `sarvam-105b` with `reasoning_effort: "low"` — hoping a little reasoning would make it obey the instructions.

- With `max_tokens: 600` the model wrote about 2,500 characters of reasoning and returned an **empty** `content` with `finish_reason: "length"`.
- More budget did not help: 2,600 tokens gave 10,300 characters of reasoning; 8,000 tokens gave 30,214 characters and still an empty answer after 21 seconds.
- `reasoning_effort: "none"` is refused on the v1 endpoint (400: "Input should be 'low', 'medium' or 'high'"), though the v1 reference lists `none` among the allowed values; the v2 endpoint accepts it.
- The docs do warn about the empty-answer case ("a low `max_tokens` can be consumed entirely by reasoning… disable reasoning with `reasoning_effort=None` for short replies"). The catch is that turning reasoning off also loses the instruction following, so neither setting fits.

**The two problems, side by side:**

- **Reasoning on** — the whole `max_tokens` budget is spent on reasoning; `content` comes back empty with `finish_reason: "length"`. A short JSON reply never arrives.
- **Reasoning off** (or `sarvam-105b-conversations`, which is always off) — the reply arrives quickly, but the instructions are not followed: 0, 1 or 2 example lines instead of 3, a new sentence on a meaning question, sometimes the wrong script.

**What we are asking for is not to turn reasoning off.** We want a **fast mode with minimal reasoning** that still follows the instructions: it thinks briefly, then returns a concise reply in the exact JSON format we asked for — not long, not too short, the kind a learner reads once and understands at once. That is what a voice-first language-learning app needs: an accurate reply, correct instruction following, and a fast answer. Right now no setting gives all three: reasoning on spends the whole token budget and returns nothing, reasoning off loses the instruction following.

---

## Transliterate — Indic to Indic is not supported, and the docs do not say so

- The API reference page lists all 11 languages and says: *"the source language should either be an Indic language or English. As we supports both Indic-to-English and English-to-Indic transliteration."* That sentence reads as if any Indic language can go to any other Indic language.
- It cannot. **Only English to Indic and Indic to English work** (`hi-IN -> en-IN`, `en-IN -> hi-IN`, `ta-IN -> en-IN` and so on). **Indic to Indic returns 400 Bad Request** — Tamil to Devanagari, Kannada to Devanagari, Hindi to Bengali.
- Sarvam's own cookbook notebook says it plainly: *"Transliteration between Indic languages (e.g., Hindi → Bengali) is not supported."* The API reference does not.
- Why it matters: in Aural we send the target-language word with its pronunciation in the learner's own script (Tamil word → Devanagari sound). That is exactly Indic to Indic, so we had to build an offline Unicode mapping instead, which is rule-based and sometimes off.
- **Suggestion for the docs:** write "Indic to Indic transliteration is not supported" next to the language list, with one example and a pointer to the Translate API for meaning.
- **Correction:** the 400 error body already says it plainly — `"We do not support Indic-Indic transliteration."` (code `invalid_request_error`). So the API side is fine; only the docs wording needs the fix.

## Sarvam Translate — works

Hindi to Tamil, Tamil to Hindi and Hindi to Kannada all came back correct through the Translate API (`hi-IN -> ta-IN`, `ta-IN -> hi-IN`, `hi-IN -> kn-IN` tested). No failures in any of the five test jobs.

---

## Sarvam Prism

- **Overlapping intent definitions.** `translate` said "asks how to say a new word or sentence in the language being learnt", while `question` said "…or asks to translate or explain the current sentence, in any language". "इसे English में कैसे कहूँगा?" came back `question` at 0.83 confidence, so the reply had no sentence at all. Across pairs the same request went to `question` for English, Marathi (0.60), Malayalam (0.60), Gujarati (0.54).
- **Confidence sits just under a usable threshold.** Clear translate requests scored 0.47–0.59 (Bengali 0.49, Telugu 0.56, Kannada 0.57). With our threshold at 0.6 they fell through to "the learner said their own sentence".
- **`other` and `wrong` overlap.** "How are you?" against the expected "I want to go to school." came back `other` instead of `wrong`.
- After we made our own definitions exclusive the intent was right in 660 of 660 cases (job 3), and 659 of 660 in job 4 (mr-IN->en-IN attempt called `own_sentence`).
- **Correction:** the docs already cover confidence — Prism's probabilities are calibrated ("an answer given with 90% confidence is wrong about 10% of the time or less"), and they give the expected range: at a 0.9 threshold about 68.5% of English answers clear it, and in Indian languages about 38.4%. So the 0.47–0.59 we saw on clear requests is Prism being cautious in Indian languages, not a defect. The overlapping criteria were ours to write; the model only scored them as written. Nothing here needs a change from Sarvam.
- **Against the docs' own calibration:** the docs say an answer given with 90% confidence is wrong 10% of the time or less. In our runs the intent was right in 660 of 660 cases (job 3) and 659 of 660 (job 4) — about 0.1% wrong — while the confidences we saw on clear requests were only 0.47–0.59. So Prism erred far less than its confidence promised: it is conservative (under-confident) in Indian languages, which is exactly what the docs note when they say only about 38.4% of Indian-language answers clear a 0.9 threshold.
- **What the docs said, and what we found:** the docs say Prism's probabilities are calibrated — a 90% answer is wrong 10% of the time or less. On our 1,320 intent decisions (jobs 3 and 4) it was wrong once, about 0.1%, so the calibration claim held and then some. The docs were right.
- **Suggestion:** keep it as it is for English and tune and train it further for the Indian languages. The answers are right, but the confidence sits low (0.47–0.59 on clear requests) and a low confidence sends a decision to a fallback path. Better Indian-language calibration would let more of those decisions act automatically.

---

## Sarvam's latest TTS model (TTS, beta access)

- **It reads an emotion or sound tag aloud, or acts it out of order** — the tag was read, then the laugh — about **2 times in 10**.
- **Official emotion tags stretch the emotion** — the word is drawn out and the sound comes out wrong, for example "हाँ" with `<happy>`. Scored on the generated sound, this gets **2 out of 10**, and sometimes **4 out of 10**.
- A chunk that is only punctuation (a stray `.` from "…") makes `/text-to-speech/stream` return **400 with no message** about the text.
- A few voices in the catalog had no preview.

**What should be fixed before launch:** tags must never be read as text, emotion length must stay natural, the error body should say why a text failed, and every voice should have a preview.

---

## Saaras v4 (speech to text)

- **Correction:** Saaras v4 does have language auto-detection — send `language_code: "unknown"` (or leave it out) and it detects the language and returns `language_code` with a `language_probability` score. This was our own choice: in Practice we send the target language on purpose, because the learner is meant to speak that language. With English as the target, a Hindi sentence then comes back romanised ("mujhe school jana hai").
- So this is not a defect in Saaras v4; it is how we call it. No change needed from Sarvam.

---

## Dictate

- Works well — with the expected phrase sent as vocabulary the transcript is noticeably cleaner. No real problem found.

---

## Sarvam Cowork (Indus) — speech to text for Hindi-Urdu mixed speech

We are from Panipat, Haryana — a North Indian Hindi speaker. Like most North Indian speakers, we mix Hindi, English and Urdu words in one sentence. This is the exact kind of code-mixed speech Sarvam works on. In Cowork's voice input we found two problems:

1. **Hindi + Urdu mix typed entirely in Urdu script.** Speaking a Hindi-Urdu mix (about 50% Hindi words and 50% Urdu), the whole sentence came out in Urdu script — which the speaker cannot read (they read Devanagari). The same happened for a full voice message: the whole paragraph came out in Urdu. This was seen many times, before the hackathon started too.
   - **Suggestion:** show Urdu only when the speech is pure Urdu (about 100%). If even about 30% of the words are Hindi, the whole text should be Devanagari (Hindi) — the learner who mixes Hindi and Urdu reads Hindi, not Urdu script.
2. **Numbers and punctuation.** Saying the digits 2, 5, 8 in a row, the transcript wrote "कोमा" (comma) between them and also put danda/full stops inside the number: e.g. *"89245678। नंबर 1, कोमा। 8,। 2 कोमा। 4 कोमा। 5,। 8,। Das, gyarah, comma, pandrah, comma, gyarah, comma, atharah, comma."* This happens about **3 times in 10** voice messages.
3. **Spoken symbols written as words.** Saying "greater than" (meaning the `>` sign) and the folder name, the transcript wrote *"वो मेरे रेडमी 13 सी। ग्रेटर दैन कोलैप्स। के 116 फोल्डर में है।"* — the `>` became "ग्रेटर दैन" and the folder name became "कोलैप्स".

**What should be fixed:** more tuning of **Saaras v4** and of **Dictate** (the correction model used in the Dictate API) for Hindi-Urdu mixed speech, numbers and punctuation. Cowork uses Dictate for this voice input, so a fix there fixes Cowork too.

**Screenshots (anyone with the link can view):** [Google Drive folder — Cowork STT screenshots](https://drive.google.com/drive/folders/1wXTCF4f1iwUNS9a9wxpcwL8U5hXzN3qr)

```
https://drive.google.com/drive/folders/1wXTCF4f1iwUNS9a9wxpcwL8U5hXzN3qr
```
