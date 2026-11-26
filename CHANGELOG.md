# Changelog — Híd (Hungarian ↔ German real-time speech translation)

All notable changes to this repository's **specification and release documentation** are
recorded here, newest first. The version numbers below version the **document set**:
`2.0` is the pair *ADR-001 v2.0* + *`docs/INTEGRATION-GATES.md` v2.0*. They are not the
app's build numbers — `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` live in `project.yml`
and are set by the packaging lane, not by this file.

Dated entries **without** a version number are amendments that do not re-version the set: the
2026-11-26 hosting reconciliation is one, because ADR-002 supersedes ADR-001's hosting scope
only. Entries marked **superseded** are kept on purpose so the record stays auditable. Nothing
in a superseded entry is current policy, and no entry here is evidence that a host, key, token,
signature or device measurement exists.

## 2026-11-26 — candidate **1.1 (6)**: the local pipeline actually completes a turn

**Not a document revision** (ADR-001 stays 2.0, the base spec stays v1.1.1). `MARKETING_VERSION`
stays `1.1`, `CURRENT_PROJECT_VERSION` moves `5 → 6`.

This candidate is the **merge** that the release audit (`t_73f156fd`, attempt 3) and the
independent QC probe (`t_f09d4914`) demanded: the UX-v1.2 tree of 1.1 (5) *plus* the
partial-free client delta `8fb1726` from `HiD` `main`, *plus* the ADR-003 document set.

### Fixed (code)

- **A partial-free turn is no longer discarded (`QCD-101`, Critical).** `Turn.hasContent` counts
  the voiced frames the client's own `VADGate` released for upload, so the 3 s hint and the
  `T10` discard no longer fire over live speech. `Action.captureVoiced(frames:)` carries that
  count from `AudioCapture` through `AppModel`; no text is ever invented.
- **`stopTapped` stops guessing.** Only a Stop below `minTurnMS` is discarded (`F4`). At or above
  it the turn is finalized and the **broker** decides: `asr.final` → translation,
  `asr.no_speech`/`pcm.empty` → `F7` / `cardNothingHeard` (policy `b6NoWordsStop` still applies).
  The old extra condition `!silenceHintVisible` deleted every 0.3–3 s utterance; it is gone.
- **`pcm.empty` means "nothing was said", not a client bug.** `RecoveryMap` and `BrokerOutcome`
  both map it to the `F7` outcome. No new wire event, no new error code.
- **The dead cloud-TTS path is removed (`QCD-105`).** `SpeechPlayer.prepareCloud`, the PCM/WAV
  playback helpers, `BrokerSession.synthesize`, `BrokerConfiguration.synthesizeURL`,
  `Action.cloudPlayTapped`, `Effect.requestCloudSpeech`, `Surfaces.cloudPlayEligible`,
  `Turn.cloudFailure`, `AppState.cloudPlaybackTurnID`, `Timings.cloudPrepareTimeoutMS`, the
  `F2-cloud` card branch and the four `T02a` deck rows are gone. A missing exact-locale voice is
  `F2` with `CopyDeck.noVoiceInstructions(...)` in the chrome language — local instructions only,
  never a server.
- **The shipped deck no longer names a third party (`QCD-104`).** New normative
  `docs/specs/HID-UX-LOCAL-PROVIDER-DELTA-v1.3.md`: `consent.lead`, `privacy.audio.body`,
  `privacy.data.body`, `privacy.data.retention` re-worded; the paired `consent.sheet.row.processors`
  and `consent.sheet.row.voice` re-worded in HU and DE. `tools/generate_copy_deck.py` applies the
  delta and `--check` enforces it.
- **A card with an empty source line shows its listening state** instead of standing blank
  (`CopyDeck.listeningWithoutTranscript`).

### Changed (docs / packaging)

- Ships `docs/adr/0003-free-self-hosted-local-pipeline.md`, `docs/SPEECH-V1-LOCAL-DELTA.md`,
  `docs/BENCHMARK-LOCAL-STACK.md`, `docs/LOCAL-STACK-EVIDENCE.md`, `docs/RUNBOOK-LOCAL-STACK.md`,
  the ADR-003-aware `docs/INTEGRATION-GATES.md` and `docs/evidence/benchmark-scripts/` — the
  1.1 (5) archive shipped only ADR 0001/0002 and no local-pipeline delta at all.
- ADR-002 is the amended version (providers-withdrawn note), `docs/INDEX.md` is rewritten for the
  local stack, `docs/SPEC-GAPS.md` §B6 records the re-decision, and `docs/EVIDENCE.md` §0 is this
  candidate's own run ledger.
- `MANIFEST.sha256` regenerated (no self-entry, one documented exclusion) and a **documented
  tree-digest recipe** ships as `tools/tree_digest.py`; the previous tree digest could not be
  reproduced by six plausible recipes and is not repeated here.
- `tools/check_app_static.py` gains `local_provider_checks()` (four rules, four negative controls,
  `--self-test` 21/21).

### Verified / not verified

`swift test` **214 tests, 0 failures** on Linux (Swift 6.4.3); `T73ReleaseProof` RED on the
1.1 (5) base and GREEN here; `check_app_static.py`, its `--self-test`, `generate_contracts.py
--check`, `generate_copy_deck.py --check` and `sha256sum -c MANIFEST.sha256` all clean. **Not
verified:** no signed build, no install, no launch, no device run, no live-broker turn, no
accuracy/latency number for this digest. The device audit (`t_f09d4914`) and the release verdict
(`t_73f156fd`) keep their own scope.

---

## 2026-11-26 — candidate **1.1 (5)**: settings survive a relaunch, and the front-page `Open Settings` works

**Not a document revision.** The base spec, the delta, both ADRs, the gates, the contracts and the
copy deck are untouched; no user-visible string changed. `MARKETING_VERSION` stays `1.1` and
`CURRENT_PROJECT_VERSION` moves `4 → 5`, because the code changed.

Two defects the owner reported on the installed 1.1 (3), reproduced first and fixed second.

### Fixed (code)

- **The banner's `Open Settings` did nothing (`B01`, and `B02`/`B05c` with it).**
  `BannerView.perform` switched over `CopyKey` and handled six keys with a silent `default: break`,
  while those three banners ship `action.openAppSettings`. The mapping now lives in
  `HidCore.BannerActionDispatch` — one tested function from (banner, key) to a closed
  `BannerIntent` vocabulary — and the app layer switches on that intent exhaustively, with no
  `default`. `banner_dispatch_checks` in `tools/check_app_static.py` fails the build if the app
  table or the `default` comes back.
- **`Open iOS Settings` went to the wrong door.** `E1-mic-denied`'s `action.openSettings` shared an
  arm with `action.settings`, so "Open iOS Settings" pushed the in-app `SET-1` instead of the app's
  page in iOS Settings. The two keys now have two destinations (`openIOSSettings()` on `AppModel`),
  and `SettingsView` no longer carries a second copy of the `UIApplication.openSettingsURLString`
  call.
- **The `SET-1` autoplay switch was not durable.** `HidApp` builds a fresh `AppModel`, `AppModel`
  builds a fresh `AppState`, and nothing read or wrote a store, so the switch — the only ordinary
  preference on the screen — was back off after every relaunch. `HidCore.DurableSettings` is now the
  whole durable surface (a closed key set: `version`, `autoplay`), written as one small JSON file in
  Application Support by a `FileDurableSettingsStore`; `AppModel.start()` restores it once and
  `Effect.persistSettings` writes it. A write is atomic and a failure leaves the previous file
  byte-identical (`C5`).
- **What is durable is exactly what may be durable.** There is no field for a transcript, a turn, a
  raw recording, the broker credential or upload consent, so no file can restore any of them. The
  consent sheet stays session-local; `autoplay` restored at launch never starts a capture, a turn or
  an upload.
- **A failed Keychain read no longer looks like an empty install.** `BrokerSetupService.readState()`
  distinguishes `absent` from `unreadable(OSStatus)`, and the app keeps the axis and the address
  instead of rewriting them to `Not set up` with an empty field. The item is re-read on every return
  to the foreground; a re-read never demotes `C2`/`C3`.
- **Found while writing the test:** `BrokerCredential.description` was declared but inert — the type
  did not conform to `CustomStringConvertible`, so `String(describing:)` printed the origin. It now
  conforms, and the redaction is real.

### Tests and evidence

166 → **188** `swift test` cases on both toolchains, a new UI-test target that runs the real app in a
simulator, and two new static rule families with ten negative controls. Both owner-reported bugs were
first reproduced as **failing UI tests** on the shipped 1.1 (4) sources
(`evidence/tdd/13-ui-settings-RED.log`: `tapping Open Settings must push the in-app Settings screen`
and `an ordinary setting must survive close/reopen`) and then pass on this tree
(`evidence/tdd/13-ui-settings-GREEN.log`). Details: `docs/EVIDENCE.md` §13.

## 2026-11-26 — candidate **1.1 (4)**: the first-run microphone dead end

**Not a document revision.** The base spec, the delta, both ADRs, the gates, the contracts and the
copy deck are untouched; no string changed. `MARKETING_VERSION` stays `1.1` and
`CURRENT_PROJECT_VERSION` moves `3 → 4`, because the code changed.

### Fixed (code)

- **The SET-1 `Microphone access` row no longer opens a Settings page that cannot help.** The row
  called `openIOSSettings()` for every non-`granted` state, so `.undetermined` — a permission the app
  has **never asked for** — was sent to Híd's iOS-Settings page, which lists no Microphone row until
  the app has requested it once. On a fresh install the dock is simultaneously disabled by `B01`
  (rank 3), so the app had no reachable route to the system prompt at all. The row now routes by
  permission state through `HidCore.MicrophoneRowPolicy`: `undetermined → P1` rationale (`Continue` →
  `AVAudioApplication.requestRecordPermission`), `denied → iOS Settings`, `granted → status row,
  never re-prompts`, `restricted → explanation with no action`. The rationale is presented without a
  pending speaker, so a grant records and sends nothing and implies no consent.
- **`E1-mic-restricted` has no action row** (base §7.3). It shipped one (`Open iOS Settings`) that
  could never grant a device policy; it is now `nil`, and the SET-1 explanation reuses the approved
  title, body and paired block instead.

Base §10's "opens iOS Settings when the status is Off" is kept for the state it describes — `denied`
— and is superseded for `undetermined` only. The observable behaviour and the sentence disagreed; the
sentence described a control that cannot work.

### Tests and evidence

- 155 → **166**. `MicrophoneFirstRunTests` (11) covers the four row actions and drives the real
  `ConversationMachine` through the first-run flow. `tools/check_app_static.py` gains seven structural
  rules for the row plus a `--self-test` whose seven negative controls all fire.
- RED in `evidence/tdd/11-mic-first-run-RED.log` (three parts: the missing policy type, the structural
  rule failing on the shipped view, and the restricted banner's action failing an assertion), GREEN in
  `evidence/tdd/12-mic-first-run-GREEN.log`.
- 166/166 on Linux (Swift 6.4.3) and macOS (6.4.2); unsigned device-SDK and simulator builds
  `BUILD SUCCEEDED` from this tree. No claim is made about the native prompt, a TCC grant, a signed
  install or anything else that needs the device — see `docs/EVIDENCE.md` §12.5.

## 2026-11-26 — candidate 1.1 (3) rework: `C5`-safe Keychain write, line-budgeted caption, honest evidence log

**This entry is not a document revision either.** Product identity stays `1.1 (3)`, the delta, the
base spec, the ADRs and the contracts are untouched, and no copy-deck string changed. It records
three defects that independent QC (`t_38b910bc`) found in the 1.1 (3) tree and their fixes.

### Fixed (code, no behaviour change outside the defect)

- **`C5` now really leaves the previous credential byte-identical.** `KeychainBrokerSetupStore`
  deleted the item and then added it, so a failed add destroyed the stored origin+token while the
  inline copy said `Couldn't save the settings. Nothing changed.` The policy now lives in
  `HidCore`'s `BrokerCredentialItem` (one in-place `SecItemUpdate` when the item exists, one
  `SecItemAdd` when it does not, never a delete on the save path) over a
  `BrokerCredentialItemBackend` that the tests can make fail. One item, one payload, same
  accessibility class, same write-only UI; no migration and no launch-time deletion (R5).
- **The dock-caption budget is applied to lines, not fragments.** `lineBudget` is 2/2/3/4 **lines**;
  the shipped rule compared it with `texts.count`, so three blockers that fit two lines collapsed
  to `Pair unavailable + 2 more` and AX5 was never measured. The decision now measures the joined
  caption at the current type size (`CaptionMetrics`, calibrated against CoreText in
  `evidence/caption-metrics.txt`) against the dock's 288 pt floor, and falls back to
  `highest + %2$d more` only when the measured height exceeds the budget.

### Corrected (evidence, no code change)

- **`evidence/linux-checks.log` is the green run of the final manifest.** The shipped file was the
  pre-final run (`manifest_check_exit=1`, 8 `FAILED` rows) while the manifest verified 93/93. The
  tree now documents the one deliberate exclusion (`evidence/linux-checks.log`, the log of the run
  that verifies the manifest) instead of claiming "0 uncovered", and the file's digest is published
  in the handoff.
- **One generation of iOS build logs.** `evidence/ios-build/` is a single run of this tree.
  `device-signed.log` is withdrawn rather than inherited: no signed build was attempted for this
  digest (the login keychain is unavailable to a non-interactive session), and
  `keysigning-blocked.log` records that measurement for this run instead of a stale attempt.

### Tests

- 140 → **155**. `BrokerCredentialItemTests` (8) drives the store policy through a failing backend
  — the case the old double could not express — and `CaptionBudgetTests` (7) asserts the measured
  line counts and the §1.6 fallback. Both suites fail against the shipped logic
  (`evidence/tdd/09-rework-RED.log`) and pass after it (`evidence/tdd/10-rework-GREEN.log`).

## 2026-11-26 — candidate 1.1 (3): the v1.2 UX delta integrated into the app tree

**This entry is not a document revision.** ADR-001 stays `2.0`, ADR-002 stays the hosting
authority, and no clause of either was rewritten. It records what the **app tree** now contains,
because the package that ships the UX spec also ships the code that implements it.

### Added

- **`docs/specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md`** — the normative v1.2 delta, byte-identical
  to the SPEC_READY packet (`t_53913c23` att. 272, SHA-256 `7c5c602d…54dc`).
- **`docs/translation-ux-spec.md` upgraded to v1.1.1** — byte-identical to `t_f0dd2d47` att. 173
  (`aaaafd37…bb37`). The tree previously carried v1.0.
- **`docs/adr/0002-home-hosting.md`, `docs/RUNBOOK-DEPLOYMENT.md`,
  `docs/DEPLOYMENT-INVENTORY.md`** — vendored from the canonical hosting decision
  (`t_5ebc2ad3`, docs commit `9918505d`) so the package carries one copy of each document.
- **`tools/generate_copy_deck.py`** and the generated **`Sources/HidCore/CopyDeckTable.swift`**:
  the deck is now derived from the two normative documents (247 English rows, 17 paired sets) with
  a `--check` mode, instead of being transcribed by hand.

### Changed (behaviour, all inside the delta)

- **Settings** is the approved nine-row `SET-1`, with `Translation service` carrying `Private
  broker` and `Cloud translation`; `Offline` is the `L01` status row (`Not available`, no chevron,
  no typed entry anywhere).
- **`C-ENTRY`** is a pushed screen holding **one atomic, device-only, write-only Keychain item**
  (`hu.hid.broker` / `default`) with the origin and the token together; `Save`/`Replace`/`Clear`,
  inline errors, `C1` after every save and `C2` only from a real authenticated exchange.
- **Cloud consent** is a session axis (`CN0`–`CN4`) with its own sheet, its own Privacy block and a
  revocation path that turns an in-flight card into `F8` and announces once.
- **Conversation** renders one banner of eight ranks (including the `B05b`/`B05c` split, where
  `B05c` keeps the dock **enabled** and renders no caption), the closed dock caption with counted
  overflow, the `B06a`/`B06b` cards with their sent-state line, `F1-cancelled`, `F7`, `F8`, and the
  `T02a`/`T02b` playback split (cloud audio only by an explicit tap, never on autoplay).
- **`NSMicrophoneUsageDescription`** is now exactly `Híd uses the microphone only while you hold a
  turn.` — microphone use only, no processing claim (delta §4.1/§10.1). The base sentence with the
  processing clause must not ship.
- **`project.yml`**: `CURRENT_PROJECT_VERSION` `2` → `3` (product `1.1 (3)`).
- **Dynamic Type** (delta §9.4): the surfaces the delta introduces now read their size from one
  role table in `Theme` — banner title/body, paired line, card secondary lines, settings subline,
  pills, C-ENTRY fields, screen/consent titles and inline errors — instead of fixed numbers, with
  2 → 4 pt of extra leading at accessibility sizes. The caption already ramped and is unchanged.
- **Tests**: 109 → 140, including a new `V1_2SurfaceTests` suite that asserts the chain, the ranks,
  the caption, the credential mapping, revocation, the no-automatic rules and the atomic store.

### Corrected in the tree, without touching the deck's wording

- **`privacy.storage.body` must not ship** and `dock.caption.combined` is replaced by the join
  rule; both are absent from the generated deck, and a test asserts that.
- **`infoPlist.micUsage`** is the narrowed sentence from §10.2, not the base row with the
  processing clause; the base row is tombstoned in §10.8 and asserted absent.

### Not claimed

No signed build, no install, no launch, no device measurement, no provider turn and no release
verdict. The signing host's login keychain is still unavailable to a non-interactive session
(`errSecInternalComponent`), gate #5a is still empty and gate #7 stays `UNSCORED`. Release QC
`t_73f156fd` stays **NO-GO**, and an independent signed install belongs to `t_f40a78f6`.

### Two residual editorial observations (reported, not repaired)

1. The deck issues **two** announcement keys for the revocation moment
   (`a11y.announce.consentRevoked[.midTurn]` in §3.6 and `a11y.announce.b04b` in §5.2/§9.2). The
   tree ships the `.consentRevoked` pair and never fires `.b04b`, per the implementer reading; the
   key still needs one editorial line in the next recut.
2. `a11y.announce.brokerRejected` is listed in §10.4 but is absent from `B02`'s copy set, so it is
   **unrendered** here. Base §17 still contains ASCII apostrophes in rows the delta did not list as
   character-only edits (e.g. `Couldn't process this recording`); the tree ships them verbatim and
   does not silently "repair" the deck.

## 2026-11-26 — hosting reconciled to ADR-002 (ADR-001 stays v2.0)

**This entry is an amendment, not a new document version.** Hosting was re-decided; the
bearer/scoring revision of 2026-11-24 is unchanged, ADR-001 keeps its `Version: 2.0`, and the
document set is not bumped. What changed is **where the broker runs** and everything that
depended on the withdrawn Azure hosting plan.

### Changed

- **ADR-001 §2, §5, §8, §9.1, §11, §12, §13** (plus the status block and a dated amendment
  note). The Container Apps sentence and the `Deployment` row are gone: the broker is the
  existing systemd **user** unit `hid-broker` on the owner's own host, bound to loopback
  `127.0.0.1:8090`, published **only** to the owner's tailnet by `tailscale serve` (HTTPS/WSS,
  `(tailnet only)`), with the origin entered on the device **at runtime** — never shipped
  configuration and never a readiness claim. §11.3 (Table Storage + managed identity) and §11.4
  (Key Vault) are **withdrawn** and restated as *not* gates of this deployment; §11.1–§11.2
  become the **provider-credential** gate. §9.1 now describes the three real modes
  (`fixture`, `cloud`, `personal`) instead of claiming the personal deployment runs `cloud`.
  No Container Apps, Key Vault, managed identity, Table Storage, public Funnel, paid or
  duplicate hosting remains a requirement anywhere; the surviving mentions are historical
  (§14) or explicit withdrawals.
- **`docs/INTEGRATION-GATES.md` — gate #5 split into #5a and #5b**, with dated evidence and
  named owners. **#5a** is provider credentials and real-provider readiness: both keys are
  empty, `providers={asr,mt,tts: unconfigured}`, and every turn fails closed with
  `503 cloud.not_configured`; the owner creates both resources in West Europe and proves it
  with a real `hu→de` and `de→hu` translate. **#5b** is hosting: the host-side facts are dated
  2026-11-26 and scoped to the host — independent tailnet HTTPS/WSS reachability from another
  peer and the phone-side turn are still open, and a host self-request is not that evidence.
  Gates #4, #6, #7 and #8 keep their numbers and gain current evidence and owners; the owner
  device's UDID and serial are no longer reproduced.
- **`docs/INDEX.md`, `README.md`, `docs/EVIDENCE.md`.** Reconciled with the same revision:
  hosting and provider readiness are described separately, the install blocker is the signing
  host's locked login keychain (not the App Attest capability), EVIDENCE's contradictory
  "UNTESTED (no toolchain)" heading is corrected, and the smoke procedure tells the operator to
  enter the origin on the device and provision provider keys on the host instead of standing up
  a cloud deployment or provisioning App Attest.
- **`docs/upstream/SHA256SUMS.txt`.** Now separates the **live** digests of the seven vendored
  files from the **import-time** record and names the intentional divergences (ADR-001 v2.0
  and this reconciliation) in one labelled block. This resolves the provenance finding **F1**
  (`t_ef222305`) **on this tree**; for the canonical repository lineage it is still open — see
  *Known open*.
- **`MANIFEST.sha256`.** Regenerated for the changed files, still without a self-entry.

### Added

- The hosting gate now states **what host evidence proves and what it does not**, and lists the
  rejected non-substitutes: public Funnel, port forward or `0.0.0.0` bind, a LAN URL with a
  private CA, a self-signed certificate, an `.invalid` host, a fixture broker answering a
  device, an anonymous conversation route, and a second, paid or duplicate host.
- Dated references for the hosting contract: ADR-002 (`t_5ebc2ad3`, canonical docs commit
  `9918505d708becab61a7f25dec6380b6078b72c2`), deployment `t_94c39bb7`, independent QC
  `t_ef222305`, scoped signing probe `t_a584d915`.

### Not changed

- The 2026-11-24 owner override and option 1 (`t_73f156fd` comment 156, author `desktop`,
  21:39 UTC; decision `t_a6632a52`), the static-bearer contract, the device-only Keychain rule,
  the consent/offline rules, the §6 scoring rules and the QCD-01…11 history. §6's warm iPhone 13
  numbers remain historical/provisional comparisons at their anchor; the owner iPhone 17 /
  iOS 27.2 set remains prospective and `UNSCORED`.
- No ADR-001 version bump, no renumbering and no new document-set version: hosting is a
  supersession by ADR-002, not a new revision of ADR-001.

### Known open after this amendment

- **Provider credentials** are still absent (gate #5a) and no real-provider turn exists.
- **Independent reachability** from a non-host peer and from the phone is unproven (gate #5b):
  the host-side HTTPS/WSS evidence of 2026-11-26 is dated and explicitly not device evidence.
- **Signed install, launch and every device number** remain unproven (gates #6–#7): the
  2026-11-26 probe reproduced the signing-host keychain failure and found the phone
  `unavailable`. Release QC `t_73f156fd` is **NO-GO**.
- **Provenance F1 on the canonical repository lineage** is not fixed by this package-local
  patch: the live repository's `docs/upstream/SHA256SUMS.txt` still records the pre-revision
  ADR digest. Only the delivered tree is corrected here.

## [2.0] — 2026-11-24 — personal-sideload profile

**Supersedes `1.0` (the App Attest release path) and the revoked "option 3" state
(`t_af57fa5a`).** **The hosting bullet in this entry was superseded on 2026-11-26 — see the
amendment above; the bearer, scoring and scope content is unchanged.** Authority: owner override on board task `t_73f156fd`, comment 156, author
`desktop`, **2026-11-24 21:39 UTC**; architecture decision recorded as `t_a6632a52`
(option 1: West Europe broker + device-Keychain static bearer).

### Changed

- **ADR-001 → v2.0.** The document gains a `Version:` field (v1 had none, so there was
  nothing to bump before), `Supersedes:` now names v1 **and** option 3, and the decision
  authority is recorded in the metadata block. §1 through §13 keep their numbers and
  meaning — 62 in-tree `ADR §N` citations depend on them — and the revision adds §14
  (superseded history) rather than renumbering anything.
- **Authentication (§2, §5, §7, §9, §11.5).** Apple App Attest is replaced by **one static,
  dedicated, random ≥256-bit bearer** issued for this sideload deployment only, entered by
  the owner **out of band, directly on the device**, stored in a device-only write-only
  Keychain item, and sent in the `Authorization` header on the `/v1/conversation` upgrade,
  `/v1/translate` and `/v1/synthesize`. It is validated server-side **before** any provider
  call or body processing. `/v1/session` and `/v1/session/challenge` are **unavailable** in
  personal mode and never answer anonymously or from fixture state. Rotation at **30 days**
  and immediately on loss or exposure, reloading the verifier and invalidating the old token
  **including active sockets**. The historical App Attest exchange is **not modified**; it is
  retained in §5 and §14 as superseded history, and the personal-mode deviation is stated
  explicitly in §5.
- **Release scope (§1, §2, §10).** Personal sideload on the **owner's iPhone 17 / iOS 27.2**,
  bundle `com.hid.translator.Hid`, free Personal Team `MGUHXFAC67`, with owner-approved
  `-allowProvisioningUpdates` from an **authorized interactive Mac session**. The build
  carries no Apple capability. `App Attest` no longer applies to it.
- **Deployment (§2, §11.5b) — *superseded 2026-11-26 by ADR-002*.** As written on 2026-11-24
  this entry specified a dedicated **Azure Container Apps** revision in **West Europe**, **one
  warm replica**, **public CA HTTPS/WSS** ingress on the **Azure-generated FQDN**, with
  provider keys and verifier material in **Key Vault** behind a **scoped managed identity**.
  That plan was never provisioned and is **withdrawn**: the broker runs on the owner's own
  host behind owner-only Tailscale Serve (see the 2026-11-26 entry above). Kept verbatim as
  history so the record shows what the v2.0 text said; nothing here is a current requirement.
- **Providers (§3).** Unchanged in substance: Azure AI Speech realtime `hu-HU`/`de-DE` in
  `westeurope`; Azure Translator Text v3 via the `api-eur` endpoint with explicit `hu→de` /
  `de→hu` (processing West Europe **or France Central**); installed exact-locale Apple voice
  first, with the Azure realtime TTS fallback restricted to the **final translated text** and
  to sessions where the disclosure/consent named it.
- **Latency and scoring (§6).** The v1 numbers stay at their §6 anchor as **historical warm
  iPhone 13 / iOS 17 references** with **≥30 usable turns per direction** and 2–8 s turns,
  and are now explicitly a **provisional comparison basis only** until separately approved
  with real paired-phone/device data. The **owner iPhone 17 / iOS 27.2** (warm, measured
  RTT ≤ 80 ms, installed local voice, 2–8 s turns) is declared as the **prospective personal
  reference** and carries no number or verdict. The frozen `hu-de-qc-001` **v1.0.0**
  thresholds (`t_1dab01e2`) stay bound to v1: cells with a device/profile deviation, or cold,
  poor-network or fallback cells with **no valid threshold**, are **UNSCORED — not PASS**;
  raw timings and failures are reported **separately in both directions**. Accuracy, recovery
  and privacy remain mandatory regardless of timing status. Old verdicts are not transferred.
- **Consent, offline and logging (§4, §8, §9).** Microphone permission is **not** upload
  consent; consent is **session-local and companion-aware**, naming the owner-operated broker
  and the Azure processors, and is checked **before the first byte**. No analytics, no content
  persistence in app or broker, **no automated upload or resend** after denial, failure or
  reconnect, **fail closed** when offline or when auth/config is missing. Local paths are
  claimed only if separately implemented and verified — otherwise **unavailable with safe UI**
  (`g1` stays open). Manual foreground capture, one turn at a time, autoplay off by default.
  Logs and evidence carry coarse metadata only: **no raw request, no headers, no content and
  no token**.

### Added

- `CHANGELOG.md` (this file). It did not exist in any previous package.
- ADR §14 — superseded history: v1's App Attest path, the revoked option 3, the QCD-01…QCD-11
  disposition table, the frozen `hu-de-qc-001` v1.0.0 provenance, and the carried-forward
  NO-GO verdict.
- ADR §11.5b — deployment and ingress gate, including explicit request-rate, concurrency and
  provider-quota limits **with alerts**. (The deployment half was **superseded on 2026-11-26**
  by ADR-002; the limits and alerts remain part of the hosting gate.)

### Removed / retired

- **App Attest as the release path** (entitlement, attestation/assertion client flow, Root CA
  bundle gate). Retired for this build; retained as labelled history.
- **"Option 3 — defer device QC, keep App Attest intact"** (`t_af57fa5a`, reproduced by
  `t_2f09ed2d`). **Revoked**, not deferred, by the 21:39 UTC override.
- **Per-install auth registry rows** in personal mode. The Table Storage registry remains
  required for the historical cloud mode only (§11.3).

### Security

- **QCD-10 accepted risk, restated:** a static bearer is a **capability, not device
  attestation** — any holder can consume the allowed quota, and revocation is manual. It is
  scoped to this deployment, ≥256-bit, entered out of band, never committed, bundled or
  logged, restricted to three surfaces, rotated on schedule and on incident, and fails closed
  when absent. It must never be described as attestation and it authorizes no anonymous route.

### Known open — not fixed by documentation

- **Release QC `t_73f156fd` remains NO-GO.** No signed install, no launch and no real-provider
  turn has been evidenced. `t_5711d156` reports the interactive **signing blocker**
  (`codesign` fails with `errSecInternalComponent` while the signing host's login keychain is
  unavailable to an SSH session), which needs a human at an unlocked, interactive Mac.
- No signed install and no device number exist yet; every one of them is a gate with an owner
  in `docs/INTEGRATION-GATES.md`. (The host, the unit, the loopback bind, the tailnet-only
  publication and the bearer digest **do** exist as of 2026-11-26 — host-side evidence only,
  recorded under gate #5b.)
- Gates #1–#3 (WebRTC VAD, whisper.cpp, ML Kit) are still open, so no local path exists and
  none may be promised.
- `docs/INDEX.md`, `README.md` and `docs/EVIDENCE.md` were reconciled by the same patch that
  carries this entry (2026-11-26), so the shipped documents no longer describe the retired App
  Attest path as current. Packaging (`t_270cb7e6`) still has to replace the staging tree's own
  drafts wholesale rather than merging them line by line.
- `MANIFEST.sha256` and `docs/upstream/SHA256SUMS.txt` are regenerated in the same patch:
  `sha256sum -c MANIFEST.sha256` and `sha256sum -c docs/upstream/SHA256SUMS.txt` both pass on
  the delivered tree, and the manifest still does not list itself.

## [1.0] — 2026-11-24 — initial candidate (**superseded**)

The candidate shipped in `hid-translator-t_db8c3f05` (App Attest release path).

- ADR-001 as first accepted for the broker/contract baseline — **no version field**, no
  changelog, `Supersedes: none`.
- Auth was Apple App Attest: attest once per install, assert per session, 10-minute scoped
  bearer, with a key id / public key / counter registry in Azure Table Storage.
- Integration gates #1–#8 documented the App Attest gate as §11.5 and the reference device as
  iPhone 13 / iOS 17.
- Known at the time: the free Personal Team could not provision the `devicecheck` capability,
  so no device install was possible; cloud mode failed closed on every path.

**Status: superseded by `2.0` on 2026-11-24.** Retained for provenance only. The App Attest
registry and its handshake are still described in ADR §5's historical subsection because the
cloud mode implements them; they are not used by this build.
