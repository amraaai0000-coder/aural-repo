"""GLM 5.3 on Sarvam Token Factory, for the Teacher's hard questions only."""
from app.config import settings
from app.services import http


async def ask_glm(question: str) -> str:
    # No max_tokens or thinking settings: the model's own (auto) defaults apply.
    resp = await http.client.post(
        f"{settings.token_factory_base_url}/chat/completions",
        json={"model": settings.glm_model, "messages": [{"role": "user", "content": question}]},
        headers={"api-subscription-key": settings.sarvam_api_key},
        timeout=settings.glm_timeout,
    )
    resp.raise_for_status()
    return (resp.json()["choices"][0]["message"].get("content") or "").strip()
