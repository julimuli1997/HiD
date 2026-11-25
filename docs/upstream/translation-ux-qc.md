# Híd HU ↔ DE — UX handoff & review-prototype QC

| | |
|---|---|
| Task | `t_9f9d6f43` — Verify the iPhone translation UX handoff and prototype (quality-control) |
| Design package | `translation-ux-spec.md` (1 087 lines, 19 sections) + `translation-ux-wireframes.pdf` (25 pages, frames 01–24), from `t_5a176d33` |
| Review prototype | `translation-ux-prototype.html` + `translation-ux-prototype-checks.md`, from `t_233d031c` |
| Artifact digests (re-hashed by me) | prototype `sha256:fe39b986…71297585` (177 112 B) — matches the producer's claim · checks `34504d80…` · spec `e5430ff3…` · wireframes.pdf `c9bddecf…` · wireframes.html `6f830fd5…` |
| Environment | Linux x86_64, HeadlessChrome **156.0.0.0**, `file://`, viewport 1800 × 1250 CSS px, DPR 1, phone frame rendered 1:1 at 390 × 844 pt (scale 100 %), locale independent |
| Method | Static inspection of the artifact + my own scripted browser session (CDP): real clicks/dispatch, `getBoundingClientRect`/`getComputedStyle` measurements, DOM/AX-tree reads, screenshot inspection, console-error and resource hooks. I did **not** run or trust the producer's 209-assertion suite, and I changed nothing in any artifact. |
| Verdict | **REWORK** on design readiness — see §1. The prototype is a faithful *review* artifact; it is not yet safe to implement from without product decisions. |

---

## 1. Verdict

**Design readiness: FAIL (rework requested, bounded).** The prototype traces to the spec on almost every
surface — I reproduced both directions, every error state, the capability gate, the clear path and the
accessibility numbers without finding a state that contradicts the spec's numbers. But the acceptance test for
this card is not "is the prototype nice": it is *"can a developer implement the named iPhone screens without
making further product/UX decisions?"* Six questions are still open, and on four of them the spec either
contradicts itself or has no copy at all — the prototype had to invent the answer, which is exactly what an
implementer would then ship.

**What ships as-is:** the information architecture, the turn state machine (S1–S5/F1–F6), the two-direction
model (A = Magyar→Deutsch, B = Deutsch→Magyar), every layout number I measured, the type/width matrix, the
bilingual copy that exists in §17, the clear flow, and the accessibility contract (order, targets, Dynamic
Type, Reduce Motion). The wireframes cover the same 24 surfaces as the spec and the PDF really has 25 pages.

**What must change before implementation:** six decisions (§4, B1–B6) and six prototype defects (§5, P1–P6).
Both lists are short, concrete and cheap: this is a design v1.1 pass plus a prototype patch, not a redesign.
Nothing here questions the product concept.

Do **not** treat this verdict as a release or production-quality statement: speech accuracy, latency,
providers, persistence, and real iOS permission/audio behaviour are explicitly out of scope here and belong to
the production QC lane (`t_73f156fd` / `t_7014eb5c`).

---

## 2. What I could not verify here (never counted as a pass)

| Area | Why it is untestable in this environment | What I did instead |
|---|---|---|
| Real audio playback (advance → end → dock idle) | The two embedded MP3 cues decode with WebAudio (`decodeAudioData` → 3.15 s / 48 kHz, OK) and `ffprobe` confirms 3.15 s / 3.55 s mono MP3, **but the HTMLMediaElement path never leaves `readyState 0` / `networkState 2` in this headless build**: `currentTime` stayed `0`, `duration` `NaN` over 4 s. So "play → pause → ended" cannot be observed here. | Verified the *state* contract instead (control swaps to pause, dock becomes the playback card, talk buttons absent, Stop restores idle, `aria-pressed`/labels correct). Marked playback row **UNTESTED (environment)**, and recorded a prototype robustness defect (P4). |
| VoiceOver / TalkBack speech | No screen reader available headlessly. | Read the accessibility tree (`Accessibility.getFullAXTree`) and DOM order; verified labels, `lang` attributes, live-region politeness. Pronunciation quality itself is **UNTESTED**. |
| Native iOS permission prompt, Settings round-trip, `sceneDidBecomeActive` | Prototype is a browser simulation by design. | Verified the app-side states (rationale → prompt → allow/deny → banner → recovery) and that the simulated prompt is labelled as simulated. **Native behaviour UNTESTED.** |
| 60 s auto-stop (`Stopped at 1:00`) | Not in this card's required matrix; needs 60 s of real time. | **NOT RUN** (explicitly, not silently). |
| Production speech accuracy, latency, provider egress, retention | Out of scope for this lane. | Copy was checked for *unsupported claims* (§6 only). |

---

## 3. Evidence matrix — one row per requested screen / edge case

Legend: **PASS** = I reproduced it and it matches the expectation named in the task/spec. **FAIL** = reproduced
mismatch (see §5/§4 for the defect). **UNTESTED** = blocked by the environment, reason given. Every "actual"
below is a measurement or a DOM read from my session, not a quote from the producer's document.

### 3.1 Screens

| # | Screen / state | Steps I ran | Expected (source) | Actual (measured) | Result |
|---|---|---|---|---|---|
| 1 | Conversation — empty (first launch, pre-permission) | open `file://…prototype.html` | §5.1: pair chip left, gear right, **no trash**, no permission prompt, `Magyar ⇄ Deutsch` 26/700/−0.8, A/B discs 26, two-language how-card r20 p14/15, bilingual caption 11.5 | statusbar 54, navbar 44, dock 106; chip 185×32; gear 44; `trash` nodes **0**; no prompt element; h1 26 px/700/−0.8 px; discs 26; how-card radius 20, padding 14/15; caption 11.5; body text HU then DE with `lang=hu-HU`/`de-DE` | **PASS** |
| 2 | Conversation — mixed turns (both directions) | scenario 2 · Mixed turns | §5.2/§6.1: cards 358 wide, 10 pt gaps, 4 pt strip, newest at bottom, source 17, target 20/600 in panel, replay in panel header | 4 cards, each 358 pt wide, inter-card gaps 10/10/10, strips `#0B6373` (A) / `#8A4A0F` (B), order 12:01→12:04, source 17 px, target 20 px/600, list scrolls (972 > 640) and is bottom-anchored | **PASS** |
| 3 | Fixed pair, direction A (Magyar→Deutsch) | tap **Magyar** → rationale → Continue → Allow → speak → Stop | §2.1/D2, §4.2, §16.2: `MAGYAR → DEUTSCH`, `now` while live, DE target, `Play German translation` | header `A · MAGYAR → DEUTSCH · now`; a11y `Speaker A, Hungarian, translated to German`; source `lang=hu-HU`; target `Guten Tag! …` `lang=de-DE`; tag `DEUTSCH`; replay `Play German translation` | **PASS** |
| 4 | Fixed pair, direction B (Deutsch→Magyar) | scenario 4 · Speak B → Stop | mirrored labels, HU target, `Play Hungarian translation` | header `B · DEUTSCH → MAGYAR`; a11y `Speaker B, German, translated to Hungarian`; source `lang=de-DE`; target `A 4-es vonallal a Keletiig, onnan öt perc gyalog.` `lang=hu-HU`; tag `MAGYAR`; replay `Play Hungarian translation` | **PASS** |
| 5 | Settings (pushed screen) | scenario 23 · Settings | §10: 6 sections, 8 rows ≥52, autoplay **off**, mic/pack pills follow fixtures, footer warning, back preserves conversation | sections Conversation/Audio/Microphone/Offline/Privacy/About; row heights 70/71/55/55/90/52/56/55; switch `aria-checked=false`; pills `Allowed` / `Installed`; footer present; back retains 4 turns | **PASS** |
| 6 | Privacy | scenario 24 · Privacy, then `dataHandling=configured` | §11.1 four blocks; §11.2 conditional sentence | blocks Microphone / Audio and text / Storage / Not for emergencies; unconfirmed → `Your speech is processed to translate it.`; configured → sentence with `sent to the translation service to be translated` (spec template says `{{provider}}`) | **PASS** (copy deviation noted N6) |
| 7 | Clear — confirmation | scenario 22 · Clear conversation, then Cancel | §11.4: 272 pt alert, HU then DE, Cancel plain left, Clear danger right, no "don't ask again", no undo; Cancel keeps turns | 272 × 197, radius 16; body HU (`lang=hu-HU`) + DE (`lang=de-DE`); actions `Cancel` (inkPrimary) left, `Clear` `rgb(168,38,29)` right, both 43 pt; Cancel kept 4 cards | **PASS** |
| 8 | Clear — aftermath (§5.7) | alert → Clear | list emptied, empty state, 4 s `Conversation cleared` toast, no undo, trash hidden | 0 cards, empty state, toast 177 × 33 with bottom edge exactly 112 pt above the screen bottom, trash gone, 0 undo affordances | **PASS** |

### 3.2 Conversation flow, labels and timing

| # | Check | Steps | Expected | Actual | Result |
|---|---|---|---|---|---|
| 9 | Revisable partial (S2) | start a turn, sample at ~1.2 s | §4.2/D3: partial 20/26 + blinking caret, `now`, **no** target panel, no translation requested before Stop | source 20 px/26 px/400, caret animation `blink 1.2s`, header `now`, target panels **0**, chips **0**; text grows `Jó napot!` → full sentence | **PASS** |
| 10 | Final source (S3) | tap Stop, sample at +60 ms | §4.3/T6: 20 → 17 pt, caret gone, dock idle, request fired | 17 px, caret absent, dock `dock-buttons`, chip `Translating…` + 2 skeletons already present | **PASS** |
| 11 | Delayed state (S4b) | scenario 8, sample at +4.5 s and +12.3 s | §4.4/T12–T13: `Still translating…` + no-ETA sentence at 4 s, `Cancel` at 12 s, no ETA/percentage anywhere | at 4.5 s chip `Still translating…`, sentence 12.5 px, no numeric ETA; `Cancel` absent at 12.3 s and present immediately after (≈12.4 s, 78 × 34 with **no** hit slop — see P6); no progress bar/percentage in DOM | **PASS** (Cancel ~0.4 s late, N7; target size fails, P6) |
| 12 | Original + translated language labels | both directions | labels name the *other* language on the target panel and in the accessible name, never the UI language | `DEUTSCH`/`MAGYAR` tags, `sr-only` `German translation`/`Hungarian translation`, replay labels per direction, `lang` on both text nodes | **PASS** |
| 13 | Translated Play / Replay | real CDP mouse click on the 38 pt control | §6.4/T21: control → pause, dock → playback card, talk buttons **absent**, Stop restores idle | dock `playcard`, `Deutsch · Playing translation · Microphone off while audio plays`, `.talkbtn` count **0**, `aria-pressed=true`; Stop → idle, control back to play | **PASS** (state) / **UNTESTED** (audio actually advancing/ending, §2) |
| 14 | Text-only fallback (F2) | scenario 2 (t4) and scenario 20 | §8.9: full target text, slashed speaker, `Audio unavailable · text only`, `Retry audio`, play disabled | t4: target text present and full contrast, footer `Audio unavailable · text only` + `Retry audio`, replay `aria-disabled=true`, label `Play Hungarian translation, unavailable`. Scenario 20 additionally shows `No voice for German on this iPhone · Settings › Accessibility › Spoken Content` **next to** `Retry audio` — both affordances at once, which §4.5/§8.9 leave undecided (N2) | **PASS** (ambiguity N2 still open) |
| 15 | No listen/play overlap | during capture, click a card's replay; during playback, look for talk controls | §2.1/D6: playback cannot start while capturing; talk buttons absent during playback | replay click during capture: dock stayed `capcard`, no `.playcard`, `aria-pressed` null; during playback: 0 talk buttons in DOM | **PASS** |
| 16 | Late result into a **cancelled** turn | scenario 21 / Cancel at 12 s → deliver result | §9.4: discarded, never rendered, exactly one explanatory toast | card `Translation failed` + `Retry` (no target), late delivery → still no target, 1 toast `A translation arrived after its turn ended — discarded.` | **PASS** (copy is wrong, B1) |
| 17 | Late result into a **cleared** conversation | in-flight `Translating…` (hold on) → trash → Clear → deliver result | §9.4/T31: silent, no toast, nothing resurfaces | 0 cards, empty state, only `Conversation cleared` toast, no stale toast | **PASS** |
| 18 | Completed turns stay visible through recoverable errors | 4 done turns → new turn → network off → Stop | §4.5/§8.5: failure inside the card, earlier turns untouched, card keeps position | 5 cards; first four keep target text (t4 keeps its `F2` footer); fifth shows `Translation failed / No connection / Retry / Cancel`; order and timestamps unchanged | **PASS** |

### 3.3 Failure, permission and recovery surfaces

| # | Check | Steps | Expected | Actual | Result |
|---|---|---|---|---|---|
| 19 | Early network failure (offline, no pack) | scenario 14 | §8.1: warn banner `You're offline` + HU/DE + `Try again`, both talk buttons disabled, **no** typed affordance, turns preserved | `banner warn`, title/body/HU/DE exactly as specified, `Try again`; talk `disabled=[true,true]`; `.typeRow` 0; 2 prior turns intact | **PASS** |
| 20 | Offline with packs → typed path | flip `packs=installed` offline, then open typed sheet, translate | §8.2/§8.3: banner upgrades, 44 pt `Type instead` row under the dock, sheet with direction segments, `Translated on this device`, typed turn inserted as a card | banner variant correct; `.typeRow` height 44; sheet subtitle `On-device Hungarian ↔ German · works offline` → `Translated on this device`; `Translate` disabled when empty; result panel + new card with letter/direction/timestamp | **PASS** (typed result lacks play control, P3) |
| 21 | In-flight network failure + recovery | scenario 16 → Retry while offline → online → Retry | §8.5/§8.6: error inside the card, immediate failure on retry while offline, same card returns to S4 then S5, same position/timestamp | card-internal `Translation failed / No connection`; retry offline: no spinner, unchanged F1; after recovery retry → S5 with target, head still `20:24`, no duplicate target | **PASS** |
| 22 | Mic denied + Open Settings/return | scenario 11 → `Open iOS Settings` | §7.3/§7.4: danger banner, paired HU/DE, `Open iOS Settings` + `Not now`, dock disabled (outline discs), turns readable; return → info banner + toast + announcement, dock re-enabled | banner `danger` with both paired strings and both actions; 2 outline discs; 3 turns readable; recovery → `banner info`, `Microphone is ready`, toast `Microphone turned on — tap a language to speak`, talk enabled | **PASS** (as simulated; native **UNTESTED**) |
| 23 | Mic restricted | scenario 12 | §7.3: same shape, **no** Settings button | banner `danger` with restricted HU/DE, `bactions` **0**, dock disabled | **PASS** |
| 24 | Unsupported-language / pair unavailable (F5) | scenario 17 → Check again (bad) → fixture online → Check again | §8.7/T27–T29: danger banner, dock disabled, prior turns kept; negative re-check no change; positive clears and re-enables; no detection language | banner `Hungarian ↔ German isn't available right now` + body + `Check again`/`Settings`; dock disabled; 3 turns kept; negative → unchanged; positive → banner null, talk enabled; no "detect/recognised" strings anywhere | **PASS** |
| 25 | Utterance rejected (F6) vs F1/F2 | scenario 18 | §8.8: `Translation failed` + `Couldn't process this recording`, `Retry` + `Type instead`, dock stays enabled | exactly that, dock `talkDisabled=[false,false]` — visibly distinct from F1 (dock disabled) and F2 (text present) | **PASS** |
| 26 | Silence invitation (S2-silent) | scenario 6, in-page MutationObserver | §4.6/T5: after 3 000 ms with no words → `Listening… speak now` + 3 pulsing dots + flat meter, no error colour | hint appeared 3 413 ms after capture start; text `Listening… speak now`; 3 dots; `.meter.flat` true; no danger styling; nothing announced as an error | **PASS** (≈0.4 s late vs nominal, N7) |
| 27 | Stop with no words | scenario 6 → Stop at 3.7 s (after hint, before first words) | *undefined* — §4.5 defines only `< 300 ms` → F4 | card removed silently: 1 card → 0, empty state, no toast, no announcement; the same happens for any empty stop (e.g. after 1 s) | **FAIL (spec gap B6)** — deterministic but undecided behaviour |

### 3.4 Layout, type, reachability, accessibility

| # | Check | Steps | Expected | Actual | Result |
|---|---|---|---|---|---|
| 28 | Widths 320 / 375 / 390 / 430 | display switch at each width, mixed view | §13.2: card = width − 32; dock buttons 139/167/173/194-ish; subline dropped only at 320; target 18/24 at 320 | card 288 / 343 / 358 / 398; buttons 139 / 167 / 174 / 194 (all 64 tall); subline hidden at 320, visible at 375+; target 18 px at 320, 20 px elsewhere; no clipping (only `.sr-only` and the replay glow overflow) | **PASS** (174 vs spec's 173, N5) |
| 29 | Enlarged text AX3 / AX5 | display switch, mixed view | §12.4: AX5 target 30/38, source 24/32, dock label 22, talk buttons stacked full-width 76; nothing truncated | AX5: 30/38, 24/32, 22/16, buttons 358 × 76, dock 204, list still scrolls (1 362 > 542), no clipped text; AX3: 24/32, 20/27, 19/14, stacked 358 × 76 (values interpolated by the prototype — spec has no AX3 row, N1) | **PASS** (AX3 values are a spec gap, N1) |
| 30 | Reachability / ≥44 pt targets | hit-test each visible control, scan 1–12 px beyond its visual edge | §12.7: every control ≥44 × 44; primary actions in the bottom dock; no gesture-only path | talk 174×64; Stop 104×48; nav icons 44×44; sheet rows 62; `Done` 50; typed row 44; typed `Translate` 50; sample chips 44; segmented 36 + 6 pt slop = 48; settings rows 52–90; replay 38 + 3 pt slop (measured 43–44); pair chip 32 + 6 pt slop (measured 43); banner actions 34 + 6 pt = 45. **Exception:** the in-card `Cancel` on a slow translation is **78 × 34 with no slop at all** (`elementFromPoint` 1 px outside the visual edge already misses it) — see P6 | **FAIL** — one control (S4b `Cancel`) is below 44 pt |
| 31 | VoiceOver order per turn card | DOM + AX tree read on a completed turn | §12.1: header (one element) → source → `German translation` → target → play, siblings not nested; `accessibilityLanguage` per line | DOM/serialised AX order exactly that; header `role=group` `aria-label="Speaker A, Hungarian, translated to German"`; source `lang=hu-HU`; `sr-only` `German translation` before the target; target `lang=de-DE`; play button labelled; live region `role=status aria-live=polite` | **PASS** (order/labels; speech **UNTESTED**) |
| 32 | Reduce Motion | fixture on, listening state | §12.6: caret static, card insert → 120 ms cross-fade, level meter → static pips, no looping animation | caret `animation-name:none`; card `fadein 0.12s`; meter 5 static pips, `animation-name:none`; with the fixture off: `blink 1.2 s`, `cardIn 0.4 s`, 26 animated bars | **PASS** |
| 33 | Identity without colour | greyscale + strip/letter/endonym read | §2.1/D4: deleting all hue leaves the screen readable | speaker strip, 26 pt letter disc, endonym and direction labels are the only identity carriers; target/source labels differ by word, not hue | **PASS** |
| 34 | Offline & privacy copy — no unsupported capability/retention promise | text scan of 16 states for the §17.4 forbidden classes and for unprovable claims | no detection language, no ETA, no "never leaves your device", no pack size, no offline speech, no unverified retention | zero hits for every forbidden class; the two retention promises (empty-state caption, Privacy › Storage) are consistent with D7 but depend on the contract, and the on-device claim is gated on `offlinePairAvailable` — full detail in §6 | **PASS**, conditionally (both claims flagged as architecture-gated, not asserted by this lane) |
| 35 | Clean-load integrity | fresh page, console hook, all 23 scenarios | no console errors, no network, no external references | 0 console errors, 0 resource entries, no `fetch`/`XHR`/`WebSocket`/`getUserMedia`/`speechSynthesis`/`<link>`/`src=` in the file | **PASS** |

---

## 4. Blocking design gaps (must be answered by the design owner)

These are the six reasons the central check fails. Each one is a place where I could not derive the answer
from the spec, and where the prototype had to pick one — so an implementer will pick differently.

**B1 · Copy for a user-cancelled translation (T16).** §15 T16 says the card becomes "F1 with a 'cancelled'
state", but §4.5 allows only three service-authored reasons and §17 has no cancelled string. Prototype
shows `Translation failed` — a sentence that blames the service for the user's own Cancel.
*Repro:* scenario 8 → wait 12.4 s → `Cancel` → card reads `Translation failed` + `Retry`, no reason line.
*Minimum fix:* one neutral string/row (e.g. footer `Not translated · Cancelled`) **or** an explicit rule that
F1 shows no reason line after a cancel, added to §4.5/§17.

**B2 · Banner precedence when several action-required states are true.** Mic denied + offline, or pair
unavailable + offline, are all reachable at once and nothing says which banner wins or whether they stack.
Prototype is deterministic (pair > mic > network) but that order is invented.
*Minimum fix:* a precedence list plus "replace vs stack" in §6.6/§8.

**B3 · UI-language coverage for the promised picker.** §10 offers Magyar/Deutsch/English and D9 makes chrome
one language, but §17 only localises dock/card/reason strings; Settings rows, Privacy blocks, section labels
and all banner titles/bodies exist in English only. A full picker cannot ship from this deck.
*Minimum fix:* either supply HU/DE for every chrome string, or scope v1 chrome to English and remove/replace
the picker row.

**B4 · English chrome for the microphone surfaces is missing from the deck.** §7.3/§7.4 define only the paired
HU/DE body, the title `Microphone is ready` and the toast. The prototype had to write
`Microphone access is off`, `Speech translation needs the microphone. Finished turns stay readable.`,
`Microphone access is restricted`, `A device policy blocks the microphone. Nothing was lost.`,
`Tap a language to start speaking.` and the field label `Text to translate`. These are user-facing, on
required surfaces, and not in §17.
*Minimum fix:* add the missing keys to §17.1/§17.3 (offline/pair/rejected English *do* exist — the mic
surfaces are the hole).

**B5 · Disabled-dock caption contradiction.** §6.3 says the `disabled` dock carries "a caption line naming
the reason"; §7.3 says for mic denial there is "no separate caption line; the banner is the explanation".
Which rule applies to offline and pair-unavailable? Prototype omits the caption everywhere.
*Minimum fix:* one sentence in §6.3/§7.3 fixing the rule for all three disabled states.

**B6 · Stopping a turn that produced no words after the silence hint.** §4.5/§15 T10 define only
`< 300 ms` → F4 (no card). The state users actually hit — hint shown, nothing said, Stop — is undefined.
Prototype silently deletes the card (verified at 3.7 s: 1 card → 0, no toast).
*Minimum fix:* decide "drop silently" (and extend T10) or "keep a card with a `Nothing heard` footer" (+ copy).

---

## 5. Prototype defects (fix or annotate before the next review round)

| # | Defect | Repro | Expected | Actual | Severity |
|---|---|---|---|---|---|
| **P1** | Active language-sheet row is **not tinted** | start a turn (either speaker) → tap the pair chip | §5.4: active row tinted `--a1tint`/`--a2tint` | row has `data-active="1"` but no `active` class, so the CSS rule `.srow.active` never applies; computed background `rgba(0,0,0,0)` in light and dark | medium (visual state lost; the *only* non-text cue that the row is live besides the subline) |
| **P2** | `Waiting for A` is hard-coded | start a **Deutsch (B)** turn → open the language sheet | §5.4 says the inactive row reads `Waiting for A` for the A case; with B speaking it must name **B** | A row shows `Waiting for A` while B is the one speaking (self-referential and wrong); also keeps its `On device` badge while disabled | medium (copy bug that will be copied into production if the spec isn't clarified) |
| **P3** | Typed result panel has **no play control** | offline + packs installed → `Type instead` → sample → `Translate` | §8.3: result uses "the same target panel component as a spoken turn (label + play control + 20 pt target text)" | panel = tag + `sr-only` label + target text only (`document.querySelectorAll('.typedresult button').length === 0`); the inserted turn card *does* get a control | low |
| **P4** | Playback has no failure path | any completed turn → play (in a browser whose media element cannot start) | §6.3/T22: playback ends (or fails) and the dock returns to idle | `play()` rejection and `error` are swallowed; the dock stays in `playing` until the user taps Stop (observed for >4 s with `readyState 0`) | low (iOS will usually play; the prototype just cannot show the recovery) |
| **P5** | Alert does not move focus | open Clear confirmation | §11.4 system-style alert; keyboard/AT focus should land on the default action | `document.activeElement` stayed `<body>`; the `data-autofocus` attribute is only honoured for sheets, not the alert | low (prototype-only; iOS alerts handle this natively) |
| **P6** | Slow-translation `Cancel` is a **34 pt target** | scenario 8 → wait 12.4 s → measure the card's `Cancel` | §12.7: every control ≥44 × 44 (and §4.4 calls it a ghost button) | 78 × 34, radius 10, **no invisible slop**: `elementFromPoint` 1 px above/below the visual edge does not hit it, effective height 34. The slop rule in the stylesheet covers `.fail .factions`, `.cfoot`, `.pairchip`, `.bactions`, `.segmented`, `.stopinline` — but the S4b Cancel lives in `.chiprow`, which is not in that list | **medium** (this one *is* a real target-size violation, not a spec conflict) |

Notes, not defects: the simulated-prompt label `SIMULATED iOS PROMPT` is drawn over the empty-state caption
(both readable, but the two text blocks overlap: y 702–730 vs 709–741) — cosmetic; and the fixture `reset`
does not clear the announcement log (cosmetic).

---

## 6. Copy audit — capability, retention, forbidden strings

I scanned every `.phone` text across 16 states (empty, mixed, denied, restricted, offline ±packs, pair
unavailable, rejected, interrupted, audio unavailable, settings, privacy unconfirmed/configured, language
sheet, clear, mic-recovered) for the §17.4 forbidden classes and for claims the design cannot prove.

| Rule | Result |
|---|---|
| No detection language (`We couldn't detect…`, `auto-detect`, "language not recognised") | **PASS** — zero hits |
| `This language isn't supported` framed about the *speaker* | **PASS** — zero hits; the pair wording is used instead |
| "Works offline" without qualification | **PASS** — the only occurrence is `On-device Hungarian ↔ German · works offline`, qualified and gated on `offlinePairAvailable` |
| Any ETA / percentage / countdown | **PASS** — zero hits; `Still translating…` ships the explicit no-estimate sentence |
| "Your audio never leaves the device" | **PASS** — absent |
| Pack size / "works everywhere" | **PASS** — absent |
| Offline speech promised | **PASS** — `Speech does not: it needs a connection` and the dock is disabled before the typed row appears |

**Conditional claims I could not confirm (architecture-owned, correctly *not* asserted by this lane):**

1. `A beszélgetés nem kerül mentésre` / `Das Gespräch wird nicht gespeichert` (empty-state caption) and
   `Nothing is written to storage, backed up or added to a history` (Privacy › Storage) are **retention
   promises**. They are consistent with D7 (session-only, in-memory), but they can only ship if the ADR/build
   confirms no transcript text reaches logs, crash reports or analytics. The prototype itself flags this in a
   demo note; the *app copy* has no condition. Treat as "design copy pending contract confirmation".
2. `Hungarian ↔ German runs on this device` (offline+pack banner) asserts on-device MT; it is gated on the
   `offlinePairAvailable` signal, which the architecture lane must expose (ADR lists whisper.cpp + ML Kit packs).
3. The configured privacy sentence substitutes `the translation service` for the spec's `{{provider}}`
   placeholder — fine as a fallback rendering, but it must come from `privacy.dataHandling` at build time, not
   be typed into the UI (the prototype's note says exactly this).

---

## 7. Decision list the design owner must land (v1.1)

1. B1 cancelled-translation copy/state.
2. B2 banner precedence + stacking rule.
3. B3 UI-language scope: full HU/DE chrome **or** English-only v1 with the picker removed.
4. B4 missing English chrome keys for the microphone surfaces (+ `Text to translate` field label, and decide
   whether the typed turn card keeps the invented `Typed · on this device` footer).
5. B5 disabled-dock caption rule (one rule for mic/offline/pair).
6. B6 no-words stop behaviour + copy (and extend T10 accordingly).
7. N1 AX3 type values, or a sentence saying "AX3+ is platform-scaled, the table only pins base and AX5".
8. N2 `Retry audio` when no TTS voice exists — keep both (retry then no-voice line) or hide Retry.
9. N3 state the invisible-slop rule for the 32 pt pair chip / 34 pt card and banner actions, so nobody ships a
   32 pt target — and include the S4b `Cancel` in that rule (it is 34 pt with no slop today, P6).
10. N4 the `Waiting for <active speaker>` subline rule (fixes P2 in the deck, not just the prototype).
11. N5 dock arithmetic (173 + 10 + 173 = 356 ≠ 358).
12. N6 whether `privacy.dataHandling` may say "the translation service" when `{{provider}}` is unset.
13. N7 (optional) timing/spacing nits observed in the prototype: the 3 000 ms silence hint appeared at 3 413 ms and
    `Cancel` at ≈12.4 s (both likely render cadence, not a design error); plus the "42 pt spacing" banner-action
    sentence and the "if the user saw a spinner" toast threshold, which do not parse as written.

N8 items I consider genuinely non-blocking: interruption-vs-background reason string (both strings exist;
the OS decides and the app can map `AVAudioSession` interruption vs `scenePhase`), and the retention/caption
conditioning (contract-side).

---

## 8. Re-test plan (what I will re-run when v1.1 lands)

1. Re-measure P1/P2 in both directions (tint token resolves to `--a1tint`/`--a2tint`; subline names the active
   speaker) and confirm the `On device` badge behaviour on a disabled row.
2. Re-run the cancel path (12 s) and assert the new copy, plus B6's decided behaviour at 3.7 s.
3. Check every new §17 key exists in EN/HU/DE and is actually rendered (string-presence + rendered-text diff,
   the method from §6 of this report).
4. Re-run the banner-precedence matrix (all 2-of-3 combinations + mic-ready) against the written rule.
5. Re-check target sizes at 320/375/390/430 and AX3/AX5 if any number changes.
6. If the design adds the play control to the typed result, verify it is disabled/slashed when on-device TTS
   has no voice (F2 semantics), not a dead button.

---

## Appendix A — how to reproduce

```
# the exact artifacts I reviewed (durable board attachments)
~/.hermes/kanban/attachments/t_5a176d33/translation-ux-spec.md
~/.hermes/kanban/attachments/t_5a176d33/translation-ux-wireframes.pdf
~/.hermes/kanban/attachments/t_233d031c/translation-ux-prototype.html
~/.hermes/kanban/attachments/t_233d031c/translation-ux-prototype-checks.md

# open the prototype 1:1 (390 × 844 pt) in a desktop browser at ≥ 1800 × 1250 CSS px,
# or accept the built-in downscale (measurements then need dividing by the shown %)
# verify the digest first: sha256sum …prototype.html must be fe39b986038cc1ebf5becc96f4e106e0045771b2a2a749f03a1e011d71297585
```

Raw evidence: `translation-ux-qc-evidence.zip` next to this report (`evidence/README.md` maps every file).
Screenshots I inspected: `evidence/evidence-sheet-B-running.png` (P1+P2), `evidence-typed-result.png` (P3),
`evidence-cancelled.png` (B1 + stale toast), `evidence-silent-hint.png` (S2-silent). Measurement JSON:
`evidence/check-*.json`; raw copy diff: `evidence/copy-not-in-spec.json`; the two extracted audio cues:
`evidence/cue0.mp3` (3.15 s) and `evidence/cue1.mp3` (3.55 s, ffprobe-verified).

## Appendix B — scope statement

This report covers UX handoff integrity and the review prototype only. It is **not** evidence about speech
recognition or translation quality, latency, provider behaviour or egress, microphone permission behaviour on
iOS, or persistence. Those gates live in `t_73f156fd` / `t_7014eb5c` and must not be inferred from this
document. No artifact was modified to make any check pass; the prototype was only driven, never edited.
