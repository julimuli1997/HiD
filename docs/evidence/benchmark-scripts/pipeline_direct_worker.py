"""Recommended candidate stack: faster-whisper int8 + direct opus-mt int8 (ct2), one process.

Measures boot, peak RSS and end-of-audio -> translated-text latency for the whole turn.
Usage: pipeline_direct_worker.py --asr-model base --prompt 1 --out results/pipe_direct_base.json
"""
from __future__ import annotations

import argparse
import json
import resource
import time
import wave
from pathlib import Path

import ctranslate2
import numpy as np
import sentencepiece as spm
from faster_whisper import WhisperModel

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
FIXTURES = BASE / "fixtures"
WHISPER = BASE / "models" / "whisper"
DIRECT = BASE / "models" / "direct"

PROMPTS = {
    "hu": "Magyar nyelvű beszélgetés. Kovács úr, főpályaudvar, vonat, jegy, forint.",
    "de": "Deutschsprachiges Gespräch. Herr Kovács, Hauptbahnhof, Zug, Fahrkarte, Forint.",
}
MODEL_DIR = {"hu-de": DIRECT / "hu-de-fixed", "de-hu": DIRECT / "de-hu-fixed"}


def peak_rss_mib() -> float:
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0


def read_wav_16k(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as w:
        return np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float32) / 32768.0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--asr-model", required=True)
    ap.add_argument("--threads", type=int, default=2)
    ap.add_argument("--beam", type=int, default=5)
    ap.add_argument("--mt-beam", type=int, default=4)
    ap.add_argument("--prompt", type=int, default=1)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    t_boot = time.perf_counter()
    asr = WhisperModel(args.asr_model, device="cpu", compute_type="int8",
                       cpu_threads=args.threads, download_root=str(WHISPER), num_workers=1)
    mt: dict[str, tuple[ctranslate2.Translator, spm.SentencePieceProcessor, spm.SentencePieceProcessor]] = {}
    for direction, path in MODEL_DIR.items():
        mt[direction] = (
            ctranslate2.Translator(str(path), device="cpu", compute_type="int8",
                                   inter_threads=1, intra_threads=args.threads),
            spm.SentencePieceProcessor(model_file=str(path / "source.spm")),
            spm.SentencePieceProcessor(model_file=str(path / "target.spm")),
        )
    boot_s = time.perf_counter() - t_boot
    rss_boot = peak_rss_mib()

    manifest = json.loads((FIXTURES / "manifest.json").read_text())["items"]
    rows = []
    for item in manifest:
        src = item["lang"]
        tgt = "de" if src == "hu" else "hu"
        audio = read_wav_16k(FIXTURES / "audio" / item["wire_file"])

        t0 = time.perf_counter()
        segments, _ = asr.transcribe(audio, language=src, task="transcribe",
                                     beam_size=args.beam, without_timestamps=True,
                                     condition_on_previous_text=False, vad_filter=False,
                                     initial_prompt=PROMPTS[src] if args.prompt else None)
        transcript = " ".join(s.text.strip() for s in segments).strip()
        t_asr = time.perf_counter() - t0

        t1 = time.perf_counter()
        translator, sp_src, sp_tgt = mt[f"{src}-{tgt}"]
        if transcript:
            tokens = sp_src.encode(transcript, out_type=str) + ["</s>"]
            out = translator.translate_batch([tokens], beam_size=args.mt_beam,
                                             max_decoding_length=256)
            translated = sp_tgt.decode(out[0].hypotheses[0])
        else:
            translated = ""
        t_mt = time.perf_counter() - t1

        rows.append({"id": item["id"], "lang": src, "ref": item["ref"], "audio_s": item["seconds"],
                     "transcript": transcript, "translation": translated,
                     "asr_ms": round(t_asr * 1000, 1), "mt_ms": round(t_mt * 1000, 1),
                     "turn_ms": round((t_asr + t_mt) * 1000, 1)})

    payload = {"stack": "faster-whisper int8 + opus-mt direct ct2 int8", "asr_model": args.asr_model,
               "threads": args.threads, "beam": args.beam, "mt_beam": args.mt_beam,
               "prompt": bool(args.prompt), "boot_s": round(boot_s, 2),
               "rss_after_boot_mib": round(rss_boot, 1), "rss_peak_mib": round(peak_rss_mib(), 1),
               "rows": rows}
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps(payload, indent=2, ensure_ascii=False))
    print(json.dumps({k: v for k, v in payload.items() if k != "rows"}, indent=2))
    for r in rows:
        print(f"{r['id']:>16} {r['audio_s']:4.2f}s asr={r['asr_ms']:7.1f} mt={r['mt_ms']:6.1f} "
              f"turn={r['turn_ms']:7.1f}ms")
        print(f"    {r['transcript']}\n -> {r['translation']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
