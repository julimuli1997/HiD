# Híd — STATUS

The single status surface. Everything else that describes state is a decision record (`docs/adr/`)
or archived (`docs/archive/`). Every claim here is a digest, a command or a card id.

**Identity.** App version **1.1 (14)**; `swift test` **233/233** (Swift 6.4.3). The commit id is
deliberately not repeated here — it changes with every commit of this file; read it with
`git log -1 --format=%h -- STATUS.md`.
Artifact: `hid-translator-t_6e84d048.tar.gz`, sha256 `7da1cc33…ffe9c`,
pristine lane digest `b1646cac…381c` (valid for the tarball only; the git tree digest changes
when docs move).
On the phone: **1.1 (14)**, CDHash `a8c785cf…`, `bundleVersion "14"`, carrying the chat-window
redesign, the capture chain (`e72a9e8` route fix, `26fb2b7` tap isolation, `3476fd1` VAD floor,
`1181995` pre-roll, `befe77a` 5 s pause tolerance), and the `asr.timeout` label fix (`65cde30`).

## What is true now

- `HidCore`: built and tested — **233/233**, including the partial-free local turn.
- Broker: local stack (`asr local:faster-whisper/base-int8`, `mt local:opus-mt/hu-de+de-hu-int8`,
  `tts none`); host-side evidence only.
- Device: **1.1 (14) installed and launched from this tree**; measured conversational-distance
  turns exist in both directions.
- Quality: **ADR-003 §10 — option B accepted (2026-11-26).** DE→HU good; HU→DE visibly imperfect,
  stated per direction. The app does **not** state it yet (§10.4), so that is an open v1 item.
- Gate #7: **`UNSCORED`** — named reason: the owner never spoke the fixed reference sentence
  "Guten Morgen. Ich möchte bitte einen Kaffee ohne Zucker." on the device, so WER is not
  measurable.
- Spec gaps: **one open** (`g2BackgroundRetention`); seven of eight closed by clause — six by base
  spec v1.1.1, one by delta v1.2 (`docs/SPEC-GAPS.md`).

## Measured device turns

Both directions at conversational distance on 1.1 (9) `3476fd1` (window 21:15–21:21Z, 2026-11-26).
The substitute energy VAD decided these turns (floor 0.004 RMS ≈ −48 dBFS); the 0.015 RMS level
only registered speech at the mouth.

| Turn | Direction | Duration / frames | asr_ms | mt_ms | Result |
|---|---|---|---|---|---|
| `e02f594c` | DE→HU | 2.300 s / 115 | 1512 | 134 | `finished` |
| `5b64cf4f` | DE→HU | 2.900 s / 145 | 1311 | 159 | `finished` |
| `e1b38eb4` | DE→HU | 4.780 s / 239 | 1623 | 191 | `finished` |
| `1267cc56` | HU→DE | — / 94 | 1722 | 131 | `finished` (21:21:17Z) |

Additional DE→HU turn `21f8aad2-294d-4b8c-8a95-150bb12f9497`: total 4195 ms,
capture-start 1634 ms, mic-open 2924 ms app / 2704 ms bridge, stop→ASR 1401 ms,
ASR→MT 90 ms; broker asr_ms 1362 / mt_ms 76 on 0.980 s / 49 frames; transcript
"Wie geht es dir heute?" → "Hogy vagy ma?" (22/13 bytes byte-exact).

Session census 21:15:08–21:19:22Z: 10 turns, 7 finished, 2× `asr.timeout`, 1× `pcm.empty`.
Broker RTT and first-token latency are structurally unobservable from the client log and are
documented as such, not fabricated.

## Open items

| Item | Owner | Card |
|---|---|---|
| HU→DE per-direction disclosure in copy deck + surfaces (ADR-003 §10.4) | design → app | not created yet |
| Speak the reference sentence on `your-phone` so gate #7 can be scored | owner | — |
| `asr.timeout` reproducibility under local 3000 ms deadline / 2-thread CPU faster-whisper/base-int8 | dev | open reliability item; the client label bug is fixed (`t_2dc0e160`) |

## Document budget

Active: this file, `README.md` (pointer only), `docs/adr/0001`–`0003`,
`docs/INTEGRATION-GATES.md`, and four normative **generator inputs** —
`docs/translation-ux-spec.md`,
`docs/specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md`,
`docs/specs/HID-UX-LOCAL-PROVIDER-DELTA-v1.3.md`,
`docs/SPEC-GAPS.md` — read by `tools/generate_copy_deck.py --check` and
`Tests/HidCoreTests/CopyDeckTests`; they cannot be archived. Everything else:
`docs/archive/2026-11-26-doc-cap/`.
