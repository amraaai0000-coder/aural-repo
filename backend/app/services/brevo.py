import httpx

from app.config import settings

BREVO_EMAIL_URL = "https://api.brevo.com/v3/smtp/email"


async def send_otp_email(to_email: str, code: str) -> None:
    """Send a 6-digit login code using the Brevo HTTP API."""
    api_key = settings.brevo_api_key.strip()
    sender_email = settings.brevo_sender_email.strip()
    if not api_key:
        raise RuntimeError("BREVO_API_KEY is not configured")
    if not sender_email:
        raise RuntimeError("BREVO_SENDER_EMAIL is not configured")

    sender_name = settings.brevo_sender_name.strip() or "Aural"
    payload = {
        "sender": {
            "name": sender_name,
            "email": sender_email,
        },
        "to": [{"email": to_email}],
        "subject": "Your Aural login code",
        "textContent": (
            f"Your Aural login code is {code}.\n\n"
            "This code expires in 10 minutes. "
            "If you did not request it, you can ignore this email."
        ),
    }
    headers = {
        "api-key": api_key,
        "accept": "application/json",
        "content-type": "application/json",
    }

    async with httpx.AsyncClient(timeout=15.0) as client:
        response = await client.post(BREVO_EMAIL_URL, json=payload, headers=headers)
        if response.status_code >= 400:
            raise RuntimeError(
                f"Brevo email request failed with status {response.status_code}: {response.text}"
            )
