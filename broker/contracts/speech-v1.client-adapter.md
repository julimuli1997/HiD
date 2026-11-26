# speech-v1 — client adapter contract and test vectors

Audience: the app lane (Conversation/Settings screens, AVFoundation adapters, playback)
and independent QC. This document is normative for the client; the wire format itself is
`contracts/speech-v1.events.json` (machine-readable), the REST surface is
`contracts/speech-v1.openapi.yaml`, and the error codes are `contracts/speech-v1.errors.json`.
The broker never assumes a UI beyond what is written here.

Platform baseline: SwiftUI, iOS 17+ (`IPHONEOS_DEPLOYMENT_TARGET=17.0`), reference device
iPhone 13, Xcode 26.2, Swift 6 language mode. Foreground only. One actor owns turn state.

---

## 1. Modes

| Mode | ASR | MT | TTS | Content egress |
|---|---|---|---|---|
| **Cloud** (default, consent required) | Azure Speech realtime via `WSS /v1/conversation` | Azure Translator via the broker | local Apple voice, Azure fallback via `POST /v1/synthesize` | VAD-released PCM, final source text, final translated text (fallback only) |
| **Local** (no consent / offline) | bundled whisper.cpp `ggml-base-q5_1.bin`, explicit `hu`/`de`, final-only | Google ML Kit (`GoogleMLKit/Translate 8.0.0`), explicit `hu`/`de`, installed packs | local Apple voice only | **none** (only ML Kit pack downloads, and only on explicit user request) |

Mode switching never happens silently mid-turn. A turn that starts in Cloud cannot become
Local for its own audio (that audio may already have left the device); Local applies from
the next turn.

## 2. Audio capture constants

| Constant | Value | Note |
|---|---|---|
| Sample format | 16 kHz, mono, signed PCM16 little-endian | convert with `AVAudioConverter`; keep the converter output format stable across route changes |
| Frame | 20 ms = **640 bytes** | the only binary frame size the broker accepts |
| VAD | WebRTC VAD, mode 2 (aggressiveness) | run on the 640-byte frames |
| VAD open rule | **3 voiced frames out of the last 5** (60 ms) | debounce against clicks |
| Pre-roll | **200 ms** (10 frames) ring buffer, armed at Start | inside the PCM cap |
| End-of-turn silence | **5000 ms** trailing silence → auto `end(reason="vad")` (owner override of 360 ms, 2026-11-26: shorter values cut the sentence at the first pause; `Stop` still ends at once) | explicit Stop sends `end(reason="stop")` |
| PCM cap | **640 000 bytes = 20 s including pre-roll** | 1000 frames total; stop capture at the cap and end the turn |
| Send queue ceiling | **400 ms** of audio | on overflow switch to Local; never silently drop, never defer-upload |
| No-speech timeout | **5 s** without any voiced frame → return to Ready, nothing sent | |
| Playback guard | capture disarmed during playback; new Start no earlier than **250 ms** after output completes | no capture/playback overlap ever |
| Turn start budget | `start` → `ready` **≤ 2 s**; otherwise mark the turn Local | one reconnect attempt maximum |

Direction handling: the user picks `hu-HU → de-DE` or `de-DE → hu-HU` **before** the turn
and it is locked for that turn. There is **no automatic language identification**, no
code-switching detection and no guessed rerouting: a wrong pick means `cancel` + a new
`start` with a new `turnId`.

## 3. Session and socket sequence

```
POST /v1/session/challenge           (once per session; 5 min single-use)
POST /v1/session                     kind=attest (first launch ever) | kind=assertion (every time)
   → token (10 min), scopes [conversation, translate, synthesize]

WSS /v1/conversation                 Authorization: Bearer <token>   (never a query param)
   → start(turnId, seq=1, direction) → ready{turnId, sourceLocale, targetLocale, caps}
   ← binary 640 B frames × N
   → end(turnId, seq=2, reason) | cancel(turnId, seq=2, reason)
   ← asr.partial*  (mutable)   ← asr.final (exactly 1)   ← mt.final (≤1)   ← error*
```

Client `seq` is strictly increasing per connection across all control messages. Server
`seq` is monotonic per connection from 1. Drop any server event whose `turnId` is not the
active turn (fence) — including a late `asr.partial`/`asr.final` after cancel.

On `auth.*` (401/403 or close 4401/4403): clear the token, re-attest **once**, and if that
fails go Local for the rest of the session. On close 4429/`limit.rate`: back off for
`Retry-After` seconds, then a new turn only. Close 1011/`internal.error`: Local path.

Token refresh: mint a new token before the 10 minute TTL expires; a token is *not*
refreshed mid-turn.

## 4. Display and playback rules

1. `asr.partial` replaces the previous partial text in the same turn. It is never
   translated, never spoken, never persisted.
2. `asr.final` is the committed source text. It is the only text that may be translated and
   the only text shown once the turn ends. If a final never arrives, the turn is not
   retried in the cloud: decode locally.
3. `mt.final` renders as text immediately. **Autoplay is off by default**: audio plays only
   on an explicit Play/Replay tap. With autoplay enabled, the first audible output is the
   latency metric target.
4. TTS order: (a) installed `AVSpeechSynthesisVoice` whose language **exactly** matches the
   target locale (`de-DE` / `hu-HU`); (b) broker `POST /v1/synthesize` with the final
   translated text; (c) translated text with a manual Retry. Never substitute a
   wrong-language voice, never fall back to `en-*`.
5. Playback and capture are mutually exclusive: disarm the mic (and stop the WS audio) before
   playback, re-arm no earlier than 250 ms after output completes. No automatic resume after
   an interruption (call, background, route change) — cancel the turn instead.
6. Local voices are enumerated at runtime; a missing voice is a UI state ("voice
   unavailable → translated text only"), not an error dialog loop.

## 5. Local (offline) path

| Component | Behaviour |
|---|---|
| ASR | whisper.cpp multilingual `ggml-base-q5_1.bin`, explicit language (`hu` or `de`), transcription mode, run **after** End on the bounded turn buffer. Final-only: no partials are fabricated. |
| Missing model / too slow | typed source text (user types), never a silent cloud switch |
| MT | ML Kit on-device translate, explicit `hu`/`de`. Packs download only on user request (Wi-Fi by default). `hu↔de` goes through English internally: label the result **local/degraded**. |
| Missing pack | show the source or typed text; offer pack download |
| TTS | local Apple voice only; if absent → text only |
| Egress | **none.** No WSS, no `/v1/translate`, no `/v1/synthesize`, no diagnostics upload of content. |

A Local turn never produces cloud-quality claims in the UI, and its output is never mixed
with cloud output inside the same turn.

## 6. Typed / no-audio path

Typed text is a first-class input: `POST /v1/translate` with the same explicit pair
(Cloud), or ML Kit (Local). Typed text is subject to the same "final-only" rule: it is
already committed, so it is translated once and may be spoken on explicit Play.

## 7. Error → UI mapping (normative)

| Code | UI state | Retry |
|---|---|---|
| `asr.no_speech` | "No speech detected" → Ready | user starts again |
| `asr.timeout`, `asr.provider_unavailable` | "Transcribing on device…" → local result | automatic local decode, no cloud retry |
| `mt.timeout`, `mt.provider_unavailable`, `mt.transient_retry_exhausted` | source shown, "translation unavailable" | local packs, else keep source text |
| `mt.unauthorized`, `tts.unauthorized` | cloud disabled for this session | Local path |
| `limit.rate`, `limit.concurrency`, `mt.quota_exceeded` | "Please wait" with the `Retry-After` delay | new turn after backoff |
| `tts.first_frame_timeout`, `tts.provider_unavailable` | translated text + Retry | manual only |
| `cloud.not_configured`, `cloud.disabled`, `auth.attest_unavailable` | "Cloud unavailable — using on-device" | Local path |
| `pcm.bad_frame`, `pcm.overflow`, `ws.*`, `turn.*` | "Something went wrong" (client bug) | cancel + new turn |
| `internal.error` (close 1011) | generic failure | Local path |

## 8. Test vectors

Concrete, assertable behaviours. `[B]` = broker-verifiable (already covered by
`tests/`), `[A]` = app-lane test, `[P]` = needs a physical iPhone and/or real provider.

| # | Vector | Given | Expected |
|---|---|---|---|
| TV-01 `[A]` | Frame size | 20 ms of 16 kHz mono PCM16 | exactly 640 bytes; 50 frames/s; 1000 frames = 640 000 B |
| TV-02 `[A]` | VAD open debounce | 2 voiced of the last 5 frames | turn stays closed |
| TV-03 `[A]` | VAD open | 3 voiced of the last 5 | turn opens, pre-roll (≤200 ms) included in the first frames sent |
| TV-04 `[A]` | Auto endpoint | 5000 ms trailing silence (owner override; contract default was 360 ms; `Stop` ends at once) | `end(reason="vad")` sent, no further frames |
| TV-05 `[A]` | No speech | 5 s without a voiced frame | back to Ready, zero frames sent |
| TV-06 `[A]` | Queue overflow | 400 ms of unsent audio | mode switches to Local, upload stops, nothing queued for later |
| TV-07 `[A]` | Slow start | no `ready` within 2 s | turn marked Local, one reconnect attempt, never a retry loop |
| TV-08 `[B]` | Partial mutability | streaming turn | each `asr.partial` replaces the prior text; MT receives only the final text |
| TV-09 `[B]` | One final per stage | normal turn | exactly one `asr.final`, at most one `mt.final` |
| TV-10 `[B]` | Stale fencing | cancel then new turn | no event for the cancelled `turnId` arrives after cancel |
| TV-11 `[A]` | Direction lock | user switches direction mid-turn | `cancel(reason="direction_change")` then a new `start` with a new `turnId`; no mixed-language output |
| TV-12 `[A]` | Playback guard | playback just finished | Start accepted only after ≥250 ms; mic disarmed during playback |
| TV-13 `[A]` | Autoplay off | `mt.final` arrives | text rendered, no audio until an explicit tap |
| TV-14 `[A]` | Exact-locale voice | target `de-DE`, installed `de-AT` only | **no** playback with the wrong voice → broker fallback or text-only |
| TV-15 `[A]` | Fallback synthesis | no local voice | `POST /v1/synthesize` with the final translated text only |
| TV-16 `[A]` | Cloud dies mid-turn | socket drops after 1 s of audio | turn finished locally from the in-RAM buffer; no re-upload |
| TV-17 `[A]` | Local mode egress | Local mode turn | zero HTTP/WSS requests with content (pack download only on request) |
| TV-18 `[A]` | Missing whisper model | Local mode | typed/source text offered, no silent cloud call |
| TV-19 `[A]` | Missing ML Kit pack | Local mode | source text shown, labelled degraded, download offered |
| TV-20 `[A]` | Auth expiry | token older than 10 min | new assertion mints a token before use; 401 → re-attest once, then Local |
| TV-21 `[A]` | Interruption | call/background/route change | turn cancelled, no auto-resume, no orphan playback |
| TV-22 `[B]` | Caps | 1001st frame in a turn | broker aborts with `pcm.overflow`; client must have stopped at 1000 |
| TV-23 `[A]` | Diagnostics hygiene | any turn | no transcript, audio, token or challenge in logs/crash attachments |
| TV-24 `[P]` | Warm budgets | iPhone 13, warm, 2–8 s turns, ≥30 per direction | partial p50 ≤650 / p95 ≤1100 ms; last voiced frame → first audible p50 ≤1700 / p95 ≤2600 ms; service RTT ≤80 ms |

`[B]` vectors are demonstrated by the broker smoke run (`docs/evidence/smoke-evidence.json`,
27 scenarios / 87 assertions) and the pytest suite. `[A]` and `[P]` vectors are the app
lane's and QC's responsibility; this bundle does not claim them.
