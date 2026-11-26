# Híd — start here

Native iPhone app for **face-to-face Hungarian ↔ German** live speech translation:
one phone, two speakers, one explicit turn at a time.

> **Status of this candidate: bearer-auth staging digest, source-complete and compile-verified.**
> `HidCore` (the whole turn machine, wire codec, copy deck, diagnostics and the bearer-token
> rules) is built and tested with **Swift 6.2 on Linux and Swift 6.4 on macOS** — 109 XCTest
> cases, run for real. The SwiftUI / AVFoundation target (`Sources/HidApp`) **compiles**: an
> unsigned simulator build with Xcode 27.2 (iOS 27.2 SDK) is green with zero errors, and QC
> device-built the App-Attest-free tree for `generic/platform=iOS` with 0 errors/0 warnings.
> Release scope is **personal sideloading on the owner's iPhone** with the free Personal Team
> (owner override of 2026-11-24; App Attest removed, static bearer token in the device-only
> Keychain). It is **not installed anywhere yet**: the signing host's login keychain was
> unavailable to the SSH session. Hosting is decided — the existing broker on `your-host`
> behind owner-only Tailscale Serve, see [`adr/0002-home-hosting.md`](adr/0002-home-hosting.md);
> a bearer token **is** issued on that host, the tailnet origin **is published**
> (`https://your-host.tailnet.ts.net`, tailnet only, HTTPS health `200`, WSS probe PASS), and
> the env-wiring fix means owner keys will take effect — but provider credentials are **not yet
> configured**, so no cloud turn has run end to end. See
> [`EVIDENCE.md`](EVIDENCE.md) for the exact pass/fail/untested ledger, and
> [`DEPLOYMENT-INVENTORY.md`](DEPLOYMENT-INVENTORY.md) for the pinned deployment facts, before
> treating anything here as working.

> **Provider decision superseded — 2026-11-26.** The owner has moved Híd to a **free self-hosted
> stack**: no Azure Speech, no Azure Translator, no paid or metered cloud inference, no external
> fallback. [`adr/0003-free-self-hosted-local-pipeline.md`](adr/0003-free-self-hosted-local-pipeline.md)
> supersedes ADR-001 §3 and the Azure provider gates, and **measures** what local CPU ASR + MT can
> actually do on the owner's host rather than promising it. Headline finding: German→Hungarian is
> usable at ~1.4 s per turn; **Hungarian→German is not usable at interactive latency** with any
> model that fits. The stack **is now deployed and working on the host**
> (`asr: local:faster-whisper/base-int8`, `mt: local:opus-mt/hu-de+de-hu-int8`, `tts: none`,
> `deadlinesMs.asrFinal: 3000`) — live turns, digests, latency, memory and the honest limitations
> are in [`LOCAL-STACK-EVIDENCE.md`](LOCAL-STACK-EVIDENCE.md). Still open: the owner decision in
> ADR-003 §10, and the client's partial-free-ASR change (`t_2c30250d`).
> Numbers and transcripts: [`BENCHMARK-LOCAL-STACK.md`](BENCHMARK-LOCAL-STACK.md).

## The documents that decide things

| Document | What it is |
|---|---|
| **[`translation-ux-spec.md`](translation-ux-spec.md)** | The approved UX interaction spec (v1.0, 19 sections), vendored unchanged from `t_5a176d33`. Source of truth for screens, states, transitions T1–T32 and copy. |
| **[`adr/0001-speech-translation.md`](adr/0001-speech-translation.md)** | ADR-001 — providers, turn lifecycle, wire contract, deadlines, privacy, build pins, provisioning gates. Vendored from the pipeline bundle `t_cec4ab1b`. |
| **[`adr/0002-home-hosting.md`](adr/0002-home-hosting.md)** | **ADR-002 — where the broker runs.** Supersedes ADR-001's Azure Container Apps / Key Vault / managed identity hosting scope: systemd user service on `your-host`, loopback bind, owner-only Tailscale Serve HTTPS/WSS, digest-only static bearer, provider keys in a 0600 env file. Read this instead of ADR-001 §2/§11.3–§11.4 for anything about hosting. |
| **[`adr/0003-free-self-hosted-local-pipeline.md`](adr/0003-free-self-hosted-local-pipeline.md)** | **ADR-003 — the providers are local now.** Supersedes ADR-001 §3 (Azure Speech/Translator/TTS) and the Azure provider gates: CPU `faster-whisper` ASR + a direct Apache-2.0 OPUS-MT pair, on-device Apple voice for playback, nothing leaving the host. Carries the measured limits, the pinned model digests, and the **open owner decision** about Hungarian→German quality. Read this instead of ADR-001 §3. |
| **[`BENCHMARK-LOCAL-STACK.md`](BENCHMARK-LOCAL-STACK.md)** | **The evidence behind ADR-003.** Latency, peak RSS, WER per configuration and the *verbatim* transcripts for both directions, on this host, reproducible from the scripts in `evidence/benchmark-scripts/`. Also records the Marian conversion defect and the rejected tiers. |
| **[`SPEECH-V1-LOCAL-DELTA.md`](SPEECH-V1-LOCAL-DELTA.md)** | **What the local switch changes in `speech-v1`,** derived from the client's decoder: no partials (and the client-side `hasContent` change that this *requires* or every turn is discarded), new deadlines, synthesis closed, consent copy corrected, concurrency 1. Read before touching the protocol. |
| **[`RUNBOOK-LOCAL-STACK.md`](RUNBOOK-LOCAL-STACK.md)** | How to install, verify, run and roll back the local engines: cache layout and disk bound, the source-`</s>` requirement, service limits, troubleshooting. |
| **[`RUNBOOK-DEPLOYMENT.md`](RUNBOOK-DEPLOYMENT.md)** | **How to operate that deployment:** verify, start/stop/restart, issue and rotate the token, provision provider keys, publish the tailnet origin, roll back, and the failure-code table (401 vs 503, `curl` exit 7, certificate hangs). |
| **[`DEPLOYMENT-INVENTORY.md`](DEPLOYMENT-INVENTORY.md)** | The pinned audit record: repo commit, deployed revision, unit and port, the full endpoint/auth/status contract, and the command-by-command evidence behind every hosting claim — plus what is explicitly *not* verified. |
| **[`SPEC-GAPS.md`](SPEC-GAPS.md)** | **Read this before changing any behaviour.** The eight questions the approved design and ADR do not answer (B1–B6 from QC `t_9f9d6f43`, plus G1/G2). The app takes the documented provisional decision and reports it at runtime. |
| **[`INTEGRATION-GATES.md`](INTEGRATION-GATES.md)** | Everything that is *not* in this repository (WebRTC VAD, whisper.cpp, ML Kit packs, the owner-issued token/origin, the external speech providers, a Mac) and exactly what each gate blocks. Gate #5 now separates **provider credentials** from **home hosting**. |
| [`contracts/`](../contracts/) | The broker's own `speech-v1` contract files, vendored. The Swift enums/tables are **generated** from them (`tools/generate_contracts.py`). |
| [`upstream/`](upstream/) | The independent UX QC report and the SHA-256 of every upstream file, so provenance is checkable. |
| [`CHANGELOG.md`](CHANGELOG.md) | What changed in these documents, when, and why. |

## What is where

| Path | Contents |
|---|---|
| `Sources/HidCore/` | Platform-independent app brain: turn machine, wire codec, VAD gate policy, copy deck, diagnostics. **Builds on macOS and Linux.** |
| `Sources/HidCore/Generated/` | Generated from `contracts/*.json`. Never edit by hand. |
| `Sources/HidApp/` | SwiftUI + AVFoundation app (iOS 17). Not in `Package.swift` — it needs Xcode. |
| `Tests/HidCoreTests/` | 109 XCTest cases: state machine, fencing, playback gating, timings, VAD, wire, contract drift, copy, diagnostics, bearer-token rules + fail-closed behaviour. |
| `tools/generate_contracts.py` | Regenerates `Generated/`; `--check` fails if it drifted. |
| `tools/check_app_static.py` | Static cross-check of the app layer: dangling `model.`/`Theme.`/`CopyKey` references, plus the bearer-auth guard (no App Attest back, Keychain-only credential, no session minting, token before socket, fail-closed config). |
| `project.yml` | XcodeGen spec for the iOS app target (`xcodegen generate`). |
| `evidence/` | TDD transcripts (RED/GREEN per cycle), test logs, environment record. |

## Reproduce the verified part (any Linux or macOS box)

```bash
# Swift 6.2 toolchain required. On macOS: Xcode 26.2 (per ADR §10).
swift test                                        # 109 tests, 0 failures
python3 tools/generate_contracts.py --check       # generated sources match contracts/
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

# Device build on a signing host — the team is mandatory here, otherwise
# xcodebuild stops with `Signing for "Hid" requires a development team.` The team id and the
# device UDID are command-line inputs; neither is committed.
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination 'id=<DEVICE_UDID>' \
  DEVELOPMENT_TEAM=<PERSONAL_TEAM_ID> -allowProvisioningUpdates build
```

Use `swift test` for tests. The `Hid` scheme declares `testTargets: []`, so
`xcodebuild test` executes zero tests without failing — it is not a test command here.

Verified 2026-11-24 on macOS 27.2.1 / Xcode 27.2 (27B52) / iOS 27.2 SDK / XcodeGen 2.46.0:
`BUILD SUCCEEDED` with 0 errors and 0 warnings for the simulator **and** for
`generic/platform=iOS` on the App-Attest-free tree (QC); the App Attest entitlement was
removed after that run. The ADR §10 pin says Xcode 26.2 — that is the intended baseline, not
what was available; the deviation is recorded in `EVIDENCE.md` §7.

Then, before a cloud-mode turn can work, close the provisioning gates in
[`INTEGRATION-GATES.md`](INTEGRATION-GATES.md) and follow
[`RUNBOOK-DEPLOYMENT.md`](RUNBOOK-DEPLOYMENT.md): the broker host, the tailnet origin and the
owner-issued bearer token are **host** readiness; the external speech providers are a separate,
independent gate. Set the origin and the token in **Settings → Cloud** on the device, and make
sure the broker answers that token over the published origin. Ship configuration is fail-closed:
`BrokerBaseURL` stays at the `*.invalid` placeholder, so an unprovisioned build refuses cloud
mode and never retries unauthenticated.

## One thing to internalise

The **product rules** live in `HidCore` and are tested there. If you find yourself adding an
`if` to a SwiftUI view that decides *what happens next* (rather than how it looks), it
belongs in `ConversationMachine` with a failing test first.
