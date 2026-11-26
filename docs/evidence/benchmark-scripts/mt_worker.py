"""MT worker: Argos Translate hu<->de, measured in a fresh process.

Isolated data dir (XDG_DATA_HOME) so nothing lands in the owner's ~/.local/share.
Measures: import/load cost, first-call cost (lazy model load), steady-state latency,
peak RSS, and the real output for every fixture.

Usage: mt_worker.py --direction hu-de --stanza 1 --threads 2 --out results/mt_hu_de_s1.json
"""
from __future__ import annotations

import argparse
import json
import os
import resource
import sys
import time
from pathlib import Path

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
PKG_DIR = BASE / "models" / "argos"


def peak_rss_mib() -> float:
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--direction", required=True, choices=["hu-de", "de-hu", "hu-en", "en-de", "en-hu", "de-en"])
    ap.add_argument("--stanza", default="1")
    ap.add_argument("--threads", default="2")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    os.environ.setdefault("XDG_DATA_HOME", str(BASE / "argos-data"))
    os.environ.setdefault("XDG_CACHE_HOME", str(BASE / "argos-cache"))
    os.environ["ARGOS_STANZA_AVAILABLE"] = args.stanza
    os.environ["ARGOS_INTRA_THREADS"] = args.threads
    os.environ["ARGOS_INTER_THREADS"] = "1"

    t_import0 = time.perf_counter()
    from argostranslate import package, translate  # noqa: PLC0415
    import_s = time.perf_counter() - t_import0
    rss_after_import = peak_rss_mib()

    # Install the four packages once (idempotent: install_from_path skips installed codes).
    t_inst0 = time.perf_counter()
    installed_before = {(p.from_code, p.to_code) for p in package.get_installed_packages()}
    for path in sorted(PKG_DIR.glob("*.argosmodel")):
        code = path.name.split("-")[1]
        from_code, to_code = code.split("_")
        if (from_code, to_code) in installed_before:
            continue
        package.install_from_path(path)
    install_s = time.perf_counter() - t_inst0
    installed = sorted((p.from_code, p.to_code, p.package_version) for p in package.get_installed_packages())

    src, tgt = args.direction.split("-")
    spec = json.loads((BASE / "fixtures" / "speech.json").read_text())
    items = spec[src]

    results = []
    first_call = True
    for item in items:
        t0 = time.perf_counter()
        out = translate.translate(item["ref"], src, tgt)
        elapsed = time.perf_counter() - t0
        results.append({
            "id": item["id"], "tags": item["tags"], "source": item["ref"],
            "output": out, "ms": round(elapsed * 1000, 1),
            "first_call": first_call,
        })
        first_call = False

    payload = {
        "direction": args.direction, "stanza": args.stanza, "intra_threads": args.threads,
        "python": sys.version.split()[0],
        "import_s": round(import_s, 2),
        "install_s": round(install_s, 2),
        "installed": installed,
        "rss_after_import_mib": round(rss_after_import, 1),
        "rss_peak_mib": round(peak_rss_mib(), 1),
        "results": results,
    }
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps(payload, indent=2, ensure_ascii=False))
    print(json.dumps({k: v for k, v in payload.items() if k != "results"}, indent=2))
    for r in results:
        print(f"  {r['id']:>16} {r['ms']:8.1f}ms  {r['source']}")
        print(f"  {'':>16} {'':8}  -> {r['output']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
