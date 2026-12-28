"""sarvam-prism decisions: intent and grade, and roleplay language choice."""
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


async def chosen_language(said: str, native: str, target: str) -> str | None:
    """The answer to "which language do you want to talk in": "native", "target" or None."""
    result = await _decide(
        f'The learner was asked whether to talk in {native} or {target}.\nLearner said: "{said}"',
        {"language": _choice("Which language did the learner choose to talk in?", {
            "native": f"The learner chose to talk in {native}",
            "target": f"The learner chose to talk in {target}",
            "none": "The learner did not choose either language",
        })},
    )
    choice, probability = result["language"]
    return choice if choice != "none" and probability >= settings.prism_threshold else None


async def requested_switch(said: str, native: str, target: str) -> str | None:
    """ "native" or "target" only when the learner clearly asks to change language."""
    result = await _decide(
        f'Learner said during a roleplay: "{said}"',
        {"switch": _choice("Is the learner asking to change the language of the conversation?", {
            "native": f"The learner clearly asks to continue the conversation in {native}",
            "target": f"The learner clearly asks to continue the conversation in {target}",
            "none": "Anything else, including only speaking a language or mentioning one",
        })},
    )
    choice, probability = result["switch"]
    return choice if choice != "none" and probability >= settings.prism_threshold else None
