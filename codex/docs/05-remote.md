# 05 · Remote execution v1

Existing SDKs expose host control and diagnostic routes. Their role stays intact. Add worker capabilities for Ruby, Go, Python and server-side TypeScript over authenticated HTTPS. Keep PHP as a control client. The host mediates the storage interface. Start with short bounded long polling. Do not add a mandatory broker. The protocol below is a proposed design, to be validated and versioned in K033.

| Operation under /v1/remote | Effect | Required scope |
|---|---|---|
| POST /jobs | Create one validated job with a typed descriptor and Idempotency-Key | enqueue |
| POST /sessions | Register supported types and bounded in-flight credits | claim |
| POST /claims | Claim up to remaining credit, empty response on timeout | claim |
| POST /leases/{id}/heartbeat | Extend only current owner, optionally report progress | heartbeat |
| POST /leases/{id}/finish | Commit terminal or retry outcome, return repeatable receipt | finish |
| POST /sessions/{id}/drain | Refuse new work, honor existing grants within deadline | claim |
| GET /jobs/{id} | Redacted state in caller scope | read |

A worker declares supported names such as invoices.render.v1. Resolve an authenticated principal to one tenant and queue grant. A caller-supplied tenant field cannot grant access. The server maps an approved logical type to a registered wrapper. JSON IDs are strings, timestamps are UTC, durations use explicit units. Prefer a 64 KiB starting envelope ceiling and align with existing smaller limits. No arbitrary module dispatch. Provide a discovery document with the supported range, deadlines and limits.

## Ownership

1. Bind the principal, tenant, session, job, attempt, opaque lease ID, generation, authority epoch and server deadline in a durable claim. An unaddressed lost claim may expire, so bound credit and make claim request retries safe. Keep the storage token private.
2. The server is the clock authority. Use the monotonic remaining time received at claim, renew independently of handlers, stop requesting work on drain. A disconnected handler may still perform external I/O. Use stable application idempotency keys across attempts and prove ledger behavior.
3. Match duplicate finish against its scoped receipt before evaluating expiry. The same request returns the original result. A different payload conflicts. An expired or superseded lease without a matching receipt cannot finish. Commit receipt and transition atomically using same-slot scripts or a SQL transaction. Declared receipt retention must cover the reconnect window.
4. Map malformed input to 400, auth failures to 401/403, conflict or stale generation to 409, expired lease to 410, limit to 429 with Retry-After and unavailable storage to 503. Treat an uncertain write via receipt lookup. Log only scrubbed IDs and coarse reasons. Encode stable machine codes in OpenAPI.
5. Keep legacy routes stable. Test against specs/remote-cases.json and current schema. Real service integration is required in addition to client vectors. Stop new admission, drain old descriptors and keep compatible readers until rollback is safe.
