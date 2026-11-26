# ADR-001 — Hungarian ↔ German real-time speech translation (speech-v1)

> **Hosting superseded — 2026-11-26.** §2's *"one stateless Python 3.12/FastAPI broker on Azure
> Container Apps (West Europe, one warm replica)"*, §11.3 (Table Storage + managed identity) and
> §11.4 (Key Vault secrets) are **withdrawn**. Hosting is decided in
> [`0002-home-hosting.md`](0002-home-hosting.md): the existing broker as a systemd **user**
> service on the owner's host, loopback only, published to the owner's tailnet by
> `tailscale serve`, one static bearer token verified by digest, provider keys in a 0600 env
> file. Azure AI Speech and Translator remain the providers (§3, §11.1–§11.2) — only *where the
> broker runs* changed. Operate it with [`../RUNBOOK-DEPLOYMENT.md`](../RUNBOOK-DEPLOYMENT.md).
> Everything else below (contract, deadlines, privacy, error registry, build pins,
> personal-sideload auth in §11.5) is unchanged and still authoritative.

- **Status:** Accepted for the broker/contract baseline. **Release scope of this candidate:
  personal sideload** on the owner's own iPhone 17 with a free Personal Team — no App Store
  distribution, no paid enrolment, no Apple capability (§11.5, owner override of 2026-11-24).
- **Date:** 2026-11-24
- **Supersedes:** none
- **Scope of this document:** the reusable speech pipeline (broker contract, client
  adapter contract, test vectors). The iPhone product repo, Conversation/Settings
  screens, AVFoundation capture/playback UI and the app build belong to the app lane.
- **Source:** board ADR-001 (`t_360d2bef`, comment 112) plus the clarifications
  recorded there (auth storage separation, build pins). This file is the durable,
  self-contained copy plus the implementation decisions taken while building the broker.

---

## 1. Context

Two people share one iPhone to talk Hungarian ↔ German in person. Each turn is spoken
by one person in one direction; the other person reads and/or hears the translation.
Requirements that drove every decision below: sub-second feedback while speaking,
bounded and predictable failure modes, no dependency on a language detector being
right, and a privacy story that a normal user can understand.

Constraints that are real and not negotiable in v1:

- iPhone-only, iOS 17+, reference device iPhone 13; foreground only.
- Hungarian is the weak spot for on-device ASR: Apple's on-device recognition is
  runtime-dependent and not dependable for `hu-HU`, so the online path uses a cloud
  realtime recognizer and Local mode uses a bundled model.
- The broker may not store conversation content; abuse control still needs state, so
  the *auth* registry is persisted separately from anything conversational.
- No paid Apple Developer account is available: this candidate ships as a **personal
  sideload** on the owner's own iPhone, signed by a free Personal Team. That team can
  provision no Apple capability at all, so the app carries no entitlement and does not use
  App Attest; it authenticates with a static bearer token the owner provisions on the device
  (§11.5, owner override of 2026-11-24).

## 2. Decision

> **Superseded for hosting only (2026-11-26) by [ADR-002](0002-home-hosting.md).** The broker
> below runs as a systemd **user** service on the owner's own host, not on Container Apps. Read
> the rest of this section as the broker/contract decision, not as a deployment plan.

**Native SwiftUI iPhone app + one stateless Python 3.12/FastAPI broker on Azure
Container Apps (West Europe, one warm replica).**

| Concern | Decision |
|---|---|
| Client | SwiftUI, iOS 17+, `IPHONEOS_DEPLOYMENT_TARGET=17.0`, Xcode 26.2, Swift 6 language mode |
| Audio client-side | AVAudioSession + AVAudioEngine + AVAudioConverter → 16 kHz mono PCM16 LE, WebRTC VAD mode 2 on 20 ms/640 B frames |
| Transport | `URLSessionWebSocketTask` to `WSS /v1/conversation` |
| Turn ownership | One actor owns turn state; one active turn per connection; manual direction per turn |
| Broker runtime | Python 3.12, FastAPI/uvicorn, stateless for conversation content, one warm replica |
| ASR | Azure AI Speech SDK **standard realtime push stream** in `westeurope`, explicit `hu-HU`/`de-DE` |
| MT | Azure AI Translator Text **v3 general**, `https://api-eur.cognitive.microsofttranslator.com/translate?api-version=3.0`, West Europe resource, explicit `hu→de`/`de→hu` |
| TTS | Client-first: installed Apple voice for the exact target locale. Broker fallback: Azure realtime `hu-HU-NoemiNeural` / `de-DE-KatjaNeural` |
| Offline ASR | Bundled whisper.cpp multilingual `ggml-base-q5_1.bin`, explicit `hu`/`de`, final-only |
| Offline MT | Google ML Kit `GoogleMLKit/Translate` 8.0.0, explicit `hu`/`de`, opt-in model packs |
| Auth | **Static bearer token**, personal-sideload scope: one opaque token per install, provisioned on the device by the owner, kept device-only in the Keychain and sent as `Authorization: Bearer …` on the WSS upgrade and the protected POSTs. No session minting, no App Attest (§11.5) |
| Auth state | none client-side beyond the Keychain item; a static token is a capability, not a session, so the broker keeps no per-device counter for this client. The App Attest registry rows described in §5 are legacy for this candidate |
| Conversation state | none (no audio, transcript, translation or token ever persisted) |

## 3. Provider matrix and fallback order

> **Superseded — 2026-11-26 by [ADR-003](0003-free-self-hosted-local-pipeline.md).** Every provider
> named in this section (Azure AI Speech, Azure AI Translator, Azure realtime TTS) is **withdrawn**.
> The owner decision of 2026-11-26 replaces them with local, free engines: CPU `faster-whisper` on
> the broker and a direct Apache-2.0 OPUS-MT pair, with playback on the installed Apple voice.
> There is no cloud fallback and no cloud TTS. Read ADR-003 §3–§5 for what is actually used and §10
> for the measured quality limits. The *rules* this section was written to serve — one final per
> stage, partials never translated, no partial promotion on failure — remain in force (ADR-001 §4).

### ASR

Primary: Azure Speech standard realtime, `westeurope`, push stream. Rationale: interim
`Recognizing` callbacks give the source partial the UI needs, `hu-HU` quality is
materially better than on-device options, and push streams match the client's bounded
PCM buffer exactly.

Fallback: bundled whisper.cpp multilingual `ggml-base-q5_1.bin` (not `.en`), transcription
mode, explicit `hu`/`de`. Decode happens **after End** over the bounded turn buffer, so
local ASR produces **final-only** output — no fake partials. If the model is missing or
too slow, ask for typed source text instead.

Not chosen: Apple Speech on-device (availability and Hungarian quality vary by OS/device
and cannot be relied on), any cloud ASR with a custom endpoint or long-audio API
(unbounded retention surface), always-on streaming (privacy and battery).

### MT

Primary: Azure Translator v3 general neural, Europe endpoint, explicit `from`/`to`.
The Europe endpoint may process within West Europe or France Central; that is documented
and accepted (no global endpoint, no cross-region retry).

Fallback: Google ML Kit on-device translate, explicit `hu`/`de`; non-English pairs use an
English intermediary, so results are labelled `local/degraded` and never mixed with cloud
output in the same turn. If a pack is missing, keep the source or typed text.

Not chosen: Apple Translation (not a v1 dependency), pivoting Hungarian through English in
the cloud (quality/latency cost for no benefit).

### TTS

Primary: an installed `AVSpeechSynthesisVoice` whose language **exactly** matches the
target locale. Local-first removes a whole network leg for speech that can already be
rendered on-device.

Fallback: the same broker, `POST /v1/synthesize`, Azure realtime prebuilt voices
`hu-HU-NoemiNeural` / `de-DE-KatjaNeural`, final translated text only, 16 kHz mono PCM.
If no matching local voice exists and the fallback fails, show translated text with a
manual Retry. Never substitute a wrong-language voice.

## 4. Turn lifecycle and data path

```
User taps "Magyar" (hu→de) or "Deutsch" (de→hu)  →  direction locked for this turn
   │
   ├─ capture: AVAudioEngine tap → AVAudioConverter → 16 kHz mono PCM16 LE
   │     VAD (WebRTC mode 2): open on 3 voiced frames of the last 5 (60 ms),
   │     200 ms pre-roll ring buffer started at Start, end on 360 ms trailing silence
   │
   ├─ WSS /v1/conversation: start(turnId, direction) → ready
   │     ordered binary frames, exactly 640 B (20 ms) each
   │     asr.partial (mutable) …                     ← display only, never translated
   │     end(reason=stop|vad)  → one asr.final → at most one mt.final
   │
   └─ playback: local Apple voice for the exact target locale, otherwise
        POST /v1/synthesize with the final translated text
```

Rules that are enforced by tests in this bundle:

1. **One active turn** per connection; a second `start` is refused (`turn.in_progress`).
2. **Manual direction only.** No automatic language identification, no code switching, no
   guessed rerouting: a wrong direction means cancel + restart (`cancel(reason=direction_change)`).
3. **Partials are display-only.** `asr.partial` never reaches MT or TTS; only the single
   committed `asr.final` is translated.
4. **Exactly one logical final per stage.** At End the confirmed segments are joined in
   audio order into one `asr.final`; MT runs once and emits one `mt.final`.
5. **No partial promotion on failure.** If the ASR final misses its deadline the turn is
   marked local; the client decodes its in-RAM PCM instead of promoting a partial.
6. **Fencing.** Provider callbacks carry a turn epoch; anything that arrives after
   cancel/finish is dropped, never emitted.
7. **No capture/playback overlap.** Mic is disarmed before playback and re-armed no
   earlier than 250 ms after output completes; autoplay is off by default.
8. **No cloud replay.** A partially processed speech turn is never re-uploaded; a failed
   turn continues from the client buffer (local) or is dropped.

## 5. Wire contract (speech-v1)

Machine-readable, in this bundle:

- `contracts/speech-v1.openapi.yaml` — REST surface, error shape, voices, regions.
- `contracts/speech-v1.events.json` — WSS frames (client control, server events) and the
  transport limits as data.
- `contracts/speech-v1.errors.json` — the closed error registry (code → stage, HTTP
  status, close code, retryability, static message).
- `contracts/speech-v1.client-adapter.md` — the iOS-side adapter contract and test vectors.

### Session and auth (personal-sideload profile, owner override of 2026-11-24)

1. **No session endpoint is used.** The client never calls `POST /v1/session` or
   `POST /v1/session/challenge` and never mints a token. The published contract still
   documents the App Attest handshake for clients that have a capability to provision; this
   client is not one of them (`contracts/speech-v1.client-adapter.md` §2 records the
   profile).
2. **One static token per install.** The owner obtains it out of band from the broker they
   operate and enters it once in the app's Settings; it is written to a
   `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` Keychain item scoped to
   `com.hid.translator.Hid`. It is never compiled in, never in `Info.plist`, never in
   `MANIFEST.sha256`, never in `UserDefaults`, never re-displayed and never logged — the
   only consumer is the `Authorization` header, and the value is redacted in every
   description.
3. **Header only.** `Authorization: Bearer …` on the WSS upgrade and on `/v1/translate` and
   `/v1/synthesize`. Never in a query string, never in a redirect: the client refuses HTTP
   redirects outright so a credential cannot be replayed to another origin.
4. **Origin is owner-entered too.** `BrokerBaseURL` ships as the `*.invalid` placeholder; a
   real origin is entered on the device and must be a bare `https://host[:port]` with no
   embedded credentials, path, query or fragment. ATS stays at `NSAllowsArbitraryLoads=false`.
5. **Fail closed, no retry.** Missing token, unusable token, non-HTTPS origin or a refused
   credential (`401`/`403`, any `auth.*` code) ends the cloud attempt for that session with a
   visible error state (`auth.unauthorized` / `cloud.not_configured` → the F1 service-failure
   card; the source text is kept). There is no unauthenticated retry, no re-authentication
   loop, no plaintext fallback and no automatic replay of an interrupted turn. The owner
   re-provisions in Settings to try again.
6. **No provider credential in the app, and no conversation content at rest.** Unchanged from
   §5.5 of the original design: the broker holds the Azure credentials; the device holds only
   this one token.

### Conversation sockets

- `WSS /v1/conversation`, `Authorization: Bearer <token>` at handshake. A bad/absent token
  is denied **before** upgrade with HTTP 401/403 and a JSON error body.
- Client text frames: `start` (turnId, seq, direction, 16 kHz, `pcm_s16le`, mono),
  `end` (reason `stop|vad`), `cancel` (reason `user|direction_change|background|route_change|overflow`).
- Client binary frames: exactly **640 bytes** = 20 ms of 16 kHz mono PCM16 LE, in
  recording order, only while a turn is open. Turn cap **640 000 bytes (20 s) including
  pre-roll**.
- Server events: `ready`, `asr.partial`, `asr.final`, `mt.final`, `error`. Server `seq`
  is monotonic per connection starting at 1; every event carries its `turnId`.

### Typed and fallback REST paths

- `POST /v1/translate` — typed source text (or a committed final), same explicit pair,
  1 s budget, `2000` character cap.
- `POST /v1/synthesize` — fallback only, final translated text, `1000` character cap,
  returns raw 16 kHz mono PCM16 LE with `X-Speech-Voice` / `X-Speech-First-Frame-Ms`.

## 6. Deadlines and latency budget

| Stage | Budget | Enforcement |
|---|---|---|
| Socket start / reconnect (`ready`) | ≤ 2 s | broker: provider open under a 2 s deadline; client: reconnect policy |
| ASR final after `end` | **1.5 s** | broker `asyncio.wait_for` around the provider flush |
| MT | **1 s** | one retry, **transient connection failures only**, 200 ms backoff, inside the same 1 s |
| TTS first audio frame (cloud fallback) | **900 ms** | adapter event + hard cap; late audio is discarded, text shown instead |
| Client: no speech | 5 s → back to Ready | client |
| Client: send queue | 400 ms ceiling → switch to local | client (never silently drop, never defer-upload) |

Targets from ADR-001, **warm reference iPhone 13**, 2–8 s turns, ≥30 usable turns per
direction, failures reported separately:

| Metric | p50 | p95 |
|---|---|---|
| Service RTT (broker round trip, warm) | ≤ 80 ms | — |
| Voice onset → first non-empty rendered partial | ≤ 650 ms | ≤ 1100 ms |
| Last voiced frame → first audible translated output (autoplay enabled) | ≤ 1700 ms | ≤ 2600 ms |

p50 allocation for the third row: 360 ms endpointing + 440 ms ASR final/return +
350 ms MT/return + 550 ms TTS startup/playout including route scheduling.

**Metric definitions.** Same monotonic device clock origin for all timestamps. "First
audible" is measured by synchronized audio capture or loopback, not by request start.
Auto-`end` turns are attributed to the timestamp of the last voiced frame. With autoplay
disabled, report endpoint → Play-ready (p95 ≤ 2.05 s) and Play tap → audible
(p95 ≤ 550 ms with a local voice installed) as separate metrics. Cold start, cloud TTS
fallback and shaped poor networks are reported separately and never pooled into the warm
percentiles. Local (whisper.cpp) turns produce final-only output and are timed on a
different path, not as "first partial".

**What this bundle may and may not claim.** The broker smoke run measures *broker-side
fixture timing only*. It does **not** measure any of the three rows above: those need a
physical iPhone 13 with real Azure Speech/Translator. Fixture numbers are never quoted as
device or provider latency.

## 7. Failures and error classification

Client action is driven exclusively by the stable code (closed registry), never by parsing
messages:

| Situation | Code(s) | Client action |
|---|---|---|
| Transport/session failed, reconnect > 2 s | `auth.*`, `cloud.*`, close 4401/4402 | mark turn local, decode in-RAM PCM |
| ASR final timeout / provider unavailable | `asr.timeout`, `asr.provider_unavailable` | local decode; do not promote partials |
| No speech | `asr.no_speech` | back to Ready, nothing translated |
| MT timeout / unavailable | `mt.timeout`, `mt.provider_unavailable`, `mt.transient_retry_exhausted` | local ML Kit packs, else keep source/typed text |
| MT credentials rejected | `mt.unauthorized` | stop using cloud for this session, local path |
| Rate/quota | `limit.rate`, `mt.quota_exceeded`, `asr.quota_exceeded` | back off per `Retry-After`; new turn only |
| TTS fallback failed | `tts.first_frame_timeout`, `tts.provider_unavailable` | show translated text, manual Retry |
| Client protocol bug | `pcm.*`, `ws.*`, `turn.*` | fix the client; the turn is aborted, not retried |
| Server fault | `internal.error` (close 1011) | local path |

401/403 end cloud use for the session: there is no re-authentication, no unauthenticated
retry and no automatic replay — the owner re-provisions the token in Settings. 429 requires
new-turn backoff. 5xx and disconnects fall back to local. Empty or silent turns are never
translated. Audio already sent may already have left the device; returning online applies
only to the next turn.

## 8. Privacy, consent and retention

- **Two separate consents.** iOS microphone permission is not consent to upload. The app
  shows a session-local, companion-aware disclosure that explicitly names
  Microsoft (Azure Speech + Translator, West Europe) and offers **Local mode** without
  that permission ("Don't send").
- **Consent is checked before the first byte.** Without consent the broker is never
  called; only on-device paths run. Local mode has **no content egress**; ML Kit model
  downloads and SDK telemetry are disclosed separately.
- **What leaves the device (Cloud mode, per turn):** VAD-released PCM → broker → Azure
  Speech; the single final source text → Translator (or typed source directly); the final
  translated text → Azure TTS only on fallback.
- **What is stored:** nothing conversational, on device or in the broker. Session
  transcript and translated text live in RAM and are cleared on End session, consent
  withdrawal or background. Audio buffers are cleared on turn result or cancel.
- **Diagnostics:** broker logs contain only coarse metadata (event names, turn ids, byte
  counts, stage codes, durations). Request/payload capture, transcript logging and
  provider audio logging are disabled; only coarse latency, disposition and error code
  may be retained at most 7 days. No voiceprints, no custom endpoints, no long-audio APIs.
- **Transport:** HTTPS/WSS with ATS, HTTPS-only origins (a cleartext origin is refused at
  configuration time); server TLS 1.2+ (Container Apps ingress); one static per-install
  bearer token stored device-only, never forwarded on a redirect; rate/concurrency ceilings;
  server-side provider credentials in Key Vault via managed identity — never in the app.
- **Provider-side handling:** Microsoft documents no content at-rest for real-time Speech,
  text translation and realtime prebuilt TTS; Google documents ML Kit as on-device with
  model downloads. Actual service configuration, vendor terms and the disclosure/DPA must
  be re-checked before public distribution.

## 9. Broker implementation decisions (this bundle)

1. **Two modes, no middle ground.** `BROKER_MODE=fixture|cloud` is mandatory. Fixture
   mode wires deterministic fakes (labelled `engine=fixture`), an in-memory auth store and
   the documented fixture verifier. Cloud mode refuses to boot without a token key source
   and a Table Storage endpoint, refuses `BROKER_ALLOW_FAKE_PROVIDERS=1`, and returns
   `cloud.not_configured` for uploads while provider credentials are missing. There is no
   code path where a fake can answer production traffic.
2. **One error registry.** `app/errors.py` and `contracts/speech-v1.errors.json` are kept
   identical by a drift test in both directions; the WSS error enum and the OpenAPI error
   schemas are generated from the same list.
3. **The MT retry lives in the stage, not the provider.** `app/mt.py` owns the 1 s deadline
   and the single 200 ms transient retry, so the cloud adapter stays a pure
   request/classify function and the fixture fakes get identical retry semantics. Time
   spent before an attempt is charged to the same deadline.
4. **Logging is an allowlist, twice.** `log_event` only accepts metadata field names and
   scalar values; a logging filter re-checks every record before rendering. A test drives a
   full conversation and asserts no transcript, token or PCM appears in any record.
5. **Audio identity is verified, not assumed.** In fixture mode the fake ASR identifies a
   stream by the SHA-256 of its first 0.25 s and verifies the full-stream hash at End, so a
   mismatched fixture is a hard `asr.bad_audio` instead of a silently wrong transcript.
6. **Credential verification fails closed (broker side).** The broker this client talks to
   refuses every request whose `Authorization` header is absent or is not the token issued
   for this install: `401` with a JSON body (`auth.unauthorized`) before the WSS upgrade and
   on both protected POSTs, no fallback route, no query-string token, no redirect that keeps
   the header. Because the token is static, "expired" is not a reachable state for this
   client; a rotation is a new token provisioned by the owner. The App Attest verifier that
   earlier revisions of this section described (Root CA bundle, assertion counter) is **not**
   part of this candidate and is not a claim this bundle makes.

## 10. Build pins

| Component | Pin |
|---|---|
| Xcode / Swift | Xcode 26.2, Swift 6 language mode, `IPHONEOS_DEPLOYMENT_TARGET=17.0` (Apple's support table — <https://developer.apple.com/xcode/system-requirements> — lists macOS Sequoia 15.6 through Tahoe 26.x for this Xcode and iOS 15+ device support; report the actual Mac/device OS and toolchain in the app evidence) |
| Device floor | iOS 17+, reference iPhone 13 (`iPhone13,2`) |
| ML Kit | `GoogleMLKit/Translate 8.0.0`, locked `Podfile`/`Podfile.lock`; packs downloaded on explicit user request (Wi-Fi by default) |
| whisper.cpp | vendor-origin artifacts with **SHA-256 digests recorded in the app repo** for both the runtime and `ggml-base-q5_1.bin`; retain `whisper.cpp`'s MIT license text and the model card/license from the vendor origin (Hugging Face `ggerganov/whisper.cpp`) in the app's third-party notices; no re-hosted or re-quantised model |
| Broker | Python 3.12.x, `fastapi==0.133.1`, `uvicorn[standard]==0.54.0`, `pydantic==2.14.1`, `httpx==0.28.1`, `websockets==15.0.1`, `cryptography==50.0.2`, `cbor2==5.7.1` |
| Broker cloud extras | `azure-cognitiveservices-speech==1.53.1`, `azure-data-tables==12.7.0`, `azure-identity==1.27.0`, `azure-keyvault-secrets==4.12.0` |
| Test/smoke | `pytest==8.4.2`, `jsonschema==4.26.0`, `PyYAML==6.0.2` |

Resolved versions for the run in this bundle are recorded in
`docs/evidence/smoke-evidence.json` (`versions`, `fixtureDigest`). The Xcode baseline is a
local-candidate pin, not a claim of App Store submission readiness.

## 11. Gates (must be closed before any "works with Azure/iPhone" claim)

1. Azure AI Speech resource in `westeurope` (standard realtime, no custom endpoint).
2. Azure AI Translator resource in `westeurope` with access to the `api-eur` endpoint.
3. ~~Azure Table Storage table for the auth registry in `westeurope` + managed identity roles.~~
   — **withdrawn 2026-11-26 by [ADR-002](0002-home-hosting.md)**: `personal` mode keeps auth
   state in memory and refuses to boot with `BROKER_AUTH_STORE=table`.
4. ~~Key Vault secrets `azure-speech-key`, `azure-translator-key`, `speech-broker-token-key`.~~
   — **withdrawn 2026-11-26 by [ADR-002](0002-home-hosting.md)**: provider keys live in
   `~/.config/hid-broker/env` (0600) on the host, behind `BROKER_ALLOW_ENV_SECRETS=1`; there is
   no token key at all, because nothing is minted.
5. **Signing and credential provisioning — personal-sideload scope.** This gate replaces the
   former "Apple Developer team + App Attest entitlement + Root CA bundle" gate. **Owner
   decision of 2026-11-24 21:39:12 UTC** (author `desktop`, kanban `t_73f156fd` comment
   **156**; machine-readable copy attached to `t_5711d156` as `OVERRIDE-t_5711d156.txt`)
   revokes "option 3" (`t_af57fa5a`) for this candidate. Quoted verbatim, with one marked
   elision (the elided sentence names the removed client symbol, and the shipped tree must
   not contain it — see the note below):

   > Owner Decision & Architecture Override (Superseding Option 3 / t_af57fa5a)
   > As the project owner, I am updating the release scope: this app is strictly for personal
   > sideloading on my own physical iPhone 17 (UDID: 00000000-0000000000000000), not for App
   > Store distribution or multi-user production deployment.
   > Effective immediately, Option 3 is revoked and replaced with the following directives:
   > Remove App Attest (QCD-01): Strip
   > com.apple.developer.devicecheck.appattest-environment from Sources/HidApp/Hid.entitlements
   > (or use an empty entitlements file) so the target builds and signs cleanly with my free
   > Personal Team (MGUHXFAC67).
   > Replace App Attest Handshake (QCD-02 / G6): ›one sentence elided — it names the removed
   > App Attest client call, and `grep` for that symbol must return zero in this artifact‹
   > Instead, support direct/on-device execution or simple static bearer-token authentication
   > via local configuration.
   > Update ADR-001 & QC Gates: Update docs/adr/0001-speech-translation.md,
   > docs/INTEGRATION-GATES.md, and the QC acceptance criteria to reflect personal-device
   > signing (DEVELOPMENT_TEAM=MGUHXFAC67 with -allowProvisioningUpdates) without App Attest.
   > Next Actions:
   > dev-jobs: Produce a new candidate digest with App Attest stripped and BrokerSession.swift
   > updated so xcodebuild succeeds for id=00000000-0000000000000000 using team MGUHXFAC67.
   > quality-control: Once that new digest lands, install it onto the paired iPhone 17 via
   > xcrun devicectl and run the on-device accuracy, latency, recovery, and privacy audit
   > against the actual running app.

   What this gate now requires — and what it explicitly does **not** claim:

   - `Sources/HidApp/Hid.entitlements` is an empty `<dict/>`. The DeviceCheck App Attest
     entitlement, the App Attest client flow and its `UserDefaults["hid.attest.keyId"]`
     install state are removed from the tree, not disabled behind a flag.
   - Authentication is the static bearer token of §5. Nothing is minted, nothing is bundled,
     nothing is committed; the token is entered on the device and lives only in a
     device-only Keychain item.
   - Signing: free Personal Team `MGUHXFAC67`, `DEVELOPMENT_TEAM` supplied on the command line
     only (never committed to the repo), `-allowProvisioningUpdates`.
   - **Verified by QC** (reuse, not re-derived here): with the entitlement removed, that
     Personal Team *does* provision `com.hid.translator.Hid` — profile
     `iOS Team Provisioning Profile: com.hid.translator.Hid`, `application-identifier
     MGUHXFAC67.com.hid.translator.Hid`, one provisioned device (the owner's UDID),
     `ExpirationDate 2026-12-01`, `get-task-allow=true`, no App Attest entitlement.
   - **Still open, and not closed by this decision:** a *signed* install and launch (the
     signing host's login keychain was unavailable to the SSH session at the time of
     writing), any on-device accuracy/latency/recovery/egress evidence, and a reachable
     broker (gates 5*–7 below). Release QC `t_73f156fd` remains **not passed**.
   - The canonical, versioned ADR/gate text is owned by the delivery lane (`t_00587293`);
     this section is the reconciled view of the candidate that ships it.

   *Historical note.* The withdrawn option-3 text ("defer physical-device QC and keep App
   Attest intact") is deliberately not repeated here: it described an entitlement this build
   no longer carries and would contradict the code. The superseding decision above is the
   dated record.

5b. **Broker origin and server side.** A reachable broker with Azure Speech + Translator
   (`westeurope`) must exist and must accept this client's static token. The origin is
   owner-entered on the device (§5.4); the shipped `Info.plist` keeps the
   `speech-broker.not-provisioned.invalid` placeholder, so an unprovisioned build cannot
   upload. Provisioning the host is the delivery lane's gate (`t_a6632a52` → `t_d2985b9b`),
   not an app-repo artifact, and no hostname or token is invented here.
6. A physical iPhone 13+ on iOS 17+ for every client-side timing claim.
7. Real provider smoke with a consented, non-personal script in both directions.

Until (1)–(5), (5b) and the device gates (6)–(7) exist the broker is fixture-only, and every
artifact in this bundle says so.

## 12. Consequences

**Positive.** Bounded, measurable turn behaviour; one authoritative contract for both
sides; failures named once and handled once; no conversation content at rest anywhere;
the offline path is a first-class citizen rather than an afterthought.

**Negative / accepted costs.** Two providers plus two local engines to keep pinned; the
Translation Europe endpoint may process outside West Europe; ML Kit's English pivot costs
quality for hu↔de; whisper.cpp costs battery and produces final-only output; the static
bearer token is a long-lived capability rather than a per-session proof, so its compromise
window is bounded only by rotation — accepted for a single-owner personal sideload and
documented in §11.5 (rotation = re-provision in Settings).

**Rejected alternatives.** A web/PWA client (no reliable background audio session, no
platform-held credential), a dual-device design (out of scope for MVP), always-on streaming (privacy,
battery, and it makes the one-turn mental model impossible), partial-promotion on failure
(silently wrong translations), and a broker that falls back to fakes when credentials are
missing (unfalsifiable "success").

## 13. References

Azure Speech locales/voices/regions/audio input, Translator languages/EU routing, Speech &
Translator & TTS data handling pages, ML Kit language support + iOS downloads + terms,
whisper.cpp repository and `ggml-base-q5_1.bin`, Apple `AVSpeechSynthesisVoice` docs and
the Xcode system-requirements table. URLs are listed in the board ADR (`t_360d2bef`,
comment 112); provider capabilities there are documented, not verified by this bundle.
