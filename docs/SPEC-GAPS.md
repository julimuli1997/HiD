# Open spec gaps — questions the app may not answer for itself

This file is the **registry** for `SpecGapID`. `CopyDeckTests.testEveryGapIsDocumentedInSpecGapsMarkdown`
fails if a case in `SpecGapID` is missing here or if its upstream owner is not named.

What changed in this candidate: **seven of the eight questions are closed by clause**, six of them by
the approved base spec v1.1.1 (`t_f0dd2d47` att. 173) and one by the v1.2 delta
(`docs/specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md`). The app no longer takes a provisional decision
for them, and it no longer emits `.specGap(...)`; the deck rows that answer them ship as approved copy.
**One gap remains open** (`g2BackgroundRetention`), and it is the only one the machine reports at
runtime.

`SpecGapID.disposition` in `Sources/HidCore/SpecGaps.swift` is the machine-readable twin of this file;
`CopyDeckTests.testOnlyTheBackgroundRetentionGapIsStillOpen` asserts that exactly one gap stays open.

---

## Closed

### b1CancelledTranslationCopy — copy for a user-cancelled translation (base §15 T16)

- **Upstream:** `t_4f7272c5`
- **Was:** §4.5 allowed only three service reasons and §17 had no cancelled string, so the card either
  blamed the service for the user's own Cancel or said nothing.
- **Closed by:** base v1.1.1 §17.2 `card.cancelled` = `Cancelled` plus §4.4 `F1-cancelled` — source
  kept, no glyph, no `Translation failed`, one action `Retry`. The footer line is `card.statusLine`
  (`Not translated · Cancelled`).
- **In the tree:** `TranslationFailure.cancelledByUser` → footer `card.cancelled`, no gap emitted.

### b2BannerPrecedence — which banner wins when several are required (base §6.6, §8)

- **Upstream:** `t_4f7272c5`
- **Was:** mic denied + offline + pair unavailable are reachable at once; nothing said which banner
  wins or whether banners stack.
- **Closed by:** base v1.1.1 decision D11 ("one banner slot; replace, never stack", order pair → mic →
  network → mic-ready), extended to **eight ranks** by delta §1.5 (capability → authority →
  installation → decision → transport). The disabled dock's caption names every true blocker in the
  same order (§1.6), so nothing is hidden.
- **In the tree:** `AppState.conversationBanner` / `AppState.dockFragments` / `AppState.dockCaption`.

### b3UILanguageChrome — UI-language coverage (base §10 vs §17)

- **Upstream:** `t_4f7272c5`
- **Was:** §10 promised HU/DE/EN chrome; §17 defined English only.
- **Closed by:** D9 rewritten — **chrome is English**, and everything both speakers must understand is
  printed twice on a paired surface (D10). The app-language picker is not part of this build.
- **In the tree:** `CopyDeck` resolves English for chrome; `PairedSet` carries the two languages.

### b4MicSurfaceChrome — English chrome for the microphone surfaces

- **Upstream:** `t_4f7272c5`
- **Was:** the microphone surfaces existed only as a paired HU/DE block; every English title, body,
  toast and the purpose string was missing from §17.
- **Closed by:** base v1.1.1 §17.4/§17.5 (banner titles and bodies, actions, rationale title and fine
  print, the purpose string) and delta §4.1/§10.2 (`infoPlist.micUsage` narrowed to microphone use
  only).
- **In the tree:** `banner.micDenied.*`, `banner.micRestricted.*`, `banner.micReady.title`,
  `mic.rationale.*`, `action.notNow`, `toast.micOn`, `infoPlist.micUsage`.

### b5DisabledDockCaption — caption vs §7.3's mic-denial prohibition

- **Upstream:** `t_4f7272c5`
- **Was:** §6.3.1 required a caption on a disabled dock; §7.3 forbade one for microphone denial.
- **Closed by:** base v1.1.1 §6.3.1 — one rule for every disabled state: the caption names every
  blocker. Delta §1.6 extends it with the closed fragment vocabulary, the five-fragment maximum, the
  2/2/3/4 line budget and counted overflow.
- **In the tree:** `DockFragment`, `DockCaption`, `CaptionSizeClass`.

### b6StopWithoutWords — Stop after the silence hint with no words (base §15 T10)

- **Upstream:** `t_4f7272c5`
- **Was:** only `< 300 ms → F4` was defined; a Stop after the 3 s hint silently deleted the card.
- **Closed by:** base v1.1.1 §4.5 `F7-nothing-heard` + §17.2 `card.nothingHeard` — the card stays,
  neutral, with `Retry`. `NoWordsStopPolicy` keeps the alternative (`dropSilently`) recorded so the
  decision stays visible rather than implied.
- **Re-opened and re-decided for a partial-free ASR stage (candidate 1.1 (6), audit QCD-101).**
  The v1.1.1 reading was implemented as *"the client decides from its own text buffer"*, and with
  the local pipeline that buffer is empty for **every** utterance until `end` — so `F7` fired on
  real speech and the broker's correct `asr.final` was dropped as stale. The decision is now:
  * `F4` (discard, `cancel`) only for a Stop below `minTurnMS` (300 ms). Time decides, never the
    absence of text.
  * At or above 300 ms the turn is **finalized** (`end`, phase `.translating`) and the
    **broker** decides: `asr.final` → translation, `asr.no_speech` (or `pcm.empty`, which is what a
    client-side VAD gate produces for silence) → `F7` / `cardNothingHeard` / policy applied.
  * No new wire event and no new error code; `Action.nothingHeard` is client-side only, and
    `pcm.empty` is mapped to "nothing was said" in both client tables (`RecoveryMap`,
    `BrokerOutcome`) instead of `clientBug`/`couldNotProcess`.
- **In the tree:** `stopTapped` (time-only discard), `nothingHeard(_:turnID:)`, `BrokerSetup.swift`
  and `Wire.swift` mappings; `PartialFreeCaptureTests` covers both the spoken and the silent case.

### g1LocalModeConsentSurface — the "Don't send" surface ADR §8 requires

- **Upstream:** t_360d2bef (ADR §8) ⇄ t_4f7272c5
- **Was:** ADR §8 required an explicit consent for upload; the base sheet had only `Continue` /
  `Not now` for the microphone.
- **Closed by:** delta §3 — cloud consent is its own **session axis** (`CN0`…`CN4`) with its own
  sheet, separate from the OS microphone grant. Both axes are asserted independent (§1.1 invariants
  4 and 5).
- **In the tree:** `ConsentState`, `ConsentSheet`, `PrivacyView`, `grantConsent` / `declineConsent` /
  `revokeConsent`.

---

## Open

### g2BackgroundRetention — ADR §8 clears the session on background; base §9.1 keeps the turns

- **Upstream:** t_360d2bef (ADR §8) ⇄ t_4f7272c5
- **State:** ADR §8 says cloud consent — and in the original wording the session — is cleared when
  the app leaves the foreground. Base §9.1 says the turns stay and the interrupted turn is marked
  `F3-incomplete`. Both cannot be true for the *turns*.
- **What the app does (unchanged, documented):** it keeps the turns and renders `F3` with
  `card.turnEndedLeft`; it drops **cloud consent's sheet** (`CN1 → CN3`) and never restores a capture
  session. `ConversationMachine.sceneLeft` emits `.specGap(.g2BackgroundRetention)` while turns exist,
  and it is the only gap the machine can still emit.
- **Who closes it:** the design owner (`t_4f7272c5` / its successor) together with the architecture
  owner (`t_360d2bef`), in one line: "background keeps the turns" or "background clears them".
- **Why it is not decided here:** clearing a conversation is destructive and visible; deciding it in
  the packaging lane would be a behavioural change nobody approved.
