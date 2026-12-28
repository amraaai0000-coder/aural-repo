"""Quiz rounds: 20 questions, then 40. The backend counts the score."""
import re

ROUND_SIZE = {1: 20, 2: 40}
_RESULT = re.compile(r"\**\bRESULT\b\**\s*:\s*\**\s*(right|correct|wrong|incorrect)\b\**\.?", re.IGNORECASE)

# (round done and score, offer of round 2, yes, no)
_TEXT = {
    "en-IN": ("You have finished all {n} questions of Round {r}. Your score is {s}/{n}.", "Do you want to go to Round 2? It has 40 questions.", "Yes", "No"),
    "hi-IN": ("आपने Round {r} के {n} सवाल पूरे कर लिए। आपका स्कोर {s}/{n} है।", "क्या आप Round 2 के लिए जाना चाहते हैं? उसमें 40 सवाल होंगे।", "हाँ", "नहीं"),
    "bn-IN": ("আপনি Round {r}-এর {n}টি প্রশ্ন শেষ করেছেন। আপনার স্কোর {s}/{n}।", "আপনি কি Round 2-এ যেতে চান? তাতে ৪০টি প্রশ্ন থাকবে।", "হ্যাঁ", "না"),
    "gu-IN": ("તમે Round {r} ના {n} પ્રશ્નો પૂરા કર્યા. તમારો સ્કોર {s}/{n} છે.", "શું તમે Round 2 માં જવા માંગો છો? તેમાં 40 પ્રશ્નો હશે.", "હા", "ના"),
    "kn-IN": ("ನೀವು Round {r} ನ {n} ಪ್ರಶ್ನೆಗಳನ್ನು ಮುಗಿಸಿದ್ದೀರಿ. ನಿಮ್ಮ ಅಂಕ {s}/{n}.", "ನೀವು Round 2 ಗೆ ಹೋಗಲು ಬಯಸುವಿರಾ? ಅದರಲ್ಲಿ 40 ಪ್ರಶ್ನೆಗಳಿವೆ.", "ಹೌದು", "ಇಲ್ಲ"),
    "ml-IN": ("നിങ്ങൾ Round {r}-ലെ {n} ചോദ്യങ്ങൾ പൂർത്തിയാക്കി. നിങ്ങളുടെ സ്കോർ {s}/{n}.", "Round 2-ലേക്ക് പോകണോ? അതിൽ 40 ചോദ്യങ്ങളുണ്ട്.", "അതെ", "ഇല്ല"),
    "mr-IN": ("तुम्ही Round {r} चे {n} प्रश्न पूर्ण केले. तुमचा स्कोर {s}/{n} आहे.", "तुम्हाला Round 2 मध्ये जायचे आहे का? त्यात 40 प्रश्न असतील.", "हो", "नाही"),
    "od-IN": ("ଆପଣ Round {r} ର {n}ଟି ପ୍ରଶ୍ନ ଶେଷ କରିଛନ୍ତି। ଆପଣଙ୍କ ସ୍କୋର {s}/{n}।", "ଆପଣ Round 2 କୁ ଯିବାକୁ ଚାହାଁନ୍ତି କି? ସେଥିରେ 40ଟି ପ୍ରଶ୍ନ ଥିବ।", "ହଁ", "ନା"),
    "pa-IN": ("ਤੁਸੀਂ Round {r} ਦੇ {n} ਸਵਾਲ ਪੂਰੇ ਕਰ ਲਏ। ਤੁਹਾਡਾ ਸਕੋਰ {s}/{n} ਹੈ।", "ਕੀ ਤੁਸੀਂ Round 2 ਲਈ ਜਾਣਾ ਚਾਹੁੰਦੇ ਹੋ? ਉਸ ਵਿੱਚ 40 ਸਵਾਲ ਹੋਣਗੇ।", "ਹਾਂ", "ਨਹੀਂ"),
    "ta-IN": ("Round {r}-இன் {n} கேள்விகளையும் முடித்துவிட்டீர்கள். உங்கள் மதிப்பெண் {s}/{n}.", "Round 2-க்குச் செல்ல விரும்புகிறீர்களா? அதில் 40 கேள்விகள் உள்ளன.", "ஆம்", "இல்லை"),
    "te-IN": ("మీరు Round {r} లోని {n} ప్రశ్నలు పూర్తి చేశారు. మీ స్కోర్ {s}/{n}.", "మీరు Round 2 కి వెళ్లాలనుకుంటున్నారా? అందులో 40 ప్రశ్నలు ఉంటాయి.", "అవును", "కాదు"),
}


def take_result(reply: str) -> tuple[str, str | None]:
    """(reply without the RESULT marker, "right" / "wrong" / None)."""
    match = _RESULT.search(reply or "")
    if not match:
        return reply, None
    result = "right" if match.group(1).lower() in ("right", "correct") else "wrong"
    return _RESULT.sub("", reply).strip(), result


def summary(lang: str, round_no: int, right: int, answered: int) -> tuple[str, list[str]]:
    """Fixed text, so the number is always right. +1 right, -1 wrong."""
    done, offer, yes, no = _TEXT.get(lang, _TEXT["en-IN"])
    size = ROUND_SIZE[round_no]
    text = done.format(r=round_no, n=size, s=2 * right - answered)
    return (f"{text} {offer}", [yes, no]) if round_no == 1 else (text, [])


def note(round_no: int, answered: int, right: int, first_right: int = 0) -> str:
    size = ROUND_SIZE[round_no]
    if answered >= size and round_no == 2:
        return "Both rounds are finished. Do not ask more quiz questions unless the learner asks for a new quiz."
    if answered >= size:
        return (
            "Round 1 is over and you asked whether to start Round 2. If the learner agrees, ask the "
            "first Round 2 question with QUESTION: ("
            + _harder(right, size)
            + "). Otherwise say goodbye with no question."
        )
    text = (
        f"Round {round_no} has {size} questions; {answered} answered so far. Ask one at a time until "
        f"all {size} are done. Never wrap up early or say you will practise more next time. "
        "The app counts the score only from your RESULT, so every FEEDBACK on an answer must end "
        "with exactly RESULT: right or RESULT: wrong. Never leave it out."
    )
    if round_no == 2:
        text += f" For this round, {_harder(first_right, ROUND_SIZE[1])}."
    return text


# Added to the learner's answer, because the stored history no longer shows RESULT.
JUDGE = "\n(If this answers your last question, end FEEDBACK with RESULT: right or RESULT: wrong.)"


def _harder(right: int, size: int) -> str:
    share = right / size
    if share >= 0.7:
        return "make Round 2 a little harder than Round 1"
    if share <= 0.4:
        return "make Round 2 a little easier than Round 1"
    return "keep the same difficulty as Round 1"
