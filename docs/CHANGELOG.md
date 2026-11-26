# Changelog — Híd

Notable changes to the **documents that decide things**. Product code changes are described in
the commit log; this file exists so a reader can tell which statement was true when, and which
document supersedes which.

Format: newest first. Each entry names the files, the decision behind the change, and what it
supersedes.

## 2026-11-26 — Conversation screen rebuilt as a chat window (`DESIGN-CHAT-WINDOW.md`)

**What changed:** the conversation is a Messages-style thread — one bubble per turn, speaker A
left in grey, speaker B right in blue, tail on the outer bottom corner, translation 18 pt first,
original 14 pt below a 1 pt hairline, replay disc in the bubble's corner. Settings became a list
of one-line destinations and the broker address/token form moved to its own pushed screen.

- **`Sources/HidApp/Theme.swift`** — `--bgThread`, bubble fills/inks/hairline/control, ghost
  tokens, bubble geometry (`bubbleMaxWidth` 300, radius 20, tail 8 × 16, 6 pt tail corner).
  The sent blue is `#0B6FD4` (**4.95 : 1** with white), not iMessage's `#0B84FF` (**3.65 : 1**),
  which fails the §12.5 floor.
- **`Sources/HidApp/ConversationView.swift`** — `BubbleShape`, `TurnBubbleView`, `ReplayControl`,
  `TypingDots`; the pair chip moved from the leading toolbar slot to the centred title.
- **`Sources/HidApp/SettingsView.swift`** — one-line rows, single value column, `BrokerSettingsView`,
  `SettingsRow`; `PrivacyView` unchanged in copy.
- **`Sources/HidApp/DockView.swift`** — dock follows the new surface (panel-filled talk buttons,
  panel capture/playback cards); structure and hit areas unchanged.
- **Supersedes** the *renderings* (not the behaviour or copy) of spec §5.2, §6.1, §6.2 and §10;
  each now carries a pointer to `docs/DESIGN-CHAT-WINDOW.md`. Rejected structures (reply-quote,
  subtitle) stay in `docs/design/chat-window/frames/alt-*.png` as the record of the choice.

**Not verified here:** SwiftUI has no Linux compiler; `swiftc -parse` and
`tools/check_app_static.py` pass, and `swift test` is red only on the pre-existing
`ContractConformanceTests.testEveryRegistryAttributeMatches` drift.

## 2026-11-26 — Local ASR + MT implemented and deployed (`t_8e2144ac`)

**What changed:** the broker runs the free self-hosted engines in-process on `your-host`. No cloud
provider, no key, no egress. The client contract is unchanged except for values it already ignores.

- **`app/providers/local_asr.py`** — faster-whisper `base` int8, `cpu_threads=2`, `beam_size=5`,
  `vad_filter=False`, locale `initial_prompt`, decoding from a raw `float32` array (never PyAV).
  One decode at a time; one segment per turn; **no `asr.partial`**; cancel discards the buffer *and*
  the decode result; missing/incomplete/failed model is `asr.provider_unavailable`.
- **`app/providers/local_mt.py`** — direct Apache-2.0 OPUS-MT pair in CT2 int8, both directions
  resident; the source sentence is closed with `</s>` (the loop-degeneration defect) and
  `decoder_start_token: <pad>` is validated at load; failures are `mt.provider_unavailable`.
- **`app/config.py`** — `HID_ASR_MODEL`/`HID_MT_DIR` select the local stack in `personal` mode only;
  a half-configured cache, a non-personal mode or an out-of-range thread count refuses to boot;
  `asrFinalDeadlineMs` becomes 3000 **from one value** (advertised == enforced == `/v1/healthz`);
  `max_concurrent_turns=1`; legacy cloud keys are counted, never read.
- **`app/providers/registry.py`** — `NoTTS` (`providers.tts = "none"`) and `mode = "local"`;
  `tts_enabled` so `/v1/synthesize` closes with the existing `422 tts.voice_unavailable`.
- **`app/api.py`** — `healthz` gains `local` (readiness/detail/threads/directions) and `legacy`
  (count + `used: false`); synthesize short-circuits before any provider call.
- **`app/main.py`** — request bodies over 32 KiB (or chunked, i.e. unbounded) are refused with the
  stable `422 request.invalid` **before** they are buffered, because the body is read before the
  bearer is verified. Startup names the local stack and the ignored-key count.
- **`app/obs.py`** — `threads` and `samples` joined the payload-free allowlist (they were being
  dropped, which made healthy lines look like redactor bugs).
- **contracts/** — `providerMode` gains `"local"`; `asrFinalDeadlineMs` becomes `enum [1500, 3000]`;
  `transport.limits.asrFinalDeadlineMsLocal` documents the deployment value; the `asr.timeout`
  message no longer hard-codes "1.5 s". **No new event type, no new error code.**
- **`broker/deploy/hid-broker.service`** — local-engine env, `MemoryMax=1G`, `CPUQuota=200%`,
  `TasksMax=64`, `Restart=always`, `UnsetEnvironment=SSH_AUTH_SOCK GPG_AGENT_INFO`,
  `HF_HUB_OFFLINE=1`. **`broker/deploy/local_stack_probe.py`** — the live acceptance probe.
- **`broker/tests/fixtures/local/`** — the three synthetic 16 kHz fixtures the real-model tests and
  the live probe use, with their digests pinned.

**Deployed state:** `asr: local:faster-whisper/base-int8`, `mt: local:opus-mt/hu-de+de-hu-int8`,
`tts: none`, `asrFinal: 3000`. Live: hu→de 1.66–1.76 s, de→hu 1.35–1.36 s, peak 498 MiB (cap 1 GiB).
Rollback is documented and the env file was not modified. Details, digests and limitations:
[`LOCAL-STACK-EVIDENCE.md`](LOCAL-STACK-EVIDENCE.md).

**Not closed by this entry:** ADR-003 §10 (the hu→de quality tradeoff is the owner's call), the
client's partial-free-ASR change (`t_2c30250d`), any device evidence, and release QC.

## 2026-11-26 — Client works with a partial-free local ASR (`t_2c30250d`)

**What changed:** the three client deltas `SPEECH-V1-LOCAL-DELTA.md` §2, §4 and §5 require before a
local broker can serve a turn. No wire event, error code, auth, transport, PCM framing or turn
ordering changed.

- **`Turn.hasContent` is no longer text-only** (`Sources/HidCore/Turn.swift`,
  `ConversationMachine.swift`, `Actions.swift`, `AudioCapture.swift`, `AppModel.swift`). Local
  full-turn ASR emits no `asr.partial`, so "the server produced text" was false for a whole
  utterance: the 3 s hint fired over live speech, Stop took the B6 *nothing heard* path, and the
  broker's real `asr.final` was dropped as stale. Content is now `text || voiced frames the
  client's own `VADGate` released for upload` — a frame count, never placeholder text. The
  ≥3-of-5-frame (60 ms) threshold stays in `VADGate.openVotes`; the machine carries no second
  copy of it. New diagnostic `capture.voiced` (count only, no content).
- **Consent copy names the owner's server** (`Sources/HidApp/Sheets.swift`). Both languages said
  the recording "is processed by the translation service"; they now say it is processed on your
  own server and that no external translation service is used, with one English chrome sentence
  naming that server. Rationale-before-system-prompt, "mic permission is not consent" and
  Continue/Not now are unchanged; `SPEC-GAPS` g1 is untouched — no third button.
- **No local voice is text, not a cloud voice** (`Playback.swift`, `BrokerSession.swift`,
  `ConversationView.swift`, `Turn.swift`, `CopyDeck.swift`). `SpeechPlayer` lost its broker
  fallback (`/v1/synthesize` → `422 tts.voice_unavailable`; the client-side `synthesize()` call and
  `synthesizeURL` are gone). A missing exact-locale voice now reports `.voiceUnavailable`: the
  turn moves to F2 — not `failed` — keeps the translation on screen and shows *iOS Settings →
  Accessibility → Spoken Content → Voices* in the chrome language, naming the target language by
  its endonym. `exactVoice` still refuses near-miss locales (`de-AT` ≠ `de-DE`).
- **The card shows its listening state** while the source line is empty and capture is running,
  and says the transcript arrives when you stop (`CopyDeck.listeningWithoutTranscript`).

**Tests:** 109 → 129, all green (`evidence/tdd/10-local-delta-GREEN.log`). The failing-first run is
`evidence/tdd/09-local-delta-RED.log` (55 failures, including the exact shipped-app failure: B6
gap, phase `.incomplete`, `asr.final` dropped as stale). `python3 tools/check_app_static.py` →
0 problems; `python3 tools/generate_contracts.py --check` → clean; `MANIFEST.sha256` regenerated;
every `Sources/HidApp/*.swift` passes `swiftc -parse` (syntax only).

**Not verified — no claim is made:** no signed build, no install, no device run, no simulator run
and no latency measurement. `HidApp` needs SwiftUI/AVFoundation, i.e. Xcode on a Mac with an
unlocked login keychain (gate 6); on this host only `HidCore` is compiled. The local broker side
(`t_8e2144ac`) does not exist yet, so no end-to-end turn was observed. `contracts/speech-v1.client-
adapter.md` TV-15 still describes the Azure synthesis fallback — that row belongs to the contract
delta lane, not to the client.

## 2026-11-26 — Free self-hosted stack: measured, and the provider gates withdrawn (ADR-003)

**What changed:** the owner decided Híd runs with **no external speech provider at all** — no Azure
Speech, no Azure Translator, no paid or metered cloud inference, no cloud TTS fallback. This entry
records the measurement that decision required and the documents that now supersede the provider
half of ADR-001.

- **New:** [`adr/0003-free-self-hosted-local-pipeline.md`](adr/0003-free-self-hosted-local-pipeline.md) —
  local CPU `faster-whisper` ASR + a **direct Apache-2.0** OPUS-MT HU↔DE pair, converted to
  CTranslate2 int8; playback stays on the installed Apple voice. Supersedes ADR-001 §3, §11.1–§11.2
  and the provider-side sentence of §8; closes ADR-002 §6 item 1 as obsolete.
- **New:** [`BENCHMARK-LOCAL-STACK.md`](BENCHMARK-LOCAL-STACK.md) +
  [`evidence/local-benchmark.json`](evidence/local-benchmark.json) +
  `evidence/benchmark-scripts/` — 10 synthetic fixtures, 10 ASR configurations, both MT engines in
  both directions, combined-service cost, and the verbatim transcripts. Peak RSS, p50/p95 and WER
  per configuration, with model digests and licences.
- **New:** [`SPEECH-V1-LOCAL-DELTA.md`](SPEECH-V1-LOCAL-DELTA.md) — what local engines change in the
  wire contract: no `asr.partial` (**and the shipped client discards every turn without one**, so a
  client change is mandatory), `asrFinalDeadlineMs` 1 500 → 3 000, synthesis closed with
  `tts.voice_unavailable`, consent copy corrected, concurrency 1.
- **New:** [`RUNBOOK-LOCAL-STACK.md`](RUNBOOK-LOCAL-STACK.md) — cache layout and disk bound, install,
  the two Marian conversion defects that must not ship, service limits, rollback.
- **Changed:** `INTEGRATION-GATES.md` gate 5a is **withdrawn** (no Azure resource, no key), gate 2
  (on-device whisper.cpp) is marked superseded for v1, and gates 5a′/5c′ now track the local model
  artefacts instead. `INDEX.md` carries the new decision and the headline finding. ADR-001 §3 and
  ADR-002 §1.5/§6.1 carry superseded banners instead of silently wrong text.

**What the measurement says** (this is the point of the entry): German→Hungarian is usable at
~1.0 s (`tiny`) / ~1.6 s (`base`) per turn; **Hungarian→German is not usable at interactive
latency** — every model that fits the latency budget mangles Hungarian enough that the translation
is wrong (50 % WER with `base`+prompt, 68.8 % with `tiny`), and the model that gets Hungarian right
(`small`) needs 5.2–13.5 s per turn and >1 GiB. The direct Apache-2.0 pair beats the named
LibreTranslate/Argos stack on licence, memory (151 MiB vs 1.17 GiB plus a 5.8 GiB venv) and quality,
**but that substitution deviates from the owner's named target and is therefore an open owner
decision** (ADR-003 §10), not a silent choice.

**Not changed:** no broker code, no unit, no service restart, no `tailscale serve`, no Azure
resource touched (none exists), no model installed on a live path, no credential anywhere. The
running service is untouched and still reports `providers: unconfigured`. No release approval is
implied and no device evidence exists.

**Evidence commit:** `7145f96` (`7145f962a3fdfefa974ebe533054fc3d1856e370`) introduced ADR-003, the
benchmark, the contract delta, the runbook and the machine-readable evidence; the pin line itself
ships in the following commit.

## 2026-11-26 — Broker completed and deployed on the tailnet (`e278667`)

**What changed:** the host-side blocker the previous entry handed off is fixed, and the deployment
is now reachable at its documented origin.

- `personal` mode reads provider keys from the process environment again (the resolver defaulted
  to an empty mapping, so the env file was never consulted). Still double-gated by
  `BROKER_ALLOW_ENV_SECRETS=1`, never a fixture fallback. Proven on the deployed service with
  dummy keys (`providers=azure/azure/azure`), then the keys were removed again.
- Exact-path routing: `redirect_slashes=False`. Starlette's automatic slash redirect answered with
  an absolute `Location` built from the request URL — `http://…` behind the TLS terminator, which
  the app's ATS rule rejects. Unknown paths, including trailing-slash variants, are a plain 404.
- `+9` tests (183 passed / 2 skipped): env keys present/absent/partial/double-opt-in,
  digest-rotation revocation, WSS denial codes, connection-ceiling release, per-identity rate
  limit, no slash redirect. A session-wide fixture keeps ambient `AZURE_*` variables from turning
  the cloud "refused without credentials" tests into real provider calls.
- Deployment: unit restarted into `e278667` (three controlled restarts, each health-checked);
  `tailscale serve --bg --https=443 http://127.0.0.1:8090` published the origin tailnet-only;
  `ws_probe.py` and the endpoint matrix (`acceptance_probe.py`) PASS over HTTPS/WSS.

| File | Change |
|---|---|
| `docs/DEPLOYMENT-INVENTORY.md` | pin `e278667`; exposure, health, evidence and non-verified sections updated |
| `docs/RUNBOOK-DEPLOYMENT.md` | §1 pin, §3 probe over the published origin, §6.1 rewritten as a fix record, §7 publication done, §11 suite count |
| `docs/adr/0002-home-hosting.md` | §3 verified state, §6 open items |
| `docs/CHANGELOG.md` | this entry |

**Still open, unchanged in kind:** the two provider keys are empty (owner action, West Europe),
the real-provider turn is unproven by definition, and no iPhone-side evidence exists (`your-phone`
offline). Host readiness ≠ provider readiness ≠ release approval; independent QC is `t_ef222305`.

## 2026-11-26 — Hosting moved to the owner's host (ADR-002)

**Decision:** the Azure hosting pipeline (Container Apps, Key Vault, managed identity, Table
Storage auth registry) is withdrawn. The existing broker on `your-host` is the deployment:
systemd user unit `hid-broker.service`, loopback `127.0.0.1:8090`, published only to the owner's
tailnet by `tailscale serve`, one static bearer token verified by digest, provider credentials in
a 0600 env file. Azure AI Speech and Translator stay as external providers; whether their keys
exist is tracked separately from whether the host works.

| File | Change |
|---|---|
| `docs/adr/0002-home-hosting.md` | **new** — ADR-002. Supersedes ADR-001 §2 (hosting sentence, `Broker runtime` row), §11.3, §11.4, §9's Container Apps/Key Vault transport sentence, and gate #5 as written |
| `docs/RUNBOOK-DEPLOYMENT.md` | **new** — verify / lifecycle / token issue+rotate / provider provisioning / tailnet publication / rollback / failure-code table |
| `docs/DEPLOYMENT-INVENTORY.md` | **new** — pinned audit: commit `28bc68f`, clean tree, unit and port, endpoint-auth-status contract, command-level evidence, explicit non-verified list |
| `docs/INDEX.md` | links ADR-002, the runbook and the inventory; status paragraph now states host-vs-provider readiness; **7 broken relative links repaired** (the index is at `docs/`, but its links were written repo-root-relative) |
| `docs/INTEGRATION-GATES.md` | gate #5 split into **5a provider credentials** (still open) and **5b hosting** (decided; nothing to build in the cloud); new "Gate #5" section; "the broker itself" no longer described as an external bundle |
| `docs/CHANGELOG.md` | **new** — this file |
| `broker/deploy/PAUSED.md` | stale blocker corrected: the `sudo tailscale set --operator` step is **already done**; the `personal`-mode env-wiring defect recorded; points at the runbook |
| `broker/docs/adr/0001-speech-translation.md` | superseded-notice banner: hosting (§11.3–§11.4), the third `personal` mode (§9) and the withdrawn App Attest gate (§11.5) |

**Verified while writing this (not assumed):** 174 passed / 2 skipped at `28bc68f`; `/v1/healthz`
= `200 mode=personal attest=not_used providers=unconfigured`; `401 auth.unauthorized` vs
`401 auth.token_invalid` vs `503 cloud.not_configured` for missing / wrong / correct credentials;
both minting endpoints `503 auth.attest_unavailable`; `/openapi.json` `404`; `ws_probe.py` PASS on
loopback; token file ↔ configured digest agreement.

**Found and handed off:** `personal` mode never reads provider keys from the environment
(`app/main.py:64` + `app/secrets.py:42`); filling in the owner's keys would currently change
nothing. Owned by `t_94c39bb7` (test-first), documented in runbook §6.1.

**Not changed:** no code, no unit, no config, no service restart, no `tailscale serve`. The
running service is untouched and still at `28bc68f`. No release approval is implied.

## 2026-11-25 — Deployment parked (`28bc68f`)

`broker/deploy/PAUSED.md` records what runs, what is verified, and the remaining human steps.
`7d48bf8` added `broker/deploy/enable-tailnet.sh`; `d71ef0f` added `BROKER_MODE=personal` with
the static-bearer contract, the deploy files and 24 new tests (150 → 174 passing).

## 2026-11-24 — Personal sideload, App Attest removed

Owner override (author `desktop`, `t_73f156fd` comment 156, 21:39 UTC): App Attest is stripped,
authentication becomes one static bearer token kept device-only in the Keychain, signing moves to
the free Personal Team `MGUHXFAC67`. Reflected in ADR-001 §2 and §11.5 and in gate #4 of
`docs/INTEGRATION-GATES.md`. The Container Apps hosting text was **not** touched by that change —
that is what ADR-002 supersedes.

## 2026-11-24 — Initial import

`docs/INDEX.md`, `docs/EVIDENCE.md`, `docs/INTEGRATION-GATES.md`, `docs/SPEC-GAPS.md`,
`docs/translation-ux-spec.md`, `docs/adr/0001-speech-translation.md` (vendored ADR-001 from the
pipeline bundle `t_cec4ab1b`), `docs/upstream/`, `Sources/`, `Tests/`, `tools/`, `project.yml`.
