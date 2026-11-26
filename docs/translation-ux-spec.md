# Híd — Hungarian ↔ German face-to-face translation

**Interaction & UI specification · v1.1.1 · iPhone · design-only lane**

Companion to `translation-ux-wireframes.pdf` (26 pages, frames 01–25). Every state named here is drawn there;
every number here is the number those frames render.

| | |
|---|---|
| Product | One iPhone shared by a Hungarian speaker (**A**) and a German speaker (**B**), one explicit turn at a time |
| Platform | iOS 17+, iPhone only, portrait only |
| Out of scope | ASR/MT/TTS engines and providers (architecture lane `t_360d2bef`), persistence, accounts, release work |
| Deliverables | `translation-ux-wireframes.pdf`, `translation-ux-spec.md` (this file) |
| Status | **v1.1.1 — design-ready.** v1.1 closes the six blocking gaps (B1–B6) and the eight minor ones (N1–N7) raised by QC `t_9f9d6f43`; the delta is tabulated in §0. **v1.1.1 adds one rule** (N8, §0.1): the toast band is now measured from the dock's top edge instead of pinned at 112 pt, because the disabled dock grew by a caption line (§6.3.1) and the fixed value overlaid the talk buttons. Remaining open items are architecture dependencies only (§18). |

---

## 0. What changed in v1.1 (and why)

QC verified v1.0 against a browser prototype and found that the prototype had to *invent* answers on six surfaces —
which an implementer would then ship differently. Each row below is a decision, not a rewrite: no layout number
that QC measured changes except the one arithmetic error (N5).

| ID | Gap in v1.0 | Decision in v1.1 | Where |
|---|---|---|---|
| **B1** | `T16` said "F1 with a 'cancelled' state" but no such state, reason or string existed; the prototype showed `Translation failed` after a user Cancel | `Cancel` is a **waiting** control (exists only on `S4b`). It produces the new terminal presentation **`F1-cancelled`**: source kept, no glyph, no title, one line `Not translated · Cancelled`, one action `Retry`. `F1-failed` loses its `Cancel` (T18 retired). The reason vocabulary is now a closed list of seven strings with exactly one producer each. | §4.4, §4.5, §8.6, §15, §17.2 |
| **B2** | Nothing said which banner wins when mic-denied + offline + pair-unavailable are true together | **One banner slot; replace, never stack.** Total order: pair → mic → network → mic-ready (info). A lower condition is never hidden from the *dock caption*, which names every active blocker in the same order. | D11, §6.6, §8.10, §6.3.1 |
| **B3** | §10 promised a Magyar/Deutsch/English picker, but only dock/card strings were localised | **v1 chrome is English; the UI-language picker is removed** (D9 rewritten). It is the wrong model for one shared phone: no single chrome language serves both speakers, so everything that must be understood by both is printed twice (D10) and the menus stay English. | D9, §10, §10.1 |
| **B4** | The microphone surfaces existed only as a paired HU/DE block; every English title, body, toast and field label was missing from §17 | The copy deck (§17) is now a **closed inventory of every rendered string**: 131 English chrome keys (§17.1, §17.2, §17.4, §17.5), 18 HU/DE reserve keys (§17.3) and 9 paired surfaces (§17.6) — including all microphone banners, the rationale, the pair sheet, the typed sheet, its field label, the four reason strings and the Info.plist purpose string. | §17.1–§17.7 |
| **B5** | §6.3 required a disabled-dock caption; §7.3 forbade one for mic denial | **One rule for all three disabled states:** the disabled dock always carries a caption naming every active blocker (`Microphone off · Offline`). The banner is the explanation, the caption is the local reason at the point of the failed tap. | §6.3.1, §7.3 |
| **B6** | Only `< 300 ms` → `F4` was defined; a Stop after the 3 s hint silently deleted the card | **`F7-nothing-heard`**: Stop or end-of-speech at ≥ 300 ms with zero recognised words keeps the card as `Not translated · Nothing heard` + `Retry` (neutral, no glyph, no toast). Background/call with no words stays `F4` (no card). | D13, §4.5, §9.1, §15 (T33) |
| **N1** | No AX3 row; prototypes interpolated | AX3 column pinned to the values prototypes already produced (target 24/32, source 20/27, dock 19/14); AX4 interpolates, AX1–AX2 follow the platform ramp. | §12.4 |
| **N2** | `Retry audio` and the no-voice line could appear together | `F2` has two variants: **transient** (voice exists → `Retry audio`) and **no-voice** (no voice → no retry, one Settings link). | §8.9 |
| **N3** | 32/34 pt controls were only safe by accident; the S4b `Cancel` had no slop at all | Explicit invisible-slop rule + per-control table, including the in-card `Cancel`/`Retry` at 34 pt → 44 pt hit. | §12.7 |
| **N4** | `Waiting for A` was drawn as a string, so a B turn reads wrong | Rule: `Waiting for <active speaker letter>` — `Waiting for B` while B speaks. Disabled rows keep their `On device` badge but in `--inkSecondary`. | §5.4 |
| **N5** | 173 + 10 + 173 = 356 ≠ 358 | Talk buttons are **174 pt**: `(358 − 10) / 2`. 375 wide → 166.5 pt (167 on a 2× grid). | §6.2, §12.7, §13.2 |
| **N6** | Whether `privacy.dataHandling` may say "the translation service" | Yes, as the rendered fallback of `{{provider}}`, under two stated conditions (MT off-device; sentence still generated, never typed). | §11.2, §17.5 |
| **N7** | "42 pt spacing", "if the user saw a spinner", ±0.4 s timer drift | Banner action row pinned to numbers; the toast condition is now the cancel path itself; timer changes may be **up to 600 ms late, never early**. | §4.9, §6.6, §9.4 |

**Unchanged and not to be re-opened:** card 358 pt, Stop 104 × 48, target 20/26, AX5 30/38, the 320 pt layout, the
two-direction model, the palette and every contrast pair, the clear flow, and the VoiceOver order. QC measured all of
them as correct against v1.0.

### 0.1 What changed in v1.1.1 (and why)

The v1.1 prototype round (`t_6124c058`) measured the rendered geometry and found that §6.7's toast offset was a
constant that only ever fitted one dock shape. It is a rule change, not a redesign: no frame moves.

| ID | Defect in v1.1 | Decision in v1.1.1 | Where |
|---|---|---|---|
| **N8** | The toast was pinned at **112 pt above the bottom edge** while §6.3.1 (B5) made every disabled dock taller by a caption line, the `Type instead` row adds 54 pt and the AX3/AX5 docks stack their buttons. Measured at rest: a two-line toast sat 15 pt inside the 127 pt disabled dock (7 pt of it over the talk buttons), 69 pt inside the 181 pt typed dock, and 116 pt inside the 228 pt AX3 dock — over a talk button at every type size. 112 was always the *idle* dock (106) + 6, never a dock-independent number. | **The toast band is measured from the dock, not from the screen bottom:** the capsule's bottom edge sits **6 pt above the dock's top edge**, whatever the dock's height. The toast layer is the region above the dock, so dock growth shortens the list instead of lifting the toast into a control. Idle is unchanged at 112 pt (106 + 6); the pins are 133 (one caption line), 187 (caption + `Type instead`), 234 (AX3 stacked buttons) and 316 (AX5, 320 pt wide: stacked + 2-line caption + typed row). The 200 ms entrance may dip 6 pt — the dock's own 8 pt top padding absorbs it, so the capsule never touches a control. | §6.7, §9.4 |

**Unchanged in v1.1.1:** every string in §17, the toast's 4 s dwell, its 330 pt max width, `pointer-events: none`
and its single announcement. The wireframe deck needs no regeneration: all three frames that draw a toast
(p. 11 `E1b-mic-granted`, p. 17 stale result, p. 20 `Conversation cleared`) draw it over an *enabled* dock, where the
new rule returns exactly the 112 pt they already render.

---

## 1. Purpose and how to use this document

This is the source of truth for the conversation experience. A prototype or production build should be able to
reproduce every screen without inventing copy, spacing or state. If a frame and this text disagree, the text wins —
the frames are illustrations of these rules.

Sections map to the wireframe footers: `§7.1` in a frame footer is §7.1 here.

**Reading order for an implementer:** §2 (model) → §4 (states) → §6 (components) → §13–14 (numbers) →
§15–16 (transitions and fixtures).

---

## 2. Product model

One phone, two speakers, one microphone. The phone is placed between the two people (or held and turned). Either
person taps **their own language** to open a turn, speaks, and taps **Stop**. The app turns what that person said into
the other language: text first, audio on request.

```
A taps "Magyar" ──▶ mic opens ──▶ HU transcript grows (provisional)
                ──▶ Stop ──▶ HU text frozen ──▶ DE text appears ──▶ B reads / taps ▶
B taps "Deutsch" ─▶ mic opens ──▶ DE transcript grows (provisional)
                ──▶ Stop ──▶ DE text frozen ──▶ HU text appears ──▶ A reads / taps ▶
```

### 2.1 Decisions (normative)

| # | Decision | Consequence in UI |
|---|---|---|
| **D1** | One turn at a time. No always-listening, no wake word, no voice activity auto-start. | The mic opens only on an explicit talk tap and closes on Stop. The dock is the only start control. |
| **D2** | **A = Magyar (HU→DE)**, **B = Deutsch (DE→HU)**. The pair is fixed; there is no language catalogue, no swap and **no automatic language detection**. | Two talk buttons, two rows in the language sheet, no picker, no "detected language" chip anywhere. |
| **D3** | Source text may be provisional and is revised while listening. Translation is requested **once, on the final source**. | Partial text is visually provisional (20 pt + caret). No target text, no translation, appears before Stop. |
| **D4** | Speaker identity is carried by letter, endonym, strip side and language label. Colour is a fourth, redundant encoding. | Deleting all hue leaves the screen fully readable (§12.4). |
| **D5** | Play/replay of finalized target audio is always one tap away when available. Autoplay is optional and **off by default**. | A play control on every completed turn; a Settings toggle that defaults off. |
| **D6** | Microphone capture and audio playback never overlap (half-duplex). | While audio plays, both talk buttons are gone and the dock shows a playback bar (§6.3). |
| **D7** | Conversation content is session-only. One destructive clear, no history, no export, no opt-in. | Clear in the nav bar (when turns exist) and in Settings; nothing else stores turns. |
| **D8** | Offline support = **typed text only**, gated on locally installed translation packs. Speech is online-only. | Typed entry exists only when `offlinePairAvailable == true` and the app is offline/degraded (§8.2). |
| **D9** | **App chrome is English in v1 and there is no UI-language switch.** One phone is shared by a Hungarian and a German speaker, so any single chrome language is a foreign language to one of them at all times. Instead, every instruction and every action-required state is printed in both languages (D10). | No language picker, no "App language" row. Menus, buttons and status copy are English; turn content and endonyms are never translated. |
| **D10** | App chrome is one language; **action-required states are bilingual** (HU + DE). | Rationale, denial, offline, pair-unavailable and clear-confirmation copy is printed in both languages (§17.6). |
| **D11** | **One banner slot. Banners replace, never stack.** Precedence is total: pair-unavailable → microphone (denied/restricted) → network → microphone-ready (info). A lower-priority condition is never hidden: the disabled dock's caption names every blocker that is currently true (§6.3.1). | At most one banner on screen at any moment. The dock caption may read `Microphone off · Offline`. Toasts are an overlay and may appear with any banner. |
| **D12** | **A user Cancel is not a failure.** `Cancel` exists only while a request is outstanding (`S4b`, ≥ 12 s). It ends the wait and leaves the card as `F1-cancelled` — `Not translated · Cancelled` with `Retry`. A card never blames the service for a user action. | No `Cancel` on `F1-failed` or `F6`; a failure card offers `Retry` only. v1 has no per-turn delete: Clear is the only way content leaves the list. |
| **D13** | **A turn the user stopped without words leaves a receipt.** Stop or end-of-speech at ≥ 300 ms with zero recognised words keeps the card as `F7-nothing-heard` (`Not translated · Nothing heard` + `Retry`). Under 300 ms nothing is created (`F4`). | The card is neutral — no glyph, no danger ink, no toast — counts as a turn for the trash, and is announced once. Background/call with no words still produces no card (§9.1). |

### 2.2 Who reads what

| Element | Primary reader | Design consequence |
|---|---|---|
| Target text (20 pt semibold) | the *other* speaker, often across a table or upside down | largest type on screen, high contrast, no dimming |
| Source text (17 pt) | the speaker, verifying what was heard | full contrast, never faded, never truncated |
| Speaker letter + language name | both | 26 pt disc, uppercase endonym, 10.5 pt label |
| Dock | whoever is holding the phone | bottom 90 pt, 64 pt targets, one-handed |
| Replay | the other speaker | inside the turn, trailing edge, 44 pt hit area |

---

## 3. Turn lifecycle (overview)

A turn is one utterance by one speaker. It is created on talk tap and ends in exactly one terminal state.

```
S1 idle ──tap A/B──▶ S2 listening ──Stop / end-of-speech──▶ S3 final source ──auto──▶ S4 translating
                                                                                        │
                                                              ┌─────────────────────────┼──────────────┐
                                                              ▼                         ▼              ▼
                                                        S5 done (target)          S4b slow        F1 failed
                                                              │                         │              │
                                                              ▼                         ▼              ▼
                                                     F2 audio unavailable     F1c cancelled     (Retry only)
S2 ──background/call──▶ F3 incomplete        S2 ──Stop, 0 words, <300 ms──▶ F4 discarded
S2 ──Stop/end-of-speech, 0 words, ≥300 ms──▶ F7 nothing heard (card kept, Retry)
any in-flight turn whose request resolves after cancel/clear ──▶ F4 discarded (silent)
```

* **Ordering is by capture start**, never by completion: a slow 12:05 turn stays above a fast 12:06 turn.
* **One state per turn.** The card you see *is* the phase; there are no status badges stacked on top of states.
* The dock mirrors only the active turn; it never repeats turn content.

---

## 4. Turn states

State ids are used in the frames, in fixtures (§16) and in analytics-free debugging. `S` = success path, `F` = end.

### 4.1 `S1-idle`

No turn running. The dock shows both talk buttons enabled. Nothing on screen claims the mic is open.

* Talk tap → request/verify microphone permission (§7), then `S2`.
* If the previous turn is still translating, the dock stays enabled (a new turn may start; see §4.8).

### 4.2 `S2-listening`

The mic is open for exactly one declared speaker.

| Element | Spec |
|---|---|
| Turn card | appears at the end of the list, 1.5 pt inset border in the speaker accent (`--a1`/`--a2`) |
| Card header | letter disc · `MAGYAR → DEUTSCH` · right-aligned `now` instead of a timestamp |
| Source text | 20 pt / 26 pt, `--inkPrimary`, trailing 2 pt caret in the speaker accent, blinking 1.2 s period |
| Target | none. No panel, no skeleton, no "translating" chip |
| Dock | capture card: letter disc, language name, `Listening`, elapsed `m:ss` (tabular), 26-bar level meter, **Stop** 104 × 48 pt |
| Other speaker | not present in the dock (the capture card occupies it) |

Rules:

* Partial text refreshes at most every **150 ms**; the caret and the meter animate independently.
* Text is *provisional*: it may be rewritten, reordered or shrunk by the recognizer. It is never translated live.
* A talk tap on the *other* speaker is impossible (the button is not in the dock). Opening the language sheet shows
  that speaker as `Waiting for <active speaker>` — `Waiting for B` while B holds the turn, never a hard-coded `A`
  (§5.4).
* Max turn length **60 s** → the turn auto-Stops with the status line `Stopped at 1:00` in the card footer (one line,
  secondary ink) and continues into `S3`.

### 4.3 `S3-final-source`

Stop tapped (or end-of-speech detected). The source is frozen.

* Source text drops from 20 pt to 17 pt and the caret disappears — this is the only visual signal that the words
  are now fixed.
* Duration of this state is normally < 400 ms; if the translation has not started, the card shows the
  `Translating…` chip immediately rather than a distinct "finalising" chip (fewer states, no flicker).
* The dock returns to idle (both buttons enabled) as soon as capture stops.

### 4.4 `S4-translating` and `S4b-slow`

| | `S4` (< 4 s) | `S4b` (≥ 4 s) |
|---|---|---|
| Chip | `Translating…` with a 3-dot indicator | `Still translating…` with the same indicator |
| Body | two skeleton bars at the target's measure (86 %, 64 %) | same skeleton bars |
| Extra copy | — | `This is taking longer than usual. The connection may be slow — there is no time estimate.` (12.5 pt, secondary, 2 lines max) |
| Actions | — | `Cancel`, ghost button, right-aligned, appears at **12 s** |

Hard rules:

* **No ETA, no percentage, no progress bar, no countdown.** The UI cannot measure the provider's queue, so it does
  not pretend to.
* Skeletons occupy the final target's height so text arrival does not shift the card under a reader's eyes.
* `Cancel` ends the wait, keeps the source, and leaves the turn in `F1-cancelled` (`Not translated · Cancelled`,
  §4.5) with `Retry` offered. Nothing is deleted. `Cancel` is a **waiting** control: it exists only here, only while
  a request is outstanding, and nowhere else (D12).
* The button is 78 × 34 pt visually with a mandatory 44 × 44 pt hit area — 5 pt of invisible slop above and below
  (§12.7). A 34 pt control drawn without that slop is a defect, not a judgement call.
* A response that arrives after `Cancel` is **discarded** (§9.4).

### 4.5 Terminal and failure states

| State | Trigger | Card shows | Actions |
|---|---|---|---|
| `S5-done` | target text arrives | timestamp; source 17 pt; target panel 20 pt; play control enabled when audio ready | play / pause |
| `F1-failed` | MT request fails (network, service, timeout) | warning glyph + `Translation failed` + exactly one **service** reason; source kept, target absent | `Retry` |
| `F1-cancelled` (`F1c`) | user tapped `Cancel` on `S4b` | source kept, target absent; **no glyph, no title, no error colour**; one footer line `Not translated · Cancelled` (12 pt, secondary) | `Retry` |
| `F2-audio-unavailable` | target text is final, TTS fails or has no voice | full target text; slashed-speaker control; footer `Audio unavailable · text only` — plus `Retry audio` **or** the no-voice line, never both (§8.9) | `Retry audio` (transient variant only); play disabled |
| `F3-incomplete` | backgrounded/call/Siri mid-turn, or app ended the turn | source (if any) + footer `Not translated · <reason>` | `Retry` (starts a new turn) |
| `F4-discarded` | no speech < 300 ms, or a result arrives for a dead turn | **no card**; optional toast (§9.4) | — |
| `F5-pair-unavailable` | service/pack signal says the pair is unavailable | banner above the list; dock disabled until re-check, caption `Pair unavailable` | `Check again`, `Settings`, typed entry if a pack exists |
| `F6-utterance-rejected` | service accepts the pair but rejects this utterance | warning glyph + `Couldn't process this recording`; source kept | `Retry`, `Type instead` (if a pack exists) |
| `F7-nothing-heard` | Stop or end-of-speech at ≥ 300 ms with **zero recognised words** | no source, no target, **no glyph**; one footer line `Not translated · Nothing heard` (12 pt, secondary) | `Retry` (starts a new turn) |

**Reason vocabulary (closed).** A card's second status line is always `Not translated · <X>` or, in `F1-failed`,
`Translation failed` + `<X>`. `<X>` is one of exactly seven strings, each with exactly one producer:

| `<X>` | Producer | Appears only in |
|---|---|---|
| `No connection` | service (URL error class) | `F1-failed` |
| `Service unavailable` | service (5xx / provider error) | `F1-failed` |
| `Service took too long` | service (timeout) | `F1-failed` |
| `Turn ended when you left the app` | app | `F3` |
| `Turn ended by an interruption` | app | `F3` |
| `Cancelled` | app — the user tapped `Cancel` | `F1-cancelled` |
| `Nothing heard` | app — zero recognised words | `F7` |

No other reason line may be rendered, and `Translation failed` is never used for a state the user caused (B1).
`F1-cancelled` has no title and no glyph precisely because nothing failed: the card states what is true —
there is no translation, and the person holding the phone knows why, because they tapped Cancel.

### 4.6 Silence threshold

If no words are recognised within **3 000 ms** of `S2` starting, the card body becomes a single tertiary line —
`Listening… speak now` — plus three pulsing dots, and the dock level meter flattens to 10 % bars. This is an
invitation, not an error: no sound, no red, no "I didn't hear you".

The threshold resets on every recognised word. It never applies to a turn that already has text.

### 4.7 Copy per state

| State | Status copy (chip or line) | Dock |
|---|---|---|
| `S1-idle` | — | two talk buttons |
| `S2-listening` | `Listening · 0:07` (dock) | capture card + Stop |
| `S2-silent` | `Listening… speak now` (card) | capture card, flat meter |
| `S3-final` | — (no chip; source shrinks to 17 pt) | idle |
| `S4-translating` | `Translating…` | idle |
| `S4b-slow` | `Still translating…` + no-ETA sentence | idle |
| `S5-done` | timestamp only | idle |
| `F1-failed` | `Translation failed` · `No connection` | idle |
| `F1-cancelled` | `Not translated · Cancelled` | idle |
| `F2-audio` | `Audio unavailable · text only` | idle |
| `F3-incomplete` | `Not translated · Turn ended when you left the app` | idle |
| `F5-pair-unavailable` | banner title (see §17.4) | disabled + caption `Pair unavailable` |
| `F6-rejected` | `Translation failed` · `Couldn't process this recording` | idle |
| `F7-nothing-heard` | `Not translated · Nothing heard` | idle |

### 4.8 List ordering and scrolling

* Turns are ordered by **capture start time**; a late result fills its own card, never the newest one.
* The list is anchored to the bottom when it overflows (`defaultScrollAnchor(.bottom)` equivalent). A conversation
  shorter than the viewport starts at the top, directly under the nav bar.
* Auto-scroll to the newest turn may be suspended for **3 s** after a manual scroll gesture, then resumes.
* The list fades into the app background over the last 24 pt at the top edge and 26 pt above the dock; a card is
  never cut mid-line by the dock without a fade.
* New turn insertion: 8 pt rise + opacity, spring response 0.40 s / damping 0.86. Target reveal: height + opacity,
  0.35 s / 0.90.

### 4.9 UI thresholds (configurable defaults)

These are **UI** constants, not architecture performance promises. Names are the suggested `UserDefaults`/config keys.

| Key | Default | Meaning |
|---|---|---|
| `ui.silenceHintMS` | `3000` | show "speak now" hint with no words |
| `ui.slowTranslationMS` | `4000` | switch chip copy to the no-ETA variant |
| `ui.cancelAvailableMS` | `12000` | reveal `Cancel` on a pending translation |
| `ui.minTurnMS` | `300` | shorter taps create no card (`F4`) |
| `ui.maxTurnMS` | `60000` | auto-Stop with the `Stopped at 1:00` note |
| `ui.partialThrottleMS` | `150` | max partial-text redraw rate |
| `ui.caretPeriodMS` | `1200` | caret blink period (static under Reduce Motion) |
| `ui.toastDwellMS` | `4000` | toast lifetime |
| `ui.autoScrollPauseMS` | `3000` | manual scroll wins for this long |
| `ui.replayCooldownMS` | `250` | ignores double taps on play |
| `ui.levelAttackMS` / `ui.levelReleaseMS` | `80` / `180` | meter smoothing |
| `ui.slowCopyEscalation` | `true` | allows `Cancel` to appear at all (config kill-switch) |

The architecture lane may tune these; **no UI copy may state a latency number** because the UI cannot measure one.

**Timing tolerance (N7).** Timer-driven changes run on a 100 ms tick and may arrive **up to 600 ms late, never early**:
the 3 s hint may appear at 3.0–3.6 s, the 4 s copy swap at 4.0–4.6 s, the 12 s `Cancel` at 12.0–12.6 s. An early
appearance is a defect; a late one inside this window is a measurement artefact, not a bug. Prototypes and QC must
use the same tolerance or they will argue about ±400 ms forever.

---

## 5. Surfaces

### 5.1 Conversation — empty (`S1-idle-empty`)

First launch, nothing captured, mic permission not yet requested.

Layout (top → bottom): status bar · nav bar (pair chip left, gear right, no trash) · centred block · dock.

Centred block:

1. Letter discs A and B (26 pt) with a double-arrow glyph between them.
2. `Magyar ⇄ Deutsch` — 26 pt / 700 / −0.8 tracking.
3. White card (radius 20, padding 14/15) with two rows, label column 64 pt, text column 1fr:
   * **Magyar** — `Érintse meg a saját nyelvét, beszéljen, majd érintse meg a Stop gombot.`
   * **Deutsch** — `Tippen Sie auf Ihre Sprache, sprechen Sie, dann auf Stop.`
4. Caption 11.5 pt tertiary, centred: `A beszélgetés nem kerül mentésre · Das Gespräch wird nicht gespeichert`

Rules: no "Start" button (the dock is the only action), no permission prompt at launch, no illustration, no
sample conversation. The block is vertically centred with 40 pt extra bottom padding so it optically sits above the
dock rather than in the exact middle.

### 5.2 Conversation — turns (`S5-done`)

* Nav bar: pair chip (tap → language sheet), trash (only when ≥ 1 turn), gear.
* No title, no tab bar, no segmented control. The pair chip is the screen's identity.
* Turn list: 16 pt side margins, 10 pt gaps, newest at the bottom, dock pinned below.
* Background `--bgApp`; cards `--bgCard` radius 22 with a 4 pt leading speaker strip.

### 5.3 Conversation — playback

See §6.3. The card whose audio is playing swaps its play control for pause and gains no other change; the dock
becomes the playback bar. Both talk buttons are **absent** (not merely disabled) while audio plays.

### 5.4 Language sheet (`S1-pair-sheet`, `S2-pair-sheet`)

Bottom sheet, radius 26 top corners, grabber, scrim 42 % black.

* Title `Nyelvek · Sprachen` (the one intentionally bilingual chrome label — this surface is about languages).
* Subtitle (chrome, English): `Only Hungarian and German are supported in this version. Tap your language to start speaking.`
* Two rows (62 pt min height, hairline between, 26 pt disc, 17 pt name, 12.5 pt direction subline, `On device` badge
  when a local pack for that direction exists, chevron-right):
  * `A` · **Magyar** · `→ Deutsch`
  * `B` · **Deutsch** · `→ Magyar`
* Footer note 11.5 pt tertiary: `The pair is fixed. Menus are in English; instructions are in both languages.`
* Primary action `Done` (ghost, full width).

While a turn is running: the active row becomes tinted — `--a1tint` when A holds the turn, `--a2tint` when B does —
its subline reads `Speaking now · 0:07`, its chevron is replaced by an inline `Stop`; the other row is disabled with
the subline `Waiting for <active speaker letter>`: `Waiting for A` while A speaks, **`Waiting for B` while B speaks**
(N4 — never hard-coded). Subtitle copy becomes `A turn is running. Finish it before switching.` and the only button
is `Close`.

A disabled row keeps its `On device` badge — the local pack is still installed, so removing the badge would be a lie —
but the badge draws in `--inkSecondary` instead of `--ok`: on a disabled row, colour never claims availability.
Tint, subline and `Stop` are the only three differences between an active row and an idle one; nothing moves.

Tapping a row dismisses the sheet and starts that speaker's turn (same path as the dock).

### 5.5 Nav bar, trash and clear entry

* Pair chip: 32 pt capsule, `--bgCard`, 14 pt semibold, chevron-down 13 pt. VoiceOver: "Languages, Hungarian and
  German, button".
* Trash: 44 × 44 pt, appears only when ≥ 1 turn exists; label "Clear conversation". Raises the confirmation (§11.4).
* Gear: 44 × 44 pt, label "Settings".

### 5.6 Settings navigation

Pushed screen (not a sheet), back chevron + centred title `Settings`. Returning preserves the conversation and its
scroll position exactly.

### 5.7 Empty after clear (`PRIV-3`)

Identical to §5.1 plus a 4 s toast `Conversation cleared` (checkmark, inverted capsule above the dock). No other
change: no "undo", no summary of what was removed.

---

## 6. Components

### 6.1 Turn card

```
┌───────────────────────────────────────────────┐
│▌ (A)  MAGYAR → DEUTSCH              12:04     │  4 pt strip · 26 pt disc · 10.5 pt tags · 10.5 pt time
│  Jó napot! Hogyan jutok a főpályaudvarra?     │  17 / 22.5 pt, inkPrimary
│  ┌─────────────────────────────────────────┐  │  panel: radius 14, fill bgPanel, margin-top 9
│  │ DEUTSCH                          (▶)    │  │  header row 38 pt (holds the 38 pt control)
│  │ Guten Tag! Wie komme ich zum            │  │  20 / 26 pt, weight 600, −0.35 tracking
│  │ Hauptbahnhof?                           │  │
│  └─────────────────────────────────────────┘  │
└───────────────────────────────────────────────┘
```

| Property | Value |
|---|---|
| Width | 358 pt (390 − 2×16) |
| Padding | top 12 · trailing 15 · bottom 13 · leading 20 (4 pt strip + 16) |
| Radius | 22 pt; panel 14 pt |
| Speaker strip | 4 pt wide, full height, leading edge, `--a1` or `--a2` |
| Letter disc | 26 pt circle, 13 pt bold letter, fill `--a1`/`--a2`, ink `--a1ink`/`--a2ink` |
| Direction line | `MAGYAR → DEUTSCH`, 10.5 pt / 700, +0.55 tracking, `--inkTertiary`, 11 pt arrow glyph |
| Timestamp | 10.5 pt tabular, `--inkTertiary`, trailing |
| Source text | 17 pt / 22.5 pt, `--inkPrimary`, letter-spacing −0.25; **never dimmed, never truncated** |
| Target text | 20 pt / 26 pt / 600, `--inkPrimary`, −0.35 |
| Target panel | `--bgPanel`, radius 14, padding 7 / 12 / 10 |
| Language tag | 10.5 pt / 700 uppercase, `--inkTertiary` (label of the *source* line in the header, of the *target* line in the panel) |
| Card gap | 10 pt |

The card never mirrors for B. Both speakers' cards share one geometry; identity comes from disc letter, strip
colour, endonyms and target-language label. Rationale: a mirrored layout is unreadable to the person sitting
opposite, who already sees the phone upside down.

### 6.2 Dock — idle

* Container: `--bgApp`, 16 pt side padding, 8 pt top padding, 34 pt home-indicator area.
* Two buttons **174 × 64 pt** — `(358 − 10) / 2`, the only arithmetic that closes a 358 pt column (N5: v1.0 said 173,
  which leaves 2 pt unaccounted for) — 10 pt gap, radius 20, fill `--bgCard`, 1 pt inset `--sep` border.
* Button content: 26 pt disc (A teal / B amber) + 9 pt gap + column of `Magyar` (16.5 pt / 650) and `→ Deutsch`
  (12.5 pt, `--inkSecondary`).
* Disabled: fill transparent, border `--borderControl` (3.45 : 1), labels `--inkSecondary`, disc becomes outline
  with the letter in `--inkSecondary`. **Never a faded fill** — a 45 % opacity fill measured 1.75 : 1 for its own
  label and is not an acceptable disabled treatment. A disabled dock always carries the caption required by §6.3.1.

### 6.3 Dock modes

| Mode | Contents | Talk buttons | Mic |
|---|---|---|---|
| `idle` | two talk buttons (+ optional `Type instead` row, 44 pt, when typed entry is available) | enabled | closed |
| `capturing` | capture card: head row (disc · name · `Listening` · `m:ss`) + row (level meter · **Stop**) | absent | **open** |
| `playing` | playback card: play glyph · language · `Playing translation` · `m:ss` · mic-off note · `Stop` | absent | closed |
| `disabled` | idle layout with both buttons disabled + the caption required by §6.3.1 | disabled | closed |

Capture card: `--bgCard`, radius 22, 1.5 pt inset border in the speaker accent, padding 10 / 12 / 12 / 14.
Stop button: 104 × 48 pt, radius 14, fill `--a1`/`--a2`, ink `--a1ink`/`--a2ink`, 16 pt / 650, square-stop glyph.

Playback card: radius 22, 1.5 pt `--sep` border, 26 pt play disc in the *target* speaker's accent, and the note
`Microphone off while audio plays` with a mic-off glyph. `Stop` is a ghost button 96 × 44 pt.

Transitions between modes are a height + opacity spring (response 0.34 s, damping 0.86). Under Reduce Motion: 120 ms
cross-fade, no height animation.

### 6.3.1 Disabled-dock caption (B5)

v1.0 contradicted itself — §6.3 required a caption, §7.3 forbade it for mic denial. One rule replaces both:

* **Every `disabled` dock carries exactly one caption line.** There is no exception for microphone states, for
  offline states or for the pair state.
* Type 11.5 pt / 15 pt, `--inkSecondary`, centred, 6 pt below the button row, inside the dock's 16 pt side padding,
  above the home-indicator area. Max **2 lines at base sizes, 3 lines at AX3+**; the dock grows by 15 pt per extra
  line. It never ellipsises and never scrolls.
* Content = the short reason of **every blocker that is currently true**, in the D11 order, joined by ` · `:

| Blocker true | Caption fragment |
|---|---|
| pair unavailable | `Pair unavailable` |
| microphone denied | `Microphone off` |
| microphone restricted | `Microphone restricted` |
| offline (with or without a pack) | `Offline` |

  Examples, always in that order: `Offline`, `Microphone off`, `Microphone off · Offline`,
  `Pair unavailable · Microphone off`, `Pair unavailable · Offline`,
  `Pair unavailable · Microphone off · Offline`.
* The caption names the *reason at the point of the failed tap*; the banner (§6.6, §8.10) explains it in full and
  carries the action. The two are deliberately not the same string: a banner body is a sentence, a caption is a label.
* When `Type instead` is present (`E2b`), the caption still reads `Offline` — the row underneath is the escape, not a
  second reason.
* No caption in `idle`, `capturing` or `playing`: those docks are not disabled.
* Accessibility: the caption is part of the dock's accessibility summary (`"Microphone off. Two talk buttons,
  disabled."`), not a separate focusable element and not a live region — it appears with a state change that is
  already announced (§12.2).

### 6.4 Replay control

* 38 pt circle inside the panel header, trailing edge; background `--bgCard`, 1 pt `--borderControl` inset ring,
  glyph in the speaker accent. Hit area 44 × 44 pt (3 pt slop, no overlap with the header's other content).
* **Idle**: outline play triangle. VoiceOver: "Play German translation, button".
* **Playing**: filled circle in the speaker accent, pause glyph; value "Playing".
* **Preparing audio**: three dots, control disabled (audio engine still synthesising) — max 2 s before it either
  plays or falls to `F2`.
* **Unavailable**: slashed speaker in `--inkSecondary`, control disabled, footer says `Audio unavailable · text only`.
* Tap cooldown 250 ms. Starting playback stops any other playback and cannot start while capturing.

### 6.5 Chips

24–25 pt tall, radius 8, 11.5 pt / 650, 1 pt inset border, 9 pt horizontal padding, 6 pt gap to a 14 pt indicator.
Variants: neutral (border `--sep`, ink `--inkSecondary`), live (border + ink in the speaker accent), danger
(border + ink `--danger`). Never used to carry the only copy of a state — the card's text always says it too.

### 6.6 Banner

Full width inside the 16 pt margins, radius 16, 4 pt leading bar in `currentColor`, 17 pt glyph, 14 pt / 650 title,
12–12.5 pt body, optional paired HU/DE block, optional action row: **12 pt above the row, 10 pt between buttons,
buttons 34 pt tall with a 44 pt hit area** (5 pt of transparent slop above and below, §12.7). v1.0's "42 pt spacing"
described nothing measurable and is retired (N7).

Variants: `warn` (`--warn` on `--warnTint`), `danger` (`--danger` on `--dangerTint`), `info` (`--inkPrimary` on
`--bgCard` with a `--sep` ring). Banners push the list down and scroll nothing; they are not modal and never cover
the turns they explain.

**One banner slot (D11).** At most one banner is on screen. When several action-required conditions are true, the
highest-ranked one wins and the others are *replaced*, never stacked; the full precedence table and the transition
rules are in §8.10. Toasts are a separate overlay layer and do not compete for the slot.

### 6.7 Sheets, alerts and toasts

* **Bottom sheet**: radius 26 top, grabber 36 × 5 pt at 35 % tertiary, 16 pt side padding, 26 pt bottom padding,
  scrim 42 % black. Dismiss by grabber drag, scrim tap, or the sheet's own close action.
* **Confirm alert** (system style): 272 pt wide, radius 16, title 16.5/650 centred, body 12.5/17 centred,
  two 43 pt actions split by a hairline. Destructive action in `--danger` on the right.
* **Toast**: inverted capsule (fill `--inkPrimary`, ink `--bgApp`), 12 pt / 500, 14 pt glyph, max 330 pt wide,
  **bottom edge 6 pt above the dock's top edge** — measured from the dock, never a fixed offset from the screen
  bottom (N8, §0.1) — 4 s dwell, never blocks taps, announced once. The toast layer is the region above the dock,
  so the dock's own height (idle 106 pt, one caption line 127 pt, caption + `Type instead` row 181 pt, AX3 stacked
  buttons 228 pt, 310 pt at AX5 on a 320 pt screen) shortens the list instead of lifting the toast into the dock:
  **no toast ever covers a talk button, the `Type instead` row, the caption or the home area.** At-rest values at
  390 pt width, base type, measured against the bottom edge: idle **112 pt** (106 + 6, unchanged from v1.1), one
  caption line **133 pt**, caption + `Type instead` **187 pt**, AX3 **234 pt**. The 200 ms entrance may travel 6 pt
  downward from the resting edge; the dock's own 8 pt top padding absorbs it, so the capsule still touches no
  control (14 pt to the first talk button at rest, 8 pt mid-entrance). `112 pt above the bottom edge` is retired as
  a constant: it was the idle dock's 106 + 6 and was only correct while the dock was 106 pt tall.

---

## 7. Microphone permission

### 7.1 First-use rationale (`P1-rationale`)

Shown on the **first talk tap**, never at launch. Custom bottom sheet, above the scrim.

* 52 pt circle with a mic glyph.
* Title `Speak to translate` (23 pt / 700, centred).
* Paired body (label column 64 pt), 14 pt / 19.5 pt:
  * **Magyar** — `A mikrofon csak akkor kapcsol be, amikor megérinti a saját nyelvét. A beszédét a fordítási szolgáltatás dolgozza fel.`
  * **Deutsch** — `Das Mikrofon wird nur aktiv, wenn Sie Ihre Sprache antippen. Ihre Sprache wird vom Übersetzungsdienst verarbeitet.`
* Fine print: lock glyph + `You can turn this off any time in iOS Settings.`
* Actions: `Continue` (50 pt primary) → system prompt; `Not now` (50 pt ghost) → dismiss, no system prompt.

`Not now` leaves the talk buttons enabled; the next tap re-opens this sheet. The sheet is not shown again once the
system permission has been granted.

### 7.2 System prompt handoff (`P2-system-prompt`)

iOS-owned; the app cannot restyle or re-show it. Order is strict: **rationale first, system prompt second**.
The purpose string must name the use, e.g. `Híd uses the microphone only while you hold a turn. Your speech is
processed to translate it.` After the response:

* `Allow` → close both surfaces, start the turn the user asked for (`S2`).
* `Don't Allow` → close both, do not start, show `E1-mic-denied` (§7.3) inline.

### 7.3 Denied (`E1-mic-denied`)

* Danger banner above the list: title `Microphone access is off`, body `Speech translation needs the microphone.
  Finished turns stay readable.` (§17.4), then the paired HU/DE block, then actions `Open iOS Settings` (primary) and
  `Not now` (ghost). The English title/body were missing from the v1.0 copy deck and are now part of it (B4).
* Dock: both talk buttons disabled (§6.2 treatment) **with the caption `Microphone off`** (§6.3.1). v1.0 said there
  was no caption line here and required one everywhere else; the caption is required in every disabled state (B5),
  because it is the only thing still on screen where the user's tap just failed.
* Turns remain readable and replayable. Nothing is hidden.
* `restricted` (Screen Time / MDM) variant: title `Microphone access is restricted`, body `A device policy blocks
  the microphone. Nothing was lost.`, paired HU/DE, **no action row** (iOS Settings cannot grant a policy), dock
  caption `Microphone restricted`.

### 7.4 Return from Settings (`E1b-mic-granted`)

On `sceneDidBecomeActive`, re-read `AVAudioSession.sharedInstance().recordPermission`:

| Result | UI |
|---|---|
| granted | banner replaced by a 4 s `info` confirmation (`Microphone is ready`), dock re-enabled, toast `Microphone turned on — tap a language to speak`, VoiceOver announcement |
| still denied | banner unchanged, no new copy, no nag, no second rationale |
| restricted | restricted banner unchanged |

The confirmation competes for the single banner slot (§8.10): if a higher-ranked banner (pair or offline) is true when
the grant lands, the `info` banner is **not** shown — the toast and the announcement still fire, so the user is told
nothing twice and the blocking banner is not displaced by good news.

The app never assumes a grant and never re-asks iOS internally (iOS will not show the prompt twice).

---

## 8. Connectivity and capability

### 8.1 Offline before a turn (`E2-offline`)

Trigger: reachability says offline **or** the last request failed with a connection error, and no local pack exists.

* `warn` banner: `You're offline` / `Speech translation needs an internet connection. Your finished turns stay on
  screen.` + paired HU/DE body + `Try again`.
* Both talk buttons disabled, with the dock caption `Offline` (§6.3.1). Prior turns preserved and replayable (if
  their audio is cached; otherwise the play control shows `F2` for that turn — it is not hidden).
* `Try again` re-probes reachability and pair availability without opening the mic; on success the banner disappears
  and the dock re-enables.

**Copy must not promise anything unconfirmed:** no "your audio never leaves the device", no pack size, no
"works everywhere", no claim that offline speech exists.

### 8.2 Capability gate for typed fallback (`E2b-offline-typed`)

One flag decides whether the typed path exists at all:

```
offlinePairAvailable = localPack(hu→de).installed && localPack(de→hu).installed
```

| `offlinePairAvailable` | App state | UI |
|---|---|---|
| `false` | offline | §8.1 exactly. No typed affordance anywhere: no `Type instead` in the banner, no row in Settings beyond `Not installed`, no entry point in the language sheet. |
| `true` | offline | `warn` banner `You're offline — typed translation still works` / `Hungarian ↔ German runs on this device. Speech does not: it needs a connection.` + `Type instead` primary. Dock disabled **plus** a 44 pt `Type instead` row under it; the caption still reads `Offline` (§6.3.1). |
| `true` | online | Typed entry is reachable only from Settings › Offline (`Type to translate` row). It is not part of the primary flow. |
| `false` | online | No typed entry anywhere. |

Speech capture is **never** offered offline, in any state. The talk buttons are disabled before the typed path is
mentioned, so the visual order always reads "speech needs a connection" first.

### 8.3 Typed fallback flow (`E2c-typed-entry`, `E2d-typed-result`)

Bottom sheet: `Type to translate`.

* Subtitle: `On-device Hungarian ↔ German · works offline` (→ `Translated on this device` once a result exists).
* Segmented direction control (A · Magyar → Deutsch | B · Deutsch → Magyar), 36 pt segments, 3 pt inset tray
  (36 pt visual + 6 pt slop = 48 pt hit, §12.7).
* Multiline field, `--bgPanel`, radius 14, min height 86 pt, 16 pt / 22 pt, caret in the speaker accent. Its
  placeholder and its accessibility label are both `Text to translate` (§17.5) — the placeholder disappears on the
  first character, the label does not.
* `Translate` (50 pt primary), disabled when the field is empty or unchanged: neutral fill, `--inkSecondary` label,
  no error copy.
* Result: the **same target panel component** as a spoken turn (label + play control + 20 pt target text). Where no
  local voice exists for the target language the play control follows `F2`'s no-voice rule (§8.9) — slashed speaker,
  disabled, no retry — never a live-looking control that cannot work.
* The typed turn is inserted into the conversation list as a normal turn card (letter, strip, labels, timestamp) so
  a mixed conversation stays one list — plus a footer line `Typed · on this device` (12 pt, secondary). The footer
  stays in the card, not only in the sheet: provenance must survive dismissal, and a reader scrolling back is
  entitled to know that this turn was translated on the phone rather than by the service.

Failure inside the typed flow (local MT error): inline `Couldn't translate this text` under the field with
`Try again`; the field keeps its content. The sheet is never dismissed on failure.

Dismissal keeps the draft for the session; Clear removes drafts together with turns. Nothing is written to disk.

### 8.4 Fixture transitions for the capability gate

Prototype and QC need to reach both sides of the gate deterministically:

| Fixture switch | Transition | Expected UI |
|---|---|---|
| `packs: installed → not installed` | Settings › Offline row flips to `Not installed`; typed entry disappears from banner, dock and Settings; an open typed sheet closes with no error | no crash, no orphan sheet |
| `packs: not installed → installed` | while offline, the banner upgrades from §8.1 to §8.2 on the next reachability/pack check; `Type instead` appears | banner swap, no reload of the conversation |
| `offline while typed sheet is open` | sheet stays open and functional (local MT), header note stays "works offline" | typed turn can complete |
| `network returns while typed sheet is open` | sheet stays open; no forced dismissal; the dock behind it re-enables | — |
| `packs removed while a typed result is on screen` | existing turn stays readable; only new typing is blocked | prior turns preserved (§8.1 rule) |

### 8.5 Network failure during a turn (`F1-failed`)

* Failure is rendered **inside the turn card**, never as a global alert: the source text is the most valuable thing
  on screen.
* Layout: warning glyph (17 pt) + `Translation failed` (14 pt / 650) + reason (12 pt secondary), then an action row
  with `Retry` (34 pt primary, `--inkPrimary` fill, 44 pt hit) — and nothing else. There is no `Cancel` on a failure
  (D12): nothing is pending, and v1 has no per-turn delete, so a second control would only invent an exit that the
  app does not have.
* Reason strings: `No connection` (URLError class), `Service unavailable` (5xx / provider error),
  `Service took too long` (timeout).
* The card keeps its timestamp and position. It does not move to the bottom.

### 8.6 Retry and Cancel

| Action | Effect |
|---|---|
| `Retry` | re-sends the **final text** (audio is not re-recorded); card returns to `S4`, same position, same timestamp |
| `Cancel` (on `S4b` only) | ends the wait; the card becomes `F1-cancelled` — `Not translated · Cancelled`, `Retry` offered, source kept; the in-flight response is discarded (§9.4) |
| `Cancel` anywhere else | **does not exist** (D12). `F1-failed` and `F6` offer `Retry` (plus `Type instead` when a pack exists), `F2` offers audio recovery, and there is no per-turn delete in v1 — Clear is the only removal |
| Retry while offline | immediate `F1` with `No connection`; no spinner-then-error theatre |

Retry is idempotent: the same text produces at most one visible target. A duplicate response for the same turn id is
dropped.

`F1-cancelled` keeps `Retry` because the text is still valuable and still on screen: cancelling the *wait* is not
cancelling the *sentence*. The difference between `F1-failed` and `F1-cancelled` is one line and one glyph — that is
the whole visible cost of telling the truth about who ended the request.

### 8.7 Pair unavailable (`F5-pair-unavailable`)

A **pair-level** signal — from the service or from pack status, never inferred from a failed recognition.

* Danger banner above the list: `Hungarian ↔ German isn't available right now` / `The translation service can't
  handle this pair at the moment. Nothing was lost.` + paired HU/DE body + `Check again` (primary) + `Settings`
  (ghost).
* Both talk buttons disabled until `Check again` returns positive, with the dock caption `Pair unavailable`
  (§6.3.1). Typed entry is offered here **only** when `offlinePairAvailable` is true (it does not depend on the
  service).
* Prior turns are untouched and stay readable/replayable.

**No copy may imply detection.** The speaker declared the language by tapping; the only honest explanations are
availability and processing. Strings such as "we couldn't detect the language", "language not supported" (as a
statement about the *speaker*) or "didn't understand the language" are forbidden.

### 8.8 Utterance rejection (`F6-rejected`)

Service accepts the pair but rejects this recording (too long, too noisy, unsupported content).

* Turn card only: `Translation failed` + `Couldn't process this recording`, actions `Retry`, `Type instead` (when a
  pack exists). The rest of the conversation stays usable, the dock stays enabled.

### 8.9 Translated audio unavailable ≠ translation unavailable

| | `F1` (no translation) | `F2` (no audio) |
|---|---|---|
| Target text | absent | **present, final, full contrast** |
| Glyph | warning triangle | slashed speaker |
| Title | `Translation failed` | `Audio unavailable` |
| Footer | one service reason + `Retry` | `Audio unavailable · text only` + **exactly one** of the two rows below |
| Play control | absent | present but disabled (slashed speaker) |
| Recovery | re-run translation | see the two variants |

**`F2` has exactly two variants** (N2). The app knows which one applies from `voiceAvailable(targetLang)`:

| Variant | When | Second footer row | Action |
|---|---|---|---|
| `F2-transient` | a voice exists; synthesis or playback failed | `Retry audio` (34 pt ghost, 44 pt hit) | re-runs TTS only (T20) |
| `F2-no-voice` | no voice installed for the target language | `No voice for German on this iPhone` + a `Settings › Accessibility › Spoken Content` link row | **none** — `Retry audio` must not be rendered |

Never both. A control that cannot succeed is not an affordance, and rendering `Retry audio` next to the no-voice line
told the user "retry" and "there is nothing to retry" in the same breath. The no-voice line is informational:
`--inkSecondary`, no button chrome, no ring, and it is not announced as an error. The German voice name is generated
from the target language (`No voice for Hungarian on this iPhone` in direction B).

Colour never carries the distinction: icon shape and wording differ before hue does. Both states keep identical card
geometry, and exactly one of them contains the target text.

### 8.10 Banner precedence and the single slot (B2)

Several action-required conditions are reachable at the same time: microphone denied **and** offline; pair
unavailable **and** offline; all three at once. v1.0 never said which banner wins, so a prototype had to invent an
order. This is the order, and it is total:

| Rank | Banner | Variant | True when | Actions |
|---|---|---|---|---|
| 1 | `F5-pair-unavailable` | danger | the pair signal is unavailable — blocks every translation path, including typed-with-pack | `Check again`, `Settings` |
| 2 | `E1-mic-denied` / `E1-mic-restricted` | danger | record permission denied or restricted by policy | `Open iOS Settings`, `Not now` (none when restricted) |
| 3 | `E2-offline` / `E2b-offline-typed` | warn | offline or degraded; speech is impossible | `Try again`, or `Type instead` when a pack exists |
| 4 | `E1b-mic-granted` | info | the grant just landed | none |
| 5 | — | none | nothing is wrong | — |

Rules:

1. **Exactly one banner is rendered:** the highest-ranked condition that is currently true. Lower-ranked conditions
   never stack beneath it and never appear as a second banner.
2. **Nothing is hidden.** The disabled dock's caption (§6.3.1) names *every* true blocker in this same order. A user
   who sees only the pair banner still learns from the dock that the phone is offline and the mic is off.
3. **Hand-off is atomic.** When the top condition clears, the next true condition's banner is rendered in the same
   frame — no empty slot flash, no re-animation of the list, no scroll jump.
4. **Good news never displaces a blocker.** `E1b-mic-granted` is a 4 s confirmation, not a status: if rank 1–3 is
   true when the grant lands, no `info` banner is drawn; the toast and the VoiceOver announcement still fire.
5. **Toasts are an overlay**, not a banner: their bottom edge sits 6 pt above the dock's top edge (§6.7), so a toast
   may appear with any banner and never covers the dock it comments on.
6. **Why this order:** *capability → authority → transport.* The pair signal invalidates every path including the
   typed one, so it is the outermost blocker. Microphone permission is device authority: stable, user-owned, and
   fixed only in iOS Settings. Connectivity is transport: it changes without the user doing anything, and the most
   volatile state must never be the one that outranks a stable, user-owned setting. Stable before volatile,
   authority before transport.
7. The banner is a *rendering* of state, never state itself: it is recomputed on every change of
   `mic`, `network`, `pairAvailability`, `packs` and on `sceneDidBecomeActive`. No banner is ever dismissed by the
   user except through its own action.

---

## 9. Lifecycle, interruption and stale results

### 9.1 Background

Leaving the app mid-turn ends the turn immediately: the mic closes, no translation is requested, and the turn is
marked `F3-incomplete` with whatever text was captured (or removed entirely if nothing was captured — `F4`, no toast).

**`F7` is a Stop path only (B6).** `Nothing heard` is written when *the user* ends a turn that produced no words
(Stop or end-of-speech at ≥ 300 ms). A background, a call or Siri on an empty turn produces **no** card: the user did
not finish anything, and a receipt for a turn they were interrupted out of is noise, not information. The trigger is
therefore "did the user stop it?", not "was it empty?" — which is also why `F4` keeps its `< 300 ms` rule: a tap that
short was never a turn in the first place.

### 9.2 Interruption

A call, Siri, Control Center or another audio session interruption behaves exactly like §9.1. The card's reason line
names the cause (`Turn ended by an interruption`). No auto-resume, ever.

### 9.3 Foreground return

The app never restores a capture session or starts a turn on return. The dock always comes back in `idle`. This is a
privacy requirement, not a preference: the room may have changed and the other person may not know recording resumed.

### 9.4 Stale results

A result is **stale** when its turn id is no longer live (cancelled, cleared, replaced or the app was backgrounded
while it was in flight).

| Situation | Behaviour |
|---|---|
| Result arrives for a cancelled turn | discarded, never rendered; one toast `A translation arrived after its turn ended — discarded.` (4 s). The toast is unconditional on this path: `Cancel` only exists on `S4b`, where the card is visibly showing `Still translating…`, so the user always saw something that is now gone (v1.0's "if the user saw a spinner" was unmeasurable — N7) |
| Result arrives after Clear | discarded with **no toast** — resurfacing content would defeat the destructive action |
| Result arrives for a turn whose text was already replaced | discarded, no toast |
| Two results for the same turn id | first wins, second dropped |
| Audio finishes after the turn was cleared | playback stops immediately, no state change |

The toast exists only to prevent "I saw a spinner and then nothing", never to resurface content.

---
## 10. Settings (`SET-1`)

Pushed screen. Inset grouped list: section label (10.5 pt / 700 uppercase, `--inkTertiary`, 11 pt top padding),
then a `--bgCard` group with radius 16 and 14 pt horizontal padding. Rows are 52 pt minimum, 15.5 pt label,
11.5 pt secondary subline, trailing control.

| Section | Row | Trailing | Subline |
|---|---|---|---|
| Conversation | Languages | pill `Magyar ⇄ Deutsch` (neutral) | `Fixed pair. Menus are in English; instructions appear in Hungarian and German.` |
| Audio | Play translations automatically | switch, **off** | `Off by default. When off, tap ▶ on any turn.` |
| Microphone | Microphone access | pill `Allowed` / `Off` | `Only while you hold a turn.` / `Off — speech is unavailable.` |
| Offline | On-device Hungarian ↔ German | pill `Installed` / `Not installed` | `Typed translation only. Speech always needs a connection.` |
| Privacy | What happens to your audio and text | chevron | — |
| | Clear conversation | `Clear` in `--danger` | `Removes every turn from this iPhone.` |
| About | Version | — | `Híd 1.0 (1) · iPhone` |

Footer under the last group: `For everyday conversation. Not for medical, legal or emergency use.`

Rules:

* **Autoplay default off.** Turning it on does not change any existing card; it only plays the next completed
  target automatically. Autoplay still cannot overlap capture: if a turn is running, the new target waits and its
  play control shows the paused state until capture stops.
* **Chrome language is fixed to English in v1 (D9).** There is no UI-language switch and no `App language` row. On a
  shared phone no single chrome language serves both speakers, so every instruction that must be understood by both
  is printed twice (D10) and the menus stay English. The `Languages` row carries that rule as a caption instead of a
  control — a row that opens a picker with three options and localises nothing is worse than no row at all.
* **No hidden preferences.** No voice picker, no speed, no theme, no analytics opt-in in v1.
* Rows are static except: the autoplay switch, Privacy (push), Clear (confirm alert), Microphone (opens iOS Settings
  when the status is Off). Seven rows, no dead controls: a row that looks tappable must do something.

### 10.1 Why the language picker was removed (B3)

v1.0 promised a Magyar / Deutsch / English picker but only localised the dock, card and reason strings — Settings
labels, Privacy blocks, section headers and every banner title and body existed in English only. Supplying HU and DE
for the whole chrome is a real localisation project (roughly 3× the deck, with a review loop for two languages), and
it would still be wrong for one of the two people holding the phone.

The product argument is the deciding one: **the phone has no single reader.** A Hungarian and a German speaker share
it, so a chrome language chosen by whoever opened Settings last is a foreign language to the other person on their
next turn. The app therefore keeps the chrome in one language (English, the only shared third option) and spends its
bilingual budget where it changes behaviour — every action-required state (D10) — instead of on menus nobody needs
twice.

Consequence for §19: *localising chrome* is out of scope for v1, not deferred by accident. If a later version ships
HU/DE chrome, §17 already carries HU/DE for the paired surfaces and for the card strings, and the picker returns as a
`Localization` project with its own acceptance pass — not as a Settings row.

---

## 11. Privacy and data use

### 11.1 Privacy screen (`PRIV-1`)

Pushed from Settings. Four short blocks, no policy prose, no links out:

| Block | Copy (chrome, English shown) |
|---|---|
| Microphone | `Híd asks for the microphone the first time you tap a language, and records only while one turn is running. There is no always-listening mode and no wake word.` |
| Audio and text | `While a turn runs, your speech is turned into text on the device. That text is sent to {{provider}} to be translated, and the translated text is sent back to be spoken.` |
| Storage | `Turns live in memory while the app is open. Nothing is written to storage, backed up or added to a history. Closing the app or tapping Clear removes them.` |
| Not for emergencies | `Machine translation can be wrong. Do not use Híd for medical, legal or emergency conversations.` |

### 11.2 The data-handling sentence is generated, not typed

`privacy.dataHandling` is assembled at build time from the confirmed processing contract. Three hard rules:

1. **If a provider is not confirmed**, `{{provider}}` resolves to the generic subject `the translation service`
   (`privacy.providerFallback`, §17.5) and the sentence keeps its shape: *"That text is sent to the translation
   service to be translated…"*. If the contract cannot confirm that translation happens off the device at all, the
   whole sentence collapses to: `Your speech is processed to translate it.` — shorter, never vaguer-but-stronger.
2. **No claim the contract cannot prove.** If the contract does not state on-device handling, retention or
   transport, the UI does not mention them. Wording such as "audio never leaves your device" is forbidden unless it
   is literally true for the shipping configuration.
3. **The generic subject is a token, never a sentence** (N6). "The translation service" is permitted because it is
   true under D8 — speech translation is online-only, so the text does go to *a* service — and because the fallback
   it replaces ("processed to translate it") answers none of the questions the Privacy screen exists to answer.
   Both forms are substituted by the build; neither may be typed into a view, so the rationale fine print, the
   system-prompt purpose string and the Privacy block can never drift apart.

The same string feeds the rationale sheet's fine print and the system-prompt purpose string, so UI and privacy text
can never disagree.

### 11.3 Clear

Two entry points, one behaviour:

* Nav-bar trash (visible only when ≥ 1 turn exists).
* Settings › Clear conversation.

Both raise the confirmation. There is no long-press, swipe, shake or gesture-only path.

Clearing removes: turns, drafts in the typed sheet, cached target audio, and any pending request (its result becomes
stale — §9.4, silent). It does not touch Settings, permissions or installed packs.

### 11.4 Confirmation (`PRIV-2`)

System-style alert, 272 pt wide:

* Title: `Clear this conversation?`
* Body, bilingual (HU then DE, separated by a line break):
  * `Minden beszélgetés törlődik erről a telefonról. Ez nem vonható vissza.`
  * `Alle Übersetzungen werden von diesem Telefon gelöscht. Das kann nicht rückgängig gemacht werden.`
* Actions: `Cancel` (left, plain) · `Clear` (right, `--danger`, 650).

Rules: the destructive action is never the default/return-key action; no "Don't ask again"; no undo toast (an undo
would keep the content alive in memory and defeat the action). After confirming, the screen shows §5.7.

---

## 12. Accessibility

### 12.1 VoiceOver order per turn card

1. `"Speaker A, Hungarian, translated to German"` — the card header as **one** element (letter + endonyms + direction).
2. Source text, with `accessibilityLanguage = "hu-HU"`.
3. `"German translation"` — the label of the target panel.
4. Target text, with `accessibilityLanguage = "de-DE"`.
5. `"Play German translation, button"` (value `Playing` while active).

Card container: `.accessibilityElement(children: .contain)` so the five items are siblings, not nested.

### 12.2 Announcements

| Moment | Announcement | Why |
|---|---|---|
| Turn starts | "Listening, Hungarian" (once) | confirms who the mic is open for |
| Partial text updates | **none** | a 4 s sentence would otherwise be read six times |
| Turn finalised | "Heard: <source>" (once, in the source language) | confirms what was captured |
| Target ready | "German translation: <target>" (once, attributed `de-DE`) | the payload reaches a blind user without focus hunting |
| Failure | "Translation failed, no connection, Retry available" (once) | actionable, no repetition on re-render |
| Turn cancelled | "Translation cancelled, Retry available" (once) | the user tapped Cancel, but the card also changes when the late result is dropped |
| Turn ended with no words | "Turn ended, nothing heard" (once) | the card gains no text, so the change is otherwise invisible |
| Stale drop | the toast text only | explains a spinner that vanished |

Use `UIAccessibility.post(notification: .announcement, argument:)`; never `.layoutChanged` for text that the user did
not cause. Never announce on every `body` evaluation — announcements are emitted from state transitions only.

### 12.3 Pronunciation language

Every localized text view carries an explicit `accessibilityLanguage` (source line = the speaker's language, target
line = the other). Never inherit the chrome language for conversation content, and never mix languages inside one
`Text` element.

### 12.4 Dynamic Type

| Role | Base | AX3 | AX5 | Weight |
|---|---|---|---|---|
| Target text | 20 / 26 | 24 / 32 | 30 / 38 | 600 |
| Source text | 17 / 22.5 | 20 / 27 | 24 / 32 | 400 |
| Partial source | 20 / 26 | 23 / 30 | 28 / 36 | 400 |
| Dock label | 16.5 | 19 | 22 | 650 |
| Dock subline | 12.5 | 14 | 16 | 400 |
| Body / caption | 12.5 / 17 | 14.5 / 20 | 19 / 25 | 400 |
| Language tag | 10.5 | 12 | 13 | 700 · +0.55 |

**AX3 is pinned, not implied (N1).** v1.0 only named base and AX5, so a prototype had to interpolate; the values above
are exactly what those prototypes produced, so nothing they measured changes. Rules: AX4 interpolates linearly between
AX3 and AX5; AX1–AX2 follow the platform ramp and are not pinned here; nothing grows beyond AX5. The dock caption
(§6.3.1) uses the body/caption role and may take one extra line at AX3+ before the dock grows.

At **AX3 and above** the two talk buttons stack full-width (76 pt each, 10 pt gap). The pair chip remains in the nav
bar so direction is never lost. `ViewThatFits` drops the `→ Deutsch` subline before any wrap: candidate A is the
one-line label + subline with `.lineLimit(1)` and `.fixedSize(horizontal: true, vertical: false)` so the fallback can
actually be selected.

All cards grow vertically with type; no text is truncated, ever. A tall card scrolls, it does not clip.

### 12.5 Contrast

Measured pairs (§14.3) meet 4.5 : 1 for text and 3 : 1 for control boundaries in both schemes. Under **Increase
Contrast**: hairlines and control borders use `--borderControl` at full strength, and the target panel gains a 1 pt
`--borderControl` border so it survives greyscale.

### 12.6 Reduce Motion

| Default | Reduce Motion |
|---|---|
| Card insert: 8 pt rise + fade, spring 0.40/0.86 | 120 ms cross-fade |
| Dock morph: height + opacity spring 0.34/0.86 | instant height, 120 ms fade |
| Target reveal: height + opacity 0.35/0.90 | 120 ms cross-fade |
| Level meter: 26 animated bars | static 5-pip bar (still not announced) |
| Caret blink 1.2 s | static caret |
| Replay press: scale 0.96 | no scale |

### 12.7 Hit areas, invisible slop and reach (N3)

**The rule.** Every interactive control has a hit area of at least 44 × 44 pt. When its *visual* height is below 44 pt,
the hit area is extended by transparent slop: centred on the visual bounds, drawing nothing, changing no layout,
never overlapping a sibling control's hit rect, and never extending past its parent card, panel or banner. A 32–34 pt
control that ships without that slop is a defect, not a judgement call — the S4b `Cancel` in the v1.0 prototype was
78 × 34 pt with `elementFromPoint` already missing one pixel outside its edge (QC P6).

| Control | Visual | Hit area | Slop |
|---|---|---|---|
| Talk button | 174 × 64 | same | — |
| Stop (capture) | 104 × 48 | same | — |
| Stop (playback card) | 96 × 44 | same | — |
| Replay / play control | 38 ⌀ | 44 × 44 | 3 pt all round |
| Pair chip | 185 × 32 | 185 × 44 | 6 pt top/bottom |
| In-card `Cancel` (S4b), `Retry` (F1, F1c, F3, F7), `Retry audio` (F2) | 78 × 34 | 78 × 44 | 5 pt top/bottom |
| Banner actions | 34 tall | 44 tall | 5 pt top/bottom, 10 pt between buttons |
| Segmented direction control | 36 tall | 48 tall | 6 pt top/bottom |
| `Type instead` row | 44 tall | same | — |
| `Done`, `Translate`, `Continue`, `Not now` | 50 tall | same | — |
| Sheet rows (language, settings) | 52–90 | same | — |
| Nav buttons (trash, gear, back) | 44 × 44 | same | — |

* No primary action above y = 700 pt on a 390 × 844 screen; both talk buttons live in the bottom 90 pt.
* Gestures are never the only path: every action has a visible control (no swipe-to-clear, no long-press-to-replay).
* Smart Invert and greyscale keep every distinction (§14.1: colour is redundant).
* An implementation that gets its 44 pt from padding rather than slop is fine — the rule is about the *tappable*
  rectangle, not about how it is produced. What is not fine is a 34 pt button whose 34 pt is the whole target.

---

## 13. Layout and responsive rules

### 13.1 Base grid

| Token | Value |
|---|---|
| Screen width (design) | 390 pt |
| Page margin | 16 pt |
| Content column | 358 pt |
| Turn gap | 10 pt |
| Section gap (settings) | 8 pt |
| Spacing scale | 2, 4, 8, 10, 12, 14, 16, 20, 24 |
| Safe areas | top 54 pt (status bar), bottom 34 pt (home indicator) |
| Nav bar height | 44 pt |
| Dock height (idle) | 8 + 64 + 34 = 106 pt |

### 13.2 Widths

| Width | Behaviour |
|---|---|
| 430 pt (Pro Max) | same 16 pt margins; cards widen; the 20 pt target measure grows to ~29 characters per line |
| 390 pt (base) | reference rendering, all numbers in this document |
| 375 pt (mini) | dock buttons 166.5 pt (`(343 − 10) / 2`, rendered as 167 on a 2× grid); labels unchanged; `→ Deutsch` subline kept |
| 320 pt (SE class) | dock buttons 139 pt (`(288 − 10) / 2`); subline dropped via `ViewThatFits`; target 18 pt / 24 pt |

### 13.3 Height, rotation, devices

* Portrait only in v1. Landscape is not supported and does not mirror for the opposite speaker — a mirrored layout
  was considered and rejected (it doubles the surface without helping the person reading upside down).
* iPad: not supported (iPhone app, scaled). No split view.
* Keyboard: the typed sheet rises with the keyboard; the sheet's primary action sits above it; the conversation
  behind is not resized.
* Safe areas are always respected; the dock never sits under the home indicator.

---

## 14. Tokens

### 14.1 Colour (semantic, both schemes)

| Token | Light | Dark | Use |
|---|---|---|---|
| `bgApp` | `#F2F2F7` | `#0E0E11` | screen background, dock |
| `bgCard` | `#FFFFFF` | `#1B1B20` | turn cards, talk buttons, sheets |
| `bgPanel` | `#ECECF3` | `#242429` | target panel |
| `inkPrimary` | `#111114` | `#F3F2F7` | source and target text |
| `inkSecondary` | `#4E4E57` | `#B7B6C0` | captions, sublines, status |
| `inkTertiary` | `#6B6A74` | `#8E8D99` | language tags, timestamps |
| `sep` | `#CFCFD8` | `#3A3A44` | decorative hairlines, card rings |
| `borderControl` | `#8A8994` | `#8B8A96` | control borders, disabled buttons |
| `accentA` | `#0B6373` | `#5CC8DA` | speaker A (Magyar) |
| `accentAInk` | `#FFFFFF` | `#06222A` | text on accent A |
| `accentATint` | `#E4F0F2` | `#123038` | A's row tint |
| `accentB` | `#8A4A0F` | `#E8A75C` | speaker B (Deutsch) |
| `accentBInk` | `#FFFFFF` | `#29190A` | text on accent B |
| `accentBTint` | `#F7EDE2` | `#3A2814` | B's row tint |
| `danger` | `#A8261D` | `#FF9A90` | failures, Clear |
| `dangerTint` | `#FBEAE8` | `#3A1D1B` | danger banner |
| `warn` | `#7A5300` | `#F0C86A` | offline banner ink |
| `warnTint` | `#FFF4D6` | `#33280F` | offline banner fill |
| `ok` | `#1B6B3F` | `#6FD394` | on-device / allowed |

**Roles in, paint out.** A component receives a role (`speakerA`, `speakerB`, `danger`, `warn`, `neutral`) and a single
resolver returns (fill, ink, border). No call site ever passes a colour, so a label can never be painted in its own
fill colour.

### 14.2 Radii and strokes

| Element | Radius | Stroke |
|---|---|---|
| Turn card | 22 pt | 1.5 pt inset speaker accent (listening only) |
| Target panel | 14 pt | none (structure carries it) |
| Talk button | 20 pt | 1 pt `--sep`; disabled 1 pt `--borderControl` |
| Stop button | 14 pt | none |
| Replay | 999 (circle) | 1 pt `--borderControl` |
| Banner | 16 pt | 4 pt leading bar |
| Sheet | 26 pt top | 1 pt `--sep` top hairline |
| Alert | 16 pt | none |

### 14.3 Measured contrast (computed from the literals above)

| Pair | Light | Dark | Requirement |
|---|---|---|---|
| inkPrimary on card | 18.85 | 15.40 | 4.5 |
| inkPrimary on app bg | 16.89 | 17.30 | 4.5 |
| inkPrimary on panel | 16.03 | 13.87 | 4.5 |
| inkSecondary on card | 8.23 | 8.55 | 4.5 |
| inkTertiary on card | 5.33 | 5.24 | 4.5 |
| accentA on card | 6.89 | 8.76 | 4.5 |
| accentAInk on accentA | 6.89 | 8.45 | 4.5 |
| accentB on card | 6.85 | 8.26 | 4.5 |
| accentBInk on accentB | 6.85 | 8.17 | 4.5 |
| danger on card | 7.09 | 8.39 | 4.5 |
| danger on dangerTint | 6.09 | 7.49 | 4.5 |
| warn on warnTint | 6.25 | 9.08 | 4.5 |
| ok on card | 6.52 | 9.33 | 4.5 |
| borderControl on app bg | 3.09 | 5.67 | 3.0 |
| borderControl on card | 3.45 | 5.04 | 3.0 |

The table is produced by the same script that renders the token page; a pair below its target fails the build.

### 14.4 Motion

| Transition | Curve | Duration |
|---|---|---|
| Talk press | spring 0.86 damping | 0.18 s |
| Dock mode change | spring 0.86 damping, height + opacity | 0.34 s |
| Card insert | spring 0.86 damping, 8 pt rise + fade | 0.40 s |
| Target reveal | spring 0.90 damping, height + opacity | 0.35 s |
| Play state change | ease-out | 0.16 s |
| Sheet present | spring 0.92 damping | 0.38 s |
| Toast in / out | ease-out / ease-in | 0.20 / 0.16 s |

Nothing loops, pulses or breathes except the caret (1.2 s) and the listening meter — both silenced under Reduce
Motion.

---

## 15. Transitions (state machine contract)

Each line is one edge a prototype must implement. `→` lists the visible effect.

| # | From | Trigger | To | Visible effect |
|---|---|---|---|---|
| T1 | `S1` | tap A / B, permission granted | `S2` | live card inserted at list end; dock → capture card |
| T2 | `S1` | tap A / B, permission undetermined | rationale sheet | scrim + sheet (§7.1) |
| T3 | `S1` | tap A / B, permission denied | `E1` | banner shown, dock stays disabled, no capture |
| T4 | `S2` | first words recognised | `S2` (text) | partial text replaces the "speak now" hint |
| T5 | `S2` | 3 000 ms with no words | `S2-silent` | card body → hint + dots, meter flattens |
| T6 | `S2` | tap Stop | `S3` | source 20 → 17 pt, caret gone, dock → idle, request fired |
| T7 | `S2` | end-of-speech detected | `S3` | same as T6 |
| T8 | `S2` | 60 s elapsed | `S3` | auto-Stop + `Stopped at 1:00` footer |
| T9 | `S2` | background / call / Siri | `F3` | mic closed, card marked incomplete, dock → idle |
| T10 | `S2` | Stop with < 300 ms of audio and no text | `F4` | card removed, no toast |
| T11 | `S3` | translation started | `S4` | chip + skeletons |
| T12 | `S4` | 4 000 ms elapsed | `S4b` | chip + no-ETA sentence |
| T13 | `S4b` | 12 000 ms elapsed | `S4b` (+Cancel) | `Cancel` button appears |
| T14 | `S4`/`S4b` | target text arrives | `S5` | skeletons replaced by target, play enabled |
| T15 | `S4`/`S4b` | request fails | `F1-failed` | glyph + `Translation failed` + service reason + `Retry`, source kept |
| T16 | `S4b` | tap Cancel | `F1-cancelled` | error-free card: `Not translated · Cancelled`, `Retry` only, source kept |
| T17 | `F1` | tap Retry | `S4` | chip + skeletons again, same position |
| T18 | `F1` | — | — | **retired in v1.1.** `Cancel` is a waiting control (D12); `F1-failed` offers `Retry` only, so this edge no longer exists |
| T19 | `S5` | TTS fails / no voice | `F2` | play control slashed, footer "text only" |
| T20 | `F2` | tap Retry audio | `S5` (preparing) | dots for ≤ 2 s, then play or `F2` |
| T21 | `S5` | tap play | playing | control → pause, dock → playback card, talk buttons absent |
| T22 | playing | tap pause / audio ends / Stop | `S5` | control → play, dock → idle |
| T23 | any | reachability lost, no pack | `E2` | warn banner, dock disabled, turns preserved |
| T24 | `E2` | packs installed + offline | `E2b` | banner swaps, `Type instead` appears |
| T25 | `E2b` | tap `Type instead` | typed sheet | sheet over a disabled dock |
| T26 | typed sheet | tap Translate | typed sheet (result) | target panel appears, `Translated on this device` |
| T27 | pair signal unavailable | background check or request | `F5` | danger banner, dock disabled |
| T28 | `F5` | tap Check again, positive | `S1` | banner removed, dock enabled |
| T29 | `F5` | tap Check again, negative | `F5` | no change, no toast |
| T30 | any | Clear confirmed | `S1-idle-empty` | list empty, toast `Conversation cleared` |
| T31 | any in-flight | Clear confirmed | `F4` | pending results discarded silently |
| T32 | `F1`/`F2`/`F3` | tap Clear | `S1-idle-empty` | all cards removed |
| T33 | `S2` | Stop / end-of-speech, **0 words, ≥ 300 ms** | `F7-nothing-heard` | card kept, `Not translated · Nothing heard` + `Retry`, dock → idle |
| T34 | `F7` | tap Retry | `S2` | new turn for the same speaker; the `F7` card stays where it is |
| T35 | any | `mic` / `network` / `pairAvailability` / `packs` changed, or `sceneDidBecomeActive` | same | banner slot recomputed (§8.10) and dock caption rewritten (§6.3.1) in the same frame |
| T36 | `E1b` grant while rank 1–3 is true | `sceneDidBecomeActive` | unchanged banner + toast | no `info` banner is drawn; toast `Microphone turned on — tap a language to speak` still fires |

---

## 16. Fixtures for a mock build

A mock needs **six switches** and **one turn array**. No other data.

### 16.1 Switches

```swift
struct MockState {
    var mic: .granted | .denied | .restricted | .undetermined = .undetermined
    var network: .online | .offline = .online
    var pairAvailability: .available | .unavailable = .available
    var packs: .installed | .notInstalled = .notInstalled      // offlinePairAvailable
    var autoplay: Bool = false
    var reduceMotion: Bool = false
    var slowResponse: Bool = false                             // forces S4b after 4 s
}
```

### 16.2 Sample conversation (both directions, with replayable audio)

| id | speaker | direction | source | target | audio |
|---|---|---|---|---|---|
| `t1` | A | HU→DE | `Jó napot! Hogyan jutok a főpályaudvarra?` | `Guten Tag! Wie komme ich zum Hauptbahnhof?` | ✓ |
| `t2` | B | DE→HU | `Nehmen Sie die Linie 4 bis Keleti, dann fünf Minuten zu Fuß.` | `A 4-es vonallal a Keletiig, onnan öt perc gyalog.` | ✓ |
| `t3` | A | HU→DE | `Köszönöm! Mennyibe kerül a jegy?` | `Danke! Was kostet die Fahrkarte?` | ✓ |
| `t4` | B | DE→HU | `450 Forint am Automaten, mit Karte auch im Bus.` | `450 forint a jegyautomatánál, kártyával a buszon is.` | ✗ (`F2`) |

Each turn carries `id`, `speaker`, `sourceLang` (`hu-HU`/`de-DE`), `targetLang`, `sourceText`, `targetText?`,
`phase`, `startedAt`, `audioState` (`ready` / `preparing` / `unavailable` / `none`).

Replay is required for **every** turn that has audio, in both directions: `t1` and `t3` play German, `t2` plays
Hungarian. `t4` demonstrates `F2` (text present, voice missing).

### 16.3 Fixture matrix (which switches produce which frame)

| Frame | Switch combination |
|---|---|
| Empty conversation | no turns, `mic = .undetermined` |
| Mixed turns | 3–4 turns, `mic = .granted`, online, packs installed |
| Listening (partial) | `mic = .granted`, one turn in `S2` with text |
| Listening (silent) | same, `S2-silent` after 3 s |
| Nothing heard | same, then Stop at ≥ 300 ms with no words → `F7` |
| Translating / slow | one turn in `S3`/`S4`, `slowResponse = true` for `S4b` |
| Cancelled | `slowResponse = true`, `Cancel` tapped at 12 s → `F1-cancelled` |
| Replay states | `audioState` = ready / playing / unavailable |
| Denied | `mic = .denied` |
| Restricted | `mic = .restricted` |
| Offline, no pack | `network = .offline`, `packs = .notInstalled` |
| Offline, typed | `network = .offline`, `packs = .installed` |
| Pair unavailable | `pairAvailability = .unavailable` |
| Pair + offline (precedence) | `pairAvailability = .unavailable`, `network = .offline` → pair banner, caption `Pair unavailable · Offline` |
| Mic denied + offline (precedence) | `mic = .denied`, `network = .offline` → mic banner, caption `Microphone off · Offline` |
| All three (precedence) | `mic = .denied`, `network = .offline`, `pairAvailability = .unavailable` → pair banner, caption `Pair unavailable · Microphone off · Offline` |
| Grant with a blocker true | `mic` denied → granted while `network = .offline` → no info banner, toast only |
| Failed / rejected | turn in `F1-failed` / `F6` |
| Interrupted | turn in `F3` |
| Stale toast | `F4` with a toast queued |

---

## 17. Copy deck

**This section is closed.** Every string the app renders is in it. Nothing may be typed into a view that is not
listed here, and QC's check is mechanical: collect every text node, placeholder and accessibility label from a
surface, subtract the conversation content (§16.2), and diff against this section — the residue must be empty.

**Language rules.**

* Chrome is **English** in v1 (D9). §17.1, §17.2, §17.4 and §17.5 are the shipping English strings.
* §17.6 is the only place Hungarian or German text is rendered, and only on the paired surfaces (D10): empty state,
  rationale, microphone denial/restriction, both offline banners, pair-unavailable, clear confirmation.
* §17.3 is a **reserve**, not a shipping table: it is the Hungarian/German rendering of the card and status strings
  for a future chrome-localisation project. Nothing in it may be rendered in v1.
* Endonyms (`Magyar`, `Deutsch`) and language tags (`MAGYAR`, `DEUTSCH`) are never translated — they are content, not
  chrome. A turn's `lang` attribute is set per line (§12.3), never inherited from the UI.
* `⏎` marks a deliberate line break. `%@` is a substitution. ` · ` is U+00B7 with a normal space either side.
* Typography is exact: shipped copy uses the typographic apostrophe U+2019 (`You’re offline`) and the single-character
  ellipsis U+2026 (`Translating…`). The ASCII forms in this markdown file are renderings of the same characters — the
  wireframes draw the shipping forms, and an implementation must match the wireframes, not this file's ASCII.
* **Annotation is not copy.** A note drawn *inside* a frame to explain a wireframe decision is prefixed
  `Wireframe note:` and is never implemented. There is exactly one such note (the Privacy screen's explanation of the
  generated sentence); everything else inside a phone frame is app copy and must be in this deck.
* **Platform-owned strings are not ours.** The permission alert's title and buttons, the Settings app, and the
  keyboard are drawn for context only. Of the permission flow, the deck owns the rationale sheet, the purpose string
  (`infoPlist.micUsage`) and the app-side states.

### 17.1 Navigation, empty state and dock

| Key | String (EN) |
|---|---|
| `nav.back` | Back |
| `nav.settings` | Settings |
| `nav.clear` | Clear conversation |
| `nav.languages` | Languages, Hungarian and German |
| `pair.chip` | Magyar ⇄ Deutsch |
| `empty.title` | Magyar ⇄ Deutsch |
| `dock.speakerA` | Magyar ⏎ → Deutsch |
| `dock.speakerB` | Deutsch ⏎ → Magyar |
| `dock.stop` | Stop |
| `dock.listening` | Listening |
| `dock.playing` | Playing translation |
| `dock.micOffDuringPlayback` | Microphone off while audio plays |
| `dock.typeInstead` | Type instead |
| `dock.caption.micOff` | Microphone off |
| `dock.caption.micRestricted` | Microphone restricted |
| `dock.caption.offline` | Offline |
| `dock.caption.pair` | Pair unavailable |
| `dock.caption.separator` | · |
| `dock.elapsed` | `m:ss` (tabular digits, no localisation) |
| `dock.caption.combined` | `Microphone off · Offline` / `Pair unavailable · Microphone off` / `Pair unavailable · Offline` / `Pair unavailable · Microphone off · Offline` — the only four combined forms; fragments join in the §6.3.1 order |

### 17.2 Cards and status

| Key | String (EN) | Used in |
|---|---|---|
| `card.translating` | Translating… | `S4` |
| `card.stillTranslating` | Still translating… | `S4b` |
| `card.slowBody` | This is taking longer than usual. The connection may be slow — there is no time estimate. | `S4b` |
| `card.cancel` | Cancel | `S4b` only |
| `card.retry` | Retry | `F1-failed`, `F1-cancelled`, `F3`, `F6`, `F7` |
| `card.retryAudio` | Retry audio | `F2-transient` |
| `card.failed` | Translation failed | `F1-failed`, `F6` (title) |
| `card.asrFailed` | Speech recognition failed | `F1-failed` title when the ASR stage timed out |
| `card.notTranslated` | Not translated | `F1-cancelled`, `F3`, `F7` (line prefix) |
| `card.cancelled` | Cancelled | `F1-cancelled` |
| `card.nothingHeard` | Nothing heard | `F7` |
| `card.audioUnavailable` | Audio unavailable · text only | `F2` |
| `card.noVoice` | No voice for %@ on this iPhone | `F2-no-voice` (`%@` = German / Hungarian) |
| `card.voiceSettings` | Settings › Accessibility › Spoken Content | `F2-no-voice` link row |
| `card.turnEndedLeft` | Turn ended when you left the app | `F3` |
| `card.turnEndedInterruption` | Turn ended by an interruption | `F3` |
| `card.stoppedAtOneMinute` | Stopped at 1:00 | `S3` footer |
| `card.listeningPrompt` | Listening… speak now | `S2-silent` |
| `card.playTarget` | Play German translation / Play Hungarian translation | `S5` |
| `card.typedOnDevice` | Typed · on this device | typed turn footer |
| `card.unavailableSuffix` | unavailable | accessibility label suffix on a disabled play control |
| `a11y.speaker` | Speaker A, Hungarian, translated to German / Speaker B, German, translated to Hungarian | card header as one element |
| `a11y.targetLabel` | German translation / Hungarian translation | target panel label |
| `a11y.playing` | Playing | play control value |
| `a11y.cancelled` | Translation cancelled, Retry available | announcement, once |
| `a11y.nothingHeard` | Turn ended, nothing heard | announcement, once |
| `card.statusLine` | Not translated · %@ | `F1-cancelled`, `F3`, `F7` — the footer line, `%@` = the reason below |
| `error.noConnection` | No connection | `F1-failed` reason line (service) |
| `error.serviceUnavailable` | Service unavailable | `F1-failed` reason line (service) |
| `error.timeout` | Service took too long | `F1-failed` reason line (service) |
| `error.asrTimeout` | Speech recognition took too long | `F1-failed` reason line (ASR timeout) |
| `error.couldNotProcess` | Couldn't process this recording | `F6` reason line |

### 17.3 Reserve — HU / DE for the card and status strings (not rendered in v1)

Kept because a future chrome localisation must not reopen the copy decisions; it may only wire them up.

| Key | HU | DE |
|---|---|---|
| `card.translating` | Fordítás… | Wird übersetzt… |
| `card.stillTranslating` | Még fordít… | Wird noch übersetzt… |
| `card.slowBody` | A szokásosnál tovább tart. A kapcsolat lassú lehet — nincs időbecslés. | Das dauert länger als üblich. Die Verbindung ist vielleicht langsam — es gibt keine Zeitschätzung. |
| `card.cancel` | Mégse | Abbrechen |
| `card.retry` | Újra | Erneut versuchen |
| `card.retryAudio` | Hang újra | Audio erneut |
| `card.failed` | A fordítás nem sikerült | Übersetzung fehlgeschlagen |
| `card.notTranslated` | Nincs lefordítva | Nicht übersetzt |
| `card.cancelled` | Megszakítva | Abgebrochen |
| `card.nothingHeard` | Nem hallottam semmit | Nichts gehört |
| `card.audioUnavailable` | Hang nem elérhető · csak szöveg | Audio nicht verfügbar · nur Text |
| `card.noVoice` | Nincs %@ hang ezen az iPhone-on | Keine %@ Stimme auf diesem iPhone |
| `card.turnEndedLeft` | A kör akkor ért véget, amikor elhagyta az appot | Der Beitrag endete, als Sie die App verließen |
| `card.turnEndedInterruption` | A kört egy megszakítás zárta le | Der Beitrag wurde unterbrochen |
| `card.stoppedAtOneMinute` | 1:00-nál leállítva | Bei 1:00 gestoppt |
| `card.listeningPrompt` | Hallgatom… beszéljen | Ich höre zu… sprechen Sie |
| `card.playTarget` | Német fordítás lejátszása / Magyar fordítás lejátszása | Deutsche Übersetzung abspielen / Ungarische Übersetzung abspielen |
| `card.typedOnDevice` | Gépelve · ezen az eszközön | Getippt · auf diesem Gerät |

### 17.4 Banners, actions and toasts

| Key | String (EN) |
|---|---|
| `banner.micDenied.title` | Microphone access is off |
| `banner.micDenied.body` | Speech translation needs the microphone. Finished turns stay readable. |
| `banner.micRestricted.title` | Microphone access is restricted |
| `banner.micRestricted.body` | A device policy blocks the microphone. Nothing was lost. |
| `banner.micReady.title` | Microphone is ready |
| `banner.offline.title` | You're offline |
| `banner.offline.body` | Speech translation needs an internet connection. Your finished turns stay on screen. |
| `banner.offlineTyped.title` | You're offline — typed translation still works |
| `banner.offlineTyped.body` | Hungarian ↔ German runs on this device. Speech does not: it needs a connection. |
| `banner.pair.title` | Hungarian ↔ German isn't available right now |
| `banner.pair.body` | The translation service can't handle this pair at the moment. Nothing was lost. |
| `action.openSettings` | Open iOS Settings |
| `action.notNow` | Not now |
| `action.continue` | Continue |
| `action.tryAgain` | Try again |
| `action.checkAgain` | Check again |
| `action.settings` | Settings |
| `toast.micOn` | Microphone turned on — tap a language to speak |
| `toast.cleared` | Conversation cleared |
| `toast.stale` | A translation arrived after its turn ended — discarded. |

Every banner title is one line at 320 pt with the longest endonym pair; every body is ≤ 2 lines at 12–12.5 pt
(≤ 3 at AX3+). The four strings that the v1.0 deck was missing — both microphone banners, the offline-typed banner
and the field label — are rows in this and the next table (B4).

### 17.5 Sheets, typed fallback, Settings, Privacy, Clear

| Key | String (EN) |
|---|---|
| `sheet.pair.title` | Nyelvek · Sprachen |
| `sheet.pair.subtitle` | Only Hungarian and German are supported in this version. Tap your language to start speaking. |
| `sheet.pair.footer` | The pair is fixed. Menus are in English; instructions are in both languages. |
| `sheet.pair.done` | Done |
| `sheet.pair.close` | Close |
| `sheet.pair.runningSubtitle` | A turn is running. Finish it before switching. |
| `sheet.pair.speakingNow` | Speaking now · %@ |
| `sheet.pair.waitingFor` | Waiting for %@ |
| `sheet.pair.onDevice` | On device |
| `mic.rationale.title` | Speak to translate |
| `mic.rationale.fine` | You can turn this off any time in iOS Settings. |
| `infoPlist.micUsage` | Híd uses the microphone only while you hold a turn. Your speech is processed to translate it. |
| `typed.title` | Type to translate |
| `typed.subtitle.offline` | On-device Hungarian ↔ German · works offline |
| `typed.subtitle.done` | Translated on this device |
| `typed.fieldPlaceholder` | Text to translate |
| `typed.segmentA` | A · Magyar → Deutsch |
| `typed.segmentB` | B · Deutsch → Magyar |
| `typed.translate` | Translate |
| `typed.error` | Couldn't translate this text |
| `settings.title` | Settings |
| `settings.section.conversation` | Conversation |
| `settings.section.audio` | Audio |
| `settings.section.microphone` | Microphone |
| `settings.section.offline` | Offline |
| `settings.section.privacy` | Privacy |
| `settings.section.about` | About |
| `settings.languages.label` | Languages |
| `settings.languages.subline` | Fixed pair. Menus are in English; instructions appear in Hungarian and German. |
| `settings.autoplay.label` | Play translations automatically |
| `settings.autoplay.subline` | Off by default. When off, tap ▶ on any turn. |
| `settings.mic.label` | Microphone access |
| `settings.mic.subline.allowed` | Only while you hold a turn. |
| `settings.mic.subline.off` | Off — speech is unavailable. |
| `settings.mic.pill.allowed` | Allowed |
| `settings.mic.pill.off` | Off |
| `settings.packs.label` | On-device Hungarian ↔ German |
| `settings.packs.subline` | Typed translation only. Speech always needs a connection. |
| `settings.packs.pill.installed` | Installed |
| `settings.packs.pill.notInstalled` | Not installed |
| `settings.privacy.label` | What happens to your audio and text |
| `settings.clear.label` | Clear conversation |
| `settings.clear.subline` | Removes every turn from this iPhone. |
| `settings.clear.action` | Clear |
| `settings.version.label` | Version |
| `settings.version.value` | Híd 1.0 (1) · iPhone |
| `settings.footer` | For everyday conversation. Not for medical, legal or emergency use. |
| `privacy.title` | Privacy |
| `privacy.mic.title` | Microphone |
| `privacy.mic.body` | Híd asks for the microphone the first time you tap a language, and records only while one turn is running. There is no always-listening mode and no wake word. |
| `privacy.data.title` | Audio and text |
| `privacy.data.body` | While a turn runs, your speech is turned into text on the device. That text is sent to {{provider}} to be translated, and the translated text is sent back to be spoken. |
| `privacy.providerFallback` | the translation service |
| `privacy.data.bodyFallback` | Your speech is processed to translate it. |
| `privacy.storage.title` | Storage |
| `privacy.storage.body` | Turns live in memory while the app is open. Nothing is written to storage, backed up or added to a history. Closing the app or tapping Clear removes them. |
| `privacy.emergency.title` | Not for emergencies |
| `privacy.emergency.body` | Machine translation can be wrong. Do not use Híd for medical, legal or emergency conversations. |
| `alert.clear.title` | Clear this conversation? |
| `alert.clear.cancel` | Cancel |
| `alert.clear.confirm` | Clear |

`privacy.data.body` is never rendered raw: the build substitutes `{{provider}}`, falling back to
`privacy.providerFallback` (§11.2 rule 1), and collapses to `privacy.data.bodyFallback` when the contract cannot
confirm off-device translation. `settings.version.value` is generated from the bundle, not typed.

### 17.6 Paired (bilingual) surfaces — the only HU/DE that ships

Hungarian first, then German, both always present, `lang="hu-HU"` and `lang="de-DE"` on their own elements.

| Surface | Hungarian | German |
|---|---|---|
| Empty state — A row | `Érintse meg a saját nyelvét, beszéljen, majd érintse meg a Stop gombot.` | `Tippen Sie auf Ihre Sprache, sprechen Sie, dann auf Stop.` |
| Empty state caption | `A beszélgetés nem kerül mentésre` | `Das Gespräch wird nicht gespeichert` |
| Rationale body | `A mikrofon csak akkor kapcsol be, amikor megérinti a saját nyelvét. A beszédét a fordítási szolgáltatás dolgozza fel.` | `Das Mikrofon wird nur aktiv, wenn Sie Ihre Sprache antippen. Ihre Sprache wird vom Übersetzungsdienst verarbeitet.` |
| Microphone denied | `A mikrofonhasználat ki van kapcsolva. Kapcsolja be a Beállításokban.` | `Der Mikrofonzugriff ist aus. Aktivieren Sie ihn in den Einstellungen.` |
| Microphone restricted | `A mikrofonhasználat korlátozva van ezen az eszközön.` | `Der Mikrofonzugriff ist auf diesem Gerät eingeschränkt.` |
| Offline, no pack | `Nincs internetkapcsolat. A fordításhoz kapcsolat kell.` | `Keine Internetverbindung. Zum Übersetzen wird eine Verbindung benötigt.` |
| Offline, typed available | `A magyar–német fordítás ezen az eszközön működik. A beszédhez kapcsolat kell.` | `Ungarisch–Deutsch läuft auf diesem Gerät. Sprechen braucht eine Verbindung.` |
| Pair unavailable | `A magyar–német fordítás most nem elérhető. Próbálja újra később.` | `Ungarisch–Deutsch ist gerade nicht verfügbar. Versuchen Sie es später erneut.` |
| Clear confirmation | `Minden beszélgetés törlődik erről a telefonról. Ez nem vonható vissza.` | `Alle Übersetzungen werden von diesem Telefon gelöscht. Das kann nicht rückgängig gemacht werden.` |

The paired block sits between the English title/body and the action row of a banner (§6.6), and under the title of
the rationale sheet. It is never used to duplicate chrome: a banner title is English, its paired block is the
sentence both speakers must be able to read.

### 17.7 Forbidden strings

*Anything that implies detection or universal language support:*

* "We couldn't detect the language" / "Language not recognised" / "Auto-detect"
* "This language isn't supported" (as a statement about the *speaker* rather than the pair)
* "Works offline" without "typed" / "on this device" qualification
* Any ETA: "about 3 seconds", "almost there", "90 %"
* "Your audio never leaves the device" unless the shipping contract proves it
* `Translation failed` for a state the user caused — that is `Not translated · Cancelled` (D12)
* `Retry audio` on a device with no voice for the target language (§8.9)

---

## 18. Dependencies on the architecture lane (`t_360d2bef`)

| Dependency | What the UI needs | If unresolved |
|---|---|---|
| Minimum iOS / SwiftUI baseline | to confirm `ViewThatFits`, `defaultScrollAnchor`, `accessibilityLanguage` availability | this spec assumes iOS 17 |
| Foreground-only, half-duplex capture | already asserted in coordination; UI encodes it (§6.3) | if capture must run in background, §9.1 changes |
| Partial-vs-final ASR contract | the UI must know when text is final | provisional styling is only safe if final text never shrinks |
| MT request shape (text in / text out) | Retry re-sends text, not audio | if retry needs audio, a buffered-audio affordance is required |
| TTS availability per language (voice installed?) | `voiceAvailable(targetLang)`: decides `F2-transient` vs `F2-no-voice` and whether `Retry audio` exists at all (§8.9) | without it, `F2` must always say "no voice" and `Retry audio` must never be shown |
| Pair availability signal | `F5` banner and disabled dock | without it the surface is unreachable and must be removed, not faked |
| Local pack presence + versioning | `offlinePairAvailable`, typed fallback (§8.2) | if packs never ship, typed entry is removed entirely |
| MT placement (on-device vs remote) | decides whether `privacy.dataHandling` may say `the translation service` (§11.2 rule 3) | if unconfirmed, the sentence collapses to the generic fallback |
| Data-handling contract | `privacy.dataHandling`, rationale fine print, system prompt purpose | the fallback sentence ships (§11.2) |
| Latency budget & measurement points | only affects threshold defaults, not layout | UI copy already avoids numbers |

**Nothing in this specification requires a provider choice.** The UI is defined against capability *signals*, not
vendors, so the architecture lane can change engines without a design change — as long as every signal in this table
is exposed to the UI layer.

---

## 19. Acceptance checklist

Design-side, checkable against the wireframes:

- [x] Conversation empty, mixed, dark, playing, listening (partial + silent), translating, slow, done
- [x] Language pair sheet (idle + turn running, `Waiting for A` and `Waiting for B`)
- [x] Settings (seven rows, no language picker), Privacy, Clear confirmation, empty-after-clear
- [x] First-use rationale, system prompt handoff, denied, restricted, return-from-Settings
- [x] Offline with and without local packs, typed entry and result, capability transitions (§8.4)
- [x] Network failure before and during a turn, retry; `Cancel` only on `S4b`
- [x] `F1-cancelled` after a user Cancel, with `Not translated · Cancelled` and no failure language (B1)
- [x] `F7-nothing-heard` after a Stop with no words, and no card after a background/call with no words (B6)
- [x] Banner precedence: pair > mic > network, single slot, plus the three-blocker case (B2, §8.10)
- [x] Disabled dock caption in all three states and in combination (B5, §6.3.1)
- [x] Copy deck closed: every rendered string appears in §17, and §17.6 is the only HU/DE that ships (B3, B4)
- [x] Pair unavailable and utterance rejection as distinct states, with no detection language
- [x] Translated-audio-unavailable vs translation-unavailable, side by side, including the no-voice variant (N2)
- [x] Background, interruption, foreground return, stale-result handling
- [x] Bilingual sample turns in both directions with replay for each translation (§16.2)
- [x] VoiceOver order and announcement policy without reading partials; cancel and nothing-heard announced once
- [x] Pronunciation language per line; Dynamic Type at base, AX3 and AX5; 320 pt layout
- [x] Contrast measured per pair in both schemes; Reduce Motion and Increase Contrast behaviours
- [x] Every target ≥ 44 pt, with the slop table for sub-44 pt visuals (N3, §12.7)
- [x] Tokens, radii, spacing, motion, thresholds as numbers, with the timer tolerance (§4.9)
- [x] Transition table (T1–T36, T18 retired) and fixture switches for a mock build

Out of scope and not designed: speech capture implementation, ASR/MT/TTS selection, persistence, accounts,
chrome localisation beyond English (D9, §10.1 — Hungarian and German are rendered only on paired surfaces), iPad,
landscape, release and store work.
