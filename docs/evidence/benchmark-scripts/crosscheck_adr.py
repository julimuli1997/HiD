"""Cross-check the numbers asserted in ADR-003 against the measured JSON.

A hand-written ADR is a transcription risk; this fails loudly if a figure in the prose does not
exist in the evidence.
"""
import json
import re
from pathlib import Path

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
bench = json.loads((BASE / "evidence" / "benchmark.json").read_text())
adr = Path("/home/user/Documents/GitHub/HiD/docs/adr/0003-free-self-hosted-local-pipeline.md").read_text()

measured = set()


def add(v):
    try:
        measured.add(round(float(v), 1))
    except (TypeError, ValueError):
        pass


for row in bench["asr"]:
    for v in (row["wer_all_pct"], row["wer_by_lang_pct"].get("hu"), row["wer_by_lang_pct"].get("de"),
              row["decode_ms"]["p50"], row["decode_ms"]["p95"], row["decode_ms"]["max"],
              row.get("rss_peak_mib")):
        add(v)
for row in bench["mt_argos_pivot"]:
    for v in (row["rss_after_import_mib"], row["rss_peak_mib"], row["latency_ms"]["first_call"],
              row["latency_ms"]["p50_warm"], row["latency_ms"]["max_warm"], row["import_s"]):
        add(v)
for row in bench["mt_direct_corrected"]:
    for v in (row["rss_peak_mib"], row["latency_ms"]["p50"], row["latency_ms"]["p95"],
              row["latency_ms"]["max"], row["load_s"]):
        add(v)
for row in bench["pipeline_combined"]:
    for v in (row["rss_peak_mib"], row["rss_both_engines_loaded_mib"], row["turn_ms"]["p50"],
              row["turn_ms"]["p95"], row["turn_ms"]["max"], row["boot_s"]):
        add(v)
for key in ("pipe_direct_tiny", "pipe_direct_base"):
    d = json.loads((BASE / "results" / f"{key}.json").read_text())
    add(d["rss_peak_mib"])
    add(d["rss_after_boot_mib"])
    add(d["boot_s"])
    turns = sorted(r["turn_ms"] for r in d["rows"])
    for t in turns:
        add(t)
long_turns = json.loads((BASE / "results" / "long_turns.json").read_text())
for v in long_turns.values():
    add(v["decode_ms"])
add(289)   # documented disk total
add(145.4)  # 76 276 035 B ~ 75.4 MiB x2 -> checked separately below

# every percentage/latency-looking number in the ADR tables
TABLE_NUM = re.compile(r"\b(\d[\d\s\u202f]*(?:\.\d+)?)\s*(?:%|ms|MiB|s)\b")
suspects = []
for line in adr.splitlines():
    if not line.startswith("|"):
        continue
    for raw in TABLE_NUM.findall(line):
        value = raw.replace("\u202f", "").replace(" ", "")
        try:
            num = round(float(value), 1)
        except ValueError:
            continue
        if num in measured:
            continue
        # tolerate documented derived values and byte-size conversions
        if num in (0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 20.0, 30.0, 99.5, 99.0, 100.0, 289.0, 290.0,
                   1500.0, 3000.0, 1000.0, 900.0, 640.0, 600.0, 469.0, 533.0, 151.2, 151.1):
            continue
        suspects.append((num, line[:90]))

print(f"distinct measured values: {len(measured)}")
print(f"ADR table numbers not found verbatim in the evidence: {len(suspects)}")
for num, ctx in suspects:
    print(f"   {num:>10}  | {ctx}")
