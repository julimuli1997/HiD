# Handoff — speech-v1 broker & contract bundle

**Producer:** `t_cec4ab1b` (dev-jobs) · **Consumers:** app lane (`t_cbc11d7d` via
`t_6b5d3724`), independent contract QC (`t_c671027c`), UX (`t_252bf506`).

This bundle is the reusable pipeline. It is **not** the product repo: there is no Xcode
project, no SwiftUI screen, no AVFoundation code and no app build here, by design.

## 1. Artifact paths

| Artifact | Path (relative to the bundle root) |
|---|---|
| Entry point | `docs/INDEX.md` |
| ADR-001 (durable copy) | `docs/adr/0001-speech-translation.md` |
| REST contract | `contracts/speech-v1.openapi.yaml` |
| WSS schema | `contracts/speech-v1.events.json` |
| Error registry | `contracts/speech-v1.errors.json` |
| Client adapter contract + test vectors | `contracts/speech-v1.client-adapter.md` |
| Broker service | `services/speech-broker/` (`app/`, `scripts/smoke.py`, `Dockerfile`, `requirements*.txt`) |
| Tests | `tests/` (152 tests, incl. `tests/fixtures/client.py` proof/WSS driver) |
| Fixtures | `tests/fixtures/` (`audio/*.pcm`, `manifest.json`, `generate_audio.py`) |
| Evidence | `docs/EVIDENCE.md`, `docs/evidence/smoke-evidence.json`, `docs/evidence/versions.md` |
| Portable bundle | `artifacts/speech-pipeline-t_cec4ab1b.tar.gz` (whole tree, replayable) |

## 2. Ownership boundary

**This bundle owns**
- the `speech-v1` wire contract (REST + WSS), the closed error registry and their drift tests;
- the broker implementation, its provider adapters and its fail-closed configuration;
- the deterministic fixtures, the fake providers and the smoke harness;
- the client adapter *contract* (VAD constants, turn rules, playback rules, error→UI map)
  and the `[A]`/`[P]` test vectors the client must satisfy.

**The app lane owns (do not implement here)**
- the sole product repo, the Xcode project, Swift 6 / iOS 17 deployment target;
- Conversation, Settings, permissions/offline UI, autoplay toggle, privacy disclosure copy;
- AVFoundation capture (`AVAudioSession`/`AVAudioEngine`/`AVAudioConverter`), WebRTC VAD,
  `URLSessionWebSocketTask` client, App Attest client (`DCAppAttestService`), playback and
  the 250 ms guard, whisper.cpp and ML Kit integration;
- device/UX QA and every iPhone latency or quality claim.

**Nobody in this chain owns (yet):** Azure provisioning and Apple App Attest provisioning —
these are gates, listed below.

## 3. How the app lane should consume this

1. Read `docs/adr/0001-speech-translation.md` (§5 wire contract, §6 deadlines, §8 privacy).
2. Generate Swift models from `contracts/speech-v1.events.json` and
   `contracts/speech-v1.openapi.yaml`; do not hand-copy field names.
3. Implement the adapter against `contracts/speech-v1.client-adapter.md` and make the `[A]`
   vectors executable in the app test target.
4. Map every error code through the table in §7 of that document; never parse messages.
5. Keep the broker's fixture mode for UI development (`BROKER_MODE=fixture`): it returns
   labelled `engine=fixture` results, so a demo can never be mistaken for provider output.

## 4. Running the broker

```bash
# fixture mode (no credentials, deterministic)
BROKER_MODE=fixture \
BROKER_FIXTURES_DIR=tests/fixtures \
python3 -m uvicorn app.main:create_app --factory --app-dir services/speech-broker \
        --host 127.0.0.1 --port 8080 --no-access-log

# cloud mode refuses to boot without: BROKER_AUTH_STORE=table, AZURE_TABLES_ENDPOINT,
# a token key (AZURE_KEY_VAULT_URI via managed identity, or BROKER_TOKEN_KEY_B64),
# and it answers 503 cloud.not_configured for uploads until provider keys exist.
```

Container: `services/speech-broker/Dockerfile`, one warm replica, `westeurope`.
`--no-access-log` is deliberate: request paths must never carry identifiers.

## 5. Open gates

| Gate | Blocks | Where recorded |
|---|---|---|
| Azure AI Speech resource, `westeurope`, standard realtime | any real ASR claim | `smoke-evidence.json → cloud.missingProvisioning[0]`; ADR §11.1 |
| Azure AI Translator resource, `westeurope`, `api-eur` access | any real MT claim | idem §11.2 |
| Azure Table Storage `speechauth` + managed identity roles | cloud mode boot | §11.3 |
| Key Vault secrets (`azure-speech-key`, `azure-translator-key`, `speech-broker-token-key`) | cloud providers configured | §11.4 |
| Apple team id, App Attest entitlement, Root CA bundle | `/v1/session` in production (`auth.attest_unavailable`) | §11.5 |
| Physical iPhone 13+ / iOS 17+ | every client timing claim | §11.6 |
| Consented non-personal provider smoke, both directions | provider evidence | §11.7 |
| Container runtime for an image build | image verification | `docs/EVIDENCE.md §5` |

When the first four exist, the same smoke harness can be pointed at a deployed broker by
adding a live transport mode; until then the harness is in-process and fixture-only and
says so in its own artifact.

## 6. What QC can assert today (and what it cannot)

Assertable now, from a clean checkout: contract/implementation drift in both directions,
turn invariants (one active turn, one final per stage, partials never translated, fencing,
caps), the error registry's HTTP/close-code mapping, App Attest challenge/counter semantics
with the fixture verifier, MT deadline/retry policy, Translator request shape and error
classification, log hygiene, and fixture determinism.

Not assertable here: any Azure response, App Attest against Apple, Table Storage/Key Vault
behaviour, container build, or iPhone latency. A PASS on this bundle therefore means
*"contract-ready"*, not *"provider- or device-ready"*.
