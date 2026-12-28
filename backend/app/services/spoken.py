"""Practice text: brackets hold pronunciation, which is for reading, not for the voice."""
import re
import unicodedata

# A bracket may hold one inner pair.
_BRACKET = re.compile(r"\s*\((?:[^()]|\([^()]*\))*\)")
_DASH = re.compile(r"\s+[—–-]+\s+")
_LABEL = re.compile(r"^\s*(?:present|past|future|explanation)\s*:\s*", re.IGNORECASE)

# First word of the Unicode names of each language's letters.
_SCRIPTS = {
    "en-IN": "LATIN", "hi-IN": "DEVANAGARI", "bn-IN": "BENGALI", "gu-IN": "GUJARATI",
    "kn-IN": "KANNADA", "ml-IN": "MALAYALAM", "mr-IN": "DEVANAGARI", "od-IN": "ORIYA",
    "pa-IN": "GURMUKHI", "ta-IN": "TAMIL", "te-IN": "TELUGU",
}
# Common words. English terms are mixed into every language, and Hindi and
# Marathi share a script, so for these three the script alone says too little.
_WORDS = {
    "en-IN": set("the a an is are am was you your i we it to of in and what how do does this that for".split()),
    "hi-IN": set("है हैं नहीं मैं आप क्या और का की के को में से हो यह".split()),
    "mr-IN": set("आहे आहेत नाही मी तुम्ही काय आणि चा ची चे ला मध्ये हे तुमचे तुम्हाला".split()),
}


def _letters(text: str) -> list[str]:
    """The script name of every letter in text."""
    return [unicodedata.name(c, "?").split()[0] for c in text if unicodedata.category(c)[0] == "L"]


def without_brackets(text: str) -> str:
    """Text for the voice: no bracket, and no stray half of one."""
    return re.sub(r"[()]", "", _BRACKET.sub("", text or "")).strip()


def without_label(text: str) -> str:
    """Drop a leading "Past:" or "Explanation:"."""
    return _LABEL.sub("", text or "")


def is_pronunciation(said_as: str, meaning: str, native_lang: str) -> bool:
    """Written in the learner's own script, and not just the meaning again.
    One word may be the same in both, such as a loanword."""
    if set(_letters(said_as)) != {_SCRIPTS.get(native_lang)}:
        return False
    said, meant = (re.sub(r"[^\w\s]", "", t or "").split() for t in (said_as, meaning))
    return len(said) == 1 or said != meant


def keep_pronunciations(text: str, native_lang: str, target_lang: str) -> str:
    """Drop every bracket that cannot be a pronunciation: it is not in the
    learner's script, or it does not follow a word of the language learnt."""
    native, target = _SCRIPTS.get(native_lang), _SCRIPTS.get(target_lang)

    def check(match: re.Match) -> str:
        if set(_letters(match.group(0))) != {native}:
            return ""
        before = _letters(match.string[: match.start()][-40:])
        return match.group(0) if before and before[-1] == target else ""

    return _BRACKET.sub(check, text or "")


def _example_parts(line: str, native_lang: str, target_lang: str) -> list[tuple[str, str]]:
    """(text, language) of "lead-in: sentence (pronunciation) — meaning"."""
    # Without its own bracket the sentence ends at the dash.
    ends = [found for found in (_BRACKET.search(line), _DASH.search(line)) if found]
    end = min(ends, key=lambda found: found.start(), default=None)
    head, rest = (line[: end.start()], line[end.end():]) if end else (line, "")
    lead, colon, sentence = head.partition(":")
    if not colon:
        lead, sentence = "", head
    return [
        (lead, native_lang),
        (sentence, target_lang),
        (re.sub(r"^[\s—–-]+(?=\S)", "", rest), native_lang),
    ]


def practice_parts(
    sentence: str, explanation: str, examples: list[str], native_lang: str, target_lang: str
) -> list[tuple[str, str]]:
    """What the voice says for one practice reply, in the order it is on screen."""
    parts = [(sentence, target_lang), (explanation, native_lang)]
    for line in examples:
        parts += _example_parts(line, native_lang, target_lang)
    cleaned = [(without_brackets(text), lang) for text, lang in parts]
    return [(text, lang) for text, lang in cleaned if any(c.isalnum() for c in text)]


def _count(words: list[str], lang: str, other: str) -> int:
    script = _SCRIPTS.get(lang)
    if lang == "en-IN" or script == _SCRIPTS.get(other):
        return sum(word.lower() in _WORDS.get(lang, ()) for word in words)
    return sum(script in _letters(word) for word in words)


def language_of(text: str, current: str | None, native_lang: str, target_lang: str) -> str:
    """The language a roleplay reply is written in. A reply that still has some of
    the current language, next to a correction in the other one, does not switch it."""
    words = re.findall(r"[^\s।.,?!;:\"'()<>\[\]]+", text or "")
    ours, theirs = _count(words, native_lang, target_lang), _count(words, target_lang, native_lang)
    if ours + theirs == 0:
        if "en-IN" in (native_lang, target_lang) and "LATIN" in _letters(text or ""):
            return "en-IN"  # a few English words and nothing else
        return current or target_lang
    if current is None:
        return native_lang if ours > theirs else target_lang
    kept = ours if current == native_lang else theirs
    if kept / (ours + theirs) >= 0.2:
        return current
    return target_lang if current == native_lang else native_lang
