# Híd — start here

Native iPhone app for **face-to-face Hungarian ↔ German** live speech translation:
one phone, two speakers, one explicit turn at a time.

> **Status of candidate 1.1 (6): the merge of the UX tree and the local-pipeline client delta.**
> `HidCore` (turn machine, wire codec, copy deck, diagnostics, the device-setup surfaces) is built
> and tested with **Swift 6.4.3 on Linux** — **214 XCTest cases, 0 failures**, including the
> partial-free turn that the previous candidate could not complete (see
> [`EVIDENCE.md`](EVIDENCE.md) §0 and audit `t_73f156fd` QCD-101/QCD-105).
>
> The SwiftUI / AVFoundation target (`Sources/HidApp`) is not compiled on the Linux worker; the
> last compile evidence is the **1.1 (5)** tree (identical `HidApp` sources apart from the deltas
> listed in §0 of `EVIDENCE.md`), recorded in `evidence/ios-build/`. **No signed build, install or
> device run exists for this digest** — signing and the device audit belong to the release lane.
>
> Release scope is **personal sideloading on the owner's iPhone 17 / iOS 27.2** with the free
> Personal Team `MGUHXFAC67` and **no Apple capability** (ADR-001 v2.0 §5/§11.5); the address and
> the token are **one atomic, device-only, write-only Keychain item** (delta v1.2 §2.3).
>
> **Hosting and providers are decided (ADR-002 + ADR-003, 2026-11-26):** the broker runs as a
> systemd **user** service on the owner's own host, loopback `8090`, published only to the owner's
> tailnet by `tailscale serve`. The engines are **local** — CPU `faster-whisper` ASR, a direct
> Apache-2.0 OPUS-MT pair, **`tts: none`** — so there is no provider key, no external service and
> no cloud voice. `POST /v1/synthesize` answers `422 tts.voice_unavailable`, and this client has no
> path to it. Numbers and limits: [`LOCAL-STACK-EVIDENCE.md`](LOCAL-STACK-EVIDENCE.md),
> [`BENCHMARK-LOCAL-STACK.md`](BENCHMARK-LOCAL-STACK.md).

## The documents that decide things

| Document | What it is |
|---|---|
| **[`translation-ux-spec.md`](translation-ux-spec.md)** | The approved UX interaction spec, **v1.1.1** (19 sections + §0), byte-identical to `t_f0dd2d47` attachment 173. Source of truth for screens, states, transitions and the base copy deck §17. |
| **[`specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md`](specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md)** | The normative **v1.2 delta** (SPEC_READY by `t_8c395a8d`): the configuration and cloud-consent model, the eight banner ranks, the closed caption, the delta copy deck §10 and transitions `T37`–`T70`. Byte-identical to `t_53913c23` attachment 272. Where it and the base disagree, the delta wins. |
| **[`specs/HID-UX-LOCAL-PROVIDER-DELTA-v1.3.md`](specs/HID-UX-LOCAL-PROVIDER-DELTA-v1.3.md)** | **What the local providers change in the copy deck** (ADR-003 §11.1, audit QCD-105): drops the four `T02a` cloud-play rows, re-words the five strings that named a third-party processor, and records the residual "cloud translation" vocabulary as a design-lane item. Applied by `tools/generate_copy_deck.py`. |
| **[`adr/0001-speech-translation.md`](adr/0001-speech-translation.md)** | ADR-001, **version 2.0** — turn lifecycle, wire contract, deadlines, privacy, build pins, the personal-sideload bearer and the provisioning gates. Vendored from `t_cec4ab1b`, revised by the 2026-11-24 owner override, hosting reconciled 2026-11-26. §3's Azure providers are **superseded by ADR-003**. |
| **[`adr/0002-home-hosting.md`](adr/0002-home-hosting.md)** | ADR-002 — the authority for **where the broker runs**: systemd user unit `hid-broker` on the owner's host, loopback bind, owner-only Tailscale Serve HTTPS/WSS, digest-only static bearer. It **supersedes** ADR-001 §2/§11.3–§11.4 and the Container Apps / Key Vault wording in §5 and §8. |
| **[`adr/0003-free-self-hosted-local-pipeline.md`](adr/0003-free-self-hosted-local-pipeline.md)** | **ADR-003 — the providers are local now.** Supersedes ADR-001 §3: CPU `faster-whisper` ASR + a direct Apache-2.0 OPUS-MT pair on the owner's host, Apple voice for playback, `tts: none`, no egress. Carries the measured limits, the pinned model digests and the **open owner decision** about Hungarian→German quality (§10). |
| **[`SPEECH-V1-LOCAL-DELTA.md`](SPEECH-V1-LOCAL-DELTA.md)** | **What the local switch changes in `speech-v1`**: no `asr.partial` at all (and the client change that this requires, or every turn is discarded), the new deadlines, synthesis closed, consent copy corrected, concurrency 1. Read before touching the protocol. |
| **[`BENCHMARK-LOCAL-STACK.md`](BENCHMARK-LOCAL-STACK.md)** · [`LOCAL-STACK-EVIDENCE.md`](LOCAL-STACK-EVIDENCE.md) | The evidence behind ADR-003: latency, peak RSS, WER per configuration, verbatim transcripts, the pinned model digests and the live `healthz`. Host-side measurements — not device evidence. |
| **[`INTEGRATION-GATES.md`](INTEGRATION-GATES.md)** | Everything that is *not* in this repository (WebRTC VAD, ML Kit packs, the owner-issued token and runtime origin, a signing host, a device) and exactly what each gate blocks. Gate #5 separates **provider readiness** from **hosting**; Azure is withdrawn. |
| **[`SPEC-GAPS.md`](SPEC-GAPS.md)** | **Read this before changing any behaviour.** The questions the base design and ADR left open (B1–B6, G1/G2). B6 (`F7` "Nothing heard") is now decided by the **broker**, not by an empty local buffer — §B6 records the change and why. |
| [`RUNBOOK-DEPLOYMENT.md`](RUNBOOK-DEPLOYMENT.md) · [`DEPLOYMENT-INVENTORY.md`](DEPLOYMENT-INVENTORY.md) | How the broker is deployed on the owner's host and what the deployment actually is, with command-level evidence. |
| [`RUNBOOK-LOCAL-STACK.md`](RUNBOOK-LOCAL-STACK.md) | Install, verify, run and roll back the local engines: cache layout, disk bound, service limits, troubleshooting. |
| [`../contracts/`](../contracts/) | The broker's own `speech-v1` contract files, vendored. The Swift enums/tables are **generated** from them (`tools/generate_contracts.py`). |
| [`upstream/`](upstream/) | The independent UX QC report, and the digest record for the vendored upstream files (`SHA256SUMS.txt`): live digests, import-time values and every intentional divergence labelled separately. |
| [`../CHANGELOG.md`](../CHANGELOG.md) | What changed in these documents and candidates, when, and why. |

## What is where

| Path | Contents |
|---|---|
| `Sources/HidCore/` | Platform-independent app brain: turn machine, wire codec, VAD gate policy, copy deck, device-setup surfaces, diagnostics. **Builds on macOS and Linux.** |
| `Sources/HidCore/Generated/` | Generated from `contracts/*.json`. Never edit by hand. |
| `Sources/HidCore/CopyDeckTable.swift` | Generated from the three documents in `docs/` by `tools/generate_copy_deck.py`. Never edit by hand. |
| `Sources/HidApp/` | SwiftUI + AVFoundation app (iOS 17). Not in `Package.swift` — it needs Xcode. |
| `Tests/HidCoreTests/` | 221 XCTest cases: state machine, fencing, playback gating, timings, VAD, wire, contract drift, copy deck, the v1.2 surfaces, the partial-free local turn, the audio-route policy (which route changes may end a capture), diagnostics. |
| `tools/generate_contracts.py` | Regenerates `Generated/`; `--check` fails if it drifted. |
| `tools/generate_copy_deck.py` | Regenerates `CopyDeckTable.swift` from the spec + both deltas; `--check` fails if it drifted. |
| `tools/check_app_static.py` | Grep-level cross-check of the app layer (member names, copy keys, bearer-auth rules, the four local-provider rules that keep cloud TTS and provider names out, and the realtime-tap isolation rules from the 1.1 (7) SIGTRAP). `--self-test` fires the negative controls — **25** in total; the four realtime-tap controls additionally require their own message, not just any problem. |
| `tools/tree_digest.py` | The documented tree-digest recipe: one sha256 over the sorted `sha256  path` lines of the shipped files. Used to compare two extractions of the same archive on different hosts. |
| `project.yml` | XcodeGen spec for the iOS app target (`xcodegen generate`); `MARKETING_VERSION 1.1`, `CURRENT_PROJECT_VERSION 8`. |
| `evidence/` | TDD transcripts (RED/GREEN per cycle), test logs, environment record. |

## Reproduce the verified part (any Linux or macOS box)

```bash
# Swift 6.4 toolchain. On macOS the ADR §10 pin says Xcode 26.2; the measured runs used
# Xcode 27.2 (27B52) — a recorded deviation, not a silent re-pin (EVIDENCE §7).
swift test                                        # 214 tests, 0 failures
python3 tools/generate_contracts.py --check       # generated sources match contracts/
python3 tools/generate_copy_deck.py --check       # the deck matches the three normative documents
python3 tools/check_app_static.py                # app-layer member/label/provider cross-check
python3 tools/check_app_static.py --self-test     # 21/21 negative controls must fire
sha256sum -c MANIFEST.sha256                      # every row OK, no self-entry
python3 tools/tree_digest.py .                    # the tree digest, with its recipe
```

Linux needs the Swift runtime dependencies; `evidence/linux-swift-setup.md` records the
exact versions used for the runs in `evidence/tdd/`.

## Build the iPhone app (macOS + Xcode only)

```bash
brew install xcodegen                       # 2.44+
xcodegen generate                           # writes Hid.xcodeproj from project.yml

# Compile check on any Mac — no team, no signing identity:
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  CODE_SIGNING_ALLOWED=NO build

# Device build on a signing host whose login keychain is unlocked for this
# interactive session. The team id and the device UDID are command-line inputs;
# neither is committed, and an SSH-only session is not a substitute.
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination 'id=<DEVICE_UDID>' \
  DEVELOPMENT_TEAM=<PERSONAL_TEAM_ID> -allowProvisioningUpdates build
```

Use `swift test` for tests. The `Hid` scheme declares `testTargets: []`, so
`xcodebuild test` executes zero tests without failing — it is not a test command here.

Last compile evidence is the **1.1 (5)** tree (Xcode 27.2 / iOS 27.2 SDK, simulator and
device-SDK unsigned builds green, 0 errors): `evidence/ios-build/`. Candidate 1.1 (6) changes
`Playback.swift`, `BrokerSession.swift`, `AppModel.swift`, `AudioCapture.swift`,
`ConversationView.swift`, `DockView.swift` and `Sheets.swift`, so the app target **must be
recompiled on the signing host** before it can be installed.

Then close the gates in [`INTEGRATION-GATES.md`](INTEGRATION-GATES.md). Two are independent and
neither substitutes for the other:

1. **Host and credential (gates #4, #5b).** Enter the tailnet HTTPS origin and the bearer token
   on the device in **Settings → Translation service → Private broker** (`C-ENTRY`). Both are
   written as **one atomic Keychain item**; the token field is write-only and never read back.
   `BrokerBaseURL` stays at the `*.invalid` placeholder so an unprovisioned build refuses cloud
   mode rather than silently using something else.
2. **Engines (gates #5a′, #5c′).** Closed on the host: `asr: local:faster-whisper/base-int8`,
   `mt: local:opus-mt/hu-de+de-hu-int8`, `tts: none`, both ready. The **quality** ceiling
   (Hungarian→German) is ADR-003 §10 and remains an owner decision.

## One thing to internalise

The **product rules** live in `HidCore` and are tested there. If you find yourself adding an
`if` to a SwiftUI view that decides *what happens next* (rather than how it looks), it
belongs in `ConversationMachine` with a failing test first.
