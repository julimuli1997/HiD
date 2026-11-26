# speech-v1 delta — what changes when ASR/MT are local

**Audience:** the implementation lane (`t_8e2144ac`) and the app-integration lane (`t_*`, created
by `t_7946a7d2`). **Status:** proposal, derived from the client at `main` and the measurements in
[`BENCHMARK-LOCAL-STACK.md`](BENCHMARK-LOCAL-STACK.md). **Decision record:**
[`adr/0003-free-self-hosted-local-pipeline.md`](adr/0003-free-self-hosted-local-pipeline.md).

This document exists because the local stack cannot honour `speech-v1` as written in three places,
and because one difference is a **silent, turn-destroying** one rather than a latency regression.

---

## 1. The contract, read off the client (not off the OpenAPI file)

Source: `Sources/HidApp/BrokerSession.swift`, `Sources/HidCore/Wire.swift`, `Sources/HidCore/Domain.swift`.

| Call | Method / transport | Body | Auth | Success the client accepts | Fields the client *requires* |
|---|---|---|---|---|---|
| `/v1/conversation` | `wss://<origin>/v1/conversation` | text control frames + binary PCM | `Authorization: Bearer <token>` on the upgrade | `101` | — |
| `/v1/translate` | `POST` `application/json` | `{"text", "sourceLocale", "targetLocale"}` (no `requestId`) | Bearer | any `2xx` | `text` |
| `/v1/synthesize` | `POST` `application/json` | `{"text", "locale"}` | Bearer | any `2xx` | raw audio body |
| `/v1/session{,/challenge}` | — | — | — | **never called** | — |

Client control frames (strict, `extra=forbid` on the broker side, so **no extra keys**):
`start{v,type,turnId,seq,direction,sampleRate:16000,format:"pcm_s16le",channels:1}`,
`end{v,type,turnId,seq,reason:"stop"|"vad"}`,
`cancel{v,type,turnId,seq,reason:"user"|"direction_change"|"background"|"route_change"|"overflow"}`.
`seq` is strictly increasing across **all** control messages of one connection.

Server events the client decodes (`ServerEvent.decode`, strict):

| Event | Required fields | Optional |
|---|---|---|
| `ready` | `v,type,turnId,seq,direction,sourceLocale,targetLocale` | `providerMode`, `frameBytes`, `pcmCapBytes`, `asrFinalDeadlineMs`, `mtDeadlineMs` |
| `asr.partial` | `v,type,turnId,seq,text,segmentIndex` | `mutable` |
| `asr.final` | `v,type,turnId,seq,text,sourceLocale,segmentCount` | `asrLatencyMs` |
| `mt.final` | `v,type,turnId,seq,text,engine,sourceLocale,targetLocale` | `mtLatencyMs`, `mtAttempts` |
| `error` | `v,type,code,stage,seq,message,retryable` | `turnId` (may be absent) |

### 1.1 The hard rule this implies

`ServerEvent.decode` **throws** on an unknown `type` (`WireError.unknownType`) and on an unknown
`code` (`WireError.unknownCode`); `BrokerSession.handle(text:)` swallows the throw (`try?`) and
returns. A frame the shipped client does not understand is **silently dropped**.

> **Therefore: the local stack must not introduce a new event type and must not introduce a new
> error code.** Reuse the registry exactly as it is. `tts.voice_unavailable`,
> `asr.timeout`, `mt.timeout`, `turn.cancelled`, `pcm.overflow` already cover every case the local
> stack produces. Adding `local.not_ready` or similar would be invisible on the wire and would
> surface to the user as a hung turn.

## 2. Delta 1 — `asr.partial` disappears, and that currently **destroys every turn**

This is the one that must be fixed before anything else ships.

`Turn.hasContent` (`Sources/HidCore/Turn.swift:106`) is `!sourceText.isEmpty`, and `sourceText` is
only ever written by `applyPartial`. Local full-turn ASR emits **no** partials (it cannot: a partial
would mean re-decoding the bounded buffer at 0.7–3.4 s per update — see ADR-003 §8.1). Follow the
shipped client's code path for a perfectly good 4-second utterance:

1. **At 3 s of speaking** — `poll` sees `!hasContent`, `elapsed >= silenceHintMS` → the turn enters
   the "no words yet" silence-hint state (`ConversationMachine.swift:396-401`) **while the user is
   still talking**.
2. **On Stop** — `hasContent == false`, so the T10 branch is skipped (hint already shown) and the
   turn falls into the **B6 "nothing heard"** path (`:215`): it is marked `cardNothingHeard` and
   either `end` or `cancel` is sent, the phase becomes `.incomplete`.
3. **The broker answers anyway** — `asr.final` + `mt.final` arrive with real text. `asrFinal`
   requires `phase == .translating || .finalSource` (`:257`), so it calls `staleDrop` and the final
   is **discarded**. The user sees "nothing was heard" and no translation, while the host did all
   the work.

**Required client change (no protocol change, no fabricated text):**

```swift
// Turn.swift
public var hasContent: Bool {
    !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || capturedVoicedFrames > 0
}
```

`capturedVoicedFrames` is client-owned truth: the client already runs the VAD gate
(`VADGate.swift`) and knows how many frames it released. A threshold of ≥3 voiced frames (60 ms) is
enough to distinguish "spoke" from "silence" and does not invent any text. Tests that must exist
alongside it:

- a turn with voiced frames and **zero** partials, then Stop → `sendEnd`, phase `.translating`, and
  a subsequent `asr.final` is **accepted** (not dropped as stale);
- a turn with no voiced frames and no partials → T10 discard still works (no card, `cancel`);
- the silence hint does **not** appear while voiced frames are arriving, and still appears after
  3 s of true silence.

**Second, cosmetic:** while speaking with no partials the source line is empty. The UI must show the
listening state it already has (not a frozen/blank card), and the app should say plainly that the
transcript arrives when you stop. That is a copy/UX decision for the app lane; it is **not** a
licence to invent placeholder text.

## 3. Delta 2 — deadlines and the `ready` frame

| Field | Old | Local | Basis |
|---|---|---|---|
| `asrFinalDeadlineMs` | 1 500 | **3 000** (`base`) / **1 500** (`tiny`) | p95 1 951 ms / 2 248 ms with prompt; near-cap turn 3 389 ms |
| `mtDeadlineMs` | 1 000 | **1 000** (unchanged) | direct MT p50 99 ms, max 137 ms |
| `ttsFirstFrameDeadlineMs` | 900 | **not applicable** | no broker TTS |
| `pcmCapBytes` | 640 000 (20 s) | **unchanged, flagged** | a 20 s turn costs 3.4 s (`base`) of ASR alone |

Rules for the implementation:

- The **advertised** value and the **enforced** value must be the same number. Today
  `event_ready()` hard-codes `asrFinalDeadlineMs: 1500` in `protocol.py` while
  `Budgets.asr_final_deadline_s` is the enforced one — with a 3 s local deadline those two must come
  from one source, and `/v1/healthz.deadlinesMs` must agree with both.
- `asr.timeout`'s registry message says *"within the 1.5 s end-of-turn deadline"*. The message is
  published contract text; re-word it in the same change that moves the number, or the error will
  lie about the budget it just spent.
- The client **ignores** `asrFinalDeadlineMs`/`mtDeadlineMs` for enforcement — its own
  `Timings` (`slowTranslationMS` 4 000, `cancelAvailableMS` 12 000) drive the UI. So a 3 s server
  deadline is safe for the shipped client, and a ~1.6 s p50 turn stays under the 4 s "slow" copy
  threshold. **A `small`-model turn (5.2–13.5 s) would cross 4 s and then 12 s** — another reason
  `small` is not shippable (ADR-003 §4).

## 4. Delta 3 — synthesis

- `POST /v1/synthesize` must answer **`422 tts.voice_unavailable`** in local mode. That code already
  exists in the registry and is already decoded by the client, so no client change is needed to
  *understand* it.
- The client's `Playback.exactVoice(for:)` already refuses near-miss voices (`de-AT` for `de-DE`) and
  never substitutes a wrong language. What changes is only the fallback: **no broker call**.
- Required UX when the exact voice is missing: keep the translated text on screen and selectable,
  and explain how to add a voice (iOS *Settings → Accessibility → Spoken Content → Voices*). **Never**
  a cloud voice, never a wrong-language voice, and the turn must not be marked failed — text is a
  complete result.
- `X-Speech-*` response headers become irrelevant; do not keep an Azure-shaped header set on a
  response that never exists.

## 5. Delta 4 — consent copy is now wrong (it names a third party that is no longer involved)

`Sources/HidApp/Sheets.swift` (`RationaleSheet`) states, in both languages, that speech *"is
processed by the translation service"* — true when Azure was the processor, misleading now.

Required change (same sheet, same flow, same consent semantics):

| | Current | Required |
|---|---|---|
| HU | "A beszédét a fordítási szolgáltatás dolgozza fel." | the recording is processed **on the owner's own server**; no external translation service is used |
| DE | "Ihre Sprache wird vom Übersetzungsdienst verarbeitet." | same statement in German |
| EN (sheet chrome) | — | may name "your own server" explicitly |

Unchanged and non-negotiable: the rationale precedes the system prompt; mic permission is **not**
consent to upload; no turn starts before consent (ADR-001 §8); the "Don't send" / local-mode gap
(`SPEC-GAPS` g1) stays exactly as it is — this card does not invent a third button.

## 6. Delta 5 — concurrency, cancel, replay

| Rule | Value | Why |
|---|---|---|
| Active turns | **1** (was 4) | two parallel decodes at `cpu_threads=2` double p50 and starve the host |
| Queued turns | 1, then `429 limit.rate` | bounded, honest backpressure |
| In-flight frames while decoding | bounded queue; `pcm.overflow` at the 640 000 B cap | never buffer unbounded audio in RAM |
| `cancel` | discard buffer **and** abort the decode; emit **no** final; fence by epoch | `Turn.epoch` already exists; the decode must run in a worker thread so the epoch can be checked before emitting |
| Retry / resend | **never automatic** | ADR-001 §4 rule 8 |
| Persistence | none: no audio, no transcript, no translation on disk; no content in any log line | ADR-001 §8; `obs.log_event` allowlist already enforces it |
| Content logs | stage/status/counters only | as today — must keep passing `tests/test_log_hygiene.py` |

## 7. What does **not** change

- Auth: one static bearer, digest-only on the host, `401 auth.unauthorized` vs `401
  auth.token_invalid`, no token minting, `/v1/session*` closed with `auth.attest_unavailable`.
- Transport: `wss` over `tailscale serve`, loopback bind, ATS closed, redirects refused.
- Turn machine: one active turn per connection, manual direction, one logical final per stage,
  fencing, `asr.final` → `mt.final` ordering, `mt.final` as the terminal event.
- `pcm` framing: 640-byte frames of 16 kHz mono PCM16 LE, 640 000 B cap.
- Error registry: closed. **Add nothing.**
- The typed path (`POST /v1/translate`): unchanged and already excellent at ~100 ms.

## 8. Acceptance for the two successor lanes

Implementation lane (`t_8e2144ac`): real synthetic audio → `asr.final` in the source language →
`mt.final` in the target language, on the **live** broker, with `providerMode` naming the local
engines, no provider keys present, no egress after install, and a missing model failing closed.

App lane: the three client changes above (Delta 1 `hasContent`, Delta 4 consent copy, Delta 3 voice
fallback copy), each with a failing test first, plus the existing mic/persistence/navigation fix
cards left untouched — this delta does not redefine their bugs.
