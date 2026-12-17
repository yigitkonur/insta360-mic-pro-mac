# Workers (`eink-ai-proxy`) — Agent Rules

- **Rate limiting**: Enforce atomic 1 req/min/IP in the SQLite-backed `IpRateLimiter` Durable Object (never rely on isolate-local memory).
- **Validation order**: Validate prompt/style/model inputs and return `400` **before** consuming the caller's IP rate-limit slot.
- **Secrets**: Keep `IMAGE_API_KEY` exclusively in Cloudflare Worker secrets (`wrangler secret put`); never commit keys or log them in error responses.
- **Error mapping**: Map upstream quota, `auth_unavailable`, timeout, and malformed/non-PNG responses to explicit, user-safe JSON error codes.
- **Test gate**: Run `node --test workers/eink-ai-proxy/test/worker.test.mjs` after any edit (must pass 7/7).
