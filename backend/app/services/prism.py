import httpx

from app.config import settings

VERDICTS = ("correct", "close", "wrong", "other")


async def check_answer(expected: str, said: str) -> dict:
    """Grade a spoken utterance against the expected phrase with sarvam-prism.

    The learner's utterance is the state; the criteria describe when each
    verdict applies. Returns verdict, confidence and the full probability map.
    """
    headers = {"api-subscription-key": settings.sarvam_api_key}
    payload = {
        "model": settings.prism_model,
        "state": f'Expected phrase: "{expected}"\nLearner said: "{said}"',
        "questions": {
            "match": {
                "type": "choice",
                "instructions": "Did the learner say the expected phrase?",
                "criteria": {
                    "correct": "The utterance matches the expected phrase in meaning and wording",
                    "close": "The utterance is recognizably the expected phrase but has small errors in wording or pronunciation",
                    "wrong": "The utterance is a different phrase or unrelated",
                    "other": "The utterance is not evaluable, such as silence or off-topic speech",
                },
            }
        },
    }
    async with httpx.AsyncClient(timeout=30.0) as client:
        resp = await client.post(settings.prism_url, json=payload, headers=headers)
        resp.raise_for_status()
        data = resp.json()

    answer = data.get("answers", {}).get("match", {})
    probabilities = answer.get("probabilities", {})
    verdict = answer.get("choice", "other")
    if verdict not in VERDICTS:
        verdict = "other"
    return {
        "verdict": verdict,
        "confidence": answer.get("confidence", 0.0),
        "probabilities": probabilities,
    }
