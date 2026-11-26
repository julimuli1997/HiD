"""ASR worker: one model, one thread/beam configuration, measured in a fresh process.

Feed format: 16 kHz mono PCM16 WAV decoded with the *stdlib* (faster-whisper's own
decode path uses PyAV, and this box has av 19.0.2, which the skill notes breaks
faster-whisper<=1.2.1 audio decoding). We hand the model a float32 numpy array instead.

Usage: asr_worker.py --model base --threads 2 --beam 5 --out results/xxx.json
"""
from __future__ import annotations

import argparse
import json
import resource
import sys
import time
import wave
from pathlib import Path

import numpy as np

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
FIXTURES = BASE / "fixtures"
MODELS = BASE / "models" / "whisper"


def read_wav_16k(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 2, path
        assert w.getframerate() == 16000, (path, w.getframerate())
        raw = w.readframes(w.getnframes())
    return np.frombuffer(raw, dtype="<i2").astype(np.float32) / 32768.0


def peak_rss_mib() -> float:
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--threads", type=int, default=2)
    ap.add_argument("--beam", type=int, default=5)
    ap.add_argument("--out", required=True)
    ap.add_argument("--langs", default="hu,de")
    args = ap.parse_args()

    from faster_whisper import WhisperModel  # noqa: PLC0415

    peak_before_load = peak_rss_mib()
    t0 = time.perf_counter()
    model = WhisperModel(args.model, device="cpu", compute_type="int8",
                         cpu_threads=args.threads, download_root=str(MODELS),
                         num_workers=1)
    load_s = time.perf_counter() - t0
    peak_after_load = peak_rss_mib()

    manifest = json.loads((FIXTURES / "manifest.json").read_text())["items"]
    wanted = set(args.langs.split(","))
    items = [m for m in manifest if m["lang"] in wanted]

    results = []
    warmup_done = False
    for item in items:
        audio = read_wav_16k(FIXTURES / "audio" / item["wire_file"])
        t_start = time.perf_counter()
        segments, info = model.transcribe(
            audio, language=item["lang"], task="transcribe", beam_size=args.beam,
            without_timestamps=True, condition_on_previous_text=False,
            vad_filter=False,
        )
        text = " ".join(s.text.strip() for s in segments).strip()
        elapsed = time.perf_counter() - t_start
        results.append({
            "id": item["id"], "lang": item["lang"], "ref": item["ref"], "hyp": text,
            "tags": item["tags"], "audio_s": item["seconds"],
            "decode_ms": round(elapsed * 1000, 1),
            "rtf": round(elapsed / item["seconds"], 3),
            "first_call": not warmup_done,
        })
        warmup_done = True

    payload = {
        "model": args.model, "threads": args.threads, "beam_size": args.beam,
        "compute_type": "int8", "device": "cpu",
        "python": sys.version.split()[0],
        "load_s": round(load_s, 2),
        "rss_before_load_mib": round(peak_before_load, 1),
        "rss_after_load_mib": round(peak_after_load, 1),
        "rss_peak_after_runs_mib": round(peak_rss_mib(), 1),
        "results": results,
    }
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(payload, indent=2))
    print(json.dumps({k: v for k, v in payload.items() if k != "results"}, indent=2))
    for r in results:
        print(f"  {r['id']:>16} {r['audio_s']:5.2f}s  {r['decode_ms']:8.1f}ms "
              f"rtf={r['rtf']:5.2f}  {r['hyp'][:70]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
