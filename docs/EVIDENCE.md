# EVIDENCE — what was actually run, and what was not

**Artifact identity:** `hid-translator` source bundle. The digest of the archive that contains
this file is in `HANDOFF-t_5711d156.md` (a file cannot contain its own digest). Repo root is a
git-less snapshot; the tarball digest is the identity.

**Scope of this digest:** *bearer-auth staging candidate* — App Attest removed, static bearer
token in the device-only Keychain, owner-entered HTTPS origin (owner override of 2026-11-24,
ADR §11.5). It is a staging digest, not a release candidate: signing, install and every
on-device number remain open.

**Environment used for every run below**

| | |
|---|---|
| Host | Linux x86_64, Ubuntu 26.04.1, glibc 2.43 |
| Swift (Linux) | **6.4.3 (swift-6.4.3-RELEASE)**, `x86_64-unknown-linux-gnu`, `/home/user/.local/swift` |
| Python | 3.14.9 (contract generator + static checks only) |
| Signing host | macOS **27.2.0** arm64, **Xcode 27.2 (27B52)**, iOS SDK 27.2, Swift 6.4.2, XcodeGen 2.46.0 — reached over SSH; login keychain **not** available to that session |
| **Not available** | iPhone runtime, Azure resources, Apple Developer team with capabilities, a reachable broker, a token |

Details: `evidence/linux-swift-setup.md`; the iOS build transcript is
`evidence/ios-build/BUILD-EVIDENCE.md` plus the four raw logs beside it.

> The `HidApp` target (SwiftUI, AVFoundation, Security/Keychain) is compiled by Xcode on the
> signing host — see §5, which was run on **this** digest. Nothing in this file is a device
> observation: no install, no launch, no request. §7 keeps the earlier QC result on the
> predecessor tree for provenance only.

---

## 1. Tests — PASS (executed on this host)

```
swift test                                     →  Executed 109 tests, with 0 failures
python3 tools/generate_contracts.py --check    →  generated contract sources are up to date
python3 tools/check_app_static.py              →  0 problems (see §3)
swiftc -parse Sources/HidApp/*.swift           →  exit 0 (syntax only, no SDK)
```

| Suite | Cases | What it pins |
|---|---|---|
| `DirectionTests` | 6 | A = HU→DE, B = DE→HU, no detection, per-line accessibility/pronunciation language |
| `TurnLifecycleTests` | 11 | T1–T14: one turn, direction lock, provisional partials never translated, Stop → one end, committed final translated once, ordering by capture start |
| `FencingAndPlaybackTests` | 16 | T16–T22/T30–T31: user cancel, late results for cancelled/cleared/older turns, playback never creates input, 250 ms guard, background/interruption, network loss and recovery |
| `TimingAndPermissionTests` | 16 | §4.9 thresholds (3 s / 4 s / 12 s / 60 s / 300 ms), §7 permission flow, B2 banner precedence, B6 policy, offline capability gate |
| `VADGateTests` | 9 | TV-01…TV-05: 640 B frames, 3-of-5 debounce, 200 ms pre-roll, 360 ms endpoint, 5 s no-speech, 1000-frame cap |
| `WireCodecTests` | 14 | start/end/cancel frames carry exactly the schema fields, seq strictly increasing, strict event decoding, fence drops duplicates and dead turns |
| `ContractConformanceTests` | 8 | bidirectional drift vs `contracts/*.json` (48 codes, all attributes, all limits, all enums), ADR §7 recovery table |
| `CopyDeckTests` | 12 | §17 strings verbatim, §17.4 forbidden strings absent, gap keys flagged provisional, gap registry ↔ `docs/SPEC-GAPS.md`, diagnostics carry no content |
| `BrokerAuthTests` | 17 | **new**: token shape rules (length/charset/no interior whitespace/no `Bearer ` prefix), redacted descriptions, absent or failing store fails closed, `Authorization` value, no diagnostics field can carry a credential, every `auth.*` code → `localModeForSession` (no re-authentication), origin rules (https-only, no userinfo/path/query, placeholder refused), origin store round-trip |

RED/GREEN transcripts: `evidence/tdd/07-bearer-auth-RED.log` (the new suite against the
pre-change tree: 11 compile errors, `cannot find type 'BrokerTokenStore'` — the tests really do
depend on the new implementation), `evidence/tdd/08-bearer-auth-GREEN.log` (17/17) and
`evidence/tdd/99-final-full-suite.log` (109/109).

The suite count dropped from 112 to 109 because the 20 App Attest contract tests were deleted
together with the flow they tested; 17 bearer tests were added.

## 2. Contract conformance — PASS (executed)

The Swift side is generated from the broker's own JSON (`tools/generate_contracts.py`) and
re-verified at test time in **both** directions: a code the app knows but the contract does not,
and a code the contract adds that the app lacks, both fail. `contracts/` was **not** edited in
this card: the published contract still documents the App Attest handshake for clients that can
provision a capability, and this client simply does not use it (ADR §5,
`contracts/speech-v1.client-adapter.md` §2).

## 3. Static app guard — PASS (executed, with negative controls)

`tools/check_app_static.py` resolves every `model.*` / `Theme.*` / `CopyKey` reference in
`Sources/HidApp` against its declaration **and** enforces the bearer-auth invariants: no App
Attest symbol back in the tree, a `ThisDeviceOnly` Keychain store for the token, no token via
`UserDefaults`, no credential-looking literal, no `/v1/session{,/challenge}` call, the token
resolved before `webSocketTask(...)` is created, no `catch` in `connectIfNeeded`, no `http://`
origin, the `*.invalid` placeholder, ATS off, and empty entitlements.

Negative controls — each injected into a throwaway copy of this tree, each makes the checker
exit 1:

| Injected defect | Reported problem |
|---|---|
| the removed App Attest client call + `DCAppAttestService` in the app | `still references the App Attest client call`, `still references DCAppAttestService` |
| a `"/v1/session/challenge"` literal | `still calls /v1/session`, `still calls v1/session/challenge` |
| a 40-char high-entropy literal | `40-char literal looks like an embedded credential` |
| `UserDefaults.standard.set(token.secretValue, …)` | `writes a token through UserDefaults — Keychain only` |
| the App Attest entitlement restored in `Hid.entitlements` | `carries a capability again` |

This is a grep-level check, not a compiler: it cannot prove the app is correct, only that these
specific regressions cannot ship silently.

## 4. Secret scan — PASS (executed)

On the packaged tree (exact commands in `HANDOFF-t_5711d156.md` §5). The patterns use a
character class where needed so this transcript cannot match itself:

```
grep -rnE 'attest[K]ey' .                      → 0 hits
grep -rniE 'appattest[-]environment' .          → 2 hits, both inside the dated history quote
                                                  (ADR §11.5, INTEGRATION-GATES gate #4)
grep -rnE 'sk[-]|AZURE|key=' .                  → 0 hits
grep -rn "Bearer " --include=*.swift .          → the scheme constant and its two uses only;
                                                  no literal token follows the scheme
```

The client symbol is written as a regular-expression character class rather than as the
literal because `tools/check_app_static.py` must *name* what it forbids; with the class form
this file and the guard are the only things that would otherwise match, so a plain
`grep -r` for the literal returns zero over the whole tree — guard included.

The token value itself does not exist in the artifact: it is entered on the device and lives
only in the Keychain. There is therefore no value to find — and none to rotate in the repo.

## 5. iOS app target — **compiled and linked on the signing host (this digest)**

Full transcript: `evidence/ios-build/BUILD-EVIDENCE.md` + the four raw logs beside it.

| Step | Result |
|---|---|
| `xcodegen generate` | clean; tree unchanged (`MANIFEST` 73 OK afterwards) |
| unsigned simulator build | **BUILD SUCCEEDED**, 0 errors, 0 compiler warnings |
| unsigned `generic/platform=iOS` build | **BUILD SUCCEEDED**, 0 errors, 0 non-AppIntents warnings |
| `DEVELOPMENT_TEAM=MGUHXFAC67 … -allowProvisioningUpdates` device build | **compiled and linked**, provisioning profile created for `com.hid.translator.Hid`; **failed at CodeSign** with `errSecInternalComponent` (host login keychain) |
| product inspection | `Hid.app` = `com.hid.translator.Hid` **1.1 (2)**, `MinimumOSVersion 17.0`, `UIDeviceFamily [1]`, `BrokerBaseURL …not-provisioned.invalid`, `Hid` = Mach-O 64-bit **arm64**; `codesign -d` → "code object is not signed at all" |
| `swift test` on macOS (Swift 6.4.2) | **109 tests, 0 failures**; contracts + static check clean; tree unchanged |

So the app layer of **this** digest compiles for the phone and links; what does not exist is a
*signed* product — a host-keychain problem (it fails for any binary, including `/bin/ls`), not
a project one. No install, no launch, no request is claimed.

## 6. Not verified, explicitly

- A signed build, an install, a launch, a microphone permission prompt, a rendered turn.
- Any broker request: no reachable origin and no token exist, so `/v1/conversation`,
  `/v1/translate` and `/v1/synthesize` have never been called from this code.
- Any Azure Speech/Translator/TTS response (no resources, no credentials).
- ML Kit packs, whisper.cpp model, WebRTC VAD (all absent — `docs/INTEGRATION-GATES.md`).
- VoiceOver speech output, audio session behaviour, interruptions and route changes on a device.
- The broker itself: consumed from `t_cec4ab1b`, contract-QC'd by `t_c671027c`.
- Release QC `t_73f156fd`: **not passed**, and this staging digest does not change that.

## 7. Earlier QC result on the predecessor tree (provenance only)

On the `t_6f2a0767` tree (App Attest entitlement deleted in a throwaway copy, nothing else
changed), macOS 27.2.1 / Xcode 27.2 — kept because it is the first controlled proof that the
entitlement was the only thing standing between this bundle id and the free Personal Team:

```
xcodebuild -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO … build
   → ** BUILD SUCCEEDED **, 0 errors, 0 warnings; product com.hid.translator.Hid 1.0 (1),
     arm64, UIDeviceFamily [1], BrokerBaseURL …*.not-provisioned.invalid
xcodebuild -destination "id=00000000-0000000000000000" DEVELOPMENT_TEAM=MGUHXFAC67 \
           -allowProvisioningUpdates build
   → provisioning succeeded: "iOS Team Provisioning Profile: com.hid.translator.Hid",
     application-identifier MGUHXFAC67.com.hid.translator.Hid, 1 provisioned device
     (the owner's UDID), ExpirationDate 2026-12-01, get-task-allow true, no App Attest
     entitlement; the build then failed at CodeSign with errSecInternalComponent
     (security show-keychain-info → "User interaction is not allowed")
```

Conclusion carried forward: the **premise** holds (no entitlement ⇒ the free Personal Team can
provision this bundle id); the remaining blocker is the signing host's locked login keychain,
not this project. That is why this card claims no install and no device evidence.

## 8. What changed in this card (bearer staging)

| File | Change |
|---|---|
| `Sources/HidApp/Hid.entitlements` | the DeviceCheck App Attest entitlement removed; the file is an empty `<dict/>` |
| `Sources/HidCore/AppAttest.swift` (deleted) | the whole App Attest sequence (challenge/attest/assert, COSE→SPKI, SHA-256 helpers) |
| `Sources/HidApp/AppAttestBridge.swift` (deleted) | the DeviceCheck and URLSession boundaries, the `UserDefaults` install store |
| `Tests/HidCoreTests/AppAttestContractTests.swift` (deleted) | the 20 tests of the removed flow |
| `tools/derive_attest_constants.py`, `tools/validate_attest_wire.py` (deleted) | tooling for the removed flow |
| `Sources/HidCore/BrokerAuth.swift` (new) | `BrokerToken` (redacted descriptions), `BrokerTokenRules` (24–512 printable ASCII, no interior whitespace, no `Bearer ` prefix), `BrokerTokenStore` / `StaticBrokerTokenProvider` (fail closed), `BrokerTokenError`, `BrokerOriginRules` (https-only bare origin), `BrokerOriginStore` |
| `Sources/HidApp/BrokerTokenKeychain.swift` (new) | `KeychainBrokerTokenStore` (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, service `com.hid.translator.Hid.broker-token`, delete-then-add) and `UserDefaultsBrokerOriginStore` (non-secret origin only) |
| `Sources/HidApp/BrokerSession.swift` | App Attest seam removed; `bearerToken()` resolves the Keychain token **before** a socket exists; the token is read per request (no minting, no expiry, no refresh); an `authRejected` latch after 401/403/`auth.*` so a refused credential is never retried; ephemeral `URLSession` whose delegate refuses redirects (no credential forwarding); `BrokerConfiguration.isConfigured` now also requires `https`; `/v1/session{,/challenge}` URLs removed; content-free token/origin provisioning API for Settings |
| `Sources/HidApp/AppModel.swift` | `.reattestOnce` removed from the recovery switch; `brokerTokenProvisioned` / `brokerOrigin` / `brokerConfigurationMessage` plus save/clear/refresh methods; content-free `auth.token` diagnostics |
| `Sources/HidApp/SettingsView.swift` | new **Cloud** section: broker address field, write-only `SecureField` token (cleared on save, never pre-filled), Save/Remove, one-line verdict; the version row now reads the bundle instead of the hardcoded `1.0 (1)` |
| `Sources/HidCore/Wire.swift` | `ClientRecovery.reattestOnce` deleted; every `auth.*` code maps to `localModeForSession` (fail closed, no re-authentication) |
| `Sources/HidCore/Diagnostics.swift` | `auth.token` event name added (fields stay an allowlist; `disposition` only) |
| `Sources/HidApp/PrivacyInfo.xcprivacy` | the `UserDefaults` reason kept and re-scoped to the non-secret origin; the token is Keychain-only |
| `project.yml` | `MARKETING_VERSION 1.1`, `CURRENT_PROJECT_VERSION 2` — the installed build is distinguishable from `1.0 (1)` |
| `tools/check_app_static.py` | the App Attest guard replaced by the bearer-auth guard (§3) |
| docs | ADR §1/§2/§5/§7/§8/§9.6/§11/§12, `INTEGRATION-GATES` gate #4 + rows 4/6/7, this file, `README.md`, `docs/INDEX.md`, `docs/SPEC-GAPS.md` (p1) |
| `evidence/tdd/07…`, `08…`, `99…` | the RED/GREEN transcripts of §1 |
| `evidence/ios-build/` (new) | `BUILD-EVIDENCE.md` + `sim.log`, `device-unsigned.log`, `device-signed.log`, `mac-swifttest.log` — the iOS/simulator/device-build and macOS-test transcripts of §5 |

## 9. Smoke procedure for whoever has the device (reproducible, not yet run)

1. On macOS with Xcode 26.2 (27.2 was the only toolchain available so far): `xcodegen generate`,
   then the unsigned simulator build and the device build with
   `DEVELOPMENT_TEAM=<personal team> -allowProvisioningUpdates` (both in `README.md`). The login
   keychain must be unlocked **before** the device build; `codesign --force -s <identity> /tmp/x`
   is the cheapest pre-check.
2. Install with `xcrun devicectl device install app`, launch, confirm the conversation screen.
3. In **Settings → Cloud** set the broker address, then paste the raw token and tap **Save**.
   Confirm the row reads *Saved* and that nothing echoes the value.
4. Negative check, before any happy path: tap a language with the token **removed**. Expect the
   F1 card *Translation failed / Service unavailable* with the source kept, no socket opened, no
   retry and a content-free `event=auth.token disposition=absent` line — never a request.
5. With origin + token set and a reachable broker: tap **Magyar**, say *„Jó napot! Hogyan jutok a
   főpályaudvarra?”*, Stop → partial while speaking, `MAGYAR → DEUTSCH`, German text; tap ▶.
6. Tap **Deutsch**, say *„Nehmen Sie die Linie 4 bis Keleti.”*, Stop → Hungarian text + audio.
7. Deny the microphone in iOS Settings → banner + disabled dock, existing turns readable →
   re-enable → banner clears, dock returns. Airplane mode mid-turn → `No connection` in the card,
   earlier turns untouched → online → next turn works, interrupted turn not resumed.
8. Measure first-partial and voice-end→audible with a synchronized capture, ≥30 turns per
   direction, warm; report p50/p95 against ADR §6. Do not pool cold start or cloud TTS fallback
   into the warm set.
9. Before claiming anything about secrecy: `grep` the built `.app` for the token value and for
   `Bearer ` — the value must not appear, and no diagnostic line may contain it.
