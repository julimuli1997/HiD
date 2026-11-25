# Híd

Native iPhone app for face-to-face **Hungarian ↔ German** speech translation — one phone,
two speakers, one explicit turn at a time. Text first, audio on request.

**Start at [`docs/INDEX.md`](docs/INDEX.md).** It links the approved UX spec, the speech
ADR, the open spec gaps and the integration gates.

```bash
swift test                                        # 109 XCTest cases (HidCore, no iOS needed)
python3 tools/generate_contracts.py --check        # Swift contract sources match contracts/
python3 tools/check_app_static.py                  # HidApp member/label + bearer-auth guard (grep-level)
```

### Build the iPhone app (macOS + Xcode)

```bash
brew install xcodegen                       # 2.44+
xcodegen generate                           # writes Hid.xcodeproj from project.yml

# Compile check on any Mac — no Apple team, no signing identity needed:
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  CODE_SIGNING_ALLOWED=NO build

# Physical device (signing host): the team must be named explicitly, otherwise
# xcodebuild stops with `Signing for "Hid" requires a development team.` The team id is
# a command-line input on purpose — it is never committed to the repo.
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination 'id=<DEVICE_UDID>' \
  DEVELOPMENT_TEAM=<PERSONAL_TEAM_ID> -allowProvisioningUpdates build
```

The app ships **no** credential and **no** endpoint: `Hid.entitlements` is an empty `<dict/>`,
`BrokerBaseURL` is the fail-closed `*.invalid` placeholder, and the broker origin plus the
static bearer token are entered on the device in **Settings → Cloud** (see
`docs/INTEGRATION-GATES.md`, gate #4). A build without them fails closed — it never retries
unauthenticated and never falls back to HTTP.

Tests are `swift test`, **not** `xcodebuild test`: the `Hid` scheme has `testTargets: []`,
so `xcodebuild test` runs zero tests and says so quietly.

## Honest status

| | |
|---|---|
| `HidCore` — turn machine, wire codec, VAD policy, copy deck, diagnostics, bearer-token rules | **built and tested**, Swift 6.2 on Linux and 6.4 on macOS, 109/109 green |
| `HidApp` — SwiftUI + AVFoundation + Keychain-backed bearer auth | **compiles**: unsigned simulator and `generic/platform=iOS` builds, Xcode 27.2 / iOS 27.2 SDK, 0 errors (QC, on this tree) |
| Install on the owner's iPhone | **provisioning, not code**: the app carries no Apple capability and signs with the free Personal Team; the login keychain of the signing host was unavailable to the SSH session last time (`errSecInternalComponent`), so no signed install exists yet |
| Real speech, providers, device latency | **not run** — no token/origin provisioned, no reachable broker (`docs/INTEGRATION-GATES.md` gates 4–7) |

Read [`docs/EVIDENCE.md`](docs/EVIDENCE.md) before quoting anything from this repo as
working, and [`docs/SPEC-GAPS.md`](docs/SPEC-GAPS.md) before changing behaviour: eight
questions the approved design leaves open are answered *provisionally* here and reported at
runtime.

## Layout

```
Sources/HidCore/     platform-independent brain (+ Generated/ from contracts/)
Sources/HidApp/      iOS 17 SwiftUI app (not part of Package.swift)
Tests/HidCoreTests/  109 XCTest cases
contracts/           vendored speech-v1 contract (generator input)
docs/                INDEX · UX spec · ADR · SPEC-GAPS · INTEGRATION-GATES · EVIDENCE
tools/               contract generator · static checks (incl. the bearer-auth guard)
evidence/            TDD transcripts, test logs, toolchain record
```

Not in scope for this candidate: automatic language detection, background/always-listening
capture, persistent history, iPad/landscape, App Store release. Release scope is **personal
sideloading on one iPhone** (owner override of 2026-11-24; ADR §11.5).
