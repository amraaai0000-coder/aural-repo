"""Brackets hold pronunciation: they are for reading, not for the voice."""
import re

_BRACKET = re.compile(r"\s*\([^()]*\)")
_LATIN_BRACKET = re.compile(r"\s*\([A-Za-z\u00C0-\u024F\u1E00-\u1EFF\s.,?!'\u2019/\-]+\)")


def without_brackets(text: str) -> str:
    return _BRACKET.sub("", text or "").strip()


def sentence_only(example: str) -> str:
    """The target sentence of "sentence (pronunciation) meaning"."""
    return (example or "").split("(")[0].strip()


def drop_latin_brackets(text: str, native_lang: str) -> str:
    """Pronunciation must be in the learner's script."""
    return text if native_lang == "en-IN" else _LATIN_BRACKET.sub("", text or "")
