"""Remove tool-call blocks that the model sometimes leaks into its reply.
Emotion and sound tags (<happy>, [LAUGH]) are left alone."""
import json
import re

_NAMES = r"(?:tool_call|tool_calls|function_call|function_calls|tool_response|tool_result|arg_key|arg_value|arguments|arg|args|think|invoke|parameter|tool)"
_BLOCK = re.compile(rf"<({_NAMES})\b[^<>]*>.*?</\1\s*>", re.DOTALL | re.IGNORECASE)
_SQUARE = re.compile(r"\[(TOOL_CALLS?|FUNCTION_CALLS?)\].*?\[/\1\]", re.DOTALL | re.IGNORECASE)
# An unclosed opener takes everything up to the next reply marker.
_OPEN = re.compile(
    r"<(?:tool_call|tool_calls|function_call|function_calls)\b[^<>]*>.*?(?=\n\s*(?:OPTIONS|QUESTION|FEEDBACK)\b|\Z)",
    re.DOTALL | re.IGNORECASE,
)
_LEFTOVER = re.compile(
    rf"</?(?:{_NAMES}|function=[^<>]*)\b[^<>]*>|<\|[^<>]*\|>|\[/?(?:TOOL|FUNCTION)_?CALLS?\]|\b(?:ask_glm|research_company_type)\s*\([^)\n]*\)",
    re.IGNORECASE,
)
_EMPTY_FENCE = re.compile(r"```[a-z_]*\s*```", re.IGNORECASE)


def _drop_json_calls(text: str) -> str:
    """Cut JSON objects shaped like {"name": ..., "arguments": ...}."""
    decoder = json.JSONDecoder()
    start = text.find("{")
    while start != -1:
        try:
            value, end = decoder.raw_decode(text, start)
        except ValueError:
            start = text.find("{", start + 1)
            continue
        if isinstance(value, dict) and (
            ("name" in value and ("arguments" in value or "parameters" in value))
            or "tool_calls" in value or "function_call" in value
        ):
            text = text[:start] + text[end:]
            start = text.find("{", start)
        else:
            start = text.find("{", end)
    return text


def strip_tool_calls(text: str) -> str:
    text = text or ""
    for pattern in (_BLOCK, _SQUARE, _OPEN, _LEFTOVER):
        text = pattern.sub("", text)
    return _EMPTY_FENCE.sub("", _drop_json_calls(text)).strip()
