# Runbook — local ASR + MT stack for the Híd broker

**Scope:** how to install, verify, operate and roll back the local engines decided in
[ADR-003](adr/0003-free-self-hosted-local-pipeline.md). **Host:** `your-host`.
**Companion:** [`RUNBOOK-DEPLOYMENT.md`](RUNBOOK-DEPLOYMENT.md) still owns the broker itself
(unit, token, tailnet, health, rollback); this file owns the model cache and the engines.

> **Deployed on `your-host` (2026-11-26).** The broker runs the local engines in-process and
> reports `asr: local:faster-whisper/base-int8`, `mt: local:opus-mt/hu-de+de-hu-int8`,
> `tts: none`, `deadlinesMs.asrFinal: 3000`. Numbers, digests, the live probe output and the
> honest limitations are in [`LOCAL-STACK-EVIDENCE.md`](LOCAL-STACK-EVIDENCE.md). This file is
> the procedure; that one is the record of what it produced.

---

## 1. What the host must be able to do

| Requirement | Check | Expected on `your-host` |
|---|---|---|
| AVX2 + FMA (CTranslate2 `int8`) | `lscpu \| grep -o 'avx2\|fma' \| sort -u` | `avx2`, `fma` |
| int8 compute available | `python -c "import ctranslate2 as c; print(c.get_supported_compute_types('cpu'))"` | includes `int8` |
| No GPU needed | `ctranslate2.get_cuda_device_count()` | `0` — expected, not a fault |
| Free RAM for the engines | `free -m` | ≥ 1 200 MiB available (measured peak 533 MiB) |
| Disk for the recommended set | `df -h` on the cache mount | ≥ 400 MiB (measured 289 MiB) |

**Memory budget is a gate, not a suggestion.** This host already had 1 930 MiB of swap in use at
benchmark time. The unit must carry `MemoryMax=1G` and `CPUQuota` (see §6) so a runaway decode is
killed instead of taking Hermes down with it.

## 2. Cache layout and bounds

```
/var/lib/hid-models/            # or ~/.local/share/hid-models — owner's choice, must be 0700
  whisper/base/model.bin                     138.5 MiB
  whisper/base/{config.json,tokenizer.json,vocabulary.txt}
  whisper/tiny/model.bin                      72.0 MiB   (fallback tier, optional)
  mt/hu-de/{model.bin,config.json,shared_vocabulary.json,source.spm,target.spm}
  mt/de-hu/{model.bin,config.json,shared_vocabulary.json,source.spm,target.spm}
```

- **Total for the recommended set: 289 MiB** (base + both MT directions). With the `tiny` fallback
  as well: 361 MiB.
- Do **not** install Whisper `small` (461 MiB, 5.2–13.5 s per turn — measured and rejected).
- Do **not** install the Argos set unless the owner chooses the fallback: 420 MiB of packages plus
  a 5.8 GiB venv, 3.0 GiB of which is `nvidia/*` CUDA wheels on a GPU-less host.
- Reset is one command: `rm -rf /var/lib/hid-models` (then re-run §3).

## 3. Install (no root, no GPU, bounded)

### 3.1 Interpreter and wheels

```bash
# The engines live in the broker's own venv: the adapters run in-process, and a second
# service would be a second thing to expose and authenticate.
uv pip install --python broker/.venv/bin/python \
    -r broker/services/speech-broker/requirements-local.txt
```

The pins are exactly the measured ones (`faster-whisper 1.2.1`, `ctranslate2 4.9.1`,
`sentencepiece 0.2.3`, `numpy 2.5.5`, `tokenizers 0.23.3`, `huggingface_hub 2.4.0`,
`onnxruntime 1.32.0`, `av 19.0.2`, `tqdm 4.68.0`). Install into a scratch venv first if you
want to rehearse; the live venv only gains packages here, it does not replace any.

`av` is installed as a faster-whisper dependency and **must not be on the decode path**: with
`av>=19`, faster-whisper ≤1.2.1 passes `metadata_errors` to `av.open()` and file decoding raises
`TypeError`. Decode the WAV with the stdlib (`wave`) and hand the model a `float32` numpy array —
that is what the benchmark did, and it removes the failure mode entirely.

### 3.2 Whisper weights

```bash
python - <<'PY'
from faster_whisper import WhisperModel
for size in ("base",):                      # "tiny" only if you want the fallback tier
    WhisperModel(size, device="cpu", compute_type="int8", download_root="/var/lib/hid-models/whisper")
PY
```

Verify the digest of `model.bin` against ADR-003 §6 (`base`:
`d01c3014881c9c6f3133c182f3d2887eb6ca1c789a7538c5c007196857a0a6a9`, 145 217 532 B). A mismatch is
a stop-and-report, not a warning.

### 3.3 MT — the direct pair, converted, **with the source-EOS fix**

```bash
# de->hu: a ready-made CT2 conversion exists (gaudi/opus-mt-de-hu-ctranslate2, apache-2.0)
huggingface-cli download gaudi/opus-mt-de-hu-ctranslate2 \
    --local-dir /tmp/de-hu-ct2 --include 'model.bin' 'shared_vocabulary.json' 'source.spm' 'target.spm'

# hu->de: convert the apache-2.0 Helsinki model ourselves
python - <<'PY'
import ctranslate2
from huggingface_hub import snapshot_download
src = snapshot_download("Helsinki-NLP/opus-mt-hu-de", allow_patterns=[
    "pytorch_model.bin", "source.spm", "target.spm", "config.json", "vocab.json"])
ctranslate2.converters.TransformersConverter(src).convert(
    "/tmp/hu-de-ct2", quantization="int8", force=True)
PY
```

Then, for **each** direction, complete the model directory and **re-point the decoder start token**:

```python
# 1) copy source.spm / target.spm into the ct2 directory (the converter does not)
# 2) ensure the ct2 vocabulary exposes <pad> (Helsinki Marian has vocab_size 58671, the
#    converter writes 58670 entries, and HF's decoder_start_token_id is the <pad> id 58670)
# 3) config.json: "decoder_start_token": "<pad>"
```

### 3.4 The two defects that will otherwise ship silently

Both were hit and fixed during the benchmark; both must be regression-tested.

| Defect | Symptom | Fix |
|---|---|---|
| **Missing source `</s>`** | loop-degenerate output at every compute type: *"danke, danke, danke…"*, *"Kovák Kovákók Kovákázz…"*, ~450 ms/sentence | tokenise as `sp.encode(text, out_type=str) + ["</s>"]` — CT2's converted config has `add_source_eos=false` and will not add it. Falls to ~100 ms/sentence as a side effect |
| `decoder_start_token` = `</s>` | same degeneration, and it looks like a quantisation problem (it is not; fp32 fails identically) | `"decoder_start_token": "<pad>"` with `<pad>` present in `shared_vocabulary.json` |

**Test to keep** (fails loudly if either regresses):

```python
assert translate("Nem kérek kávét, köszönöm.", "hu", "de") == "Ich will keinen Kaffee, danke."
out = translate("Herr Kovács wird morgen in Budapest sein.", "de", "hu")
assert len(out.split()) < 12, out          # no loop degeneration
```

## 4. Verify before wiring it in — and after

The acceptance probe is checked in and runs the real thing through the real origin:

```bash
broker/.venv/bin/python broker/deploy/local_stack_probe.py \
    --origin https://your-host.tailnet.ts.net \
    --json-out /tmp/local-probe.json          # exit 0 == every row passed
```

It asserts: `/v1/healthz` names the local engines and reports both ready, the advertised
deadline is the enforced one, a missing credential and a wrong one answer *different* codes, a
wrong token is refused **before** the socket is accepted, each direction emits
`ready → asr.final → mt.final` **with no `asr.partial`**, the translation is in the target
language, the engine name is local, and `/v1/synthesize` is closed with
`422 tts.voice_unavailable`.

Offline-by-hand checks, in a **fresh process**, against the cache — not through the broker:

```bash
# ASR alone: ~1.5 s p50 for a 2-4 s utterance at cpu_threads=2, int8
python asr_smoke.py --model ~/.local/share/hid-models/whisper/base --audio fixture_hu.16k.wav
#    hu: "Jó napot kívánok, hogyan jutok el a főpályaudvar." (prompt on)

# MT alone: ~100 ms per sentence, both directions
python mt_smoke.py --models ~/.local/share/hid-models/mt --text "Nem kérek kávét, köszönöm."
#    hu->de: "Ich will keinen Kaffee, danke."

# No egress: the service holds loopback only
ss -tnp | grep "pid=$(systemctl --user show hid-broker -p MainPID --value)"
```

Pass criteria are the ADR-003 §4/§5 numbers within ±30 % **on an idle host**; if the box is busy,
repeat rather than re-tune.

## 5. What the broker must report

`GET /v1/healthz` must stop saying `unconfigured` for a local, ready stack, and must name the
engines honestly — e.g. `providers: {asr: "local:faster-whisper/base", mt: "local:opus-mt-hu-de",
tts: "none"}` — while `mode` stays `personal`. Rules:

- A **missing model file** is not a degraded state: the stack must fail closed with the existing
  registry codes (`asr.provider_unavailable` / `mt.provider_unavailable`), never answer from a
  fallback engine, and say so in `healthz`.
- `deadlinesMs` must report the values actually enforced (see
  [`SPEECH-V1-LOCAL-DELTA.md`](SPEECH-V1-LOCAL-DELTA.md) §3).
- No key, no token and no content may appear in the health body (today's tests already assert this).

## 6. Service plan (systemd user unit) — as deployed

The unit is checked in at [`broker/deploy/hid-broker.service`](../broker/deploy/hid-broker.service)
and installed at `~/.config/systemd/user/hid-broker.service`; the only thing this work changed in
it is the provider/latency configuration, the limits and two unset agent sockets:

```ini
[Service]
Environment=HID_ASR_MODEL=%h/.local/share/hid-models/whisper/base
Environment=HID_MT_DIR=%h/.local/share/hid-models/mt
Environment=HID_ASR_THREADS=2
Environment=HID_MT_THREADS=2
Environment=OMP_NUM_THREADS=2
Environment=HF_HUB_OFFLINE=1
Environment=TRANSFORMERS_OFFLINE=1
Restart=always
MemoryMax=1G
CPUQuota=200%
TasksMax=64
UnsetEnvironment=SSH_AUTH_SOCK GPG_AGENT_INFO
# unchanged hardening: NoNewPrivileges, PrivateTmp, ProtectSystem=strict, ProtectHome=read-only,
# ProtectKernelTunables, ProtectControlGroups, RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
```

- `ProtectHome=read-only` + a cache under `~` is fine because the cache is only **read**;
  `PYTHONDONTWRITEBYTECODE=1` is already set, so the venv does not try to write bytecode.
- **`CPUQuota=200%`**, not 150 %: `cpu_threads=2` wants two CPUs, and 150 % stretched the measured
  p95 decode (2.25 s) to ≈3.0 s — onto the end-of-turn deadline. 200 % of a 4-vCPU host keeps the
  measured latency and leaves half the machine. 4 threads is still *slower* than 2 here, so the
  thread count and the quota still agree.
- `Restart=always` (was `on-failure`): the broker holds no state and is the owner's only path to a
  translation, so a graceful SIGTERM must bring it straight back. `systemctl --user stop` still
  stops it. An operator restart is `kill -TERM $(systemctl --user show hid-broker -p MainPID --value)`.
- Boot persistence needs `loginctl enable-linger $USER` (verified `yes` on this host, re-checked
  after the deploy — do not assume).
- Model files are read-only at runtime: `chown -R user:user ~/.local/share/hid-models &&
  chmod -R u+rwX,go-rwx`, root dir `0700`.

## 7. Rollback

```bash
# 1) stop the local wiring without touching the model cache
systemctl --user stop hid-broker
# 2) restore the pinned unit + env from the backups taken before the change (0600, digest-checked;
#    the backup directory names its own timestamp, e.g. backup-20261126T134720Z)
install -m 644 ~/.config/hid-broker/backup-<ts>/hid-broker.service \
        ~/.config/systemd/user/hid-broker.service
install -m 600 ~/.config/hid-broker/backup-<ts>/env ~/.config/hid-broker/env
systemctl --user daemon-reload && systemctl --user start hid-broker
# 3) prove the old behaviour is back
curl -s http://127.0.0.1:8090/v1/healthz | jq '.providers'      # -> unconfigured
```

The model cache is inert: leaving it in place costs 292 MiB of disk and nothing else. Removing it
(`rm -rf ~/.local/share/hid-models`) is a separate, deliberate decision.

## 8. Troubleshooting

| Symptom | Likely cause | Do this |
|---|---|---|
| `healthz` says `local.asr.detail: missing_model_files` | the cache path in the unit does not match the disk, or a file was deleted | §2/§3 — the path must contain `model.bin`, `config.json`, `tokenizer.json`, `vocabulary.txt`; the engine stays closed until it does |
| `healthz` says `local.mt.detail: bad_conversion` | `decoder_start_token` is not `<pad>` in `mt/*/config.json` | re-run §3.3/§3.4; this is the loop-degeneration defect, caught at load instead of at the user |
| A turn fails with `asr.provider_unavailable` | the model directory vanished or failed to load | check `healthz.local.asr`; the broker never falls back to another engine |
| Translations loop ("danke, danke, danke") | source `</s>` missing **or** `decoder_start_token` wrong | §3.4 — check the tokeniser call first, it is the common one |
| `TypeError: open() got an unexpected keyword argument 'metadata_errors'` | faster-whisper used PyAV to decode | pass a numpy array decoded from raw PCM; do not downgrade `av` blindly (the adapter already does this) |
| Latency doubles when the box is busy | `cpu_threads=4` on a 2-core CPU, or a second concurrent turn | keep threads at 2 and `CPUQuota=200%`; concurrency is 1 by config and a second `start` gets `limit.concurrency` |
| OOM-killed / thrashing | two concurrent decodes, or a torch-based engine co-installed | `MemoryMax=1G` should kill the decode first; do not co-install torch engines |
| `healthz` says `unconfigured` with the cache present | `HID_ASR_MODEL`/`HID_MT_DIR` missing from the unit (or set in only one place) | the app refuses to boot half-local, so this means *neither* is set: check `systemctl --user show hid-broker -p Environment` |
| ASR transcript is empty for real speech | `vad_filter=True` on already-VAD'd client audio | keep `vad_filter=False` (pinned in the adapter) |
| `pcm.bad_frame` on a probe | the sender cut a frame shorter than 640 bytes | trim to whole frames (§4); a real client never sends a short frame |
| First turn is slow (5–11 s) then fine | an Argos/stanza path, not the direct pair | the direct pair loads in 0.56 + 0.34 s at boot and has no such tail |

## 9. Change control

Any change to a model file, its digest, `cpu_threads`, the deadlines or the health vocabulary is a
documented change: update ADR-003 §6, re-run §4, and re-record the numbers. The benchmark is cheap
(~10 minutes); an unrecorded model swap is not.
