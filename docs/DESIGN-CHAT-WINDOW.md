# Híd — chat window and settings

**Decision (owner, 2026-11-26):** the conversation screen is a chat window in the Messages
reading — bubbles aligned by speaker, one bubble per turn, translation first — and Settings
is a menu of one-line rows. The three-way structure study is kept in
`docs/design/chat-window/mock.html` (`frames/chat-stacked.png` is the picked shape,
`frames/alt-*.png` are the rejected ones, drawn only to make the choice).

## What the screen is now

The thread is white (`#FFFFFF`; `#000000` in dark). It is no longer a list of cards on a
grouped-grey page: the bubble *is* the surface, so the page background token moved from
`--bgApp` to `--bgThread` and the bubble carries the paint.

| Token | Light | Dark | Note |
|---|---|---|---|
| `--bgThread` | `#FFFFFF` | `#000000` | replaces `--bgApp` on this screen |
| `--bubbleIn` (A) | `#E9E9EB` | `#26262B` | left side |
| `--bubbleInInk` | `#111114` | `#F3F2F7` | 15.55 : 1 / 13.52 : 1 |
| `--bubbleOut` (B) | `#0B6FD4` | `#0B6FD4` | right side |
| `--bubbleOutInk` | `#FFFFFF` | `#FFFFFF` | **4.95 : 1** |
| `--bubbleInOriginal` | `#4C4C4F` | `#C9C8D2` | 7.4 : 1 on the grey bubble |
| `--bubbleHairline` | `#D3D3D7` | `#3C3C42` | 1 pt, full text measure |
| `--bubbleControl` | `#D5D5D7` | `#424247` | replay disc on grey; `#4E96DF` on blue |
| `--bubbleGhostFill` | `#EAF2FC` | `#0E2033` | listening placeholder |
| `--bubbleGhostBorder` | `#7FB2E5` | `#2E6FA8` | 1.5 pt dashed |

**Why the blue is not iMessage's.** Apple ships `#0B84FF` for the sent bubble; white on it
measures **3.65 : 1**, under the §12.5 floor for body text. `#0B6FD4` is two steps deeper
and measures **4.95 : 1**. Same hue to the eye, legal at 17 pt. The grey bubble's
original-utterance line is a solid `#4C4C4F`, not an opacity: a tint that measures 4.3 : 1
in isolation is still a tint that fails at the bubble's antialiased edge.

## Geometry (390 pt reference)

| Property | Value |
|---|---|
| Thread side margin | 16 pt |
| Bubble max width | 300 pt (268 pt measure after 14 pt insets) |
| Bubble radius | 20 pt; the tail corner is squared to **6 pt** |
| Tail | 8 pt out × 16 pt tall, drawn on the bottom-outer corner of the last bubble of a run |
| Bubble padding | 14 horizontal · 10 top · 11 bottom |
| Translation line | 18 pt / 600, tracking −0.32 (22 pt at AX sizes) |
| Hairline | 1 pt, 7 pt above and below, full text width |
| Original line | 14 pt / 400, tracking −0.1 (17 pt at AX sizes) |
| Replay disc | 30 pt visual, 44 pt target, 5 pt from the trailing edge, bottom-flush |
| Gap inside a run | 2 pt (only when the same speaker speaks twice) |
| Gap between speakers | 10 pt |
| Time separator | 11 pt / 500 tertiary, centred; first turn and every gap > 5 min |
| Direction tag | 10 pt / 700, +0.55 tracking, tertiary, 12 pt inset |

The tag reads the **direction**, not the speaker (`MAGYAR → DEUTSCH`): the bubble leads with
the translation, so a tag naming only the source language contradicts its own content.

## States (all in the picked shape)

| Turn phase | Bubble | Footer line |
|---|---|---|
| `listening`, words arriving | solid bubble, source text 17 pt + caret | — |
| `listening`, nothing yet | dashed ghost bubble, `listeningHint()` / `cardListeningPrompt` | — |
| `translating` / `slowTranslating` | source 17 pt, hairline, three-dot indicator in the translation slot | `cardTranslating` / `cardStillTranslating` + `Cancel` when revealed |
| `done` | translation + hairline + original + replay | — |
| `audioUnavailable` | same bubble, replay shows a slashed speaker and is disabled | `cardAudioUnavailable` / no-voice hint |
| `failed` / `rejected` | muted bubble holding the utterance, red bang on the outer top corner | `failure.title · reason` + `Retry` |
| `incomplete` / stopped at 1:00 | same bubble | `turn.footer` / `cardStoppedAtOneMinute` |

`Cancel` and `Retry` keep a 44 pt target inside an 11 pt line; the disc keeps 44 pt around a
30 pt visual. Nothing is faded to signal disabled — the slashed-speaker glyph plus the footer
carry it (a 45 % fill measured 1.75 : 1 in the old dock).

## Settings

One-line rows, one trailing value column at a 16 pt inset, hairline separators inset to the
label, 52 pt rows, 16 pt card radius, group label 11 pt / 700 / +0.55 above each card, the
version and the safety sentence centred in the footer. Groups: `CONVERSATION`,
`AUDIO & MICROPHONE`, `PRIVACY`, `CLOUD`.

**The broker form is no longer inline.** Address, token, Save and Remove moved to a pushed
`Broker` screen with the same behaviour: the token draft is cleared the moment it is saved,
never re-populated from the Keychain, and the origin (not a secret) stays in the field for
editing. This is the change that removes the ragged right edge — two text fields and two
button pairs inside a settings list cannot line up with anything.

`App language` opens a confirmation dialog instead of an inline `Picker` (a hidden-label
picker cannot hold the value column). `Microphone access` opens iOS Settings when the
permission is not granted. `Clear conversation` keeps the §11.4 alert.

## Copy

No string was invented. Every line on the conversation screen comes from the copy deck
(`card.*`, `error.*`, `dock.*`) or from `Direction` (`headerLine`, `accessibilitySentence`).
Chrome literals that already existed in the app stay literal: `Settings`, `Clear`,
`Clear conversation`, `Languages`, `App language`, `Broker`, `Today <time>`.

## Scope

Nothing else on the screen moved: nav bar 44 pt with the same trash/gear actions (the pair
chip moved to the title), dock structure (two 173 × 64 talk buttons, capture card, playback
card) and banner untouched apart from the surface swap they had to follow. The empty state
kept its copy and geometry; only its instruction card moved from `--bgCard` to `--bgPanel`,
because a white card on a white thread is invisible.

## Evidence

| Check | Result |
|---|---|
| `swiftc -parse Sources/HidApp/*.swift` | clean (syntax only — SwiftUI cannot type-check on Linux) |
| `python3 tools/check_app_static.py` | no dangling `model.`/`Theme.`/`CopyKey` references |
| `swift test` | 129 tests, 1 failure — `ContractConformanceTests.testEveryRegistryAttributeMatches`, pre-existing on this commit (the asr.timeout message in `contracts/` is newer than `ContractGenerated.swift`; `HidApp` is not in the SPM target, so it cannot be caused by this change) |
| `python3 tools/generate_contracts.py --check` | `STALE: ContractGenerated.swift` — same pre-existing drift |

The bubble outline was verified as geometry: `BubbleShape.path` was ported to Python and
rasterised at 3× (`frames/` came from the same numbers) before it went into Swift.
