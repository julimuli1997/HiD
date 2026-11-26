# iOS build evidence — this exact digest, on the signing host

> **Historical record — candidate 1.1 (3) / (5), not 1.1 (6).** Everything below was run on the
> 1.1 (3)/(5) source tarballs. **Candidate 1.1 (6) has no signed build, no install and no launch**:
> it changes `Sources/HidApp/{Playback,BrokerSession,AppModel,AudioCapture,ConversationView,DockView,Sheets}.swift`,
> so the app target must be recompiled on the signing host before any install. The 1.1 (5)
> install record (`devicectl`: `1.1 (5)`, container `0521AEF9-…`) proves the toolchain, the team
> and the install command — not this candidate. Keep reading as history, not as a claim about 1.1 (6).

Everything below was run on the packaged tarball, extracted to a throwaway directory
(`/tmp/hidq-5711d156/hid-translator`), never on an edited tree.

| | |
|---|---|
| Host | `your-host.local`, macOS **27.2.0** (Darwin 27.2.0), arm64 (T8132) |
| Xcode | **27.2 (27B52)**, iOS SDK 27.2 |
| Swift (macOS) | **6.4.2** (swiftlang-6.4.2.1.9), target `arm64-apple-macosx27.2.0` |
| XcodeGen | 2.46.0 |
| Artifact | `/tmp/hid-translator-t_5711d156.tar.gz`, sha256 `34313cd5…4856aa`, **183 382 B** |
| Tree check | `sha256sum -c MANIFEST.sha256` → **73 OK** before, and again after every build below |
| Signing host caveat | the login keychain is not available to this SSH session, so `codesign` fails for any binary (`errSecInternalComponent`) — a host fact, not a project fact |

## 1. Project generation

```
xcodegen --version            → Version: 2.46.0
xcodegen generate             → Created project at …/Hid.xcodeproj
sha256sum -c MANIFEST.sha256  → 73 OK   (generation did not rewrite the tree)
```

## 2. Unsigned simulator build — PASS

```
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build
→ ** BUILD SUCCEEDED **   exit 0   ·  0 `error:` lines  ·  0 compiler warnings
```
The single `warning:` line in the log is the AppIntents metadata processor
(`Metadata extraction skipped, no AppIntents.framework dependency found`), not a compiler
diagnostic. Log: `sim.log` (191 899 B, sha256 `376bada6…449d9a`).

## 3. Unsigned device build (`generic/platform=iOS`) — PASS

```
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
→ ** BUILD SUCCEEDED **   exit 0   ·  0 `error:` lines  ·  0 non-AppIntents warnings
```
Log: `device-unsigned.log` (91 957 B, sha256 `fa71729b…383c62`).

## 4. Signed device build with the personal team — **compiles and links, signing blocked**

```
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination "id=00000000-0000000000000000" \
  DEVELOPMENT_TEAM=MGUHXFAC67 CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates build
→ exit 65, ** BUILD FAILED **, 0 `error:` lines
   Provisioning Profile: "iOS Team Provisioning Profile: com.hid.translator.Hid"   ← provisioning OK
   …/Hid.app/Hid.debug.dylib: errSecInternalComponent                              ← signing, host keychain
```

The product of that run is a complete, **unsigned** device bundle — proof that the target
compiled and linked for the phone:

```
Hid.app/Info.plist  CFBundleIdentifier            com.hid.translator.Hid
                    CFBundleShortVersionString    1.1
                    CFBundleVersion               2
                    BrokerBaseURL                 https://speech-broker.not-provisioned.invalid
                    MinimumOSVersion              17.0
                    UIDeviceFamily                [1]
Hid.app/Hid         Mach-O 64-bit executable arm64
codesign -d --entitlements - Hid.app  →  "code object is not signed at all"   (nothing claimed)
```

So: **compile + link for the device: PASS. Signing: BLOCKED on the host keychain** — exactly
the blocker QC recorded, reproduced independently on this digest. Do not read this as an
install or a launch.

Log: `device-signed.log` (19 915 B, sha256 `73e450b9…8e7046`).

## 5. Cross-toolchain tests on macOS — PASS

```
swift test                    → Executed 109 tests, with 0 failures
python3 tools/generate_contracts.py --check → generated contract sources are up to date
python3 tools/check_app_static.py           → 0 problems
sha256sum -c MANIFEST.sha256                → 73 OK (build steps left the tree untouched)
```
Log: `mac-swifttest.log` (26 129 B, sha256 `aec93fbe…21cc00`).

## 6. What this does **not** show

- A signed build, an install, a launch, a turned-on microphone, a broker request, or any
  accuracy/latency/recovery/egress number. All of that still requires the keychain, a token,
  a reachable origin and the device — QC owns it.
- The Xcode 26.2 pin of ADR §10: only 27.2 is installed. The tree compiles with 27.2; the pin
  remains an unverified intent.

## 7. Candidate 1.1 (3) — re-run 2026-11-26 (supersedes §1–§5 for this digest)

Sections 1–5 above are the **1.1 (2)** staging runs and stay as history. For the archive handed to
downstream QC (`1.1 (3)`) the whole series was re-run on a fresh copy of that archive:

| Step | Log | Result |
|---|---|---|
| `xcodegen generate` | `xcodegen.log` | clean |
| Simulator build (`iPhone 17`, `CODE_SIGNING_ALLOWED=NO`) | `sim.log` | `BUILD SUCCEEDED`, exit 0 |
| Device-SDK build (`generic/platform=iOS`, unsigned) | `device-unsigned.log` | `BUILD SUCCEEDED`, exit 0 |
| Signed build for `00000000-0000000000000000`, team `MGUHXFAC67` | `device-signed.log` | compiled, linked, **provisioning profile created**, then `CodeSign` → `errSecInternalComponent`, **exit 65** |
| `swift test` on the host toolchain | `mac-swifttest.log` | **140 tests, 0 failures** |
| Toolchain / host | `environment.log` | macOS 27.2.1 (26B131) arm64, Xcode 27.2 (27B52), iOS 27.2 SDK, XcodeGen 2.46.0, Swift 6.4.2 |

`SUMMARY.log` is the machine-written digest of the five statuses. The product that did build is
`1.1 (3)`, `MinimumOSVersion 17.0`, with the narrowed microphone sentence and an **empty**
entitlements file; `codesign -d` reports "code object is not signed at all", and
`xcrun devicectl list devices` lists **only simulated devices** — the paired iPhone is not present,
so nothing could be installed or launched even with a working keychain.

The exact owner actions are in `docs/EVIDENCE.md` §10.3: unlock and authorise the signing key in an
**interactive** login session, and connect/wake/unlock the paired iPhone. Neither is something an
SSH session can do, and neither was attempted around.

## 8. Candidate 1.1 (3) **rework** — this tree, 2026-11-26 (supersedes §7 for the shipped files)

Sections 1–7 stay as history. Everything in this directory now comes from **one run of one
extraction**, the rework that closes QC `t_38b910cb` F-1, F-2 and F-3. There is no second generation
of these logs in the tree: the previous `device-signed.log` is **withdrawn**, because no signed build
was attempted for this tree and a log of another tree is not evidence for this one.

| | |
|---|---|
| Source snapshot the run used | `hid-rework-source.tar.gz`, sha256 `9af326b1…c27ee`, **378 956 B** |
| Tree digest of that extraction | `3730e8723f169d417dadb298d58ddf154e1174d56f241cc4a9103bd6e62ae37b` |
| Extraction | `/tmp/hidrw-A4/hid-translator` on the signing host, from the snapshot above |
| Host / toolchain | macOS 27.2.1 (26B131) arm64, Xcode **27.2 (27B52)**, iOS 27.2 SDK, XcodeGen 2.46.0, Apple Swift **6.4.2** |
| Manifest before the run | **99 / 99 OK** (`manifest_rows=99`, `SELF_ENTRY=absent`) |
| Upstream pins | **9 / 9 OK** |

| Step | Log | Result |
|---|---|---|
| `xcodegen generate` | `xcodegen.log` | clean, exit 0 |
| Simulator build (`generic/platform=iOS Simulator`, `CODE_SIGNING_ALLOWED=NO`) | `sim.log` | **`BUILD SUCCEEDED`**, exit 0 |
| Device-SDK build (`generic/platform=iOS`, unsigned) | `device-unsigned.log` | **`BUILD SUCCEEDED`**, exit 0 |
| `swift test` on the host toolchain | `mac-swifttest.log` | **155 tests, 0 failures** (6.4.2) |
| `generate_contracts.py --check`, `generate_copy_deck.py --check`, `check_app_static.py` | `mac-swifttest.log` | exit 0 / exit 0 / exit 0 |
| Signing | `keysigning-blocked.log` | **not attempted** — measured instead: `security show-keychain-info` → "User interaction is not allowed." (exit 36) |

**Why the snapshot and the shipped archive are not byte-identical, and why that is stated instead of
hidden.** A build log cannot be part of the artifact it attests: writing these files changes the tree,
so the archive that ships is tarred *after* this run and has a different tree digest and manifest
(100 rows — §11.2 of `docs/EVIDENCE.md` gives the arithmetic). The diff is enumerated, not waved at,
and the verification bundle carries it as machine-written output (`diff-vs-run-extraction.txt`):

| What differs between the extraction this run used and the shipped archive | Why |
|---|---|
| `MANIFEST.sha256` | regenerated after the run, last |
| `evidence/linux-checks.log` | regenerated after the run: the green acceptance log (F-3) |
| `docs/EVIDENCE.md` | §11 was added after the run (documentation only) |
| `evidence/ios-build/BUILD-EVIDENCE.md` | this §8 was added after the run (documentation only) |

Four files, and no others. The `.log` files in this directory are **byte-identical** in the shipped
archive — they are this run's output, which is the point of shipping them. Nothing else — no source
file, no test, no deck, no contract, no `project.yml` — differs. That is the claim the second run
checks: it extracts the **shipped** archive, re-derives the tree digest and builds it. Its logs travel
in the `BUILD-EVIDENCE-t_c4da9880.tar.gz` bundle that the handoff pins by SHA-256, not in this
directory, because a run that verifies the archive cannot change it.

**The manifest check inside `mac-swifttest.log` ends `manifest_check_exit=1`, and that is expected.**
The run writes the very files the checked-out manifest lists, so exactly those rows fail and nothing
else does: `manifest_failed_rows=5`, `differs_outside_evidence=0`, and the five names printed are
`evidence/ios-build/{device-unsigned,environment,mac-swifttest,sim,xcodegen}.log`. The shipped
manifest is regenerated after the run and verifies **100 / 100** in a fresh extraction.

`SUMMARY.log` is the machine-written record of the run: the archive and tree digest it used, the six
step statuses, the built product (`com.hid.translator.Hid`, `1.1`, build `3`, `MinimumOSVersion 17.0`,
`BrokerBaseURL` = the `*.invalid` placeholder, `codesign -d` → "code object is not signed at all"),
and the SHA-256 of every log it wrote.

**What this is not:** no signed build, no install, no launch, no VoiceOver pass, no Dynamic Type
render, no device measurement, no broker request. `xcrun devicectl` in `environment.log` shows the
paired iPhone as this session sees it; whether the phone is connected is not a claim of this
document, and installing is gate `t_f40a78f6`'s job.

## 9. Candidate **1.1 (4)** — this tree, 2026-11-26 (supersedes §7 and §8 for the shipped files)

Sections 1–8 stay as history. Every `.log` in this directory is now **one run of this tree**, the
first-run microphone fix. §8's rule is why the 1.1 (3) logs were replaced rather than added to: one
generation, this tree's. `keysigning-blocked.log` is gone with them — signing works from the GUI
session now, so a log measuring the old blocker would be an inherited artefact, and the signed run for
this digest lives in the pinned bundle (§9.2).

| | | |
|---|---|---|
| Extraction (host) | `/tmp/hid-fixA2/tree` on the signing host — rsync'd from the working tree **without** `evidence/ios-build/*.log`, so the files this run wrote are the files that ship | |
| Run window (UTC) | `2026-11-26T13:07:47Z` → `2026-11-26T13:09:06Z` | |
| Host / toolchain | macOS **27.2.1 (26B131)** arm64, Xcode **27.2 (27B52)**, iOS 27.2 SDK, XcodeGen **2.46.0**, Apple Swift **6.4.2** | |
| Product pins | `MARKETING_VERSION 1.1`, `CURRENT_PROJECT_VERSION 4`, `mic_usage_string_hits=1` | |
| Tree digest of the extraction (excludes `.build/` and the generated `Hid.xcodeproj/`) | `abdd74b34090bdda624fc6dca2c9dd4781404af9deab0f365dffe84bfe68af3c` | |

| Step | Log (sha256, first 8) | Result |
|---|---|---|
| `xcodegen generate` | `xcodegen.log` `9aa8c4bb` | clean, exit 0 |
| Simulator build (`iPhone 17`, `CODE_SIGNING_ALLOWED=NO`) | `sim.log` `97346554` | **`BUILD SUCCEEDED`**, exit 0 |
| Device-SDK build (`generic/platform=iOS`, unsigned) | `device-unsigned.log` `36046820` | **`BUILD SUCCEEDED`**, exit 0 |
| `swift test` on the host toolchain | `mac-swifttest.log` `5d113ad7` | **166 tests, 0 failures** (6.4.2) |
| environment / identity | `environment.log` `7e0d8098` | macOS 27.2.1, Xcode 27.2, XcodeGen 2.46.0, Swift 6.4.2 |

`SUMMARY.log` is the machine-written record: the tree digest, the three step statuses, the `BUILD
SUCCEEDED` line, the test count, and the built product read back from `Info.plist` —
`com.hid.translator.Hid`, `1.1`, build **4**, `NSMicrophoneUsageDescription` = `Híd uses the
microphone only while you hold a turn.`, `BrokerBaseURL` = the `*.not-provisioned.invalid` placeholder.

### 9.1 Why this run is on the working tree and not on an archive

A build log cannot be part of the artefact it attests (§8). This run therefore compiles the tree
**before** `MANIFEST.sha256`, `evidence/linux-checks.log`, `docs/EVIDENCE.md` §12 and this §9 are
written, and the archive that ships is tarred last.

The binding is a machine-written diff, not a sentence. Run B (`diff-vs-run-extraction.txt`, in the
pinned bundle) compares the shipped extraction against this run's extraction and reports **four
differing files and no others**:

| Differs | Why |
|---|---|
| `MANIFEST.sha256` | regenerated after the run, last |
| `evidence/linux-checks.log` | the acceptance log of the final manifest |
| `docs/EVIDENCE.md` | §12 added after the run (documentation) |
| `evidence/ios-build/BUILD-EVIDENCE.md` | this §9 added after the run (documentation) |

and **six files present only in the shipped tree** — the log set this run wrote, which was excluded
from the extraction on purpose so that the shipped copies are its own output. Their byte identity is
checkable inside the shipped tree, because `SUMMARY.log` records the SHA-256 of each one it wrote:

```
7e0d8098…  environment.log        9aa8c4bb…  xcodegen.log
97346554…  sim.log                36046820…  device-unsigned.log
5d113ad7…  mac-swifttest.log
```

`sha256sum evidence/ios-build/*.log` in a fresh extraction of the shipped archive reproduces exactly
those five values. No source file, test, deck, contract or `project.yml` appears in either list.

### 9.2 The signed run and the device

The signature and the install are the one thing this directory must not fake. The signing key is only
usable from an **interactive** GUI session (a non-interactive SSH session measures
`errSecInternalComponent` / "User interaction is not allowed"), so the signed build, `codesign --verify`,
`devicectl` install and `devicectl` launch are staged as an inspectable `.command` and executed in the
GUI login session against a **fresh extraction of the shipped digest**. Their logs
(`device-signed.log`, `install.log`, `launch.log`, `device-details.json`) are in the pinned bundle.

What the native permission prompt does next — whether the owner taps `Allow` or `Don't Allow`, and
what the app then shows — is the owner's interaction, not this package's evidence. `docs/EVIDENCE.md`
§12.5 states that boundary; nothing here claims a grant.

### 9.3 What this is not

No VoiceOver pass, no Dynamic Type render, no device measurement, no broker request, no provider turn,
no latency or accuracy number, and no claim that the microphone is enabled on the phone. Gate
`t_73f156fd` stays **NO-GO** and the independent install gate `t_f40a78f6` still owns the signed
verification verdict.


## 10. Candidate **1.1 (5)** — this tree, 2026-11-26 (supersedes §9 for the shipped files)

Sections 1–9 stay as history. Every `.log` in this directory is now **one run of this tree**, the
settings-survival and banner-dispatch fix, except `BUILD-EVIDENCE.md` itself. The rule of §9.1 is
unchanged: a build log cannot be part of the artefact it attests, so this run compiled the tree
**before** `MANIFEST.sha256`, `evidence/linux-checks.log`, `docs/EVIDENCE.md` §13 and this §10 were
written, and the archive was tarred last.

| | | |
|---|---|---|
| Extraction (host) | `/tmp/hid-run` on the signing host — the working tree **without** `evidence/ios-build/*.log`, `evidence/linux-checks.log` and `MANIFEST.sha256`, so the files this run wrote are the files that ship | |
| Run window (UTC) | `2026-11-26T13:35:44Z` → `2026-11-26T13:37:50Z` | |
| Host / toolchain | macOS **27.2.1 (26B131)** arm64, Xcode **27.2 (27B52)**, iOS 27.2 SDK, XcodeGen **2.46.0**, Apple Swift **6.4.2** | |
| Product pins | `MARKETING_VERSION 1.1`, `CURRENT_PROJECT_VERSION 5`, `ui_test_target=1`, `mic_usage_string_hits=1` | |
| Tree digest of the extraction (excludes `.build/` and the generated `Hid.xcodeproj/`) | `2bcbd4db4c9812bb49fd3ec1ecdacd4d1525b7c8a83290fb2cb00dc86e0ae60e` | |

| Step | Log | Result |
|---|---|---|
| `xcodegen generate` | `xcodegen.log` | clean, exit 0, `Created project at …/Hid.xcodeproj` |
| Simulator build (`generic/platform=iOS Simulator`, no signing) | `sim.log` | **`BUILD SUCCEEDED`**, exit 0 |
| Device-SDK build (`generic/platform=iOS`, unsigned) | `device-unsigned.log` | **`BUILD SUCCEEDED`**, exit 0 |
| `swift test` on the host toolchain | `mac-swifttest.log` | **188 tests, 0 failures** (Swift 6.4.2) |
| **UI tests** (`xcodebuild test`, iPhone 17 simulator) | `../tdd/13-ui-settings-GREEN.log` | **2 tests, 0 failures** — the two tests that fail on 1.1 (4) |
| environment / identity | `environment.log` | macOS 27.2.1, Xcode 27.2, XcodeGen 2.46.0, Swift 6.4.2 |

`SUMMARY.log` is the machine-written record of the five statuses, the tree digest, the test totals and
the product read back from the built `Info.plist`: `com.hid.translator.Hid`, `1.1`, build **5**,
`NSMicrophoneUsageDescription` = `Híd uses the microphone only while you hold a turn.`,
`BrokerBaseURL` = the `*.not-provisioned.invalid` placeholder.

### 10.1 Why the UI-test logs are in `evidence/tdd/`

`evidence/tdd/13-ui-settings-{RED,GREEN}.log` are the two runs of `UITests/HidUITests.swift`. They are
TDD logs (RED before GREEN), so they live with the other RED/GREEN pairs rather than with the build
matrix; `SUMMARY.log` records the GREEN one's digest with the rest.

### 10.2 The signed run and the device

The signing key is only usable from an **interactive** GUI login session (a non-interactive SSH session
measures `errSecInternalComponent`), so the signed build, `codesign --verify`, `devicectl` install and
the launch attempt were staged as an inspectable `.command` and executed in that session
(`security show-keychain-info` → `no-timeout`, `console_user=julimuli1997`). Their logs —
`01-session`, `02-device-signed`, `03-product`, `04-codesign`, `05-install`, `06-launch-console` — are
in the pinned bundle (`BUILD-EVIDENCE-t_2207946a.tar.gz`, `signed/`).

* **Signed build:** `BUILD SUCCEEDED`, exit 0, 0 `error:` lines, `1.1 (5)`, `MinimumOSVersion 17.0`.
* **Signature:** `codesign --verify --deep --strict` → `valid on disk`, `satisfies its Designated
  Requirement`; `Authority=Apple Development: you@example.com (68C23VJ72V)`,
  `TeamIdentifier=MGUHXFAC67`; entitlements `application-identifier`, `team-identifier`,
  `get-task-allow` — no capability.
* **Install:** `devicectl device install app` → exit 0, `App installed`, container
  `0521AEF9-5C08-4A7C-AAE0-18B23AB5B551`.
* **Cold relaunch: not performed — the phone was locked.** Two attempts, twenty minutes apart:
  `FBSOpenApplicationErrorDomain error 7 / Locked` ("Unable to launch com.hid.translator.Hid because
  the device was not, or could not be, unlocked"). This is a device-state fact, not a project fact: the
  same `devicectl device process launch` returned exit 0 on 1.1 (4) when the phone was unlocked. The
  owner's unlock is the missing input, and the handoff names it.
* **Binding the signed binary to this tree:** the signed bundle's `Hid.debug.dylib` contains
  `settings.persist`, `BannerActionDispatch`, `settings.autoplay` and `nav.settings.gear`; none of those
  strings exist in 1.1 (4)'s binary.

### 10.3 What this is not

No VoiceOver pass, no Dynamic Type render, no device measurement, no broker request, no provider turn,
no microphone capture, no on-device settings round-trip, no latency or accuracy number. Gate
`t_73f156fd` stays **NO-GO**; the independent install gate `t_f40a78f6` and the independent
re-verifications `t_f09d4914` / `t_7497c898` still own their verdicts.
