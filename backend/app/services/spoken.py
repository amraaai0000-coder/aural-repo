"""Brackets hold pronunciation: they are for reading, not for the voice."""
import re
import unicodedata

_BRACKET = re.compile(r"\s*\([^()]*\)")
def without_brackets(text: str) -> str:
    return _BRACKET.sub("", text or "").strip()


def bare(text: str) -> str:
    """Letters, digits and vowel marks only, to tell whether two sentences are the same."""
    return "".join(c for c in (text or "").casefold() if c.isalnum() or unicodedata.category(c)[0] == "M")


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
