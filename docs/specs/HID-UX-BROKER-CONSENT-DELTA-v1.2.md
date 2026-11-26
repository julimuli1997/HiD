# HID — private broker configuration and conversation consent · v1.2

**`HID-UX-BROKER-CONSENT-DELTA` v1.2 — the authoritative UX packet for the owner-only iPhone 17 build. One document: policy, one branch matrix, the closed copy deck, accessibility, transitions, fixtures and the evidence gaps. Documentation only.**

| | |
|---|---|
| Version | **v1.2** (recut after independent desk QC). Supersedes `HID-UX-BROKER-CONSENT-DELTA` v1.1 (`t_d0d1efc7` att. 267, sha256 `9dcc2dfd…0659`) — which itself superseded v1.0 (`t_23e36957` att. 215), `HID-BROKER-STATE-COPY` v1.0 (`t_34182090` att. 222), `HID-DG-RULINGS` v1.0 (`t_ab9757b0` att. 238) and `HID-UX-CORRECTIONS` v1.0 (`t_21d02420`) **as normative sources for the scope below**. All of them remain as inputs and as the audit trail; none may be cited against this document. |
| Recut card | `t_53913c23` (dev-jobs). Editorial recut of v1.1 — the twelve findings of the desk QC below, no design change, no new state, no new error code, not a second design lane. |
| Desk-QC input | `t_8c395a8d` (quality-control), verdict **REWORK**; `QC-VERDICT-t_8c395a8d.md` att. 271, sha256 `65d007f152f98fc6d7d65bbe3c5d8cc1a433a9c444b47e2b8bbbcab6fa1f7eec`; full review `QC-REVIEW-t_8c395a8d.md` in that card's workspace. Twelve findings `F-01`–`F-12`, one row each in §0.6. |
| Normative base | `translation-ux-spec.md` **v1.1.1**, `t_f0dd2d47` att. 173, 1 538 lines, sha256 `aaaafd37b2ae642e28c6719c6fdc0e13461cbb183503aecd78907c851857bb37`. Everything it says still applies unless this document narrows, extends or supersedes it (§0.3). |
| Accepted visual deck | `t_4f7272c5` atts. 135–138 — spec `91923801…3356`, PDF `3d5e59ad…bca`, HTML `403fadc7…1449`, verification note `5e045ded…6d73`. **Retained intact.** This packet changes no frame; the housekeeping in §10.1 (three ASCII apostrophes inside the inherited deck) is a character-only edit, no redraw. |
| Owner scope | Owner override `t_73f156fd`, `desktop`, **2026-11-24 21:39 UTC**; option 1 = broker + runtime static bearer, `t_a6632a52` comment 163. Personal sideload on the owner's iPhone 17 (`00000000-0000000000000000`), free Personal Team `MGUHXFAC67`. |
| Hosting authority | ADR-002 `docs/adr/0002-home-hosting.md` at `9918505d708becab61a7f25dec6380b6078b72c2` (the **docs** commit); `docs/RUNBOOK-DEPLOYMENT.md`; `docs/INTEGRATION-GATES.md`; live audit `t_5ebc2ad3` **att. 259** (`evidence-hosting-audit.txt`, captured **2026-11-26 11:11:51 UTC** on `your-host` at repo HEAD `49b0c567…`, deployed code `28bc68f9…`). Att. 258 of that card is the handoff `HANDOFF-t_5ebc2ad3.md`, atts. 260–261 are the two docs patches — attachment ids are pinned in the manifest §2. ADR-002 takes precedence over every Container-Apps / Key Vault / managed-identity / Table-Storage sentence in ADR-001. |
| Status of every string | **Document value.** No runtime, device, VoiceOver, Dynamic Type, screenshot, egress, latency or accuracy evidence exists behind anything in this document. Expected on-device results are *expectations*, never observations. |
| Not a release artefact | No app or server edit, no build, no signing, no provisioning, no deployment, no spend, no release verdict. Publishing this packet is a desk-QC handoff. |

---

## 0. How to read this packet

### 0.1 Authority in one paragraph

Policy — which states exist, what may be sent, what a save may claim, what a disclosure must contain — is **this document's**. Wording — the exact English string, the paired HU/DE text, the VoiceOver label, hint, value and announcement — is also fixed **here**, in §10, because v1.0's split between a policy addendum and a separate matrix produced two places to look and four places to disagree. Accessibility *wording* is the deck's; accessibility *behaviour* (order, focus, announcement moment) is normative in §9. Where this document and the base v1.1.1 disagree, §0.3 says which clause is narrowed, which extended and which superseded — clause by clause, not section by section.

Three classes are used throughout and nothing else:

* **Retained** — base v1.1.1 text stands, unquoted here.
* **Extended** — base text stands and gains the rules written here.
* **Superseded** — the base clause (or a v1.0 delta clause) is replaced by the clause written here; the named text must not be implemented.

### 0.2 What v1.1 changes against the four v1.0 inputs

| # | Change | Where |
|---|---|---|
| 1 | **One new state, `B05c`** — the broker answered, cloud is not available. Transport failure (`B05b`) and provider unavailability (`B05c`) are now separate banners, bodies, captions, announcements and Settings details. `B05c` does **not** disable the dock. | §5.2, §6, §9.2 |
| 2 | **No probe, no `Check connection`.** `Try again` on `B05b` is one credential-free TCP+TLS attempt. The slot `broker.setup.check`, `T47`, `T50` and the "a probe may set `C3`" reading are withdrawn. | §2.6, §8 |
| 3 | **Revocation stays on Privacy**, focus lands on the Privacy status line (`anchor.privacy.consent.status`); no anchor on another screen. | §3.6, §9.3 |
| 4 | **Consent lead carries the English first mention** of the owner's broker, Azure and Europe. | §3.2, §10.2 |
| 5 | **Retention at three layers**, one sentence each, no processor-retention claim. "Nothing is kept after the turn" is withdrawn. | §3.7, §10.2 |
| 6 | **Six events stay six**: `P1` dismissal, consent dismissal, explicit decline, OS grant, cloud grant, revocation — with a `P1` accessibility row. | §3.8, §4.4, §9.2 |
| 7 | **Caption**: microphone second, **five** simultaneous fragments with the truth condition written down, one line budget per size class (2/2/3/4), counted overflow, never a smaller type size. | §1.6, §10.5 |
| 8 | **One playback eligibility conjunction** (five terms) and exactly one recovery control. | §7.2 |
| 9 | **Dock enable is a recompute**, never a state's own promise; `B03` renders only when gates 1–4 pass. | §1.5, §5.2 |
| 10 | **Reason vocabulary closes at ten**; `Service not set up` has no producer and is withdrawn. | §6.4 |
| 11 | **N8 is dock-relative**, so a pushed screen has no toast; the save confirmation is the row plus one announcement. | §2.4 |
| 12 | **Deck closure**: all five previously unkeyed literal classes are keyed or ruled out of the deck; `, heading` is a platform-composed trait suffix, not a string. | §10.9 |
| 13 | **Clause map corrected**: base §9.4 and the Offline row are *extended*, `T27` leaves the narrowed list, and rule 4's rank range is declared 1–7 (three values at rank 7) instead of "rules 1–6 verbatim". | §0.3 |
| 14 | **Baseline carry-forward folded in** (from `t_38020e76`): the N8 citation is base §0.1 + base §6.7 + base §8.10 rule 5 (**not** base §9.4); base §4.5's seven-reason closure is superseded (ten); base §10's "seven rows" count is superseded (nine); base §6.3.1's caption capacity is restated with a binding budget; cloud consent is declared *session state*, ended by Clear, with base §11.3's removal list untouched; `accessibilityLanguage` is corrected to `NSAttributedString.Key.accessibilitySpeechLanguage`. | §0.3, §3.7, §9.1, §10.1 |

### 0.3 Clause map against v1.1.1

**Added** (no base clause covers it): §1.1 axes `config`/`broker`/`consent`/`local`; §1.3 gate chain steps 4–7; §1.4 egress rule; §1.6 caption budget and overflow; §2 `C-ENTRY` and the broker row; §3 consent sheet, Privacy block and revocation alert; §5 states `B01`–`B07` (with `B05c` appended after `B05b`), `F8`; §6.2 broker code mapping; §7.2 cloud playback; §8 `T37`–`T70`; §9 new-surface accessibility; §10.2–§10.5 deck additions.

**Extended** (base text stands, gains rules here): base §6.3.1 disabled-dock caption → §1.6 (fragment table extended from four to eight values, five simultaneous, budget binds); base §7.1 rationale → §4.1 (microphone-only body); base §12.1–§12.7 accessibility → §9 (new surfaces, six anchors); base §17 copy deck → §10 (closed deck, residue rule); base §15 transitions → §8 (`T35`'s recompute set grows from five to nine variables, `T36` from ranks 1–3 to ranks 1–7); base §9.4 stale results → §3.6/§5.5 (revocation is a **new** stale trigger; this is why §9.4 is *extended*, not retained as-is); base §10 Settings → §2/§3.9 (**nine** rows, superseding the "seven rows, no dead controls" count and adding the two service rows); base §11.2 generated disclosure → §3.2/§3.7 (inputs `broker.owner`, `speech.processor`, `mt.processor`, `region`).

**Superseded** (name the clause, do not implement the old text): base §4.5 reason vocabulary closed at seven → **ten** (§6.4); base §6.3.1 "never ellipsises, every blocker on one line" → counted overflow with a binding budget (§1.6); base §8.10 rules 1–6 "kept verbatim" → **rules 1–3 and 5–6 verbatim, rule 4's rank range 1–3 → 1–7 (three rank-7 values), rule 7's recompute set 5 → 9**; base §8.10 rule 4 "ranks 1–3" → ranks 1–7; base §12.3 `accessibilityLanguage` → `NSAttributedString.Key.accessibilitySpeechLanguage` (behaviour unchanged); base §17.4 `action.openSettings` is **not** reused for app Settings; base §0.1's N8 citation `base §9.4` → `base §6.7` + `base §8.10 rule 5`; the delta v1.0 clauses named in Appendix A (`Δ §2.2 corollary 2`, `Δ §2.4` fragment table, `Δ §6.1`/`§6.5` `B05b` for `cloud.*`, `Δ §6.4` `Broker not set up`, `Δ §7.4` slot `broker.setup.check`, `Δ §8.2 T47/T49/T50`, `Δ §10.2` pairing of owner-admin surfaces).

**Retained untouched** (do not re-open): base §2.1 `D1`–`D13` product decisions except where listed; base §3 turn lifecycle; base §4 turn states; base §5 surfaces; base §6 components other than the caption; base §7 microphone permission *behaviour* (copy changes); base §13 layout and responsive rules; base §14 tokens, colours, contrast literals and motion; base §16 fixtures for the base switches; base §18 architecture dependencies; `T1`–`T36` except `T1`, `T2`, `T23`, `T27`, `T35`, `T36` as narrowed in §8.1. `T18` stays retired.

### 0.4 Disposition register — every v1.0 open item, closed

One row per item carried in from the four inputs and from QA/QC. Nothing in this table is "pending"; where an item is answered by a clause, the clause is named.

| Item | Disposition |
|---|---|
| `DG-01` | **Closed** — eight ranks, microphone second, `E1b` last, rank 7 with three mutually exclusive values (§1.5). |
| `DG-02` | **Closed** — four caption fragments plus `Service unavailable`, counted overflow, one line budget per size class, five simultaneous (§1.6, §10.5). |
| `DG-03` | **Closed** — one `Private broker` row, one pushed `C-ENTRY`, `Clear` behind a system alert, no `broker.setup.check` (§2). |
| `DG-04` | **Closed** — `Set up`/`Not set up`, `Saved — not verified yet.`, `Verified %@.`, `Not available`; `Verified` only from a real authenticated exchange (§2.5). |
| `DG-05` | **Closed** — title, three disclosure rows, conditional voice row, affirm, decline; lead carries the English first mention; retention row rewritten (§3.2, §3.7). |
| `DG-06` | **Closed** — revocation alert, destructive action never the default, body *"Nothing new will be sent. What was already sent can’t be recalled."*, neutral `F8`, late result discarded silently (§3.6, §5.2). |
| `DG-07` | **Closed** — `F8-consent-off` neutral card, `Not translated · Cloud translation is off`, one `Retry` (§5.2, §10.2). |
| `DG-08` | **Closed at ten** — `Service not set up` withdrawn; `Cloud translation is off` keeps `F8` (§6.4). |
| `DG-09` | **Closed** — field label `Token`, value `Empty`/`Entered`, no count, no reveal (§2.7). |
| `DG-10` | **Closed** — `Play with Azure voice`, `card.noVoice` footer, `Try again` on `F2-cloud`, one conjunction, one recovery control (§7). |
| `DG-11` | **Closed** — rationale body and `infoPlist.micUsage` carry microphone use only; no processing claim (§4.1). |
| `DG-12` | **Closed** — no probe; `Try again` on `B05b` is a transport attempt that cannot set `C` or `Verified` (§2.6). |
| `DG-13` | **Closed** — one action per banner; `Review` on `B04a`/`B04b`; `Open Settings` on `B01`, `B02`, `B05c`; never on `B05b` (§5.2). |
| `DG-14` | **Closed and extended** — one shared `banner.paused.paired` sentence for `B01`, `B02`, `B05c`; it names no token, no broker, no vendor (§10.3). |
| `DG-15` | **Closed** — Privacy status line + the sheet's own rows + exactly one action; storage and retention split three ways (§3.5, §3.7). |
| `DG-16` | **Closed** — focus lands on the card's status line (container as fallback); revocation lands on the Privacy status line, not a card or the dock (§9.3). |
| `F1` | **Closed** — one budget table 2/2/3/4; the six-line sentence is retired (§1.6). |
| `F2` | **Closed** — §0.3 states the rule 4 rank range 1–7 and rule 7's nine-variable recompute. |
| `F3` | **Closed** — `T49` now splits `B05b` (connect/DNS/TLS/timeout) from `B05c` (`cloud.*`, provider credentials) and keeps card-level `F1` for `mt.transient_retry_exhausted` / `*.provider_unavailable` (§8.2). |
| `F4` | **Closed** — one eligibility conjunction used in the matrix, the playback clause, the copy and the fixtures (§7.2). |
| `F5` | **Closed** — §0.3 moves §9.4 and the Offline row to *Extended* and drops `T27` from the narrowed list. |
| `F6` | **Closed by `B05c`** (§5.2). |
| `F7` | **Closed** — the reason is withdrawn, not given a producer (§6.4). |
| `QC-01` | **Closed** — one caption order, microphone second, rank-7 value set named (§1.6). |
| `QC-02` | **Closed** — five fragments, with the truth condition written down (§1.6). |
| `QC-03` | **Closed** — `broker = reachable` is inside the conjunction, and `reachable` excludes both provider values (§7.2). |
| `QC-04` | **Closed** — `B05c` exists with trigger, copy, action, focus, announcement, result (§5.2). |
| `QC-05` | **Closed** — revocation keeps the user on Privacy and focuses the status line (§3.6). |
| `QC-06` | **Closed** — the §12 digest row in the matrix is superseded; this document carries no self-digest table, and Appendix A carries one row per source section. |
| `QC-07` | **Closed** — HU/DE appears on the paired surfaces listed in §10.3 **plus** the four unchanged baseline paired rows (`B05a`, microphone denied, microphone restricted, the clear alert). |
| `QC-08` | **Closed** — English first mention in the consent lead, generated from the same contract slots as `privacy.data.body` (§3.2). |
| `QC-09` | **Closed** — reason withdrawn (§6.4). |
| `QC-10` | **Closed** — five literal classes keyed or ruled out; `P1` dismissal has its row and its announcement (§4.4, §9.2, §10.9). |
| Comment 239 — `B04b`'s obsolete `F3` and off-screen focus | **Closed** — `F8` + alert + Privacy focus (§3.6). |
| Comment 239 — `B05b` trigger omits the answered-but-disabled case | **Closed** — `B05c` (§5.2). |
| Comment 239 — `B07`/`B03` need coexisting-gate qualification | **Closed** — recompute is the only writer (§1.5, §5.2). |
| Comment 239 — `T02a`/`T02b` lack the full complementary gate | **Closed** — one conjunction (§7.2). |
| Comment 239 — matrix `§11.3` TR-05 residue and the `P1` dismiss path | **Closed** — five classes (§10.9, §9.2). |
| Comment 239 — `B06-r` uses `No connection` for loss while listening | **Closed** — `Connection lost while listening`; `No connection` is `F1-failed` only (§6.4). |
| Comment 239 — the raw TLS probe and the one conditional rule | **Closed** — no probe at all (§2.6). |
| Comment 239 — "nothing is kept after the turn" vs session cards | **Closed** — three layers (§3.7). |
| Comment 239 — unconditional dock enable on `T53`/`T63` | **Closed** — recompute (§1.5, §8.2). |
| Comment 239 — `T44`/`T56` never establish the active revocation path | **Closed** — the control, the alert, the focus and the result (§3.6, §8.2). |
| Comment 239 — delta v1.0 §4.6 late-arrival copy vs silent discard | **Closed** — the ruling body stands; "may already have been processed" is not adopted either (§3.6). |
| Comment 239 — no-voice line vs one recovery control | **Closed** — explanatory text vs control (§7.2). |
| Comment 239 — AX5 budget and the five-fragment maximum | **Closed** (§1.6). |
| Comment 239 — notes still treat the DG/HOLD set as pending | **Closed** — repinned notes, every `DG`/HOLD marked closed (§10.1 of the notes). |
| Comment 239 — release-language `ship-blocked` shorthand | **Closed** — replaced by copy-readiness language everywhere (§0.5). |
| Baseline carry-forward `t_38020e76` items 1–6 | **Closed** — N8 citation, base §4.5 closure, base §10 row count, base §6.3.1 capacity, session boundary of consent, `accessibilitySpeechLanguage` (§0.2 item 14). |
| Desk QC `t_8c395a8d` findings `F-01`–`F-12` (v1.1 packet) | **Closed** — one row per finding in §0.6, each with its v1.1 location, the cause and the clause that now answers it; `F-01` and `F-02` add one superseded base §17.5 row each (§10.1, §10.8), and the manifest carries them in its disposition register. The gate itself is **not** satisfied by this recut: it is re-reviewed in `t_8c395a8d`. |

### 0.5 Language this document does not use

No clause, table cell or string in this packet is a release statement. Copy-readiness is described as "the deck is closed for this scope", never as "ship-ready". "Verified" is a UI status meaning *the broker answered one authenticated request*, never a claim about this design. "Documented, not published" is the only description of the tailnet origin (§13).

### 0.6 What v1.2 changes against v1.1 — the twelve desk-QC findings

The v1.1 packet was reviewed independently by `t_8c395a8d` and returned as **REWORK**: two blocking deck-closure defects and ten factual or consistency defects, with the normative substance, the matrix, the `B05b`/`B05c` split, the probe withdrawal and the audit facts explicitly passed. v1.2 answers each finding at the clause it names. No design decision changes, no state is added, no error code is added and no string is reworded — the only two string-level changes are the two superseded base rows of `F-01`/`F-02`, and both were already ordered by v1.1.

| # | Finding in v1.1 | v1.1 location | What v1.2 does | v1.2 location |
|---|---|---|---|---|
| `F-01` | `infoPlist.micUsage` was mandated but never issued, while base §17.5 stayed "retained verbatim" | §4.1 (`:478`), §10.1 (`:886`, `:898`) | the keyed English string is issued — `Híd uses the microphone only while you hold a turn.`, microphone use only, no processing claim — and the base §17.5 wording is declared **superseded** and tombstoned | §4.1, §10.1, §10.2, §10.8 |
| `F-02` | base `privacy.storage.body` had no disposition and restated `privacy.storage.turns` | base §17.5, packet §3.5 (`:417`) | declared **superseded by `privacy.storage.turns`**: the credential layer is `privacy.storage.token`, the block label `privacy.storage.title` is retained, and the Clear/close boundary already lives in §3.7 — registered in the deck and in the manifest | §3.5, §3.7, §10.1, §10.8 |
| `F-03` | an unescaped pipe character inside the `T47` cell made a 7-cell row in a 6-column table | §8.2 (`:713`) | the cell now reads "resolving `broker` to `reachable` or `unreachable` only" — no pipe character at all — and the table check is re-run: every table consistent | §8.2, §12.3 #8 |
| `F-04` | the overflow example showed two fragments and `+ 1 more` for four true blockers | §10.5 (`:1067`) vs §1.6 (`:252`) | the example now follows the rule it illustrates: the highest-ranked fragment alone plus the number **not shown** (`Microphone off + 3 more`) | §10.5 |
| `F-05` | §2.7 banned a "paste your token" instruction while the deck ships `Paste or type the token` | §2.7 (`:363`) vs §10.2 (`:959`) | the rule is stated as what it means: paste is one of two offered options, nothing **requires** the clipboard, there is no paste-only instruction and no clipboard read; the string is unchanged | §2.7 |
| `F-06` | "`Not now` lives only on `C1`" — `C1` is the credential state, not a surface | §1.5 rule 6 (`:217`) | the consent sheet is named by its own state, `CN1`, and the collision is called out | §1.5 |
| `F-07` | `B05c` cited `settings.service.broker.subline.verified` although its gate admits `config = C1` | §5.2 `B05c` (`:517`) vs §2.5 (`:336`) | the subline is cited **by `config`** — `subline.saved` for `C1`, `subline.verified` for `C2` — with the detail line unchanged | §5.2 |
| `F-08` | the "forbidden list, case-insensitive, whole-word, 0 hits" claim was not reproducible: `Verified` ×3 and `Error` ×1 sit in issued strings | §12.3 #5 (`:1238`), §10.7 | the list's **scope** is stated (configuration/connection claims and titles; `Verified` only from an authenticated exchange or inside its negation, `Error` never as a title), the four sanctioned strings are named, and the check is re-run and reported with its counts | §10.7, §12.3 #5 |
| `F-09` | §10.8 has 21 rows; the manifest and the card metadata said 19 | §10.8 (`:1089`–`:1113`) | the row count is stated in the table's lead-in and corrected in the manifest; with the two rows added by `F-01`/`F-02` the table now carries **23** | §10.8, manifest §4 |
| `F-10` | "eight ranks, four with a split" — the table shows three ranks with a split (2, 5, 7) | §1.5 heading (`:193`) | the heading reads "eight ranks, **three** with a split" | §1.5 |
| `F-11` | §12.2 mis-pinned the audit: the capture is at HEAD `49b0c567…` (deployed code `28bc68f9…`), not at the later docs commit | §12.2 (`:1212`) vs `evidence-hosting-audit.txt:3` | the capture is pinned to the audit's own HEAD; `9918505d…` is labelled as the **docs** commit and used only as the ADR-002 pin | §12.2, §13.1 |
| `F-12` | attachment ids were wrong: audit is att. 259, handoff 258, patches 260–261, and the manifest listed three files as "att. 258" | front matter (`:12`), §12.2 (`:1212`), manifest §2 | every id is re-read from the board's attachment table and corrected in the delta, the notes and the manifest | front matter, §12.2, manifest §2 |

---

## 1. The model

### 1.1 Axes, never collapsed

| Axis | Values | Set by | Independence |
|---|---|---|---|
| `pair` | `available` · `unavailable` | pair signal | blocks every path; rank 1 |
| `mic` | `undetermined` · `granted` · `denied` · `restricted` | iOS only | never inferred from `consent`; a grant is not authority to send |
| `config` | `C0` unconfigured · `C1` saved, unverified · `C2` verified · `C3` rejected · `C5` transient write failure (UI-only) | Settings and broker responses | `C1` is not `C2`; a save never produces `C2` |
| `broker` | `unknown` · `reachable` · `unreachable` · `serviceNotEnabled` · `providerAuthFailed` | transport result, or an authenticated response for the last two | never a credential state; never produces `C3` |
| `consent` | `CN0` not asked · `CN1` sheet open · `CN2` granted · `CN3` declined · `CN4` revoked | consent sheet, Privacy control, Clear, cold start | session authority, **not** a Setting and **not** a permission |
| `network` | `online` · `offline` · `degraded` | reachability | independent of `broker` |
| `local.mt` | `unbuilt` · `unverified` · `verified` | build-time check | `unverified` behaves exactly as `unbuilt` (fail closed) |
| `local.voice(target)` | `exact` · `missing` · `unchecked` | `AVSpeechSynthesisVoice(language:)` exact match only | `de-AT` is `missing` for `de-DE` |

Five invariants, each independently testable (base §2.1 plus this extension):

1. **No axis is derived from another.** A presentation flag is never the source of truth for a second axis.
2. **`config` and `credential` are one axis** (`C0` ⊥ `C3`); `broker` is a different axis — that is what makes the caption maximum five (§1.6).
3. **`broker` may be learned only two ways**: a transport result (→ `reachable`/`unreachable`) or an authenticated response (→ `serviceNotEnabled`/`providerAuthFailed`). There is no third, pre-turn, content-free, credential-carrying call in the contract (§13.4), so the two provider values are learned *from a real request*.
4. **`consent` is session state.** It survives backgrounding and app-switcher return; it is dropped by Clear, by cold start and by a companion change. It is not stored in the Keychain, not a Settings switch, and not a preference.
5. **`mic` and `consent` are never each other's evidence.** The OS grant does not raise the sheet; the sheet does not raise the OS prompt; neither starts a turn.

### 1.2 What this build can and cannot do — stated once

| Capability | This build | Consequence in copy and UI |
|---|---|---|
| Cloud ASR + MT through the owner's broker | **The only translation path.** | No fallback path exists in the UI. |
| On-device ASR/MT | Not built or not verified → `L01`. | `Type instead` is absent everywhere; the Offline row is a non-actionable status row reading `Not available`; no pack, no download, no "works offline". |
| Exact-locale local TTS (`hu-HU`, `de-DE`) | Used whenever present. | Playback of an existing card needs neither consent nor network. |
| Azure realtime TTS | Only by an explicit tap, only for the **final translated text**, only when the exact local voice is missing **and** all four gates hold. | `T02a` when the conjunction holds, `T02b` otherwise. Never autoplay. |
| Offline translation | Does not exist. | Nothing may promise it; a language tap while offline renders `B05a`. |

### 1.3 The chain that runs on every talk tap

Evaluated synchronously, in this order, before the microphone opens. The first blocking condition determines the rendered state; all true conditions still appear in the dock caption.

```
onTalkTap(speaker):
 1  pair == unavailable ................. F5 banner, dock disabled            [base T27]
 2  mic == denied|restricted ............ E1 banner, dock disabled            [base T3]
 3  mic == undetermined ................. P1 rationale → P2 system prompt     [base T2, narrowed]
                                          on Allow → re-enter at 4, never capture here
 4  config == C0 | C3 .................. B01 / B02 banner, dock disabled     [new]
 5  consent == CN0 | CN3 | CN4 .......... CN-SHEET (CN0 only) / no capture    [new]
 6  network == offline | degraded ....... B05a banner, dock disabled          [base T23]
 7  broker == unreachable ............... B05b banner, dock disabled          [new]
    broker == serviceNotEnabled |
              providerAuthFailed ........ B05c banner, dock ENABLED           [new]
 8  otherwise ........................... S2 capture                          [base T1]
```

Three properties are normative:

1. **No capture before step 8.** Steps 1–7 must not open the microphone, open the broker socket, or send a byte.
2. **Granting is not starting.** Step 3's `Allow` re-enters the chain; if steps 4–7 block, the result is idle plus that state, with nothing captured and no request made.
3. **Chain order equals banner order.** §1.3 and §1.5 are the same list; there is no case where the chain blocks on X while the banner explains Y.

Note on step 5: from Conversation a tap can only reach it with `CN0`. When `CN3`/`CN4` hold, the dock is already disabled by `B04`, so the sheet is reached only through the banner's `Review` or Privacy's `Turn on`. The step exists so the rule is total.

### 1.4 Egress rule

> **No conversation content leaves this device unless `config ∈ {C1, C2}` ∧ `consent = CN2` ∧ `network = online`.**

Corollaries:

1. Opening the consent sheet opens no socket, sends no probe, performs no pre-warm.
2. Before the first grant the app makes **no broker request at all**, content-free or not. (v1.0's `Check connection` exception is withdrawn — §2.6.)
3. After revocation the socket closes, queued frames are dropped, and no request of any kind is made — including a probe.
4. The bearer is not conversation content; audio frames, partial transcripts, final source text, translated text and TTS request bodies all are.
5. A cloud TTS request carries the **final translated text only**.

### 1.5 One banner slot — eight ranks, three with a split

Still exactly one banner, replace-never-stack, atomic hand-off with no empty frame. Order: **capability → authority → installation → decision → transport**.

| Rank | State | Variant | True when | Actions |
|---|---|---|---|---|
| 1 | `F5-pair-unavailable` | danger | pair signal unavailable | `Check again`, `Settings` |
| 2 | `E1-mic-denied` / `E1-mic-restricted` | danger | record permission denied or restricted | `Open iOS Settings`, `Not now` (none when restricted) |
| 3 | `B01-config-missing` | warn | `C0` | `Open Settings` |
| 4 | `B02-credential-rejected` | danger | `C3` | `Open Settings` |
| 5 | `B04a` declined / `B04b` revoked | warn | `CN3` / `CN4` | `Review` |
| 6 | `B05a-offline` | warn | `network == offline` or `degraded` | `Try again` |
| 7 | `B05b-broker-unreachable` | warn | online, connect/DNS/TLS/connect-timeout/ingress-5xx failure | `Try again` |
| 7 | `B05c-service-unavailable` | warn | online, broker answered `cloud.disabled` / `cloud.not_configured` / `asr.unauthorized` / `mt.unauthorized` / `tts.unauthorized` | `Open Settings` |
| 8 | `E1b-mic-granted` | info | the grant just landed | none (degrades to toast when ranks 1–7 are true) |
| 9 | — | none | nothing wrong | — |

Rules:

1. **Exactly one banner renders** — the highest-ranked true condition. Lower ranks never stack.
2. **Nothing is hidden**: the disabled dock caption names every true blocker in this same order (§1.6).
3. **Hand-off is atomic**: when the top condition clears, the next true banner renders in the same frame — no empty slot, no list re-animation, no scroll jump.
4. **Good news never displaces a blocker**: `E1b` is a 4 s confirmation; with ranks 1–7 true no info banner is drawn, but the toast and the announcement still fire. (Rank range 1–7, extended from base 1–3.)
5. **Toasts are an overlay**, not a banner; their bottom edge stays 6 pt above the dock's top edge (N8 — base §6.7 and base §8.10 rule 5; **not** base §9.4).
6. **No banner is user-dismissable** except through its own action. `Not now` lives only on the consent sheet while it is open (`CN1`), on `P1` and on `E1-mic-denied` — `CN1` is the consent state, **not** the credential state `C1`; the two ids differ by one letter and mean unrelated things (§1.1).
7. **The banner is a rendering, never state.** It is recomputed on any change of `pair`, `mic`, `config`, `credential`, `consent`, `network`, `broker`, `local` and on `sceneDidBecomeActive` — **nine** variables (base had five).
8. **A transition never writes "enabled".** After a grant (`T53`), a reconnect (`T63`) or a foreground return (`T69`), the dock is enabled **iff no rank is true** — the same recompute as any other frame.

Why rank 7 splits: `B05b` is re-checkable locally (a transport attempt can clear it), so it may disable the dock and offer that attempt. `B05c` is a condition the app has only been *told* about; disabling the dock would leave the owner fixing the server while the phone still cannot try, so `B05c` keeps the dock enabled and offers diagnosis instead (§5.2, `B05c`).

### 1.6 Disabled-dock caption

Unchanged from base §6.3.1: one caption line, 11.5 pt / 15 pt, `--inkSecondary`, centred, 6 pt below the button row, inside the dock's 16 pt side padding, above the home-indicator area, never ellipsised, never scrollable, part of the dock's accessibility summary and not a separate focus stop.

**Fragment vocabulary (closed, in rank order):**

| Rank | Blocker | Fragment | Key |
|---|---|---|---|
| 1 | pair unavailable | `Pair unavailable` | `dock.caption.pair` (base) |
| 2 | microphone denied | `Microphone off` | `dock.caption.micOff` (base) |
| 2 | microphone restricted | `Microphone restricted` | `dock.caption.micRestricted` (base) |
| 3 | `C0` | `Not set up` | `dock.caption.brokerMissing` |
| 4 | `C3` | `Token rejected` | `dock.caption.tokenRejected` |
| 5 | `CN3`/`CN4` | `Cloud off` | `dock.caption.consentOff` |
| 6 | offline / degraded | `Offline` | `dock.caption.offline` (base) |
| 7 | `broker = unreachable` | `Service unreachable` | `dock.caption.brokerUnreachable` |
| 7 | `broker = serviceNotEnabled` / `providerAuthFailed` | `Service unavailable` | `dock.caption.serviceUnavailable` |

**Maximum: five, and here is why it holds.** `C0` ⊥ `C3` (one `config` value). The broker axis renders **only while `network = online`** — that is the normative truth condition that makes `Offline` and a broker fragment mutually exclusive. `B05b` ⊥ `B05c` (one broker value). `E1b` never enters the caption. So the worst case is pair + one microphone value + (`C0` **or** `C3`) + consent + (`Offline` **or** one broker value) = **5**.

**Line budget, per size class — never a smaller type size:**

| Size class | Caption type | Caption line budget | Dock growth |
|---|---|---|---|
| Base | 11.5 / 15 | 2 lines | 15 pt per line |
| AX1–AX2 | platform ramp | 2 lines | line height |
| AX3–AX4 | 14.5 / 20 | 3 lines | 20 pt per line |
| AX5 | 17 / 22 | 4 lines | 22 pt per line |

**Overflow — counted, never silent.** When the full list does not fit the budget, the caption renders the highest-ranked fragment exactly as it renders alone, plus `dock.caption.overflow` = `%1$@ + %2$d more`, where `%2$d` is **the number of true blockers not shown** — never the total, never `0`, never a count that includes the one displayed. No ellipsis, no mid-word truncation, no smaller type, no scrolling. The accessibility summary and each talk button's value always name **all** true fragments, uncollapsed.

**Retired:** the `45 % of screen height` cap, "the caption renders at the AX3 size", "may grow to six lines (≈ 90 pt)", "at most six fragments", and every "six fragments" screenshot requirement. The caption is the *label*; the banner explains.

**Two states side by side, for the implementer:**

| | `disabled` dock | `enabled` dock + `B05c` |
|---|---|---|
| Caption | one line, all true fragments, counted overflow | **none** |
| Talk buttons | disabled, value `Unavailable, %@` | enabled |
| Banner action | the rank's own action | `Open Settings` (diagnosis) |

### 1.7 What is never automatic

| Event | Never happens |
|---|---|
| network returns / broker becomes reachable | resend a failed turn, retry it, replay TTS, re-arm the microphone, open the consent sheet |
| iOS microphone granted | start capture, open the socket, present the consent sheet |
| cloud consent granted | start capture, send anything, open a socket |
| broker settings saved | probe the broker, claim a connection, imply a working service |
| credential rejected | retry automatically, re-attest, refresh, clear the stored token |
| 5xx / timeout / TLS failure / `cloud.*` | mark the token rejected, change `C`, surface `B02` |
| app returns to foreground | capture, or present a gate the user did not ask for |
| consent declined | re-present the sheet without a user action |
| consent revoked | send anything new, claim a sent turn was deleted or recalled |
| playback stops or fails | switch engines, resend, autoplay the other path |
| any of the above while offline | buffer a turn, an audio frame or a text for later transmission |

---

## 2. Settings › Translation service and `C-ENTRY`

### 2.1 Placement and inventory

`SET-1` order: Conversation · Audio · Microphone · **Translation service** · Offline · Privacy · About. Row count **7 → 9**: the new section carries two independent rows.

| Section | Row | Trailing | Subline |
|---|---|---|---|
| Translation service | `Private broker` | pill `Set up` / `Not set up` + chevron | `Saved — not verified yet.` · `Verified %@.` · `The broker rejected the token. Replace it.` · `Not reachable.` · `Speech and text can’t be sent until the broker is set up.` · plus one detail line when `broker ≠ unknown` |
| Translation service | `Cloud translation` | pill `On` / `Off` + chevron | `This conversation only. Both people must agree.` · `Off for this conversation.` |
| Offline | `On-device Hungarian ↔ German` | pill `Not available`, **no chevron** | `Not available in this build. Speech and text need a connection.` |

Rules: the two rows are independent (`Private broker` never reflects `consent`; `Cloud translation` shows `On` only for `CN2` and never reflects `config`). Neither is a switch — a switch would imply a persistent preference; consent is per session and configuration is capability. `Microphone access` keeps base behaviour (opens iOS Settings when off) and must not open `C-ENTRY`. `Cloud translation` pushes Privacy, where the disclosure lives.

### 2.2 `C-ENTRY` (pushed screen, not a sheet)

Traversal and layout: back chevron (44 × 44) → title `Private broker` → `Address` label → address field → `Token` label → token field → footer → `Save` → `Clear`. Page margin 16 pt; content column 358 pt (288 pt at 320 pt width). `Address` is `.keyboardType(.URL)`, no autocapitalisation, no autocorrect, non-secret and shown again on re-entry. `Token` is a single-line `SecureField`, 44 pt, **no reveal control, no character counter**, `textContentType` unset, `.privacySensitive()`. `Clear` renders only when `config ∈ {C1, C2, C3}`, as a 44 pt danger text button. Cancel is the back chevron — no separate button, no dead control. `Save` sits above the keyboard with a 12 pt gap; the group scrolls, the action bar does not.

Field rules: the address is visibly normalised (trim; a bare host is completed to `https://<host>` **before** the save attempt, so the owner sees the resolved origin before committing). Accepted: `https` scheme, non-empty host, optional port, optional path prefix, no query, no fragment, no user-info. Rejected inline: `http://`, any other scheme, missing host, embedded credentials, query, fragment — and the rejection error must not echo the entered value.

### 2.3 Storage: one item, device-only, write-only

| Property | Requirement |
|---|---|
| Item | one atomic generic-password Keychain item carrying **origin and token together** — service `hu.hid.broker`, account `default` |
| Accessibility | `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, `kSecAttrSynchronizable = false` |
| Write | one atomic write per save; a failed write leaves the previous item byte-identical (`C5`, inline error, `config` unchanged) |
| Replace | one atomic swap; `C2 → C1` on any change of either field — verification is never inherited |
| Clear | deletes the item behind a system alert; no server-side revocation claim is ever made; `config → C0` |
| Empty token field | an empty field with a stored item **keeps** the item (`Save` after an address edit reuses it) |
| Read path | the UI never reads the secret back: no value, no prefix, no last character, no length, no dots-in-place |
| Not stored | no defaults, no file, no bundle, no build setting, no CI variable, no fixture, no commit, no log, no analytics, no diagnostics export, no crash metadata, no URL, no redirect header |

### 2.4 Save, replace, clear, cancel, failure

| Transition | What happens on screen | What is written | What is never claimed |
|---|---|---|---|
| `Save`, valid, write ok | returns to `SET-1`; pill `Set up`; subline `Saved — not verified yet.` | one atomic item | no probe, no socket, no `Verified` |
| `Save`, invalid address | inline error under the address; field keeps focus; error announced once | nothing | nothing about the broker |
| `Save`, no token and none stored | inline error under the token field | nothing | — |
| `Save`, Keychain error | inline danger line; `C` unchanged; token draft kept for a retry | nothing | that the settings were saved |
| first character typed with a token stored | primary action becomes `Replace token`; input masks | — | — |
| `Replace token` / `Save` after a new token | as a save; `C2 → C1` | atomic swap | that the new token works |
| `Clear` → confirm | pill `Not set up`; `B01` applies | item deleted | that the token was revoked at the broker |
| back / swipe | returns to `SET-1` | nothing | — |
| `scenePhase != .active` | token draft cleared, keyboard dismissed, screen covered on return | nothing | — |

**No toast on a pushed screen.** The toast band is measured from the dock (capsule bottom = dock top − 6 pt) and therefore exists only where a dock exists — Conversation. On `SET-1`, Privacy and `C-ENTRY` the confirmation is the row that changes plus exactly one announcement (`a11y.announce.brokerSaved`). `T38`'s `Broker settings saved` toast is withdrawn, not relocated.

### 2.5 Status vocabulary — what a save may and may not say

| `config` | Pill | Subline | Meaning |
|---|---|---|---|
| `C0` | `Not set up` | `Speech and text can’t be sent until the broker is set up.` | no item |
| `C1` | `Set up` | `Saved — not verified yet.` | item present, no authenticated response observed |
| `C2` | `Set up` | `Verified %@.` (device time format) | the broker answered at least one **authenticated** request |
| `C3` | `Set up` (unchanged) | `The broker rejected the token. Replace it.` — danger ink, carried by the word | a credential code arrived (§6.2) |
| `C5` | unchanged | inline danger line inside `C-ENTRY` only | transient write failure; nothing persisted |

`Verified` is reachable **only** from a real authenticated exchange — a turn, a translation or a synthesis. Never from a save, a retry, a network return, a foreground return or a host health line. There is no health pill, no `Connected`, no checkmark, no green dot anywhere in Settings.

`broker` renders as a **separate, second line** of the same row whenever it is not `unknown`, and never changes the pill: `Not reachable.` · `Cloud speech is not enabled on the broker.` · `The broker’s provider credentials were rejected.` · `Last error: Service unavailable.`

### 2.6 `Try again` on `B05b` — a transport attempt, not a check

`Try again` re-attempts the transport and nothing else: one `NWConnection` TCP + TLS handshake to the saved host and port, cancelled the instant the secure connection is `.ready`, 5 s timeout, **no application bytes, no HTTP request, no bearer, no turn id, no conversation identifier**. Its only effect is `broker` → `reachable` or `unreachable`. It never sets `C`, never renders `Verified`, never produces a credential banner, and never sends content.

**`Check connection` does not exist.** The contract offers no protected, content-free call that could stand in for a credential check: `/v1/healthz` is unauthenticated and reports mode, provider names and caps — it proves nothing about the saved token and nothing about the next request — the two minting endpoints are closed (`503 auth.attest_unavailable`), and the remaining routes (`POST /v1/translate`, `POST /v1/synthesize`, the WSS turn) are content-bearing; `/openapi.json` is 404. The slot `broker.setup.check`, the bearer-carrying probe, the "a probe may set `C3`" reading, `T47` and `T50` are **withdrawn**. A host that answers `/v1/healthz` with `status: ok` is not evidence of a verified token, of configured providers, or of iPhone reachability (§13.2).

### 2.7 The token field (testable)

| Property | Required value |
|---|---|
| Field | `UITextField`-backed, `isSecureTextEntry = true` — characters render as dots; screen captures show dots |
| Autocorrection / capitalisation / spelling | off, off, off; `keyboardType = .asciiCapable`; `textContentType` **not set** (no password-manager sync) |
| Accessibility label | `Token` (`a11y.token.label`) |
| Accessibility value | `Empty` / `Entered` — **never** a character count, never a length, never a prefix |
| Announcements | none while typing; nothing that contains any part of the token |
| After save | field cleared immediately, screen closes, row reads `Saved`, one announcement `Access token saved` is **not** used — the announcement is `a11y.announce.brokerSaved` |
| Re-open with a token | field empty, placeholder `Token saved`; never prefilled, never dots-in-place |
| Screenshots / app switcher | while `C-ENTRY` is up, a neutral cover view attaches on `willResignActive`; the whole screen is `.privacySensitive()`; if a build does not blank the field while the keyboard or paste UI is up, an opaque cover over the field is mandatory |
| Clipboard | paste is allowed and offered as one of two options — the placeholder reads `Paste or type the token`, which offers the clipboard and does not demand it; **nothing requires it**. No copy action, no paste-only instruction, no clipboard read on open |
| Diagnostics | never logged, never in crash metadata, never in `print`, `os_log` or analytics. The Keychain item is the only store |
| ATS | base configuration retained: no exception domain, no `NSAllowsArbitraryLoads` relaxation, no plaintext fallback. `http://` is refused at input and cannot be stored |

---

## 3. Cloud consent

### 3.1 When the sheet appears

Exactly three entries, never automatic:

1. a talk tap while `consent = CN0` **and gates 1–4 pass**;
2. `Review` on `B04a` / `B04b`;
3. `Turn on` in Privacy.

Never at launch, on foreground, after an OS grant, on a reconnect, on a save, or by itself after a decline. Opening the sheet starts nothing: no socket, no probe, no pre-warm, no permission re-check that could raise the iOS prompt.

`B03` (`CN0`) is deliberately invisible: before the first request the user has done nothing wrong, and a banner at that moment would read as an error. `B03` renders **only** when gates 1–4 pass; the dock is enabled because they do, not because consent is undecided.

### 3.2 The sheet

Bottom sheet, base §6.7 geometry, same component as the microphone rationale. Traversal equals visual order: title → lead → HU row → DE row → HU → DE → HU → DE (three disclosure rows, each two elements, HU first) → conditional voice row → affirm → decline.

| Element | Copy |
|---|---|
| Title | `consent.title` = `Cloud translation for this conversation` |
| Lead | `consent.lead` = `Both of you must agree. Until you do, nothing leaves this iPhone. After that, speech and text go through the owner’s private broker to Microsoft Azure Speech and Translator in Europe.` |
| Row 1 — what leaves | `consent.sheet.row.leaves` (paired) |
| Row 2 — who processes it, and where | `consent.sheet.row.processors` (paired) |
| Row 3 — what is kept | `consent.sheet.row.retention` (paired) |
| Conditional row — voice | `consent.sheet.row.voice` (paired), rendered **only** when the exact target voice is missing |
| Affirm | `consent.agree` = `Both of us agree — turn on` (50 pt) |
| Decline | `action.notNow` = `Not now` (50 pt) |

The lead carries the **English first mention** of the owner's private broker, Microsoft Azure Speech and Translator, and Europe: the disclosure itself is paired for the companion, so an English-reading owner would otherwise meet "who processes it" for the first time on Privacy. The first two sentences are the v1.0 candidate verbatim (both must agree; nothing leaves until then); the third is generated from the same contract slots as `privacy.data.body`. 183 characters — ≈ 4.0 lines at 12.5 pt in a 288 pt column; the body scrolls, the actions stay fixed and visible.

Rules: no switch, no checkbox, no preselected value, no countdown, no default. Both actions are always visible without scrolling, at the same 50 pt height. `Not now` is a first-class path, not an error.

### 3.3 Decline and dismissal

`Not now`, the scrim, the grabber drag and the escape gesture all produce `CN3` and the identical `B04a` presentation, announced once as `Cloud translation not turned on.` A dismissal is **not** "ask me later": nothing is remembered and nothing re-prompts by itself. Declining must never imply that the companion disagreed — `Disagree` is a forbidden string.

### 3.4 Grant

The affirm sets `CN2`, closes the sheet, enables the dock (iff no rank is true), fires the 4 s toast `Cloud translation is on — tap a language to speak` and one announcement, and **starts nothing**: no turn, no socket, no capture. Focus moves to `anchor.dock`. A second talk tap is required to capture.

### 3.5 Privacy › `Cloud translation`

| Field | Value |
|---|---|
| Status line | `privacy.consent.status.on` = `On for this conversation.` · `.declined` = `Off — you declined.` · `.revoked` = `Off — you turned it off during this conversation.` · `.notAsked` = `Off — not asked yet.` |
| Then | **the same three rows (and the conditional voice row) the sheet shows** — single source, no second wording |
| Then exactly one action | `privacy.consent.turnOn` = `Turn on` or `privacy.consent.turnOff` = `Turn off` (danger) |
| Below | `privacy.data.body`, `privacy.data.retention`, `privacy.storage.turns`, `privacy.storage.token` — under the retained block label `privacy.storage.title` = `Storage`; the base `privacy.storage.body` is **superseded** by `privacy.storage.turns` (§10.1) |
| The pill on the Settings row | two-state (`On`/`Off`). The four consent states live on this status line, where the label column is not at 320 pt risk |
| Block heading | reuses `settings.service.consent.label` (`Cloud translation`) — one string for the row and the block, no alias. The Translated-audio block's title is `privacy.audio.title` |
| Traversal | status line → rows → action. The block reads as one container; the status line is static text, not a control. No announcement on entry |

`privacy.consent.status.revoked` is the line that says *you* turned it off — that sentence exists in exactly one place.

### 3.6 Revocation

| Field | Value |
|---|---|
| Trigger | `Turn off` on the Privacy block, then `Turn off` in the system alert. Reachable by whoever holds the phone; no owner authentication |
| Alert | title `Turn off cloud translation?`, body `Nothing new will be sent. What was already sent can’t be recalled.`, `Cancel` left, `Turn off` right in danger, **never the default**, destructive action last in traversal |
| After confirm | the app **stays on Privacy**; the status line becomes `Off — you turned it off during this conversation.`; the single action becomes `Turn on`. Conversation is **not** navigated to |
| Focus | `anchor.privacy.consent.status` (fallback: `anchor.privacy.consent`, the block) |
| Announcement | `Cloud translation off. Nothing new will be sent.` — or, when a turn was capturing or translating, `Cloud translation off. Nothing new will be sent. The turn stopped.` |
| Result | socket closed immediately, queued frames and pending requests cancelled, **no new request of any kind including probes**, microphone closed, cloud playback stopped and its buffer dropped, the in-flight card becomes `F8-consent-off`, `C`/`mic`/the token untouched. Turns, drafts and text stay |
| Return to Conversation | `B04b` is present — **not** announced (an arrival is not a transition) and not focused (no programmatic move) |
| `Cancel` on the alert | nothing changes, no toast |

Why the status line and not `Turn on`: the alert's `Turn off` was just confirmed; restoring focus to the same screen position would land on a control whose label has silently inverted. A double-tap there would undo the user's decision. The status line is the news, it is static, and the next swipe reaches `Turn on` — and §9.3's rule is that an anchor must be a stable destination, not an action.

Why not navigate to Conversation: the user chose to revoke from Privacy, where the disclosure and the four states live; moving them mid-decision to a screen they did not ask for is the same defect in the other direction.

`t_ab9757b0`'s "may still arrive" wording stays withdrawn, and "may already have been processed" is **not** adopted either: the app cannot know, and the sentence must not suggest a queue.

### 3.7 Retention and storage — three layers, one sentence each

| Layer | Key | String |
|---|---|---|
| In memory, this conversation | `privacy.storage.turns` | `Turns stay in memory for this conversation only, and the app saves nothing. The broker keeps no copy.` |
| The processor's own terms, named not guessed | `privacy.data.retention` | `Partial transcripts are never translated and never stored. What Microsoft keeps after processing is governed by its own terms, not by Híd.` |
| The credential, separately | `privacy.storage.token` | `The broker address and token are stored on this iPhone only, never synced and never shown again. They are not part of the conversation, and clearing the conversation does not remove them.` |

Each fact lives in exactly one sentence: the memory/history statement is not repeated in the retention paragraph, and the processor boundary is not repeated in Storage. "Nothing from the conversation is kept after the turn." is **withdrawn** — the session's finished cards visibly contradict it.

**One consequence in the base deck (v1.2, QC `F-02`).** Base §17.5's `privacy.storage.body` — `Turns live in memory while the app is open. Nothing is written to storage, backed up or added to a history. Closing the app or tapping Clear removes them.` — is **superseded by `privacy.storage.turns`** and must not ship. The three rows above already carry its facts: the memory boundary is `privacy.storage.turns` ("for this conversation only", "the app saves nothing"), the credential layer is `privacy.storage.token`, and the close/Clear boundary is this section's session paragraph. The base sentence stated the memory fact twice inside one block and named no credential layer — exactly the duplication the one-sentence rule forbids.

**No unsupported processor-retention claim.** The Microsoft sentence names the boundary and stops: no period, no "deleted immediately", no "never stored by Microsoft". Nothing in the audited contract or the provider agreement evidences a retention figure, and an invented one would be the most damaging claim in the product. **Maintenance condition:** "the broker keeps no copy" in `privacy.storage.turns` is true of this deployment (`auth.store = memory`, provider keys local, the log-hygiene test asserts no conversation content in any record) and **must be withdrawn in the same release that introduces any broker-side conversation persistence**.

**Session boundary (base carry-forward).** Cloud consent is *session state*, not a Setting and not a permission: Clear conversation ends the session (turns dropped, `consent → CN0`), and base §11.3's removal list is **not** edited — consent is not a "Setting, permission or installed pack", so dropping it adds no removal item. Broker `Clear` is the reverse separation: it deletes the credential and leaves the conversation alone.

### 3.8 Six events, six effects

| Event | State effect | Announcement | Must never imply |
|---|---|---|---|
| `P1` rationale dismissed (`Not now`) | **none** — `mic` stays `undetermined`, `consent` untouched, dock stays enabled, the next tap re-opens `P1` | `Microphone not turned on.` | that the user refused to translate or declined cloud translation |
| Consent sheet dismissed (scrim, grabber, escape) | `CN3` — identical to `Not now` | `Cloud translation not turned on.` | that a dismissal is "later"; nothing re-prompts |
| Explicit decline (`Not now`) | `CN3`, `B04a` renders | same, once | disagreement with the other person |
| OS prompt `Allow` | `mic = granted`; chain re-enters at step 4; capture only if `config`, `consent` and transport also pass; if `CN0` the sheet presents and nothing is captured | **nothing while the prompt is up**; then the listening announcement or the sheet title | that the grant is a consent, or that `Allow` starts a turn |
| Cloud grant | `CN2`; dock enabled iff no rank true; toast + announcement | `Cloud translation is on for this conversation. Tap a language to speak.` | that a turn started |
| Revocation | `CN4`; `F8` if a turn was running | §3.6 | that anything sent was recalled, or that the conversation was cleared |

### 3.9 The disclosure is generated, not typed twice

`privacy.data.body` and the consent lead are produced from the same slots — `broker.owner`, `speech.processor`, `mt.processor`, `region` — so the two surfaces cannot drift. `privacy.data.body` = `While a turn runs, the sound of your speech goes through your own broker to Microsoft Azure Speech. The final text of that turn goes to Microsoft Azure Translator. Processing happens in Europe.` If the contract ever stops confirming off-device translation, the sentence collapses to the base fallback shape; if the provider is unconfirmed, the provider fallback applies. Region is stated as a region name — never a datacentre code, a city or an identifier.

---

## 4. Microphone permission — separated, not weakened

### 4.1 `P1` rationale, narrowed

The rationale explains **microphone use only**. It makes no processing claim, it does not say a tap starts capture, and it is not a consent surface. Body: `mic.rationale.body` (paired HU/DE, §10.3).

`infoPlist.micUsage` is the iOS permission dialog string (`NSMicrophoneUsageDescription`) and is issued **in this deck** as a keyed English row (§10.2): `Híd uses the microphone only while you hold a turn.` — microphone use only, no processing claim. The base §17.5 row (`… Your speech is processed to translate it.`) is **superseded**, not retained (§10.1; tombstoned in §10.8), because the build cannot support a processing claim at the permission moment. The two texts differ in scope, not in promise: neither says what happens to the audio after it is captured — the disclosure that does say it is the consent sheet (§3.2), which is not a permission surface.

### 4.2 `P2` handoff

`Continue` hands to iOS. The app cannot style, re-show or read the system prompt, and **must not announce anything while it is up**. On `Allow`, the chain re-enters at step 4 — never at step 8. On `Don’t Allow`, `E1` renders (rank 2) and nothing is captured.

### 4.3 Denial, restriction, return

`E1-mic-denied` keeps its base copy and adds one action set: `Open iOS Settings`, `Not now`. `E1-mic-restricted` has no `Not now`. The iOS Settings round trip is unchanged in behaviour; on `sceneDidBecomeActive` the slot is recomputed and, if the grant was the change, the existing toast and announcement fire **once**; if a rank 1–7 blocker is true, no info banner is drawn and only the toast and announcement speak. Focus after a round trip is `anchor.dock`, because iOS does not restore an element index across app switches.

### 4.4 `P1` dismissal — the row that was missing

| Field | Value |
|---|---|
| Trigger | `Not now` on `P1`; the sheet has no scrim dismissal and the talk buttons stay enabled behind it |
| Visible | the sheet closes. `E1-mic-denied` does **not** appear, the dock stays enabled, the talk button keeps its state, no consent banner and no consent state change render |
| Accessibility | one announcement, from the transition: `Microphone not turned on.` Focus returns to **the talk button that opened the sheet** — it still exists and is still enabled, so by §9.3 it is never replaced by an anchor |
| Expected result | no system prompt, no capture, no socket, nothing sent. `mic` stays `undetermined`; the next tap re-opens `P1`; the tap after a grant proceeds down the chain and, if `CN0`, presents the sheet instead of capturing |

---
## 5. Conversation — one branch matrix

### 5.1 Scope of the matrix

Sixteen rows. They are the complete delta surface for Conversation, permission, error, offline and playback; base rows (`S1`–`S5`, `F1`–`F7`, `E1`, `E1b`, `E2`, `F5`) keep their base presentation except where a row below names one. `B06-r` / `B06-t` (matrix v1.0 names) and `B06a` / `B06b` (delta names) are the same two states; this document uses **`B06a`** and **`B06b`** and records the alias once, here.

Column 2 is the *gate*: the conditions under which the row can render at all. Column 3 is the **copy IDs actually rendered**, not keys that exist. Column 7 names the focus destination, the single announcement, and what the caption does when another blocker coexists.

### 5.2 The matrix

| ID | Trigger & gates | Copy IDs | Action | Suppressed | Expected iPhone result (expectation, not observed) | Accessibility: order · announcement · focus · coexisting blockers |
|---|---|---|---|---|---|---|
| **B01** | `config = C0`. Evaluated at launch, on foreground, at step 4 of any talk tap, and after `Clear`. | `banner.config.title` `banner.config.body` `banner.paused.paired` (HU, DE) `action.openAppSettings` `dock.caption.brokerMissing` `settings.service.broker.pill.notSetUp` `settings.service.broker.subline.notSetUp` `a11y.announce.b01` | `Open Settings` → `SET-1` → `C-ENTRY`, scrolled to the section, focus `anchor.settings.service` (first unset row; **the field is never focused**) | Talk buttons; every card's `Retry` (rendered, disabled); the language-sheet rows (`sheet.pair.blocked`, `sheet.pair.unavailableRow`); any card; any socket; any probe; the consent sheet before a credential exists | No socket, no audio, no card, nothing sent. The first talk tap that could have started a turn explains the missing configuration. `C1` is reached only by a save, and a save claims nothing. | Title → body → HU → DE → `Open Settings`; title carries `.isHeader`; hint `a11y.hint.openAppSettings.config`. Announce `a11y.announce.b01` once, from the transition. Focus **kept** on the talk button that was tapped; its value becomes `a11y.value.unavailable.reason` = `Unavailable, Not set up`. Caption names every other true fragment too (§1.6). |
| **B02** | `config = C3`, set **only** by a credential code (§6.2) — at step 4, at launch with `C3`, or mid-turn. | `banner.token.title` `banner.token.body` `banner.paused.paired` (HU, DE) `action.openAppSettings` `dock.caption.tokenRejected` `settings.service.broker.subline.rejected` `a11y.announce.b02` / `a11y.announce.b02.midTurn` | `Open Settings` → `C-ENTRY` → `Replace token` (or `Clear`), i.e. `C3 → C1` / `C0` | The microphone (never opens pre-turn); any automatic re-authorisation or re-attest; every `Retry` until `C3` clears; `Type instead`; replay of the old token | Pre-turn: no card, no capture, no audio, nothing sent. Mid-turn: socket closes, the frozen text stays readable, the response never arrives, the card is `F1-failed` + `Service access denied` + one sent-state line. Saving a new token clears the banner and claims nothing — only the next turn proves it. | Pre-turn: title → body → HU → DE → action; announce `a11y.announce.b02`; focus **kept** on the talk button (`Unavailable, Token rejected`). Mid-turn: card header → source → `Translation failed` → reason → sent line → `Retry`; announce `a11y.announce.b02.midTurn`; focus `anchor.card.<turnID>.status` (container as fallback) because `Stop` disappeared. Caption adds every other true fragment. |
| **B03** | `consent = CN0`, gates 1–4 pass. After a fresh install, after Clear, after cold start, after a companion change. | Nothing rendered on Conversation. When the tap lands: `consent.title`, `consent.lead`, `consent.sheet.row.leaves` / `.processors` / `.retention` (+ `.voice` when the exact target voice is missing), `consent.agree`, `action.notNow`. Settings row: `settings.service.consent.pill.off`, `settings.service.consent.subline.off`. | The talk tap presents the sheet. Affirm → `CN2` (§3.4). Decline / dismissal → `B04a` (§3.3). | The microphone (it does **not** open on the tap that presents the sheet); any card; any request; any `Listening` state; any banner | Nothing leaves the device. **No capture starts on agreement**: after the affirm the dock is enabled, a toast confirms, and the user taps again. Consent survives backgrounding and is ended by Clear and by cold start. | No banner and therefore no banner announcement. Sheet presents with `.screenChanged` to its title; traversal title → lead → three paired row pairs → conditional voice row → affirm → decline; `accessibilityViewIsModal`; focus trapped; scrim and grabber not focusable. Scrim/grabber/escape = `Not now`, announced `a11y.announce.consentDeclined`. On affirm: toast + `a11y.announce.consentGranted`, focus `anchor.dock`. |
| **B04a** | `consent = CN3` (explicit decline or dismissal). | `banner.consentOff.title` `banner.consentOff.body` `banner.consentDeclined.paired` (HU, DE) `action.reviewConsent` `dock.caption.consentOff` `settings.service.consent.pill.off` `settings.service.consent.subline.off` `privacy.consent.status.declined` `a11y.announce.b04a` | `Review` → the sheet over the current screen | Talk buttons; every `Retry` (disabled); `Type instead`; automatic re-presentation of the sheet (it never reappears on its own); any capture | No turn can start, no socket, nothing sent. Playback of a card whose audio is already local stays enabled (no egress); service audio does not (`T02b`). | Title → body → HU → DE → `Review`; hint `a11y.hint.reviewConsent`; announce `a11y.announce.b04a`; focus **kept** on the talk button (`Unavailable, Cloud off`). Caption adds other true fragments; `Not now` never appears here. |
| **B04b** | `consent = CN4` (revocation). Renders on return to Conversation; the revocation itself happens on Privacy (§3.6). | `banner.consentRevoked.title` `banner.consentRevoked.body` `banner.consentRevoked.paired` (HU, DE) `action.reviewConsent` `dock.caption.consentOff` `privacy.consent.status.revoked` `privacy.consent.turnOn` `error.consentOff` (on `F8`) `a11y.announce.b04b` | `Review` → the sheet; or Privacy `Turn on` | In-flight egress; queued work; every `Retry` (disabled); the pending response (discarded silently); any deleted/undone wording | Socket closed immediately, microphone closed, no further audio streamed, the result never renders, nothing is auto-resumed. The card states what was already sent and promises no deletion. `B04b` on arrival is **not** announced and not focused — an arrival is not a transition. | Title → body → HU → DE → `Review`; announce `a11y.announce.b04b` **once, at the revocation transition on Privacy** (title + action, plus "not recalled" because the title alone would mislead). On Conversation the banner is read when reached; focus is not moved. |
| **B05a** | `network = offline` or `degraded` — including **offline launch** and step 6 of a tap. Base `E2` presentation. | Base `banner.offline.title` / `.body`, base `E2` paired row, `action.tryAgain`, `dock.caption.offline`, `a11y.announce.b05a` | `Try again` → re-reads reachability only; no request is made because there is no path | Talk buttons; `Type instead` (`L01`); every `Retry` (disabled); any content-carrying probe; any pack/download suggestion | No socket, no audio, nothing sent. Recovery is `B07`; nothing is resumed, no turn is queued. | Base `E2` order, unchanged; hint `a11y.hint.tryAgain.b05a`; announce `a11y.announce.b05a` once; focus kept on the talk button (`Unavailable, Offline`). If `C0` is also true, the banner is `B01` and the caption reads `Not set up · Offline`. |
| **B05b** | Online, and the broker **did not answer**: DNS, TLS, connect timeout or ingress 5xx, at step 7 of a tap or on `Try again`. | `banner.unreachable.title` `banner.unreachable.body` `banner.unreachable.paired` (HU, DE) `action.tryAgain` `dock.caption.brokerUnreachable` `settings.service.broker.subline.notReachable` `a11y.announce.b05b` | `Try again` — one transport attempt (TCP + TLS, cancelled on `.ready`, 5 s, no request, no bearer, no content). Resolves `broker = reachable` only | Talk buttons; every `Retry`; automatic retries; `Open Settings` (**withdrawn on this banner**); any claim that the credentials are wrong; any printed origin | No turn starts, nothing is sent, `C` and `Verified` unchanged. The attempt never sets a credential state. If the transport recovers but the provider is broken, the next tap produces `B05c` — transport first, provider second, credential only from a credential code. | Title → body → HU → DE → `Try again`; hint `a11y.hint.tryAgain.b05b` = `Tries your broker again. No speech or text is sent.`; announce `a11y.announce.b05b`; focus stays on `Try again` while it exists, then `anchor.dock` when the banner leaves. |
| **B05c** | Online, and the broker **answered** with `cloud.disabled`, `cloud.not_configured`, `asr.unauthorized`, `mt.unauthorized` or `tts.unauthorized` (502) — at step 7 or at turn start — with `config ∈ {C1, C2}`, `consent = CN2`. Never from a saved setting, a reconnect, a foreground or a probe. | `banner.serviceUnavailable.title` `banner.serviceUnavailable.body` `banner.paused.paired` (HU, DE) `action.openAppSettings` the `Private broker` subline **by `config`** — `settings.service.broker.subline.saved` for `C1`, `settings.service.broker.subline.verified` for `C2` — plus `settings.service.broker.detail.cloudDisabled` **or** `.providerAuth` `a11y.announce.b05c` `a11y.hint.openAppSettings.serviceUnavailable` | `Open Settings` → the `Private broker` **row** (read-only diagnosis), focus `anchor.settings.service`; the field is never focused, so no save is implied | The disabled dock (**the dock stays enabled**); a caption of its own; `Token rejected` / `Rejected` / danger ink; `Service access denied`; `B02`; any "can’t be reached" wording | No content is sent *by this state*. Provider code **before any audio frame**: no card is created, the turn start is discarded, the microphone closes at once, only the banner appears. After audio: the card ends as `F1-failed` + `Service unavailable` + one sent-state line. `C` unchanged. The next talk tap re-enters the chain and re-discovers the state; once the owner fixes the service the banner clears in the same frame and capture proceeds. | Title → body → HU → DE → `Open Settings`; announce `a11y.announce.b05c` = `The service isn’t available. Open Settings.`; **focus is kept** wherever it was — a banner with an enabled dock never steals focus. Caption: none, unless another blocker disables the dock — then `Service unavailable` appears at rank 7 and the caption maximum stays five. |
| **B06a** | Transport lost **while recording** (`S2`) — the phase-specific loss. | `card.reason.connectionLostWhileListening` (with the base `Translation failed` family suppressed: the card is `F3-incomplete`), `card.sentState.speechSent`, `card.retry`, plus the rank-6 banner (`B05a` or `B05b`) and its caption, `a11y.announce.b06r` | After `B07`: `Retry` starts a **new turn for the same speaker** (base `T34` semantics) — it does not resume the lost audio | The microphone; any buffered audio; the "speak now" hint; `Cancel`; any reconnect-with-content; `No connection` as this card's reason | Capture ends at the loss; the socket closes; the captured words stay on the card at 17 pt with no caret; nothing is re-sent; no partial is promoted; a late recognition result for this turn is discarded **silently**. | Card: header → source → status line → sent line (12 pt secondary) → `Retry`; announce `a11y.announce.b06r` = `Connection lost while listening. Recording stopped.`; focus `anchor.card.<turnID>.status` (container fallback) because `Stop` disappeared; the sent line is static text, never a control. `Retry` reads `Unavailable, Offline` / `Unavailable, Service unreachable` while the banner stands. |
| **B06b** | Transport lost **after Stop**, in `S3` (request not yet dispatched) or `S4`/`S4b` (dispatched) — the other phase-specific loss. | `card.failed` (`Translation failed`) + `error.noConnection` (`No connection`), one sent-state line by stage (`card.sentState.textSent` when dispatched, `card.sentState.speechSent` when not), `card.retry`, rank-6 banner + caption, `a11y.announce.b06t` | After `B07`: `Retry` re-sends **that card's frozen final text** (base `T17`) — the only content-sending control in the app | `Cancel` (it disappears with the waiting state); any automatic resend; any spinner; the pending response (discarded silently) | The request never completes; the text stays readable, keeps its position and timestamp; nothing is re-sent until the user acts; the socket is not re-opened in the background. A `Retry` while any gate is closed changes nothing. | Card: header → source → `Translation failed` → reason → sent line → `Retry`; announce `a11y.announce.b06t` = `No connection. Translation stopped.`; focus `anchor.card.<turnID>.status` (the focused `Cancel` disappeared). `No connection` is **`F1-failed` only** — never this card on the `B06a` path. |
| **B07** | Reachability returns and/or a transport attempt succeeds (`offline → online`, `broker unreachable → reachable`). | `a11y.announce.b07` = `Back online.` — nothing else | None new. `Retry` on dead cards becomes enabled **iff every gate is open** (`pair available ∧ config ∈ {C1,C2} ∧ consent = CN2 ∧ online ∧ broker = reachable`) | Any "we're back" banner; any toast; any automatic retry, resume, resend or buffered replay; any change to the dead cards themselves; any consent change | The next turn needs a new talk tap. Dead turns stay exactly as they were; late callbacks for dead turns are discarded silently. Consent is unchanged by the reconnect. `C1 → C2` only if a real authenticated exchange happens, never because the network came back. | No banner, so no banner announcement; one announcement, from the transition. Focus kept if it still exists, otherwise `anchor.dock`. The caption recomputes in the same frame; the dock enables only if no rank is true. |
| **F8** | Revocation while a turn was capturing or translating (`CN4` arrives mid-turn). | `error.consentOff` (`Cloud translation is off`), prefix `Not translated`, `card.retry`, `a11y.hint.retry.consentOff` | `Retry` — re-runs the whole gate chain, which presents the sheet while `CN4` | Any glyph, title, danger ink or failure language on this card; a toast about the stop; discarding the source text; the late result | The request is cancelled, the late result discarded **silently**, the source stays readable, the `F8` card stays until a new turn starts. The app never promises the sent turn reached the UI and never claims recall. | Read on focus like any card: header → source → footer line → `Retry`. **No separate announcement** — the revocation announcement already covers the frame (one announcement when a frame changes two things). Focus `anchor.card.<turnID>.status`. Hint on `Retry`: `Asks for the agreement again. Nothing is sent until you agree.` |
| **T01** | Completed turn (`S5`) with `local.voice(target) = exact` — an **exact** locale match (`de-DE`, `hu-HU`; `de-AT` is `missing`). | No new string. Base `Play German translation` / `Play Hungarian translation` and base playback copy. | Play / pause (base `T21`/`T22`) | Service TTS — never used when an exact local voice exists, even if the service voice sounds better; any engine badge; autoplay unless the user turned it on | Playback is fully local: no network, no consent required (no egress), no capture overlap, works in flight mode. Local playback of an existing card is **not** offline translation. | Base card order unchanged; value `Playing` while active; no announcement (the target announcement already fired). |
| **T02a** | Completed turn, `local.voice = missing` **∧** `consent = CN2` **∧** `config ∈ {C1, C2}` **∧** `network = online` **∧** `broker = reachable`. All five, or the row is `T02b`. | `card.playCloudVoice` = `Play with Azure voice`, `card.noVoice` = `No voice for %@ on this iPhone`, `a11y.label.playCloud`, `a11y.hint.playCloud`, `a11y.announce.playingCloud`, and on failure `card.audioUnavailable` + `action.tryAgain` | Play → **one** explicit tap = one egress of the **final translated text only** | Autoplay (service audio **never** autoplays, even with autoplay ON — it is a new egress and needs a new act); `T02b`'s Settings link; `Retry audio`; any "download a voice" prompt; any source audio, source text or partial | The final translated text leaves the device once; nothing else does. A failure is text-safe: the target text keeps full size and contrast, `F2-cloud` shows `Try again` plus the no-voice line, exactly one recovery control, and the turn never becomes a translation failure. | Card: header → source → target label → target → play control → audio line; label `Play the %@ translation with Azure voice`, hint `Plays the final translated text with the Azure voice.`, value `Preparing` during the dots (≤ 4 000 ms) then `Playing`; announce `a11y.announce.playingCloud` on start only. Focus stays on the play control. |
| **T02b** | Completed turn, `local.voice = missing`, and **any one** of the other four terms is false (consent, config, network, broker). | `card.audioUnavailable` = `Audio unavailable · text only`, `card.noVoice` = `No voice for %@ on this iPhone`, `card.voiceSettings` link row, `a11y.hint.spokenContent` | None on the card — the link row opens iOS Settings at Accessibility › Spoken Content; it is the only control | Service audio of any kind; `Retry audio`; autoplay; any implication that agreement is required to **read** the text; any dead play control | The translated text stays readable and copyable. No egress. Play is disabled with value `Unavailable` and keeps its 44 pt hit rect so VoiceOver can reach it. | Base `F2` order, unchanged; the link is a **link** trait, not a button, hint `Opens iOS Settings, Spoken Content.`; no announcement beyond the base one; focus unchanged. |
| **L01** | `local.mt != verified` — unbuilt **or** unverified (identical, fail closed). True from launch; no transition. | `settings.offline.pill.notAvailable` = `Not available`, `settings.offline.subline.notAvailable` = `Not available in this build. Speech and text need a connection.` | None — a status row with no chevron | `Type instead` everywhere (dock row, banner action, `F6` second action); the `E2b` banner variant; the typed sheet; any offline-translation phrasing; any "installed" label | Speech needs the network; tapping a language while offline shows `B05a`, never a typed fallback. Nothing local is promised; no pack is described as installed when the capability was never built. | Row reads label → subline → pill as **one** element: `On-device Hungarian ↔ German, Unavailable, Not in this build…`; no `button` trait, no chevron; pill in `inkSecondary` (8.23 / 8.55), never colour-only; no announcement (there is no transition to announce). |

### 5.3 Coexistence, deterministic

| True conditions | Banner | Caption |
|---|---|---|
| `C0`, `CN0` | `B01` | `Not set up` |
| `C0`, `CN0`, mic denied | `E1` (base) | `Microphone off · Not set up` |
| `C2`, `CN3` | `B04a` | `Cloud off` |
| `C3`, offline | `B02` | `Token rejected · Offline` |
| `C2`, `CN2`, online, transport failed | `B05b` | `Service unreachable` |
| `C2`, `CN2`, online, `cloud.not_configured` | `B05c` (dock **enabled**) | none |
| `C2`, `CN2`, online, `cloud.not_configured`, **and** mic denied | `E1` | `Microphone off · Service unavailable` |
| `C0`, `CN4`, mic restricted, offline, pair unavailable | `F5` | `Pair unavailable · Microphone restricted · Not set up · Cloud off · Offline` (five; counted form only if the budget is exceeded) |
| mic denied, offline, everything else fine | `E1` | `Microphone off · Offline` |

### 5.4 Late callbacks — every one, and whether it speaks

| Callback arrives after… | Behaviour |
|---|---|
| the user tapped `Cancel` on `S4b` | discarded, never rendered; **one toast** `A translation arrived after its turn ended — discarded.` (base §9.4, retained) |
| the user revoked consent mid-turn (`F8`) | discarded **silently** — no toast, no card change. Resurfacing content after a privacy action is the one thing revocation exists to prevent |
| a mid-turn transport loss (`B06a`/`B06b`) | discarded **silently** — the card already states the loss, so nothing vanished unexplained |
| a reconnect (`B07`) | nothing is replayed; the re-opened socket carries no queued turn |
| the token was replaced (`B02` → `C1`) | the old socket was closed at rejection; a late 200 for the old token's request is discarded silently |
| Clear confirmed (base §11.3) | discarded silently (unchanged) |
| a turn's text was replaced | discarded silently (unchanged) |
| two results for one turn id | first wins, second dropped (unchanged) |
| audio finishes for a cleared or revoked turn | playback stops immediately, no state change (unchanged) |

The rule: a toast exists only to explain a surface that disappeared *without* an explanation. Every state in this document explains itself on the card or in a banner, so it has no toast.

### 5.5 Stable recovery actions

| Action | Key | Appears in | Does | Never does |
|---|---|---|---|---|
| `Open Settings` | `action.openAppSettings` | `B01`, `B02`, `B05c` | pushes `SET-1` and `C-ENTRY` as appropriate; `B05c` scrolls to the **row** | start a turn, retry anything, claim a connection, focus a field |
| `Review` | `action.reviewConsent` | `B04a`, `B04b`, Privacy | presents the sheet over the current screen | pre-check a box, re-agree silently, capture |
| `Both of us agree — turn on` | `consent.agree` | the sheet | sets `CN2` for this conversation, closes the sheet, fires the toast + one announcement | start the turn that triggered the sheet, open the microphone |
| `Not now` | `action.notNow` | the sheet, `P1`, `E1-mic-denied` only | sheet → `CN3` (`B04a`); `P1` → nothing changes | store anything, ask again on its own |
| `Turn off` | `privacy.consent.turnOff` | Privacy | confirmed revocation (`B04b` + `F8`) | recall what was sent, promise deletion, navigate away |
| `Try again` | `action.tryAgain` | `B05a`, `B05b`, `F2-cloud` | re-reads reachability (`B05a`); one transport attempt (`B05b`); one cloud TTS attempt (`F2-cloud`) | send content on `B05a`/`B05b`, set `config`, resend a turn |
| `Retry` | `card.retry` | cards | sends **that card's frozen text**, only when every gate is open; on `F8` re-runs the chain | resume capture, resend audio, run while a gate is closed |
| `Retry audio` | `card.retryAudio` | `F2-transient` (local only) | re-runs local TTS for the same final text | appear on the cloud path; re-send anything |
| `Check again` | `action.checkAgain` | `F5` (base) | re-reads the pair signal | change anything else |

`Retry` renders enabled only when `pair = available ∧ config ∈ {C1, C2} ∧ consent = CN2 ∧ network = online ∧ broker = reachable`. Otherwise it keeps its 44 pt hit rect (so VoiceOver can still reach it), reads `a11y.value.unavailable.reason` with the full fragment list, and changes nothing when activated.

---

## 6. Broker outcomes, reasons and the settings that explain them

### 6.1 The three failure-looking values, one more time

`unreachable` (transport: DNS, TLS, connect timeout, ingress 5xx) is locally re-checkable. `serviceNotEnabled` (`cloud.disabled`, `cloud.not_configured`) and `providerAuthFailed` (`asr`/`mt`/`tts.unauthorized`) can only be learned from an authenticated response. The first disables the dock and offers a transport attempt; the other two keep the dock enabled and offer diagnosis. None of the three is a credential state.

| | **`B05a`** — this iPhone is offline | **`B05b`** — online, broker did not answer | **`B05c`** — broker answered, cloud not available |
|---|---|---|---|
| Trigger | no path (`offline`, `degraded`) | connect, DNS, TLS, connect timeout, ingress 5xx | `cloud.disabled`, `cloud.not_configured`, `asr.unauthorized`, `mt.unauthorized`, `tts.unauthorized` |
| Title | `You’re offline` (base) | `The service can’t be reached` | `The service isn’t available` |
| Body | base | `Your iPhone is online, but the service didn’t answer.` | `It answered, but cloud translation is not available on it. The phone’s owner has to fix it.` |
| Caption | `Offline` | `Service unreachable` | `Service unavailable` (only when another blocker disables the dock) |
| Action | `Try again` → re-reads reachability | `Try again` → one transport attempt | `Open Settings` → the row, read-only |
| Dock | disabled | disabled | **enabled** |
| Announcement | `You’re offline. Try again.` | `The service can’t be reached. Try again.` | `The service isn’t available. Open Settings.` |
| Credential state | unchanged | unchanged — never `C3` | unchanged — never `C3`, never `B02` |
| Never says | that anything was downloaded, installed or queued | that the token is wrong, or "the service is down" | "can’t be reached", "token rejected", "denied" |

### 6.2 Code → UI mapping (normative)

Source: `contracts/speech-v1.errors.json`. **Only credential codes may produce `C3`/`B02`.**

| Broker code(s) | `config` | Banner / surface | Card |
|---|---|---|---|
| `auth.unauthorized`, `auth.token_invalid`, `auth.token_expired`, `auth.scope_denied`; WSS close `4401`/`4403` | **`C3`** | `B02`, caption `Token rejected`, subline `The broker rejected the token. Replace it.` | `F1` + `Service access denied` |
| `cloud.disabled`, `cloud.not_configured` | unchanged | **`B05c`**; Settings detail `Cloud speech is not enabled on the broker.` | `F1` + `Service unavailable` |
| `asr.unauthorized`, `mt.unauthorized`, `tts.unauthorized` (502) | unchanged — the *broker's* Azure credentials are broken, not the owner's | **`B05c`**; detail `The broker’s provider credentials were rejected.` | `F1` + `Service unavailable` |
| `internal.error`, `ws.*`, `turn.*`, `pcm.*` | unchanged | no persistent banner (turn-level only) | `F1` + `Service unavailable` |
| connect / DNS / TLS failure, connect timeout | unchanged | `B05b`; detail `Not reachable.` | `F1` + `No connection` |
| `asr.timeout`, `mt.timeout`, `tts.first_frame_timeout` | unchanged | none new | `F1` + `Service took too long` / `F2` transient |
| `asr.provider_unavailable`, `mt.provider_unavailable`, `tts.provider_unavailable`, `mt.transient_retry_exhausted` | unchanged | none new | `F1` / `F2` + `Service unavailable` |
| `asr.no_speech` | unchanged | none | `F7` + `Nothing heard` |
| `mt.unsupported_pair` | unchanged | `F5` (base) | `F5` |
| `tts.voice_unavailable` | unchanged | none | `T02b` text-only |
| `mt.text_too_long`, `mt.empty_text`, `tts.text_too_long`, `tts.empty_text`, `asr.bad_audio`, `pcm.bad_frame`, `pcm.overflow` | unchanged | none | `F6` + `Couldn’t process this recording` |
| `limit.rate`, `limit.concurrency`, `*.quota_exceeded` (429) | unchanged | none new | `F1` + `Service unavailable` — **provisional** (§12.4) |
| any unknown code | unchanged | none | `F1` + `Service unavailable` |

Two prohibitions follow directly:

1. A 5xx, a timeout, a TLS failure or a `cloud.*` code must **never** mark the token rejected, clear it, or surface `B02`.
2. The app must **never** re-attempt a credential code automatically: no re-attest loop, no refresh dance. The token is static until the owner replaces it.

WSS close codes map through the same table; the migrated contract's close-code list is confirmed against it before implementation (`4402` appears in matrix v1.0's historical edge and must not be used to widen rejection).

### 6.3 What `Verified %@.` means, and all it means

The broker accepted one authenticated request at `%@` (device time). It is not a quality claim, not a liveness claim, not a "providers are configured" claim, and it is not reachable from a save, a transport retry, a reconnect or a foreground return. The row can read `Set up` + `Verified 21:12.` while `B05c` is on screen — that pair is correct and intentional: the token is fine, the service is not.

### 6.4 Reason vocabulary — closed at ten

| `<X>` | Producer (exactly one) | Appears only in |
|---|---|---|
| `No connection` | service / transport `URLError` class | `F1-failed` |
| `Service unavailable` | broker 5xx / provider error / protocol | `F1-failed` |
| `Service took too long` | broker timeout codes | `F1-failed` |
| `Turn ended when you left the app` | app | `F3` |
| `Turn ended by an interruption` | app | `F3` |
| `Cancelled` | app — the user tapped `Cancel` | `F1-cancelled` |
| `Nothing heard` | app — zero recognised words (local Stop or end-of-speech, or the broker's `asr.no_speech`) | `F7` |
| `Connection lost while listening` | app — transport lost during `S2` | `F3` (`B06a`) |
| `Service access denied` | broker — credential code | `F1-failed` (`B02` mid-turn) |
| `Cloud translation is off` | app — consent revoked mid-turn | `F8` |

**Withdrawn: `Service not set up`** (`card.reason.brokerNotSetUp`). It has no reachable producer: `C0` blocks at gate 4 and renders `B01` before any card exists, `Clear` lives in `C-ENTRY` (unreachable mid-turn, `T44`), and turns are session-only — so no `F1-failed` card can ever carry it. `F1-failed` therefore carries **no configuration reason at all**. No other reason may be added without extending this table and the deck.

`Translation failed` never describes something the user caused: a consent withdrawal is `F8` (neutral), a user `Cancel` is `F1-cancelled`, a wordless Stop ≥ 300 ms is `F7`.

---

## 7. Playback and local capability

### 7.1 Order, fixed

1. An **exact-locale** Apple voice (`de-DE`, `hu-HU`) → local playback, no network, no consent.
2. If and only if the exact voice is missing **and** the eligibility conjunction holds → the explicit, Azure-named cloud control, one egress of the final translated text per tap.
3. Otherwise → text only, with the reason on screen.

Never a wrong-locale voice, never an `en-*` substitute, never a substitute for translation.

### 7.2 One conjunction, one recovery control

> `T02a` iff `local.voice(target) = missing` **∧** `consent = CN2` **∧** `config ∈ {C1, C2}` **∧** `network = online` **∧** `broker = reachable`. Otherwise `T02b`.

`reachable` excludes `serviceNotEnabled` and `providerAuthFailed`: with a broken provider the synthesize call can only fail, so the control must not be offered. No sixth condition, and no pre-emptive disabling on a condition the app cannot evaluate.

Exactly one recovery control on the cloud path: `Try again` (34 pt ghost, 44 pt hit). `Retry audio` does not render there and the two never coexist; the no-voice line is **explanatory text**, not a control. That is how v1.0's "mutually exclusive" sentence and its "keep the line visible" requirement reconcile.

Autoplay (base `D5`, off by default) never triggers cloud playback, and turning autoplay on must not convert playback into a cloud action. Capture and playback never overlap; the talk buttons are absent, not disabled, while audio plays.

### 7.3 Failure is text-safe

`POST /v1/synthesize` fails → the target text keeps full contrast and full size; `F2-cloud` shows `Audio unavailable · text only`, `Try again`, and the no-voice line. No automatic retry, no replay on reconnect, no fallback upload after a denial, and the turn never becomes a translation failure.

### 7.4 `L01` — safe unavailability

| Surface | This build |
|---|---|
| Settings › Offline row | pill `Not available`; subline `Not available in this build. Speech and text need a connection.`; no chevron |
| `Type instead` (dock row, banner action, language sheet, `F6`) | absent everywhere |
| `E2b-offline-typed` banner | unreachable |
| Any copy | may say that speech needs a connection; must never say "works offline", "on this device", "typed translation" or "download a pack" |
| An engine that exists but was never verified | identical to unbuilt — fail closed |

### 7.5 No offline translation promise, in one line

Nothing in this packet, and no string in the deck, promises translation without the network: `L01` is a status row, `B05a` is the offline state, and local playback of an already-translated card is playback, not translation.

---

## 8. Transitions and fixtures

### 8.1 Base edges narrowed

| Edge | Base meaning | Narrowed meaning |
|---|---|---|
| `T1` | tap with permission granted → `S2` | fires only after gates 1–7 pass; otherwise the blocking state renders and no turn is created |
| `T2` | tap, permission undetermined → rationale | unchanged visually; `Allow` re-enters the chain at step 4 instead of starting capture |
| `T23` | reachability lost, no pack → `E2` | still fires, but at rank 6: `B01`/`B02`/`B04` outrank it and the caption still names `Offline` |
| `T27` | pair unavailable → `F5` | **unchanged** — rank 1, blocks every path (it is *not* narrowed; correction to v1.0's clause map) |
| `T35` | recompute on `mic`/`network`/`pair`/`packs`/`sceneDidBecomeActive` | recompute set grows to **nine** variables (`config`, `credential`, `consent`, `broker` added); same atomic hand-off |
| `T36` | mic grant while ranks 1–3 true → toast only | the same rule now spans ranks **1–7** |
| `T18` | `F1` → Cancel | **retired**; `F1-failed` offers `Retry` only |

### 8.2 `T37`–`T70`

| # | From | Trigger | To | Visible effect | Data / storage effect |
|---|---|---|---|---|---|
| `T37` | `SET-1` | tap `Private broker` | `C-ENTRY` | pushed screen; address shown if stored; token field empty with placeholder `Token saved` for `C1`–`C3` | none |
| `T38` | `C-ENTRY` | `Save`, valid, write ok | `SET-1` | pill `Set up`; subline `Saved — not verified yet.`; **one announcement `a11y.announce.brokerSaved`; no toast** (no dock on a pushed screen) | one atomic Keychain write; no probe, no socket |
| `T39` | `C-ENTRY` | `Save`, invalid address | `C-ENTRY` | inline error under the address; field keeps focus; error announced once | none; the entered value is not echoed |
| `T40` | `C-ENTRY` | `Save`, no token and none stored | `C-ENTRY` | inline error under the token field | none |
| `T41` | `C-ENTRY` | `Save`, Keychain error | `C-ENTRY` | inline danger line; `C` unchanged; token draft kept for a retry | previous item byte-identical (`C5`) |
| `T42` | `C-ENTRY` with a stored token | first character typed into the token field | same | primary label becomes `Replace token`; input masked | none |
| `T43` | `C-ENTRY` | `Replace token` (or `Save` after a new token) | `SET-1` | as `T38`; `C2 → C1` — verification is not inherited | atomic swap of the single item |
| `T44` | `SET-1` | `Clear` → confirm | `SET-1` | pill `Not set up`; `B01` applies | item deleted; **no server-side revocation claim**. The active-revocation path is `T56`, from Privacy — a turn cannot be in flight from Settings, because Settings is unreachable mid-turn |
| `T45` | `C-ENTRY` | back / swipe | `SET-1` | no toast, no change | nothing written |
| `T46` | `C-ENTRY` | `scenePhase != .active` | `C-ENTRY` (cleared) | token draft cleared, keyboard dismissed, screen covered on return | token draft gone from memory; address draft may remain |
| `T47` | — | **withdrawn** (was `Check connection`) | — | no such control exists. Its place is taken by `B05b`'s `Try again`: one TCP + TLS attempt, no request, no bearer, resolving `broker` to `reachable` or `unreachable` only | never touches `config` |
| `T48` | turn | credential code | `C3` + `B02` | banner; caption `Token rejected`; in-flight card `F1` + `Service access denied` | token **kept**, never auto-cleared |
| `T49` | turn **or** `B05b` retry | transport failure / `cloud.*` / provider-auth | `C` unchanged (+ detail) | **`B05b`** when the connect attempt failed (DNS/TLS/timeout/ingress 5xx); **`B05c`** when an authenticated response carried `cloud.*` or provider credentials; card-level `F1` only for `mt.transient_retry_exhausted` / `*.provider_unavailable` | credential untouched; no probe |
| `T50` | — | **withdrawn** (was `Check connection` while `CN ≠ 2`) | — | there is no pre-consent request of any kind to disable; the rule it encoded is §1.4 corollary 2 | zero requests |
| `T51` | any | talk tap with `C0` | `B01` | banner, dock disabled, no card | none |
| `T52` | `S1` | talk tap, gates 1–4 pass, `CN0` | the sheet | sheet over the conversation; dock unchanged behind the scrim | none |
| `T53` | the sheet | `Both of us agree — turn on` | `S1`, `CN2` | sheet closes; toast + one announcement; dock enabled **iff no rank is true** (recompute, not a write); **no capture** | none |
| `T54` | the sheet | `Not now` / scrim / grabber / escape | `S1`, `CN3` | `B04a`; dock disabled; caption `Cloud off` | none |
| `T55` | `B04a`/`B04b` | `Review`, or Privacy `Turn on` | the sheet | sheet; no capture | none |
| `T56` | `PRIV-1` | `Turn off` → confirm | `CN4` | `B04b`; dock disabled; in-flight card → `F8`; cloud playback stops; **app stays on Privacy; focus `anchor.privacy.consent.status`**; announcement `Cloud translation off. Nothing new will be sent.` (`.midTurn` variant adds "The turn stopped.") | socket closed, queued work cancelled, late results discarded silently |
| `T57` | any | Clear confirmed / cold start / companion change | `CN0` | Privacy status line `Off — not asked yet.` | consent dropped; Keychain untouched |
| `T58` | the sheet | `scenePhase != .active` | `S1`, `CN` unchanged | sheet closed; on return no auto-presentation | none |
| `T59` | `PRIV-1` | `Turn on` while `CN3`/`CN4` | the sheet | sheet | none |
| `T60` | `S2` | transport lost | `F3` + `Connection lost while listening` (`B06a`) | microphone closes; source frozen as heard; rank-6 banner | upload stops; nothing queued |
| `T61` | `S3`/`S4`/`S4b` | transport lost | `F1` + `No connection` (`B06b`) | card keeps its position and timestamp | request abandoned; no auto-retry |
| `T62` | `S4`/`S4b` | consent revoked | `F8` | neutral card; dock disabled | request cancelled; late result discarded **silently** |
| `T63` | `B05a`/`B05b` | network returns | `B07` | banners recompute; dock enabled **iff no rank is true** | nothing sent |
| `T64` | `S5` | target voice missing | `T02a` or `T02b` | footer + exactly one recovery control (the conjunction decides) | none |
| `T65` | `T02a` | tap `Play with Azure voice` | playing (cloud) | playback card; microphone disarmed | final translated text only |
| `T66` | `T02a` | cloud TTS fails | `F2-cloud` | text retained; `Try again` + no-voice line | none automatic |
| `T67` | `SET-1` | `local.mt != verified` | `L01` | pill `Not available`; no typed affordance | none |
| `T68` | `F8` | tap `Retry` | gate chain | the sheet when `CN4`; the `F8` card stays until a new turn starts | none until a new turn |
| `T69` | any | `sceneDidBecomeActive` | same | microphone and network re-read; banner and caption recomputed atomically | no capture, no content, **no probe** (v1.0's "probe only when `CN2` ∧ `C1/C2`" clause is withdrawn with `T47`/`T50`) |
| `T70` | `PRIV-1` | `Turn off` → `Cancel` | unchanged | no change, no toast | none |

### 8.3 Forbidden edges (asserted absent in any implementation)

1. reconnect → resend, retry or replay;
2. OS microphone grant → capture;
3. consent grant → capture;
4. save → probe or success claim;
5. credential code → automatic re-attempt or token clear;
6. 5xx / timeout / TLS / `cloud.*` → credential clear or `C3`;
7. foreground return → capture, consent sheet or probe;
8. decline → automatic re-presentation;
9. revocation → any new request;
10. Clear → Keychain deletion;
11. broker health → `Verified`, `C2` or any auth claim;
12. any blocked state → a buffered turn that transmits itself later.

### 8.4 Fixtures

```swift
struct BrokerMock {
    var config:   .missing | .saved | .verified | .rejected = .missing
    var broker:   .unknown | .reachable | .unreachable | .serviceNotEnabled | .providerAuthFailed = .unknown
    var consent:  .neverRequested | .granted | .declined | .revoked = .neverRequested
    var targetVoice: .exact | .missing = .exact
    var localMT:  .unbuilt | .unverified | .verified = .unbuilt
}
```

| Fixture | Switches | Expected |
|---|---|---|
| First launch, nothing set up | `config = .missing, consent = .neverRequested` | `B01`, dock disabled, caption `Not set up`; zero requests |
| Set up, never asked | `config = .saved, consent = .neverRequested` | no banner, dock enabled, tap → sheet, **no capture** |
| Consent granted | `… consent = .granted` | toast + dock enabled; a second tap captures |
| Declined | `… consent = .declined` | `B04a`, dock disabled, caption `Cloud off` |
| Revoked mid-turn | `consent = .revoked` while a turn is in `S4` | `F8`, dock disabled, no late result rendered, no toast |
| Rejected token | `config = .rejected` | `B02`, caption `Token rejected`, subline names the fix, `C3` kept |
| Online, transport failed | `config = .verified, consent = .granted, broker = .unreachable` | `B05b`, caption `Service unreachable`, `C` stays verified |
| Broker up, cloud disabled | `broker = .serviceNotEnabled` | **`B05c`**, dock **enabled**, Settings detail `Cloud speech is not enabled on the broker.` |
| Broker provider auth broken | `broker = .providerAuthFailed` | **`B05c`** + detail; `C` unchanged; **never `B02`** |
| Offline launch | `network = .offline` at launch | base `E2` / `B05a`, caption `Offline`, nothing buffered |
| Loss while recording | turn in `S2`, transport drops | `B06a`: `Connection lost while listening`, one sent line, `Retry` disabled while the banner stands |
| Loss while translating | turn in `S4`, transport drops | `B06b`: `No connection`, sent line by stage, `Retry` disabled |
| Return online | `B05a`/`B05b` → online | `B07`: banner recomputed, one announcement, nothing sent |
| Five blockers | `pair = .unavailable, mic = .restricted, config = .missing, consent = .revoked, network = .offline` | `F5` banner; five-fragment caption or the counted form; AX budget per §1.6 |
| Voice missing, eligible | `targetVoice = .missing, consent = .granted, config = .verified, broker = .reachable` | `T02a`: text + `Play with Azure voice` + no-voice line |
| Voice missing, blocked | `targetVoice = .missing, consent = .declined` | `T02b`: text + no-voice line, no cloud action, no `Retry audio` |
| Voice missing, provider broken | `targetVoice = .missing, consent = .granted, broker = .providerAuthFailed` | `T02b` (the conjunction fails on `reachable`), text intact |
| Local capability unbuilt | `localMT = .unbuilt` | `L01`: `Not available`, no `Type instead` anywhere |
| Local capability unverified | `localMT = .unverified` | identical to unbuilt; fail closed |
| Storage failure | force a Keychain error on save | inline danger, `C` unchanged, previous item intact |
| Background during token entry | `scenePhase → .background` | token draft cleared, covered, nothing written |
| Pre-consent request check | `config = .saved, consent = .neverRequested`, instrumented session | **zero** requests of any kind — there is no control and no probe to make one |

---
## 9. Accessibility

### 9.1 What is inherited, and one implementation correction

Turn-card order, per-line pronunciation, no announcement on partials, Reduce Motion, 44 pt targets with the invisible-slop table, contrast pairs, Increase Contrast and "no colour-only signal" are inherited from base §12.1–§12.7 unchanged. New surfaces use existing tokens only; **no new colour is introduced**.

**Implementation correction (documentation only, carried from matrix v1.0 §7 and `t_38020e76` item 6).** Base §12.3 and §18 name `accessibilityLanguage` as the pronunciation carrier. SwiftUI's `Text` has no such modifier, and the compile-verified candidate uses an `NSAttributedString.Key.accessibilitySpeechLanguage`-carrying representable (`PronouncedText`). The *behaviour* — each content line pronounced in its own language — is unchanged and non-negotiable; the API named in the base is a shorthand. Implementers must not attempt the non-existent modifier again.

### 9.2 Per-state table

`Order` lists title → explanation → actions; everything a row does not name is base §12.1/§12.2 unchanged. `Focus` names the anchor used **only** when the previously focused element no longer exists.

| ID | Order | Labels / roles / hints | Announcement (once, from the transition) | Focus after the change | Modal / dismissal | AX · width · contrast |
|---|---|---|---|---|---|---|
| **B01** | banner title → body → HU → DE → `Open Settings` | title carries `.isHeader`; body static, no hint; action hint `a11y.hint.openAppSettings.config` | `Translation service not set up. Open Settings.` | talk button exists → **keep focus**; value becomes `Unavailable, Not set up` | none | title 1 line at 320 pt (30 chars); body ≤ 3 lines; warn on warnTint 6.25 / 9.08 |
| **B02** | as `B01` | action hint `a11y.hint.openAppSettings.token`; the card's reason element is static, not a button | pre-turn `The token was rejected. Open Settings.` · mid-turn `Translation failed. Service access denied. Retry unavailable.` | pre-turn: talk button → **keep**; mid-turn: `anchor.card.<turnID>.status` | none | reason 12 pt secondary on card 8.23 / 8.55; `Rejected` value danger 7.09 / 8.39 |
| **B03** | sheet: title → lead → HU/DE pairs (3 rows, 6 elements) → conditional voice row → `Both of us agree — turn on` → `Not now` | `accessibilityViewIsModal`; title `.isHeader`; affirm hint `a11y.hint.consentAgree`; decline hint `a11y.hint.consentNotNow`; scrim and grabber not focusable | on present, the title only (`.screenChanged`); on dismissal `Cloud translation not turned on.`; on affirm `Cloud translation is on for this conversation. Tap a language to speak.` | title on present; on affirm `anchor.dock`; on decline `anchor.banner` | C1 modal; scrim/grabber/escape = `Not now` | title 2 lines centred; body scrolls at AX5 with actions pinned; inkPrimary on card 18.85 / 15.40 |
| **B04a** | title → body → HU → DE → `Review` | action hint `a11y.hint.reviewConsent` | `Cloud translation is off. Review.` | talk button → **keep**; value `Unavailable, Cloud off` | none | as `B01` |
| **B04b** | as `B04a` | same hint; the card's status line is static | `Cloud translation is now off. Anything already sent is not recalled.` (fired at the Privacy transition, not on arrival) | on Privacy `anchor.privacy.consent.status`; on Conversation nothing moves | none | as `B01` |
| **B05a** | base `E2` order, unchanged | unchanged hints (`Try again` = `Checks the connection again. Nothing is sent.`) | `You’re offline. Try again.` | talk button → **keep**; value `Unavailable, Offline` | none | unchanged from base |
| **B05b** | title → body → HU → DE → `Try again` | hint `a11y.hint.tryAgain.b05b`; no `Open Settings` in this row | `The service can’t be reached. Try again.` | `Try again` while it exists, then `anchor.dock` | none | as `B01` |
| **B05c** | title → body → HU → DE → `Open Settings` | hint `a11y.hint.openAppSettings.serviceUnavailable`; the Settings row reads label → pill → subline → detail as one element | `The service isn’t available. Open Settings.` | **focus is kept wherever it was** — an enabled dock means the banner never steals focus | none | as `B01`; the dock caption is absent in this state |
| **B06a** | card: header → source → status line → sent line → `Retry` | sent line static, 12 pt secondary; `Retry` value `Unavailable, Offline` / `Unavailable, Service unreachable` while the banner stands | `Connection lost while listening. Recording stopped.` | `anchor.card.<turnID>.status` (`Stop` disappeared) | none | sent line ≤ 2 lines at 12 pt; secondary on card 8.23 / 8.55 |
| **B06b** | card: header → source → `Translation failed` → reason → sent line → `Retry` | same; `Cancel` is absent, so nothing is lost from the order | `No connection. Translation stopped.` | `anchor.card.<turnID>.status` (the focused `Cancel` disappeared) | none | as `B06a` |
| **B07** | — | — | `Back online.` | keep focus; if it was inside the departed banner, `anchor.dock` | none | — |
| **F8** | card: header → source → footer line → `Retry` | footer static; hint `a11y.hint.retry.consentOff` | none of its own — the revocation announcement covers the frame | `anchor.card.<turnID>.status` | none | footer 12 pt secondary; no glyph, no danger ink |
| **T01** | base card order, unchanged | value `Playing` while active | none (the target announcement already fired) | unchanged | none | unchanged |
| **T02a** | card: header → source → target label → target → play control → audio line | audio line static; label `a11y.label.playCloud`; hint `a11y.hint.playCloud`; value `Preparing` during the dots, then `Playing` | `Playing with the Azure voice.` — on start only | unchanged play control | none | audio line ≤ 2 lines at 12 pt; secondary 8.23 / 8.55 |
| **T02b** | base `F2` order, unchanged | play disabled, value `Unavailable`; the Settings row is a **link** (not a button), hint `a11y.hint.spokenContent` | base `Audio unavailable, text only` | unchanged | none | unchanged |
| **L01** | Settings row: label → subline → pill, one element | pill is `static text` inside the row label; **no** `button` trait, no chevron | none (true from launch — no transition) | unchanged | none | pill in inkSecondary 8.23 / 8.55; never colour-only |

### 9.3 Focus anchors — six, and nothing else

| Anchor | Where it lands | Used by |
|---|---|---|
| `anchor.dock` | the first talk button (the dock container when both are disabled) | `B04b` on Conversation, `B07`, any loss of focus inside a departed banner, the iOS-Settings round trip, after a consent grant |
| `anchor.banner` | the banner's action row (first button) | any rank hand-off where the banner that held focus was replaced and its action disappeared; `B04a` after a decline |
| `anchor.card.<turnID>.status` | the affected card's status line (fallback `anchor.card.<turnID>`, the container, read from its header) | `B02` mid-turn, `B06a`, `B06b`, `F8` |
| `anchor.settings.service` | the first unset or refused row of Translation service; on `B05c`, the `Private broker` row | `B01`, `B02`, `B05c` |
| `anchor.privacy.consent` | the `Cloud translation` block in Privacy (fallback for the row below) | sheet opened from Privacy, on any dismissal |
| `anchor.privacy.consent.status` | the Privacy block's **status line** | revocation confirmed (`T56`) |

Rules: a control that still exists is **never** replaced by an anchor — focus is kept and only its value changes. A disabled element that is still in the tree counts as existing. An anchor is used only when the focused element is gone. A restore never scrolls the list unless the target is off-screen and never re-announces the card it lands on. **No anchor may point at a control on another screen** — that is why revocation lands on the status line and not on the dock.

### 9.4 Dynamic Type, width, contrast (testable)

| Surface | Base | AX3 | AX5 | 320 pt | Contrast (light / dark) |
|---|---|---|---|---|---|
| Banner title | 14 / 19, 650 | 16 / 21.5 | 21 / 28 | 1 line for every new title (≤ 30 chars) | warn on warnTint 6.25 / 9.08; danger on dangerTint 6.09 / 7.49 |
| Banner body | 12.5 / 17 | 14.5 / 20 | 19 / 25 | ≤ 3 lines, never truncated | as title |
| Paired HU/DE block | 14 / 19.5 | 16 / 22 | 21 / 27 | label column 64 pt, text column wraps | inkPrimary on card 18.85 / 15.40 |
| Dock caption | 11.5 / 15, **2 lines** | 14.5 / 20, **3 lines** | 17 / 22, **4 lines** | counted overflow beyond the budget; no smaller type | inkSecondary on app bg **7.38 / 9.61** |
| Card sent-state line | 12 / 16 | 13.5 / 18 | 17 / 22 | ≤ 2 lines | inkSecondary on card 8.23 / 8.55 |
| Card audio line (`T02a`) | 12 / 16 | 13.5 / 18 | 17 / 22 | ≤ 2 lines | inkSecondary on card 8.23 / 8.55 |
| Settings row subline | 11.5 / 15 | 13.5 / 18 | 17 / 21 | wraps, no truncation | inkSecondary on card 8.23 / 8.55 |
| Settings pills | 12 / 16, 650 | 14 | 17 | `Set up`, `Not set up`, `On`, `Off`, `Not available` all fit | ok on card 6.52 / 9.33 |
| `C-ENTRY` fields | 17 / 22 | 20 / 26 | 24 / 31 | field min height 44 pt; keyboard does not cover `Save` | inkPrimary on panel 16.03 / 13.87 |
| Consent sheet title | 23 / 29, 700 | 26 / 33 | 31 / 39 | 2 lines, centred | inkPrimary on card 18.85 / 15.40 |
| Inline field errors | 12.5 / 17 | 14.5 / 20 | 19 / 25 | ≤ 2 lines | danger on card 7.09 / 8.39 |
| Control boundaries | — | — | — | every control ≥ 44 × 44 pt hit | borderControl on card 3.45 / 5.04; on app bg 3.09 / 5.67 |

The banner title ramp is derived, not re-pinned: title = body role + 1.5 pt at every step, weight 650 — exactly what the base frames draw at base (14 / 12.5). Every text pair is ≥ 4.5 : 1 and every control boundary ≥ 3 : 1, computed from the base §14.1 literals (the pairs above are the base §14.3 measurements, unchanged; the ten pairs were recomputed independently during desk QC and reproduce exactly, including inkSecondary-on-app-bg 7.38 / 9.61).

**Increase Contrast:** every new outline (field, screen hairline, pill ring, disabled talk button) uses `--borderControl` at full strength; the token field gains a 1 pt `--borderControl` border so it survives greyscale; the danger `Rejected` value keeps its word, so nothing depends on hue. **No colour-only signal:** every new state carries a word — `Rejected`, `Token rejected`, `Cloud off`, `Not set up`, `Service unreachable`, `Service unavailable`, `Not available`. **Narrow width:** each new banner is the base banner component; at 320 pt the paired block uses the 64 pt label column with a wrapping text column, the action row keeps 10 pt between buttons and 34 pt buttons with 44 pt hits, and nothing is clipped or pushed off-screen. **Landscape** is unsupported, as in base §13.3.

### 9.5 Modals

**Consent sheet.** On present `.screenChanged` to the title; focus trapped; the scrim is not focusable; the grabber is decorative and not focusable; scrim tap, drag-to-dismiss and escape all equal `Not now` (never `agree`). **There is no default, preselected or auto-focused affirmative control** — the sheet opens with focus on the title, not a button, so a stray double-tap cannot agree. Return focus: from a talk tap → that talk button if it is still enabled, otherwise `anchor.banner`; from Privacy → `anchor.privacy.consent`.

**`C-ENTRY`.** Traversal back → title → `Address` label → address field → `Token` label → token field → footer → `Save` → `Clear`. Focus lands on the **address** field on present (fields are the reason the screen exists), `.screenChanged`. The token field announces as a **secure text field** with label `Token` and value `Empty`/`Entered`; no hint and no announcement repeats input. `Save` is disabled while the address field is empty or whitespace; a disabled control still receives focus and reads its value. After a failed save, focus returns to the field that failed and the inline error is announced once, **never** moving focus by announcement.

**Revocation alert.** System alert; destructive action last in traversal and never the default; on confirm focus moves to `anchor.privacy.consent.status` (§3.6).

### 9.6 One-shot announcement discipline

Every announcement is emitted **from a state transition**, never from a `body` evaluation. Additional rules:

* A banner that is merely re-rendered (same rank, same condition, e.g. after rotation) is not re-announced.
* A banner **replacement** announces only the new banner — never "and also…" for the one it displaced. The caption and the Settings rows carry the coexisting conditions.
* No announcement contains a token, a character count, an origin URL, a duration, a percentage or a partial transcript.
* Two changes in one frame (e.g. `B04b` banner + `F8` card) announce **once** — the banner text — and the card is read on focus.
* Announce the **title, then the action label**; add a second clause only where the title alone would leave a false impression (`B04b`'s "not recalled", `B06`'s "stopped", `F8`'s "nothing new"). Never the body: it is one swipe away.
* Nothing is announced while the iOS permission prompt is up.
* Nothing is announced for a change that happened on a screen the user is not looking at.

---

## 10. Copy deck — closed

Same rules as base §17: the deck is **closed**, chrome is English, HU/DE renders only on the designated paired surfaces, and nothing outside the deck may be rendered. `⏎` = break, `%@` = substitution, ` · ` = U+00B7 with normal spaces, `’` (U+2019) and `…` (U+2026) ship.

The deck is three layers: **base §17** (retained), **this delta's additions** (§10.2–§10.5), and the **reserve** (§10.6, never rendered).

### 10.1 Base §17 — retained intact, with one character-only edit and two supersessions

Base §17.1–§17.7 (131 English keys, 18 reserve keys, 9 paired rows) is retained **verbatim** and is not re-listed here; it is pinned by digest in the manifest and by `docs/INDEX.md` → `docs/translation-ux-spec.md` in the shipped tree. One exception, character-only, no wording change and no review needed:

| Key | Was | Ships as |
|---|---|---|
| `banner.offline.title` | `You're offline` (ASCII apostrophe) | `You’re offline` (U+2019) |
| `banner.pair.title` | ASCII apostrophe | U+2019 |
| `banner.pair.body` | ASCII apostrophe in `isn't` | U+2019 |

Reason: a mechanical closed-deck typography check that scans the whole deck, not just the delta, would otherwise report three hits that are not regressions. The strings are otherwise identical; the accepted v1.1 deck (`t_4f7272c5`) keeps its frames and is not regenerated.

**Suppressed-but-retained base keys.** These base §17 rows stay in the deck and **must never render** under `L01`: `dock.typeInstead`, `banner.offlineTyped.title`, `banner.offlineTyped.body`, `typed.*` (title, subtitles, placeholder, segments, action, error), `sheet.pair.onDevice`, `card.typedOnDevice`, `settings.packs.pill.installed`, `settings.packs.pill.notInstalled` and `settings.packs.subline` (the base subline is false in this build and is replaced by `settings.offline.subline.notAvailable`). They are retained because a later delta that ships a verified local engine revives them unchanged — not because anything may draw them.

Three base **clauses** are superseded, not retained: the reason vocabulary closure in base §4.5 (seven → ten, §6.4), the `SET-1` row count in base §10 ("seven rows" → nine, §2.1), and the caption capacity rule in base §6.3.1 (extended, §1.6). Two base **strings** keep their value and lose their surface: `action.openSettings` remains `Open iOS Settings` and is **never** reused for the app's own Settings (`action.openAppSettings` is a different destination — do not alias).

**Two base §17.5 rows are superseded as strings (v1.2; desk QC `F-01`, `F-02`).** Base §17.5 is otherwise retained; these two rows must not ship, and both are tombstoned in §10.8:

| Key | Base string — must not ship | Ships instead | Where |
|---|---|---|---|
| `infoPlist.micUsage` | `Híd uses the microphone only while you hold a turn. Your speech is processed to translate it.` | `infoPlist.micUsage` = `Híd uses the microphone only while you hold a turn.` (§10.2) | iOS microphone permission dialog |
| `privacy.storage.body` | `Turns live in memory while the app is open. Nothing is written to storage, backed up or added to a history. Closing the app or tapping Clear removes them.` | `privacy.storage.turns` (§10.2), with `privacy.storage.token` beside it and the close/Clear boundary in §3.7 | Privacy › Storage block, under the retained label `privacy.storage.title` = `Storage` |

The first row keeps its **key** and loses the processing clause: the key is what `Info.plist` requires, the claim is what this build cannot support (§4.1). The second loses the key as well — one fact, one sentence (§3.7) — and the sentence that survives is the one already issued for that fact. Counted: base §17 now has **five** rows that do not ship as written, the three character-only edits above plus these two, and every one of them is listed here rather than left to inference.

### 10.2 English deck — delta (new and changed)

| Key | String | Surface | Status |
|---|---|---|---|
| `banner.config.title` | `Translation service not set up` | `B01` title | unchanged |
| `banner.config.body` | `Add the broker address and the token in Settings.` | `B01` body | changed |
| `banner.token.title` | `The token was rejected` | `B02` title | changed |
| `banner.token.body` | `The service did not accept the token saved on this iPhone.` | `B02` body | unchanged |
| `banner.consentOff.title` | `Cloud translation is off` | `B04a` title | unchanged |
| `banner.consentOff.body` | `Every turn needs your agreement before anything is sent.` | `B04a` body | unchanged |
| `banner.consentRevoked.title` | `Cloud translation is now off` | `B04b` title | unchanged |
| `banner.consentRevoked.body` | `You turned it off. Anything already sent is not recalled.` | `B04b` body | unchanged |
| `banner.unreachable.title` | `The service can’t be reached` | `B05b` title | unchanged |
| `banner.unreachable.body` | `Your iPhone is online, but the service didn’t answer.` | `B05b` body | unchanged |
| `banner.serviceUnavailable.title` | `The service isn’t available` | `B05c` title | new |
| `banner.serviceUnavailable.body` | `It answered, but cloud translation is not available on it. The phone’s owner has to fix it.` | `B05c` body | new |
| `action.openAppSettings` | `Open Settings` | `B01`, `B02`, `B05c` | unchanged |
| `action.reviewConsent` | `Review` | `B04a`, `B04b`, Privacy | changed |
| `action.tryAgain` | `Try again` | `B05a`, `B05b`, `F2-cloud` | base |
| `action.notNow` | `Not now` | the sheet, `P1`, `E1-mic-denied` only | base, scope narrowed |
| `alert.consentOff.title` | `Turn off cloud translation?` | revocation alert title | new |
| `alert.consentOff.body` | `Nothing new will be sent. What was already sent can’t be recalled.` | revocation alert body | new |
| `alert.consentOff.cancel` | `Cancel` | revocation alert, left | new |
| `alert.consentOff.confirm` | `Turn off` | revocation alert, right, danger | new |
| `alert.brokerClear.title` | `Clear the broker settings?` | `Clear` alert title | new |
| `alert.brokerClear.body` | `Speech and text are unavailable until the broker is set up again. This removes the settings from this iPhone only.` | `Clear` alert body | new |
| `alert.brokerClear.cancel` | `Cancel` | `Clear` alert, left | new |
| `alert.brokerClear.confirm` | `Clear` | `Clear` alert, right, danger | new |
| `dock.caption.brokerMissing` | `Not set up` | caption rank 3 | new |
| `dock.caption.tokenRejected` | `Token rejected` | caption rank 4 | new |
| `dock.caption.consentOff` | `Cloud off` | caption rank 5 | unchanged |
| `dock.caption.brokerUnreachable` | `Service unreachable` | caption rank 7 | new |
| `dock.caption.serviceUnavailable` | `Service unavailable` | caption rank 7 | new |
| `dock.caption.overflow` | `%1$@ + %2$d more` | caption overflow | new |
| `consent.title` | `Cloud translation for this conversation` | sheet title | changed |
| `consent.lead` | `Both of you must agree. Until you do, nothing leaves this iPhone. After that, speech and text go through the owner’s private broker to Microsoft Azure Speech and Translator in Europe.` | sheet lead | changed |
| `consent.agree` | `Both of us agree — turn on` | sheet affirm | changed |
| `toast.consentOn` | `Cloud translation is on — tap a language to speak` | 4 s toast after grant | unchanged |
| `settings.service.broker.label` | `Private broker` | Settings row + `C-ENTRY` title | new |
| `settings.service.broker.pill.setUp` | `Set up` | Settings pill | new |
| `settings.service.broker.pill.notSetUp` | `Not set up` | Settings pill | new |
| `settings.service.broker.subline.notSetUp` | `Speech and text can’t be sent until the broker is set up.` | Settings subline | new |
| `settings.service.broker.subline.saved` | `Saved — not verified yet.` | Settings subline | new |
| `settings.service.broker.subline.verified` | `Verified %@.` | Settings subline | new |
| `settings.service.broker.subline.rejected` | `The broker rejected the token. Replace it.` | Settings subline, danger ink | new |
| `settings.service.broker.subline.notReachable` | `Not reachable.` | Settings subline | new |
| `settings.service.broker.detail.cloudDisabled` | `Cloud speech is not enabled on the broker.` | Settings detail, 2nd line | new |
| `settings.service.broker.detail.providerAuth` | `The broker’s provider credentials were rejected.` | Settings detail, 2nd line | new |
| `settings.service.broker.detail.lastError` | `Last error: Service unavailable.` | Settings detail, 2nd line | new |
| `settings.service.consent.label` | `Cloud translation` | Settings row | new |
| `settings.service.consent.pill.on` | `On` | Settings pill | new |
| `settings.service.consent.pill.off` | `Off` | Settings pill | new |
| `settings.service.consent.subline.on` | `This conversation only. Both people must agree.` | Settings subline | new |
| `settings.service.consent.subline.off` | `Off for this conversation.` | Settings subline | new |
| `settings.offline.pill.notAvailable` | `Not available` | Offline row pill | new |
| `settings.offline.subline.notAvailable` | `Not available in this build. Speech and text need a connection.` | Offline row subline | new |
| `broker.setup.title` | `Private broker` | `C-ENTRY` nav title | new |
| `broker.setup.field.address` | `Address` | `C-ENTRY` field label | new |
| `broker.setup.field.token` | `Token` | `C-ENTRY` field label | new |
| `broker.setup.token.placeholder.empty` | `Paste or type the token` | placeholder, no item stored | new |
| `broker.setup.token.placeholder.saved` | `Token saved` | placeholder, item present | new |
| `broker.setup.footer` | `Saved on this iPhone only. The token is never shown again, and an empty field keeps it.` | `C-ENTRY` footer | new |
| `broker.setup.save` | `Save` | `C-ENTRY` primary | new |
| `broker.setup.replace` | `Replace token` | `C-ENTRY` primary after a character | new |
| `broker.setup.clear` | `Clear` | `C-ENTRY` secondary, danger | new |
| `broker.setup.error.address` | `Enter a full https:// address.` | `C-ENTRY` inline error | new |
| `broker.setup.error.tokenEmpty` | `Enter the token.` | `C-ENTRY` inline error | new |
| `broker.setup.error.storage` | `Couldn’t save the settings. Nothing changed.` | `C-ENTRY` inline error | new |
| `privacy.consent.status.on` | `On for this conversation.` | Privacy status line | new |
| `privacy.consent.status.declined` | `Off — you declined.` | Privacy status line | new |
| `privacy.consent.status.revoked` | `Off — you turned it off during this conversation.` | Privacy status line | new |
| `privacy.consent.status.notAsked` | `Off — not asked yet.` | Privacy status line | new |
| `privacy.audio.title` | `Translated audio` | Privacy block title | carried |
| `settings.section.service` | `Translation service` | Settings section label | carried |
| `privacy.consent.turnOn` | `Turn on` | Privacy action | new |
| `privacy.consent.turnOff` | `Turn off` | Privacy action, danger | changed |
| `privacy.data.body` | `While a turn runs, the sound of your speech goes through your own broker to Microsoft Azure Speech. The final text of that turn goes to Microsoft Azure Translator. Processing happens in Europe.` | Privacy › Audio and text | changed |
| `privacy.data.retention` | `Partial transcripts are never translated and never stored. What Microsoft keeps after processing is governed by its own terms, not by Híd.` | Privacy › Audio and text, 2nd paragraph | changed |
| `privacy.audio.body` | `A translation is spoken by a voice installed on this iPhone. When no voice matches German or Hungarian, Azure speaks the final translated text instead — only when you tap play.` | Privacy › Translated audio | changed |
| `privacy.storage.token` | `The broker address and token are stored on this iPhone only, never synced and never shown again. They are not part of the conversation, and clearing the conversation does not remove them.` | Privacy › Storage | new |
| `privacy.storage.turns` | `Turns stay in memory for this conversation only, and the app saves nothing. The broker keeps no copy.` | Privacy › Storage | new |
| `infoPlist.micUsage` | `Híd uses the microphone only while you hold a turn.` | iOS microphone permission dialog (`NSMicrophoneUsageDescription`) | base, narrowed |
| `card.playCloudVoice` | `Play with Azure voice` | `T02a` control | new |
| `card.noVoice` | `No voice for %@ on this iPhone` | `T02a` / `T02b` footer | base, reused |
| `card.reason.connectionLostWhileListening` | `Connection lost while listening` | `F3` (`B06a`) | new |
| `card.reason.serviceAccessDenied` | `Service access denied` | `F1-failed` (`B02` mid-turn) | new |
| `error.consentOff` | `Cloud translation is off` | `F8` footer | changed |
| `sheet.pair.blocked` | `Starting a turn needs the service.` | language-sheet subtitle while a start-blocker is true | carried |
| `sheet.pair.unavailableRow` | `Unavailable` | language-sheet row subline while blocked | carried |
| `card.sentState.speechSent` | `Speech already sent is not recalled.` | `B06a`, `B06b` before dispatch | carried |
| `card.sentState.textSent` | `The text was sent before the connection dropped.` | `B06b` after dispatch | carried |

`card.reason.*` is a deliberate extension of the base `error.*` family for the two delta reasons; the two families do not alias, and no other `card.reason.*` key exists. `card.statusLine` (`Not translated · %@`) composes the `F8` footer with `error.consentOff`. `infoPlist.micUsage` keeps its base **key** — that key is the `Info.plist` key — and ships a narrowed string (§10.1); it is one deck entry, not an alias of the base row.

### 10.3 Paired (bilingual) surfaces — the only HU/DE that ships

Every row is a shipping candidate **provisional pending the native review** logged as the delta's open item 5 (§12.4). English chrome is unchanged; each set is two keys, `<set>.hu` and `<set>.de`, separate elements, HU first, each carrying its own speech language. Nothing is concatenated into one bilingual string.

| Key set | Hungarian | German | Status · note |
|---|---|---|---|
| `banner.paused.paired` | `A fordítás most nem működik. A telefon tulajdonosának kell megoldania.` | `Die Übersetzung funktioniert gerade nicht. Der Besitzer des Telefons muss das beheben.` | unchanged — used by **three** banners (`B01`, `B02`, `B05c`); one sentence, no token, no broker, no vendor |
| `banner.consentDeclined.paired` | `A beszélgetéshez hozzájárulás kell, mielőtt bármi elküldésre kerül.` | `Für dieses Gespräch ist eine Zustimmung nötig, bevor etwas gesendet wird.` | unchanged |
| `banner.consentRevoked.paired` | `Ön kikapcsolta. A már elküldött tartalom nem visszahívható.` | `Sie haben es ausgeschaltet. Bereits gesendetes Material wird nicht zurückgeholt.` | unchanged |
| `banner.unreachable.paired` | `Az iPhone online van, de a szolgáltatás nem válaszolt.` | `Das iPhone ist online, aber der Dienst hat nicht geantwortet.` | unchanged |
| `consent.sheet.row.leaves` | `A kör hangja és a kör végleges szövege kerül továbbításra. A részleges szöveg nem.` | `Die Tonspur eines Beitrags und sein endgültiger Text werden übertragen. Teiltranskripte nicht.` | what leaves; names the object and what is not sent |
| `consent.sheet.row.processors` | `Az Ön saját szervere továbbítja a Microsoft Azure Speech és Translator szolgáltatásnak. A feldolgozás Európában történik.` | `Ihr eigener Server leitet alles an Microsoft Azure Speech und Translator weiter. Die Verarbeitung findet in Europa statt.` | who processes it, and where; vendor names untranslated |
| `consent.sheet.row.retention` | `A Híd nem menti a beszélgetést. A kész körök csak az app memóriájában maradnak, amíg be nem zárja az appot, vagy amíg nem töröl mindent.` | `Híd speichert das Gespräch nicht. Fertige Beiträge bleiben nur im Arbeitsspeicher der App, bis Sie die App schließen oder alles löschen.` | **changed** — the two layers this row can carry; makes **no** processor-retention claim |
| `consent.sheet.row.voice` | `Ha nincs a telefonon megfelelő hang, a lefordított szöveget az Azure hangja olvassa fel — csak ha megérinti a lejátszást.` | `Fehlt die passende Stimme auf dem iPhone, liest die Azure-Stimme den übersetzten Text vor — nur wenn Sie die Wiedergabe antippen.` | conditional: rendered only when the exact target voice is missing; never a pre-emptive opt-in |
| `mic.rationale.body` | `A mikrofon csak akkor kapcsol be, amikor éppen beszél. A Beállításokban bármikor kikapcsolhatja.` | `Das Mikrofon wird nur aktiv, während Sie sprechen. Sie können es jederzeit in den Einstellungen ausschalten.` | microphone use only; no processing claim |

**Unchanged baseline paired rows that persist:** `B05a` (offline), microphone denied, microphone restricted, the clear alert. **Not paired, and must not gain a paired row:** `C-ENTRY`, the broker pill, sublines and detail lines, the credential reason line, both alerts, every Settings row — and `B05c`, which reuses the shared sentence rather than gaining its own.

Layout consequence: the three disclosure rows are **three rows of two elements each** (HU then DE), plus the conditional row — six elements, eight with the voice row. The sheet no longer has one three-sentence paragraph.

### 10.4 Accessibility deck

| Key | String | Where | Status |
|---|---|---|---|
| `a11y.token.label` | `Token` | `C-ENTRY` secure field label | new |
| `a11y.token.value.empty` | `Empty` | `C-ENTRY` secure field value | new |
| `a11y.token.value.entered` | `Entered` | `C-ENTRY` secure field value | new |
| `a11y.dock.summary.disabled` | `%@. Two talk buttons, disabled.` | dock summary while disabled; `%@` = **all** true fragments joined by `. `, uncollapsed | new |
| `a11y.value.unavailable.reason` | `Unavailable, %@` | value of both talk buttons and of a dead card's `Retry`; `%@` = every true fragment in rank order, joined by `, `, **uncollapsed** | new |
| `a11y.hint.openAppSettings.config` | `Opens Settings, where the address and token are entered.` | `B01` action | new |
| `a11y.hint.openAppSettings.token` | `Opens Settings, where the token is replaced.` | `B02` action | new |
| `a11y.hint.openAppSettings.serviceUnavailable` | `Opens Settings, where the reason is explained.` | `B05c` action | new |
| `a11y.hint.reviewConsent` | `Opens the agreement, which you can decline.` | `B04a`/`B04b` action | new |
| `a11y.hint.tryAgain.b05a` | `Checks the connection again. Nothing is sent.` | `B05a` action | new |
| `a11y.hint.tryAgain.b05b` | `Tries your broker again. No speech or text is sent.` | `B05b` action | changed |
| `a11y.hint.retry.consentOff` | `Asks for the agreement again. Nothing is sent until you agree.` | `F8` `Retry` | new |
| `a11y.hint.consentAgree` | `Turns on cloud translation for this conversation. No turn starts until you tap a language.` | sheet affirm | new |
| `a11y.hint.consentNotNow` | `Leaves cloud translation off. Nothing is sent.` | sheet decline | new |
| `a11y.hint.spokenContent` | `Opens iOS Settings, Spoken Content.` | `T02b` link row | new |
| `a11y.label.playCloud` | `Play the %@ translation with Azure voice` | `T02a` control | new |
| `a11y.hint.playCloud` | `Plays the final translated text with the Azure voice.` | `T02a` control | new |
| `a11y.announce.b01` | `Translation service not set up. Open Settings.` | `B01` appears | new |
| `a11y.announce.b02` | `The token was rejected. Open Settings.` | `B02` appears, pre-turn | new |
| `a11y.announce.b02.midTurn` | `Translation failed. Service access denied. Retry unavailable.` | `B02` lands mid-turn | new |
| `a11y.announce.b04a` | `Cloud translation is off. Review.` | `B04a` appears | new |
| `a11y.announce.b04b` | `Cloud translation is now off. Anything already sent is not recalled.` | `B04b` appears | new |
| `a11y.announce.b05a` | `You’re offline. Try again.` | `B05a` appears | new |
| `a11y.announce.b05b` | `The service can’t be reached. Try again.` | `B05b` appears | new |
| `a11y.announce.b05c` | `The service isn’t available. Open Settings.` | `B05c` appears | new |
| `a11y.announce.b06r` | `Connection lost while listening. Recording stopped.` | `B06a` | new |
| `a11y.announce.b06t` | `No connection. Translation stopped.` | `B06b` | new |
| `a11y.announce.b07` | `Back online.` | `B07` | new |
| `a11y.announce.consentGranted` | `Cloud translation is on for this conversation. Tap a language to speak.` | after the affirm | new |
| `a11y.announce.consentDeclined` | `Cloud translation not turned on.` | `Not now`, scrim, grabber, escape | new |
| `a11y.announce.consentRevoked` | `Cloud translation off. Nothing new will be sent.` | revocation confirmed | new |
| `a11y.announce.consentRevoked.midTurn` | `Cloud translation off. Nothing new will be sent. The turn stopped.` | revocation during capture or translation | new |
| `a11y.announce.brokerSaved` | `Broker settings saved. Not verified yet.` | after `T38` — replaces the dropped toast | new |
| `a11y.announce.brokerRejected` | `The broker rejected the token. Replace it in Settings.` | after a credential code | new |
| `a11y.announce.playingCloud` | `Playing with the Azure voice.` | cloud playback starts | new |
| `a11y.announce.micRationaleDismissed` | `Microphone not turned on.` | `P1` dismissed | new |
| `a11y.announce.listening.hu` | `Figyelek. Magyarul beszélhet.` | capture starts, Hungarian speaker — speech language `hu-HU` | new |
| `a11y.announce.listening.de` | `Ich höre zu. Sie können Deutsch sprechen.` | capture starts, German speaker — speech language `de-DE` | new |

The two listening announcements replace the base literals `Listening, Hungarian` / `Listening, German`: the base named the language in English to a reader who may not parse English, and this is the one announcement whose entire job is "the microphone is open for **you**". They are paired-class strings and are issued here, once — not repeated in §10.3.

### 10.5 Caption composition

```
caption = [pair, mic, brokerMissing | tokenRejected, consentOff, offline | brokerUnreachable | serviceUnavailable]
            .filter(isTrue)
            .joined(separator: " · ")
            .collapsedIfOverBudget(lineBudget)
```

Single fragments keep their own keys; no combination is stored as a string; the separator key `dock.caption.separator` is unchanged. The caption is part of the dock's accessibility summary, never a separate focusable element and never a live region. Examples: `Not set up · Offline`; `Microphone off · Not set up · Cloud off · Offline`; and — only if the budget is exceeded — `Microphone off + 3 more` for those same four blockers: one fragment, then the count of the three **not** shown, with the accessibility summary still reading all four uncollapsed. The overflow form never carries two fragments and never counts the visible one, so `+ 1 more` would be wrong for four blockers and `+ 4 more` would double-count the fragment on screen.

### 10.6 Reserve — issued, never rendered

Base §17.3's 18 reserve keys are retained and stay non-rendered. Two delta strings sit in the same class:

| Key | HU | DE | Status |
|---|---|---|---|
| `error.tokenRejected` | `A hozzáférési token elutasítva` | `Zugangstoken abgelehnt` | **withdrawn** — one credential reason only, `Service access denied` |
| `card.sentState.nothingSent` | `Semmi nem került elküldésre.` | `Es wurde nichts gesendet.` | carried as reserve — **no producer in this packet** (revocation renders `F8`, whose footer is `Cloud translation is off`); must not render |

### 10.7 Forbidden strings

* **Auto-resend / auto-retry language:** `Retrying…`, `We’ll try again`, `Sending again`, `Resuming`, `Reconnecting`, `Continue where you left off`, `Your turn was saved`.
* **Deletion promises:** `Deleted`, `Nothing was kept`, `We removed what was sent`, `Erased`, `Nothing stored anywhere`.
* **Connection or quality claims from configuration:** `Connected`, `Verified`, `Working`, `Ready`, `Token valid`, and any green check as a consequence of saving.
* **Credential vocabulary:** `Access token`, `24 characters`, any character count, `••••`, `<token>`, `your-token-here`, `Bearer …`, `example.com`.
* **Generic failure:** `Something went wrong`, `Error`, `Oops`, `Please try again later` as a title.
* **Offline claims:** `Works offline`, `No connection needed`, `On device`, `On-device speech`, `Local mode`, `Typed translation`, `download a pack`.
* **Engine claims:** `HD voice`, `Premium voice`, `AI voice`, or any string implying the service voice is local.
* **Consent vocabulary:** `Disagree`, `Send speech to the service?`, `Review and agree`, `Continue`, `Anonymous`, `End-to-end encrypted`.

**Scope of this list (v1.2; desk QC `F-08`).** Every bullet above bans a **claim**, not a substring, and the scope is two things: **(a) configuration and connection claims** — no string may assert that a save, a retry, a reconnect, a foreground return, a health line or a stored item verified, connected, readied or validated anything — and **(b) titles** — `Error`, `Oops`, `Something went wrong` and `Please try again later` are never a title. Inside that scope exactly four issued strings contain a listed word, and all four are sanctioned:

| String | Key | Why it is inside the scope and not a violation |
|---|---|---|
| `Verified %@.` | `settings.service.broker.subline.verified` | the one positive use; it fires only after a real authenticated request (§2.5, §6.3) — never from a save, a retry, a reconnect, a foreground return or a health line |
| `Saved — not verified yet.` | `settings.service.broker.subline.saved` | the negation: it states the opposite of the banned claim |
| `Broker settings saved. Not verified yet.` | `a11y.announce.brokerSaved` | the same negation, spoken once after a save |
| `Last error: Service unavailable.` | `settings.service.broker.detail.lastError` | `Error` as the label of a detail line — never a title, never a claim about the credential |

Everything else is a defect: a positive `Verified` outside `.subline.verified`, any `Connected` / `Working` / `Ready` / `Token valid`, any `Error` / `Oops` / `Something went wrong` title, and any deletion, offline, engine or consent-vocabulary string from the bullets above.

### 10.8 Tombstones — withdrawn, must not ship, must not be aliased

**23 rows.** Each row is a string, a slot or a rule that must not ship and must not be aliased to a live key. The last two are the base §17.5 rows superseded in v1.2 (§10.1).

| Withdrawn | Where it was | Why |
|---|---|---|
| `Service not set up` / `card.reason.brokerNotSetUp` | delta v1.0 §6.4, matrix §6.7 | no reachable producer; vocabulary closes at ten |
| `Check connection`, slot `broker.setup.check` | delta v1.0 §2.2, §7.4, `T47`/`T50` | no protected content-free call exists in the contract |
| the bearer-carrying probe and "a probe may set `C3`" | rulings §1.13, matrix §4.3 | withdrawn with `Check connection`; `C3` only from a credential code on a real request |
| `The service can’t be reached` **for `cloud.*` / provider-auth codes** | delta v1.0 §6.1/§6.5, `T49` | false when the broker answered; those codes render `B05c` |
| `Broker unreachable` as a caption fragment | delta v1.0 §2.4 | the fragments are `Service unreachable` / `Service unavailable` |
| `T38` toast `Broker settings saved` | delta v1.0 §8.2 | no dock on a pushed screen; row change + `a11y.announce.brokerSaved` |
| "may still arrive" (revocation alert) | delta v1.0 §4.6 | promises a surface the app is forbidden to render |
| `Nothing from the conversation is kept after the turn.` | rulings §1.5, delta v1.0 §4.2/§7.2 | contradicted by the session's own cards; three-layer wording replaces it |
| "Nothing is kept", "nothing stored **anywhere**", any processor retention figure | delta v1.0 §4.2/§7.2 | unsupported claim about a processor we do not control |
| the `45 %` caption cap, "caption renders at the AX3 size", "may grow to six lines", "six fragments" | matrix §3.3/§4.5/§5.4/§8, delta v1.0 §2.4 | replaced by the §1.6 budget table and the five-fragment maximum |
| `Listening, Hungarian` / `Listening, German` as literals | base §12.2, matrix §7.5 | unkeyed, and English for a reader who may not parse it |
| `Unavailable, <fragment>` as an unprefixed concatenation | matrix §7.2 | replaced by `a11y.value.unavailable.reason` |
| `, heading` as a deck string | matrix §7.1, §7.5 | platform-composed from the header trait (§10.9) |
| `Send speech to the service?`, `Review and agree` as a banner label, `Not now` on `B01`/`B02`/`B04`, `Open Settings` on `B05b` | matrix §6.1, delta v1.0 §2.3 | restated so no recut restores them |
| `Access token` as a field or accessibility label, the two Settings sheets, `Remove token`, the four-state consent pill, `audio from the service`, `Play German translation from the service`, `Retry audio` on the cloud path | matrix §6.2/§6.4/§7.6 | restated as still dead |
| `Unavailable` as the Offline pill, `Not in this build. Typed translation is not available.` | matrix §4.1/§6.2 | `Not available` plus the connection sentence |
| `privacy.consent.body`, `consent.fine.leaves/.audio/.off` | matrix §6.2 | folded into the sheet rows; reversibility is a Privacy control. The Privacy block's heading reuses `settings.service.consent.label` — one string, no `privacy.consent.title` alias |
| `dock.caption.notSetUp`, `dock.caption.tokenRefused`, `dock.caption.unreachable`, `dock.caption.combined` | matrix §3.3/§6.2 | **renamed, not aliased**: the shipping keys are `dock.caption.brokerMissing`, `dock.caption.tokenRejected`, `dock.caption.brokerUnreachable`; the combined string is replaced by the join rule (§10.5) |
| `settings.broker.label`, `settings.broker.subline`, `settings.broker.value.unset`, `settings.token.label`, `settings.token.subline`, `settings.token.value.saved`, `settings.token.value.unset`, `settings.token.value.rejected`, `settings.token.subl.rejected`, `settings.consent.label`, `settings.consent.pill.notAsked/.agreed/.declined/.revoked`, `settings.consent.subline.notAsked/.agreed/.declined/.revoked` | matrix §6.2/§6.4 | superseded by `settings.service.broker.*` and `settings.service.consent.*` (one row, one pill pair); `settings.token.label` is replaced by the field label `broker.setup.field.token` = `Token` |
| the two Settings sheets' own keys — `broker.sheet.title`, `broker.field.label`, `broker.field.caption`, `broker.invalid`, `broker.saveError`, `token.sheet.title`, `token.sheet.titleReplace`, `token.field.placeholder`, `token.field.caption`, `token.invalid`, `token.saveError`, `action.save`, `action.cancel` | matrix §6.2 | surface is one pushed `C-ENTRY` with `broker.setup.*`; `Cancel` is the navigation back chevron, `Save` is `broker.setup.save` |
| `settings.packs.pill.unavailable`, `settings.packs.subline.unavailable` | matrix §6.2 | superseded by `settings.offline.pill.notAvailable` / `settings.offline.subline.notAvailable` |
| `infoPlist.micUsage` — **base §17.5 wording**, `… Your speech is processed to translate it.` | base §17.5, `t_f0dd2d47` att. 173 | the build cannot support a processing claim at the permission moment; the shipping string is the narrowed `infoPlist.micUsage` (§4.1, §10.2) |
| `privacy.storage.body` — `Turns live in memory while the app is open. …` | base §17.5, `t_f0dd2d47` att. 173 | restated `privacy.storage.turns` inside the same Privacy block and named no credential layer; the fact ships once, as `privacy.storage.turns` (§3.7, §10.2) |

### 10.9 Deck closure — the residue rule

Base §17's mechanical check collects every text node, placeholder **and accessibility label**, and requires the residue to be empty. Four rules make that check passable:

1. **Every visible string is keyed.** §10.2–§10.5 plus base §17 cover every rendered text node — including the one string the platform renders outside our own layout: the iOS permission dialog reads the deck row `infoPlist.micUsage` (§10.2, §4.1), and the deck ships no second copy of it.
2. **Every accessibility string is keyed.** §10.4 covers labels, values, hints and announcements; the eleven that v1.0 left unkeyed are now keys.
3. **`, heading` is a trait, not a string.** Every new banner title, the consent sheet title and the `C-ENTRY` title carry `.accessibilityAddTraits(.isHeader)` — exactly one element each. The deck entry is the title string only.
4. **Eight platform-composed tokens are whitelisted** in the residue check: `heading`, `button`, `link`, `text field`, `static text`, `dimmed`, `adjustable`, `selected`. Any other residue token is a deck defect. The check runs on the accessibility tree, not on the source.

The `P1` dismissal path has its own row (§4.4) and therefore its own announcement — the gap `QC-10(e)` recorded is closed, not documented over.

---

## 11. Acceptance expectations (design-side, checkable without a device)

**Structure**

- [ ] Exactly one banner renders for every combination of the eight ranks; no combination produces two.
- [ ] Every `disabled` dock carries a caption naming every true blocker in the §1.6 order, and no caption renders while `B05c` is the only blocker.
- [ ] Five fragments coexist in the worst case and all five are legible at 390, 320, AX3 and AX5 within the 2/2/3/4 budget; overflow is counted, never ellipsised, never a smaller size.
- [ ] No new surface is a modal over Conversation; the consent decision is a bottom sheet; the two destructive confirmations are system-style alerts.
- [ ] `L01` produces no banner and no rank. `T01` produces no visible change.
- [ ] `B05b` and `B05c` are distinguishable in one test matrix by title, body, action and dock state.

**Copy**

- [ ] Every rendered string appears in §10 or base §17; every string that is rendered exists in exactly one place.
- [ ] The iOS microphone permission dialog reads `Híd uses the microphone only while you hold a turn.` and carries no processing claim (`infoPlist.micUsage`, §10.2); `privacy.storage.body` renders nowhere.
- [ ] No string violates §10.7 **within its stated scope**: no positive `Verified` outside `.subline.verified`, no `Connected` / `Working` / `Ready` / `Token valid`, no `Error` / `Oops` / `Something went wrong` title — the four sanctioned occurrences named in §10.7 are the only ones.
- [ ] `Retry` renders disabled with `a11y.value.unavailable.reason` whenever a gate is closed, and changes nothing while disabled.
- [ ] No string from §10.7 appears anywhere; no string from §10.8 appears anywhere.
- [ ] The reason vocabulary renders only the ten strings of §6.4, each from its own producer.
- [ ] No surface prints the origin in a banner, the token in any form, or a duration/percentage in an announcement.
- [ ] `Not now` appears only on the sheet, `P1` and `E1-mic-denied`; `Review` is the only action on `B04a`/`B04b`.

**Accessibility**

- [ ] Banner traversal is title → body → HU → DE → actions in every state, at every type size.
- [ ] Every announcement fires exactly once per transition, never on a re-render, never while the iOS prompt is up.
- [ ] Removing the focused element lands focus on the named anchor of §9.3 — checked for `B02` mid-turn, `B06a`, `B06b`, `F8`, and revocation; a control that still exists keeps focus and only its value changes.
- [ ] The consent sheet opens with focus on its title, has no preselected affirmative, and every dismissal path yields `CN3`.
- [ ] The token field reads `Token, Empty` / `Token, Entered` and never a value or a length; a screenshot of `C-ENTRY` shows dots; the app-switcher snapshot shows a cover.
- [ ] `P1` dismissal announces once and returns focus to the talk button that opened it.

**Layout and colour**

- [ ] Base / AX3 / AX5 per §9.4, both schemes, 390 / 375 / 320 pt, with no clipped title, no truncated body, no hidden action.
- [ ] Every text pair ≥ 4.5 : 1 and every control boundary ≥ 3 : 1, from the base §14.1 literals.
- [ ] Increase Contrast on: field and control outlines at full `--borderControl`, token field ring present.
- [ ] Greyscale / smart invert: every state still distinguishable by word alone.

**Policy and egress**

- [ ] Nothing is captured, sent, played from the cloud, or retried while `C0`, `C3`, `CN0`/`CN3`/`CN4`, offline, or `broker ≠ reachable`.
- [ ] Zero requests before the first grant — no probe, no pre-warm, no preflight.
- [ ] No automatic action follows a grant, a save, a return from iOS Settings, a foreground or a reconnect.
- [ ] `T02a` never autoplays, even with autoplay on.
- [ ] Revocation mid-turn stops capture, closes the socket, renders `F8`, and the late result never appears.
- [ ] Clear drops consent to `CN0` and leaves the Keychain item untouched; broker `Clear` deletes the item and leaves the conversation alone.

### 11.1 Executable assertions (for a future implementation pass — none has been run)

| # | Assertion |
|---|---|
| A1 | With `C0`, the first talk tap renders `B01` and the instrumented session shows **no connection attempt**. |
| A2 | A valid save produces one atomic Keychain write, no socket, and the subline `Saved — not verified yet.`; the pill never reads `Connected`. |
| A3 | After a save the token field is empty with placeholder `Token saved`; no reveal control and no character count in any accessible property. |
| A4 | An empty token field plus `Save` leaves the stored item unchanged. |
| A5 | `Clear` deletes the item, yields `C0`, applies `B01`, and sends no broker request. |
| A6 | A forced Keychain error leaves the previous item byte-identical and `config` unchanged. |
| A7 | Backgrounding `C-ENTRY` clears the token draft; returning shows an empty field and a covered-then-restored screen. |
| A8 | The consent sheet opens with zero egress and zero capture; no request of any kind exists before `CN2`. |
| A9 | Affirming consent leaves the microphone closed and creates no turn; a second tap is required. |
| A10 | `Not now`, scrim, grabber and escape all produce `CN3` and the identical `B04a` presentation. |
| A11 | Revocation during `S4` produces `F8` with no glyph, no failure title and one footer line; the late response is not rendered and produces no toast. |
| A12 | `B01`, `B02`, `B04`, `B05a`, `B05b`, `B05c` are distinguishable in one matrix by status, caption, action and dock state. |
| A13 | A transport failure never changes `config`; a provider-auth 502 never produces `B02`; `cloud.not_configured` produces `B05c` with the dock enabled. |
| A14 | Reconnect after a failed turn sends nothing and does not open the sheet; the failed card keeps its `Retry`. |
| A15 | With a missing target voice and `CN2 ∧ C1/C2 ∧ online ∧ reachable`, exactly one cloud control appears; with any term false it does not, and `Retry audio` is absent. |
| A16 | A cloud TTS failure keeps the target text at full size and contrast and offers only an explicit retry. |
| A17 | No surface offers `Type instead`, and no copy claims offline translation; the Offline pill reads `Not available`. |
| A18 | The caption names every true blocker in rank order; the overflow form counts the remainder instead of ellipsing; the accessibility summary is never collapsed. |
| A19 | No accessibility label, value, hint or announcement contains the token, its length or the origin. |
| A20 | No log, crash breadcrumb or diagnostics export contains the token, an `Authorization` header or an origin with a query. |
| A21 | The rationale body contains no processing claim; the consent lead names both agreeing, the owner's broker, Azure Speech and Translator, and Europe. |
| A22 | `Clear` drops consent to `CN0` and leaves the Keychain item untouched. |
| A23 | `B05b`'s `Try again` performs one TCP + TLS attempt and carries no HTTP request and no bearer (proxy trace shows no application bytes). |
| A24 | A broker that answers `/v1/healthz` with `status: ok` changes no `config`, no `Verified` and no banner. |

---

## 12. Verification, evidence and what is still open

### 12.1 What kind of document this is

Every statement in this packet is a **requirement** or a **decision**, with one exception class: the facts in §12.2, which are an audit's observations, dated and sourced. No prototype was built from this document, no simulator or device run exists, and no screenshot, egress, latency or accuracy observation backs any clause.

### 12.2 Pinned observations (the only observed facts in this packet)

Source: `t_5ebc2ad3` **att. 259**, `evidence-hosting-audit.txt` (3 771 B, sha256 `9d129286…0af6`), captured **2026-11-26 11:11:51 UTC** on `your-host`. The audit pins its own capture on line 3: repo HEAD `49b0c567bba6fe007e632851e18b6c759b1cd060`, deployed code `28bc68f97e0e7e367196b19305d01b125b24543f`. The docs commit `9918505d708becab61a7f25dec6380b6078b72c2` is **later** and is not what the audit observed; this packet cites it only as the ADR-002 and hosting-docs pin (§13.1). Attachment ids in that card, re-read from the board: 258 = `HANDOFF-t_5ebc2ad3.md`, 259 = `evidence-hosting-audit.txt`, 260 = `hid-hosting-docs-app-snapshot.patch`, 261 = `hid-hosting-docs-canonical.patch`.

| Fact | Observed value |
|---|---|
| Service | `hid-broker.service`, systemd **user** unit, enabled, active since 2026-11-25 07:25:19 UTC |
| Bind | `127.0.0.1:8090` loopback only; nothing on `:443` |
| Mode | `personal`, `attest = not_used`, auth store `memory` |
| Provider keys | `AZURE_SPEECH_KEY` / `AZURE_TRANSLATOR_KEY` **empty** → all three providers `unconfigured` |
| Credential gate | no token → `401 auth.unauthorized`; wrong token → `401 auth.token_invalid`; **correct token → `503 cloud.not_configured`** |
| Minting endpoints | `/v1/session/challenge` and `/v1/session` → `503 auth.attest_unavailable` |
| Schema surface | `/openapi.json` → 404; unknown route → 404 |
| Health | `/v1/healthz` → 200, **unauthenticated**, reports mode, region, provider names and caps |
| Tailnet | `tailscale serve status` empty; `https://your-host.tailnet.ts.net` → `curl` exit 7 (**not published**) |
| Tests at the deployed revision | 174 passed, 2 skipped |
| Config file modes | `env`, `broker-token.txt`, `token.sha256` all `0600`; no secret in the evidence file |

Three consequences, normative for this document: (a) the live provider prerequisite is **absent**, so `B05c` is the state a correctly configured phone actually reaches today; (b) the tailnet origin is **documented but not published**, so the app must not carry it, and no clause may call the service live; (c) `/v1/healthz` answers without a credential and therefore cannot be evidence of verified auth, configured providers or iPhone reachability — liveness is not verification.

### 12.3 Document checks actually run on this recut

| # | Check | Method | Result |
|---|---|---|---|
| 1 | Source pinning | `sha256sum` on all six inputs | base `aaaafd37…bb37` ✓, delta `e1922f30…d2ce4` ✓, matrix `78877ca5…efa8` ✓, rulings `43b4314c…bd3bd` ✓, corrections `63bda40a…7fb2` ✓, notes `e9501c99…be89` (pre-recut) ✓ |
| 2 | Disposition coverage | every `DG-01…16` (16), routed items (7), `F1–F7` (7), `QC-01–10` (10), comment-239 findings (14), `R-01–R-12` (12), baseline carry-forward (6) | 16/16, 7/7, 7/7, 10/10, 14/14, 12/12, 6/6 — each mapped to a clause in §0.4 |
| 3 | Branch-matrix completeness | the acceptance's required cases against §5.2 | no token `B01`; rejected/expired `B02`; never asked `B03`; declined `B04a`; revoked `B04b`; offline launch `B05a`; unreachable `B05b`; reached-but-unavailable `B05c`; loss while recording `B06a`; loss during translation `B06b`; return online `B07`; verified/unverified local `T01`/`L01`; three voice branches `T01`/`T02a`/`T02b` — 16/16, each with all seven columns |
| 4 | Key uniqueness and collisions | parsed every key in §10.2–§10.5; set-compared with base §17 (131 EN + 18 reserve + 9 paired) | 87 English delta rows + 38 accessibility rows + 9 paired sets: 0 duplicate keys, 0 collisions with base §17, every `changed` key present upstream, every `new` key absent upstream, and the one retained base key (`infoPlist.micUsage`) declared superseded in §10.1 |
| 5 | Forbidden strings, with the §10.7 scope applied | §10.7 list, case-insensitive, whole-word, against every string in §10.2–§10.6 and base §17; scope = configuration/connection claims and titles, with the four sanctioned strings named in §10.7 | 0 hits outside the sanctioned set. The raw word counts are `Verified` ×3 (`subline.verified`, `subline.saved`, `a11y.announce.brokerSaved` — one positive use, two negations) and `Error` ×1 (`detail.lastError`); `Connected`, `Working`, `Ready`, `Token valid`, `Something went wrong`, `Oops` = 0 |
| 6 | Credential vocabulary | every issued string searched for a length, a prefix, `••••`, a placeholder | 0 hits; the only `%`-bearing strings are the two positional templates |
| 7 | Typography | every shipping string: ASCII apostrophe between letters, three-dot ellipsis, ` · ` without spaces, double space | 0 hits in this document's strings (the three base rows in §10.1 are the recorded exception and are normalised) |
| 8 | Table integrity | every markdown table parsed, every row split on unescaped pipes and compared with its header | 50 tables, 0 pipe-count mismatches, 0 rows with a missing cell. This is the check v1.1 reported as "47 tables, 0 inconsistent"; the `T47` cell it missed is fixed (§8.2), and v1.2 adds three tables (§0.6, §10.1, §10.7), which is why the count is 50 |
| 9 | Withdrawn-string hygiene | all 23 tombstones of §10.8 checked against the string cells of §10.2–§10.6 and against the key set | 0 withdrawn strings re-appearing as a shipping string, 0 aliased; the two base rows added in v1.2 are superseded by issued rows, not by aliases |
| 10 | Arithmetic | caption worst case, title/body/lead budgets | 5 fragments; 91 chars ≈ 1.8 lines at 320 pt base against a 2-line budget; titles 30/27/24 ≤ 30; lead 183 chars ≈ 4.0 lines with a scrolling body |
| 11 | Audit pinning | `evidence-hosting-audit.txt` line 3 against §12.2 and §13.1 | the capture is pinned at HEAD `49b0c567…` / deployed code `28bc68f9…`; the docs commit `9918505d…` is cited only as the ADR-002 pin and is labelled as later (v1.1 conflated the two) |
| 12 | Attachment identities | every `att. n` in the delta, the notes and the manifest compared with the board's attachment table for `t_5ebc2ad3`, `t_d0d1efc7` and `t_8c395a8d` | 258 handoff, 259 audit, 260 app-snapshot patch, 261 canonical patch, 267–269 the v1.1 deliverables, 271 the QC verdict — all match (v1.1 labelled three files "att. 258") |
| 13 | v1.1 supersession | `sha256sum` on the three v1.1 deliverables (atts. 267–269) against the identity table of the QC verdict that reviewed them | 3/3 match (`9dcc2dfd…0659` / `6607da89…e0a6` / `94eb3209…d7f`): v1.2 is edited on top of the bytes that were reviewed, not on top of a lookalike |

Checks 10's numbers are arithmetic on character counts (0.50 em average advance, ± 5 %), **not** measurements. The render check at 320 pt and AX5 remains the gate.

### 12.4 Open items — each with an owner, none hidden

| # | Item | Owner | Effect if unresolved |
|---|---|---|---|
| 1 | HU/DE native review of the paired rows | copy lane / owner | semantics fixed, wording stays **provisional**; nothing in §10.3 is an approved translation |
| 2 | On-device proof that `C-ENTRY` blanks in screenshots and app-switcher snapshots | device QC, owner-scheduled | the three-layer rule stays mandatory; if a layer fails the opaque field cover is required |
| 3 | 429 handling (`limit.*`, `*.quota_exceeded`) | copy lane → successor delta | provisionally `Service unavailable`, no countdown, no automatic retry |
| 4 | Whether the broker reports `cloud.disabled` or only a generic 503 | backend (`t_94c39bb7`) | `B05c` is unchanged either way; only the Settings detail line may read `Last error: Service unavailable.` |
| 5 | WSS close-code mapping against the migrated contract | backend | `4401`/`4403` are credential codes; `4402` must not be used to widen rejection |
| 6 | Exact published origin (FQDN) and publication itself | backend + owner | the app keeps an owner-entered origin and a fail-closed `C0`; nothing is baked in |
| 7 | Real-provider evidence (a successful `POST /v1/translate`) | backend + owner | until then no copy may say the service works, and `B05c` remains the expected live state |
| 8 | Device render, VoiceOver traversal, Dynamic Type at AX3/AX5, contrast measurement | device QC | §9's behaviour is a requirement, not an observation |

### 12.5 What has not been verified

No app build, install, launch or screen; no VoiceOver or Dynamic Type render; no screenshot or app-switcher behaviour; no Keychain read/write observed; no broker request from a phone; no egress, latency, accuracy or battery observation; no HU/DE native review; no provider configured; no origin published. **No release verdict, no ship approval, no go-ahead.** Device expectations in this document are expectations.

---

## 13. Hosting, provider and publication — what the app may assume

### 13.1 The decision (ADR-002)

The broker runs as the existing `hid-broker` **user service on `your-host`**, bound to `127.0.0.1:8090` loopback, behind an **owner-only Tailscale Serve** HTTPS/WSS front. ADR-002 (`docs/adr/0002-home-hosting.md` at `9918505d…72c2` — the **docs** commit, which post-dates the audit capture of §12.2 and is not the revision the audit observed) takes precedence over every Azure Container Apps / Key Vault / managed identity / Table Storage sentence in ADR-001; the hosting decision is **not** open, and no new hosting is introduced. `docs/RUNBOOK-DEPLOYMENT.md` owns lifecycle, token issue/rotation, provider provisioning, tailnet publication, rollback and the failure-code table; `docs/INTEGRATION-GATES.md` splits gate 5 into **5a provider credentials (open)** and **5b hosting (decided)**. Backlog for the remaining work is `t_94c39bb7` → QC `t_ef222305` — not the old Azure hosting tickets.

### 13.2 Publication state at audit (2026-11-26 11:11:51 UTC)

`tailscale serve status` was empty and `curl https://your-host.tailnet.ts.net` exited 7: the origin is **documented, not published**. Provider keys were empty: the broker answers `503 cloud.not_configured` to a correctly authenticated request. Both facts are pinned to that date and source. Therefore:

* the app **must not** carry the origin, a default origin, or a published-state assumption; `C0` is the launch state and fails closed;
* no clause, string or test in this packet may call the service live, ready or provisioned;
* `B05c` is the state a correctly configured phone reaches against this deployment, which is exactly why it exists.

### 13.3 Who does what

| Work | Owner | Not this document's |
|---|---|---|
| Environment wiring (`SecretResolver` reading the environment in `personal` mode), provider keys in the service environment, authorized publication of the tailnet origin, `429` code handling | backend (`t_94c39bb7`, QC `t_ef222305`) | not a UX clause; no string changes with it |
| Owner-local setup: Azure AI Speech and Azure AI Translator in **West Europe**, KEY 1 written by hand into `~/.config/hid-broker/env` (0600) and the service restarted; the owner types the token into the phone himself | owner | **never** a key in chat, a document, a ticket, a commit or a fixture |
| Staging digest (bearer, owner-entered origin, App Attest removed) | `t_5711d156` | — |
| Single final package (ADR-002 landed, gates updated, version bumped) | `t_270cb7e6` | — |

### 13.4 No readiness endpoint, and no inference from health

There is no probe, no readiness route and no `Check connection` (§2.6). A host that answers `/v1/healthz` proves that the process is up; it does not prove a verified token, configured providers or that this iPhone can reach it. No string, hint or announcement may translate a health line into an auth or availability claim, and `Verified %@.` is reachable only from a real authenticated exchange.

### 13.5 What the app may assume about the path

One HTTPS origin entered by the owner; the REST routes and the `wss://` speech endpoint are derived from it by the client. No second host field, no region, tenant or voice field, no `http://`, no ATS exception, no redirect credential forwarding, no anonymous or fixture fallback. If the owner publishes a different origin later, the phone learns it the only way it can: the owner edits the address.

---

## 14. Not claimed

* No app code, package, deck, frame, wireframe, prototype, repository, broker, credential, signing identity or provisioning profile was created, edited or observed for behaviour by this recut.
* No build, install, launch, simulator run, device render, VoiceOver pass, Dynamic Type check, contrast measurement, screenshot, capture, egress, latency or accuracy observation exists behind anything here.
* No HU/DE native review; every paired string is a candidate awaiting it.
* No release verdict, no ship approval, no go-ahead, no implementation clearance. Publishing this packet is a **desk-QC handoff**.
* Neither the provider prerequisite nor the tailnet publication is claimed as done: at audit the origin was unpublished and the provider keys absent, which is why no string here says the service is ready, live or provisioned.
* No string in this document is a measurement; where v1.0 said "ship-blocked", this document says what is copy-ready and what is not.
* No claim that the QC gate is satisfied. v1.2 answers the twelve findings of `t_8c395a8d` on paper; the independent re-review in that card is the gate, and nothing here is forwarded to `t_5711d156` or `t_270cb7e6` ahead of it.

---

## Appendix A — where every v1.0 input went

| Source | Section | Disposition in this packet (v1.2) |
|---|---|---|
| delta v1.0 `e1922f30` | §0.1–§0.5 changelog, clause map, conflicts, traceability | **Superseded** by §0.2–§0.3 (clause map corrected for §9.4, the Offline row, `T27`, rule 4's rank range) |
| delta | §1.1–§1.3 axes and independence | **Retained**, extended with the three-value broker axis (§1.1) |
| delta | §2.1 chain | **Retained**, step 7 split into `B05b`/`B05c` (§1.3) |
| delta | §2.2 egress rule | **Retained**; corollaries 2 and 4 (the probe) **withdrawn** (§1.4, §2.6) |
| delta | §2.3 banner order | **Retained**, rank 7 split, rule 4 extended to ranks 1–7, rule 7 to nine variables (§1.5) |
| delta | §2.4 caption | **Superseded** — fragment vocabulary, five-fragment maximum, budget table, counted overflow (§1.6) |
| delta | §2.5 never automatic | **Retained**, extended (no engine switch after playback failure) (§1.7) |
| delta | §3.1–§3.7 configuration, storage, anti-capture, provenance | **Retained**, with the probe references removed (§2) |
| delta | §4.1–§4.8 consent, decline, grant, revocation, lifetime, companion semantics | **Retained**; lead, retention and revocation focus **corrected** (§3) |
| delta | §5.1–§5.3 permission | **Retained**; `P1` dismissal row added (§4.4) |
| delta | §6.1–§6.3 state table and coexistence | **Superseded** by the single branch matrix (§5.2), which adds `B05c` and the seven-column contract |
| delta | §6.4 reasons (11) | **Superseded** — ten, `Service not set up` withdrawn (§6.4) |
| delta | §6.5 code mapping | **Retained**, `cloud.*` and provider-auth re-pointed to `B05c` (§6.2) |
| delta | §6.6–§6.8 playback, local capability, reconnect | **Retained**, one conjunction and one recovery control (§7), recompute-not-enable (§1.5) |
| delta | §7.1–§7.4 inventory, Privacy, generated disclosure, copy slots | **Retained**; nine Settings rows (§2.1); strings moved to §10 |
| delta | §8.1–§8.3 transitions, forbidden edges | **Retained** except `T47`/`T50` (withdrawn) and `T49` (split) (§8) |
| delta | §9 accessibility | **Retained**, per-state table rebuilt with the six anchors and the new rows (§9) |
| delta | §10 localization | **Retained**; `B05c` reuses the shared paired sentence (§10.3) |
| delta | §11 fixtures | **Corrected** — `B05c` fixtures replace the `B05b` expectations for `cloud.*`/provider-auth, the probe fixture is withdrawn (§8.4) |
| delta | §12–§15 invariants, open items, verification, assertions | **Retained**; assertions moved to §11.1 and de-probed; open items to §12.4 |
| matrix v1.0 `78877ca5` | §1–§3 policy, gates, six-rank order, caption | **Superseded** on the rank count (eight), the fragment keys and the caption algorithm; policy `P1`–`P14` **retained** in substance (§1) |
| matrix | §4 state/copy matrix | **Superseded** by §5.2 — `B05c` added, `B04b` re-pointed to `F8` + Privacy focus, `B03`/`B07` gated, `T02a`/`T02b` given the full conjunction |
| matrix | §5 coexistence, late callbacks, transitions, fixtures | **Retained** in substance; `T37`–`T51` relabelled as superseded by the delta's `T37`–`T70` (§8) |
| matrix | §6 copy deck | **Superseded** by §10; the surviving carried rows are listed with status |
| matrix | §7 accessibility | **Retained**, corrected (token value `Empty`/`Entered`, one `C-ENTRY`, the sheet's rows, `P1`) and extended (§9) |
| matrix | §8 acceptance | **Superseded** by §11 (six ranks → eight; nine reasons → ten; character count → boolean) |
| matrix | §9–§13 localization, divergences, traceability, verification | **Superseded** by §0.4, §10 and §12; the `CP-` mapping is no longer needed because the delta's edges are the only edges |
| rulings v1.0 `43b4314c` | §1.1–§1.14 sixteen rulings | **Retained**, with `DG-02`, `DG-05`, `DG-08`, `DG-12`, `DG-15` revised as recorded in §0.4 |
| rulings | §2 English, §3 paired, §4 accessibility | **Retained**, folded into §10 with six changed and ten added strings |
| rulings | §5 tombstones, §6 routed items, §7 verification | **Retained**; routed items closed (§0.4) |
| corrections v1.0 `63bda40a` | §1–§2 model change and twelve corrections | **Folded** — `B05c`, transport attempt, revocation focus, consent lead, three-layer retention, six events, five literal classes, caption budget, one conjunction, recompute, ten reasons, dock-relative N8 |
| corrections | §3 English, §4 paired, §5 accessibility | **Folded** into §10.2–§10.4 |
| corrections | §6–§10 tombstones, dispositions, confirmations, verification | **Folded** — tombstones in §10.8, dispositions in §0.4, confirmations in §11 |
| notes v1.0 `e9501c99` | all | **Superseded** by the repinned notes of the same name (v1.2), which point only at this document |
| the v1.1 recut `9dcc2dfd` (att. 267) | all | **Superseded** by v1.2 in exactly the twelve places listed in §0.6 (`F-01`–`F-12`); every other clause is carried unchanged, byte for byte, from the reviewed v1.1 text |

---

*End of `HID-UX-BROKER-CONSENT-DELTA` v1.2. Published by `t_53913c23` for re-review in `t_8c395a8d`; documentation only, no release verdict.*
