"""Two cheap ASR levers before concluding: fp32 weights, and a Hungarian/German prompt.

Quantisation hurts small models; a locale prompt biases decoding toward the language's
orthography. Both are measured on the same fixtures.
"""
import json
import time
import wave
from pathlib import Path

import numpy as np
from faster_whisper import WhisperModel

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
MODELS = BASE / "models" / "whisper"
manifest = json.loads((BASE / "fixtures" / "manifest.json").read_text())["items"]

PROMPTS = {
    "hu": "Magyar nyelvű beszélgetés. Kovács úr, főpályaudvar, vonat, jegy, forint.",
    "de": "Deutschsprachiges Gespräch. Herr Kovács, Hauptbahnhof, Zug, Fahrkarte, Forint.",
}


def read_wav_16k(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as w:
        return np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float32) / 32768.0


def run(compute_type: str, prompt: bool, out: str) -> None:
    t0 = time.perf_counter()
    model = WhisperModel("base", device="cpu", compute_type=compute_type, cpu_threads=2,
                         download_root=str(MODELS), num_workers=1)
    load_s = time.perf_counter() - t0
    rows = []
    for item in manifest:
        audio = read_wav_16k(BASE / "fixtures" / "audio" / item["wire_file"])
        t1 = time.perf_counter()
        segments, _ = model.transcribe(
            audio, language=item["lang"], task="transcribe", beam_size=5,
            without_timestamps=True, condition_on_previous_text=False, vad_filter=False,
            initial_prompt=PROMPTS[item["lang"]] if prompt else None)
        text = " ".join(s.text.strip() for s in segments).strip()
        rows.append({"id": item["id"], "ref": item["ref"], "hyp": text,
                     "ms": round((time.perf_counter() - t1) * 1000, 1)})
    payload = {"compute_type": compute_type, "prompt": prompt, "load_s": round(load_s, 2), "rows": rows}
    Path(f"results/{out}.json").write_text(json.dumps(payload, indent=2, ensure_ascii=False))
    print(f"=== base {compute_type} prompt={prompt} (load {load_s:.1f}s) ===")
    for r in rows:
        print(f"  {r['id']:>16} {r['ms']:7.1f}ms  {r['hyp']}")


run("float32", False, "asr_base_fp32_noprompt")
run("int8", True, "asr_base_int8_prompt")
run("float32", True, "asr_base_fp32_prompt")
