# Integration gates — what this repository does **not** contain

Each row is something the app needs that is not **verified working** — missing from this source
tree, or present here but not yet provisioned on the host or the device. None of them is
faked: the code either refuses to run the affected path or reports the substitute in
diagnostics, so a green test run here can never be mistaken for a working cloud turn.

| # | Gate | Missing artifact | What the code does today | What it needs |
|---|---|---|---|---|
| 1 | **WebRTC VAD (mode 2)** | the C library from `webrtc-audio-processing` | `EnergyVAD` (RMS gate) is used and its `identifier` is `energy-rms-substitute` | vendor the C sources (BSD-3) with SHA-256 records, or an SPM binary target pinned by checksum; then swap `AudioCapture.classifier` |
| 2 | **whisper.cpp + `ggml-base-q5_1.bin`** (on-device local ASR — **superseded as the v1 plan by [ADR-003](adr/0003-free-self-hosted-local-pipeline.md)**, which puts CPU `faster-whisper` on the broker instead) | runtime + model (~140 MB), ADR §10 pins vendor-origin artifacts | a local ASR gap is reported as a failed turn with the source kept (ADR §4 rule 5 forbids promoting a partial) | **not needed for v1**: the local engine now lives on the owner's host (gate 5a′). Re-open only if on-device ASR is wanted later; a broker-side recogniser avoids shipping 140 MB into the app |
| 3 | **Google ML Kit `GoogleMLKit/Translate 8.0.0`** | CocoaPods dependency + hu/de model packs | `AppState.packs` stays `.notInstalled`, so `offlinePairAvailable == false` and the typed affordance is hidden exactly as spec §8.2 requires | add the pod, report pack presence into `packsChanged`, gate on Wi-Fi downloads |
| 4 | **Credential, origin and signing — personal sideload** (App Attest removed 2026-11-24) | an owner-issued static bearer token, the approved HTTPS origin, and an unlocked login keychain on the signing host | the app carries **no** Apple capability (`Hid.entitlements` is an empty `<dict/>`); `BrokerBaseURL` is the `*.invalid` placeholder and the origin is entered on the device; with no token in the device-only Keychain, `bearerToken()` throws `BrokerTokenError.absent`, which `BrokerError.code(for:)` maps to `auth.unauthorized` → the turn fails closed with the F1 service-failure card and the source kept. No unauthenticated retry, no session minting, no plaintext fallback | provision the token and origin on the device (see gate #4 decision record below), then sign/install on a host whose login keychain is unlocked. A *signed* install, a launch and every on-device number stay open (rows 6–7) and release QC `t_73f156fd` must not be treated as passed |
| 5a | ~~**Provider credentials — Azure AI Speech + Azure AI Translator**~~ — **WITHDRAWN 2026-11-26 by [ADR-003](adr/0003-free-self-hosted-local-pipeline.md)** | no longer an artefact the project needs | no provider key exists or is read: the broker runs the local engines and `AZURE_*_KEY` are empty placeholders (`healthz.legacy.providerKeysPresent: 0`, `used: false`) | nothing — **do not create Azure resources and do not put a key in `~/.config/hid-broker/env`**. The owner decision of 2026-11-26 removes every external provider |
| 5a′ | **Local model artefacts — ASR** — **CLOSED as deployed 2026-11-26** | installed and wired: `faster-whisper` 1.2.1 + `ctranslate2` 4.9.1 + Whisper `base` int8 (145 217 532 B, `sha256 d01c3014…`, `~/.local/share/hid-models/whisper/base`, `0700`) | `/v1/healthz` reports `asr: local:faster-whisper/base-int8`, `local.asr.ready: true`; a missing file is `asr.provider_unavailable` (proved live) | nothing for the stack. Re-open only if the model is replaced — a change is a documented change (runbook §9) |
| 5c′ | **Local model artefacts — MT (HU↔DE)** — **CLOSED as deployed 2026-11-26** | installed and wired: the direct Apache-2.0 OPUS-MT pair, CT2 int8, `model.bin` `sha256 7f491b29…` / `de150051…` (76 276 035 B each) | `mt: local:opus-mt/hu-de+de-hu-int8`, both directions ready; the source `</s>` and `decoder_start_token: <pad>` regressions are asserted in `tests/test_local_mt.py` and `tests/test_local_integration.py` (real weights) | nothing for the stack. The **quality** limitation (hu→de) is ADR-003 §10, an owner decision, not a gate |
| 5b | **Broker hosting — the owner's host, not a cloud** | nothing missing in this repository: the broker exists, is deployed, running and published to the tailnet | decided by [ADR-002](adr/0002-home-hosting.md): systemd **user** unit `hid-broker` on `your-host`, `127.0.0.1:8090`, published only to the tailnet via `tailscale serve` (`https://your-host.tailnet.ts.net`, `(tailnet only)`, no Funnel). Azure Container Apps, Key Vault, Table Storage and managed identity are **withdrawn requirements** — do not build them | enter `https://your-host.tailnet.ts.net` in Settings on the device. Host evidence: [`./archive/2026-11-26-doc-cap/docs/DEPLOYMENT-INVENTORY.md`](./archive/2026-11-26-doc-cap/docs/DEPLOYMENT-INVENTORY.md) |
| 6 | **A Mac with Xcode** | the toolchain (ADR §10 pins Xcode 26.2) | **compile-verified on this digest**: `xcodegen generate` clean; unsigned simulator build and unsigned `generic/platform=iOS` build both `BUILD SUCCEEDED` with 0 errors and 0 compiler warnings (Xcode 27.2 / iOS 27.2 SDK). **Signing works when the login keychain is unlocked**: two signed device builds of this tree exist (`Apple Development: you@example.com`, team `MGUHXFAC67`; 1.1 (7) CDHash `5f85e612…` 21:01:58Z, 1.1 (8) CDHash `7bdac287…` 21:08:34Z). The same build launched from a **headless SSH session** still fails at `CodeSign` with `errSecInternalComponent` (reproduced 2026-11-26T21:11Z *with* `DEVELOPMENT_TEAM` set), so the gate is the session's keychain state, not the ability to build or sign. Evidence: `evidence/ios-build/`, `docs/EVIDENCE.md` §14 | unlock the login keychain in the session that signs (Aqua session), then re-run the device build in `README.md`; the Xcode 26.2 pin itself is unverified (27.2 was the only toolchain available) |
| 7 | **Physical iPhone 13+ (iOS 17+)** | a **completed** turn: `asr.final` + `mt.final` on the device, and every latency number in ADR §6 | the device is paired and now carries a build that reaches the recogniser. Owner's iPhone 17 (iOS 27.2, UDID `00000000-0000000000000000`). 1.1 (7) was installed and **crashed on the first audio buffer** (SIGTRAP `…220338`/`…220417`, fixed in 1.1 (8)); 1.1 (8) is installed (container `5E928E7E`) and launched 21:11:32Z, and a turn on it reached ASR — `frames: 19`, `samples: 6080`, `asr.local_decoded` 1395.6 ms — with **no** `reason: route_change` anywhere in the 21:05–21:12Z window. That turn ended `asr.no_speech` (the room was silent), so **no `asr.final`/`mt.final` exists yet and no latency number is measured** | one spoken turn per direction (expect `asr.final` + `mt.final`, no `route_change`, no new crash report), then the headphone-pull cancel check; record p50/p95 per ADR §6 |
| 8 | **Consent/local-mode surface** | a design decision, not an artifact | `ConsentState.declined` never starts a speech turn and emits `specGap(.g1)`; no decline button is invented | see `docs/SPEC-GAPS.md` g1 |

## Gate #4 — credential, origin and signing: static bearer, personal sideload

**Decision (owner override, 2026-11-24 21:39:12 UTC).** Author `desktop`, kanban `t_73f156fd`
comment **156**; byte-exact copy attached to `t_5711d156` as `OVERRIDE-t_5711d156.txt`. It
revokes "option 3 — defer physical-device QC and keep App Attest intact" (`t_af57fa5a`) and
sets the scope to **personal sideloading on the owner's own iPhone 17 (UDID
`00000000-0000000000000000`)** signed by the free Personal Team `MGUHXFAC67`. Verbatim
excerpt, with one marked elision (the elided sentence names the removed client symbol, which
must not appear in the shipped tree):

> Effective immediately, Option 3 is revoked and replaced with the following directives:
> Remove App Attest (QCD-01): Strip
> com.apple.developer.devicecheck.appattest-environment from Sources/HidApp/Hid.entitlements
> (or use an empty entitlements file) so the target builds and signs cleanly with my free
> Personal Team (MGUHXFAC67).
> Replace App Attest Handshake (QCD-02 / G6): ›one sentence elided‹ Instead, support
> direct/on-device execution or simple static bearer-token authentication via local
> configuration.
> Update ADR-001 & QC Gates: … reflect personal-device signing (DEVELOPMENT_TEAM=MGUHXFAC67
> with -allowProvisioningUpdates) without App Attest.

**What the code does now.** `Hid.entitlements` is an empty `<dict/>`; the App Attest client,
its key generation and the `hid.attest.keyId` install state are deleted (no flag, no dead
path). Auth is one static bearer token per install: entered by the owner in Settings, written
to a `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` Keychain item, sent as
`Authorization: Bearer …` on the WSS upgrade and both protected POSTs, never in a query
string, never on a redirect (the transport refuses redirects), never in `UserDefaults`, never
in the bundle, never logged. The origin is owner-entered as well and must be a bare
`https://host[:port]`.

**What is still missing, and stays missing here.** The owner has not yet provisioned a token
or a reachable HTTPS origin, and the signing host's login keychain is unavailable to the SSH
session (`errSecInternalComponent`). So: no signed install, no launch, no accuracy, latency,
recovery or egress observation. Release QC `t_73f156fd` **must not be treated as passed** —
compile success, an unsigned build, a provisioning probe, a fixture run or this document are
none of them device evidence.

**Provisioning step (the exact one).** On the iPhone, in **Settings → Cloud**:
1. *Broker address*: paste the approved origin, e.g. `https://<owner-broker-host>` — HTTPS
   only, no path, no query, no credentials in the URL. Saved to `UserDefaults`
   (`hid.broker.origin`), which is non-secret configuration.
2. *Broker token*: paste the raw token once and tap **Save**. It goes straight into the
   Keychain item `service=com.hid.translator.Hid.broker-token`, `account=broker`,
   `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`; the field is cleared immediately and the
   value is never readable again through the UI. **Remove** deletes it.

Neither step starts capture, a stream or playback; both apply to the next turn only. A
`grep` for the token value in the repository, the built bundle, `MANIFEST.sha256` and the
diagnostics stream must return zero — the app has no copy of it other than the Keychain item.

## Gate #5 — hosting and provider credentials are two separate gates

Hosting was re-decided on 2026-11-26: **[ADR-002](adr/0002-home-hosting.md)** supersedes the
Azure Container Apps / Key Vault / managed identity scope that gate #5 used to describe. Nothing
in this repository should be read as asking for a cloud deployment, a vault, a managed identity
or an auth table. The broker runs on the owner's own host.

The two halves fail independently, and the health endpoint keeps them apart:

| | Gate | Currently | What closes it |
|---|---|---|---|
| **Host readiness** | service + credential + transport + turn machine | **satisfied on the host side**: unit running on `127.0.0.1:8090`, static bearer verified (`401`/`401`/`503-not_configured`), `tailscale serve` published the origin (`(tailnet only)`), HTTPS health `200`, and the WSS probe passes against `https://your-host.tailnet.ts.net`. What remains is the *device* half: enter the origin in Settings and observe the phone reaching it | enter the origin in Settings on the device, then hold one synthetic turn. Host evidence: [`./archive/2026-11-26-doc-cap/docs/DEPLOYMENT-INVENTORY.md`](./archive/2026-11-26-doc-cap/docs/DEPLOYMENT-INVENTORY.md) §5.9–§5.11 |
| **Provider readiness** | ~~Azure AI Speech + Azure AI Translator~~ → **local engines, deployed** ([ADR-003](adr/0003-free-self-hosted-local-pipeline.md), [LOCAL-STACK-EVIDENCE](./archive/2026-11-26-doc-cap/docs/LOCAL-STACK-EVIDENCE.md)) | **closed**: `providers` reports `local:faster-whisper/base-int8` / `local:opus-mt/hu-de+de-hu-int8` / `tts: none`, `local.*.ready: true`, and real synthetic HU→DE and DE→HU turns run on the live broker | nothing for the stack. The **quality ceiling is measured** and ADR-003 §10 (Hungarian→German is weak at any latency that fits) remains an owner decision — do not present wiring as quality |

Neither half implies the other. A `200 /v1/healthz` with `mode=personal` proves the host, **not**
translation; a provider key proves nothing about the transport. Do not report one as the other,
and do not ask the owner to paste a key into chat — the file is theirs to edit.

## What is *not* a gate

- The wire contract, error registry and limits: vendored from the broker and enforced by a
  bidirectional drift test.
- Turn state, fencing, playback gating, timings, VAD *policy*, copy deck, diagnostics:
  fully implemented and tested in `HidCore`.
- The broker itself: it is in **this** repository (`broker/services/speech-broker`) and runs as
  `hid-broker.service` on `your-host`; contract-QC'd by `t_c671027c`. This repository does not
  re-implement it, and a second broker must not be built (ADR-002 §5).
