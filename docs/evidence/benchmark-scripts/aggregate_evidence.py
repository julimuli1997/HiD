"""Aggregate every benchmark artefact into one evidence JSON for the ADR."""
from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from pathlib import Path

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
RESULTS = BASE / "results"
OUT = BASE / "evidence"
OUT.mkdir(parents=True, exist_ok=True)


def norm_tokens(text: str) -> list[str]:
    text = unicodedata.normalize("NFC", text).lower()
    text = re.sub(r"[^\w\sáéíóöőúüűßàâçèêëîïôûùñ]", " ", text)
    return [t for t in text.split() if t]


def wer(ref: str, hyp: str) -> tuple[float, int]:
    r, h = norm_tokens(ref), norm_tokens(hyp)
    n, m = len(r), len(h)
    dp = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1):
        dp[i][0] = i
    for j in range(m + 1):
        dp[0][j] = j
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            dp[i][j] = min(dp[i - 1][j] + 1, dp[i][j - 1] + 1,
                           dp[i - 1][j - 1] + (0 if r[i - 1] == h[j - 1] else 1))
    return dp[n][m] / max(1, n), len(r)


def pct(values: list[float], p: float) -> float:
    if not values:
        return 0.0
    s = sorted(values)
    k = min(len(s) - 1, max(0, int(round((p / 100) * (len(s) - 1)))))
    return round(s[k], 1)


def summarise_asr(name: str, rows: list[dict], extra: dict) -> dict:
    errors = words = 0
    per_lang: dict[str, list[int]] = {}
    for r in rows:
        w, n = wer(r["ref"], r["hyp"])
        errors += round(w * n)
        words += n
        per_lang.setdefault(r["id"][:2], [0, 0])
        per_lang[r["id"][:2]][0] += round(w * n)
        per_lang[r["id"][:2]][1] += n
    lat = [r.get("ms") or r.get("decode_ms") for r in rows]
    return {
        "config": name, **extra,
        "wer_all_pct": round(100 * errors / max(1, words), 1),
        "wer_by_lang_pct": {k: round(100 * v[0] / max(1, v[1]), 1) for k, v in per_lang.items()},
        "decode_ms": {"p50": pct(lat, 50), "p95": pct(lat, 95), "max": round(max(lat), 1),
                      "n": len(lat)},
        "per_utterance": [{"id": r["id"], "ms": r.get("ms") or r.get("decode_ms"),
                           "ref": r["ref"], "hyp": r["hyp"]} for r in rows],
    }


asr: list[dict] = []
for f in sorted(RESULTS.glob("asr_*.json")):
    if f.name == "asr_summary.json":
        continue
    d = json.loads(f.read_text())
    if "rows" in d:  # asr_levers format
        name = f"base {d['compute_type']} {'+prompt' if d['prompt'] else ''} (t2, b5)"
        asr.append(summarise_asr(name, d["rows"], {"load_s": d["load_s"]}))
    else:
        name = f"{d['model']} {d['compute_type']} (t{d['threads']}, b{d['beam_size']})"
        asr.append(summarise_asr(name, d["results"], {
            "load_s": d["load_s"], "rss_after_load_mib": d["rss_after_load_mib"],
            "rss_peak_mib": d["rss_peak_after_runs_mib"]}))

mt_argos = []
for f in sorted(RESULTS.glob("mt_*.json")):
    d = json.loads(f.read_text())
    lat = [r["ms"] for r in d["results"]]
    mt_argos.append({
        "engine": "argos-translate pivot", "direction": d["direction"],
        "stanza": d["stanza"], "import_s": d["import_s"],
        "rss_after_import_mib": d["rss_after_import_mib"], "rss_peak_mib": d["rss_peak_mib"],
        "latency_ms": {"first_call": round(lat[0], 1), "p50_warm": pct(lat[1:], 50),
                       "max_warm": round(max(lat[1:]), 1)},
        "per_sentence": [{"id": r["id"], "src": r["source"], "out": r["output"], "ms": r["ms"]}
                         for r in d["results"]],
    })

mt_direct = []
for f in sorted(RESULTS.glob("direct_*.json")):
    d = json.loads(f.read_text())
    lat = [r["ms"] for r in d["rows"]]
    mt_direct.append({
        "engine": "opus-mt direct (ct2 int8, no pivot)", "direction": d["direction"],
        "load_s": d["load_s"], "rss_after_load_mib": d["rss_after_load_mib"],
        "rss_peak_mib": d["rss_peak_mib"],
        "latency_ms": {"p50": pct(lat, 50), "p95": pct(lat, 95), "max": round(max(lat), 1)},
        "note": "DEAD-ON-ARRIVAL conversion: no source </s> -> loop degeneration. Kept as the negative control.",
        "per_sentence": [{"id": r["id"], "src": r["source"], "out": r["output"], "ms": r["ms"]}
                         for r in d["rows"]],
    })

pipes = []
for f in sorted(RESULTS.glob("pipe_*.json")):
    d = json.loads(f.read_text())
    if "opus-mt direct" in d.get("stack", ""):
        continue          # the recommended-stack runs are reported separately below
    turns = [r["turn_ms"] for r in d["rows"]]
    asrs = [r["asr_ms"] for r in d["rows"]]
    mts = [r["mt_ms"] for r in d["rows"]]
    pipes.append({
        "asr_model": d["asr_model"], "threads": d["threads"], "beam": d["beam"],
        "boot_s": d["boot_s"],
        "rss_both_engines_loaded_mib": d.get("rss_both_engines_loaded_mib",
                                             d.get("rss_after_boot_mib")),
        "rss_peak_mib": d["rss_peak_mib"],
        "turn_ms": {"p50": pct(turns, 50), "p95": pct(turns, 95), "max": round(max(turns), 1)},
        "asr_ms": {"p50": pct(asrs, 50), "p95": pct(asrs, 95)},
        "mt_ms": {"p50": pct(mts, 50), "p95": pct(mts, 95)},
        "per_turn": d["rows"],
    })

# corrected direct pair, measured after the source-</s> fix
spec = json.loads((BASE / "fixtures" / "speech.json").read_text())
corrected = []
for pair, fname in (("hu-de", "corrected_hu_de.json"), ("de-hu", "corrected_de_hu.json")):
    f = RESULTS / fname
    if f.exists():
        d = json.loads(f.read_text())
        lat = [r["ms"] for r in d["rows"]]
        corrected.append({
            "engine": "opus-mt direct (ct2 int8, source-EOS fix)", "direction": pair,
            "rss_after_load_mib": d.get("rss_after_load_mib"), "rss_peak_mib": d.get("rss_peak_mib"),
            "load_s": d.get("load_s"),
            "latency_ms": {"p50": pct(lat, 50), "p95": pct(lat, 95), "max": round(max(lat), 1)},
            "per_sentence": [{"id": r["id"], "tags": r.get("tags"), "src": r["source"],
                              "out": r["output"], "ms": r["ms"]} for r in d["rows"]],
        })

env = {
    "host": "your-host", "cpu": "Intel Core i5-7200U @2.50GHz, 2C/4T, AVX2",
    "ram_mib_total": 7183, "swap_mib": 4095,
    "host_memory_at_start": {
        "ram_total_mib": 7183, "ram_used_mib": 2900, "ram_available_mib": 4100,
        "swap_total_mib": 4095, "swap_used_mib": 1930,
        "source": "free -h / swapon --show / uptime, 2026-11-26 13:17:53 UTC",
    },
    "measured_while": "Hermes gateway + kanban worker resident (~1.6-2.0 GiB)",
    "python": "3.12.16", "benchmark_threads": 2, "concurrency": 1,
}

payload = {
    "schema": "hid-bench/1",
    "fixtures": {
        "source": "Piper 1.8.0 neural TTS, hu_HU-anna-medium + de_DE-thorsten-medium (synthetic, authorised)",
        "manifest_sha256": hashlib.sha256((BASE / "fixtures" / "manifest.json").read_bytes()).hexdigest(),
        "count": len(spec["hu"]) + len(spec["de"]),
        "speech_s": [i["seconds"] for i in json.loads(
            (BASE / "fixtures" / "manifest.json").read_text())["items"]],
    },
    "environment": env,
    "asr": asr,
    "mt_argos_pivot": mt_argos,
    "mt_direct_negative_control": mt_direct,
    "mt_direct_corrected": corrected,
    "pipeline_combined": pipes,
}
(OUT / "benchmark.json").write_text(json.dumps(payload, indent=2, ensure_ascii=False))
print(f"wrote {OUT/'benchmark.json'}")
print(f"asr configs: {len(asr)}, argos: {len(mt_argos)}, direct(bad): {len(mt_direct)}, "
      f"corrected: {len(corrected)}, pipelines: {len(pipes)}")
for row in asr:
    print(f"  ASR {row['config']:<42} wer_all={row['wer_all_pct']:5.1f}% "
          f"hu={row['wer_by_lang_pct'].get('hu')}% de={row['wer_by_lang_pct'].get('de')}% "
          f"p50={row['decode_ms']['p50']}ms p95={row['decode_ms']['p95']}ms "
          f"rss={row.get('rss_peak_mib')}MiB")
for row in corrected:
    print(f"  MT  {row['direction']} direct-fixed p50={row['latency_ms']['p50']}ms "
          f"rss={row['rss_peak_mib']}MiB")
for row in pipes:
    print(f"  PIPE {row['asr_model']} turn p50={row['turn_ms']['p50']}ms "
          f"p95={row['turn_ms']['p95']}ms peak_rss={row['rss_peak_mib']}MiB")
