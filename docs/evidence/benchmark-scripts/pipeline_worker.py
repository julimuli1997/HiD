"""Full-turn worker: real ASR (faster-whisper int8) -> real MT (Argos pivot) in one process.

This is the shape the broker would run: one service, both engines resident.
Measures boot cost, per-stage and full-turn latency (end-of-audio -> translated text),
and the peak RSS of the combined service.

Usage: pipeline_worker.py --asr-model tiny --threads 2 --out results/pipe_tiny.json
"""
from __future__ import annotations

import argparse
import json
import os
import resource
import time
import wave
from pathlib import Path

import numpy as np

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
FIXTURES = BASE / "fixtures"
MODELS = BASE / "models" / "whisper"


def peak_rss_mib() -> float:
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0


def read_wav_16k(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as w:
        raw = w.readframes(w.getnframes())
    return np.frombuffer(raw, dtype="<i2").astype(np.float32) / 32768.0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--asr-model", required=True)
    ap.add_argument("--threads", type=int, default=2)
    ap.add_argument("--beam", type=int, default=5)
    ap.add_argument("--stanza", default="0")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    rss_at_start = peak_rss_mib()
    t_boot0 = time.perf_counter()

    os.environ.setdefault("XDG_DATA_HOME", str(BASE / "argos-data"))
    os.environ.setdefault("XDG_CACHE_HOME", str(BASE / "argos-cache"))
    os.environ["ARGOS_STANZA_AVAILABLE"] = args.stanza
    os.environ["ARGOS_INTRA_THREADS"] = str(args.threads)

    from argostranslate import translate  # noqa: PLC0415
    from faster_whisper import WhisperModel  # noqa: PLC0415

    model = WhisperModel(args.asr_model, device="cpu", compute_type="int8",
                         cpu_threads=args.threads, download_root=str(MODELS), num_workers=1)
    rss_both_loaded = peak_rss_mib()
    boot_s = time.perf_counter() - t_boot0

    manifest = json.loads((FIXTURES / "manifest.json").read_text())["items"]
    rows = []
    for item in manifest:
        src = item["lang"]
        tgt = "de" if src == "hu" else "hu"
        audio = read_wav_16k(FIXTURES / "audio" / item["wire_file"])

        t0 = time.perf_counter()
        segments, _info = model.transcribe(
            audio, language=src, task="transcribe", beam_size=args.beam,
            without_timestamps=True, condition_on_previous_text=False, vad_filter=False)
        transcript = " ".join(s.text.strip() for s in segments).strip()
        t_asr = time.perf_counter() - t0

        t1 = time.perf_counter()
        translated = translate.translate(transcript, src, tgt) if transcript else ""
        t_mt = time.perf_counter() - t1

        rows.append({
            "id": item["id"], "lang": src, "ref": item["ref"], "audio_s": item["seconds"],
            "transcript": transcript, "translation": translated,
            "asr_ms": round(t_asr * 1000, 1), "mt_ms": round(t_mt * 1000, 1),
            "turn_ms": round((t_asr + t_mt) * 1000, 1),
        })

    payload = {
        "asr_model": args.asr_model, "threads": args.threads, "beam": args.beam,
        "stanza": args.stanza,
        "rss_at_start_mib": round(rss_at_start, 1),
        "rss_both_engines_loaded_mib": round(rss_both_loaded, 1),
        "rss_peak_mib": round(peak_rss_mib(), 1),
        "boot_s": round(boot_s, 2),
        "rows": rows,
    }
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps(payload, indent=2, ensure_ascii=False))
    print(json.dumps({k: v for k, v in payload.items() if k != "rows"}, indent=2))
    for r in rows:
        print(f"{r['id']:>16} {r['audio_s']:4.2f}s asr={r['asr_ms']:7.1f} mt={r['mt_ms']:6.1f} "
              f"turn={r['turn_ms']:7.1f}ms")
        print(f"    {r['transcript']}")
        print(f" -> {r['translation']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
