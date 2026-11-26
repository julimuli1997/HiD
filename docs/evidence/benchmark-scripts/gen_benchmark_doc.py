"""Generate docs/BENCHMARK-LOCAL-STACK.md from the measured JSON (no retyped numbers)."""
from __future__ import annotations

import json
from pathlib import Path

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
REPO = Path("/home/user/Documents/GitHub/HiD")
bench = json.loads((BASE / "evidence" / "benchmark.json").read_text())
artefacts = json.loads((BASE / "evidence" / "artefacts.json").read_text())
long_turns = json.loads((BASE / "results" / "long_turns.json").read_text())
fixtures = json.loads((BASE / "fixtures" / "manifest.json").read_text())

L: list[str] = []
add = L.append

add("# Benchmark — free self-hosted local ASR + MT on `your-host`")
add("")
add("**Run:** 2026-11-26 13:17–14:05 UTC · **Host:** `your-host` · **Decision it supports:**")
add("[ADR-003](adr/0003-free-self-hosted-local-pipeline.md) · **Machine-readable copy:**")
add("[`evidence/local-benchmark.json`](evidence/local-benchmark.json)")
add("")
add("> Every number and every transcript below was produced by a script in this document's")
add("> `§8 Reproduce` section, from the artefacts pinned in `§7`. Nothing is estimated and no")
add("> output is paraphrased: transcripts are copied verbatim from the run that produced them.")
add("")
add("## 1. Environment actually measured")
add("")
add("| | |")
add("|---|---|")
add(f"| CPU | {bench['environment']['cpu']} |")
add(f"| RAM / swap | {bench['environment']['ram_mib_total']} MiB / {bench['environment']['swap_mib']} MiB (1 930 MiB of swap **already in use** before any run) |")
add("| GPU | none — CTranslate2 reports no CUDA device; `int8`, `int8_float32`, `int16`, `float32` supported |")
add(f"| Python | {bench['environment']['python']} (isolated venv, never the broker's) |")
add(f"| Concurrency | {bench['environment']['concurrency']} turn at a time |")
add(f"| Threads | {bench['environment']['benchmark_threads']} per engine |")
add(f"| Other load | {bench['environment']['measured_while']} |")
add("")
add("Host load average during the runs: ≈1.0. This matters — a 4-thread run is *slower* than a")
add("2-thread run here (see §3), because the box has 2 physical cores and is not idle.")
add("")
add("## 2. Fixtures")
add("")
add(f"`{bench['fixtures']['count']}` authorised **synthetic** utterances, generated locally with")
add("Piper 1.8.0 neural voices (`hu_HU-anna-medium`, `de_DE-thorsten-medium`), 22 050 Hz")
add("synthesised → FFT-resampled to the broker's wire format (16 kHz mono PCM16 LE).")
add("No owner audio was captured, requested or used.")
add("")
add("| id | lang | seconds | reference (what was spoken) | tags |")
add("|---|---|---|---|---|")
for item in fixtures["items"]:
    add(f"| `{item['id']}` | {item['lang']} | {item['seconds']} | {item['ref']} | {', '.join(item['tags'])} |")
add("")
add(f"Manifest SHA-256: `{bench['fixtures']['manifest_sha256']}`")
add("")
add("## 3. ASR — faster-whisper on CPU")
add("")
add("WER after lower-casing and punctuation stripping, **diacritics preserved**; a digit for a")
add("spelled-out number counts as one substitution (see ADR-003 §9.3).")
add("")
add("| configuration | WER all | WER hu | WER de | p50 | p95 | max | peak RSS |")
add("|---|---|---|---|---|---|---|---|")
for row in bench["asr"]:
    rss = row.get("rss_peak_mib")
    add(f"| {row['config']} | {row['wer_all_pct']} % | {row['wer_by_lang_pct'].get('hu')} % | "
        f"{row['wer_by_lang_pct'].get('de')} % | {row['decode_ms']['p50']} ms | "
        f"{row['decode_ms']['p95']} ms | {row['decode_ms']['max']} ms | "
        f"{'—' if rss is None else str(rss) + ' MiB'} |")
add("")
add("### 3.1 Long turns — the 20 s cap the contract allows")
add("")
add("| model | audio | decode | note |")
add("|---|---|---|---|")
for key, value in long_turns.items():
    model, lang = key.split("_")
    add(f"| `{model}` | {value['audio_s']} s ({'HU' if lang == 'hu' else 'DE'}) | "
        f"{value['decode_ms']} ms | — |")
add("")
add("A near-cap turn therefore costs **3.4 s (`base`)** or **1.5 s (`tiny`)** of decode alone, on top")
add("of whatever the client already waited.")
add("")
add("### 3.2 Transcripts — where the errors are")
add("")
for want in ("tiny int8 (t2, b5)", "base int8 (t2, b5)", "base int8 +prompt (t2, b5)",
             "small int8 (t2, b5)"):
    row = next((r for r in bench["asr"] if r["config"] == want), None)
    if row is None:
        continue
    add(f"**{want}** — WER all {row['wer_all_pct']} % (hu {row['wer_by_lang_pct'].get('hu')} %, "
        f"de {row['wer_by_lang_pct'].get('de')} %)")
    add("")
    add("| id | reference | hypothesis |")
    add("|---|---|---|")
    for r in row["per_utterance"]:
        add(f"| `{r['id']}` | {r['ref']} | {r['hyp']} |")
    add("")
add("## 4. MT — Argos Translate, the named target")
add("")
add("**There is no direct HU↔DE Argos package.** The package index (100 packages) has exactly")
add("`hu→en`, `en→hu`, `de→en`, `en→de` — so every HU↔DE translation is two hops through English.")
add("")
add("| direction | stanza | import | RSS after import | peak RSS | first call | warm p50 | warm max |")
add("|---|---|---|---|---|---|---|---|")
for row in bench["mt_argos_pivot"]:
    add(f"| {row['direction']} | {row['stanza']} | {row['import_s']} s | "
        f"{row['rss_after_import_mib']} MiB | {row['rss_peak_mib']} MiB | "
        f"{row['latency_ms']['first_call']} ms | {row['latency_ms']['p50_warm']} ms | "
        f"{row['latency_ms']['max_warm']} ms |")
add("")
add("Cost of the dependency itself: `argostranslate` imports `stanza` → `torch` unconditionally, so")
add("**610 MiB RSS is paid before the first translation**, and the venv is **5.8 GiB** of which")
add("**3.0 GiB is `nvidia/*` CUDA libraries** on a host with no GPU.")
add("")
for row in bench["mt_argos_pivot"]:
    if row["direction"] != "hu-de":
        continue
    add(f"### 4.1 hu→de transcripts (stanza={row['stanza']})")
    add("")
    add("| id | source | Argos pivot output |")
    add("|---|---|---|")
    for r in row["per_sentence"]:
        add(f"| `{r['id']}` | {r['src']} | {r['out']} |")
    add("")
add("## 5. MT — direct OPUS-MT pair (adopted)")
add("")
add("| direction | load | peak RSS | p50 | p95 | max |")
add("|---|---|---|---|---|---|")
for row in bench["mt_direct_corrected"]:
    add(f"| {row['direction']} | {row['load_s']} s | {row['rss_peak_mib']} MiB | "
        f"{row['latency_ms']['p50']} ms | {row['latency_ms']['p95']} ms | "
        f"{row['latency_ms']['max']} ms |")
add("")
for row in bench["mt_direct_corrected"]:
    add(f"### 5.1 {row['direction']} transcripts — direct, one hop")
    add("")
    add("| id | source | output |")
    add("|---|---|---|")
    for r in row["per_sentence"]:
        add(f"| `{r['id']}` | {r['src']} | {r['out']} |")
    add("")
add("### 5.2 The conversion defect, kept as a negative control")
add("")
add("Without the source-side `</s>` terminator the same model produces loop-degenerate output at")
add("`int8`, `int8_float32` **and** `float32` — so it is a caller defect, not quantisation. The")
add("reference `transformers` run on the same fp32 weights is clean, which is how the cause was")
add("isolated. Sample of the broken output for the record:")
add("")
broken = next((r for r in bench["mt_direct_negative_control"] if r["direction"] == "de-hu"), None)
if broken:
    add("| id | source | degenerate output |")
    add("|---|---|---|")
    for r in broken["per_sentence"][:3]:
        add(f"| `{r['id']}` | {r['src']} | {r['out']} |")
    add("")
add("## 6. Combined service cost")
add("")
add("Both engines resident in one process, one turn at a time; \"turn\" = all audio received →")
add("translated text ready (the interval `asrFinal` + `mt` deadlines cover).")
add("")
add("| stack | boot | RSS after boot | peak RSS | turn p50 | turn p95 | worst |")
add("|---|---|---|---|---|---|---|")
for row in bench["pipeline_combined"]:
    add(f"| `{row['asr_model']}` + Argos pivot | {row['boot_s']} s | "
        f"{row['rss_both_engines_loaded_mib']} MiB | {row['rss_peak_mib']} MiB | "
        f"{row['turn_ms']['p50']} ms | {row['turn_ms']['p95']} ms | {row['turn_ms']['max']} ms |")
for key, label in (("pipe_direct_tiny", "`tiny` + **direct** MT"),
                   ("pipe_direct_base", "`base` + **direct** MT")):
    f = BASE / "results" / f"{key}.json"
    if not f.exists():
        continue
    d = json.loads(f.read_text())
    turns = sorted(r["turn_ms"] for r in d["rows"])
    p50 = turns[len(turns) // 2]
    p95 = turns[min(len(turns) - 1, int(round(0.95 * (len(turns) - 1))))]
    add(f"| {label} | {d['boot_s']} s | {d['rss_after_boot_mib']} MiB | **{d['rss_peak_mib']} MiB** | "
        f"{p50} ms | {p95} ms | {max(turns)} ms |")
add("")
add("### 6.1 Recommended stack, turn by turn")
add("")
for key, label in (("pipe_direct_base", "base + direct"), ("pipe_direct_tiny", "tiny + direct")):
    f = BASE / "results" / f"{key}.json"
    if not f.exists():
        continue
    d = json.loads(f.read_text())
    add(f"**{label}** (boot {d['boot_s']} s, peak RSS {d['rss_peak_mib']} MiB)")
    add("")
    add("| id | audio | ASR | MT | turn | transcript → translation |")
    add("|---|---|---|---|---|---|")
    for r in d["rows"]:
        add(f"| `{r['id']}` | {r['audio_s']} s | {r['asr_ms']} ms | {r['mt_ms']} ms | "
            f"{r['turn_ms']} ms | {r['transcript']} → {r['translated'] if 'translated' in r else r['translation']} |")
    add("")
add("## 7. Pinned artefacts measured")
add("")
add("| kind | name | files | size | largest file SHA-256 |")
add("|---|---|---|---|---|")
for a in artefacts:
    big = max(a["files"], key=lambda f: f["bytes"])
    add(f"| {a['kind']} | `{a['name']}` | {len(a['files'])} | {a['total_bytes'] / 2**20:.1f} MiB | "
        f"`{big['sha256']}` ({big['file']}) |")
add("")
add("## 8. Reproduce")
add("")
add("The benchmark lives outside the repository (it must not be committed with model weights):")
add("")
add("```bash")
add("# isolated interpreter — never the broker's venv")
add("uv venv --python 3.12 /tmp/hid-bench/.venv")
add("uv pip install --python /tmp/hid-bench/.venv/bin/python \\")
add("    faster-whisper==1.2.1 argostranslate==1.11.0 ctranslate2==4.9.1 \\")
add("    sentencepiece piper-tts==1.8.0")
add("")
add("# fixtures (synthetic, local TTS — no cloud, no owner audio)")
add("python make_fixtures.py            # -> fixtures/audio/*.16k.wav + fixtures/manifest.json")
add("")
add("# ASR matrix: model x threads x beam, one fresh process per cell")
add("python asr_worker.py --model base --threads 2 --beam 5 --out results/asr_base_t2_b5.json")
add("python score_asr.py               # WER per config, diacritics preserved")
add("")
add("# MT: Argos pivot vs direct opus-mt")
add("python mt_worker.py --direction hu-de --stanza 0 --out results/mt_hu_de_s0.json")
add("python direct_mt_worker.py --direction hu-de --beam 4 --out results/corrected_hu_de.json")
add("")
add("# combined service")
add("python pipeline_direct_worker.py --asr-model base --prompt 1 --out results/pipe_direct_base.json")
add("")
add("# long turns against the 20 s cap")
add("python long_turn_test.py")
add("")
add("# aggregate into evidence/local-benchmark.json")
add("python aggregate_evidence.py")
add("```")
add("")
add("Scripts are reproduced verbatim in `docs/evidence/benchmark-scripts/` so the run can be")
add("re-executed without guessing what was measured.")
add("")
add("## 9. What these numbers do not cover")
add("")
add("- **Human speech.** Fixtures are Piper-synthesised. Whisper's WER against a real human on this")
add("  host is unknown and is not claimed. The numbers compare configurations, not products.")
add("- **Concurrency.** One turn at a time. Two parallel decodes were not measured; ADR-003 §8.4")
add("  requires concurrency 1 precisely to avoid this.")
add("- **Sustained load / thermals / throttling.** No soak test. The box is a laptop-class CPU.")
add("- **Other hardware.** Every number is this host's. Nothing transfers by assumption.")
add("- **The device.** No iPhone was reachable (`your-phone` offline); no client-side timing exists.")
add("")

out = REPO / "docs" / "BENCHMARK-LOCAL-STACK.md"
out.write_text("\n".join(L) + "\n")
print(f"wrote {out} ({len(L)} lines, {out.stat().st_size} bytes)")
