# Híd — Hungarian ↔ German face-to-face translation

**Interaction & UI specification · v1.0 · iPhone · design-only lane**

Companion to `translation-ux-wireframes.pdf` (25 pages, frames 01–24). Every state named here is drawn there;
every number here is the number those frames render.

| | |
|---|---|
| Product | One iPhone shared by a Hungarian speaker (**A**) and a German speaker (**B**), one explicit turn at a time |
| Platform | iOS 17+, iPhone only, portrait only |
| Out of scope | ASR/MT/TTS engines and providers (architecture lane `t_360d2bef`), persistence, accounts, release work |
| Deliverables | `translation-ux-wireframes.pdf`, `translation-ux-spec.md` (this file) |
| Status | Implementable as-is; the open dependencies are listed in §18 |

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
| **D9** | Changing the app's UI language never changes the spoken or answered language. | UI language is a Settings row; its caption says so; the pair rows are endonyms and never translate. |
| **D10** | App chrome is one language; **action-required states are bilingual** (HU + DE). | Rationale, denial, offline, pair-unavailable and clear-confirmation copy is printed in both languages (§17). |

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
                                                     F2 audio unavailable        (Cancel)      (Retry/Cancel)
S2 ──background/call──▶ F3 incomplete        S2 ──no speech <300 ms──▶ F4 discarded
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
  that speaker as `Waiting for A` (§5.4).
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
* `Cancel` ends the wait, keeps the source, and leaves the turn in `F1` with `Retry` still offered. Nothing is deleted.
* A response that arrives after `Cancel` is **discarded** (§9.4).

### 4.5 Terminal and failure states

| State | Trigger | Card shows | Actions |
|---|---|---|---|
| `S5-done` | target text arrives | timestamp; source 17 pt; target panel 20 pt; play control enabled when audio ready | play / pause |
| `F1-failed` | MT request fails (network, service, timeout) | warning glyph + `Translation failed` + reason line; source kept, target absent | `Retry`, `Cancel` |
| `F2-audio-unavailable` | target text is final, TTS fails or has no voice | full target text; slashed-speaker control; footer `Audio unavailable · text only` | `Retry audio` (only when retryable), play disabled |
| `F3-incomplete` | backgrounded/call/Siri mid-turn, or app ended the turn | source (if any) + footer `Not translated · <reason>` | `Retry` (starts a new turn) |
| `F4-discarded` | no speech < 300 ms, or a result arrives for a dead turn | **no card**; optional toast (§9.4) | — |
| `F5-pair-unavailable` | service/pack signal says the pair is unavailable | banner above the list; dock disabled until re-check | `Check again`, `Settings`, typed entry if a pack exists |
| `F6-utterance-rejected` | service accepts the pair but rejects this utterance | warning glyph + `Couldn't process this recording`; source kept | `Retry`, `Type instead` (if a pack exists) |

Reason strings (the only three allowed): `No connection`, `Service unavailable`, `Service took too long`.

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
| `F2-audio` | `Audio unavailable · text only` | idle |
| `F3-incomplete` | `Not translated · Turn ended when you left the app` | idle |
| `F5-pair-unavailable` | banner title (see §17) | disabled |
| `F6-rejected` | `Translation failed` · `Couldn't process this recording` | idle |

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

> **Superseded rendering (owner decision, 2026-11-26).** The screen ships as a chat
> window: see `docs/DESIGN-CHAT-WINDOW.md` for the shipped tokens, geometry and states.
> The behaviour and copy rules below still apply.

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
* Subtitle (UI language): `Only Hungarian and German are supported in this version. Tap your language to start speaking.`
* Two rows (62 pt min height, hairline between, 26 pt disc, 17 pt name, 12.5 pt direction subline, `On device` badge
  when a local pack for that direction exists, chevron-right):
  * `A` · **Magyar** · `→ Deutsch`
  * `B` · **Deutsch** · `→ Magyar`
* Footer note 11.5 pt tertiary: `The pair is fixed. Changing the app's language never changes what you speak or what
  the phone answers.`
* Primary action `Done` (ghost, full width).

While a turn is running: the active row becomes tinted (`--a1tint`), its subline reads `Speaking now · 0:07`, its
chevron is replaced by an inline `Stop`; the other row is disabled with the subline `Waiting for A`. Title subtitle
becomes `A turn is running. Finish it before switching.` and the only button is `Close`.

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

> **Superseded rendering (owner decision, 2026-11-26).** The screen ships as a chat
> window: see `docs/DESIGN-CHAT-WINDOW.md` for the shipped tokens, geometry and states.
> The behaviour and copy rules below still apply.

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

> **Superseded rendering (owner decision, 2026-11-26).** The screen ships as a chat
> window: see `docs/DESIGN-CHAT-WINDOW.md` for the shipped tokens, geometry and states.
> The behaviour and copy rules below still apply.

* Container: `--bgApp`, 16 pt side padding, 8 pt top padding, 34 pt home-indicator area.
* Two buttons 173 × 64 pt, 10 pt gap, radius 20, fill `--bgCard`, 1 pt inset `--sep` border.
* Button content: 26 pt disc (A teal / B amber) + 9 pt gap + column of `Magyar` (16.5 pt / 650) and `→ Deutsch`
  (12.5 pt, `--inkSecondary`).
* Disabled: fill transparent, border `--borderControl` (3.45 : 1), labels `--inkSecondary`, disc becomes outline
  with the letter in `--inkSecondary`. **Never a faded fill** — a 45 % opacity fill measured 1.75 : 1 for its own
  label and is not an acceptable disabled treatment.

### 6.3 Dock modes

| Mode | Contents | Talk buttons | Mic |
|---|---|---|---|
| `idle` | two talk buttons (+ optional `Type instead` row, 44 pt, when typed entry is available) | enabled | closed |
| `capturing` | capture card: head row (disc · name · `Listening` · `m:ss`) + row (level meter · **Stop**) | absent | **open** |
| `playing` | playback card: play glyph · language · `Playing translation` · `m:ss` · mic-off note · `Stop` | absent | closed |
| `disabled` | idle layout with both buttons disabled + a caption line naming the reason | disabled | closed |

Capture card: `--bgCard`, radius 22, 1.5 pt inset border in the speaker accent, padding 10 / 12 / 12 / 14.
Stop button: 104 × 48 pt, radius 14, fill `--a1`/`--a2`, ink `--a1ink`/`--a2ink`, 16 pt / 650, square-stop glyph.

Playback card: radius 22, 1.5 pt `--sep` border, 26 pt play disc in the *target* speaker's accent, and the note
`Microphone off while audio plays` with a mic-off glyph. `Stop` is a ghost button 96 × 44 pt.

Transitions between modes are a height + opacity spring (response 0.34 s, damping 0.86). Under Reduce Motion: 120 ms
cross-fade, no height animation.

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
12–12.5 pt body, optional paired HU/DE block, optional action row (buttons 34 pt tall, 42 pt spacing).

Variants: `warn` (`--warn` on `--warnTint`), `danger` (`--danger` on `--dangerTint`), `info` (`--inkPrimary` on
`--bgCard` with a `--sep` ring). Banners push the list down and scroll nothing; they are not modal and never cover
the turns they explain.

### 6.7 Sheets, alerts and toasts

* **Bottom sheet**: radius 26 top, grabber 36 × 5 pt at 35 % tertiary, 16 pt side padding, 26 pt bottom padding,
  scrim 42 % black. Dismiss by grabber drag, scrim tap, or the sheet's own close action.
* **Confirm alert** (system style): 272 pt wide, radius 16, title 16.5/650 centred, body 12.5/17 centred,
  two 43 pt actions split by a hairline. Destructive action in `--danger` on the right.
* **Toast**: inverted capsule (fill `--inkPrimary`, ink `--bgApp`), 12 pt / 500, 14 pt glyph, max 330 pt wide,
  112 pt above the bottom edge, 4 s dwell, never blocks taps, announced once.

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

* Danger banner above the list, paired HU/DE body, actions `Open iOS Settings` (primary) and `Not now` (ghost).
* Dock: both talk buttons disabled with the same caption logic as §6.2 (no separate caption line; the banner is the
  explanation).
* Turns remain readable and replayable. Nothing is hidden.
* `restricted` (Screen Time / MDM) variant: banner body says the microphone is restricted on this device and the
  Settings button is **omitted** (§17 has the exact string).

### 7.4 Return from Settings (`E1b-mic-granted`)

On `sceneDidBecomeActive`, re-read `AVAudioSession.sharedInstance().recordPermission`:

| Result | UI |
|---|---|
| granted | banner replaced by a 4 s `info` confirmation (`Microphone is ready`), dock re-enabled, toast `Microphone turned on — tap a language to speak`, VoiceOver announcement |
| still denied | banner unchanged, no new copy, no nag, no second rationale |
| restricted | restricted banner unchanged |

The app never assumes a grant and never re-asks iOS internally (iOS will not show the prompt twice).

---

## 8. Connectivity and capability

### 8.1 Offline before a turn (`E2-offline`)

Trigger: reachability says offline **or** the last request failed with a connection error, and no local pack exists.

* `warn` banner: `You're offline` / `Speech translation needs an internet connection. Your finished turns stay on
  screen.` + paired HU/DE body + `Try again`.
* Both talk buttons disabled. Prior turns preserved and replayable (if their audio is cached; otherwise the play
  control shows `F2` for that turn — it is not hidden).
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
| `true` | offline | `warn` banner `You're offline — typed translation still works` / `Hungarian ↔ German runs on this device. Speech does not: it needs a connection.` + `Type instead` primary. Dock disabled **plus** a 44 pt `Type instead` row under it. |
| `true` | online | Typed entry is reachable only from Settings › Offline (`Type to translate` row). It is not part of the primary flow. |
| `false` | online | No typed entry anywhere. |

Speech capture is **never** offered offline, in any state. The talk buttons are disabled before the typed path is
mentioned, so the visual order always reads "speech needs a connection" first.

### 8.3 Typed fallback flow (`E2c-typed-entry`, `E2d-typed-result`)

Bottom sheet: `Type to translate`.

* Subtitle: `On-device Hungarian ↔ German · works offline` (→ `Translated on this device` once a result exists).
* Segmented direction control (A · Magyar → Deutsch | B · Deutsch → Magyar), 36 pt segments, 3 pt inset tray.
* Multiline field, `--bgPanel`, radius 14, min height 86 pt, 16 pt / 22 pt, caret in the speaker accent.
* `Translate` (50 pt primary), disabled when the field is empty or unchanged: neutral fill, `--inkSecondary` label,
  no error copy.
* Result: the **same target panel component** as a spoken turn (label + play control + 20 pt target text).
* The typed turn is inserted into the conversation list as a normal turn card (letter, strip, labels, timestamp) so
  a mixed conversation stays one list.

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
  with `Retry` (34 pt primary, `--inkPrimary` fill) and `Cancel` (34 pt ghost).
* Reason strings: `No connection` (URLError class), `Service unavailable` (5xx / provider error),
  `Service took too long` (timeout).
* The card keeps its timestamp and position. It does not move to the bottom.

### 8.6 Retry and Cancel

| Action | Effect |
|---|---|
| `Retry` | re-sends the **final text** (audio is not re-recorded); card returns to `S4`, same position, same timestamp |
| `Cancel` (on a failure) | ends the attempt; the card becomes `F1` with `Retry` still available; source text stays |
| `Cancel` (on `S4b`) | same as above; the in-flight response is discarded (§9.4) |
| Retry while offline | immediate `F1` with `No connection`; no spinner-then-error theatre |

Retry is idempotent: the same text produces at most one visible target. A duplicate response for the same turn id is
dropped.

### 8.7 Pair unavailable (`F5-pair-unavailable`)

A **pair-level** signal — from the service or from pack status, never inferred from a failed recognition.

* Danger banner above the list: `Hungarian ↔ German isn't available right now` / `The translation service can't
  handle this pair at the moment. Nothing was lost.` + paired HU/DE body + `Check again` (primary) + `Settings`
  (ghost).
* Both talk buttons disabled until `Check again` returns positive. Typed entry is offered here **only** when
  `offlinePairAvailable` is true (it does not depend on the service).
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
| Footer | reason line + Retry/Cancel | `Audio unavailable · text only` + `Retry audio` |
| Play control | absent | present but disabled (slashed speaker) |
| Recovery | re-run translation | re-run TTS only; if no voice exists, `No voice for German on this iPhone` + link to Settings › Accessibility › Spoken Content |

Colour never carries the distinction: icon shape and wording differ before hue does. Both states keep identical card
geometry, and exactly one of them contains the target text.

---

## 9. Lifecycle, interruption and stale results

### 9.1 Background

Leaving the app mid-turn ends the turn immediately: the mic closes, no translation is requested, and the turn is
marked `F3-incomplete` with whatever text was captured (or removed entirely if nothing was captured — `F4`, no toast).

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
| Result arrives for a cancelled turn | discarded, never rendered; one toast `A translation arrived after its turn ended — discarded.` (4 s) if the user saw a spinner |
| Result arrives after Clear | discarded with **no toast** — resurfacing content would defeat the destructive action |
| Result arrives for a turn whose text was already replaced | discarded, no toast |
| Two results for the same turn id | first wins, second dropped |
| Audio finishes after the turn was cleared | playback stops immediately, no state change |

The toast exists only to prevent "I saw a spinner and then nothing", never to resurface content.

---
## 10. Settings (`SET-1`)

> **Superseded rendering (owner decision, 2026-11-26).** The screen ships as a chat
> window: see `docs/DESIGN-CHAT-WINDOW.md` for the shipped tokens, geometry and states.
> The behaviour and copy rules below still apply.

Pushed screen. Inset grouped list: section label (10.5 pt / 700 uppercase, `--inkTertiary`, 11 pt top padding),
then a `--bgCard` group with radius 16 and 14 pt horizontal padding. Rows are 52 pt minimum, 15.5 pt label,
11.5 pt secondary subline, trailing control.

| Section | Row | Trailing | Subline |
|---|---|---|---|
| Conversation | Languages | pill `Magyar ⇄ Deutsch` (neutral) | `Fixed pair in this version — no other languages.` |
| | App language | `English ›` | `Changes menus only. Never what you speak or hear.` |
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
* **UI language** choice (Magyar / Deutsch / English) affects chrome only. Default: system language if it is HU or
  DE, otherwise English. Changing it must not alter any turn's text, label or pronunciation.
* **No hidden preferences.** No voice picker, no speed, no theme, no analytics opt-in in v1.
* Rows are static except: App language (picker sheet), the autoplay switch, Privacy (push), Clear (confirm alert),
  Microphone (opens iOS Settings when the status is Off).

---

## 11. Privacy and data use

### 11.1 Privacy screen (`PRIV-1`)

Pushed from Settings. Four short blocks, no policy prose, no links out:

| Block | Copy (UI language, English shown) |
|---|---|
| Microphone | `Híd asks for the microphone the first time you tap a language, and records only while one turn is running. There is no always-listening mode and no wake word.` |
| Audio and text | `While a turn runs, your speech is turned into text on the device. That text is sent to {{provider}} to be translated, and the translated text is sent back to be spoken.` |
| Storage | `Turns live in memory while the app is open. Nothing is written to storage, backed up or added to a history. Closing the app or tapping Clear removes them.` |
| Not for emergencies | `Machine translation can be wrong. Do not use Híd for medical, legal or emergency conversations.` |

### 11.2 The data-handling sentence is generated, not typed

`privacy.dataHandling` is assembled at build time from the confirmed processing contract. Two hard rules:

1. **If a provider is not confirmed**, the string collapses to: `Your speech is processed to translate it.` — shorter,
   never vaguer-but-stronger.
2. **No claim the contract cannot prove.** If the contract does not state on-device handling, retention or
   transport, the UI does not mention them. Wording such as "audio never leaves your device" is forbidden unless it
   is literally true for the shipping configuration.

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
| Stale drop | the toast text only | explains a spinner that vanished |

Use `UIAccessibility.post(notification: .announcement, argument:)`; never `.layoutChanged` for text that the user did
not cause. Never announce on every `body` evaluation — announcements are emitted from state transitions only.

### 12.3 Pronunciation language

Every localized text view carries an explicit `accessibilityLanguage` (source line = the speaker's language, target
line = the other). Never inherit the UI language for conversation content, and never mix languages inside one
`Text` element.

### 12.4 Dynamic Type

| Role | Base | AX5 | Weight |
|---|---|---|---|
| Target text | 20 / 26 | 30 / 38 | 600 |
| Source text | 17 / 22.5 | 24 / 32 | 400 |
| Partial source | 20 / 26 | 28 / 36 | 400 |
| Dock label | 16.5 | 22 | 650 |
| Dock subline | 12.5 | 16 | 400 |
| Body / caption | 12.5 / 17 | 19 / 25 | 400 |
| Language tag | 10.5 | 13 | 700 · +0.55 |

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

### 12.7 Hit areas and reach

* Every control ≥ 44 × 44 pt: talk buttons 173 × 64, Stop 104 × 48, replay 38 + 3 pt slop = 44, trash/gear 44,
  sheet rows 62, settings rows 52, banner actions 34 + 10 pt slop.
* No primary action above y = 700 pt on a 390 × 844 screen; both talk buttons live in the bottom 90 pt.
* Gestures are never the only path: every action has a visible control (no swipe-to-clear, no long-press-to-replay).
* Smart Invert and greyscale keep every distinction (§12.4 of the tokens: colour is redundant).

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
| 375 pt (mini) | dock buttons 167 pt; labels unchanged; `→ Deutsch` subline kept |
| 320 pt (SE class) | dock buttons 139 pt; subline dropped via `ViewThatFits`; target 18 pt / 24 pt |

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
| T15 | `S4`/`S4b` | request fails | `F1` | error block with Retry/Cancel, source kept |
| T16 | `S4b` | tap Cancel | `F1` | error row replaced by "cancelled" state, Retry available |
| T17 | `F1` | tap Retry | `S4` | chip + skeletons again, same position |
| T18 | `F1` | tap Cancel | `F1` (settled) | Retry remains, no pending request |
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
| Translating / slow | one turn in `S3`/`S4`, `slowResponse = true` for `S4b` |
| Replay states | `audioState` = ready / playing / unavailable |
| Denied | `mic = .denied` |
| Offline, no pack | `network = .offline`, `packs = .notInstalled` |
| Offline, typed | `network = .offline`, `packs = .installed` |
| Pair unavailable | `pairAvailability = .unavailable` |
| Failed / rejected | turn in `F1` / `F6` |
| Interrupted | turn in `F3` |
| Stale toast | `F4` with a toast queued |

---

## 17. Copy deck

Chrome is single-language (UI language). Paired surfaces print Hungarian then German. `⏎` marks a line break.

### 17.1 Dock, cards and status (UI language)

| Key | EN | HU | DE |
|---|---|---|---|
| `dock.speakerA` | Magyar / → Deutsch | Magyar / → Deutsch | Magyar / → Deutsch |
| `dock.speakerB` | Deutsch / → Magyar | Deutsch / → Magyar | Deutsch / → Magyar |
| `dock.stop` | Stop | Stop | Stop |
| `dock.listening` | Listening | Hallgatom | Ich höre zu |
| `dock.playing` | Playing translation | Fordítás lejátszása | Übersetzung wird abgespielt |
| `dock.micOffDuringPlayback` | Microphone off while audio plays | A mikrofon lejátszás közben ki van kapcsolva | Mikrofon während der Wiedergabe aus |
| `dock.typeInstead` | Type instead | Inkább gépelés | Stattdessen tippen |
| `card.translating` | Translating… | Fordítás… | Wird übersetzt… |
| `card.stillTranslating` | Still translating… | Még fordít… | Wird noch übersetzt… |
| `card.slowBody` | This is taking longer than usual. The connection may be slow — there is no time estimate. | A szokásosnál tovább tart. A kapcsolat lassú lehet — nincs időbecslés. | Das dauert länger als üblich. Die Verbindung ist vielleicht langsam — es gibt keine Zeitschätzung. |
| `card.cancel` | Cancel | Mégse | Abbrechen |
| `card.retry` | Retry | Újra | Erneut versuchen |
| `card.retryAudio` | Retry audio | Hang újra | Audio erneut |
| `card.audioUnavailable` | Audio unavailable · text only | Hang nem elérhető · csak szöveg | Audio nicht verfügbar · nur Text |
| `card.noVoice` | No voice for German on this iPhone | Nincs német hang ezen az iPhone-on | Keine deutsche Stimme auf diesem iPhone |
| `card.failed` | Translation failed | A fordítás nem sikerült | Übersetzung fehlgeschlagen |
| `card.notTranslated` | Not translated | Nincs lefordítva | Nicht übersetzt |
| `card.turnEndedLeft` | Turn ended when you left the app | A kör akkor ért véget, amikor elhagyta az appot | Der Beitrag endete, als Sie die App verließen |
| `card.turnEndedInterruption` | Turn ended by an interruption | A kört egy megszakítás zárta le | Der Beitrag wurde unterbrochen |
| `card.stoppedAtOneMinute` | Stopped at 1:00 | 1:00-nál leállítva | Bei 1:00 gestoppt |
| `card.listeningPrompt` | Listening… speak now | Hallgatom… beszéljen | Ich höre zu… sprechen Sie |
| `card.playTarget` | Play German translation / Play Hungarian translation | Német fordítás lejátszása / Magyar fordítás lejátszása | Deutsche Übersetzung abspielen / Ungarische Übersetzung abspielen |

### 17.2 Reasons (the only three)

| Key | EN | HU | DE |
|---|---|---|---|
| `error.noConnection` | No connection | Nincs kapcsolat | Keine Verbindung |
| `error.serviceUnavailable` | Service unavailable | A szolgáltatás nem elérhető | Dienst nicht verfügbar |
| `error.timeout` | Service took too long | A szolgáltatás túl sokáig tartott | Dienst hat zu lange gebraucht |
| `error.couldNotProcess` | Couldn't process this recording | Ezt a felvételt nem sikerült feldolgozni | Diese Aufnahme konnte nicht verarbeitet werden |

### 17.3 Paired (bilingual) surfaces

| Surface | Hungarian | German |
|---|---|---|
| Empty state | `Érintse meg a saját nyelvét, beszéljen, majd érintse meg a Stop gombot.` | `Tippen Sie auf Ihre Sprache, sprechen Sie, dann auf Stop.` |
| Empty caption | `A beszélgetés nem kerül mentésre` | `Das Gespräch wird nicht gespeichert` |
| Rationale body | `A mikrofon csak akkor kapcsol be, amikor megérinti a saját nyelvét. A beszédét a fordítási szolgáltatás dolgozza fel.` | `Das Mikrofon wird nur aktiv, wenn Sie Ihre Sprache antippen. Ihre Sprache wird vom Übersetzungsdienst verarbeitet.` |
| Mic denied | `A mikrofonhasználat ki van kapcsolva. Kapcsolja be a Beállításokban.` | `Der Mikrofonzugriff ist aus. Aktivieren Sie ihn in den Einstellungen.` |
| Mic restricted | `A mikrofonhasználat korlátozva van ezen az eszközön.` | `Der Mikrofonzugriff ist auf diesem Gerät eingeschränkt.` |
| Offline | `Nincs internetkapcsolat. A fordításhoz kapcsolat kell.` | `Keine Internetverbindung. Zum Übersetzen wird eine Verbindung benötigt.` |
| Pair unavailable | `A magyar–német fordítás most nem elérhető. Próbálja újra később.` | `Ungarisch–Deutsch ist gerade nicht verfügbar. Versuchen Sie es später erneut.` |
| Clear confirmation | `Minden beszélgetés törlődik erről a telefonról. Ez nem vonható vissza.` | `Alle Übersetzungen werden von diesem Telefon gelöscht. Das kann nicht rückgängig gemacht werden.` |

### 17.4 Forbidden strings

*Anything that implies detection or universal language support:*

* "We couldn't detect the language" / "Language not recognised" / "Auto-detect"
* "This language isn't supported" (as a statement about the *speaker* rather than the pair)
* "Works offline" without "typed" / "on this device" qualification
* Any ETA: "about 3 seconds", "almost there", "90 %"
* "Your audio never leaves the device" unless the shipping contract proves it

---

## 18. Dependencies on the architecture lane (`t_360d2bef`)

| Dependency | What the UI needs | If unresolved |
|---|---|---|
| Minimum iOS / SwiftUI baseline | to confirm `ViewThatFits`, `defaultScrollAnchor`, `accessibilityLanguage` availability | this spec assumes iOS 17 |
| Foreground-only, half-duplex capture | already asserted in coordination; UI encodes it (§6.3) | if capture must run in background, §9.1 changes |
| Partial-vs-final ASR contract | the UI must know when text is final | provisional styling is only safe if final text never shrinks |
| MT request shape (text in / text out) | Retry re-sends text, not audio | if retry needs audio, a buffered-audio affordance is required |
| TTS availability per language (voice installed?) | `F2` copy and the `Retry audio` affordance | without it, `F2` must always say "no voice" |
| Pair availability signal | `F5` banner and disabled dock | without it the surface is unreachable and must be removed, not faked |
| Local pack presence + versioning | `offlinePairAvailable`, typed fallback (§8.2) | if packs never ship, typed entry is removed entirely |
| Data-handling contract | `privacy.dataHandling`, rationale fine print, system prompt purpose | the fallback sentence ships (§11.2) |
| Latency budget & measurement points | only affects threshold defaults, not layout | UI copy already avoids numbers |

**Nothing in this specification requires a provider choice.** The UI is defined against capability *signals*, not
vendors, so the architecture lane can change engines without a design change — as long as every signal in this table
is exposed to the UI layer.

---

## 19. Acceptance checklist

Design-side, checkable against the wireframes:

- [x] Conversation empty, mixed, dark, playing, listening (partial + silent), translating, slow, done
- [x] Language pair sheet (idle + turn running)
- [x] Settings, Privacy, Clear confirmation, empty-after-clear
- [x] First-use rationale, system prompt handoff, denied, restricted, return-from-Settings
- [x] Offline with and without local packs, typed entry and result, capability transitions (§8.4)
- [x] Network failure before and during a turn, retry, cancel
- [x] Pair unavailable and utterance rejection as distinct states, with no detection language
- [x] Translated-audio-unavailable vs translation-unavailable, side by side
- [x] Background, interruption, foreground return, stale-result handling
- [x] Bilingual sample turns in both directions with replay for each translation (§16.2)
- [x] VoiceOver order and announcement policy without reading partials
- [x] Pronunciation language per line; Dynamic Type to AX5; 320 pt layout
- [x] Contrast measured per pair in both schemes; Reduce Motion and Increase Contrast behaviours
- [x] Every target ≥ 44 pt; primary controls inside the one-handed arc
- [x] Tokens, radii, spacing, motion, thresholds as numbers
- [x] Transition table (T1–T32) and fixture switches for a mock build

Out of scope and not designed: speech capture implementation, ASR/MT/TTS selection, persistence, accounts,
localisation beyond HU/DE/EN chrome, iPad, landscape, release and store work.
