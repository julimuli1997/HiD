# ADR-003 — Free self-hosted local pipeline: CPU Whisper + local HU↔DE MT, no cloud provider

- **Status:** **Accepted and implemented** — the stack runs on `your-host` (provider mode
  `personal`, engines in-process); see
  [`../archive/2026-11-26-doc-cap/docs/LOCAL-STACK-EVIDENCE.md`](../archive/2026-11-26-doc-cap/docs/LOCAL-STACK-EVIDENCE.md).
  **The §10 owner decision is settled: option B accepted (2026-11-26)** — German→Hungarian
  ships as good, Hungarian→German ships *visibly imperfect and stated per direction*.
  Measured, not assumed — every number below comes from a run on `your-host` on 2026-11-26 and is
  reproducible from
  [`../archive/2026-11-26-doc-cap/docs/BENCHMARK-LOCAL-STACK.md`](../archive/2026-11-26-doc-cap/docs/BENCHMARK-LOCAL-STACK.md)
  and [`../evidence/local-benchmark.json`](../evidence/local-benchmark.json).
- **Date:** 2026-11-26
- **Evidence commit:** `7145f962a3fdfefa974ebe533054fc3d1856e370` — the commit that introduced this
  ADR together with `BENCHMARK-LOCAL-STACK.md`, `SPEECH-V1-LOCAL-DELTA.md`,
  `RUNBOOK-LOCAL-STACK.md`, `evidence/local-benchmark.json` and the benchmark scripts. A commit
  cannot name itself, so this pin lives in the commit that follows it; re-derive from the JSON, not
  from the prose.
- **Owner decision this implements** (board card `t_7946a7d2`, owner directive): *switch Híd to a
  FREE SELF-HOSTED stack. No Azure Speech, Azure Translator, paid APIs, metered cloud inference,
  trials needing billing, or external fallback. Keep the existing your-host/Tailscale
  bearer-protected broker; do not rebuild a second app/backend.*
- **Supersedes:**
  - **ADR-001 §3** — the whole provider matrix. Azure AI Speech (ASR), Azure AI Translator (MT) and
    Azure realtime TTS are **withdrawn as providers**. Their role is taken by local engines
    (§3, §4). The *contract* in ADR-001 §5–§7 and the client rules in ADR-001 §4, §8, §10, §11.5
    remain in force except where §8 below states a delta.
  - **ADR-001 §11.1–§11.2** (Azure Speech + Translator resources in `westeurope`) — **withdrawn**.
    There is nothing to provision and no key to hold.
  - **ADR-001 §8's provider-side retention paragraph** — the sentence naming Microsoft as the
    processor of speech and text is **withdrawn**: no conversation content leaves the owner's host.
  - **ADR-002 §6 open item 1** ("provider credentials — owner action required") — **closed as
    obsolete**. `AZURE_SPEECH_KEY` / `AZURE_TRANSLATOR_KEY` are no longer required, and their
    absence is no longer a gate.
  - **`docs/INTEGRATION-GATES.md` gate 5a** (Azure provider credentials) — **withdrawn**; replaced by
    gates 5a′/5c′ for local model artefacts.
- **Does not supersede:** ADR-002 §1–§5 (hosting: loopback bind, `tailscale serve`, digest-only
  static bearer, systemd user unit). The broker, its port, its auth model and its tailnet
  publication are unchanged. ADR-001 §4 (turn lifecycle), §5 (wire contract), §11.5
  (personal-sideload signing + static bearer) stay authoritative.

---

## 1. Context

The owner's decision removes every external speech provider. What is left is a 2017 ultrabook-class
host with no discrete GPU, already running the Hermes gateway, a kanban worker and the broker:

| Resource | Measured 2026-11-26 13:17 UTC | Note |
|---|---|---|
| CPU | Intel Core i5-7200U, 2 cores / 4 threads, 2.5–3.1 GHz, AVX2 + FMA + BMI2 | CTranslate2 reports `int8`, `int8_float32`, `int16`, `float32`; **no CUDA device** |
| RAM | 7 183 MiB total, ~2 900 MiB already used, ~4 100 MiB available | Hermes gateway ≈1.6 GiB resident |
| Swap | 4 095 MiB, **1 930 MiB already used** | the headroom left is not "free memory" |
| Disk | 98 GiB, 56 GiB available at benchmark time | model set must stay bounded |
| Load | ~1.0 (idle-ish, 4 users logged in) | benchmark ran against this, not a quiet box |

Two facts decide everything downstream and were both verified, not assumed:

1. **The existing contract is built for a streaming cloud recogniser.** `ready` advertises
   `asrFinalDeadlineMs: 1500`, the turn cap is 640 000 PCM bytes (20 s), and `asr.partial` exists
   because Azure Speech emits `Recognizing` callbacks while the speaker is still talking.
2. **A local CPU Whisper cannot do that.** Its decode runs over a fixed 30 s encoder window, so a
   turn costs a mostly *fixed* ~0.7 s (tiny) to ~1.5 s (base) regardless of whether the utterance
   was 2 s or 4 s, and it produces one final, not a live partial stream.

## 2. Decision

**Run both engines locally, inside the existing broker process, on CPU, with no provider and no
network dependency after the model cache is populated.**

| Concern | Decision |
|---|---|
| ASR | `faster-whisper` 1.2.1, CTranslate2 4.9.1, **`int8`**, `cpu_threads=2`, `beam_size=5`, explicit `language=hu`/`de`, `vad_filter=False` (the client already VADs), `without_timestamps=True`, `condition_on_previous_text=False`, plus a **locale `initial_prompt`** |
| ASR model | **`Systran/faster-whisper-base`** as the default (quality/latency balance, §4); `…-tiny` is the fallback when the host is busy; `…-small` is **measured and rejected** (§4) |
| MT | **Direct OPUS-MT pair, Apache-2.0**, converted to CTranslate2 `int8`: `Helsinki-NLP/opus-mt-hu-de` and `Helsinki-NLP/opus-mt-de-hu` |
| MT tokenisation | SentencePiece from each model dir; **the source sentence must be terminated with `</s>`** — CT2's converted config has `add_source_eos=false` and omitting it produces loop-degenerate output (§5) |
| MT instead of Argos/LibreTranslate | **Deviation from the named target, deliberate and measured** — see §5.4; Argos remains the documented fallback |
| TTS | **Client-only**: the installed `AVSpeechSynthesisVoice` for the exact target locale. `/v1/synthesize` stops being an Azure proxy; with no local voice it answers `tts.voice_unavailable` and the app shows local-voice instructions. **Never** a cloud voice |
| Runtime | Python 3.12.16, in a **separate** venv from the current broker venv; both engines loaded at startup, one worker thread pool, **concurrency 1** |
| Threads | `cpu_threads=2` / `intra_threads=2`. Measured: 4 threads is **slower** on this CPU under host load (base p50 2 321 ms vs 1 485 ms at 2 threads) and steals cycles from Hermes |
| Network | **Zero egress at request time.** Downloads happen once, at install time, from the pinned digests in §6 |
| Content | Nothing conversational is written to disk or logged (ADR-001 §8 still applies in full). Audio lives in one bounded in-RAM turn buffer, freed at the end of the turn |

## 3. What is loaded, and where it lives

Model cache (owner-readable, 0600, outside the repo; a single `rm -rf` resets it):

```
/var/lib/hid-models/            (or %h/.local/share/hid-models, owner's call)
  whisper/base/                 model.bin, config.json, tokenizer.json, vocabulary.txt
  mt/hu-de/                     model.bin, config.json, shared_vocabulary.json, source.spm, target.spm
  mt/de-hu/                     (same layout)
```

Disk cost of the recommended set: **≈290 MiB** (138.5 + 75.4 + 75.4). The measured-and-rejected
sets cost far more: Whisper `small` alone is 461 MiB, and the Argos pivot set is 420 MiB of packages
**plus a 1.1 GiB torch/CUDA install** (§5.3).

## 4. Measured ASR (this is the hard constraint)

Ten authorised synthetic utterances (2–4 s, five per language, including numbers, a proper name and
a negation) generated with Piper 1.8.0. Full table, transcripts and scoring:
[`../archive/2026-11-26-doc-cap/docs/BENCHMARK-LOCAL-STACK.md`](../archive/2026-11-26-doc-cap/docs/BENCHMARK-LOCAL-STACK.md) §3. WER is computed after
lower-casing and punctuation stripping, **diacritics preserved**; digits vs spelled-out numbers
count as a substitution (see the accuracy caveats in §9).

| ASR configuration | WER all | WER hu | WER de | decode p50 | decode p95 | peak RSS |
|---|---|---|---|---|---|---|
| `tiny` int8, 2 thr, beam 5 | 46.3 % | 68.8 % | 25.7 % | 693 ms | 901 ms | 306 MiB |
| `tiny` int8, 4 thr, beam 1 | 55.2 % | 71.9 % | 40.0 % | 715 ms | 1 054 ms | 267 MiB |
| **`base` int8, 2 thr, beam 5** | **43.3 %** | 59.4 % | 28.6 % | **1 485 ms** | 1 951 ms | 422 MiB |
| `base` int8, 2 thr, beam 5 **+ prompt** | **37.3 %** | 50.0 % | 25.7 % | 1 740 ms | 2 248 ms | — |
| `base` fp32, 2 thr, beam 5 + prompt | 34.3 % | 46.9 % | 22.9 % | 2 000 ms | 3 035 ms | — |
| `base` int8, **4 thr**, beam 5 | 43.3 % | 59.4 % | 28.6 % | 2 321 ms | 5 923 ms | 342 MiB |
| `small` int8, 2 thr, beam 5 | 26.9 % | 34.4 % | 20.0 % | 5 209 ms | 13 509 ms | 1 033 MiB |
| `small` int8, 2 thr, beam 1 | 29.9 % | 43.8 % | 17.1 % | 5 505 ms | 8 297 ms | 810 MiB |

Long turns (the 20 s cap the contract allows; 16.4 s HU, 14.8 s DE concatenations):

| Model | 16.4 s Hungarian | 14.8 s German |
|---|---|---|
| `tiny` int8 | 1 532 ms | 1 141 ms |
| `base` int8 | 3 389 ms | 2 592 ms |

**Consequences, stated plainly:**

- **Only `tiny` fits the current `asrFinalDeadlineMs: 1500`.** `base` needs ≈2.3 s at p95 and
  ≈3.4 s for a near-cap turn. The deadline must change (§8.2) or the model must be `tiny`.
- **`small` is not usable interactively.** 5.2 s median / 13.5 s worst for a 3 s utterance and
  ~1 GiB resident on a box with 4.1 GiB available. It is the quality tier that makes Hungarian
  numbers and names right, and it costs 5–13.5× real time. Rejected for v1, kept documented.
- **Four threads make it slower**, because the host is not idle and this CPU has 2 physical cores.
- A locale prompt is the cheapest quality lever found: **−9.4 pp WER overall, −9.4 pp on Hungarian,
  and it fixes the two errors that mattered most** (the greeting's "főpályaudvar" and
  "Herr Kovács"). It costs ~250 ms of p50 decode. Adopted.

## 5. Measured MT

### 5.1 The named target does not exist: there is no direct HU↔DE Argos package

The Argos package index (100 packages) contains exactly four packages touching these languages —
`hu→en`, `en→hu`, `de→en`, `en→de`. **There is no `hu↔de` package**: LibreTranslate/Argos would
translate Hungarian→German by pivoting through English, i.e. two model hops per turn, and each hop
can lose or distort the same content twice.

### 5.2 Argos pivot, measured

| | hu→de (2 hops) | de→hu (2 hops) |
|---|---|---|
| import cost | 3.5–4.5 s (imports **torch + stanza**) | 4.5 s |
| **RSS after import** | **603 MiB** | **610 MiB** |
| peak RSS (4 models + torch) | 1 166–1 173 MiB | 1 144 MiB |
| first call (stanza on) | 11 537 ms | 4 804 ms |
| first call (stanza off) | 5 170 ms | — |
| warm p50 per sentence | 287–448 ms | 209–367 ms |
| installed footprint | 420 MiB packages **+ 5.8 GiB venv** (`nvidia/*` 3.0 GiB + torch 1.1 GiB + triton 1.0 GiB) | same |

Quality (real output, hu→de): greetings and names fine, but the name is **translated as a common
noun** — *"Kovács úr"* → *"Herr Kovács"* in one sentence and *"Der Schmied"* (kov ács = smith) in
another — the negation lost its verb (*"Nem kérek kávét"* → *"Kein Kaffee, danke."*), and a price
became a range: *"négyezer-ötszáz forint"* (4 500) → *"viertausend bis fünfhundert"* (4 000 to 500).
Full transcripts in the benchmark document.

Licences: `hu_en`/`en_hu` declare **CC-BY 4.0** inside the package; the `de_en`/`en_de` v1.3
packages declare **no licence at all** in their metadata or README. Argos itself is MIT.

### 5.3 Why the torch dependency matters here

Argos has no way to run without `stanza` → `torch`: `argostranslate/sbd.py` imports `stanza` at
module import, and `translate.py` imports `sbd` unconditionally. On this host that is **+610 MiB
RSS before a single word is translated**, for a dependency used only for sentence splitting, plus
a 5.8 GiB install that is 3.0 GiB of `nvidia/*` CUDA libraries on a machine with no GPU.
`ARGOS_STANZA_AVAILABLE=false` avoids building the stanza pipelines (first call 11.5 s → 5.2 s)
and changes nothing about quality, but does **not** avoid the torch import.

### 5.4 Direct pair, measured — and adopted instead of the pivot

`Helsinki-NLP/opus-mt-hu-de` and `…-de-hu` are **Apache-2.0** bilingual Marian models: one hop,
no English pivot, no torch (CTranslate2 only).

| | hu→de | de→hu |
|---|---|---|
| load | 0.29 s | 0.23 s |
| peak RSS (one model) | **151 MiB** | **151 MiB** |
| p50 / max per sentence | **99.5 ms** / 136.5 ms | **99.0 ms** / 108.7 ms |
| on-disk (int8) | 75.4 MiB | 75.4 MiB |

Quality on the same fixtures is **better in every sentence that matters**:

| Fixture | Argos pivot (hu→de) | Direct opus-mt (hu→de) |
|---|---|---|
| greeting | "Guten Tag. Wie komme ich zum Hauptbahnhof?" | "Wie komme ich zum Hauptbahnhof?" |
| numbers | "Der Zug verlässt die dritte Spur um 15: 30." | "Der Zug fährt um 15.30 Uhr vom dritten Gleis ab." |
| negation | "Kein Kaffee, danke." | "Ich will keinen Kaffee, danke." |
| name | "Herr Kovács wird morgen in Budapest sein." / "Der Schmied wird in Budapest sein." | "Herr Kovács wird morgen in Budapest sein." |
| price | "Das Ticket kostet viertausend bis fünfhundert." | "Das Ticket kostet 4000 bis 500 Euro." ← **still wrong** (§9) |

de→hu is clean in all five fixtures with the direct pair, including *"A jegy négyezerötszáz
forintba kerül."* (4 500 preserved).

**This is a deviation from the owner's named "LibreTranslate/Argos" target and it needs the owner's
acknowledgement (§10, item 1).** It is not a deviation from the owner's *decision*: it is still
free, self-hosted, offline after install, and no content leaves the host. It wins on the three
criteria the card set — licence clarity (Apache-2.0 vs CC-BY-4.0 + two undeclared), memory
(151 MiB vs 1.17 GiB + 5.8 GiB install), and quality (direct vs English pivot). Argos stays
documented as the fallback should the owner prefer the named stack.

### 5.5 A conversion defect that a benchmark would have hidden

The first CT2 conversion of this pair produced **loop-degenerate output** — *"Ich will keinen
Kaffee, danke, danke, danke, danke, danke."*, *"Herr Kowázz Kovák Kovákók Kovákázz…"* — at `int8`
**and** at `float32`, and with `int8_float32` compute. It was not quantisation. The reference
`transformers` run on the same fp32 weights was perfect, which isolated the cause to the caller:
Marian in CTranslate2 requires the **source** sentence to be closed with `</s>`
(`add_source_eos=false` in the converted config). One token fixed it, and per-sentence latency fell
from ~450 ms to ~100 ms because the decoder stopped over-generating.

**Recorded as a hard requirement for the implementation card**: the MT tokenisation step is
`source_sp.encode(text, out_type=str) + ["</s>"]`, and a regression test must assert that a fixed
input yields a bounded, non-repeating output.

## 6. Pinned artefacts (exact identities, licences, digests)

| Artefact | Version | Licence | Files (SHA-256, bytes) |
|---|---|---|---|
| `faster-whisper` | 1.2.1 | MIT | PyPI wheel |
| `ctranslate2` | 4.9.1 | MIT | PyPI wheel |
| `Systran/faster-whisper-base` | HF snapshot `ebe41f70…` | MIT (OpenAI Whisper weights) | `model.bin` `d01c3014881c9c6f3133c182f3d2887eb6ca1c789a7538c5c007196857a0a6a9` 145 217 532 B · `tokenizer.json` `fb7b63191e9bb045082c79fd742a3106a12c99513ab30df4a0d47fa6cb6fd0ab` 2 203 239 B · `vocabulary.txt` `34ce3fe1c5041027b3f8d42912270993f986dbc4bb34cf27f951e34a1e453913` 459 861 B · `config.json` `56a6d8110d311f19c8f0471e562832c7527f146b567275bfca59fcf7c184da9a` 2 309 B |
| `Systran/faster-whisper-tiny` | HF snapshot `d90ca5fe…` | MIT | `model.bin` `dcb76c6586fc06cbdac6dd21f14cfd129cc4cdd9dce19bf4ffa62e59cbe6e6d1` 75 538 270 B |
| `Systran/faster-whisper-small` (measured, **not shipped**) | HF snapshot `536b0662…` | MIT | `model.bin` `3e305921506d8872816023e4c273e75d2419fb89b24da97b4fe7bce14170d671` 483 546 902 B |
| `Helsinki-NLP/opus-mt-hu-de` → CT2 int8 | self-converted | **Apache-2.0** | `model.bin` `7f491b29d3ef56543faf427027a53048cf6db440f53c7cb97a8410a81a6e1288` 76 276 035 B · `source.spm` `246054185680358e2fe8ea9ba30e108b5285dcd50baa9c10d84178dcbd152388` 844 348 B · `target.spm` `de3b166a4308953ed8a7314d49fa86eccda1d04ddd05690cee6670b01892e271` 818 916 B · `shared_vocabulary.json` `85d8d21778dea396016779e7ff405c5b2653a3046bbc64161f270522a166652f` 1 078 751 B |
| `Helsinki-NLP/opus-mt-de-hu` → CT2 int8 | self-converted | **Apache-2.0** | `model.bin` `de15005196708a215e7a816ac7dd9265753b2f3e7210c91f9f3d8947b0882482` 76 276 035 B (same `*.spm` / vocab digests as above) |
| Piper `hu_HU-anna-medium` / `de_DE-thorsten-medium` | piper-tts 1.8.0 | **not declared in the voice JSON** — fixtures only, never shipped | `134086669d0c0565672a4d9d…` 63 220 000 B / `fd270eb3d1ebf91d763f8a0f…` 63 220 000 B |
| Argos `hu_en`/`en_hu` 1.9 (fallback, not shipped) | argostranslate 1.11.0 | CC-BY 4.0 (declared in package README) | `aa47290c64ba26a59dff60da…` 71 809 926 B / `63cd48e94fce5041fb0b3ef6…` 67 859 271 B |
| Argos `de_en`/`en_de` 1.3 (fallback, not shipped) | argos_version 1.9.0 | **none declared** | `becc2b0011f8249fcb89be9e…` 150 512 831 B / `6cd847f0c06c9c66013e6b09…` 143 542 000 B |

Truncated digests above are the 16-hex prefix of the full value in
`docs/evidence/local-benchmark.json` → `artefacts`. The CT2 conversion command, the tokenisation
requirement and the verification procedure are in
[`../archive/2026-11-26-doc-cap/docs/RUNBOOK-LOCAL-STACK.md`](../archive/2026-11-26-doc-cap/docs/RUNBOOK-LOCAL-STACK.md) §3.

## 7. Combined service cost (the feasibility number)

Both engines in one process, one turn at a time, 2 threads:

| Stack | boot | RSS after boot | **peak RSS** | turn p50 | turn p95 | worst turn |
|---|---|---|---|---|---|---|
| `tiny` + **direct** MT | 1.32 s | 361 MiB | **469 MiB** | ~1.0 s | 1.2 s | 1.24 s |
| `base` + **direct** MT | 1.34 s | 403 MiB | **533 MiB** | ~1.6 s | 2.1 s | 2.16 s |
| `tiny` + Argos pivot | 4.73 s | 814 MiB | 1 611 MiB | 1.41 s | 3.7 s | 3.74 s |
| `base` + Argos pivot | 3.96 s | 906 MiB | 1 667 MiB | 2.09 s | 5.0 s | 5.04 s |

"Turn" is measured from *all audio received* (the client's `end`) to *translated text ready*, which
is the interval the contract's `asrFinal` + `mt` deadlines cover.

**The recommended stack therefore costs ~0.5 GiB and ~1.6 s per turn**, against ~1.7 GiB and ~2.1 s
for the pivot stack. On this host (4.1 GiB available, 1.9 GiB of swap already in use) that is the
difference between "fits with headroom" and "one more service away from thrashing". No configuration
allocated more than 1.03 GiB at any point; **no run pushed the host into new swap**, and the peak
was always transient (first translations), not steady-state.

## 8. Consequences for the wire contract (speech-v1)

The contract was derived from the client (`Sources/HidCore`, `Sources/HidApp`) and then compared
against what local engines can actually produce. Full delta with test vectors:
[`../archive/2026-11-26-doc-cap/docs/SPEECH-V1-LOCAL-DELTA.md`](../archive/2026-11-26-doc-cap/docs/SPEECH-V1-LOCAL-DELTA.md).

### 8.1 Partials disappear — honestly, not silently

`asr.partial` cannot be produced by full-turn local ASR. A partial would require re-decoding the
buffer on every update, at 0.7–1.5 s (tiny/base, and that grows with buffer length) per update: the
partials would arrive *slower than speech* and the last one would land after the speaker stopped.

- The broker **does not emit** `asr.partial` in local mode. The event stays in the schema (no
  breaking change, `mutable: true` already means "display only").
- The client must already tolerate zero partials — partials are display-only and never translated
  (ADR-001 §4 rule 3). **Verified in the client**: `ConversationMachine.partial` only updates the
  live source line; the turn completes on `asr.final`. No timer fires on missing partials.
- **UX consequence:** while the speaker talks, the source line stays empty and the listening
  indicator runs; the text appears at `end` + ASR latency. This is a visible regression against the
  cloud UX and must be shown in the app as such (not as a frozen UI). Copy is the app lane's call.

### 8.2 Deadlines must be re-derived from measurement

| Field (in `ready` and `/v1/healthz`) | Old | Local value | Basis |
|---|---|---|---|
| `asrFinalDeadlineMs` | 1 500 | **3 000** with `base`, **1 500** with `tiny` | base p95 1 951 ms, prompt 2 248 ms, near-cap turn 3 389 ms |
| `mtDeadlineMs` | 1 000 | **1 000 unchanged** | direct MT p50 99 ms, max 137 ms — 10× margin |
| `ttsFirstFrameDeadlineMs` | 900 | **removed from the local path** | no broker TTS: playback is on-device |
| `pcmCapBytes` | 640 000 (20 s) | **unchanged, but flagged** | a 20 s turn costs 3.4 s (base) of ASR, i.e. beyond any interactive deadline |

`asr.timeout`'s registry message ("within the 1.5 s end-of-turn deadline") is part of the published
contract and must be re-worded in the same change that moves the number. The code must **not** report
a 1.5 s deadline while allowing 3 s.

### 8.3 No cloud TTS, and a safe local-voice path

- `POST /v1/synthesize` no longer proxies Azure. With the local stack it answers
  **`422 tts.voice_unavailable`** — always, because the broker has no synthesiser.
- The client's rule is already right: `Playback.exactVoice(for:)` matches **exactly** (`de-DE` ≠
  `de-AT`), and the comment forbids substituting a wrong-language voice. What changes is the fallback:
  instead of a broker call, a missing exact voice must produce **local instructions** — "install a
  Hungarian/German voice in iOS Settings → Accessibility → Spoken Content → Voices" — with the
  translated text still shown and selectable. **Never** a cloud voice, never a wrong-language voice.
- A missing voice must not fail the turn: text-only presentation is a complete result.

### 8.4 Cancel, backpressure, replay

- `cancel` must **discard** the buffered PCM and the in-flight decode and never emit a final. Fencing
  already exists (`Turn.epoch`); with a local engine the decode is synchronous CPU work, so the turn
  must run it in a worker thread and check the epoch before emitting.
- **Concurrency must drop to 1.** `max_concurrent_turns` is 4 today and `cpu_threads=2`; two parallel
  decodes would double the p50 and starve the host. One active turn, one queued at most, and a
  `429 limit.rate` beyond that.
- **No automatic resend.** A failed turn is never re-uploaded (ADR-001 §4 rule 8); the client keeps
  its in-RAM audio only for the local fallback it already implements.
- Backpressure: the WebSocket read loop must not queue an unbounded number of frames while the
  decoder runs; the 20 s cap plus a bounded queue is the limit.

### 8.5 Consent wording must change (it currently names a third party)

The rationale sheet says, in both languages, that speech *"is processed by the translation service"*
(`Sources/HidApp/Sheets.swift`, `RationaleSheet`). With local engines that sentence is now
**inaccurate in the reassuring direction**: the truth is better than the copy.

Required replacement (owner-server processing, no third party): the text must say the recording is
processed **on your own server** (the owner's host), not by a translation provider, and that nothing
is sent to Microsoft/Google/an external service. The mic consent itself stays: **iOS microphone
permission is not consent to upload**, the disclosure still precedes the first byte, and no turn
starts without it (ADR-001 §8, unchanged).

## 9. Accuracy caveats that must not be lost

1. **Synthetic speech flatters and handicaps at the same time.** Fixtures were generated with Piper
   neural voices, not by a human. Whisper's reported WER against real human speech on this host is
   **unknown**; the numbers are a *comparison* between configurations, not a product claim.
2. **Hungarian is the weak direction, by a wide margin.** base+prompt: 50 % WER HU vs 25.7 % DE;
   tiny: 68.8 % vs 25.7 %. Hungarian number words (*tizenöt*, *harminckor*), case suffixes
   (*-ról*, *-ban*) and fused name+suffix forms (*Kovácsúrhoan*) are where it breaks.
3. **WER over-penalises number formatting.** `small` writing "15 óra 30" for *"tizenöt óra
   harminckor"* is counted as two substitutions although the meaning survives — and it is exactly
   what a translator needs. Read the transcripts, not just the score.
4. **ASR errors are amplified by MT, not smoothed.** The decoder translates a garbled source
   confidently: *"A van nattiszenet úra hármitskar indú a hármadik vágányról."* →
   *"Die Van Natseshenet Tour ist eine dreigleisige Tour."* Transcript error and MT error must be
   reported separately; never blame MT for a bad transcript.
5. **MT has its own reproducible failures.** Numbers written as words (*négyezer-ötszáz* → "4000 bis
   500"), and currency hallucination (*forint* → "Euro" / "dollár") when the source is degraded.
   Proper names survive in de→hu and usually in the clean hu→de path, but *"Kovács úr"* can become
   *"der Schmied"* when ASR drops the case marking.
6. **Negation is preserved in de→hu in all fixtures, and in clean hu→de; it is lost when ASR
   mangles the verb** (*"Nem kérek"* → *"Nem kira"* → *"Ich danke Ihnen nicht für Kira"*).
7. **No real-time claim is supported.** p50 ~1.0 s (tiny) / ~1.6 s (base) *after the speaker stops*,
   plus playback. "Sub-second while speaking" is exactly what the local stack cannot do.

## 10. Owner decision — **option B accepted**: the per-direction quality stance

**Decided 2026-11-26 by the owner** (rescue card `t_565c8f82`, owner directive; recorded here as
this ADR's decision, not as a new measurement). The option table in §10.1 is kept as the record of
what was weighed, so the choice can be re-read instead of re-argued.

### 10.1 The finding the decision rests on

**The stack is feasible; the product requirement it must serve is not met equally in both
directions.** Verified end to end on this host — the numbers are in §4, §5 and §9 and are not
restated here as new claims:

- **German → Hungarian** at ~1.0 s (tiny) / ~1.6 s (base) per turn, and all five `de→hu` fixtures
  translate correctly with the direct pair, including 4 500 and the proper name.
- **Hungarian → German** is not usable at that latency with any model that fits: every model that
  fits the budget mangles Hungarian badly enough that the translation is wrong or meaningless
  (numbers, names, negation). The model that does get Hungarian right (`small`) needs
  **5.2–13.5 s per turn and ~1 GiB** (§4) — dictation, not conversation.
- **Typed text** (no ASR) is unaffected and excellent in both directions at **~100 ms**.

|| Option | Turn latency | HU→DE quality | Memory | Verdict |
|---|---|---|---|---|---|
|| A. `tiny` + direct MT | ~1.0 s | poor (68.8 % WER) | 469 MiB | rejected — buys ~0.6 s and makes the weak direction unusable rather than imperfect |
|| **B. `base` + direct MT + prompt** | **~1.6–2.2 s** | **weak (50 % WER)** | **533 MiB** | **ACCEPTED — this ADR** |
|| C. `small` + direct MT | 5.2–13.5 s | fair (34.4 % WER) | >1 GiB | rejected — outside conversational latency and this host's memory |
|| D. Typed text only | ~0.1 s | n/a (no ASR) | 300 MiB | not adopted as v1 — typing stays available as the always-working path |

### 10.2 The stance, per direction

The decision is not "the translation is good". It is a **per-direction** claim, and the product must
speak in the same granularity.

|| Direction (microphone) | Measured basis | Product stance |
|---|---|---|---|
|| **German → Hungarian** | `de` WER 25.7 % (base+prompt) / 28.6 % (base); 5/5 fixtures correct; live 1.35–1.36 s (§11.1) | **Good.** Ships as the working direction, with **no quality caveat in the UI**. A caveat here would make the HU→DE caveat meaningless. |
|| **Hungarian → German** | `hu` WER 50.0 % (base+prompt), 59.4 % (base), 68.8 % (tiny); the failure classes in §10.3 | **Visibly imperfect — shipped and disclosed for this direction only**, before and during use (§10.4). |
|| **Typed, both directions** | ~100 ms, correct in both directions | **Unaffected** by this decision. |

"Visibly imperfect" is a *product* term, defined in §10.3. It is not a claim that HU→DE is "a little
less polished": the owner accepted the **disclosure**, not the defect.

### 10.3 What "visibly imperfect" means concretely for Hungarian → German

It means: **a Hungarian speaker's turn can produce a German sentence that reads fluently and is
factually wrong, and the German-speaking listener cannot tell from the German alone.** Concretely,
these are the four measured failure classes:

1. **Numbers are lost or re-valued.** `négyezer-ötszáz` → *"4000 bis 500"* (§9, item 5). Hungarian
   number words (*tizenöt*, *harminckor*) are where ASR breaks first (§9, item 2), and at a **50 %
   word error rate** half of the recognised words differ from what was said, on average.
2. **Currency is substituted.** *forint* → *"Euro"* / *"dollár"* when the source is degraded
   (§9, item 5). A price becomes a different price.
3. **Proper names degrade or are translated.** *"Kovács úr"* → *"der Schmied"* when the case marking
   is dropped (§9, item 5). Names survive in `de→hu`, and usually in the clean `hu→de` path.
4. **Negation can invert the meaning.** *"Nem kérek"* → *"Nem kira"* → *"Ich danke Ihnen nicht für
   Kira"* (§9, item 6). Negation survives every `de→hu` fixture and the clean `hu→de` path; it is
   lost exactly when ASR mangles the verb — which the listener cannot see.

Two properties make the disclosure mandatory rather than polite:

- **It is unpredictable per turn.** The same speaker saying the same thing gets a good and a bad
  German on different turns. There is no user-side rule ("speak slower") that removes it.
- **Errors are amplified, not smoothed.** The decoder translates a garbled source *confidently*
  (§9, item 4). The output carries no tell: no hesitation, no odd grammar marker, no placeholder.

Working definition, used by this ADR and by the UI obligation in §10.4: a HU→DE turn is **visibly
imperfect** when it produces a fluent German sentence in which a number, a currency, a proper name or
a negation is wrong. **Any one of the four is enough.** Corroborating (not primary) evidence: release
audit `t_73f156fd` reports **HU→DE 2/15** acceptable on its 30-case corpus; that corpus is not in
this tree, so it is cited as corroboration — the basis of this section is §4, §5 and §9.

### 10.4 How the UI states it — the obligation this decision creates

Behaviour is decided here; the words belong to the copy deck.

1. **Per direction, never global.** The statement appears only when the **source is Hungarian and the
   target is German**. `de→hu` carries no quality caveat, and there is **no** global "translations
   may be inaccurate" disclaimer: a shared disclaimer would erase the single distinction this
   decision rests on.
2. **At the point of the direction choice, before the first turn.** Visible on the conversation
   surface's direction control and on the HU→DE card's header, readable **before** the user starts
   speaking — not only after a bad result. No one-time modal, no onboarding page, no settings-only
   note.
3. **Persistent for the whole HU→DE session**, gone again after switching back to `de→hu`. A
   dismissal must not survive the session: a permanent dismissal recreates the silent defect this
   decision exists to prevent.
4. **It names what to distrust and what to do**, in three parts: this direction is approximate;
   numbers, names and negations can come out wrong; check what matters with the other person, or
   type it.
5. **In the user's UI language** (EN / HU / DE, §17 deck) and at the accessibility floor of the
   surface it sits on: reachable by VoiceOver as part of the direction control's label/value, and
   announced when the direction changes — never icon-only or colour-only (spec §2.2 / D2).
6. **No unprovable numbers.** The statement may not name a provider, an accuracy percentage, a WER
   figure or "mostly correct": none of those is measured for human speech (§9, item 1), and each
   would be a new false claim in the product.
7. **Not provisional.** The disclosure ships as approved copy, or the direction does not ship with a
   microphone. It is part of the v1 acceptance, not a nice-to-have.

Proposed wording — **not approved copy**, listed so the copy deck has a concrete starting point and
so the acceptance is testable:

|| Language | Proposed string |
|---|---|---|
|| EN | Hungarian → German is approximate. Numbers, names and negations can come out wrong — check anything important with the other person, or type it instead. |
|| DE | Ungarisch → Deutsch ist angenähert. Zahlen, Namen und Verneinungen können falsch ankommen — Wichtiges mit dem Gegenüber prüfen oder tippen. |
|| HU | A magyar → német irány hozzávetőleges. A számok, nevek és tagadások hibásan jöhetnek át — a fontosat ellenőrizze a beszélgetőtárssal, vagy írja be. |

**State in the tree, measured 2026-11-26:** the disclosure is **not implemented** in 1.1 (13).
`Sources/HidCore/Copy.swift` contains no direction- or quality-related key and no surface renders a
direction caveat. The requirement is therefore an **open v1 item** in
[`../../STATUS.md`](../../STATUS.md), and no HU→DE speech claim may be called "v1" before it lands.

### 10.5 What option B does not license

- Not a claim that HU→DE "works": it ships with a stated defect. No release note may call the pair
  balanced, symmetric or equally usable.
- Not a claim of on-device processing: the engines run on the owner's host (ADR-002; §2), and the
  app's copy must keep saying so (§8.5).
- Not a claim of parity with a hosted MT service, and not a promise that a later candidate fixes the
  quality: only a better Hungarian ASR or a larger MT model changes §4/§5, and neither is in the v1
  budget.
- Not a licence to switch direction automatically: no auto-detect, no "best effort" path that
  silently turns a `de→hu` turn into `hu→de`.

### 10.6 Measured device turns (1.1 (9) `3476fd1`, 2026-11-26 21:15–21:21Z)

The substitute energy VAD decided these turns, not WebRTC VAD. The floor is 0.004 RMS
(≈ −48 dBFS); the 0.015 RMS level only registered speech at the mouth.

**DE→HU**

| Turn | Duration / frames | asr_ms | mt_ms | Result | Note |
|---|---|---|---|---|---|
| `e02f594c` | 2.300 s / 115 | 1512 | 134 | `finished` | conversational distance |
| `5b64cf4f` | 2.900 s / 145 | 1311 | 159 | `finished` | conversational distance |
| `e1b38eb4` | 4.780 s / 239 | 1623 | 191 | `finished` | conversational distance |
| `21f8aad2-294d-4b8c-8a95-150bb12f9497` | total 4195 ms | 1401 stop→ASR | 90 ASR→MT | `finished` | detailed staging; broker asr_ms 1362 / mt_ms 76 on 0.980 s / 49 frames; transcript "Wie geht es dir heute?" → "Hogy vagy ma?" (22/13 bytes byte-exact) |

**HU→DE**

| Turn | Frames | asr_ms | mt_ms | Segments | Result |
|---|---|---|---|---|---|
| `1267cc56` | 94 | 1722 | 131 | 1 | `ok` (21:21:17Z) |

**Session census** (21:15:08–21:19:22Z): 10 turns, 7 finished, 2× `asr.timeout`, 1× `pcm.empty`.
Broker RTT and first-token latency are structurally unobservable from the client log and are
documented as such, not fabricated.

The `asr.timeout` reproducibility is recorded as an open reliability item: the local 3000 ms
deadline on a 2-thread CPU faster-whisper/base-int8 can fire under load. The client label bug that
made these timeouts read as route-change cancellations was fixed by `t_2dc0e160`.

### 10.7 Gate #7 stays `UNSCORED` — and this is the named reason

Option B settles *what quality is acceptable*; it does not score the device. ADR-001 §6 requires
**≥30 usable turns per direction, on the exact device and digest**, before any timing or accuracy cell
is scored. The fixed reference sentence "Guten Morgen. Ich möchte bitte einen Kaffee ohne Zucker."
was **not spoken by the owner** on `your-phone`, so gate #7 keeps the state `UNSCORED` with that
named reason — not `PASS`, not `SCORED`, and not "failed" either. The host-side numbers in §4/§5
and in
[`../archive/2026-11-26-doc-cap/docs/LOCAL-STACK-EVIDENCE.md`](../archive/2026-11-26-doc-cap/docs/LOCAL-STACK-EVIDENCE.md)
are not device numbers and never score the gate.

### 10.8 What follows from this decision

|| Follow-up | Owner | Why it follows |
|---|---|---|---|
|| HU→DE per-direction disclosure in the copy deck and the surfaces (§10.4) | design/copy lane, then app lane | the decision is only honest if the app states it |
|| Speak the fixed reference sentence on `your-phone` so gate #7 can be scored | owner | the only thing that can move gate #7 (§10.7) |
|| Keep `base` + prompt as the shipped default; no silent "upgrade" to `small` without re-deriving the deadline (§8.2) | broker/dev lane | option B's latency is what the contract deadline is built on |
|| Re-measure before re-quoting: the numbers are this host's (§11) | QC | any ASR model or host change invalidates §4/§5 |

## 11. What this ADR does not claim

- No device evidence of any kind: no install, no launch, no microphone, no on-device latency.
- No human-speech accuracy: fixtures are synthetic (Piper), authorised, and generated for this
  benchmark. No owner audio was captured or used.
- No 48-hour soak, no concurrent-user test, no reboot test, no thermal/throttling measurement.
- No claim that the numbers transfer to other hardware. They are this host's numbers.

### 11.1 Implementation outcome (successor card `t_8e2144ac`)

The engines are wired and deployed. The implementation confirmed the measurement and changed three
operational details, all recorded in [`../archive/2026-11-26-doc-cap/docs/LOCAL-STACK-EVIDENCE.md`](../archive/2026-11-26-doc-cap/docs/LOCAL-STACK-EVIDENCE.md):

1. **`CPUQuota=200%`, not the draft 150 %** — at 150 % a p95 decode (2.25 s) stretched to ≈3.0 s,
   i.e. onto the end-of-turn deadline. 200 % of a 4-vCPU host keeps the measured latency.
2. **No queued turn.** Concurrency is 1 and the second `start` is refused with the retryable
   `limit.concurrency`. A 1-deep queue would delay `ready` while the client is already streaming
   (it sends audio immediately after `start`), so its first frames would bounce with
   `ws.turn_required`. Bounded refusal beats a late admission.
3. **The legacy Azure keys are dead placeholders.** They were empty (`length=0`) on this host, are
   no longer required, and the local path never reads them; `healthz.legacy` reports a count and
   `used: false`. Nothing was deleted from the owner's env file.

Live numbers reproduce §4/§5 within noise (hu→de 1.66–1.76 s end to end, de→hu 1.35–1.36 s, peak
RSS 554 MiB, systemd peak 498 MiB). **§10's finding is unchanged and visible on the live service**:
the 4.11 s Hungarian fixture still comes back with *"hogyan"* mangled, and a 2.04 s one degrades
badly. The client lane (`t_2c30250d`) is the other half of this: without its `hasContent` change a
partial-free recogniser is still invisible to the shipped app.

## 12. References

- Benchmark (human-readable, with transcripts): [`../archive/2026-11-26-doc-cap/docs/BENCHMARK-LOCAL-STACK.md`](../archive/2026-11-26-doc-cap/docs/BENCHMARK-LOCAL-STACK.md)
- Benchmark (machine-readable): [`../evidence/local-benchmark.json`](../evidence/local-benchmark.json)
- Contract delta: [`../archive/2026-11-26-doc-cap/docs/SPEECH-V1-LOCAL-DELTA.md`](../archive/2026-11-26-doc-cap/docs/SPEECH-V1-LOCAL-DELTA.md)
- Local-stack runbook: [`../archive/2026-11-26-doc-cap/docs/RUNBOOK-LOCAL-STACK.md`](../archive/2026-11-26-doc-cap/docs/RUNBOOK-LOCAL-STACK.md)
- Hosting (unchanged): [`0002-home-hosting.md`](0002-home-hosting.md)
- Pipeline/protocol (unchanged parts): [`0001-speech-translation.md`](0001-speech-translation.md)
