import re

_SENTENCE_ENDS = ".?!\u0964"


def _split_long_sentence(sentence: str, max_chars: int) -> list[str]:
    """Break a sentence longer than max_chars at word boundaries, keeping
    sentence punctuation glued to the word before it."""
    tokens = re.findall(r"\S+|[.?!]", sentence)
    parts: list[str] = []
    current = ""
    for token in tokens:
        candidate = f"{current} {token}".strip() if current else token
        if len(candidate) > max_chars and current:
            parts.append(current)
            current = token
        else:
            current = candidate
    if current:
        parts.append(current)
    # a single token can still be over max_chars; hard split it
    out: list[str] = []
    for part in parts:
        while len(part) > max_chars:
            out.append(part[:max_chars])
            part = part[max_chars:]
        if part:
            out.append(part)
    return out


def split_sentences(text: str, max_chars: int = 490) -> list[str]:
    """Split text into chunks of at most max_chars characters.

    Splits only at sentence boundaries (. ? ! danda). A sentence longer
    than max_chars falls back to word boundaries, and a single word longer
    than max_chars is hard split.
    """
    text = text.strip()
    if not text:
        return []

    sentences: list[str] = []
    current = ""
    for ch in text:
        current += ch
        if ch in _SENTENCE_ENDS:
            sentences.append(current.strip())
            current = ""
    if current.strip():
        sentences.append(current.strip())

    chunks: list[str] = []
    for sentence in sentences:
        if not sentence:
            continue
        if len(sentence) <= max_chars:
            chunks.append(sentence)
        else:
            chunks.extend(_split_long_sentence(sentence, max_chars))
    # A chunk of only punctuation (a lone dot from '...') is refused by TTS.
    return [c for c in chunks if any(ch.isalnum() for ch in c)]
