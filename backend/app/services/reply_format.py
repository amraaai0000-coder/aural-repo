"""Builds the practice reply in one fixed format. The model only supplies words,
sentences and meanings; brackets (the sound of each target word, in the learner's
script) and the language check are done here, so they never depend on the model.
No step repeats: one transliteration per text and one translation per wrong field."""
import asyncio
import re
import time
import unicodedata

from app.config import settings
from app.services import http
from app.services import phrases
from app.services import translate as translate_service
from app.services.spoken import bare, script_share, without_brackets

# Indic Unicode blocks share one layout, so a letter maps across them by offset.
_BLOCKS = {"hi": 0x0900, "mr": 0x0900, "bn": 0x0980, "pa": 0x0A00, "gu": 0x0A80, "od": 0x0B00,
           "ta": 0x0B80, "te": 0x0C00, "kn": 0x0C80, "ml": 0x0D00}
_DANDA_LANGS = ("hi", "bn", "od", "pa")
_CHILLU = {0x0D7A: 0x23, 0x0D7B: 0x28, 0x0D7C: 0x30, 0x0D7D: 0x32, 0x0D7E: 0x33}
_TENSES = ("present", "past", "future")


def _same_script(a: str, b: str) -> bool:
    return _BLOCKS.get(a[:2], a[:2]) == _BLOCKS.get(b[:2], b[:2])


def _offline_sound(text: str, source: str, native: str) -> str:
    """Letter-for-letter conversion between Indic scripts; "" for other pairs."""
    src, dst = _BLOCKS.get(source[:2]), _BLOCKS.get(native[:2])
    if src is None or dst is None:
        return ""
    out = []
    for i, char in enumerate(text):
        code = ord(char)
        if code in (0x200C, 0x200D):
            continue
        if code in (0x0964, 0x0965) or not src <= code < src + 0x80:
            out.append(char)
            continue
        offset, chillu = code - src, _CHILLU.get(code)
        if chillu:
            offset = chillu
        if src == 0x0B80 and offset in (0x15, 0x1F, 0x24, 0x2A) and i:
            # Tamil: a single stop after a vowel or nasal is voiced.
            before = text[i - 1]
            after = text[i + 1] if i + 1 < len(text) else ""
            nasal = before == "\u0bcd" and i > 1 and text[i - 2] in "ஙஞணநனம"
            vowel = before.isalpha() or ("\u0bbe" <= before <= "\u0bcc")
            if (nasal or vowel) and after != "\u0bcd":
                offset += {0x15: 2, 0x1F: 2, 0x24: 2, 0x2A: 2}[offset]
        if dst != 0x0B80 and offset in (0x29, 0x31, 0x34):
            offset = {0x29: 0x28, 0x31: 0x30, 0x34: 0x33}[offset]
        if dst < 0x0B80:  # northern scripts have no short e and o
            offset = {0x0E: 0x0F, 0x12: 0x13, 0x46: 0x47, 0x4A: 0x4B}.get(offset, offset)
        if dst == 0x0B80:  # Tamil has one letter for each group of stops
            for first, last, base in ((0x16, 0x18, 0x15), (0x1B, 0x1B, 0x1A), (0x1D, 0x1D, 0x1C),
                                      (0x20, 0x22, 0x1F), (0x25, 0x27, 0x24), (0x2B, 0x2D, 0x2A)):
                if first <= offset <= last:
                    offset = base
        if offset == 0x33 and native[:2] in ("hi", "bn"):
            offset = 0x32
        if dst == 0x0B80 and offset in (0x01, 0x02):
            out.append("ன\u0bcd")
            continue
        if dst == 0x0980 and offset == 0x35:
            offset = 0x2C
        mapped = chr(dst + offset)
        if unicodedata.name(mapped, ""):
            out.append(mapped)
        if chillu:
            out.append(chr(dst + 0x4D))
    result = "".join(out)
    if src >= 0x0B80 and dst < 0x0B80:  # no virama at the end of a word
        result = re.sub(f"{chr(dst + 0x4D)}(?=\\s|$)", "", result)
    return result


def _whole(sound_text: str, native: str) -> str:
    """An ending such as -ேன் starts with a vowel sign: show the full vowel."""
    low = _BLOCKS.get(native[:2])
    if low and sound_text and 0x3E <= ord(sound_text[0]) - low <= 0x4C:
        vowel = chr(ord(sound_text[0]) - 0x38)
        if unicodedata.name(vowel, ""):
            return vowel + sound_text[1:]
    return sound_text


async def sound(text: str, source: str, native: str, deadline: float) -> str:
    """How text (in the script of source) sounds, written in the script of native."""
    text = text.strip(" -.,!?।:;\"'")
    if not text or _same_script(source, native):
        return text
    try:
        limit = max(1.0, min(3.0, deadline - time.monotonic()))
        resp = await asyncio.wait_for(http.client.post(
            settings.transliterate_url,
            json={"input": text[:1000], "source_language_code": source,
                  "target_language_code": native},
            headers={"api-subscription-key": settings.sarvam_api_key},
        ), limit)
        resp.raise_for_status()
        result = without_brackets(resp.json().get("transliterated_text", "")).strip(" .।")
        if script_share(result, native) >= 0.9:
            return _whole(result, native)
    except Exception as exc:
        print(f"transliteration failed: {exc!r}")
    return _whole(_offline_sound(text, source, native), native)


def _is_native(text: str, native: str, target: str) -> bool:
    mine = script_share(text, native)
    return mine > 0 and (_same_script(native, target) or mine >= script_share(text, target))


_SLOT = re.compile(r"⟦\s*(\d+)\s*⟧")
_LATIN = re.compile(r"(?<![-A-Za-z])[A-Za-z]{2,}")  # not an ending such as -ed


def _english(text: str, native: str, known: set) -> bool:
    """English words that are not part of the target sentences of this reply."""
    return native[:2] != "en" and any(w.casefold() not in known for w in _LATIN.findall(text))


def _mostly_native(text: str, native: str) -> bool:
    return script_share(text, native) > script_share(text, "en-IN")


def _mask(text: str, native: str, target: str, known: set) -> tuple[str, list[str]]:
    """Swap target-language words for numbered slots so the translator leaves them alone."""
    words: list[str] = []

    def slot(match):
        if target[:2] == "en" and _english(match.group(0), native, known):
            return match.group(0)  # stray English, to be translated
        words.append(match.group(0))
        return f"⟦{len(words)}⟧"

    return _target_runs(target).sub(slot, text), words


def _unmask(text: str, words: list[str]) -> str:
    """Put the words back; "" if the translator lost or repeated a slot."""
    if sorted(int(n) for n in _SLOT.findall(text)) != list(range(1, len(words) + 1)):
        return ""
    return _SLOT.sub(lambda m: words[int(m.group(1)) - 1], text)


async def _translate(text: str, route: tuple, deadline: float) -> str:
    for source, dest in zip(route, route[1:]):
        limit = max(1.0, min(settings.translate_timeout, deadline - time.monotonic()))
        text = await asyncio.wait_for(translate_service.translate_text(text, source, dest), limit)
    return text


async def _to_native(text: str, native: str, target: str, deadline: float, known: set) -> str:
    """text in the learner's language, or "" rather than showing another language."""
    text = without_brackets(text)
    if not text or (not _english(text, native, known) and _is_native(text, native, target)):
        return text
    masked, words = text, []
    if not _same_script(native, target):
        masked, words = _mask(text, native, target, known)
    source = target
    rest = _SLOT.sub("", masked)
    # Shown only if no try removes every English word.
    spare = text if _mostly_native(rest, native) else ""
    if _english(rest, native, known):
        source = "en-IN"
    elif words and any(c.isalpha() for c in rest):
        # Native prose that only quotes a lot of target words needs no translation.
        if _is_native(rest, native, target):
            return text
    else:
        masked, words = text, []  # the whole line is in the target language
    routes = [(source, native)] + ([(source, "en-IN", native)] if source != "en-IN" else [])
    attempts = [(masked, words, route) for route in routes]
    if words:  # last resort if every try loses a slot
        attempts.append((text, [], (target, native)))
    for payload, kept, route in attempts:
        try:
            result = await _translate(payload, route, deadline)
            plain = _SLOT.sub("", result)
            if _is_native(plain, native, target):
                result = _unmask(result, kept) if kept else result
                if result:
                    if not _english(result, native, known):
                        return without_brackets(result)
                    if _mostly_native(plain, native):
                        spare = spare or result
        except Exception as exc:
            print(f"translation to {native} failed: {exc!r}")
    return without_brackets(spare)


def _target_runs(target: str) -> re.Pattern:
    low = _BLOCKS.get(target[:2])
    if low is None:  # English words inside native text
        letter = "A-Za-z"
        return re.compile(rf"-?[{letter}][{letter}']*(?:[ -]+[{letter}][{letter}']*)*")
    letter = "\u0900-\u0963\u0971-\u097f" if low == 0x0900 else f"{chr(low)}-{chr(low + 0x7F)}"
    return re.compile(rf"-?[{letter}\u200c\u200d]+(?:[ -]+[{letter}\u200c\u200d]+)*")


def _sentence_end(text: str, native: str) -> str:
    if not text or text[-1] in ".।?!:":
        return text
    return text + ("।" if native[:2] in _DANDA_LANGS else ".")


async def build(
    out: dict, corrected: str, native: str, target: str, deadline: float, said: str = ""
) -> dict:
    """explanation, example lines, what the voice says for them, and meaning."""
    same = _same_script(native, target)

    def in_target(text: str) -> bool:
        return bool(text) and (same or script_share(text, target) >= 0.8)

    words = [(without_brackets(w["word"]).strip(" .।-"), w["note"]) for w in out.get("words", [])]
    words = [(word, note) for word, note in words if in_target(word)]
    examples = []
    seen = {bare(corrected)}  # already on top, so it is not given again
    for tense in _TENSES:
        item = out.get("example", {}).get(tense) or {}
        sentence = without_brackets(item.get("sentence", "")).strip()
        if in_target(sentence) and bare(sentence) not in seen:
            seen.add(bare(sentence))
            examples.append((tense, sentence, item.get("note", "")))

    fields = [out.get("meaning_native", ""), out.get("intro", "")]
    fields += [note for _, note in words]
    fields += [note for _, _, note in examples]
    known: set = set()
    if target[:2] == "en":
        english = [said, corrected, *(w for w, _ in words), *(s for _, s, _ in examples)]
        known = {w.casefold() for w in _LATIN.findall(" ".join(english))}
    fixed = await asyncio.gather(*(_to_native(f, native, target, deadline, known) for f in fields))
    meaning, intro, rest = fixed[0], fixed[1], list(fixed[2:])
    notes = [rest.pop(0) for _ in words]
    example_notes = rest

    runs = _target_runs(target)
    wanted = {word for word, _ in words} | {s for _, s, _ in examples}
    if not same:
        for text in (intro, *notes, *example_notes):
            wanted |= set(runs.findall(text))
    wanted = list(wanted)
    heard = dict(zip(wanted, await asyncio.gather(
        *(sound(w, target, native, deadline) for w in wanted))))

    def marked(word: str) -> str:
        return f"{word} ({heard[word]})" if heard.get(word) else word

    def with_sounds(text: str) -> str:
        return text if same else runs.sub(lambda m: marked(m.group(0)), text)

    intro = _sentence_end(with_sounds(intro), native)
    parts = []
    for (word, _), note in zip(words, notes):
        parts.append(_sentence_end(f"{marked(word)} {with_sounds(note)}".strip(), native))

    example = {tense: "" for tense in _TENSES}
    spoken: list[tuple[str, str]] = []
    leads = dict(zip(_TENSES, phrases.leads(native)))
    for (tense, sentence, _), note in zip(examples, example_notes):
        lead = leads[tense]
        sentence = sentence.rstrip(" .।")
        heard_as = heard.get(sentence) or await sound(sentence, target, native, deadline)
        note = _sentence_end(note, native)
        line = f"{sentence} ({heard_as})" if heard_as else sentence
        line = f"{lead}: {line}"
        spoken.append((lead + ":", native))
        spoken.append((sentence, target))
        if note:
            line = f"{line} — {with_sounds(note)}"
            spoken.append((note, native))
        example[tense] = line
    return {"intro": intro, "explanation": " ".join(parts), "example": example, "spoken": spoken, "meaning": meaning}
