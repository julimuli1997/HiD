# Local stack — deployment evidence

**What this is:** proof that the free, self-hosted stack decided in
[ADR-003](adr/0003-free-self-hosted-local-pipeline.md) is *deployed and working* on `your-host`,
with the numbers this host actually produced. Everything below is either a command output
quoted verbatim or a digest computed here. Nothing is estimated.

**Deployed revision:** the commit that introduced this file —
`git log -1 --format=%H -- docs/LOCAL-STACK-EVIDENCE.md`. The measurement it implements is
ADR-003 (`7145f96`), deployed on top of `fda066c`.

**One-line status:** ASR (`faster-whisper` `base` int8) and MT (direct Apache-2.0 OPUS-MT,
hu↔de, int8) run **in the broker process** on the owner's host, ~1.4–1.8 s per turn over the
real tailnet origin, no cloud provider, no key, no egress. German→Hungarian is good;
**Hungarian→German is the known weak direction** and this document does not hide it (§10).

---

## 1. What is running

| Fact | Value |
|---|---|
| Host | `your-host` (4 vCPU, 2 physical cores, 7.0 GiB RAM, 2.2 GiB swap in use at deploy time) |
| Service | systemd **user** unit `hid-broker.service`, `enabled`, `Linger=yes` (starts at boot) |
| Listen | `127.0.0.1:8090` (loopback only — no LAN bind) |
| Publication | `tailscale serve` → `https://your-host.tailnet.ts.net` **tailnet only**, no Funnel |
| Mode | `personal` (one static bearer, digest-only on the host) — unchanged by this work |
| Providers | `asr: local:faster-whisper/base-int8`, `mt: local:opus-mt/hu-de+de-hu-int8`, `tts: none` |
| Deadlines | `asrFinal: 3000` (advertised **and** enforced from one value), `mt: 1000` |
| Limits | `MemoryMax=1G`, `CPUQuota=200%`, `TasksMax=64`, `Restart=always`, `NoNewPrivileges`, `PrivateTmp`, `ProtectSystem=strict`, `ProtectHome=read-only`, `UnsetEnvironment=SSH_AUTH_SOCK GPG_AGENT_INFO` |

`/v1/healthz` as served (verbatim, trimmed to the relevant keys):

```json
{"status":"ok","mode":"personal","build":"home-your-host",
 "auth":{"store":"memory","attest":"not_used"},
 "providers":{"asr":"local:faster-whisper/base-int8",
              "mt":"local:opus-mt/hu-de+de-hu-int8","tts":"none"},
 "deadlinesMs":{"asrFinal":3000,"mt":1000,"ttsFirstFrame":900,"start":2000},
 "caps":{"pcmBytes":640000,"frameBytes":640,"textChars":2000,"ttsChars":1000},
 "local":{"asr":{"ready":true,"detail":"ready","threads":2},
          "mt":{"ready":true,"detail":"ready","threads":2,"directions":["hu-de","de-hu"]}},
 "legacy":{"providerKeysPresent":0,"used":false}}
```

`legacy.providerKeysPresent: 0` is honest, not a bug: `AZURE_SPEECH_KEY` and
`AZURE_TRANSLATOR_KEY` exist in `~/.config/hid-broker/env` as **empty placeholders**
(`length=0`, checked without printing values). There was never a usable key on this host —
which is also why the pre-change broker reported `unconfigured` rather than a provider error.
They are **not required** any more and are **not read** by the local path; the env file was
therefore left byte-identical (see §4) and no secret was deleted.

## 2. Model cache (installed, digest-verified, read-only)

Root: `~/.local/share/hid-models` — mode `0700`, files read-only to the service
(`ProtectHome=read-only`), total **292 MiB**.

| File | Bytes | SHA-256 | Licence / origin |
|---|---|---|---|
| `whisper/base/model.bin` | 145 217 532 | `d01c3014881c9c6f3133c182f3d2887eb6ca1c789a7538c5c007196857a0a6a9` | `Systran/faster-whisper-base`, MIT, CT2 int8 (as measured) |
| `whisper/base/{config.json,tokenizer.json,vocabulary.txt}` | 2 309 / 2 203 239 / 459 861 | `56a6d811…`, `fb7b6319…`, `34ce3fe1…` | same snapshot |
| `mt/hu-de/model.bin` | 76 276 035 | `7f491b29d3ef56543faf427027a53048cf6db440f53c7cb97a8410a81a6e1288` | `Helsinki-NLP/opus-mt-hu-de` → CT2 int8, **Apache-2.0** |
| `mt/de-hu/model.bin` | 76 276 035 | `de15005196708a215e7a816ac7dd9265753b2f3e7210c91f9f3d8947b0882482` | `Helsinki-NLP/opus-mt-de-hu` → CT2 int8, **Apache-2.0** |
| `mt/*/shared_vocabulary.json`, `source.spm`, `target.spm`, `config.json` | 1 078 751 / 844 348 / 818 916 / 223 per direction | `85d8d217…`, `24605418…` / `de3b166a…`, … | same conversions |

The Whisper directory is **flat** (real files, not the Hugging Face cache's symlinks) so the
loader is handed a plain local path and `local_files_only=True` — there is no hub resolution to
fall back to. `mt/*/config.json` carries `decoder_start_token: "<pad>"` and
`add_source_eos: false`; both are validated at load time and a wrong value refuses the
direction (`detail: bad_conversion`) instead of serving loop-degenerate output.

Rejected and **not** installed: Whisper `small` (461 MiB, 5.2–13.5 s/turn) and the Argos/English
pivot (no direct hu↔de package, torch stack, 5.8 GiB venv).

## 3. Runtime dependencies (pinned to the measured versions)

`broker/services/speech-broker/requirements-local.txt`, installed into the broker's own venv:

```
faster-whisper 1.2.1   ctranslate2 4.9.1   sentencepiece 0.2.3   numpy 2.5.5
tokenizers 0.23.3      huggingface_hub 2.4.0   onnxruntime 1.32.0   av 19.0.2   tqdm 4.68.0
```

`av` is present (faster-whisper declares it) but **never on the decode path**: the adapter hands
the model a `float32` numpy array, because `av>=19` + faster-whisper ≤1.2.1 raises
`TypeError: metadata_errors` on *file* decoding.

## 4. What changed on the host (and what did not)

| Artefact | Before | After |
|---|---|---|
| `~/.config/systemd/user/hid-broker.service` | `MemoryMax=512M`, Azure-only providers | local-engine env (`HID_*`), `MemoryMax=1G`, `CPUQuota=200%`, `TasksMax=64`, `Restart=always`, `UnsetEnvironment=SSH_AUTH_SOCK GPG_AGENT_INFO`, `HF_HUB_OFFLINE=1`, `TRANSFORMERS_OFFLINE=1` |
| `~/.config/hid-broker/env` | token digest + two empty Azure placeholders | **unchanged, byte-identical** (`sha256 d082dfedea44c42bc7b7dade8c3b7ac42253910e6df7d7c498b9ecdd3be7a335`) |
| `tailscale serve` | `https://your-host.tailnet.ts.net` → `127.0.0.1:8090` | unchanged |
| Token | one static bearer, digest-only | unchanged (no rotation, no new credential) |

Backups taken before the change, `0600`, digest-recorded:

```
~/.config/hid-broker/backup-20261126T134720Z/hid-broker.service   sha256 6b1ba76abc7ad3b19b9c5e80e44ef2ca489fddc00951edcdd6d904eabb56c287
~/.config/hid-broker/backup-20261126T134720Z/env                   sha256 d082dfedea44c42bc7b7dade8c3b7ac42253910e6df7d7c498b9ecdd3be7a335
```

`SSH_AUTH_SOCK` (and `GPG_AGENT_INFO`) were inherited from the systemd user manager before this
change — verified in `/proc/<pid>/environ`. Now: `SSH_AUTH_SOCK count: 0`. The broker signs
nothing and needs no agent.

## 5. Live proof: real audio through the real origin

`broker/deploy/local_stack_probe.py` — 16 kHz PCM16 fixtures from `broker/tests/fixtures/local/`
(sha256 recorded, see §10), streamed as 640-byte frames over `wss://your-host.tailnet.ts.net`
with the real bearer, exactly as the app does.

```
[PASS] healthz.reachable  200
[PASS] healthz.local_providers  {'asr': 'local:faster-whisper/base-int8', 'mt': 'local:opus-mt/hu-de+de-hu-int8', 'tts': 'none'}
[PASS] healthz.local_ready  {'asr': {'ready': True, ...}, 'mt': {'ready': True, ...}}
[PASS] healthz.deadline_is_advertised  {'asrFinal': 3000, 'mt': 1000, ...}
[PASS] auth.missing_is_unauthorized  [401, 'auth.unauthorized']
[PASS] auth.wrong_is_token_invalid   [401, 'auth.token_invalid']
[PASS] wss.wrong_token_denied_before_upgrade  [401, 'auth.token_invalid']
{"fixture":"hu_01_greeting","direction":"hu-de","types":["asr.final","mt.final"],"partials":0,
 "transcript":"Jó napot kívánok, hogy a jutok el a főpályaudvar.",
 "translation":"Ich wünsche Ihnen einen guten Tag, um den Hauptbahnhof zu erreichen.",
 "engine":"local:opus-mt-hu-de-int8","asr_latency_ms":1510,"mt_latency_ms":116,
 "ready":{"providerMode":"local","asrFinalDeadlineMs":3000,"mtDeadlineMs":1000},"wall_ms":1655}
{"fixture":"de_03_negation","direction":"de-hu","types":["asr.final","mt.final"],"partials":0,
 "transcript":"Ich möchte kein Kaffee, danke.","translation":"Nem kérek kávét, köszönöm.",
 "engine":"local:opus-mt-de-hu-int8","asr_latency_ms":1272,"mt_latency_ms":72,"wall_ms":1359}
... all rows PASS ...
{"ok": true}
```

Two things a reader should notice rather than have explained away:

- `providerMode: "local"` and `asrFinalDeadlineMs: 3000` in the `ready` frame — the advertised
  value is the enforced one (both come from `Budgets`; `/v1/healthz` agrees).
- **No `asr.partial` at all.** That is the contract delta from
  [`SPEECH-V1-LOCAL-DELTA.md`](SPEECH-V1-LOCAL-DELTA.md) §2 and it is why the app lane
  (`t_2c30250d`) had to stop deriving "the user spoke" from partials.

## 6. Latency and memory on this host

Per-turn, live over the tailnet (3 runs, warm — the model is resident from boot):

| Direction | ASR | MT | End-to-end (wall) |
|---|---|---|---|
| hu-HU → de-DE, 4.11 s audio | 1 510 / 1 566 / 1 601 ms | 116 / 117 / 125 ms | 1 655 / 1 713 / 1 758 ms |
| de-DE → hu-HU, 1.97 s audio | 1 270 / 1 272 / 1 258 ms | 70 / 72 / 85 ms | 1 354 / 1 359 / 1 358 ms |

Cold start (service boot, models loaded before the first request):

```
{"event":"asr.local_loaded","engine":"local:faster-whisper/base-int8","ms":564.1,"threads":2}
{"event":"mt.local_loaded","engine":"hu-de","ms":175.5,"threads":2}
{"event":"mt.local_loaded","engine":"de-hu","ms":169.4,"threads":2}
```

≈0.9 s added to boot; no first-turn penalty (the load is at startup, not inside a turn).

Memory: `systemd` `MemoryPeak` **522 067 968 B (498 MiB)**, `MemoryCurrent` 427 MB with the
292 MiB model cache mapped. In-process RSS: 413 MiB after load, **554 MiB peak** — the
ADR-003 figure (533 MiB) reproduced within 4 %. Cap is 1 GiB, so a runaway decode is killed
before it can take the host down.

`CPUQuota=200%` rather than the runbook's draft 150 %: with `cpu_threads=2` the decode wants two
CPUs, and 150 % stretched a p95 decode (2.25 s) to ≈3.0 s — i.e. exactly onto the end-of-turn
deadline. 200 % of a 4-vCPU host keeps the measured latencies and still leaves half the machine.

## 7. Restart and persistence

The unit was replaced and the running process asked to shut down gracefully (`SIGTERM`), with
`Restart=always` bringing it back from the **new** unit:

```
old_mainpid=720624  →  new_mainpid=858645  (active)
```

After the restart: `/v1/healthz` reported both local engines `ready: true`, `deadlinesMs.asrFinal
= 3000`, and the same bearer still worked (the secret did not change). `systemctl --user
is-enabled` → `enabled`; `loginctl show-user user -p Linger` → `Linger=yes`, so the broker
returns after a reboot without a login session.

## 8. Offline after install — no provider egress

- The service holds one socket: `127.0.0.1:8090` (the `tailscale serve` proxy's connection) plus
  its listener. `ss -tnp` filtered to the service PID showed **no non-loopback connection** after
  the turns above.
- The unit pins `HF_HUB_OFFLINE=1` and `TRANSFORMERS_OFFLINE=1`; the loaders pass
  `local_files_only=True` and are handed local directories. There is no code path that resolves a
  model name through a hub.
- `test_adapter_never_touches_the_network` (MT) fails the suite if a socket is opened during a
  translation.
- Nothing was downloaded after the model cache was installed; the only downloads in this task were
  the nine pinned wheels of §3.

## 9. Fail-closed proof: a missing model, live

A throwaway instance on `127.0.0.1:8091` (loopback, torn down afterwards, port confirmed closed)
with `HID_ASR_MODEL` pointing at a directory that does not exist:

```
healthz → "providers":{"asr":"local:faster-whisper/absent-int8"},
          "local":{"asr":{"ready":false,"detail":"missing_model_files"}, "mt":{"ready":true,...}}
turn    → {"types": ["ready","error"], "codes": ["asr.provider_unavailable"], "stages": ["asr"]}
```

No fake transcript, no fallback engine, no hang, no 200 with an empty text. The same class of
failure is covered by unit tests for both engines (`missing_model_files`, `load_failed`,
`bad_conversion`, `decode_failed`).

## 10. Honest limitations (read these before calling it done)

1. **Hungarian→German is still the weak direction**, exactly as ADR-003 §10/§12 measured. On the
   live service the 4.11 s Hungarian fixture came back as *"…hogy a jutok el a
   főpályaudvar."* (the case-marked *hogyan* mangled) and the translation as *"Ich wünsche Ihnen
   einen guten Tag, um den Hauptbahnhof zu erreichen."* — understandable, not clean. On a
   **2.04 s** Hungarian fixture (not used for assertions) the recognition degraded to
   *"Nám két akávet köszönöm."*. Short Hungarian utterances are where it breaks; the ADR's 50 %
   WER stands. German→Hungarian was correct in every fixture tried.
2. **The audio is synthetic** (Piper `hu_HU-anna-medium` / `de_DE-thorsten-medium`, rendered to
   16 kHz). It proves the path end to end; it is **not** evidence about human speech, accents or
   far-field audio. Fixture digests are identical to the benchmark's
   (`ea1e5d26…`, `d8d1015d…`, `3bc0705a…`).
3. **No device evidence.** The owner's iPhone was offline throughout; every number here is
   host-side. The app lane's own client changes are a separate card (`t_2c30250d`).
4. **The probe drops the last <20 ms of a fixture** to make whole 640-byte frames. The broker
   correctly answers `pcm.bad_frame` for a short frame (a real client never sends one), and that
   is why the live transcript differs slightly from the in-process one.
5. **One log line is noise, not a fault:** uvicorn prints `ASGI callable returned without
   completing handshake` when a denial response is sent (any wrong-token probe). The client still
   receives `401` + `auth.token_invalid`; the probe asserts it.
6. **`ws.internal_error` appeared once**, on the first (buggy) probe run that sent a short frame
   and then closed immediately. It did not reproduce on any of the following five turns; the
   `except` handler in `ws.py` is pre-existing and unchanged.
7. **A `cancel` that arrives *while* the finalize is already running is not an abort.** The turn's
   receive loop is busy inside `end()` (bounded by the 3 s deadline), so the cancel is handled
   after it: the decode result is fenced (epoch check) and discarded, no `asr.final`/`mt.final` is
   emitted for a cancelled turn, and the late control frame is answered with
   `turn.already_finished`. A cancel *before* `end` discards the buffer **and** skips the decode
   entirely (tested). Making a mid-finalize cancel pre-empt the worker would need a concurrent
   receive path and would risk out-of-order events on a one-turn socket; that is not what this
   deployment does.
8. **No soak test, no concurrency test beyond the refusal**, no thermal measurement, no reboot
   test (the restart path was exercised, not a full reboot).

## 11. Test evidence

All tests run in `broker/.venv` (3.12), from `broker/`:

| Suite | What it proves | Result |
|---|---|---|
| `tests/test_local_config.py` | selection, half-config refusal, deadline/concurrency, thread bounds, legacy keys | 15 passed |
| `tests/test_local_mt.py` | adapter contract, source-``</s>`` regression, `<pad>` validation, serialisation, no network | 15 passed |
| `tests/test_local_asr.py` | one segment / no partials, measured decoding params, bounded buffer, cancel, fail-closed | 19 passed |
| `tests/test_local_wiring.py` | provider selection, healthz names + readiness, advertised == enforced, TTS closed, legacy keys ignored | 15 passed |
| `tests/test_local_guards.py` | auth before inference (spies), body cap, one turn at a time (`limit.concurrency`), cancel leaks nothing, cancel-after-final is answered not obeyed | 18 passed |
| `tests/test_local_log_fields.py` | the new log fields survive the payload-free allowlist | 2 passed |
| `tests/test_local_integration.py` | **real int8 weights + real audio**: exact transcripts, exact translations, both RUNBOOK §3.4 MT assertions, healthz against the real cache | 13 passed |
| rest of the suite (contract, auth, turns, REST, log hygiene, fixtures) | unchanged behaviour | 184 passed, 2 skipped (`azure-data-tables` not installed) |

Each slice was written test-first and watched fail before the code existed (config selection,
MT adapter, ASR adapter, wiring/health, transport guards, log fields, and the contract-schema gap
`asrFinalDeadlineMs: const 1500`).

## 12. Contract changes (all additive or value-level, none required by the shipped client)

| Change | Why it is safe |
|---|---|
| `ready.providerMode` gains `"local"` | the client decodes `providerMode` as `String?` — no enum to fail on |
| `ready.asrFinalDeadlineMs` ∈ {1500, 3000}; `healthz.deadlinesMs.asrFinal` matches | the client does **not** enforce the server deadline (`Timings.slowTranslationMS 4000` drives its UI) |
| `transport.limits.asrFinalDeadlineMsLocal: 3000` | documentation of a deployment-derived value |
| `asr.timeout` message no longer hard-codes "1.5 s" | it would lie once the deadline moved |
| `/v1/healthz` gains `local` and `legacy` objects | the client never reads `healthz` (grepped: no reference in `Sources/`) |
| **No** new event type, **no** new error code | the client throws and silently drops unknown ones |
| `POST /v1/synthesize` → `422 tts.voice_unavailable` in local mode | existing code, already decoded by the client |
| Request bodies > 32 KiB (or chunked) → `422 request.invalid` | existing code; refused before the body is buffered, i.e. before authentication |
| Concurrency 1 with `429`/`4429 limit.concurrency` | existing code; **no queue**: the client streams immediately after `start`, so a delayed `ready` would make its first frames bounce with `ws.turn_required`. A retryable 429 is the honest answer, and the client already handles `limit.concurrency` |

## 13. Rollback (proven commands)

```bash
# 1. stop the local wiring, keep the model cache
systemctl --user stop hid-broker
# 2. restore the pinned unit and env from the backups above (0660 -> 0600 on the env file)
install -m 644 ~/.config/hid-broker/backup-20261126T134720Z/hid-broker.service \
        ~/.config/systemd/user/hid-broker.service
install -m 600 ~/.config/hid-broker/backup-20261126T134720Z/env ~/.config/hid-broker/env
systemctl --user daemon-reload && systemctl --user start hid-broker
# 3. prove the old behaviour is back
curl -s http://127.0.0.1:8090/v1/healthz | jq '.providers'   # -> unconfigured
```

The cache is inert: leaving `~/.local/share/hid-models` costs 292 MiB of disk and nothing else.
`rm -rf` it only as a deliberate decision (it is not required for rollback).

## 14. Reproduce this document

```bash
# 1. unit tests (unit + real-model lanes)
cd broker && .venv/bin/python -m pytest tests/ -q

# 2. live acceptance over the real origin (needs the installed cache and the token file)
broker/.venv/bin/python broker/deploy/local_stack_probe.py \
    --origin https://your-host.tailnet.ts.net \
    --json-out /tmp/local-probe.json

# 3. digests, in one line
sha256sum ~/.local/share/hid-models/whisper/base/model.bin \
          ~/.local/share/hid-models/mt/*/model.bin
```
