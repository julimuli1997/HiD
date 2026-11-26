# EVIDENCE — what was actually run, and what was not

**Artifact identity:** `hid-translator` source bundle, `hid-translator-t_6e84d048.tar.gz`
(sha256 in the kanban handoff, candidate **1.1 (6)**). Repo root is a git-less snapshot; the
digest is the identity.

---

## §0 — candidate 1.1 (6): the merge of the UX tree and the local-pipeline client delta

This candidate exists because the previous build could not complete **any** turn against the
deployed local broker (audit `t_73f156fd` QCD-101; reproduced independently in `t_f09d4914`). It
is a **merge**, not a cut from one side:

| Source | What came from it |
|---|---|
| `hid-translator-t_2207946a.tar.gz` (1.1 (5), `d0978cbd…`) | the whole UX-v1.2 surface: `SettingsStore`, `BannerDispatch`, `BrokerCredentialItem`, `BrokerSetup`, `CaptionMetrics`, `CopyDeckTable`, `MicrophoneEntry`, `Preferences`, `Surfaces`, `UITests`, and the 188-test baseline |
| `HiD` `main` `c558446` / commit `8fb1726` | `Turn.hasSourceText` + `capturedVoicedFrames`, `Action.captureVoiced`, the VAD-gate wiring in `AppModel`/`AudioCapture`, `CopyDeck.listeningWithoutTranscript`/`noVoiceInstructions`, no broker TTS, and the three test files |
| `HiD` `main` `c558446` (docs) | `adr/0003`, `SPEECH-V1-LOCAL-DELTA.md`, `BENCHMARK-LOCAL-STACK.md`, `LOCAL-STACK-EVIDENCE.md`, `RUNBOOK-LOCAL-STACK.md`, the ADR-003-aware `INTEGRATION-GATES.md`, `docs/evidence/benchmark-scripts/`, and the local benchmark artefacts |

**What this candidate changes beyond a plain port** (each with a test):

1. **`stopTapped` no longer decides "nothing heard" locally.** Only a Stop below 300 ms is
   discarded (`F4`); at or above it the turn is finalized and the **broker** decides
   (`asr.final`, `asr.no_speech`, `pcm.empty`). The old rule additionally required
   `silenceHintVisible`, which a partial-free stage only shows at 3 s — the 1.9 s turn was
   therefore deleted even with the frames fix in place.
2. **`pcm.empty` is "nothing was said", not a protocol error.** Mapped in `RecoveryMap` and
   `BrokerOutcome`; a silent turn ends as `F7`/"Nothing heard", never as "couldn't process" and
   never as a `clientBug` code in the broker journal. No new wire event, no new error code.
3. **The dead cloud-TTS path is removed, not just unused.** `SpeechPlayer.prepareCloud`,
   `playPCM`/`wavContainer`, `BrokerSession.synthesize`, `BrokerConfiguration.synthesizeURL`,
   `Action.cloudPlayTapped`, `Effect.requestCloudSpeech`, `Surfaces.cloudPlayEligible`,
   `Turn.cloudFailure`, `AppState.cloudPlaybackTurnID`, `Timings.cloudPrepareTimeoutMS`, the
   `F2-cloud` card, and the four `T02a` deck rows are gone. A missing exact voice is `F2` with
   `CopyDeck.noVoiceInstructions` (local Settings path only).
4. **The deck no longer names a third party** (`docs/specs/HID-UX-LOCAL-PROVIDER-DELTA-v1.3.md`):
   five rows re-worded, four dropped; `tools/generate_copy_deck.py` applies it and `--check`
   enforces it.

### Executed on the Linux worker (2026-11-26, Swift 6.4.3)

| # | Command | Result |
|---|---|---|
| 1 | `swift test` (whole suite) | **214 tests, 0 failures** |
| 2 | `swift test --filter T73ReleaseProof` **on the 1.1 (5) base** (proof kept out-of-tree) | **RED**: 3 assertions fail (`.rejected`, `sourceText == ""`, `cardNothingHeard`); control passes |
| 3 | `swift test --filter T73ReleaseProof` **on this candidate** | **GREEN: 2/2**, control included |
| 4 | `swift test --filter QCLocalPartialFreeTests` (QC `t_f09d4914`, unmodified) on the base | **RED: 3 tests, 7 failures** |
| 5 | same, on this candidate | **2/3** — see the note below |
| 6 | `swift test --filter QCLocalPartialFreeRouteAwareTests` (same three scenarios, route-correct assertions) | **GREEN: 4/4** |
| 7 | `python3 tools/check_app_static.py` | exit 0, 0 problems |
| 8 | `python3 tools/check_app_static.py --self-test` | **21/21 controls fire** (17 previous + 4 new local-provider controls) |
| 9 | `python3 tools/generate_contracts.py --check` | clean |
| 10 | `python3 tools/generate_copy_deck.py --check` | clean (243 English, 17 paired) |
| 11 | `sha256sum -c MANIFEST.sha256` | every row OK, no self-entry, no uncovered file |
| 12 | `python3 tools/tree_digest.py .` | the tree digest in the handoff, with its recipe |

**Note on row 5.** The third QC probe (`testQCPartialFreeFinalIsStillTranslated`) asserts **one**
client-side `requestTranslation` after `asr.final`. On the route the local pipeline uses
(`translationRoute = .brokerStream`, broker translates inside the stream) the correct count is
**zero**; one request is only correct on the client route (`Retry`, typed). The probe is shipped
unmodified in the evidence bundle and its two other tests pass; the route-aware file asserts both
routes (0 on broker-stream + `mt.final` → `.done`, exactly 1 on `.client`). The probe reported 0 on
1.1 (5) for a different reason — the final was dropped as stale — which is what row 2 measures.

### Not run / not claimed for this digest

* **No signed build, no install, no launch, no device run.** The signing host needs an unlocked
  login keychain in an interactive session (gate #6); the release lane owns it.
* **No compile of `Sources/HidApp` on this host** (no SwiftUI/AVFoundation SDK on Linux). The last
  app-target compile evidence is the 1.1 (5) tree (`evidence/ios-build/`); the files this candidate
  changes in `HidApp` are listed in §0.4 above and must be recompiled before signing.
* **No end-to-end turn against the live broker from this card** (card scope: host-side proof only;
  the broker lane and the device audit own the live path).
* **No accuracy, latency or recovery measurement** — those numbers belong to `t_73f156fd` and stay
  as reported there (NO-GO; QCD-102/103 open).

---

**Scope note (2026-11-26).** This file ships with the documentation patch applied to
`hid-translator-t_db8c3f05.tar.gz`
(`e7560b275a51e35a8bb6249d4eb5251a2e4834eba2e47c1cf5ec9c5066376283`). The run records in
§1–§8 keep the identity string of the package they were originally measured on; the tree they
describe is the one this patch documents. Hosting, provider and signing status were
re-measured on 2026-11-26 and are recorded in §9 — dated facts about the deployment host and
the signing host, **not** device or provider evidence.

**Environment used for every run below**

| | |
|---|---|
| Host | Linux x86_64, Ubuntu 26.04.1, glibc 2.43, 7 GB RAM |
| Swift | **6.2 (swift-6.2-RELEASE)**, `x86_64-unknown-linux-gnu`, from `download.swift.org` `ubuntu2404` build |
| Runtime deps added locally | `libicu74` 74.2-1ubuntu3.1, `libicu70` 70.1-2ubuntu1, `libxml2` 2.9.13+dfsg-1ubuntu0.14 (extracted `.deb`s; the host ships ICU 78/libxml2 16, the toolchain links 74/70/2) |
| Python | 3.14.9 (contract generator only) |
| **Not available** | macOS, Xcode, iOS SDK, SwiftUI compiler, iPhone, Azure resources, Apple Developer team |

Details: `evidence/linux-swift-setup.md`.

---

## 1. Tests — PASS (executed)

```
swift test                                     →  Executed 92 tests, with 0 failures
python3 tools/generate_contracts.py --check    →  generated contract sources are up to date
```

| Suite | Cases | What it pins |
|---|---|---|
| `DirectionTests` | 6 | A = HU→DE, B = DE→HU, no detection, per-line accessibility/pronunciation language |
| `TurnLifecycleTests` | 11 | T1–T14: one turn, direction lock, provisional partials never translated, Stop → one end, committed final translated once, ordering by capture start |
| `FencingAndPlaybackTests` | 16 | T16–T22/T30–T31: user cancel, late results for cancelled/cleared/older turns, playback never creates input, 250 ms guard, background/interruption, network loss and recovery |
| `TimingAndPermissionTests` | 16 | §4.9 thresholds (3 s / 4 s / 12 s / 60 s / 300 ms), §7 permission flow, B2 banner precedence, B6 policy, offline capability gate |
| `VADGateTests` | 10 | TV-01…TV-05: 640 B frames, 3-of-5 debounce, 200 ms pre-roll, **5000 ms** endpoint (owner override of 360 ms), 5 s no-speech, 1000-frame cap |
| `WireCodecTests` | 14 | start/end/cancel frames carry exactly the schema fields, seq strictly increasing, strict event decoding, fence drops duplicates and dead turns |
| `ContractConformanceTests` | 8 | bidirectional drift vs `contracts/*.json` (48 codes, all attributes, all limits, all enums), ADR §7 recovery table |
| `CopyDeckTests` | 12 | §17 strings verbatim, §17.4 forbidden strings absent, gap keys flagged provisional, gap registry ↔ `docs/SPEC-GAPS.md`, diagnostics carry no content |

RED/GREEN transcripts per TDD cycle: `evidence/tdd/*.log` (each cycle has the failing run
before the implementation).

## 2. Contract conformance — PASS (executed)

The Swift side is generated from the broker's own JSON (`tools/generate_contracts.py`) and
re-verified at test time in **both** directions: a code the app knows but the contract does
not, and a code the contract adds that the app lacks, both fail. Transport limits, the WSS
event-type enum, direction/end/cancel enums and each registry row's stage/http/close-code/
retryability/message are compared field by field.

## 3. iOS app target — **compile-verified, not device-verified**

`Sources/HidApp` (SwiftUI views, `AVAudioEngine` capture, `AVSpeechSynthesizer` playback,
`URLSessionWebSocketTask` broker client, and — in this tree — the App Attest client) was **not
compiled on the Linux host that ran §1–§2**: no Xcode, no macOS, no iOS SDK there. It *was*
compiled on a Mac: unsigned simulator and `generic/platform=iOS` builds with Xcode 27.2 /
iOS 27.2 SDK, 0 errors and 0 compiler warnings (§7). A signed device build, an install and a
launch do **not** exist (§9): `codesign` fails while the signing host's login keychain is
unavailable to a non-interactive session.

What that means for the acceptance criteria on the kanban card:

| Acceptance item | Status here |
|---|---|
| Real spoken Hungarian turn → German text + audio | **NOT RUN** — needs iPhone + Azure + macOS |
| Real spoken German turn → Hungarian text + audio | **NOT RUN** — same |
| Visible partial + correct direction indication | state behaviour **tested**; on-screen rendering **untested** |
| Denied permission, network loss mid/next turn recover | state behaviour **tested**; iOS runtime **untested** |
| Playback creates no new turn; cancelled callbacks cannot touch newer turns | **tested** (`FencingAndPlaybackTests`) |
| Real macOS/Xcode clean build | **PASS (compile)** — unsigned simulator build, Xcode 27.2 / iOS 27.2 SDK, 0 errors (§7); signed device build still gated |
| Device latency p50/p95 (ADR §6) | **NOT MEASURED** — no device; no number in this repo is a device latency |

## 4. Not verified, explicitly

- Any Azure Speech/Translator/TTS response: the provider keys on the deployment host are
  **empty**, `/v1/healthz` reports `providers=unconfigured`, and every turn fails closed with
  `503 cloud.not_configured` (gate #5a). No resource, credential or real-provider turn exists.
- App Attest against Apple-signed material (fails closed; nothing asserted). App Attest is also
  **retired for this release scope** — the capability-free, bearer-only client is the
  `t_5711d156` staging delta, not this tree.
- ML Kit packs, whisper.cpp model, WebRTC VAD (all absent — `docs/INTEGRATION-GATES.md`).
- VoiceOver speech output, native permission prompt, audio session behaviour, interruptions
  and route changes on a real device.
- Reachability from the phone: the host-side HTTPS/WSS evidence of §9 is a check the host
  performs against itself, not a device measurement.
- The broker's *behaviour* beyond what §9 records: the contract files are vendored from
  `t_cec4ab1b` and contract-QC'd by `t_c671027c`; the deployed personal-mode service is covered
  by its own dated evidence, not by a run inside this bundle.

## 5. Smoke procedure for whoever has the device (reproducible, not yet run)

1. On macOS with Xcode 26.2 (27.2 was the only toolchain available here): `xcodegen generate`,
   then either the unsigned simulator compile check
   (`-destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO build`) or a
   device build with an explicit `DEVELOPMENT_TEAM=<TEAM_ID>`. Both forms are in `README.md`.
2. Host and credential (gates #4, #5b): the broker runs on the owner's host as the systemd
   user unit `hid-broker` (ADR-002) — do **not** stand up a cloud deployment and do **not**
   provision App Attest. Leave `BrokerBaseURL` at its `*.invalid` placeholder, open
   **Settings → Cloud** on the device and enter the tailnet HTTPS origin and the bearer token.
   Providers (gate #5a) are separate: the owner types KEY 1 of the West Europe Azure AI Speech
   and Translator resources into the host's mode-600 env file and restarts the unit. A host
   health check is neither of those things.
3. Grant the microphone; tap **Magyar**, say *„Jó napot! Hogyan jutok a főpályaudvarra?”*,
   tap Stop. Expect: a partial while speaking, `MAGYAR → DEUTSCH`, then German text;
   tapping ▶ plays German.
4. Tap **Deutsch**, say *„Nehmen Sie die Linie 4 bis Keleti.”*, Stop → Hungarian text + audio.
5. Deny the microphone in iOS Settings → banner + disabled dock, existing turns readable →
   re-enable → banner clears, dock returns.
6. Airplane mode mid-turn → `No connection` inside the card, earlier turns untouched →
   online → next turn works.
7. While audio plays, confirm both talk buttons are **absent** and that no new card appears;
   tap Stop on the playback card and confirm the dock returns to idle.
8. Measure first-partial and voice-end→audible with a synchronized capture, ≥30 turns per
   direction, warm, and report p50/p95 against ADR §6. Do not pool cold start or cloud TTS
   fallback into the warm set.

## 6. Bundle reproducibility — PASS (executed)

The published tarball was extracted into a fresh directory and re-run there:

```
swift files in extraction : 32
swift test                : 92 tests, 0 failures
generate_contracts --check: up to date
check_app_static.py       : no dangling member names
```

`MANIFEST.sha256` in the repo root lists every tracked file and its digest, so the bundle
identity is checkable file by file. The manifest **does not list itself** (a manifest that
contains its own digest can never verify: `sha256sum -c` would always report exactly one
failure), so `sha256sum -c MANIFEST.sha256` finishes with zero failures by construction.

## 7. Compile verification — PASS (executed, t_db8c3f05)

Run on the fresh extraction of **this** bundle, never on an edited tree:

| | |
|---|---|
| Host | MacBook Air, macOS **27.2.1 (26B131)**, arm64 |
| Toolchain | Xcode **27.2 (27B52)**, iOS SDK 27.2, Swift 6.4.2, XcodeGen 2.46.0 |
| Pin deviation | ADR §10 pins Xcode 26.2; 26.2 was not installed. The defects fixed here are source-level (type-shadowing, a missing import, a non-existent modifier, an actor-isolation violation), not toolchain quirks |

```
xcodegen generate
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination 'platform=iOS Simulator,id=13B181DF-34C8-4F14-91B4-0BB123F55B99' \
  CODE_SIGNING_ALLOWED=NO build          →  ** BUILD SUCCEEDED **, 0 errors, 0 warnings
swift test                                →  Executed 92 tests, with 0 failures
python3 tools/generate_contracts.py --check →  generated contract sources are up to date
python3 tools/check_app_static.py          →  no dangling member names
plutil -p Hid.app/PrivacyInfo.xcprivacy   →  UserDefaults / CA92.1 present in the product
xcrun simctl install + launch (iPhone 17 Pro, iOS 26.5 runtime) → launched, empty state and
                                              dock render; screenshot archived in the handoff
```

What was wrong in the previous candidate (all four are compile errors, none is a design
change):

1. `HidCore.Environment` shadowed SwiftUI's `Environment` in the app target → 104 ×
   `'Environment' is ambiguous for type lookup in this context` plus 112 ×
   `type annotation missing in pattern`. Renamed to **`HidRuntimeEnvironment`** (no alias
   is left behind — a typealias would re-create the ambiguity).
2. `AppModel.swift` used `UIAccessibility` behind `#if canImport(UIKit)` without importing
   UIKit → `import UIKit` added under the same condition.
3. `Text.accessibilityLanguage(_:)` does not exist (0 occurrences of
   `accessibilityLanguage` in the iOS 27.2 `SwiftUI.swiftinterface`, and
   `AttributeScopes.AccessibilityAttributes` has no language attribute). The real per-line
   pronunciation-language mechanism is UIKit's
   `NSAttributedString.Key.accessibilitySpeechLanguage`
   (`UIAccessibilitySpeechAttributeLanguage`); the four affected lines now render through
   `PronouncedText` (a `UILabel` representable carrying that attribute with the same font,
   weight, tracking and colour), preserving spec §2.2 / D2 — source line read in the
   source language, translation in the target language.
4. `Task { await broker.onEvent = … }` mutated actor-isolated state from the main actor.
   `BrokerSession` now owns `setEventHandler(_:)`; `onEvent` is `private(set)`. One
   suspension, no lock, the receive loop still awaits the sink outside the property.

Also fixed while in there: `AVAudioSession.recordPermission` (deprecated in iOS 17) →
`AVAudioApplication.shared.recordPermission`, matching the two call sites that already used
the new API.

Two build-configuration defects surfaced only because the recipe was executed end to end:

5. `xcodegen generate` **rewrote** the committed `Sources/HidApp/Info.plist` from the
   `info:` block in `project.yml` — dropping `BrokerBaseURL`, the ATS block,
   `UIRequiredDeviceCapabilities`, `ITSAppUsesNonExemptEncryption` and
   `UIUserInterfaceStyle`, and consequently failing `MANIFEST.sha256` on the *first*
   documented build step. The plist is now referenced through `INFOPLIST_FILE`, the
   `info:` block is gone and `Info.plist` is excluded from the target sources, so
   `xcodegen generate` leaves the tree byte-identical (`MANIFEST_AFTER_BUILD_FAILURES=0`).
6. `TARGETED_DEVICE_FAMILY: "1"` at project level had no effect: XcodeGen writes its own
   target-level default `"1,2"` which wins. Repeated at target level, the product now
   reports `UIDeviceFamily = [1]` — iPhone only, as spec §13.3 requires.

Still **not** run: any signed device build, install or launch on an iPhone, and everything in
§5. The blocker is **not** an Apple capability: the free Personal Team `MGUHXFAC67` provisions
`com.hid.translator.Hid` for the owner's device, but `codesign` fails with
`errSecInternalComponent` because the login keychain is locked to the non-interactive session.
The 2026-11-26 probe (`t_a584d915`) re-proved that end to end and also found the phone
`unavailable` at measurement time.

## 8. What a reviewer with a Mac should do first

1. `swift test` with Xcode 26.2 — the same 92 cases must pass unchanged (the cross-toolchain
   check; both Swift 6.2/Linux and Swift 6.4/macOS are proven).
2. `xcodegen generate` + the unsigned simulator build from `README.md` — must stay at
   `BUILD SUCCEEDED`, 0 errors.
3. Only then install on a device — an **interactive** signing session with an unlocked login
   keychain, team `MGUHXFAC67`, `-allowProvisioningUpdates` — and run §5.

## 9. Hosting, providers and signing — dated 2026-11-26 (not device evidence)

Hosting was re-decided on 2026-11-26 (**ADR-002**, `t_5ebc2ad3`, canonical docs commit
`9918505d`). These are the facts that exist, and the exact scope of each:

| Item | State (2026-11-26) | What it proves |
|---|---|---|
| Broker unit | `hid-broker.service`, systemd **user**, `enabled` + `Linger=yes`, active | the service is installed and starts without a login |
| Bind | `127.0.0.1:8090` only — no `0.0.0.0`, no LAN or internet listener | exposure is structurally loopback |
| Publication | `tailscale serve` HTTPS/WSS for the owner's tailnet, marked `(tailnet only)`, **no Funnel** | nothing is published to the public internet |
| Transport | publicly trusted certificate, TLS verified from the host, plaintext refused | the origin speaks HTTPS/WSS |
| Auth on the host | missing / wrong / correct credential → `401 auth.unauthorized` / `401 auth.token_invalid` / next gate `503 cloud.not_configured`; `/v1/session{,/challenge}` closed (`503 auth.attest_unavailable`, `detail=personal_bearer_only`) | the bearer is checked before any provider work |
| WSS | probe from the host: upgrade denied without and with a wrong token, accepted with the token, turn machine answers `ready` | the socket path works on the host |
| Providers | both Azure keys **empty**; `providers={asr,mt,tts: unconfigured}` | provider readiness is **blocked**, not green |
| Signing | compile, link and the free-team profile succeed; `codesign` → `errSecInternalComponent`; phone `unavailable` | no signed install, no launch, no device number |

**What none of this is.** It is not reachability from the phone, not a real-provider turn and
not a release verdict. The origin is a **runtime input** on the device: its value is not
reproduced in these documents, and a hostname in a chat message is not configuration. Host
readiness ≠ provider readiness ≠ device readiness, and release QC `t_73f156fd` stays **NO-GO**.

## 10. Candidate 1.1 (3) — the v1.2 integration, measured 2026-11-26

This section reports **only** what was actually run for the digest handed to downstream QC. Each
line names the command and its real output; `evidence/linux-checks.log`, `evidence/ios-build/*.log`
and `evidence/ios-build/SUMMARY.log` are the machine-written originals.

### 10.1 Environment

| | |
|---|---|
| Worker | Ubuntu 26.04.1, Swift 6.4.3 (x86_64), Python 3.14.9 |
| Signing host | macOS 27.2.1 (26B131), arm64 MacBook Air (Mac16,12) |
| Xcode | **27.2 (27B52)**, iOS 27.2 SDK (device and simulator) |
| XcodeGen | 2.46.0 |
| Swift on the host | 6.4.2 (swiftlang-6.4.2.1.9) |

The ADR §10 pin is **Xcode 26.2**. 26.2 is not installed on the host, so the measured toolchain is
**27.2** — recorded here as a deviation, not adopted as a new pin (that call belongs to
`t_270cb7e6`).

### 10.2 The model and the deck

```
swift test                                 → Executed 140 tests, with 0 failures
                                             (109 before this integration; the new
                                             V1_2SurfaceTests suite covers the chain, the eight
                                             ranks, the caption and its counted overflow, the
                                             credential-code mapping, revocation → F8, the
                                             no-automatic rules, the atomic store and the address
                                             rules)
python3 tools/generate_contracts.py --check → generated contract sources are up to date
python3 tools/generate_copy_deck.py --check → copy deck up to date (247 English, 17 paired)
python3 tools/check_app_static.py           → 0 problems (AppModel 85 members, Theme 35,
                                             CopyKey 232 cases); 5/5 negative controls still fire
sha256sum -c docs/upstream/SHA256SUMS.txt   → 9/9 OK
sha256sum -c MANIFEST.sha256                → all rows OK, no self-entry (see §10.5)
```

The deck is no longer hand-transcribed: `CopyDeckTable.swift` is generated from
`docs/translation-ux-spec.md` (§17.1/§17.2/§17.4/§17.5/§17.6) and the v1.2 delta (§10.2/§10.3/
§10.4), with §10.1's supersessions applied by the generator (`privacy.storage.body` and
`dock.caption.combined` are absent; the three apostrophe edits are applied). The generator's
`--check` mode is what keeps the two documents and the shipped strings from drifting apart.

### 10.3 Compile and signing attempt on the authorized Mac

`xcodegen generate` from a fresh copy of the archive: **clean**.

| Step | Command | Result |
|---|---|---|
| Compile + link, simulator | `xcodebuild … -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO build` | **`BUILD SUCCEEDED`**, exit 0 |
| Compile + link, device SDK | `xcodebuild … -destination 'generic/platform=iOS' -sdk iphoneos CODE_SIGNING_ALLOWED=NO build` | **`BUILD SUCCEEDED`**, exit 0 |
| Provisioning | the signed run's `ProcessProductPackaging` step | **succeeded** — `embedded.mobileprovision` written from `iOS Team Provisioning Profile: com.hid.translator.Hid` |
| Code sign | `xcodebuild … -destination 'id=00000000-0000000000000000' DEVELOPMENT_TEAM=MGUHXFAC67 -allowProvisioningUpdates build` | **exit 65** at `CodeSign … Hid.debug.dylib`: `errSecInternalComponent` |
| Device | `xcrun devicectl list devices` | **the paired iPhone does not appear at all** — the only devices listed are *simulated* iPhones/iPads, so the target cannot be installed to even if signing succeeded |

`codesign -d --entitlements -` on the product reports **"code object is not signed at all"** —
which is the honest state: the bundle has a provisioning profile but no signature.

Built product (unsigned): `CFBundleShortVersionString = 1.1`, `CFBundleVersion = 3`,
`MinimumOSVersion = 17.0`,
`NSMicrophoneUsageDescription = Híd uses the microphone only while you hold a turn.`,
`PrivacyInfo.xcprivacy` present inside the `.app`, entitlements file with **0** keys.

**Exact owner action to unblock**, in this order:

1. On the Mac, in an **interactive** login session (SSH is not a substitute), unlock the login
   keychain and authorise the signing key for that session, then re-run the command above. The
   failure is the keychain refusing access to the private key (`errSecInternalComponent`), not a
   certificate, a team or a capability problem.
2. Wake, unlock and connect the paired iPhone (`00000000-0000000000000000`); it is absent from
   `devicectl`, so no install can be attempted until it is physically present and trusted.

### 10.4 Dynamic Type, and why the numbers are point sizes

delta §9.4 pins base / AX3 / AX5 columns for the surfaces it introduces. Those numbers are
implemented as a **role → size table** in `Sources/HidApp/Theme.swift`
(`Theme.TypeRole` + `Theme.size(_:_:)`, with `TypeStep` collapsing AX1–AX2 and AX3–AX4 between the
pinned columns, and `Theme.lineSpacing` adding 2 → 4 pt of leading at accessibility sizes):

| role | base | AX1–2 | AX3–4 | AX5 | §9.4 |
|---|---|---|---|---|---|
| banner title | 14 | 14 | 16 | 21 | ✓ |
| banner body | 12.5 | 13 | 14.5 | 19 | ✓ (interpolated at AX1–2) |
| paired line | 13 | 14 | 16 | 21 | ✓ |
| dock caption | 11.5 | 12.5 | 14.5 | 17 | ✓ (unchanged, already a ramp) |
| card secondary (sent-state, no-voice) | 12 | 12.5 | 13.5 | 17 | ✓ |
| settings subline | 11.5 | 12.5 | 13.5 | 17 | ✓ |
| pills | 12 | 13 | 14 | 17 | ✓ |
| C-ENTRY fields | 17 | 18 | 20 | 24 | ✓ |
| screen / consent title | 23 | 24 | 26 | 31 | ✓ |
| inline errors | 12.5 | 13 | 14.5 | 19 | ✓ |

Base surfaces that v1.2 does not touch keep their existing behaviour (`DockView`'s talk buttons
branch on `isAccessibilitySize`, §6 already). **What is missing is the observation, not the code:**
no AX5 screenshot, no 320 pt measurement and no VoiceOver pass exists, because the app cannot be
installed on a device (see 10.3). `check_app_static.py` is a grep check, so "implemented" here means
"present in the source and compiled", nothing more.

### 10.5 What this section is not

No signed build, no install, no launch, no VoiceOver pass, no Dynamic Type render, no 320 pt
measurement, no Keychain observation, no egress capture, no provider turn, no latency or accuracy
number. The runtime owner-only Tailscale Serve origin stays a **runtime input**: it is not baked
into any file here (`grep ts.net Sources project.yml` = 0) and must not be.

### 10.6 Tree identity

`MANIFEST.sha256` covers every shipped file (93 rows) **except itself** — no self-entry — and the
row count, the check result, the uncovered count and the duplicate count are printed by
`evidence/manifest.sh`. **One file is excluded on purpose** and named in that script: the log of the
run that verifies the manifest (`evidence/linux-checks.log`), because a manifest cannot contain the
output of its own verification. The tree therefore has **93 manifest rows and 1 documented
exclusion**, not "0 uncovered": `evidence/manifest.sh` prints the excluded log's digest as
`excluded_run_log_sha256=`, and the handoff publishes it for the digest it belongs to. The manifest
is generated from the final tree, after the last documentation edit, and re-verified from a **fresh
extraction** of the archive that downstream QC receives.

## 11. Candidate 1.1 (3) **rework** — QC `t_38b910bc` F-1/F-2/F-3, closed 2026-11-26

Section 10 reports the first 1.1 (3) candidate. Independent QC found three defects in it; this
section reports the recut and only the recut. Product identity is unchanged —
`MARKETING_VERSION 1.1`, `CURRENT_PROJECT_VERSION 3`, `com.hid.translator.Hid`, empty entitlements,
ATS arbitrary loads `false` — and no copy-deck string, contract, spec, delta or ADR was edited.

### 11.1 The three defects and where they are closed

| Defect | Clause it broke | What changed | Evidence here |
|---|---|---|---|
| **F-1** a failed Keychain write destroyed the stored credential while the copy said "Nothing changed." | delta §2.3, `T41`, `C5`, checklist §2.3 | the store no longer deletes: one `SecItemUpdate` in place, one `SecItemAdd` only when the item does not exist; the policy moved to `HidCore.BrokerCredentialItem` over a testable backend | `Tests/HidCoreTests/BrokerCredentialItemTests.swift`, RED/GREEN logs `evidence/tdd/09…`/`10…` |
| **F-2** the caption budget was applied to the fragment count, not to lines | delta §1.6 table (2/2/3/4 **lines**), §1.5 rule 2 "Nothing is hidden" | the joined caption is measured at the current type size against the dock's 288 pt floor (`HidCore.CaptionMetrics`); the counted form appears only when the measured height exceeds the budget | `Tests/HidCoreTests/CaptionBudgetTests.swift`, `evidence/caption-metrics.txt` |
| **F-3** the shipped acceptance log was a stale failing run, and "0 uncovered" hid the one exclusion | honest-evidence rule | `evidence/linux-checks.log` is the green run of the final manifest; the exclusion is named here (§10.6, §11.2) and its digest is published in the handoff | `evidence/linux-checks.log` |

### 11.2 Tree identity of the recut

The recut **adds seven files and withdraws one**, so the row count is not the 93 of §10.6:

| Change | Count |
|---|---|
| 1.1 (3) manifest rows (§10.6) | 93 |
| `Sources/HidCore/BrokerCredentialItem.swift`, `Sources/HidCore/CaptionMetrics.swift` | +2 |
| `Tests/HidCoreTests/BrokerCredentialItemTests.swift`, `Tests/HidCoreTests/CaptionBudgetTests.swift` | +2 |
| `evidence/caption-metrics.txt`, `evidence/tdd/09-rework-RED.log`, `evidence/tdd/10-rework-GREEN.log` | +3 |
| `evidence/ios-build/device-signed.log` withdrawn (no signed build was attempted, §11.6) | −1 |
| `evidence/ios-build/keysigning-blocked.log` (this run's measurement of the blocker) | +1 |
| **rows in `MANIFEST.sha256`** | **100** |

`sha256sum -c MANIFEST.sha256` → **100 / 100 OK**, `SELF_ENTRY=absent`, `duplicate_rows=0`,
`uncovered=0`, and exactly **one documented exclusion** — `evidence/linux-checks.log`, the log of the
run that verifies the manifest, excluded by `evidence/manifest.sh` because a manifest cannot contain
the output of its own verification. Its SHA-256 is printed by that script as
`excluded_run_log_sha256=` and published in the handoff for this digest. There is no "0 uncovered"
claim anywhere in this tree for that reason.

The shipped digest is verified from a **fresh extraction of the shipped archive** on the signing host,
and that run's `diff-vs-run-extraction.txt` (in the pinned bundle) reports **four** differing files
against the extraction the in-tree build logs came from: `MANIFEST.sha256`,
`evidence/linux-checks.log`, `docs/EVIDENCE.md` and `evidence/ios-build/BUILD-EVIDENCE.md` — two
regenerated pins and two documentation sections added after the build. No source file, test, deck,
contract or `project.yml` differs, and the `.log` files under `evidence/ios-build/` are byte-identical.

### 11.3 Tests — 155, on both toolchains

| Where | Toolchain | Result | Log |
|---|---|---|---|
| Worker | Swift 6.4.3, x86_64 Linux, Ubuntu 26.04.1 | **155 tests, 0 failures** | `evidence/linux-checks.log` §4 |
| Signing host | Apple Swift 6.4.2, arm64 macOS 27.2.1 | **155 tests, 0 failures** | `evidence/ios-build/mac-swifttest.log` |

`BrokerCredentialItemTests` (8 tests) is the suite the old design could not have: it drives the save
policy through a `SecItem`-level double that fails an add, fails an update, and refuses a duplicate —
and asserts that the stored payload is **byte-identical** afterwards. The previous suite used a
double whose `write` threw *before* mutating anything, which is why a store that deleted first could
ship. `CaptionBudgetTests` (7 tests) asserts measured line counts against the §1.6 table and the
counted overflow form.

Both suites were run against the shipped logic first (`evidence/tdd/09-rework-RED.log`: 40 failures
across the three affected suites — `Pair unavailable + 2 more` for the base spec's own three-blocker
example, and `nil` instead of the previous 58-byte credential after a failed add) and then against
the fix (`evidence/tdd/10-rework-GREEN.log`: 42 tests, 0 failures).

### 11.4 The caption is now measured — and here is what the measurement says

`evidence/caption-metrics.txt` holds the CoreText measurement (per-character advances, every deck
fragment and every realistic combination, all four size classes, 288 pt line) and the model's
line-by-line agreement with it. Two consequences worth stating plainly:

* At base sizes the base spec's own example `Pair unavailable · Microphone off · Offline` is **one**
  line (224 pt), and §10.5's four-fragment example is one line (257 pt). They now render in full.
* The longest list the closed vocabulary can produce (91 characters, five fragments) measures 2 lines
  at base and AX1–2, 3 lines at AX3–4 and 3 lines at AX5 — inside the 2/2/3/4 budget everywhere. So
  on a 320 pt-wide dock **no reachable state hides a fragment**, which is what §1.5 rule 2 asks for.
  The counted form remains in the code and is unit-tested for a container narrower than that floor;
  it is §1.6's mandated safety net, not a state this vocabulary reaches.

### 11.5 What is tested and what is only compiled

`BrokerCredentialItem` (the policy: payload format, update-then-add, `C5`) is unit-tested on Linux and
macOS. `SecurityBrokerItemBackend` (the four `SecItem*` calls) is **compiled only** — it needs the
Security framework and a real keychain, so nothing here proves that `SecItemUpdate` behaves as
documented on a device. That is the same class of claim as every other Keychain statement in this
package: code present and compiled, behaviour unobserved.

### 11.6 iOS build evidence

`evidence/ios-build/BUILD-EVIDENCE.md` §8 is the record for this tree: one run of one extraction
(archive `9af326b1…c27ee`, tree digest `3730e872…e37b`, manifest 99/99 before the run, upstream 9/9),
`xcodegen` clean, simulator and device-SDK builds `BUILD SUCCEEDED`, 155 tests green on 6.4.2, and
**no signed build attempted**: `keysigning-blocked.log` records `security show-keychain-info` →
"User interaction is not allowed." (exit 36). The shipped archive's own verification run is a second,
independent extraction of the shipped digest; its logs are in the `BUILD-EVIDENCE-t_c4da9880.tar.gz`
bundle that the handoff pins by SHA-256.

### 11.7 What this section is not

No signed build, no install, no launch, no VoiceOver pass, no Dynamic Type render, no Keychain
observation on a device, no broker request, no provider turn, no latency or accuracy number. Gates
`t_7497c898` / `t_73f156fd` stay **NO-GO** and the install gate `t_f40a78f6` stays parked until QC
re-verifies this digest.

## 12. Candidate **1.1 (4)** — first-run microphone dead end, fixed 2026-11-26

Section 11 reports the 1.1 (3) recut. This section reports the one change on top of it. Product id is
unchanged (`com.hid.translator.Hid`, empty entitlements, ATS arbitrary loads `false`, `MARKETING_VERSION`
`1.1`); only `CURRENT_PROJECT_VERSION` moved, `3` → `4`, because the code changed. No copy-deck
string, contract, spec, delta, ADR, gate or `Info.plist` purpose string was edited — the whole fix
runs on strings that already shipped.

### 12.1 The defect, as the owner hit it

On installed **1.1 (3)**: tapping the in-app microphone action opened Híd's page in **iOS Settings**,
which listed `Mobile Daten` and **no Microphone row at all**, so the microphone could not be enabled.

The source says why. `Sources/HidApp/SettingsView.swift` rendered one `Button` for the `Microphone
access` row and called `openIOSSettings()` unconditionally; `.undetermined` and `.denied` both
collapsed to the pill `Off`. Base §10 prescribed exactly that ("Microphone (opens iOS Settings when
the status is Off)"), but that sentence was written for a permission iOS already knows about: iOS
lists a permission on the app's Settings page only **after** the app has requested it. With `mic ==
.undetermined` — never asked, not "Off" — the destination provably had nothing to toggle, which is
consistent with the owner's screenshot. The app therefore had no route at all to the system prompt
from inside Settings, and the dock route was closed too: `state.conversationBanner` is
`.configMissing` while `brokerConfig == .notSetUp`, `.configMissing.disablesDock == true`, so
`dockMode == .disabled` and `TalkButton` is not tappable (`ConversationMachine.tapTalk`'s
`undetermined → .presentRationale` branch was therefore unreachable on a fresh install — asserted, not
assumed, in `MicrophoneFirstRunTests`).

**This is a first-run bug fix, not a spec relaxation.** Where the base sentence and the observable
behaviour disagree, the sentence loses: it described a control that cannot help.

### 12.2 What changed

| File | Change |
|---|---|
| `Sources/HidCore/MicrophoneEntry.swift` | **new.** `MicrophoneRowPolicy.action(for:) -> MicrophoneRowAction` — the one place the row's behaviour is decided: `.undetermined → .requestPermission`, `.denied → .openSystemSettings`, `.restricted → .explainRestriction`, `.granted → .statusOnly`. Pure, no UIKit, unit-tested on both toolchains. |
| `Sources/HidApp/SettingsView.swift` | the row is now `micAccessRow`, routed by that policy: `undetermined` presents `P1` (`RationaleSheet`, `Continue` → `requestSystemPermissionNow()`), `denied` opens iOS Settings as before, `granted` is a status row with no control, `restricted` opens a short explanation that reuses the approved `E1` rows. |
| `Sources/HidCore/Surfaces.swift` | second defect, found by the new test: `ConversationBanner.micRestricted.actionKey` returned `Open iOS Settings`, while base §7.3 gives the restricted variant **no action row** ("iOS Settings cannot grant a policy"). Now `nil` — the same dead end, in a second place. |
| `project.yml`, `README.md`, `Sources/HidApp/PrivacyInfo.xcprivacy`, `CHANGELOG.md` | `1.1 (4)`, test count, and the privacy note that a TCC grant is not a required-reason API. |
| `tools/check_app_static.py` | new `microphone_row_checks()` (7 structural rules) and `--self-test` with 7 negative controls. |

Two properties are deliberate and tested:

* **A grant starts nothing.** The row presents `P1` **without** setting `pendingSpeaker`, so `Allow`
  produces `micPermissionChanged(.granted)` and re-enters no chain step: no capture, no socket, no
  turn, and `consent` is untouched (`testAGrantFromTheSettingsRowStartsNothingAtAll`). From the dock
  the pre-existing path is unchanged — there `pendingSpeaker` is set and `Allow` re-enters at step 4.
* **`restricted` explains, never asks.** No prompt, no Settings hop, no new copy: the explanation
  reuses `banner.micRestricted.title`, `banner.micRestricted.body` and the `micRestricted` paired
  block, with `Done` (`sheet.pair.done`).

Known consequence, stated rather than fixed: a grant landing from the SET-1 row announces nothing.
Delta §3.8 provides an announcement only for the two chain-entry outcomes (the listening
announcement, or the consent sheet title) and there is no approved row for "granted from Settings";
the pill changes to `Allowed` in the same frame. Adding a string would mean editing the deck, which
this change does not do.

### 12.3 Tests — 166, both toolchains

| Where | Toolchain | Result | Log |
|---|---|---|---|
| Worker | Swift 6.4.3, x86_64 Linux | **166 tests, 0 failures** | `evidence/linux-checks.log` §4 |
| Signing host | Apple Swift 6.4.2, arm64 macOS 27.2.1 | **166 tests, 0 failures** | `evidence/ios-build/mac-swifttest.log` |

`MicrophoneFirstRunTests` is 11 tests: four assert the row policy per permission state, four drive the
real `ConversationMachine` through the first-run flow (rationale before the config gate; `Allow` with
no config captures nothing and is not consent; a grant with no pending speaker starts nothing;
dismissal changes nothing but one announcement), one asserts the inspected dock gating so it cannot
drift silently, one asserts the restricted explanation needs no new copy, and one asserts every state
has exactly one action.

RED, in three parts, all reproduced against real code (`evidence/tdd/11-mic-first-run-RED.log`): the
new tests do not compile against 1.1 (3) because no such policy exists; the new structural rule exits
`1` on the shipped `SettingsView.swift` (`no micAccessRow — the Microphone access row is not a named,
state-routed view`); and with the policy type present but `Surfaces.swift` untouched,
`testRestrictedExplanationUsesOnlyApprovedDeckRows` fails with
`XCTAssertNil failed: "actionOpenSettings"`. GREEN is `evidence/tdd/12-mic-first-run-GREEN.log`, which
also carries the `--self-test` run in which all seven negative controls fire.

### 12.4 Tree identity

`MANIFEST.sha256` is regenerated for this tree, last, and verifies **103 / 103 OK** with
`SELF_ENTRY=absent`, `duplicate_rows=0`, `uncovered=0`. Row count moves from 100 (§11.2) by
`+1` `Sources/HidCore/MicrophoneEntry.swift`, `+1` `Tests/HidCoreTests/MicrophoneFirstRunTests.swift`,
`+2` `evidence/tdd/11…RED.log` / `12…GREEN.log`, and `−1` `evidence/ios-build/keysigning-blocked.log`
**withdrawn**: it measured a blocker that no longer exists, and inheriting another generation's log is
the defect §11 fixed. The one documented exclusion remains `evidence/linux-checks.log` — the log of
the run that verifies the manifest — with its digest published in the handoff.

### 12.5 What this section is not

No native prompt was shown, no TCC grant was granted, and nothing here says what iOS Settings renders
on the device. The claim this section supports is narrow and complete: **the app now has a reachable,
explicit-user-action path from SET-1 to `P1` to `AVAudioApplication.requestRecordPermission`, it
exists before any broker configuration, `denied` still goes to iOS Settings, `granted` never
re-prompts, `restricted` is explained without a control that cannot help, and a grant records and
sends nothing.** Whether the prompt appears and what the owner taps is device evidence and is
reported separately — never as a pass.


## 13. Candidate **1.1 (5)** — settings survive a relaunch, front-page `Open Settings` works, 2026-11-26

Two device bugs the owner reported on the installed **1.1 (3)**: *"Settings disappear on
close/reopen"* and *"front-page Open Settings does nothing"*. Both were reproduced before anything was
changed, and one of them was reproduced twice — once against the sources and once against the running
app in a simulator. `MARKETING_VERSION` stays `1.1`; `CURRENT_PROJECT_VERSION` moves `4 → 5`.

### 13.1 The defects, measured

**`Open Settings` did nothing.** The shipped `Sources/HidApp/DockView.swift` dispatched banner actions
with `switch key { … }` over `CopyKey`, handling `action.openSettings`, `action.settings`,
`action.checkAgain`, `action.tryAgain`, `action.reviewConsent` and `action.notNow`, and ending in
`default: break`. The banner that a fresh install shows is `B01` (`configMissing`), and
`ConversationBanner.actionKey` returns **`action.openAppSettings`** for `configMissing`,
`credentialRejected` and `serviceUnavailable` — a key that fell into the `default`. The button was
rendered, labelled from the deck, and inert.

A second defect sat in the same function, and only the exhaustive test found it: `action.openSettings`
— the deck's **`Open iOS Settings`**, shipped only by `E1-mic-denied` — shared an arm with
`action.settings` and called `openAppSettings()`. The button said *Open iOS Settings* and pushed the
in-app screen, which is the one destination that cannot grant a microphone permission.

**Settings did not survive a relaunch.** `HidApp` builds a fresh `AppModel` (`@State private var model
= AppModel()`), `AppModel.init` builds a fresh `AppState`, and `start()` re-read only the microphone
status, the Keychain item and the (unbuilt) local capability. `autoplay` — the one ordinary preference
on `SET-1` — lived only in that object. Every relaunch rebuilt it as `false`. Measured, not inferred:
`evidence/tdd/13-ui-settings-RED.log` flips the switch on the shipped build and cold-relaunches the
process; the switch reads `0` again.

The broker *credential* was already durable (one device-only Keychain item, `C5`-safe writes). What was
wrong around it: a **failed read** was indistinguishable from **no item**. `hasStoredItem()` was
`(try? store.read()) != nil`, so `errSecInteractionNotAllowed`, a locked device or a corrupt payload all
rendered as `Not set up` with an empty address — a good configuration appearing to vanish. The item was
also read exactly once per process, at launch, so a transient failure stayed on screen.

### 13.2 What changed

| File | Change |
|---|---|
| `Sources/HidCore/BannerDispatch.swift` | **new.** `BannerIntent` (seven destinations + `none`) and `BannerActionDispatch.intent(forBanner:actionKey:)`: the one tested mapping from a deck key, refined by the banner that showed it (`Try again` on `B05a` re-reads the path monitor, on `B05b` makes the transport attempt). |
| `Sources/HidApp/DockView.swift` | `perform` asks that table, and `execute(_ intent:)` switches over `BannerIntent` **exhaustively** — no `default` left to hide a key. |
| `Sources/HidCore/Preferences.swift` | **new.** `DurableSettings` (closed key set: `version`, `autoplay`), `DurableSettingsStore`, `SettingsPersistence` (capture/encode/decode/apply/restore/persist), `SettingsRestoreOutcome`. |
| `Sources/HidApp/SettingsStore.swift` | **new.** `FileDurableSettingsStore`: one small JSON file in Application Support, written with `.atomic` (write-then-rename, the `C5` shape). Not `UserDefaults` — that is the keyspace `check_app_static.py` keeps at zero hits. |
| `Sources/HidApp/AppModel.swift` | injects the store; `start()` restores once and records the outcome; performs `.persistSettings`; `refreshBrokerSetup()` switches on `readState()` and no longer rewrites `C0` on a failed read; re-reads the item on `.active` without demoting `C2`/`C3`; adds `openIOSSettings()`. |
| `Sources/HidCore/ConversationMachine.swift` | `.setAutoplay` emits `.persistSettings` — the reducer decides *when*, the app performs the write. |
| `Sources/HidCore/BrokerSetup.swift` | `BrokerSetupReadState` (`absent` / `present` / `unreadable(OSStatus)`); `hasStoredItem()` is `readState() == .present`. **Also fixed:** `BrokerCredential` declared `description`/`debugDescription` but did not conform to `CustomStringConvertible`, so `String(describing:)` used reflection and printed the origin; it now conforms. |
| `Sources/HidCore/Diagnostics.swift` | one new content-free name, `settings.persist`, carrying only a disposition (`load_absent`, `load_applied`, `load_corrupt`, `saved`, `store_unavailable`). |
| `Sources/HidApp/ConversationView.swift` | the push is `.task(id: model.settingsRequest)` instead of `.onChange`: it also runs on appear, and the observable mutation (`clearSettingsRequest`) happens outside SwiftUI's update transaction. |
| `project.yml`, `UITests/HidUITests.swift` | **new UI-test target** (`bundle.ui-testing`, wired into the `Hid` scheme's test action) — the two bugs live in SwiftUI, which `swift test` cannot reach. |
| `tools/check_app_static.py` | `banner_dispatch_checks()` (4 rules) and `settings_persistence_checks()` (5 rules) + 10 negative controls. |

### 13.3 The durability contract, stated exactly

Durable: `autoplay` (and the schema `version`). Not durable, by construction — the type has no field
for them: any turn, any transcript or translated text, any raw audio, any recording state, the broker
token **and** its origin (one Keychain item), and the cloud-upload consent.

That is not a new privacy policy; it is the existing one made structural. `ConsentState` stays session
authority — a cold start, Clear or a companion change drops it to `notAsked` — and the durable file
cannot raise it: a hand-written payload containing `"consent":"granted"`, `"turns":[…]`,
`"cloudUploadConsent":true` and `"token":"…"` decodes to `autoplay` and nothing else
(`testATamperedOrForeignPayloadCannotRestoreConsentOrContent`). Restoring `autoplay` also starts
nothing: with `autoplay` restored, a foreground transition and two seconds of ticks produce no
capture, no socket, no playback and no consent (`testRestoredAutoplayStartsNothingAtLaunch`).

**Autoplay vs. the normative specs.** Base `D5` / §10 say autoplay is *optional and off by default*
and §10 lists the default; the delta forbids autoplay of **service** audio only. A *stored* preference
does not contradict either: the default stays off on a fresh install, the switch is ordinary, and the
preference can only ever play a **finished** card through the local voice. No deck row changed.

### 13.4 RED → GREEN, four instruments

| # | Instrument | RED (shipped 1.1 (4)) | GREEN (this tree) |
|---|---|---|---|
| A | `swift test` with the new HidCore tests only | `error: cannot find type 'DurableSettingsStore' in scope`; `cannot find 'BannerActionDispatch' in scope` (`/tmp/hid-red-A…/`, log line-for-line in §13.4 note) | **188 tests, 0 failures** on Linux 6.4.3 and macOS 6.4.2 |
| B | `python3 tools/check_app_static.py` with the new rules, shipped `Sources/HidApp` | **exit 1**, 4 problems naming `DockView.swift`: not routed through `BannerActionDispatch`; a `switch key` over `CopyKey` is back; no `execute(_ intent:)`; nothing opens iOS Settings. Plus `SettingsStore.swift is missing` | **exit 0**; `--self-test` fires **17/17** negative controls (7 microphone, 5 banner, 5 settings) with a clean positive control |
| C | **UI test on the real app in a simulator** (`UITests/HidUITests.swift`) | **2 tests, 2 failures**: `tapping Open Settings must push the in-app Settings screen`; `an ordinary setting must survive close/reopen` (`Optional("0") is not equal to Optional("1")`) — `evidence/tdd/13-ui-settings-RED.log` | **2 tests, 0 failures** — `evidence/tdd/13-ui-settings-GREEN.log` |
| D | unit contracts in `HidCore` | (A) | **22** new cases: 9 persistence (restart with a fresh state + store, tampered payload, corrupt bytes, absent, `C5` failed write, no side-effects), 5 broker-restart (fresh instance finds the item, token never printable, empty token field keeps the stored token, `absent`/`present`/`unreadable`, failed replacement survives a restart), 8 banner dispatch (the front page's key, every key over every banner, the closed vocabulary, the two Settings doors, the meaning of the rest) — 166 + 22 = **188** |

RED C is the one that matters for the owner's report: the two failing tests are the two sentences they
wrote, on the app binary, driven by taps. RED A and B are the same defects measured against the
sources, so a reviewer does not have to trust a simulator.

### 13.5 Build, sign, install — and where the phone stopped

| Step | Result |
|---|---|
| macOS 27.2.1 / Xcode 27.2 / XcodeGen 2.46.0 / Swift 6.4.2 | `evidence/ios-build/environment.log` |
| `xcodegen generate` | exit 0 |
| Simulator build (`generic/platform=iOS Simulator`) | **BUILD SUCCEEDED**, exit 0 |
| Device-SDK build (`generic/platform=iOS`, unsigned) | **BUILD SUCCEEDED**, exit 0 |
| `swift test` on the host | **188 tests, 0 failures** |
| `xcodebuild test` (the two UI tests, iPhone 17 simulator) | **2 tests, 0 failures** |
| Signed build for `00000000-0000000000000000`, team `MGUHXFAC67`, GUI login session | **BUILD SUCCEEDED**, exit 0, 0 `error:` lines; product `1.1 (5)`, `MinimumOSVersion 17.0`, `BrokerBaseURL` = the `*.invalid` placeholder |
| `codesign --verify --deep --strict` | `valid on disk`, `satisfies its Designated Requirement`; `Authority=Apple Development: you@example.com (68C23VJ72V)`, `TeamIdentifier=MGUHXFAC67`; entitlements `application-identifier`, `team-identifier`, `get-task-allow` — **no capability** |
| `devicectl device install app` | exit 0, `App installed`, new container `0521AEF9-…` |
| **cold relaunch (`devicectl device process launch --console`)** | **not performed — the phone was locked.** `FBSOpenApplicationErrorDomain error 7 / Locked ("the device was not, or could not be, unlocked")`, twice, 20 minutes apart. Install succeeded; a launch needs the owner's unlock. |
| the signed binary really is this code | `Hid.debug.dylib` contains `settings.persist`, `BannerActionDispatch`, `settings.autoplay` (×3) and `nav.settings.gear`; the strings are absent from 1.1 (4) |

Nothing here claims a settings round-trip **on the phone**: that needs the app running on the device and
one toggle, which is the owner's touch (handoff §7). The simulator evidence covers the same two code
paths on the same sources.

### 13.6 Tree identity

`MANIFEST.sha256` is regenerated for this tree, last, and verifies **112 / 112 OK** with
`SELF_ENTRY=absent`, `duplicate_rows=0`, `uncovered=0`, and the one documented exclusion
(`evidence/linux-checks.log`, the log of the run that verifies the manifest). 103 rows (§12.4) `+9`:
three new `HidCore`/`HidApp` files (`BannerDispatch.swift`, `Preferences.swift`, `SettingsStore.swift`),
three new test files (`SettingsPersistenceTests`, `BrokerRestartTests`, `BannerDispatchTests`), the new
`UITests/HidUITests.swift`, and the two UI-test logs.

### 13.7 What this section is not

No broker request, no provider turn, no microphone capture, no accuracy or latency number, no claim
that the owner's Keychain item was readable on their phone, and no claim that a settings round-trip was
observed **on the physical device** — only that it is observed on the same sources in a simulator, and
that the signed build carrying it is installed. The independent gates (`t_f09d4914`, `t_7497c898`,
`t_f40a78f6`, release `t_73f156fd`) still own their verdicts; a host or simulator result is not a phone
result.

## 14. Candidates **1.1 (7)** and **1.1 (8)** — the audio-route cancel and the realtime-tap trap, 2026-11-26

Card `t_d11133e8`. Two defects lived in the same path; the first one hid the second.

### 14.1 The defect, as the broker measured it

`hid-broker` on `your-host`, 2026-11-26 20:45:56–58Z and 20:46:44–45Z, both directions:

```
ws.turn_started  direction=hu-de  turn=f7957bd1…
turn.cancelled   outcome=cancelled  reason="route_change"  dropped=0
```

`dropped: 0` is the tell: no PCM frame had arrived, so the turn ended before audio started. No
`asr.final` was ever produced, on 1.1 (5) or 1.1 (6). `Sources/HidApp/HidApp.swift` mapped **every**
`AVAudioSession.routeChangeNotification` to `handleInterruption(.interruption)`, and
`AudioCapture.start` calls `setCategory(.record, …)` + `setActive(true)` on every turn start — which
post `.categoryChange` / `.routeConfigurationChange` themselves. The turn cancelled the microphone it
had just opened. The state machine was correct; the subscription was not. (The Python QC probe
completes rounds because it has no `AVAudioSession`.)

### 14.2 What changed

- **`e72a9e8`** — the rule moved into `HidCore` where it is testable on Linux:
  `AudioRouteReason` + `AudioRoutePolicy.interruptsTurn(_:)` (only `.oldDeviceUnavailable` and
  `.noSuitableRouteForCategory` end a capture), `Action.audioRouteChanged(_:)`, and an
  `audio.route_ignored` diagnostic that carries the reason. `HidApp` passes the raw `userInfo`
  reason; `AppModel` maps `AVAudioSession.RouteChangeReason` onto the core type, and an
  unrecognised raw value becomes `.unknown` = inert. `interruptionNotification` behaviour is
  unchanged; `CancelReason` is not widened; no wire event and no contract change.
- **`26fb2b7`** — with the route fix in place a turn finally survived its microphone setup and then
  trapped on the **first** buffer: `EXC_BREAKPOINT`/SIGTRAP, `_dispatch_assert_queue_fail` →
  `swift_task_checkIsolatedSwift` → `closure #2 in AudioCapture.start`, on
  `RealtimeMessenger.mServiceQueue` (reports `Hid-2026-11-26-220338.ips`, `-220417.ips`). The tap
  block was a plain trailing closure inside the `@MainActor` class, so it inherited main-actor
  isolation. The block is now an explicitly `@Sendable` value passed as `block:`, the converter and
  target format live in `ConverterBox` (`@unchecked Sendable`, single tap-thread owner), and
  `convert` became the file-scope `convertTapBuffer`.
- **`98766ee`** bumps `CURRENT_PROJECT_VERSION` 6 → 7 (8 in `26fb2b7`) so `devicectl` can tell the
  builds apart.

### 14.3 RED → GREEN, reproduced independently

| # | Instrument | Result |
|---|---|---|
| 1 | behavioural RED at `70b8a16`: a capturing turn driven through the shipping wiring (`.interrupted(.interruption)`, i.e. what `handleInterruption` sends) | **RED**: `activeTurnID` nil, phase `incomplete`, `cancel [.route_change]` — the card's test (a) fails for the measured reason, not merely because a symbol is missing |
| 2 | tap guard RED: `70b8a16`'s `AudioCapture.swift` inside an otherwise `26fb2b7` tree → `check_app_static.py` | **RED, exit 1**, exactly four problems: not `@Sendable`, not passed as `block:`, trailing closure, `convertTapBuffer` not at file scope |
| 3 | `swift test` at `26fb2b7` | **221 tests, 0 failures** (215 baseline + 6 `AudioRouteTests`) |
| 4 | `swift test --filter AudioRoute` | **6/6** |
| 5 | `python3 tools/check_app_static.py` | exit 0 on the fixed tree |
| 6 | `python3 tools/check_app_static.py --self-test` | exit 0, **25/25 negative controls fire** (the 21 previous + the 4 realtime-tap rules, added here — they were the only rules in the file without a control). The four new controls require their *own* message, so another rule firing is not counted as a detection, and a mutation whose anchor text vanished fails loudly instead of passing vacuously |
| 7 | `python3 tools/generate_contracts.py --check` | clean |

**Why the tap trap has no Linux XCTest, and why the static guard is the accepted mechanism.**
The trap is not a state-machine rule: it is an actor-isolation property that fires only when
AVFoundation invokes the block on its own `RealtimeMessenger` queue, and `AVFAudio` does not exist on
Linux. `Sources/HidApp` is not in `Package.swift`, so `xcodebuild` on macOS is the only compiler that
sees that call site at all. A compile-time equivalent is conceivable — an Xcode-only test target whose
nonisolated function assigns the tap block to a `@Sendable` function type, which would fail to compile
if the block regained `@MainActor` isolation — but it needs a new `HidApp` test target plus a way to
hand the block out, which is a separate design decision and is **not** claimed here. What is claimed:
the four rules are proven by mutation, in `--self-test`, so the guard has been seen firing on exactly
the pre-fix source.

### 14.4 Artifact identity, install and the first device evidence

App-scope digest (sha256 over the sorted `sha256  path` lines of `Sources/**`, `Package.swift`,
`project.yml`): `70b8a16` `f0ef3cb9…` (39 files), `98766ee` `7361f9db…` (40), `26fb2b7` `dd317b22…` (40).
The Mac build roots `/private/tmp/hid-1.1-7/src` and `/private/tmp/hid-1.1-8/src` reproduce
`7361f9db…` and `dd317b22…` byte-for-byte, so the installed 1.1 (7) and the signed 1.1 (8) were built
from those commits and not from a stale copy.

- **1.1 (7)** — signed 21:01:58Z (`Apple Development: you@example.com`, team `MGUHXFAC67`,
  CDHash `5f85e612…`), installed into container `A70FDC36`, **crashed twice** (21:03:38Z, 21:04:17Z)
  with the frame list in §14.2. Its bundle carries the route fix and does **not** carry `ConverterBox`
  / `convertTapBuffer`.
- **1.1 (8)** — signed 21:08:34Z, CDHash `7bdac287…`, installed into container `5E928E7E`, launched
  21:11:32Z (pid 4212) by `devicectl`, no crash report afterwards. Its bundle carries both fixes.

**What the device actually proved.** In the 21:05–21:12Z window, `grep -c route_change` over the
`hid-broker` journal is **0**. One turn on 1.1 (8) reached the recogniser — `frames: 19`,
`samples: 6080`, `asr.local_decoded` 1395.6 ms — which means audio frames crossed the realtime tap
without trapping. That turn ended `asr.no_speech` (the room was silent) and the others ended
`pcm.empty`, so **no turn has reached `asr.final` + `mt.final` yet**. The headphone-pull cancel has not
been exercised. Gate #7 stays open, and every ADR §6 latency number with it.

### 14.5 Manifest drift (a finding, not corruption)

`sha256sum -c MANIFEST.sha256` at `26fb2b7`: **139 OK / 15 FAILED**. The 15 rows are exactly what the
three commits touched — six `Sources` files (including the generated registry),
`ContractConformanceTests.swift`, the four vendored contracts, `docs/upstream/SHA256SUMS.txt`,
`project.yml`, `tools/check_app_static.py`. The manifest was last regenerated at `70b8a16`, and no
unexpected path is involved. It must be refreshed (`bash evidence/manifest.sh`, then the checks run)
**before** any archive cut or QC digest comparison — until then the tree's own integrity check fails.

### 14.6 What this section is not

It is not a device-turn proof, not a release verdict, and not a latency measurement. It claims the two
defects are gone from the code and that the installed build carries both fixes and reaches the
recogniser; the completed turn, the headphone-pull cancel and every ADR §6 number remain open.
