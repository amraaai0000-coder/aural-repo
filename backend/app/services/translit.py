"""How a word of the language being learnt sounds, written in the learner's script.

The coach model is asked for this in round brackets, but it often repeats the word
in its own script instead. This writes the sound itself, rule based, from the same
text, so the bracket is always there and always in the learner's script.
"""
import re

from indic_transliteration import sanscript
from indic_transliteration.sanscript import transliterate

_SCHEMES = {
    "hi-IN": sanscript.DEVANAGARI,
    "mr-IN": sanscript.DEVANAGARI,
    "bn-IN": sanscript.BENGALI,
    "gu-IN": sanscript.GUJARATI,
    "kn-IN": sanscript.KANNADA,
    "ml-IN": sanscript.MALAYALAM,
    "od-IN": sanscript.ORIYA,
    "pa-IN": sanscript.GURMUKHI,
    "ta-IN": sanscript.TAMIL,
    "te-IN": sanscript.TELUGU,
}

# Letters a Hindi reader does not use for these sounds.
_FIX = {"ऩ": "न", "ऱ": "र", "ऴ": "ल", "ळ": "ल", "ॿ": "ब"}
_VIRAMA = "्্્੍್്୍్"


def to_native(text: str, target_lang: str, native_lang: str) -> str:
    """The sound of text, written in the learner's script. Empty when it cannot."""
    src, dst = _SCHEMES.get(target_lang), _SCHEMES.get(native_lang)
    if not (text or "").strip() or not src or not dst or src == dst:
        return ""
    try:
        out = transliterate(text, src, dst)
    except Exception:
        return ""
    for wrong, right in _FIX.items():
        out = out.replace(wrong, right)
    # A word-final virama is not written in everyday spelling.
    out = re.sub(f"[{_VIRAMA}](?=\\s|$)", "", out)
    return out.strip()
