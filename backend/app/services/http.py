"""One shared client: reuses TLS connections to Sarvam, so each call skips the handshake."""
import httpx

client = httpx.AsyncClient(
    timeout=60.0,
    limits=httpx.Limits(max_keepalive_connections=20, keepalive_expiry=60),
)
