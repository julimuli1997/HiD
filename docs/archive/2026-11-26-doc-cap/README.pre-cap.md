# Híd

Native iPhone app for face-to-face **Hungarian ↔ German** speech translation — one phone,
two speakers, one explicit turn at a time. Text first, audio on request.

**Start at [`docs/INDEX.md`](docs/INDEX.md).** It links the approved UX spec and both deltas,
the three ADRs (speech, home hosting, local pipeline), the open spec gaps, the integration gates
and the changelog.

This tree is candidate **1.1 (6)**: the merge of the v1.2 UX tree (Translation service +
`C-ENTRY`, session consent, the Conversation banner/caption/Play surfaces, the first-run microphone
fix, durable settings) with the **partial-free client delta** (`hasContent` counts gate-released
frames; `stopTapped` finalizes and lets the broker decide) and the **local-provider removal** (no
cloud TTS path, no third-party processor named in the shipped copy). Why: the previous candidate
ended *every* turn against the deployed local broker as "Nothing heard" — the broker emits no
`asr.partial`, and the client treated "no text yet" as "no speech" (audit `t_73f156fd` QCD-101,
QC `t_f09d4914`).

```bash
swift test                                        # 214 XCTest cases (HidCore, no iOS needed)
python3 tools/generate_contracts.py --check        # Swift contract sources match contracts/
python3 tools/generate_copy_deck.py --check        # the deck still matches the three normative docs
python3 tools/check_app_static.py                  # HidApp member/label/provider cross-check (grep)
python3 tools/check_app_static.py --self-test      # that check's own negative controls (21/21)
sha256sum -c MANIFEST.sha256                       # every shipped file, no self-entry
python3 tools/tree_digest.py .                     # the tree digest, with its documented recipe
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
# the team must be named explicitly, otherwise xcodebuild stops with
# `Signing for "Hid" requires a development team.`
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination 'id=<DEVICE_UDID>' \
  DEVELOPMENT_TEAM=<PERSONAL_TEAM_ID> -allowProvisioningUpdates build
```

Tests are `swift test`, **not** `xcodebuild test`: the `Hid` scheme has `testTargets: []`,
so `xcodebuild test` runs zero tests and says so quietly.

## Honest status

| | |
|---|---|
| `HidCore` — turn machine, wire codec, VAD policy, copy deck, setup surfaces, diagnostics | **built and tested**: Swift 6.4.3 on Linux, **214/214 green**, including the partial-free local turn |
| `HidApp` — SwiftUI + AVFoundation, capability-free bearer client, one local audio source | **not compiled for this digest**: the last app-target build (0 errors, Xcode 27.2 / iOS 27.2 SDK) is the 1.1 (5) tree; this candidate changes seven `HidApp` files, so the signing host must recompile before install |
| Install on a physical iPhone | **blocked at signing, not at design**: the free Personal Team `MGUHXFAC67` can sign a capability-free bundle, but the signing host's login keychain is unavailable to a non-interactive session (`errSecInternalComponent`). No signed install, launch or device number exists for 1.1 (6) (gate #6) |
| Hosting | **decided and running on the owner's host** (ADR-002): systemd user unit, loopback `8090`, published tailnet-only over HTTPS/WSS, static bearer verified by digest. Host-side evidence only — not device evidence |
| Providers | **local and ready** (ADR-003): `asr: local:faster-whisper/base-int8`, `mt: local:opus-mt/hu-de+de-hu-int8`, `tts: none`, `legacy.providerKeysPresent: 0`. No external service, no key, no egress |
| Translation quality / device latency | **measured host-side, not approved**: the release audit reports 8 PASS / 5 MAJOR / 17 CRITICAL on its 30-case corpus (HU→DE 2/15) and 3.3 % `asr.timeout`. ADR-003 §10's owner decision is open; gate #7 stays `UNSCORED` |

Read [`docs/EVIDENCE.md`](docs/EVIDENCE.md) before quoting anything from this repo as
working, and [`docs/SPEC-GAPS.md`](docs/SPEC-GAPS.md) before changing behaviour: seven of the
eight historical questions are closed by clause, `B6` was re-decided for a partial-free ASR stage,
and the one that is still open (`g2BackgroundRetention`) is reported at runtime.
[`CHANGELOG.md`](CHANGELOG.md) records what each candidate and document revision decided.

## Layout

```
Sources/HidCore/     platform-independent brain (+ Generated/ from contracts/, CopyDeckTable.swift)
Sources/HidApp/      iOS 17 SwiftUI app (not part of Package.swift)
Tests/HidCoreTests/  214 XCTest cases
UITests/             the two SwiftUI-layer regression tests (need xcodebuild on a Mac)
contracts/           vendored speech-v1 contract (generator input)
docs/                INDEX · UX spec v1.1.1 · v1.2/v1.3 deltas · ADR-001/002/003 · gates · evidence
tools/               contract + copy-deck generators · static app check · tree digest
evidence/            TDD transcripts, test logs, toolchain record
CHANGELOG.md         candidate and document history
```

Not in scope for this candidate: automatic language detection, background/always-listening
capture, persistent history, iPad/landscape, App Store release, on-device translation.
