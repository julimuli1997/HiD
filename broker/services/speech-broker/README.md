# speech-broker (speech-v1)

Stateless Python 3.12 / FastAPI broker for the Hungarian ↔ German conversation app.
It accepts one turn of 16 kHz mono PCM16 LE audio at a time over `WSS /v1/conversation`,
transcribes it with Azure Speech realtime, translates the single committed source final
with Azure Translator v3, and offers fallback TTS for final translated text.

Contract, providers and deadlines are fixed by
[ADR-001](../../docs/adr/0001-speech-translation.md). The wire format lives in
[`../../contracts/`](../../contracts/). Read `docs/INDEX.md` first.

## Layout

```
app/
  main.py            app factory: settings -> secrets -> providers -> auth -> routes
  config.py          modes, budgets, caps, fail-closed validation
  api.py             REST: healthz, session/challenge, session, translate, synthesize
  ws.py              WSS /v1/conversation: handshake auth, envelope validation, seq
  turns.py           per-turn state machine: caps, fencing, one-final invariant, deadlines
  mt.py              MT stage: 1 s deadline + single 200 ms transient retry
  auth.py            App Attest (attest/assert), challenges, scoped tokens, auth stores
  limits.py          per-install token buckets, concurrency ceilings
  obs.py             payload-free allowlist logging (+ redaction filter)
  errors.py          closed stable error registry (mirrors contracts/speech-v1.errors.json)
  secrets.py         Key Vault via managed identity (env keys only behind an explicit flag)
  protocol.py        pydantic control messages + server event builders
  providers/
    base.py          provider protocols + ProviderError/TransientConnectionError
    registry.py      fixture vs cloud selection (fakes can never answer cloud traffic)
    fakes.py         deterministic fixture providers (labelled engine=fixture)
    azure_speech.py  Speech SDK realtime ASR (push stream) + TTS (Raw 16 kHz mono PCM)
    azure_translator.py  Translator v3 Europe endpoint client
scripts/
  smoke.py           deterministic smoke harness -> docs/evidence/smoke-evidence.json
```

## Modes

| `BROKER_MODE` | Providers | Auth store | Verifier | Use |
|---|---|---|---|---|
| `fixture` | deterministic fakes | in-memory | documented fake (HMAC over the challenge) | tests, smoke, UI development |
| `cloud` | Azure (or `Unconfigured` stand-ins that answer `cloud.not_configured`) | Azure Table Storage | `AppAttestVerifier` (fails closed until provisioned) | production |

`BROKER_MODE` is mandatory. Cloud mode refuses to boot without a token key source and a
Table Storage endpoint, refuses `BROKER_ALLOW_FAKE_PROVIDERS=1`, and never degrades to a
fake when credentials are missing.

## Environment

| Variable | Mode | Meaning |
|---|---|---|
| `BROKER_MODE` | both | `fixture` or `cloud` (required) |
| `BROKER_FIXTURES_DIR` | fixture | path to `tests/fixtures` |
| `BROKER_AUTH_STORE` | both | `memory` (fixture only) or `table` (cloud requires it) |
| `AZURE_TABLES_ENDPOINT` | cloud | `https://<account>.table.core.windows.net` |
| `AZURE_TABLES_NAME` | cloud | table name, default `speechauth` |
| `AZURE_KEY_VAULT_URI` | cloud | vault holding `azure-speech-key`, `azure-translator-key`, `speech-broker-token-key` |
| `BROKER_TOKEN_KEY_B64` | cloud/fixture | alternative token key (≥32 bytes b64); fixture defaults to a non-secret key |
| `APP_ATTEST_TEAM_ID`, `APP_ATTEST_BUNDLE_ID`, `APP_ATTEST_ROOT_CA`, `APP_ATTEST_ENVIRONMENT` | cloud | App Attest binding; without them every session answers `auth.attest_unavailable` |
| `BROKER_ALLOW_ENV_SECRETS=1` | local only | allow provider keys from env instead of Key Vault |
| `BROKER_BUILD` | both | free-form build label surfaced by `/v1/healthz` |

Budgets and caps (1.5 s ASR final, 1 s MT with a 200 ms transient retry, 900 ms TTS first
frame, 2 s start, 640 000 B PCM cap, 640 B frames) are constants in `app/config.py` and are
reported by `/v1/healthz`; `tests/test_config.py` locks them to the ADR numbers.

## Run

```bash
# fixture mode
BROKER_MODE=fixture BROKER_FIXTURES_DIR=../../tests/fixtures \
python3 -m uvicorn app.main:create_app --factory --host 127.0.0.1 --port 8080 --no-access-log

# tests (from the bundle root)
python3 -m pytest tests -q

# deterministic smoke evidence
python3 scripts/smoke.py --fixtures ../../tests/fixtures --out ../../docs/evidence/smoke-evidence.json
```

`--no-access-log` is not a style choice: request paths must never carry identifiers, and the
broker does not want a second logging surface that bypasses the allowlist.

## Security posture (short version)

- Bearer tokens only in the `Authorization` header; a bad token is denied **before** the
  WebSocket upgrade (HTTP 401/403 + JSON).
- Challenges are single-use with a 5 minute TTL and are swept on every issuance; tokens
  live 10 minutes and carry explicit scopes.
- App Attest counters advance through ETag conditional writes; a replay is
  `auth.attest_counter_replay`.
- No conversation content is stored or logged: `log_event` accepts metadata only, and a
  filter re-checks every record before rendering.
- Provider failures map onto a closed error registry; there is no path where a provider
  exception text or payload reaches the client or the logs.

## What is not verified here

No Azure resource, no Apple App Attest provisioning, no container build and no iPhone were
available in the environment that produced this bundle. `docs/EVIDENCE.md §5` lists exactly
what that leaves unverified.
