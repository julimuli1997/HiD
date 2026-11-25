# Open spec gaps — questions the app may not answer for itself

This file is **normative for this candidate**: every entry below is a place where the
approved UX handoff does not state what the app must do. The app takes the documented
provisional decision, emits `Effect.specGap(...)` at runtime and marks the affected copy
`isProvisional`. `CopyDeckTests.testEveryGapIsDocumentedInSpecGapsMarkdown` fails if a gap
in `SpecGapID` is missing here.

**Upstream owner:** the design gaps (B1–B6) were handed back to `app-designer` as
**`t_4f7272c5` (spec v1.1)** by independent QC `t_9f9d6f43` §4. The two integration gaps
(G1, G2) are conflicts between ADR-001 (`t_360d2bef`, `t_cec4ab1b`) and the UX spec; they
need a decision from the design owner and the architecture owner together.

Until v1.1 lands, treat every "provisional" line in this candidate as **not approved copy**.

---

## b1CancelledTranslationCopy — copy for a user-cancelled translation (spec §15 T16)

- **Upstream:** `t_4f7272c5`
- **Spec state:** §15 T16 says the card becomes "F1 with a 'cancelled' state"; §4.5 allows
  only three service reasons (`No connection`, `Service unavailable`, `Service took too
  long`) and §17 has no cancelled string. Rendering `Translation failed` blames the service
  for the user's own Cancel.
- **Provisional decision:** the card keeps the source, the title uses the *defined*
  `card.notTranslated` (§17.1) instead of `Translation failed`, `Retry` stays available,
  and the footer uses the provisional `card.cancelledByUser` string.
- **To close:** add one §17 (EN/HU/DE) row for the cancelled footer, or state that F1 shows
  no reason line after a user Cancel.

## b2BannerPrecedence — which banner wins when several are required (spec §6.6, §8)

- **Upstream:** `t_4f7272c5`
- **Spec state:** mic denied + offline, and pair unavailable + offline, are all reachable at
  once; nothing states the order or whether banners stack.
- **Provisional decision:** exactly one banner, order `pairUnavailable > micUnavailable >
  networkOfflineWithoutPacks` (`SpecGapPolicy.bannerPrecedence`), no stacking
  (`bannersStack == false`). Whenever two or more conditions are true the machine emits
  `.specGap(.b2BannerPrecedence)`.
- **To close:** publish the precedence list and the replace-vs-stack rule.

## b3UILanguageChrome — UI-language coverage for the promised picker (spec §10, §17)

- **Upstream:** `t_4f7272c5`
- **Spec state:** §10 offers `Magyar / Deutsch / English` and D9 makes chrome one language,
  but §17 localises only dock/card/reason strings. Settings rows, Privacy blocks, section
  labels and every banner title/body exist in English only.
- **Provisional decision:** the deck ships EN/HU/DE for every key that **exists** in §17;
  surfaces whose copy §17 does not localise fall back to English (`isDefinedBySpec` copy is
  complete, the missing chrome is documented here rather than invented).
- **To close:** either supply HU/DE for all chrome, or scope v1 chrome to English and remove
  the App-language row.

## b4MicSurfaceChrome — English chrome for the microphone surfaces (spec §7.3, §7.4)

- **Upstream:** `t_4f7272c5`
- **Spec state:** §7.3/§7.4 define only the paired HU/DE body, the title `Microphone is
  ready` and the toast. There is no approved string for the mic-denied title, the
  restricted body, or the dock caption.
- **Provisional decision:** none of these strings are rendered by `HidCore`; the microphone
  banner in the app targets uses the paired HU/DE body from §17.3 (which **is** approved)
  plus the §7.4 title/toast. No English-only string is invented for a paired surface.
- **To close:** add the missing keys to §17.1/§17.3.

## b5DisabledDockCaption — disabled-dock caption rule (spec §6.3 vs §7.3)

- **Upstream:** `t_4f7272c5`
- **Spec state:** §6.3 requires "a caption line naming the reason"; §7.3 says for mic denial
  there is "no separate caption line; the banner is the explanation".
- **Provisional decision:** no caption on any disabled dock
  (`SpecGapPolicy.disabledDockShowsCaption == false`); the banner is the single explanation
  for mic, offline and pair states alike.
- **To close:** one sentence fixing the rule for all three disabled states.

## b6StopWithoutWords — Stop after the silence hint with no words (spec §4.5, §15 T10)

- **Upstream:** `t_4f7272c5`
- **Spec state:** only `< 300 ms → F4` is defined. The state users actually reach — hint
  shown at 3 s, nothing said, Stop — is undefined.
- **Provisional decision:** `SpecGapPolicy.b6NoWordsStop == .keepCardWithNothingHeard`: the
  card stays, phase `F3-incomplete`, footer `card.nothingHeard` (provisional). The
  alternative `.dropSilently` is implemented and tested.
- **To close:** decide drop-silently (extend T10) or keep the card, and supply the string.

## g1LocalModeConsentSurface — ADR §8 consent has no surface in the spec

- **Upstream:** t_360d2bef (ADR §8) ⇄ t_4f7272c5
- **Conflict:** ADR §8 requires a session-local disclosure that "offers **Local mode**
  without that permission ('Don't send')" and that consent is "checked before the first
  byte". UX §7.1 defines only `Continue` and `Not now`, and `Not now` re-opens the same
  sheet — i.e. there is no way for the user to decline cloud processing and still translate.
- **Provisional decision:** the app implements the spec surface. `ConsentState.declined`
  never starts a speech turn (speech is online-only per D8); no decline button is invented.
  `Effect.specGap(.g1LocalModeConsentSurface)` is emitted if that state is ever reached.
- **To close:** the designer supplies the "Don't send" affordance and its copy, or the ADR
  drops the Local-mode consent requirement for v1.

## p1TokenProvisioningChrome — copy for the on-device broker configuration surface (not in §17)

- **Upstream:** owner override of 2026-11-24 (ADR §11.5, `t_5711d156`) ⇄ `t_4f7272c5`
- **Spec state:** §10 Settings names Languages, App language, autoplay, microphone, offline and
  privacy. The static-bearer release adds a **Cloud** section — broker address and token — that
  the UX spec has never described, and §17 defines no string for it. This is provisioning
  chrome, not conversation UX, so it does not affect T1–T32.
- **Provisional decision:** the section ships with English-only, deliberately flat copy (the
  whole chrome is English per B3): labels `Broker address`, `Broker token`; values `Set` /
  `Not set` / `Saved`; actions `Save address`, `Save`, `Remove`; one-line verdicts such as
  `Not saved — the token contains a space. Paste the raw value only.`. The token field is a
  `SecureField` that is cleared on submit and never pre-filled; the address field is pre-filled
  because an origin is not a secret. No `SpecGapID` is emitted: this surface is outside the
  conversation state machine, so nothing in `HidCore` reports it.
- **To close:** the design owner either blesses this as provisioning-only chrome or specifies
  §17 strings and an accessibility order for the section (the final packaging lane `t_270cb7e6`
  and the state/copy matrix `t_f3c6eccb` own that delta).

## g2BackgroundRetention — what backgrounding does to the transcript

- **Upstream:** t_360d2bef (ADR §8) ⇄ t_4f7272c5
- **Conflict:** ADR §8 says the session transcript "is cleared on End session, consent
  withdrawal or background". UX §9.1 says backgrounding "marks the turn `F3-incomplete` with
  whatever text was captured" and §9.3 keeps the turns on return. Both cannot be true.
- **Provisional decision:** follow UX §9.1/§9.3 — end the turn as incomplete, keep prior
  turns, never auto-resume — and emit `.specGap(.g2BackgroundRetention)` whenever turns
  survive a background event, so the conflict is visible in diagnostics rather than silent.
  The delivery-lead note on this card ("preserve prior turns on recoverable foreground
  errors, not across an ADR-mandated clear") does not settle whether background *is* such a
  clear.
- **To close:** one sentence naming the retention trigger set. Flipping it is a single
  `sceneLeft` branch.
