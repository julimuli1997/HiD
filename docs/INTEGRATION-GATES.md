# Integration gates — what this repository does **not** contain

Each row is something the app needs that is not in this source tree. None of them is
faked: the code either refuses to run the affected path or reports the substitute in
diagnostics, so a green test run here can never be mistaken for a working cloud turn.

| # | Gate | Missing artifact | What the code does today | What it needs |
|---|---|---|---|---|
| 1 | **WebRTC VAD (mode 2)** | the C library from `webrtc-audio-processing` | `EnergyVAD` (RMS gate) is used and its `identifier` is `energy-rms-substitute` | vendor the C sources (BSD-3) with SHA-256 records, or an SPM binary target pinned by checksum; then swap `AudioCapture.classifier` |
| 2 | **whisper.cpp + `ggml-base-q5_1.bin`** | runtime + model (~140 MB), ADR §10 pins vendor-origin artifacts | a local ASR gap is reported as a failed turn with the source kept (ADR §4 rule 5 forbids promoting a partial) | vendor both with recorded digests + MIT/model licences in `THIRD-PARTY-NOTICES`; then implement `LocalASR` behind the same seam |
| 3 | **Google ML Kit `GoogleMLKit/Translate 8.0.0`** | CocoaPods dependency + hu/de model packs | `AppState.packs` stays `.notInstalled`, so `offlinePairAvailable == false` and the typed affordance is hidden exactly as spec §8.2 requires | add the pod, report pack presence into `packsChanged`, gate on Wi-Fi downloads |
| 4 | **Credential, origin and signing — personal sideload** (App Attest removed 2026-11-24) | an owner-issued static bearer token, the approved HTTPS origin, and an unlocked login keychain on the signing host | the app carries **no** Apple capability (`Hid.entitlements` is an empty `<dict/>`); `BrokerBaseURL` is the `*.invalid` placeholder and the origin is entered on the device; with no token in the device-only Keychain, `bearerToken()` throws `BrokerTokenError.absent`, which `BrokerError.code(for:)` maps to `auth.unauthorized` → the turn fails closed with the F1 service-failure card and the source kept. No unauthenticated retry, no session minting, no plaintext fallback | provision the token and origin on the device (see gate #4 decision record below), then sign/install on a host whose login keychain is unlocked. A *signed* install, a launch and every on-device number stay open (rows 6–7) and release QC `t_73f156fd` must not be treated as passed |
| 5 | **Azure Speech / Translator / Table Storage / Key Vault** | resources in `westeurope` + managed identity roles | `BrokerBaseURL` points at `*.not-provisioned.invalid`, so `BrokerConfiguration.isConfigured == false` and every cloud call throws `notConfigured` | follow the pipeline bundle `t_cec4ab1b` `docs/HANDOFF.md` §5 and ADR §11.1–11.4 |
| 6 | **A Mac with Xcode** | the toolchain (ADR §10 pins Xcode 26.2) | **compile-verified on this digest**: `xcodegen generate` clean; unsigned simulator build and unsigned `generic/platform=iOS` build both `BUILD SUCCEEDED` with 0 errors and 0 compiler warnings (Xcode 27.2 / iOS 27.2 SDK); the `DEVELOPMENT_TEAM=MGUHXFAC67 -allowProvisioningUpdates` device build compiles, links and creates the provisioning profile, then fails at `CodeSign` with `errSecInternalComponent` (host login keychain, reproduced for any binary). Evidence: `evidence/ios-build/` | unlock the login keychain for the signing session, then re-run the device build in `README.md`; the Xcode 26.2 pin itself is unverified (27.2 was the only toolchain available) |
| 7 | **Physical iPhone 13+ (iOS 17+)** | the device | every latency number in ADR §6 stays an **open gate**; nothing in `evidence/` measures a device. The owner's iPhone 17 (iOS 27.2, UDID `00000000-0000000000000000`) is paired and is the intended target | install + launch via `xcrun devicectl` on the installed build and run the smoke procedure in `docs/EVIDENCE.md` §5, recording p50/p95 per ADR §6 |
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

## What is *not* a gate

- The wire contract, error registry and limits: vendored from the broker and enforced by a
  bidirectional drift test.
- Turn state, fencing, playback gating, timings, VAD *policy*, copy deck, diagnostics:
  fully implemented and tested in `HidCore`.
- The broker itself: it exists in `t_cec4ab1b` and is contract-QC'd by `t_c671027c`; this
  repo consumes it and does not re-implement it.
