"""Direct one-hop opus-mt MT worker (CTranslate2 int8, no torch, no pivot).

Usage: direct_mt_worker.py --direction hu-de --threads 2 --beam 4 --out results/direct_hu_de.json
"""
from __future__ import annotations

import argparse
import json
import resource
import sys
import time
from pathlib import Path

import ctranslate2
import sentencepiece as spm

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
MODELS = BASE / "models" / "direct"
DIRS = {"hu-de": "hu-de-fixed", "de-hu": "de-hu-fixed"}
# Marian in CTranslate2 needs the source sentence terminated with </s>
# (the converted config has add_source_eos=false). Without it the decoder loops.
SOURCE_EOS = "</s>"


def peak_rss_mib() -> float:
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--direction", required=True, choices=sorted(DIRS))
    ap.add_argument("--threads", type=int, default=2)
    ap.add_argument("--beam", type=int, default=4)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    model_dir = MODELS / DIRS[args.direction]
    rss0 = peak_rss_mib()
    t0 = time.perf_counter()
    translator = ctranslate2.Translator(str(model_dir), device="cpu", compute_type="int8",
                                        inter_threads=1, intra_threads=args.threads)
    source_sp = spm.SentencePieceProcessor(model_file=str(model_dir / "source.spm"))
    target_sp = spm.SentencePieceProcessor(model_file=str(model_dir / "target.spm"))
    load_s = time.perf_counter() - t0
    rss_loaded = peak_rss_mib()

    src, _tgt = args.direction.split("-")
    spec = json.loads((BASE / "fixtures" / "speech.json").read_text())

    rows = []
    for item in spec[src]:
        tokens = source_sp.encode(item["ref"], out_type=str) + [SOURCE_EOS]
        t1 = time.perf_counter()
        out = translator.translate_batch([tokens], beam_size=args.beam,
                                         max_decoding_length=256)
        elapsed = time.perf_counter() - t1
        text = target_sp.decode(out[0].hypotheses[0])
        rows.append({"id": item["id"], "tags": item["tags"], "source": item["ref"],
                     "output": text, "ms": round(elapsed * 1000, 1)})

    payload = {"direction": args.direction, "threads": args.threads, "beam_size": args.beam,
               "compute_type": "int8", "load_s": round(load_s, 2),
               "rss_before_load_mib": round(rss0, 1),
               "rss_after_load_mib": round(rss_loaded, 1),
               "rss_peak_mib": round(peak_rss_mib(), 1),
               "python": sys.version.split()[0], "rows": rows}
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps(payload, indent=2, ensure_ascii=False))
    print(json.dumps({k: v for k, v in payload.items() if k != "rows"}, indent=2))
    for r in rows:
        print(f"  {r['id']:>16} {r['ms']:7.1f}ms  {r['source']}")
        print(f"  {'':>16} {'':7}  -> {r['output']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
