"""Score transcript quality: WER/CER per utterance, per language, per config.

WER is computed on a normalised token stream (lowercase, punctuation stripped,
Hungarian/German diacritics preserved — losing "á" is an ASR error worth counting).
Numbers stay as words because the fixtures speak them as words; Whisper writing
"15" instead of "tizenöt" is counted as a substitution, which is the honest reading
for a translator that must produce "fünfzehn" from it.
"""
from __future__ import annotations

import json
import re
import unicodedata
from pathlib import Path

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
RESULTS = BASE / "results"


def norm_tokens(text: str) -> list[str]:
    text = unicodedata.normalize("NFC", text).lower()
    text = re.sub(r"[^\w\sáéíóöőúüűßàâçèêëîïôûùñ]", " ", text)
    return [t for t in text.split() if t]


def edit_ops(ref: list[str], hyp: list[str]) -> tuple[int, int, int]:
    """Return (substitutions, deletions, insertions) via edit distance backtrace."""
    n, m = len(ref), len(hyp)
    dp = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1):
        dp[i][0] = i
    for j in range(m + 1):
        dp[0][j] = j
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            cost = 0 if ref[i - 1] == hyp[j - 1] else 1
            dp[i][j] = min(dp[i - 1][j] + 1, dp[i][j - 1] + 1, dp[i - 1][j - 1] + cost)
    i, j = n, m
    sub = dele = ins = 0
    while i > 0 or j > 0:
        if i > 0 and j > 0 and dp[i][j] == dp[i - 1][j - 1] + (0 if ref[i - 1] == hyp[j - 1] else 1):
            if ref[i - 1] != hyp[j - 1]:
                sub += 1
            i -= 1
            j -= 1
        elif i > 0 and dp[i][j] == dp[i - 1][j] + 1:
            dele += 1
            i -= 1
        else:
            ins += 1
            j -= 1
    return sub, dele, ins


summary = {}
for path in sorted(RESULTS.glob("asr_*.json")):
    payload = json.loads(path.read_text())
    key = f"{payload['model']}_t{payload['threads']}_b{payload['beam_size']}"
    per_lang: dict[str, dict[str, int]] = {}
    rows = []
    for r in payload["results"]:
        ref, hyp = norm_tokens(r["ref"]), norm_tokens(r["hyp"])
        sub, dele, ins = edit_ops(ref, hyp)
        bucket = per_lang.setdefault(r["lang"], {"errors": 0, "words": 0, "sub": 0, "del": 0, "ins": 0})
        bucket["errors"] += sub + dele + ins
        bucket["words"] += len(ref)
        bucket["sub"] += sub
        bucket["del"] += dele
        bucket["ins"] += ins
        rows.append({"id": r["id"], "wer": (sub + dele + ins) / len(ref), "decode_ms": r["decode_ms"],
                     "ref": r["ref"], "hyp": r["hyp"]})
    totals = {"errors": 0, "words": 0, "sub": 0, "del": 0, "ins": 0}
    for b in per_lang.values():
        for k in totals:
            totals[k] += b[k]
    latencies = sorted(r["decode_ms"] for r in rows)
    summary[key] = {
        "load_s": payload["load_s"],
        "rss_peak_mib": payload["rss_peak_after_runs_mib"],
        "wer_all": round(totals["errors"] / totals["words"], 3),
        "wer_hu": round(per_lang.get("hu", {}).get("errors", 0) / max(1, per_lang.get("hu", {}).get("words", 1)), 3),
        "wer_de": round(per_lang.get("de", {}).get("errors", 0) / max(1, per_lang.get("de", {}).get("words", 1)), 3),
        "ops": {k: totals[k] for k in ("sub", "del", "ins")},
        "decode_ms_min": latencies[0],
        "decode_ms_median": latencies[len(latencies) // 2],
        "decode_ms_max": latencies[-1],
        "worst": sorted(rows, key=lambda x: -x["wer"])[:3],
    }

print(json.dumps(summary, indent=2, ensure_ascii=False))
(RESULTS / "asr_summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False))
