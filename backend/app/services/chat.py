import asyncio
import json
import re
import time
from pathlib import Path

from app.config import settings
from app.services import http
from app.services.clean import strip_tool_calls
from app.services.learning import LEVEL_GUIDE
from app.services.spoken import bare, script_share, without_brackets

LANG_NAMES = {
    "en-IN": "English", "hi-IN": "Hindi", "bn-IN": "Bengali", "gu-IN": "Gujarati",
    "kn-IN": "Kannada", "ml-IN": "Malayalam", "mr-IN": "Marathi", "od-IN": "Odia",
    "pa-IN": "Punjabi", "ta-IN": "Tamil", "te-IN": "Telugu",
}

_JSON_BLOCK = re.compile(r"\{.*\}", re.DOTALL)
_TAG = re.compile(r"<[^<>]*>|\[[^\[\]]*\]")  # stray emotion or sound tags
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


async def _gnani_chat(messages: list[dict], timeout: float, max_tokens: int) -> str:
    """OpenAI style chat call to Gnani, with thinking turned off."""
    payload = {"model": settings.gnani_model, "messages": messages, "temperature": 0.6,
               "max_tokens": max_tokens, "reasoning_effort": "none"}
    resp = await http.client.post(
        settings.gnani_api_url, json=payload,
        headers={"X-API-Key-ID": settings.gnani_api_key,
                 "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
                               "(KHTML, like Gecko) Chrome/124.0 Safari/537.36",
                 "Accept": "application/json"},
        timeout=timeout,
    )
    resp.raise_for_status()
    return strip_tool_calls(_content(resp.json()) or "")


def _uses_gnani(pair: str) -> bool:
    """The one routing decision. Without Gnani settings every pair stays on Sarvam."""
    configured = settings.gnani_api_key and settings.gnani_api_url and settings.gnani_model
    return bool(configured) and pair in {p.strip() for p in settings.failed_pairs.split(",")}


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
    out["asks_how_to_say"] = str(data.get("asks_how_to_say")).strip().lower() == "true"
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
Greeting: if the learner only greets (hello, hi, namaste or any greeting, in any language), intro is exactly one word: the {native} word for hello. No offer of help, no question, nothing else. Every other field is empty. The language of the greeting never changes this: the answer is always in {native}.
Session start: a request for help, or saying they want to learn {target}, is not a sentence to translate or correct. Follow these steps in order, one step per reply, all in intro and all in {native}. Here the reply may be longer than two sentences.
Step 1: say yes, you can definitely help, and ask if they would like to understand the rules first. Say nothing else.
Step 2: if they say yes, explain what they will do, what you will teach, the format of your replies and what they can ask, then ask them to tell you when they understand. If they say no, go to step 3.
Step 3: when they understand, ask how they want to start: they say a sentence of their own, or you give a sentence and they pronounce it, or they try a {target} sentence directly and you tell them what was right and what was wrong.
Step 4: follow their choice.
A word question: if the learner asks about one word from your last message, explain only that word in {native}, then ask if they want the next sentence or word. Do not give a new sentence.
A {target} word the learner said may reach you written in {native} script or in English letters. Treat it as that {target} word, not as {native} or English: corrected stays in {target} and its own script, the explanation stays in {native}, and the app writes the pronunciation bracket in {native} script.

Correction rules:
- Keep as many of the learner's own words as you can; change only what is wrong.
- Natural spoken and casual forms are correct. Do not call them mistakes.
- You only see speech-to-text, so never comment on pronunciation, spelling or punctuation.
- NEVER ask "did you mean ...?" or ask them to confirm the meaning. If a meaning seems off, fix it yourself.

Reply with strict JSON only, no markdown, no code fences, no emotion or sound tags:
{{"corrected": string, "meaning_native": string, "intro": string, "words": [{{"word": string, "note": string}}], "example": {{"present": {{"sentence": string, "note": string}}, "past": {{...}}, "future": {{...}}}}, "next_phrase_en": string, "scene": string, "difficulty": number, "asks_how_to_say": boolean}}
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
- difficulty: 1 (very easy) to 5 (hard), for the sentence you give in corrected.
- asks_how_to_say: true only when the learner asks how to say something in {target}. false when they ask what something means, ask for an explanation, or anything else."""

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
    "question": "The learner asked something: a question, a meaning, or that they did not understand. Answer in intro in 1 or 2 short lines, giving the meaning if asked. If they did not understand or ask you to explain, do not stop at the meaning: explain the current sentence, its meaning and then what each word or ending does, in up to 4 very short sentences, as simply and briefly as they ask. No grading, no praise, do not repeat the sentence as a new task. If they ask how to say something in {target}, asks_how_to_say is true, corrected is only that sentence in {target}, next_phrase_en is its English meaning, and give meaning_native, words and all three examples for it. Otherwise asks_how_to_say is false, corrected and next_phrase_en are empty, words is [] and the example strings are empty. A how-to-say request needs a new sentence, so rule 6 does not apply. Never give current_target, its words or its examples again. To explain current_target, use only intro and leave corrected empty. If they ask about one word from your last message, explain only that word and end intro by asking if they want the next sentence or word.",
    "chat": "The learner is just talking, not practising. Reply in intro in 1 or 2 short lines. No grading and no new sentence. A greeting alone gets only the one {native} word for hello. A request for help or to learn {target} follows Session start, and may be longer. corrected and next_phrase_en are empty, words is [] and the example strings are empty.",
    "translate": "The learner asks how to say something in {target}. corrected is only that phrase in {target}, without their question. intro is empty. next_phrase_en is the English meaning of corrected. They want a new sentence, so rule 6 does not apply. Never give current_target, its words or its examples again.",
    "next": "The learner asks to start or to go on. Give a new sentence of your own for the same scene, or a first easy sentence. Never translate, repeat or answer the learner's own words. corrected is that sentence in {target}, next_phrase_en is its English form. intro is empty.",
}
NEW_PHRASE_TASKS = {"next", "correct"}
CORRECTION_TASKS = {"close", "wrong", "own", "translate"}
ANSWER_TASKS = {"question", "chat"}  # no grading, no sentence
ASK_TASKS = {"question", "translate"}  # must never repeat the last sentence
FEEDBACK_TASKS = {"correct", "close", "wrong", "own"}  # verdict goes above the sentence


_INDIC = range(0x0900, 0x0D80)  # the blocks of the ten Indian languages


def in_script(text: str, lang: str) -> bool:
    """Mostly in the script of lang, with no letter of another Indian script:
    a share alone lets one wrong word through in a longer sentence."""
    own = lang[:2] != "en"
    return script_share(text, lang) >= 0.8 and not any(
        c.isalpha() and ord(c) in _INDIC and not (own and script_share(c, lang))
        for c in text
    )


def _usable(task: str, data: dict) -> bool:
    if task in ANSWER_TASKS:
        return bool(data.get("intro")) or gives_sentence(task, data)
    if task == "correct" and not data.get("intro"):
        return False
    if not (data.get("words") or data.get("intro")):
        return False
    if task in NEW_PHRASE_TASKS:
        return bool(data.get("next_phrase_en"))
    if task in CORRECTION_TASKS:
        return bool(data.get("corrected") and data.get("meaning_native"))
    return True


def gives_sentence(task: str, data: dict) -> bool:
    """A question reply that holds a sentence to show: only when the learner
    asked how to say something."""
    return bool(task == "question" and data.get("asks_how_to_say") and data.get("corrected"))


PRACTICE_TRIES = 4


def _example_problems(data: dict, target_lang: str) -> list[str]:
    """Why each unusable example would be missing from the reply."""
    seen = {bare(without_brackets(data["corrected"])): "corrected"}
    problems = []
    for tense, item in data["example"].items():
        sentence = without_brackets(item["sentence"])
        if not sentence:
            problems.append(f"the {tense} example is missing")
        elif not in_script(sentence, target_lang):
            problems.append(f"the {tense} example {sentence!r} is not fully in the script of the language being learnt")
        elif bare(sentence) in seen:
            problems.append(f"the {tense} example {sentence!r} is the same as {seen[bare(sentence)]}")
        else:
            seen[bare(sentence)] = f"the {tense} example"
    return problems


def _review(task: str, data: dict, target_lang: str) -> tuple[list[str], tuple]:
    """(what is wrong with a reply, its rank): the sentence counts before the examples."""
    if not _usable(task, data):
        return ["it was not complete JSON with every field the task needs"], ()
    if task in ANSWER_TASKS and not gives_sentence(task, data):
        return [], (True, 3)
    sentence_ok = in_script(without_brackets(data["corrected"]), target_lang)
    problems = _example_problems(data, target_lang)
    rank = (sentence_ok, 3 - len(problems))
    if not sentence_ok:
        problems.insert(0, f"corrected {data['corrected']!r} is not fully in the script of the language being learnt")
    return problems, rank


async def _ask_coach(
    provider: str, messages: list[dict], pair: str, deadline: float | None
) -> dict | None:
    """One coach call, parsed. {} if it failed, None if there is no time left."""
    limit = settings.coach_timeout
    if deadline is not None:
        limit = min(limit, deadline - time.monotonic())
    if limit < 1:
        return None
    call = _gnani_chat if provider == "gnani" else _chat
    print(f"coach provider={provider} pair={pair}")
    try:
        raw = await asyncio.wait_for(
            call(messages, timeout=limit, max_tokens=settings.practice_max_tokens), limit
        )
    except Exception as exc:
        if provider != "gnani":  # Gnani logs hold only the provider and pair
            print(f"coach call failed: {exc!r}")
        return {}
    return _parse_practice_json(raw)

def repeats_sentence(task: str, data: dict, current: str) -> bool:
    """The coach handed back the sentence already on screen. Works for any script."""
    def plain(text: str) -> str:
        return bare(without_brackets(_TAG.sub("", text or "")))

    sentence = plain(data.get("corrected"))
    return task in ASK_TASKS and bool(sentence) and sentence == plain(current)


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
    last_message: str = "",
) -> dict | None:
    """One coach reply. The caller decides whether the sentence repeats or changes.
    Asks again, up to PRACTICE_TRIES times in all, on a failed or malformed reply,
    a sentence in the wrong script or unusable examples, within the deadline. Returns None if no reply was usable."""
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
    if task == "question" and last_message:
        prompt += f"Your last message to the learner: {last_message!r}. "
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
    pair = f"{native_lang}->{target_lang}"
    gnani = _uses_gnani(pair)
    best, best_rank = None, ()
    for attempt in range(1, PRACTICE_TRIES + 1):
        if best and deadline is not None and deadline - time.monotonic() < settings.practice_retry_min:
            break
        if gnani:
            data = await _ask_coach("gnani", messages, pair, deadline)
            if data is None:
                break
            # A failed call or unusable reply moves the rest of this turn to Sarvam.
            gnani = _usable(task, data)
        if not gnani:
            data = await _ask_coach("sarvam", messages, pair, deadline)
            if data is None:
                break
        problems, rank = _review(task, data, target_lang)
        # A plain answer never shows corrected, so an echo there is no reason to ask again.
        repeated = repeats_sentence(task, data, current_target) and (
            task != "question" or gives_sentence(task, data))
        if repeated:
            problems.insert(0, "the reply repeated current_target")
        if not problems:
            return data
        if not repeated and rank > best_rank:  # an old sentence is never kept
            best, best_rank = data, rank
        # The sentence is right and only examples are imperfect: one retry is enough.
        if attempt >= 2 and best and best_rank[0]:
            break
        # No learner text in the log: only what helps to tell why replies are rejected.
        print(f"coach reply rejected: task={task} pair={native_lang}->{target_lang} try={attempt} "
              f"chars={len(json.dumps(data, ensure_ascii=False))} rank={rank}")
        messages[-1] = {"role": "user", "content": (
            f"{prompt} Your last reply was rejected: {'; '.join(problems)}. Fix this and send "
            f"the whole JSON again, with three {target} examples that differ from each other "
            f"and from corrected. {language_rule}")}
    return best


ROLEPLAY_STYLE = (
    "Stay in character. The learner speaks {native} and is practicing {target}. "
    "Reply ONLY in {session}. The learner's last message was in that language; if they "
    "write in another language, reply in that one. "
    "Write every language in its own script. Every choice on an OPTIONS line "
    "is in the same language as your question, never in {target} unless the question is in {target}. Correct mistakes only in {target}: if the learner's last "
    "message was in {target} and has a mistake, start with one line giving the natural "
    "{target} version, then continue the scene. If the message was not in {target}, "
    "do not translate or repeat it; just continue. Keep it short and simple. "
    "Put an emotion or sound tag only at the very start of the reply, never inside a "
    "sentence, and write tags exactly as <happy> or [LAUGH], never as [/happy]."
)


QUIZ_STYLE = (
    "Quiz and interview reply format. Write every quiz or interview question after the marker "
    "QUESTION: with no number (the app numbers it) and no answer choices in its text, then the "
    "OPTIONS line. Every choice on it except Other MUST be in {session}, the same language and script "
    "as the question text, not the language being practiced unless that is {session}. When the learner has just answered a question, start with the marker FEEDBACK: "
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
