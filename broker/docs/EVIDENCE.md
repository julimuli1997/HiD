# Evidence — what was actually executed

Everything below is reproducible from the bundle root. Nothing here is a projection.

## 1. Environments

| Environment | Interpreter | Purpose | Result |
|---|---|---|---|
| Lean fixture env | CPython **3.12.16** (python-build-standalone 20261124) | service runtime deps + test tooling; no Azure SDK | `145 passed, 3 skipped` (147 collected) |
| Cloud-extras env | CPython **3.12.16** | adds `azure-cognitiveservices-speech`, `azure-data-tables`, `azure-identity`, `azure-keyvault-secrets` | `152 passed` (152 collected) |
| Host | Linux 7.0.0-34-generic x86_64 | CI-like Linux runner | — |

The three skips are the Table Storage conditional-write tests and the Azure-SDK surface
guard, which need those packages; all of them run and pass in the cloud-extras env.
Resolved versions: [`evidence/versions.md`](evidence/versions.md).

## 2. Commands and results

```bash
# 1. contract + behaviour test suite (lean env)
$ python3 -m pytest tests -q
145 passed, 3 skipped in 13.34s

# 2. same suite with the pinned Azure SDKs installed
$ python3 -m pytest tests -q
152 passed in 13.23s

# 3. deterministic smoke harness
$ python3 services/speech-broker/scripts/smoke.py --fixtures tests/fixtures \
      --out docs/evidence/smoke-evidence.json
27/27 scenarios passed, 87 assertions, 5544 ms

# 4. fixture determinism
$ python3 tests/fixtures/generate_audio.py --check
fixtures match the generator
```

Evidence artifact: [`evidence/smoke-evidence.json`](evidence/smoke-evidence.json) — generated
**2026-11-24T19:40:55Z**, `evidenceKind = deterministic-fixture-run`,
`fixtureDigest.audioSha256 = 726984117fd19115dba562fdcd616b00d4653afde64d17fc997839f669465a61`
(14 audio fixtures), `manifestSha256 = 1030bd47dec2e0238ea13088dac11b88a48712f89f60e0e9a2b05ab7d6fd00ff`.

## 3. Smoke matrix (all fixture-mode, all passing)

| Scenario | Shows |
|---|---|
| `hu_de_happy_path` / `de_hu_happy_path` | 3 partials → exactly one `asr.final` → exactly one `mt.final`, `engine=fixture`, monotonic server `seq` 1..n, every event fenced to its `turnId` |
| `typed_translate_hu_de` / `typed_translate_de_hu` | typed/no-audio path in both directions, `Cache-Control: no-store` |
| `synthesize_fallback_de` | fallback synthesis: `audio/L16`, `rate=16000`, `channels=1`, voice `de-DE-KatjaNeural`, first-frame ms header |
| `asr_timeout_deadline` | 1.5 s ASR-final deadline enforced (`asr.timeout`, no final) |
| `asr_provider_unavailable` | provider failure → stable code |
| `mt_timeout_keeps_source_final` | 1 s MT deadline; source final survives, no translation |
| `mt_transient_retry_once` | transient failure retried **once** (`mtAttempts=2`) |
| `mt_unauthorized_mapping` | credential rejection → `mt.unauthorized` (502) |
| `tts_first_frame_timeout` / `tts_provider_unavailable` | 900 ms first-frame budget and provider failure |
| `silence_not_translated` | silent turn → `asr.no_speech`, no MT |
| `cancel_turn` | explicit cancel → `turn.cancelled`, no final |
| `stale_callback_fenced` | late provider callback after cancel is dropped |
| `duplicate_end_refused` / `duplicate_terminal_fenced` | duplicate End and duplicate terminal callback produce no second final |
| `pcm_overflow_cap` | 640 000 B cap (1000 frames) enforced, 1001st frame aborts the turn |
| `pcm_bad_frame` / `pcm_empty_turn` | 639-byte frame refused; empty turn refused |
| `second_start_refused` / `turn_id_reuse_refused` | one active turn per connection; `turnId` never reused |
| `ws_denied_without_token` / `ws_denied_missing_scope` | handshake denied with HTTP 401/403 + JSON before upgrade |
| `rate_limit_translate` | per-install bucket → 429 `limit.rate` with `Retry-After` |
| `no_payload_in_logs` | no transcript, token, PEM blob or oversized line in any log record |
| `wire_schema_conformance` | every observed WSS event validates against `contracts/speech-v1.events.json`; no unregistered error codes |

## 4. Unit/contract tests worth pointing at

- `tests/test_contract_drift.py` — error registry ⇄ JSON (both directions), events enum ⇄
  registry, every event builder validates against the schema, OpenAPI paths/methods ⇄ the
  live FastAPI routes, wire status codes ⇄ registry.
- `tests/test_turn_lifecycle.py` — 22 scenarios: both directions, successive turns on one
  socket, silence, cancel, stale, duplicate, overflow, bad frame, empty, second start,
  turn-id reuse, ASR timeout, ASR unavailable, MT timeout, MT transient retry.
- `tests/test_auth.py` — challenge single use/expiry/install binding plus sweep, token
  scope/expiry/mode, attest-once-then-assert, counter replay, unregistered key, reused and
  stale challenge, WS denial (401/403) before upgrade, Table Storage conditional writes.
- `tests/test_appattest_crypto.py` — ECDSA P-256 assertion verification (valid, wrong
  rpId, wrong challenge, swapped key, counter passthrough) and attestation registration
  with a synthetic chain carrying the App Attest nonce extension (valid, wrong nonce,
  wrong AAGUID, broken chain, unprovisioned gate, garbage payloads).
- `tests/test_azure_translator.py` — `httpx.MockTransport` verification of the Translator
  request (host `api-eur.cognitive.microsofttranslator.com`, `api-version=3.0`,
  `from`/`to`, subscription key + `westeurope` region header, v3 body shape) and the full
  status→code classification.
- `tests/test_mt_stage.py` — the 1 s deadline and the single 200 ms transient retry
  (backoff observed, retry gets the remaining budget, no retry for non-transient errors or
  when the budget cannot absorb the backoff).
- `tests/test_azure_sdk_surface.py` — guards the exact SDK attributes the adapters use
  (this caught `Raw16Khz16BitMonoPcm` vs the non-existent `Audio16Khz16BitMonoPcm`).
- `tests/test_log_hygiene.py`, `tests/test_fixtures.py`, `tests/test_config.py`.

## 5. What is NOT verified (explicit)

| Not verified | Why | Consequence |
|---|---|---|
| Azure Speech realtime ASR (`hu-HU`/`de-DE`, `westeurope`) | no Speech resource/credential | adapter import-checked, request shape and error mapping unit-tested, **network path never executed** |
| Azure Translator live call | no Translator resource/credential | client verified against a mock transport only |
| Azure TTS live synthesis + real first-frame latency | same | adapter import-checked; voice names and output format pinned |
| App Attest production verification | no Apple team/entitlement/Root CA, no Apple-signed attestation | verifier fails closed (`auth.attest_unavailable`); local crypto path tested with synthetic material |
| Azure Table Storage, Key Vault, managed identity | no Azure subscription | conditional-write logic tested against a stub with real ETag semantics; no live call |
| Container image build | no container runtime in this environment | `Dockerfile` is static-reviewed only |
| iPhone 13 timings (`650/1100 ms`, `1700/2600 ms`, RTT ≤80 ms) | needs device + real providers | **not claimed**; broker numbers here are fixture timing only |

`evidence/smoke-evidence.json → cloud` records this machine-readably:
`exercised: false`, `credentialsPresent`, `missingProvisioning[]`.

## 6. Honest reading of the numbers

- "27/27 scenarios" = the contract behaves as specified **under deterministic simulators**.
- "87 assertions" = explicit checks inside those scenarios, not coverage.
- The 1.5 s / 1 s / 900 ms observations are measured against sleeping fakes; they prove the
  deadline machinery fires, not that Azure answers that fast.
- No percentile in this document may be reused in an iPhone latency table.
