"""Brackets hold pronunciation: they are for reading, not for the voice."""
import re

_BRACKET = re.compile(r"\s*\([^()]*\)")
def without_brackets(text: str) -> str:
    return _BRACKET.sub("", text or "").strip()


_SCRIPTS = {
    "hi": (0x0900, 0x097F), "mr": (0x0900, 0x097F), "bn": (0x0980, 0x09FF), "pa": (0x0A00, 0x0A7F),
    "gu": (0x0A80, 0x0AFF), "od": (0x0B00, 0x0B7F), "ta": (0x0B80, 0x0BFF), "te": (0x0C00, 0x0C7F),
    "kn": (0x0C80, 0x0CFF), "ml": (0x0D00, 0x0D7F), "en": (0x0041, 0x024F),
}


def script_share(text: str, lang: str) -> float:
    """0..1 of the letters of text that belong to the script of lang."""
    low, high = _SCRIPTS.get(lang[:2], (0, 0x10FFFF))
    letters = [c for c in text or "" if c.isalpha()]
    return sum(low <= ord(c) <= high for c in letters) / len(letters) if letters else 0.0


def keep_native_brackets(text: str, native_lang: str) -> str:
    """Pronunciation must be in the learner's script; other brackets are dropped."""
    def check(match):
        inside = match.group(0)
        wrong = any(c.isalpha() for c in inside) and script_share(inside, native_lang) < 0.8
        return "" if wrong else inside

    return _BRACKET.sub(check, text or "").strip()


def example_parts(example: str, native_lang: str, target_lang: str) -> list[tuple[str, str]]:
    """What the voice says for "lead-in: sentence (pronunciation) meaning", in screen order."""
    head, _, tail = (example or "").partition("(")
    lead, colon, sentence = head.rpartition(":")
    rest = without_brackets("(" + tail) if tail else ""
    parts = [(lead + colon, native_lang), (sentence, target_lang), (rest, native_lang)]
    return [(text.strip(), lang) for text, lang in parts if any(c.isalnum() for c in text)]
