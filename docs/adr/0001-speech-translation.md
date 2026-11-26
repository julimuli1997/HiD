# ADR-001 — Hungarian ↔ German real-time speech translation (speech-v1)

- **Status:** Accepted for the broker/contract baseline **and** for the personal-sideload
  profile of this candidate. Provider credentials, the signed install and every device number
  remain open gates (§11); release QC is **NO-GO** (§14). **Hosting was re-decided on
  2026-11-26:** where the broker runs is governed by **ADR-002** (the owner's own host, a
  systemd user service, owner-only Tailscale Serve). This document keeps its decision, its
  version and its anchor numbers — see the amendment note below.
- **Version:** 2.0 (personal-sideload profile). v1 carried no version field — this revision
  introduces one. Identity is `ADR-001` + version + date, not the filename. **There is no
  version bump for the 2026-11-26 hosting reconciliation:** ADR-002 supersedes the hosting
  scope only, so ADR-001 stays at 2.0 and is not renumbered.
- **Date:** 2026-11-24 (v1 also 2026-11-24; this revision supersedes it the same day).
  Hosting reconciled 2026-11-26 against ADR-002.
- **Superseded by (hosting scope only):** **ADR-002 — home hosting (2026-11-26)**, board task
  `t_5ebc2ad3`, canonical docs commit `9918505d708becab61a7f25dec6380b6078b72c2`. Withdrawn by
  it: the Container Apps deployment sentence and `Deployment` row of §2, the Table Storage +
  managed identity gate (§11.3), the Key Vault gate (§11.4), and the "Container Apps ingress /
  Key Vault via a scoped managed identity" wording in §5 and §8. Everything else — providers
  (§3), wire contract (§5), deadlines (§6), error classification (§7), privacy and consent
  (§8), build pins (§10), and the personal-sideload bearer and signing decision (§11.5) —
  remains in force, unchanged.
- **Supersedes:** **v1 — the App Attest release path** (2026-11-24, as shipped in
  `hid-translator-t_db8c3f05`) **and** the revoked **option 3** state ("defer device QC,
  keep App Attest intact", `t_af57fa5a`, reproduced by `t_2f09ed2d`). Option 3 is
  **revoked, not deferred**. Both superseded states are retained in §14 and are not current
  policy anywhere in this document.
- **Decision authority:** owner override on board task `t_73f156fd`, comment 156, author
  `desktop`, **2026-11-24 21:39 UTC**; architecture decision recorded as `t_a6632a52`
  (option 1: West Europe broker + device-Keychain static bearer). Where this document and a
  pre-override gate text disagree, the override governs.
- **Scope of this document:** the reusable speech pipeline (broker contract, client
  adapter contract, test vectors). The iPhone product repo, Conversation/Settings
  screens, AVFoundation capture/playback UI and the app build belong to the app lane.
- **Source:** board ADR-001 (`t_360d2bef`, comment 112) plus the clarifications
  recorded there (auth storage separation, build pins). This file is the durable,
  self-contained copy plus the implementation decisions taken while building the broker,
  revised by the 2026-11-24 owner override and reconciled with ADR-002 on 2026-11-26.

> **Amendment — 2026-11-26: hosting moved to the owner's host (ADR-002).** The broker is not
> deployed to Azure Container Apps. It has no Key Vault, no managed identity and no Table
> Storage registry, and nothing is published to the public internet. It runs as the existing
> systemd **user** unit `hid-broker` on the owner's own host, bound to `127.0.0.1:8090`, and is
> reached from the iPhone only through an owner-only `tailscale serve` HTTPS/WSS origin that
> the owner enters on the device at runtime. §2, §5, §8, §9.1 and §11 below are written in that
> form. The bearer, Keychain, consent, scoring and signing decisions are untouched. Operating
> instructions live in the deployment runbook; the dated host evidence lives in the pinned
> deployment inventory.

---

## 1. Context

Two people share one iPhone to talk Hungarian ↔ German in person. Each turn is spoken
by one person in one direction; the other person reads and/or hears the translation.
Requirements that drove every decision below: sub-second feedback while speaking,
bounded and predictable failure modes, no dependency on a language detector being
right, and a privacy story that a normal user can understand.

Release context of this revision (v2.0). The product is a **personal sideload for one owner
and one device** — not an App Store product, not a multi-user service. Constraints that are
real and not negotiable; the first three are unchanged from v1, the rest are what v2.0
changes:

- iPhone-only, iOS 17+ deployment target, foreground only. The **personal release device is
  the owner's iPhone 17 on iOS 27.2**; the v1 reference device (iPhone 13, iOS 17) is history
  and stays history (§6, §10).
- Hungarian is the weak spot for on-device ASR: Apple's on-device recognition is
  runtime-dependent and not dependable for `hu-HU`, so the online path uses a cloud
  realtime recognizer. The bundled local model is specified (whisper.cpp) but **not
  implemented** in this build — see §8 and gate #2.
- The broker may not store conversation content; abuse control still needs state, so the
  *auth* registry is persisted separately from anything conversational. In personal mode
  there is no per-install identity to register, and therefore no registry row (§5).
- **No paid Apple Developer account is available.** The build is signed by the free Personal
  Team `MGUHXFAC67`, carries **no Apple capability**, and ships as bundle
  `com.hid.translator.Hid`. **App Attest no longer applies to this build**: it is not
  provisioned, not requested and not asserted. Authentication is a static bearer token the
  owner provisions out of band (§5).
- **A token is not device attestation.** A static bearer is a capability: any holder can
  consume the allowed quota, and revocation is a manual act (§5, §12, QCD-10). This is an
  accepted risk for personal sideloading only; it is not presented as equivalent to
  attestation and it justifies no anonymous route.
- **The deployment exists on the owner's own host (ADR-002).** The existing broker runs as
  the systemd user unit `hid-broker`, bound to loopback `127.0.0.1:8090`, and is published only
  to the owner's tailnet by `tailscale serve` (HTTPS/WSS with a publicly trusted certificate;
  no Funnel, no port forward, no LAN listener) — §11.5b. The origin is a **runtime input on the
  device**, never baked into the build or into shipped configuration, and its value is not
  reproduced in this document. What does not exist, and is not claimed here, is a provider
  credential, a signed install or a single device measurement (§11, §14).

## 2. Decision

**Native SwiftUI iPhone app + one stateless Python 3.12/FastAPI broker, hosted as a
systemd user service on the owner's own host and published only to the owner's tailnet by
`tailscale serve` (ADR-002), authenticated by one dedicated static bearer token for this
personal-sideload deployment only.**

| Concern | Decision |
|---|---|
| Release scope | Personal sideload on the **owner's iPhone 17 / iOS 27.2**, bundle `com.hid.translator.Hid`, free Personal Team `MGUHXFAC67`. No App Store distribution, no paid enrolment, no multi-user production deployment |
| Client | SwiftUI, iOS 17+ deployment target, `IPHONEOS_DEPLOYMENT_TARGET=17.0`, Xcode 26.2 pin (§10; the measured run is 27.2, a recorded deviation), Swift 6 language mode |
| Audio client-side | AVAudioSession + AVAudioEngine + AVAudioConverter → 16 kHz mono PCM16 LE, WebRTC VAD mode 2 on 20 ms/640 B frames |
| Transport | `URLSessionWebSocketTask` to `WSS /v1/conversation`, `https://` origins only, ATS unchanged (no exception, no relaxed policy), HTTP redirects refused so a credential cannot be replayed to another origin |
| Turn ownership | One actor owns turn state; one active turn per connection; manual direction per turn |
| Broker runtime | Python 3.12, FastAPI/uvicorn, stateless for conversation content **and for auth state**; `BROKER_MODE=personal`, the explicit third mode — not a relaxed `cloud` |
| Deployment | The existing broker as the systemd **user** unit `hid-broker` on the owner's own host (`enabled` + `Linger=yes`), bound to loopback `127.0.0.1:8090` and published **only** to the owner's tailnet by `tailscale serve` (HTTPS/WSS, `(tailnet only)`) — ADR-002, §11.5b. **No** Container Apps revision, Key Vault, managed identity, Table Storage registry, public Funnel, paid or duplicate hosting |
| Client origin | Entered **at runtime** in Settings on the device; never in the build, `Info.plist`, `project.yml`, a manifest or an evidence file. The hostname is a runtime input, not shipped configuration and not readiness evidence (§11.5b) |
| ASR | Azure AI Speech SDK **standard realtime push stream** in `westeurope`, explicit `hu-HU`/`de-DE` |
| MT | Azure AI Translator Text **v3 general**, `https://api-eur.cognitive.microsofttranslator.com/translate?api-version=3.0`, West Europe resource, explicit `hu→de`/`de→hu`; EU processing in West Europe or France Central, no global endpoint, no cross-region retry |
| TTS | **Installed Apple voice for the exact target locale first.** Broker fallback `POST /v1/synthesize` → Azure realtime `hu-HU-NoemiNeural` / `de-DE-KatjaNeural`, **final translated text only**, after the disclosure/consent of §8 |
| Auth (personal mode — this build) | **One static, dedicated, random ≥256-bit bearer** for this sideload deployment only, entered out of band by the owner on the device, sent in the `Authorization` header on `WSS /v1/conversation` (upgrade), `/v1/translate` and `/v1/synthesize`, validated server-side **before** any provider call or body processing (§5) |
| Auth state (personal mode) | **No auth state server-side.** No per-install registry, no counter, no challenge. The only readable copy of the token is a device-only, write-only Keychain item; the host holds `sha256(token)` only. Rotation is a manual, dated act (§5.5) |
| Auth (historical mode, v1) | Apple App Attest (attest once per install, assert per session) → 10-minute scoped bearer token. **Superseded for this build**, retained unmodified for cloud mode and recorded in §5 and §14 |
| Signing | Free Personal Team `MGUHXFAC67`, `DEVELOPMENT_TEAM` on the command line only, **owner-approved `-allowProvisioningUpdates` from an authorized interactive Mac session**. No capability, no entitlement, no unattended/SSH signature as a substitute |
| Conversation state | none (no audio, transcript, translation or token ever persisted) |

## 3. Provider matrix and fallback order

### ASR

Primary: Azure Speech standard realtime, `westeurope`, push stream. Rationale: interim
`Recognizing` callbacks give the source partial the UI needs, `hu-HU` quality is
materially better than on-device options, and push streams match the client's bounded
PCM buffer exactly.

Fallback: bundled whisper.cpp multilingual `ggml-base-q5_1.bin` (not `.en`), transcription
mode, explicit `hu`/`de`. Decode happens **after End** over the bounded turn buffer, so
local ASR produces **final-only** output — no fake partials. If the model is missing or
too slow, ask for typed source text instead. **Status in this build:** the bundled model is
not present (gate #2), so this fallback is unavailable and must be shown as unavailable, not
simulated (§8).

Not chosen: Apple Speech on-device (availability and Hungarian quality vary by OS/device
and cannot be relied on), any cloud ASR with a custom endpoint or long-audio API
(unbounded retention surface), always-on streaming (privacy and battery).

### MT

Primary: Azure Translator v3 general neural, Europe endpoint (`api-eur`), explicit
`from`/`to`. The Europe endpoint may process within **West Europe or France Central**; that
is documented and accepted (no global endpoint, no cross-region retry). The pair is always
explicit `hu→de` or `de→hu`; no language detector is consulted and no pivot through English
happens in the cloud.

Fallback: Google ML Kit on-device translate, explicit `hu`/`de`; non-English pairs use an
English intermediary, so results are labelled `local/degraded` and never mixed with cloud
output in the same turn. If a pack is missing, keep the source or typed text. **Status in
this build:** the pod and the model packs are not present (gate #3), so this fallback is
unavailable and must be shown as unavailable (§8).

Not chosen: Apple Translation (not a v1 dependency), pivoting Hungarian through English in
the cloud (quality/latency cost for no benefit).

### TTS

Primary: an installed `AVSpeechSynthesisVoice` whose language **exactly** matches the
target locale. Local-first removes a whole network leg for speech that can already be
rendered on-device.

Fallback: the same broker, `POST /v1/synthesize`, Azure realtime prebuilt voices
`hu-HU-NoemiNeural` / `de-DE-KatjaNeural`, **final translated text only**, 16 kHz mono PCM,
and only after the session-local disclosure/consent of §8 has named Azure realtime TTS as a
processor. It never speaks partials and never speaks source text. If no matching local
voice exists and the fallback fails — or consent for the fallback is absent — show translated
text with a manual Retry. Never substitute a wrong-language voice.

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

Two gates wrap these rules and are not optional in this build: **consent precedes the first
byte** — no frame leaves the device before the session-local, companion-aware consent of §8
is granted, and microphone permission alone does not satisfy it — and **capture is manual and
foreground-only** (one turn at a time, no background or always-on streaming). A denied or
revoked consent, a missing token or an unusable origin ends the turn path with an explicit
state; it never starts an upload and never retries one automatically.

## 5. Wire contract (speech-v1)

Machine-readable, in this bundle:

- `contracts/speech-v1.openapi.yaml` — REST surface, error shape, voices, regions.
- `contracts/speech-v1.events.json` — WSS frames (client control, server events) and the
  transport limits as data.
- `contracts/speech-v1.errors.json` — the closed error registry (code → stage, HTTP
  status, close code, retryability, static message).
- `contracts/speech-v1.client-adapter.md` — the iOS-side adapter contract and test vectors.

### Session and auth — personal-sideload profile (this build) and the historical exchange

**The personal-mode contract deviation, stated explicitly.** v2.0 changes *which* auth
exchange this client uses; it does **not** change the historical mode. The App Attest
handshake, its Table Storage registry and the 10-minute scoped token remain specified and
implemented for cloud mode (the historical subsection below) and are retained as superseded
history. This build does not use them, and neither mode's rule set is relaxed to make the
other work.

Personal mode (normative for this candidate):

1. **No session endpoint.** This client never calls `POST /v1/session` or
   `POST /v1/session/challenge` and never mints a token. Both routes are **unavailable** in
   personal mode: a request to them is refused, **never** answered anonymously and **never**
   answered from fixture state. A `200` carrying session or challenge state is forbidden for
   this deployment, and there is no fallback path that turns a refused request into a usable
   session. The deployed personal mode closes both routes with the existing registry code
   `auth.attest_unavailable` and `detail=personal_bearer_only`: a 503 refusal, not a session,
   and not an App Attest requirement on this build.
2. **One static, dedicated, random ≥256-bit bearer.** It is generated for **this sideload
   deployment only**, is not shared with any other client or environment, and is **not
   derived from a device identifier**. The owner obtains it out of band and enters it
   **directly on the device**; a build never contains it.
3. **Device-only, write-only storage.** The single copy is a
   `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` Keychain item scoped to
   `com.hid.translator.Hid`. It is never compiled in, never in `Info.plist`, never in a
   manifest or evidence file, never in `UserDefaults`, never copied through the clipboard,
   never re-displayed after saving and never logged; Settings can replace or clear it.
4. **Header only, three protected surfaces.** `Authorization: Bearer <token>` on the
   `/v1/conversation` **upgrade** and on `/v1/translate` and `/v1/synthesize`. The value is
   validated server-side **before any provider invocation and before any request-body
   processing**, so an unauthenticated request costs an ASR, MT or TTS call nothing. Never a
   query string, never a cookie, never a redirect target: the client refuses HTTP redirects
   so a credential cannot be replayed to another origin.
5. **Rotation.** Replace the token at **30 days** and **immediately** on loss or exposure.
   Rotation means: issue a new token, reload it into the running verifier, and **invalidate
   the old token — including active sockets**, whose connections are closed rather than
   allowed to finish on the old credential. The device is then re-provisioned by the owner.
6. **A token is not device attestation (QCD-10).** Any holder of the token can consume the
   allowed quota; there is no per-install proof, no counter and no hardware binding.
   Mitigations are exactly the ones above plus explicit request-rate, concurrency and
   provider-quota limits **with alerts**, and a hard rule that **no raw request, no header
   and no content** appears in logs or evidence. This risk is accepted for personal
   sideloading; it must not be described as attestation and it authorizes no anonymous route.
7. **Fail closed, no silent recovery.** Missing, malformed, rotated-away or otherwise
   unverifiable credentials yield `auth.unauthorized` (401 / close 4401) or
   `auth.token_invalid` (401 / close 4401) and end cloud use for that session. There is no
   re-authentication loop, no unauthenticated retry, no plaintext or relaxed-ATS fallback, no
   fixture-mode answer and no automatic replay of an interrupted turn. The owner re-provisions
   in Settings to try again.
8. **No new error codes.** Personal mode adds nothing to the closed registry. The **verifier**
   answers exactly `auth.unauthorized` (absent or malformed credential) and
   `auth.token_invalid` (present but not the current token). It never returns
   `auth.token_expired`, `auth.challenge_*`, `auth.store_unavailable` or any `auth.attest_*`
   code: those describe the historical mode and a gate this build does not have. The single
   place a personal deployment emits `auth.attest_unavailable` is the **closed minting route
   itself** (§5.1, `/v1/session{,/challenge}`, `detail=personal_bearer_only`), where it means
   "no minting here", never "prove this device". Adding a code anywhere remains a contract
   change with its own decision, not an implementation detail.

**Historical mode (v1) — unchanged, superseded for this build.** Kept in substance so the
cloud mode that still implements it is not silently redefined:

1. `POST /v1/session/challenge` → single-use challenge, **5 minute** validity, swept on
   every issuance.
2. `POST /v1/session` with `proof.kind=attest` → App Attest **attestation**, accepted **once
   per install**: the key id, public key and counter (0) are registered.
3. `POST /v1/session` with `proof.kind=assertion` → **every later session**: the assertion
   must be fresh (signed over the current challenge) and its counter must strictly
   advance (ETag conditional write; a replay is `auth.attest_counter_replay`).
4. Success mints a **10 minute** bearer token scoped to `conversation`, `translate`,
   `synthesize`. Tokens are sent in the `Authorization` header only — never in a query
   string, never logged.
5. The client private key never leaves App Attest; no provider credentials exist in the app.

In historical mode, Azure Table Storage (West Europe) holds **only**: `challenge` rows (id,
installId, expiresAt, used) and `attest` rows (keyId, public key, counter, installId). No
conversation content, no device identifiers beyond the key id, no tokens. Personal mode writes
no such row: it has no per-install identity to register, and that absence is the deviation.

### Conversation sockets

- `WSS /v1/conversation`, `Authorization: Bearer <token>` at handshake. A bad/absent token
  is denied **before** upgrade with HTTP 401/403 and a JSON error body — in personal mode by
  the static-bearer verifier of §5, on the owner-only tailnet origin of §11.5b (ADR-002) and
  by nothing else.
- Client text frames: `start` (turnId, seq, direction, 16 kHz, `pcm_s16le`, mono),
  `end` (reason `stop|vad`), `cancel` (reason
  `user|direction_change|background|route_change|overflow`).
- Client binary frames: exactly **640 bytes** = 20 ms of 16 kHz mono PCM16 LE, in
  recording order, only while a turn is open. Turn cap **640 000 bytes (20 s) including
  pre-roll**.
- Server events: `ready`, `asr.partial`, `asr.final`, `mt.final`, `error`. Server `seq`
  is monotonic per connection starting at 1; every event carries its `turnId`.
- The token is checked once per connection at the upgrade, and again after any rotation that
  invalidates it (§5.5): an invalidated token closes live sockets rather than letting them
  drain.

### Typed and fallback REST paths

- `POST /v1/translate` — typed source text (or a committed final), same explicit pair,
  1 s budget, `2000` character cap. Bearer required, verified before the body is parsed.
- `POST /v1/synthesize` — fallback only, **final translated text**, `1000` character cap,
  returns raw 16 kHz mono PCM16 LE with `X-Speech-Voice` / `X-Speech-First-Frame-Ms`. Bearer
  required, verified before the body is parsed.

## 6. Deadlines and latency budget

| Stage | Budget | Enforcement |
|---|---|---|
| Socket start / reconnect (`ready`) | ≤ 2 s | broker: provider open under a 2 s deadline; client: reconnect policy |
| ASR final after `end` | **1.5 s** | broker `asyncio.wait_for` around the provider flush |
| MT | **1 s** | one retry, **transient connection failures only**, 200 ms backoff, inside the same 1 s |
| TTS first audio frame (cloud fallback) | **900 ms** | adapter event + hard cap; late audio is discarded, text shown instead |
| Client: no speech | 5 s → back to Ready | client |
| Client: send queue | 400 ms ceiling → switch to local | client (never silently drop, never defer-upload) |

**Historical reference — warm iPhone 13 / iOS 17 (v1 numbering, unchanged, not re-issued).**
These are the v1 targets, kept at this anchor (§6) so older evidence stays interpretable.
They are a **provisional comparison basis only** until the personal reference below is
separately approved with real paired-phone/device data. No verdict moves with them.

Targets from ADR-001, **warm reference iPhone 13**, 2–8 s turns, ≥30 usable turns per
direction, failures reported separately:

| Metric | p50 | p95 |
|---|---|---|
| Service RTT (broker round trip, warm) | ≤ 80 ms | — |
| Voice onset → first non-empty rendered partial | ≤ 650 ms | ≤ 1100 ms |
| Last voiced frame → first audible translated output (autoplay enabled) | ≤ 1700 ms | ≤ 2600 ms |

p50 allocation for the third row: 360 ms endpointing + 440 ms ASR final/return +
350 ms MT/return + 550 ms TTS startup/playout including route scheduling.

**Prospective personal reference — owner iPhone 17 / iOS 27.2.** Declared here, **not
measured**: warm, measured **RTT ≤ 80 ms**, an **installed local voice** for the exact
target locale, and **2–8 s turns**. Nothing in this document assigns the iPhone 17 a number,
a p50, a p95 or a verdict; the set is **UNSCORED** until a signed install produces ≥30
usable turns per direction on that exact device and digest. The v1 numeric budgets above are
**provisional comparison values** for that work, not its acceptance thresholds, and the v1
verdicts are **not transferred** to this device.

**Metric definitions.** Same monotonic device clock origin for all timestamps. "First
audible" is measured by synchronized audio capture or loopback, not by request start.
Auto-`end` turns are attributed to the timestamp of the last voiced frame. With autoplay
disabled, report endpoint → Play-ready (p95 ≤ 2.05 s) and Play tap → audible
(p95 ≤ 550 ms with a local voice installed) as separate metrics. Cold start, cloud TTS
fallback and shaped poor networks are reported separately and never pooled into the warm
percentiles. Local (whisper.cpp) turns produce final-only output and are timed on a
different path, not as "first partial".

**Scoring rule for the frozen QC fixture.** `hu-de-qc-001` **v1.0.0** (`t_1dab01e2`, with
its runbook) is frozen against ADR-001 **v1**: onset→first partial 650/1100 ms,
last-voiced→audible 1700/2600 ms with autoplay **on**, Play-ready p95 2050 ms,
Play→audible p95 550 ms, ≥30 usable turns per direction, RTT ≤ 80 ms, 2–8 s turns. For this
candidate those thresholds do not describe the device or the profile. Therefore: any cell
with a **device or profile deviation**, and any **cold**, **poor-network** or **fallback**
cell for which **no valid threshold** exists, is **UNSCORED — not PASS**. Raw timings and
failures are reported **separately in both directions** (`hu→de` and `de→hu`), never pooled
across directions, devices, networks or cold/warm states. **Accuracy, recovery and privacy
remain mandatory** regardless of timing status: a timing cell may be UNSCORED, an accuracy,
recovery or privacy failure may not be waived.

**What this bundle may and may not claim.** The broker smoke run measures *broker-side
fixture timing only*. It does **not** measure any row above: those need a signed install on
the owner's iPhone 17 with real Azure Speech/Translator. Fixture numbers are never quoted as
device or provider latency, and no number in this document is a device measurement.

## 7. Failures and error classification

Client action is driven exclusively by the stable code (closed registry), never by parsing
messages:

| Situation | Code(s) | Client action |
|---|---|---|
| Transport/session failed, reconnect > 2 s | `auth.*`, `cloud.*`, close 4401/4402 | mark turn local, decode in-RAM PCM |
| Missing / malformed / rotated-away token | `auth.unauthorized`, `auth.token_invalid` (401, close 4401) | end cloud use for the session, keep the source, show the configuration state; owner re-provisions (§5) |
| ASR final timeout / provider unavailable | `asr.timeout`, `asr.provider_unavailable` | local decode; do not promote partials |
| No speech | `asr.no_speech` | back to Ready, nothing translated |
| MT timeout / unavailable | `mt.timeout`, `mt.provider_unavailable`, `mt.transient_retry_exhausted` | local ML Kit packs, else keep source/typed text |
| MT credentials rejected | `mt.unauthorized` | stop using cloud for this session, local path |
| Rate/quota | `limit.rate`, `mt.quota_exceeded`, `asr.quota_exceeded` | back off per `Retry-After`; new turn only |
| TTS fallback failed | `tts.first_frame_timeout`, `tts.provider_unavailable` | show translated text, manual Retry |
| Client protocol bug | `pcm.*`, `ws.*`, `turn.*` | fix the client; the turn is aborted, not retried |
| Server fault | `internal.error` (close 1011) | local path |

401/403 end cloud use for the session: in personal mode there is **no re-attestation** — the
token is static, so recovery is the owner re-provisioning it in Settings, not a client
exchange. 429 requires new-turn backoff. 5xx and disconnects fall back to local. Empty or
silent turns are never translated. **No automated upload or resend** happens after a denial,
a failure or a reconnect: the next turn is a user action. Audio already sent may already
have left the device; returning online applies only to the next turn.

## 8. Privacy, consent and retention

- **Two separate consents — and microphone permission is not upload consent.** iOS microphone
  permission is a capture permission. Before any content leaves the device the app shows a
  **session-local, companion-aware** disclosure: the second speaker is a party to the
  recording, so the disclosure names that, names the **owner-operated broker**, and names
  **Microsoft (Azure Speech + Translator, West Europe or France Central processing)** and
  **Azure realtime TTS** where that fallback is offered. It is re-established for each
  session rather than remembered as a global setting, and denial is a supported end state,
  not an error to route around.
- **Consent is checked before the first byte.** Without consent the broker is never
  called; only on-device paths may run. Where a local path is **not separately implemented
  and verified**, it is **unavailable** and shown with a safe UI state — no "Don't send"
  option is invented, no offline translation is promised, and the open conflict `g1`
  (`docs/SPEC-GAPS.md`) stays open. This is the honest form of v1's "Local mode": whisper.cpp
  is gate #2, ML Kit is gate #3, and speech is online-only in this build.
- **What leaves the device (per turn, after consent):** VAD-released PCM → broker → Azure
  Speech; the single final source text → Translator (or typed source directly); the final
  translated text → Azure TTS only on fallback and only under the disclosure above.
- **What is stored:** nothing conversational, on device or in the broker. Session
  transcript and translated text live in RAM and are cleared on End session, consent
  withdrawal or background. Audio buffers are cleared on turn result or cancel.
- **No analytics.** No telemetry SDK, no usage beacon, no third-party analytics. Diagnostics
  stay content-free and on-device unless the owner exports them deliberately.
- **Diagnostics:** broker logs contain only coarse metadata (event names, turn ids, byte
  counts, stage codes, durations, error codes). Request/payload capture, transcript logging
  and provider audio logging are disabled; only coarse latency, disposition and error code
  may be retained at most 7 days. **No raw request, no headers and no content** — and no
  token — appear in any log, evidence file, screenshot or commit. No voiceprints, no custom
  endpoints, no long-audio APIs.
- **Transport and credentials:** HTTPS/WSS with ATS unchanged — **no HTTP, no relaxed ATS
  exception, no self-signed certificate, no `.invalid` substitute origin, no public Funnel**.
  TLS is terminated by `tailscaled` for the owner-only tailnet origin (ADR-002), so there is no
  public ingress to hold open; the origin is entered at runtime and never baked into the build.
  One static per-deployment token, stored device-only and never sent on a redirect;
  request-rate, concurrency and provider-quota ceilings with alerts; server-side provider
  credentials and the **verifier digest only** (`sha256(token)`, compared with
  `hmac.compare_digest`) in a mode-600 environment file on the owner's host — **no Key Vault,
  no managed identity, no cloud secret store** — and never in the app, the repository, the
  bundle, the manifest or an evidence file.
- **No automated upload or resend** after denial, failure or reconnect; **manual foreground
  capture**, one turn at a time; **autoplay off by default**; no capture/playback overlap.
- **Provider-side handling:** Microsoft documents no content at-rest for real-time Speech,
  text translation and realtime prebuilt TTS; Google documents ML Kit as on-device with
  model downloads. Actual service configuration, vendor terms and the disclosure/DPA must
  be re-checked before any distribution beyond personal sideloading.
- **Residual risk (QCD-10), accepted for this build:** the static bearer is a capability, not
  an authentication proof. Any holder can use the allowed quota, and revocation is manual
  plus time-boxed (30 days). See §12.

## 9. Broker implementation decisions (this bundle)

1. **Three modes, no middle ground.** `BROKER_MODE` is mandatory and has exactly three
   values. `fixture` wires deterministic fakes (labelled `engine=fixture`), an in-memory auth
   store and the documented fixture verifier. `cloud` is the historical contract: it requires a
   token key source and a Table Storage endpoint, refuses `BROKER_ALLOW_FAKE_PROVIDERS=1`,
   mints 10-minute scoped tokens through App Attest, and returns `cloud.not_configured` for
   uploads while provider credentials are missing. `personal` is the explicit third mode this
   deployment uses (ADR-002): one static bearer verified against `BROKER_STATIC_TOKEN_SHA256`
   with `hmac.compare_digest`, no App Attest, no token minting, no Table Storage, no Key Vault —
   and it **refuses to boot** with `AZURE_KEY_VAULT_URI` set, with `BROKER_AUTH_STORE` other
   than `memory`, or with a missing or non-hex digest. The mode and its verifier are
   implemented and live-verified on the owner's host (`t_5ebc2ad3`, `t_94c39bb7`; independent
   QC `t_ef222305`). No mode is a relaxed version of another and there is no code path in any
   mode where a fake can answer production traffic.
2. **One error registry.** `app/errors.py` and `contracts/speech-v1.errors.json` are kept
   identical by a drift test in both directions; the WSS error enum and the OpenAPI error
   schemas are generated from the same list. Personal mode adds no codes (§5.8).
3. **The MT retry lives in the stage, not the provider.** `app/mt.py` owns the 1 s deadline
   and the single 200 ms transient retry, so the cloud adapter stays a pure
   request/classify function and the fixture fakes get identical retry semantics. Time
   spent before an attempt is charged to the same deadline.
4. **Logging is an allowlist, twice.** `log_event` only accepts metadata field names and
   scalar values; a logging filter re-checks every record before rendering. A test drives a
   full conversation and asserts no transcript, token or PCM appears in any record. The same
   rule governs evidence files: coarse metadata only, never a raw request, header or content.
5. **Audio identity is verified, not assumed.** In fixture mode the fake ASR identifies a
   stream by the SHA-256 of its first 0.25 s and verifies the full-stream hash at End, so a
   mismatched fixture is a hard `asr.bad_audio` instead of a silently wrong transcript.
6. **Credential verification fails closed, in both modes.** *Historical mode:* the production
   verifier refuses every attempt with `auth.attest_unavailable` unless the Root CA bundle and
   app identity are provisioned; its assertion path (ECDSA P-256 over
   `authData ‖ clientDataHash`, rpIdHash, counter) is tested with locally generated keys and
   its attestation path with a synthetic certificate chain carrying the nonce extension —
   neither substitutes for Apple-signed material. *Personal mode:* the verifier refuses every
   request whose `Authorization` header is absent, malformed or not the current token, with
   `auth.unauthorized` / `auth.token_invalid` **before** provider or body work, including on
   the upgrade and including sockets still open at rotation. The two behaviours are separate
   code paths; neither is reachable from the other's configuration.

## 10. Build pins

| Component | Pin |
|---|---|
| Xcode / Swift | Xcode 26.2, Swift 6 language mode, `IPHONEOS_DEPLOYMENT_TARGET=17.0` (Apple's support table — <https://developer.apple.com/xcode/system-requirements> — lists macOS Sequoia 15.6 through Tahoe 26.x for this Xcode and iOS 15+ device support; report the actual Mac/device OS and toolchain in the app evidence). The measured compile run used **Xcode 27.2 / iOS 27.2 SDK**: a recorded **deviation** from the pin, not a silent re-pin — moving the pin is a packaging decision (`t_270cb7e6`), not this document's |
| Device floor | iOS 17+ deployment target. Historical reference device **iPhone 13** (`iPhone13,2`, iOS 17). Personal release device **iPhone 17** (`iPhone18,3`, iOS 27.2) |
| Bundle / team | Bundle `com.hid.translator.Hid`; free Personal Team `MGUHXFAC67`; `DEVELOPMENT_TEAM` supplied on the command line only, never committed; owner-approved `-allowProvisioningUpdates` from an authorized interactive Mac session |
| Capabilities | none. The entitlements file is empty and the App Attest entitlement is absent from this build — not disabled behind a flag. App Attest no longer applies to it |
| ML Kit | `GoogleMLKit/Translate 8.0.0`, locked `Podfile`/`Podfile.lock`; packs downloaded on explicit user request (Wi-Fi by default). **Not present in this build** (gate #3) |
| whisper.cpp | vendor-origin artifacts with **SHA-256 digests recorded in the app repo** for both the runtime and `ggml-base-q5_1.bin`; retain `whisper.cpp`'s MIT license text and the model card/license from the vendor origin (Hugging Face `ggerganov/whisper.cpp`) in the app's third-party notices; no re-hosted or re-quantised model. **Not present in this build** (gate #2) |
| Broker | Python 3.12.x, `fastapi==0.133.1`, `uvicorn[standard]==0.54.0`, `pydantic==2.14.1`, `httpx==0.28.1`, `websockets==15.0.1`, `cryptography==50.0.2`, `cbor2==5.7.1` |
| Broker cloud extras | `azure-cognitiveservices-speech==1.53.1`, `azure-data-tables==12.7.0`, `azure-identity==1.27.0`, `azure-keyvault-secrets==4.12.0` |
| Test/smoke | `pytest==8.4.2`, `jsonschema==4.26.0`, `PyYAML==6.0.2` |

Resolved versions for the run in this bundle are recorded in
`docs/evidence/smoke-evidence.json` (`versions`, `fixtureDigest`). The `Broker cloud extras`
row belongs to the historical `cloud` mode; the `personal` deployment needs none of those
packages and reads provider keys from the host environment behind `BROKER_ALLOW_ENV_SECRETS=1`
(ADR-002). The Xcode baseline is a local-candidate pin, not a claim of App Store submission
readiness.

## 11. Gates (must be closed before any "works with Azure/iPhone" claim)

No item below asserts that a key, a signature or a device measurement **exists**. Each is a
requirement with an owner; the status vocabulary and the per-gate evidence/owner table live in
`docs/INTEGRATION-GATES.md` v2.0 (gates #1–#8, with **#5 split into 5a provider credentials and
5b hosting**), which this section must stay consistent with.

1. **Azure AI Speech** resource in `westeurope` (standard realtime, no custom endpoint) — a
   **provider credential** (gate #5a), not hosting. Owner action: create it, then type KEY 1
   into the host's mode-600 environment file by hand. Keys never travel through chat, a task
   comment, a commit or a log.
2. **Azure AI Translator** resource in `westeurope` with access to the `api-eur` endpoint —
   the same provider-credential gate as item 1.
3. **Historical mode only — does not gate this deployment.** The Azure Table Storage auth
   registry plus managed identity roles served the App Attest exchange. ADR-002 withdraws them:
   the personal deployment has no per-install identity to register and keeps auth state in
   memory. They remain a requirement of the `cloud` mode that still implements App Attest.
4. **Withdrawn by ADR-002 — replaced by host-side file protection.** There is no Key Vault and
   no managed identity. The provider keys and the verifier digest (`sha256(token)`, never the
   token) live in a mode-600 environment file on the owner's host, readable only by the service
   account, and reach the app **never** — not through the repository, the bundle, the manifest,
   an evidence file or a log.
5. **Signing and the deployment bearer — personal-sideload scope (this item replaces v1's
   App Attest item; the §11.5 label stays, its meaning changed and recorded in §14).** The
   free Personal Team `MGUHXFAC67` signs bundle `com.hid.translator.Hid` for the owner's
   iPhone 17, with owner-approved `-allowProvisioningUpdates` from an **authorized interactive
   Mac session** — an unattended or SSH session is not a substitute. The build carries no
   Apple capability, so **App Attest no longer applies to it**. The same gate requires the
   static **≥256-bit** bearer of §5 to be issued out of band, stored device-only and verified
   server-side **before** provider or body processing on `/v1/conversation` (upgrade),
   `/v1/translate` and `/v1/synthesize`, with `/v1/session{,/challenge}` unavailable in
   personal mode, never an anonymous or fixture answer, and rotation per §5.5 including live
   sockets. **A token is not device attestation** (QCD-10): any holder can consume the allowed
   quota, which is why the ceilings and alerts of §11.5b are part of this gate. Release QC
   `t_73f156fd` is **not passed** and this gate does not pass it.
5b. **Hosting and ingress — the owner's host (ADR-002).** The existing broker as the systemd
   **user** unit `hid-broker` on the owner's own host (`enabled` + `Linger=yes`), bound to
   loopback `127.0.0.1:8090`, published **only** to the owner's tailnet by `tailscale serve`
   (HTTPS/WSS with a publicly trusted certificate, `(tailnet only)`). The origin is a **runtime
   input** on the device, never shipped configuration; its hostname is not reproduced in this
   document and is not readiness evidence. Rejected as non-substitutes: Azure Container Apps,
   Key Vault, managed identity and a Table Storage registry (**withdrawn — do not build
   them**), a **public Funnel**, a port forward or a `0.0.0.0` bind, a LAN URL with a private CA
   (it would force a relaxed ATS policy), a self-signed certificate, plain **HTTP**, an
   `.invalid` placeholder host, a fixture-mode broker answering a device, any **anonymous**
   conversation route, and a second, paid or duplicate broker host. Explicit limits with
   alerts: request rate per client, concurrent connections and turns, and the provider-quota
   ceilings for Speech, Translator and TTS. **What host evidence proves and what it does
   not:** dated host-side checks (unit state, loopback bind, endpoint/auth matrix, HTTPS health,
   a WSS probe from the host itself) prove the service and the transport on that host. They do
   **not** prove reachability from the phone, a real-provider turn or any device number;
   independent tailnet HTTPS/WSS reachability and provider readiness are separate evidence, and
   neither is claimed here.
6. A physical **owner iPhone 17 on iOS 27.2** (`iPhone18,3`) for every client-side timing
   claim; the v1 iPhone 13 / iOS 17 reference is history (§6).
7. Real provider smoke with a consented, non-personal script in both directions (`hu→de` and
   `de→hu`) through the bearer, with the rate, concurrency and provider-quota alerts of
   §11.5b armed.

Until (1)–(2), (5), (5b) and (6)–(7) exist the broker is fixture-only **for this client**, and
every artifact in this bundle says so. Items (3) and (4) are **not** gates of this deployment:
they were withdrawn with the Azure hosting scope (ADR-002).

**Signing status, stated so it cannot be read as done.** The signed install is **unproven**.
`t_5711d156` reports that the App-Attest-free tree builds, but `codesign` fails for any binary
with `errSecInternalComponent` because the signing host's login keychain is unavailable to the
SSH session — an interactive signing blocker that needs a human at an unlocked Mac. The scoped
probe of 2026-11-26 (`t_a584d915`) reproduced it end to end on the candidate archive: archive
and tree digests verified, `xcodegen`, compile, link and the free-team provisioning profile all
succeed, `codesign` fails, and the phone itself was `unavailable` at measurement time. A
**signed install, a launch and any real-provider turn remain unevidenced**, and no prior result
transfers to a different digest.

## 12. Consequences

**Positive.** Bounded, measurable turn behaviour; one authoritative contract for both
sides; failures named once and handled once; no conversation content at rest anywhere; a
capability-free build that a free Personal Team can actually sign, which removes the
entitlement wall that blocked every device install in v1; one credential with a single
device-only copy, so there is no token-refresh path to get wrong.

**Negative / accepted costs.** A static bearer is a **capability, not attestation** — any
holder can spend the quota, revocation is manual, and rotation at 30 days plus on loss or
exposure is an owner duty, not an automated control (QCD-10). Two providers plus two
(unbuilt) local engines to keep pinned; the Translation Europe endpoint may process outside
West Europe; ML Kit's English pivot costs quality for hu↔de; whisper.cpp costs battery and
produces final-only output. The whole path depends on **one owner-operated host and one
tailnet**: if either is down there is no cloud path and no redundancy, the owner is the
operator, and secrets are protected by file mode on that host rather than by a vault or an HSM
(ADR-002). Every cloud cell stays UNSCORED until a signed install measures it. The App Attest
challenge round trip is gone; the cost is that the deployment cannot distinguish the owner's
device from any other holder of the token.

**Rejected alternatives.** A web/PWA client (no reliable background audio session, no
attestation), a dual-device design (out of scope for MVP), always-on streaming (privacy,
battery, and it makes the one-turn mental model impossible), partial-promotion on failure
(silently wrong translations), a broker that falls back to fakes when credentials are
missing (unfalsifiable "success"), and — specifically for this revision — an anonymous or
fixture-answered conversation route, an `.invalid` or HTTP origin, a relaxed ATS exception,
a self-signed certificate, a token in a query string or redirect, "defer device QC and keep
App Attest" (option 3, revoked), and any wording that presents the static bearer as
equivalent to device attestation.

## 13. References

Azure Speech locales/voices/regions/audio input, Translator languages/EU routing, Speech &
Translator & TTS data handling pages, ML Kit language support + iOS downloads + terms,
whisper.cpp repository and `ggml-base-q5_1.bin`, Apple `AVSpeechSynthesisVoice` docs and
the Xcode system-requirements table. URLs are listed in the board ADR (`t_360d2bef`,
comment 112); provider capabilities there are documented, not verified by this bundle.

Board records for this revision: owner override `t_73f156fd` comment 156 (author `desktop`,
2026-11-24 21:39 UTC); architecture decision `t_a6632a52` (option 1); revoked option 3
`t_af57fa5a` / `t_9083ecc2`; release audit `t_73f156fd` (NO-GO); frozen QC fixture
`hu-de-qc-001` v1.0.0 and runbook from `t_1dab01e2`; reference broker package
`t_cec4ab1b` (vendored, unmodified, still documents the App Attest gate as §11.5);
integrating packaging task `t_270cb7e6`.

Hosting records for the 2026-11-26 amendment: **ADR-002 — home hosting** (`t_5ebc2ad3`,
canonical docs commit `9918505d708becab61a7f25dec6380b6078b72c2`) with the deployment runbook
and the pinned deployment inventory. Dated evidence behind the hosting contract: `t_5ebc2ad3`
(reconciled host audit), `t_94c39bb7` (deployment, provider-key wiring fix `e278667`),
`t_ef222305` (independent service, security and provider-readiness QC, 2026-11-26). Scoped
signing evidence: `t_5711d156` and the 2026-11-26 signing probe `t_a584d915`. None of these is
a release verdict; the documentation digest itself is verified separately.

## 14. Superseded history (retained, not current policy)

Kept so the record stays auditable. Nothing in this section authorizes a build, and no
statement here is a current requirement.

**v1 — the App Attest release path (superseded by v2.0).** Auth was Apple App Attest: attest
once per install, assert per session against `/v1/session{,/challenge}`, 10-minute scoped
bearer, with the key id / public key / counter registry in Azure Table Storage. The free
Personal Team could not provision `devicecheck` at all, so no device install was possible;
`DCAppAttestService.isSupported == false` made `mintToken` throw `notConfigured` and cloud
mode failed closed. **Status: superseded.** Retained as §5's historical subsection and as the
distribution path if one is ever pursued with a paid team; it is not the path of this build,
and the capability is absent from it.

**Option 3 — "defer device QC, keep App Attest intact" (`t_af57fa5a`).** Owner-approved on
`t_9083ecc2`, reproduced by `t_2f09ed2d`. **Status: superseded and revoked** on 2026-11-24
21:39 UTC by the owner override on `t_73f156fd` (author `desktop`, comment 156), replaced by
`t_a6632a52` option 1. Recorded rather than deleted because it was the state on disk between
the two decisions. It is not an alternative this build may fall back to, and its "keep App
Attest intact" premise is the exact position v2.0 overturns.

**QCD history from release audit `t_73f156fd` (QCD-01 … QCD-11).** QCD identifiers are defect
ids of that audit, not a document. None of them is closed by documentation alone.

| ID | Severity | Original finding (v1 audit) | Disposition now |
|---|---|---|---|
| QCD-01 | Blocker | no installable/attestable candidate (device build exit 65, free team) | **revised** — the App Attest capability wall is gone with the capability; the remaining blocker is the signing host keychain (`errSecInternalComponent`), owned by `t_5711d156` and re-proven on 2026-11-26 by `t_a584d915` |
| QCD-02 | Critical | G6 attestation client contract-invalid | **superseded** — the attestation path is out of scope for this build |
| QCD-03 | Blocker | no provisioned broker/verifier → production path unmeasurable | **revised, still open** — hosting closed on 2026-11-26 (ADR-002: unit, loopback bind, tailnet-only origin, digest-only bearer), but the app ships the `*.invalid` placeholder by design and takes the origin at runtime, provider credentials are absent (§11.1–§11.2), and no device measurement exists; accuracy, latency and egress stay unmeasurable until gate #5a and a signed install close |
| QCD-04 | Major | the post-override decision is absent from the shipped docs | **closed** by v2.0 and the 2026-11-26 hosting amendment: the post-override decision and the hosting supersession are in the shipped documents, and INDEX / README / EVIDENCE are reconciled in the same patch. Verification is a fresh QC pass on **this** digest — an earlier sign-off does not transfer |
| QCD-05 | Major | UX oracle not gap-free (B1–B6) | **open** — `docs/SPEC-GAPS.md`; g1 is restated in §8 |
| QCD-06 | Major | preflight tool REWORK | **largely moot** — the App Attest preflight has no subject in this build |
| QCD-07 | Minor | Xcode 27.2 vs pin 26.2; iPhone 17 / iOS 27.2 vs pin iPhone 13 | **open** — visible as the pin/deviation note in §10 and the reference change in §6 |
| QCD-08 | Note | console diagnostics print content-free lines only | informational — kept as a requirement by §8 and §9.4 |
| QCD-09 | — | acoustic-anchor rig needs `ffmpeg` + camera TCC or an operator | **open** — unaffected by this revision |
| QCD-10 | Major (design risk) | a static bearer is a capability, not an authentication proof | **accepted risk** — stated in §5.6, §11.5 and §12; mitigations are out-of-band provisioning, ≥256-bit entropy, three-surface scoping, 30-day/incident rotation and fail-closed verification |
| QCD-11 | — | compile caveat | **closed** by the recorded compile evidence (`docs/EVIDENCE.md` §7) |

**Frozen QC fixture.** `hu-de-qc-001` **v1.0.0** and its runbook (`t_1dab01e2`) are unchanged
and remain bound to v1 thresholds; §6 records how their cells are scored for this candidate
(UNSCORED where no valid threshold applies).

**Release verdict carried forward.** `t_73f156fd` is **NO-GO**. v2.0 supersedes the release
*path*, not the verdict: a signed install, a launch and real authenticated provider turns in
both directions are still required before anything here may be called working.
