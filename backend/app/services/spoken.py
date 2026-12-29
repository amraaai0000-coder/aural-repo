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

def lang_of(text: str, threshold: float = 0.5) -> str:
    """The language the text is written in, from its script. "" when it is not clear."""
    letters = [c for c in text or "" if c.isalpha()]
    if not letters:
        return ""
    best, best_share = "", 0.0
    for lang, (low, high) in _SCRIPTS.items():
        share = sum(low <= ord(c) <= high for c in letters) / len(letters)
        if share > best_share:
            best, best_share = lang, share
    return best if best_share >= threshold else ""


_LANG_CODES = {
    "en": "en-IN", "hi": "hi-IN", "bn": "bn-IN", "gu": "gu-IN", "kn": "kn-IN",
    "ml": "ml-IN", "mr": "mr-IN", "od": "od-IN", "pa": "pa-IN", "ta": "ta-IN", "te": "te-IN",
}


def lang_code(text: str) -> str:
    """The app language code of the text's script, or "" when it is not clear."""
    return _LANG_CODES.get(lang_of(text), "")
