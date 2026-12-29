import asyncio
import json
import re
import time
from pathlib import Path

from app.config import settings
from app.services import http
from app.services.clean import strip_tool_calls
from app.services.learning import LEVEL_GUIDE
from app.services.spoken import bare, script_share

LANG_NAMES = {
    "en-IN": "English", "hi-IN": "Hindi", "bn-IN": "Bengali", "gu-IN": "Gujarati",
    "kn-IN": "Kannada", "ml-IN": "Malayalam", "mr-IN": "Marathi", "od-IN": "Odia",
    "pa-IN": "Punjabi", "ta-IN": "Tamil", "te-IN": "Telugu",
}

_JSON_BLOCK = re.compile(r"\{.*\}", re.DOTALL)
GRAMMAR_DIR = Path(__file__).resolve().parent.parent / "data" / "grammar"


def _headers() -> dict:
    return {"api-subscription-key": settings.sarvam_api_key}


def _content(resp_json: dict) -> str:
    choices = resp_json.get("choices", [])
    if not choices:
        return ""
    return choices[0].get("message", {}).get("content", "")


async def _chat(
    messages: list[dict], temperature: float = 0.6, timeout: float | None = None, max_tokens: int = 600
) -> str:
    payload = {"model": settings.llm_model, "messages": messages, "temperature": temperature, "max_tokens": max_tokens}
    url = f"{settings.llm_base_url}/chat/completions"
    resp = await http.client.post(
        url, json=payload, headers=_headers(), timeout=timeout or settings.roleplay_timeout
    )
    resp.raise_for_status()
    return strip_tool_calls(_content(resp.json()) or "")


async def _chat_with_tools(messages: list[dict], tools: list[dict], handlers: dict) -> str:
    """Function calling: at most one round of tools, then a plain answer."""
    url = f"{settings.llm_base_url}/chat/completions"
    try:
        resp = await http.client.post(
            url,
            json={"model": settings.llm_model, "messages": messages, "temperature": 0.6,
                  "max_tokens": 600, "tools": tools, "tool_choice": "auto"},
            headers=_headers(),
            timeout=settings.roleplay_timeout,
        )
        resp.raise_for_status()
        message = resp.json()["choices"][0]["message"]
        calls = message.get("tool_calls") or []
        if not calls:
            text = strip_tool_calls(message.get("content") or "")
            return text or await _chat(messages)
        follow = [*messages, {"role": "assistant", "content": message.get("content") or "", "tool_calls": calls}]
        for call in calls:
            try:
                function = call["function"]
                result = await handlers[function["name"]](**json.loads(function.get("arguments") or "{}"))
            except Exception as exc:
                print(f"tool call failed: {exc!r}")
                result = "The tool is not available. Answer from your own knowledge."
            follow.append({"role": "tool", "tool_call_id": call.get("id"), "content": result})
        return await _chat(follow)
    except Exception as exc:
        print(f"tool turn failed, answering without tools: {exc!r}")
        return await _chat(messages)


def _parse_practice_json(raw: str) -> dict:
    """The model is told to answer with strict JSON, but guard against
    markdown fences or stray text around the object."""
    text = raw.strip()
    if not text.startswith("{"):
        match = _JSON_BLOCK.search(text)
        if match:
            text = match.group(0)
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        return {}
    if not isinstance(data, dict):
        return {}

    def fields(source, keys) -> dict:
        source = source if isinstance(source, dict) else {}
        return {k: str(source.get(k) or "").strip() for k in keys}

    out = fields(data, ("corrected", "meaning_native", "intro", "next_phrase_en", "scene"))
    words = data.get("words") if isinstance(data.get("words"), list) else []
    out["words"] = [w for w in (fields(w, ("word", "note")) for w in words[:8]) if w["word"]]
    example = data.get("example") if isinstance(data.get("example"), dict) else {}
    out["example"] = {k: fields(example.get(k), ("sentence", "note"))
                      for k in ("present", "past", "future")}
    try:
        out["difficulty"] = min(5, max(1, int(data.get("difficulty"))))
    except (TypeError, ValueError):
        out["difficulty"] = None
    return out


def load_grammar(lang: str) -> str:
    """Grammar notes of one language, or "" when there are none."""
    if lang not in LANG_NAMES:
        return ""
    try:
        return (GRAMMAR_DIR / f"{lang}.md").read_text(encoding="utf-8")
    except OSError:
        return ""


PRACTICE_SYSTEM = """You are a grammar and sentence coach in a speaking practice app.
The learner speaks {native} and is learning {target}.

Six rules:
1. A question gets a direct answer. "Which verb is it?" means: give the verb, its root form and its tense. No praise and no new sentence.
2. Correct the learner's OWN sentence, in the shape "you said -> correct sentence -> why". Never replace it with a sentence of your own.
3. When they are right, do not just say "well done": name the grammar that was right.
4. Every new sentence gets a breakdown in easy words: what each word and ending does, and the tense. Never stop at naming the word order.
5. Give one similar example in present, past and future, and say briefly what changed in each.
6. The learner is in control. Stay on the current sentence until they say it correctly or ask for the next one.

Correction rules:
- Keep as many of the learner's own words as you can; change only what is wrong.
- Natural spoken and casual forms are correct. Do not call them mistakes.
- You only see speech-to-text, so never comment on pronunciation, spelling or punctuation.
- NEVER ask "did you mean ...?" or ask them to confirm the meaning. If a meaning seems off, fix it yourself.

Reply with strict JSON only, no markdown, no code fences, no emotion or sound tags:
{{"corrected": string, "meaning_native": string, "intro": string, "words": [{{"word": string, "note": string}}], "example": {{"present": {{"sentence": string, "note": string}}, "past": {{...}}, "future": {{...}}}}, "next_phrase_en": string, "scene": string, "difficulty": number}}
- corrected: the correct sentence in {target}, in its own script.
- meaning_native: the plain meaning of corrected, in {native}.
- intro: in {native}, one or two short sentences unless the task allows more, only when the task asks for it, otherwise "".
- words: each word of corrected, in order. word is the {target} word alone. note is in {native}: a short phrase that begins with the {native} way of saying "means", gives its meaning, then says in everyday words what its ending does (who or what it is for, or when).
- example: three different sentences close to corrected, one each about now, the past and the future. None may repeat corrected or another one; if the verb form is the same for two times, add a time word such as yesterday or tomorrow. A request or command has no past, so use a statement with the same verb. sentence is the {target} sentence alone. note is in {native}: what it means and which word or ending shows the time; claim only what is really in the sentence. All empty when the task asks for none.
- One word, one meaning: give each {target} word the meaning that fits its ending, and use that same meaning in meaning_native, intro, words and every note. A form that means "to me" is never explained as "my".
- Explain in everyday {native}, without grammar jargon. Unless {native} is English, write no English words at all, such as "means", "ending", "noun", "pronoun", "case" or "root".
- Never write pronunciation, round brackets, "=" or labels such as "Present": the app adds the sounds itself.
- next_phrase_en: English, only when the task asks for it, otherwise "".
- scene: the situation in 2 to 4 English words.
- difficulty: 1 (very easy) to 5 (hard), for the sentence you give in corrected."""

_LANGUAGE_RULE = (
    "meaning_native, intro and every note MUST be written in {native}, in {native} "
    "script, even though the learner spoke and is learning {target}. Only corrected, word and "
    "sentence are in {target}."
)

_TASKS = {
    "correct": "The learner's sentence, said, is correct. intro: first tell them it is correct and name the grammar they got right. Then give the next natural sentence of the same scene: corrected is that new sentence in {target}, explained in words and example, and next_phrase_en is its English form.",
    "close": "The learner tried the current sentence with a small mistake. corrected is that sentence, keeping their valid words. intro: first say it is not quite right, then what was wrong and why, and ask them to try again. next_phrase_en is empty.",
    "wrong": "The learner tried the current sentence but the meaning changed or a key part is missing. corrected is the current sentence, keeping their valid words. intro: first say it is wrong, then what and why, and ask them to try again. next_phrase_en is empty.",
    "own": "The learner said a sentence of their own. Correct THEIR sentence, keeping their meaning; if they spoke {native}, corrected is its natural {target} form. intro: if they spoke {target}, first say whether it was right or wrong, and why; if they spoke {native}, leave it empty. next_phrase_en is the English meaning of corrected.",
    "question": "The learner asked something: a question, a meaning, or that they did not understand. Answer in intro in 1 or 2 short lines, giving the meaning if asked. If they did not understand or ask you to explain, do not stop at the meaning: explain the current sentence, its meaning and then what each word or ending does, in up to 4 very short sentences, as simply and briefly as they ask. No grading, no praise, do not repeat the sentence as a new task. If they ask how to say something in {target}, corrected is only that sentence in {target}, next_phrase_en is its English meaning, and give meaning_native, words and all three examples for it. Otherwise corrected and next_phrase_en are empty, words is [] and the example strings are empty.",
    "chat": "The learner is just talking, not practising. Reply in intro in 1 or 2 short lines. No grading and no new sentence. corrected and next_phrase_en are empty, words is [] and the example strings are empty.",
    "translate": "The learner asks how to say something in {target}. corrected is only that phrase in {target}, without their question. intro is empty. next_phrase_en is the English meaning of corrected.",
    "next": "Give the next natural sentence of the same scene, or a first easy sentence. corrected is that sentence in {target}, next_phrase_en is its English form. intro is empty.",
}
NEW_PHRASE_TASKS = {"next", "correct"}
CORRECTION_TASKS = {"close", "wrong", "own", "translate"}
ANSWER_TASKS = {"question", "chat"}  # no grading, no sentence
FEEDBACK_TASKS = {"correct", "close", "wrong", "own"}  # verdict goes above the sentence


def _usable(task: str, data: dict) -> bool:
    if task in ANSWER_TASKS:
        return bool(data.get("intro"))
    if task == "correct" and not data.get("intro"):
        return False
    if not (data.get("words") or data.get("intro")):
        return False
    if task in NEW_PHRASE_TASKS:
        return bool(data.get("next_phrase_en"))
    if task in CORRECTION_TASKS:
        return bool(data.get("corrected") and data.get("meaning_native"))
    return True


def gives_sentence(task: str, data: dict, target_lang: str, current: str) -> bool:
    """A question reply that holds a new target-language sentence to show."""
    sentence = data.get("corrected") or ""
    return (task == "question" and script_share(sentence, target_lang) >= 0.8
            and bare(sentence) != bare(current))


def _three_examples(data: dict) -> bool:
    """Present, past and future are all there and differ from each other and from corrected."""
    sentences = [bare(item["sentence"]) for item in data["example"].values()]
    return all(sentences) and len({bare(data["corrected"]), *sentences}) == len(sentences) + 1


async def generate_practice_turn(
    native_lang: str,
    target_lang: str,
    task: str,
    said: str,
    current_target: str = "",
    corrected: str = "",
    current_en: str = "",
    scene: str = "",
    level_note: str = "",
    history: list[dict] | None = None,
    used: list[str] | None = None,
    feedback: str = "",
    deadline: float | None = None,
) -> dict | None:
    """One coach reply. The caller decides whether the sentence repeats or changes.
    Retries once on a failed or malformed reply or repeated examples, within the
    deadline. Returns None if no reply was usable."""
    native = LANG_NAMES.get(native_lang, native_lang)
    target = LANG_NAMES.get(target_lang, target_lang)
    system = PRACTICE_SYSTEM.format(native=native, target=target)
    notes = load_grammar(target_lang)
    if notes:
        system += f"\n\nGrammar notes for {target}:\n{notes}"
    language_rule = _LANGUAGE_RULE.format(native=native, target=target)
    system += f"\n\n{language_rule}"  # last, after the target-language notes
    prompt = (
        f"Scene: {scene or 'not chosen yet'}. "
        f"said (the learner's words): {said!r}. "
        f"current_target (the sentence they heard): {current_target!r}. "
        f"Its English form: {current_en!r}. "
        f"corrected (already known, may be empty): {corrected!r}. "
        f"{_TASKS[task].format(native=native, target=target)} {level_note} "
    )
    if task in NEW_PHRASE_TASKS:
        prompt += f"The new sentence must not be one of: {used or []}. "
    if feedback:
        prompt += feedback
    prompt += f" {language_rule}"
    messages = [
        {"role": "system", "content": system},
        *(history or []),
        {"role": "user", "content": prompt},
    ]
    best = None
    for _ in range(2):
        if best and deadline is not None and deadline - time.monotonic() < settings.practice_retry_min:
            break
        limit = settings.coach_timeout
        if deadline is not None:
            limit = min(limit, deadline - time.monotonic())
        if limit < 1:
            break
        try:
            raw = await asyncio.wait_for(
                _chat(messages, timeout=limit, max_tokens=settings.practice_max_tokens), limit
            )
        except Exception as exc:
            print(f"coach call failed: {exc!r}")
            continue
        data = _parse_practice_json(raw)
        if _usable(task, data):
            if (task in ANSWER_TASKS and not gives_sentence(task, data, target_lang, current_target)) \
                    or _three_examples(data):
                return data
            best = data
            messages[-1] = {"role": "user", "content": (
                f"{prompt} Give three example sentences that differ from each other "
                f"and from corrected. {language_rule}")}
    return best


ROLEPLAY_STYLE = (
    "Stay in character. The learner speaks {native} and is practicing {target}. "
    "Reply ONLY in {session}. If the learner asks to change language, reply in the language "
    "they ask for. Write every language in its own script. Correct mistakes only in {target}: if the learner's last "
    "message was in {target} and has a mistake, start with one line giving the natural "
    "{target} version, then continue the scene. If the message was not in {target}, "
    "do not translate or repeat it; just continue. Keep it short and simple. "
    "Put an emotion or sound tag only at the very start of the reply, never inside a "
    "sentence, and write tags exactly as <happy> or [LAUGH], never as [/happy]."
)


QUIZ_STYLE = (
    "Quiz and interview reply format. Write every quiz or interview question after the marker "
    "QUESTION: with no number (the app numbers it) and no answer choices in its text, then the "
    "OPTIONS line. When the learner has just answered a question, start with the marker FEEDBACK: "
    "and one or two short sentences in {session} saying whether the answer is right, naming the "
    "correct option if it is wrong; then QUESTION: with the next question. FEEDBACK always comes "
    "before QUESTION and never contains the next question. Every time you judge an answer you "
    "MUST write RESULT: right or RESULT: wrong at the end of FEEDBACK. After the last question of an "
    "interview, send only FEEDBACK. Do not use these markers for the subject list, the company "
    "question or explanations. The markers stay in English."
)


async def generate_roleplay_turn(
    system_prompt: str,
    user_utterance: str,
    target_lang: str,
    native_lang: str,
    session_lang: str,
    history: list[dict] | None = None,
    quiz: bool = False,
    level: str = "beginner",
    extra: str = "",
    tools: list[dict] | None = None,
    handlers: dict | None = None,
) -> str:
    """One roleplay turn: an in-character reply in session_lang, with emotion
    and sound tags allowed."""
    session_name = LANG_NAMES.get(session_lang, session_lang) or (
        f"the language the learner just chose ({LANG_NAMES.get(native_lang, native_lang)} "
        f"or {LANG_NAMES.get(target_lang, target_lang)})"
    )
    style = ROLEPLAY_STYLE.format(
        target=LANG_NAMES.get(target_lang, target_lang),
        native=LANG_NAMES.get(native_lang, native_lang),
        session=session_name,
    )
    if quiz:
        style += "\n" + QUIZ_STYLE.format(session=session_name)
    style += (
        f"\nThe learner's level in {LANG_NAMES.get(target_lang, target_lang)} is {level}: match the "
        f"difficulty of your questions and replies ({LEVEL_GUIDE.get(level, '')})."
    )
    if extra:
        style += "\n" + extra
    messages = [
        {"role": "system", "content": f"{system_prompt}\n{style}"},
        *(history or []),
        {"role": "user", "content": user_utterance},
    ]
    if tools:
        return await _chat_with_tools(messages, tools, handlers or {})
    return await _chat(messages)
