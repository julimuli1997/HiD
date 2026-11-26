# Híd

Native iPhone app for face-to-face **Hungarian ↔ German** speech translation — one phone,
two speakers, one explicit turn at a time. Text first, audio on request.

**Start at [`STATUS.md`](STATUS.md).** It is the single status surface: current build, measured
device turns, open owner items, and the gate state.

Decision records: [`docs/adr/0001-speech-translation.md`](docs/adr/0001-speech-translation.md),
[`docs/adr/0002-home-hosting.md`](docs/adr/0002-home-hosting.md),
[`docs/adr/0003-free-self-hosted-local-pipeline.md`](docs/adr/0003-free-self-hosted-local-pipeline.md).
Integration gates: [`docs/INTEGRATION-GATES.md`](docs/INTEGRATION-GATES.md).
Archived pre-cap documents: [`docs/archive/2026-11-26-doc-cap/`](docs/archive/2026-11-26-doc-cap/).

```bash
swift test                                        # 231 XCTest cases (HidCore, no iOS needed)
python3 tools/generate_contracts.py --check        # Swift contract sources match contracts/
python3 tools/generate_copy_deck.py --check        # the deck still matches the three normative docs
python3 tools/check_app_static.py                  # HidApp member/label/provider cross-check (grep)
python3 tools/check_app_static.py --self-test      # that check's own negative controls
sha256sum -c MANIFEST.sha256                       # every shipped file, no self-entry
```

### Build the iPhone app (macOS + Xcode)

```bash
brew install xcodegen                       # 2.44+
xcodegen generate                           # writes Hid.xcodeproj from project.yml

# Compile check on any Mac — no Apple team, no signing identity needed:
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  CODE_SIGNING_ALLOWED=NO build

# Physical device (signing host, interactive session, login keychain unlocked):
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination 'id=<DEVICE_UDID>' \
  DEVELOPMENT_TEAM=<PERSONAL_TEAM_ID> -allowProvisioningUpdates build
```

Tests are `swift test`, **not** `xcodebuild test`: the `Hid` scheme has `testTargets: []`,
so `xcodebuild test` runs zero tests and says so quietly.

Not in scope for this candidate: automatic language detection, background/always-listening
capture, persistent history, iPad/landscape, App Store release, on-device translation.
