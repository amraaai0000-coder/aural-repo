"""Answer buttons travel as a last "OPTIONS: [...]" line of the stored reply."""
import asyncio
import json
import re

from app.services.chat import LANG_NAMES
from app.services.spoken import script_share
from app.services.translate import translate_text

_LINE = re.compile(r"\n?[ \t*`]*OPTIONS[ \t*]*:(.*)$", re.DOTALL)
_OTHER = {"other", "others", "अन्य"}
_MARK = re.compile(r"\**\b(FEEDBACK|QUESTION)\b\**[ \t]*:\**")
_NUMBERED = re.compile(r"(?m)^[ \t]*\d{1,2}\)[ \t]+")
_NUMBER = re.compile(r"^\s*\d{1,2}\s*[).]\s+")
_TAG = re.compile(r"<[^<>\n]*>|\[[^\[\]\n]*\]")


def split_quiz(spoken: str) -> tuple[str, str]:
    """(check of the last answer, next question). Either may be empty.

    Read by marker, so the check comes first whatever order the model used."""
    parts = _MARK.split(spoken or "")
    if len(parts) == 1:  # no markers: split at a "2) ..." line, if there is one
        found = list(_NUMBERED.finditer(spoken or ""))
        if not found:
            return "", ""
        at = found[-1].start()
        return spoken[:at].strip(), spoken[at:].strip()
    feedback, question = [parts[0]], []
    for name, body in zip(parts[1::2], parts[2::2]):
        (feedback if name == "FEEDBACK" else question).append(body)
    check = " ".join(p.strip() for p in feedback if p.strip())
    if not _TAG.sub("", check).strip():
        check = ""
    return check, " ".join(p.strip() for p in question if p.strip())


def plain_question(question: str) -> str:
    return _NUMBER.sub("", question or "").strip()


def question_number(question: str) -> int | None:
    match = _NUMBER.match(question or "")
    return int(re.sub(r"\D", "", match.group(0))) if match else None


def with_options(text: str, options: list[str]) -> str:
    if not options:
        return text
    return f"{text}\nOPTIONS: {json.dumps(options, ensure_ascii=False)}"


def split_options(text: str) -> tuple[str, list[str]]:
    """(spoken text, options). A broken list is dropped, never shown or read."""
    match = _LINE.search(text or "")
    if not match:
        return (text or ""), []
    spoken = text[: match.start()].rstrip()
    raw = match.group(1)
    try:
        items = json.loads(raw[raw.index("[") : raw.rindex("]") + 1])
    except ValueError:
        return spoken, []
    options = [str(i).strip() for i in items if str(i).strip()]
    options = [o for o in options if o.lower() not in _OTHER]
    return spoken, [*options, "Other"] if options else []


def _script_of(option: str, lang: str) -> str:
    """The language whose script holds most letters of option; lang on a tie."""
    return max([lang, *LANG_NAMES], key=lambda code: script_share(option, code))


def _foreign(option: str, lang: str) -> bool:
    # Acronyms and formulas such as SQL or CO2 are written this way in every language.
    if option == "Other" or (option.isascii() and not any(c.islower() for c in option)):
        return False
    return _script_of(option, lang) != lang


async def options_in(options: list[str], lang: str) -> list[str]:
    """Options with those in another script translated into lang. If that fails
    only "Other" is left, so a wrong-script choice is never shown."""
    async def fixed(option: str) -> str:
        if not _foreign(option, lang):
            return option
        return await translate_text(option, _script_of(option, lang), lang)

    try:
        result = list(await asyncio.gather(*map(fixed, options)))
    except Exception as exc:
        print(f"option translation failed: {exc!r}")
        result = options
    return ["Other"] if any(_foreign(o, lang) for o in result) else result
