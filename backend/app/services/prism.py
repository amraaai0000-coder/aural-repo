"""sarvam-prism decisions: intent and grade in practice, leftover tags in roleplay."""
from app.config import settings
from app.services import http

INTENTS = {
    "attempt": "The learner is trying to say the expected phrase, even with mistakes, in any script",
    "own_sentence": "The learner says a sentence or words of their own, different from the expected phrase",
    "translate": "The learner asks how to say a word or sentence in the language being learnt",
    "question": "The learner asks about grammar, a word or its meaning, or asks for help, in any language",
    "next": "The learner only asks to move on to the next sentence, for example says next or agla",
    "unclear": "No recognisable words",
}
GRADES = {
    "correct": "Same meaning; differs only in punctuation, contractions, fillers or script",
    "close": "Same meaning with a small grammar or article error",
    "wrong": "Meaning changed or a key part is missing",
}


async def _decide(state: str, questions: dict) -> dict:
    """Return {question_id: (choice, probability of that choice)}."""
    resp = await http.client.post(
        settings.prism_url,
        json={"model": settings.prism_model, "state": state, "questions": questions},
        headers={"api-subscription-key": settings.sarvam_api_key},
        timeout=settings.prism_timeout,
    )
    resp.raise_for_status()
    answers = resp.json().get("answers", {})
    out = {}
    for key, question in questions.items():
        answer = answers.get(key) or {}
        choice = answer.get("choice")
        if choice not in question["criteria"]:
            out[key] = (None, 0.0)
            continue
        probability = (answer.get("probabilities") or {}).get(choice, answer.get("confidence", 0.0))
        out[key] = (choice, float(probability))
    return out


def _choice(instructions: str, criteria: dict) -> dict:
    return {"type": "choice", "instructions": instructions, "criteria": criteria}


async def classify(expected: str, said: str) -> dict:
    """Intent and, when there is a phrase to compare with, grade, in one request."""
    questions = {"intent": _choice("What is the learner doing?", INTENTS)}
    if expected:
        questions["grade"] = _choice(
            "Assume the learner is attempting the expected phrase. How well does the text match it?",
            GRADES,
        )
    state = f'Expected phrase: "{expected or "(none yet)"}"\nLearner said: "{said}"'
    result = await _decide(state, questions)
    intent, intent_p = result["intent"]
    grade, grade_p = result.get("grade", (None, 0.0))
    return {"intent": intent, "intent_p": intent_p, "grade": grade, "grade_p": grade_p}


async def has_tags(text: str) -> bool:
    """Whether an emotion or sound tag is still in a filtered roleplay reply."""
    result = await _decide(f'Text shown on screen: "{text}"', {
        "tag": _choice("Is there any emotion or sound tag left in this text?", {
            "yes": "The text still has an emotion or sound tag, or a piece of one, such as a "
                   "stage direction for the voice",
            "no": "The text has only words meant to be read",
        })})
    choice, probability = result["tag"]
    return choice == "yes" and probability >= settings.prism_threshold
