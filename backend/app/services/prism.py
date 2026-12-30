"""sarvam-prism decisions: intent and grade, and the roleplay tag check."""
from app.config import settings
from app.services import http

INTENTS = {
    "attempt": "The learner is trying to say the expected phrase, even with mistakes, in any script",
    "own_sentence": "The learner says a sentence of their own to practise or to have translated. Never something said to the app: not a question put to the app, not a request for help, not asking or offering what to do next",
    "translate": "The learner asks how to say something in the language being learnt (for example 'How do I say this in English?'), asked in any language",
    "question": "The learner asks what a word or sentence means or meant, says they did not understand, or asks for the current sentence to be explained, but does not ask how to say something in the language being learnt, in any language",
    "greet": "The learner only greets, such as hello or good morning, in any language",
    "help": "The learner asks whether the app can help them, asks for help in learning, or says they want to learn a language, without giving a sentence to practise, in any language",
    "chat": "The learner is only talking to the app and not practising: for example thanks or remarks on something, in any language",
    "next": "The learner only asks to start or to move on to the next sentence (for example 'shall we start?'), in any language",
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


# The question the app asked last while setting up a session.
STEPS = {
    "help_offer": ("The app asked: do you want to understand the rules first?", {
        "yes": "Says yes, or asks to hear the rules",
        "no": "Says no, or wants to start right away without the rules",
        "other": "Anything else, such as a sentence to practise or a question",
    }),
    "rules": ("The app explained the rules and asked: tell me when you understand.", {
        "understood": "Says they understood, agrees, is ready or wants to start",
        "again": "Says they did not understand, or asks to hear the rules again",
        "other": "Anything else, such as a sentence to practise or a question",
    }),
    "ask_start": ("The app asked how to start: (1) the learner says a sentence of their own, "
                  "(2) the app gives a sentence to pronounce, or (3) the learner tries a sentence "
                  "in the language being learnt and is corrected.", {
        "self": "Chooses the first way: they will say a sentence of their own",
        "give": "Chooses the second way: asks the app to give a sentence",
        "try": "Chooses the third way: they will try the language being learnt and be corrected",
        "other": "Does not choose: actually says a sentence to practise, or asks something else",
    }),
}


def _choice(instructions: str, criteria: dict) -> dict:
    return {"type": "choice", "instructions": instructions, "criteria": criteria}


async def classify(expected: str, said: str, target: str, step: str = "", offered_next: bool = False) -> dict:
    """Intent and, when there is a phrase to compare with, grade, in one request."""
    questions = {"intent": _choice("What is the learner doing?", INTENTS)}
    if expected:
        questions["grade"] = _choice(
            "Assume the learner is attempting the expected phrase. How well does the text match it?",
            GRADES,
        )
    # Lets a correct sentence of the learner's own get feedback and move on.
    questions["form"] = _choice(f"Is the text a correct sentence in {target}?", {
        "right": f"A complete, grammatically correct {target} sentence, in any script",
        "wrong": f"{target} with a mistake, or only a fragment",
        "other": f"Not {target}",
    })
    state = f'Expected phrase: "{expected or "(none yet)"}"\nLearner said: "{said}"'
    state += f"\nA {target} word may be written in another script or in English letters."
    if offered_next:
        state += "\nThe app just asked whether to go on to the next sentence; a yes means next."
    if step in STEPS:
        asked, choices = STEPS[step]
        state += "\n" + asked
        questions["step"] = _choice("How does the learner answer the app's question?", choices)
    result = await _decide(state, questions)
    reply, reply_p = result.get("step", (None, 0.0))
    intent, intent_p = result["intent"]
    grade, grade_p = result.get("grade", (None, 0.0))
    form, form_p = result.get("form", (None, 0.0))
    return {"intent": intent, "intent_p": intent_p, "grade": grade, "grade_p": grade_p,
            "form": form, "form_p": form_p, "step": reply, "step_p": reply_p}


async def has_tags(text: str) -> bool:
    """One label for a whole reply: is an emotion or sound tag still in it?"""
    result = await _decide(
        f'Text shown to a learner:\n"{text}"',
        {"tags": _choice("Is any emotion or sound tag left in this text?", {
            "yes": "A tag such as <happy> or [LAUGH], complete or broken, is still in the text",
            "no": "The text has no emotion or sound tag",
        })},
    )
    return result["tags"][0] == "yes"
