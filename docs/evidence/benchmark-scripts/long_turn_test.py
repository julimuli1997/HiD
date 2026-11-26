"""What does a long turn cost? The contract caps a turn at 640000 PCM bytes = 20 s.

Builds ~16 s and ~20 s utterances by concatenating fixture speech with natural pauses,
then measures decode time for tiny and base — the number the deadline must survive.
"""
import json
import time
import wave
from pathlib import Path

import numpy as np
from faster_whisper import WhisperModel

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
AUDIO = BASE / "fixtures" / "audio"
MODELS = BASE / "models" / "whisper"
manifest = {m["id"]: m for m in json.loads((BASE / "fixtures" / "manifest.json").read_text())["items"]}


def read16(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as w:
        return np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float32) / 32768.0


def build(ids: list[str], pause_s: float = 0.35) -> np.ndarray:
    parts = []
    for i, ident in enumerate(ids):
        if i:
            parts.append(np.zeros(int(16000 * pause_s), dtype=np.float32))
        parts.append(read16(AUDIO / manifest[ident]["wire_file"]))
    return np.concatenate(parts)


def write(path: Path, audio: np.ndarray) -> None:
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(16000)
        w.writeframes((np.clip(audio, -1, 1) * 32767).astype("<i2").tobytes())


long_hu = build(["hu_01_greeting", "hu_02_numbers", "hu_04_name", "hu_03_negation", "hu_05_price"])
long_de = build(["de_01_greeting", "de_02_numbers", "de_04_name", "de_03_negation", "de_05_price"])
write(AUDIO / "long_hu_16k.wav", long_hu)
write(AUDIO / "long_de_16k.wav", long_de)
print(f"long_hu: {len(long_hu)/16000:.2f}s ({len(long_hu)*2} bytes)")
print(f"long_de: {len(long_de)/16000:.2f}s ({len(long_de)*2} bytes)")

out = {}
for model_name in ("tiny", "base"):
    model = WhisperModel(model_name, device="cpu", compute_type="int8", cpu_threads=2,
                         download_root=str(MODELS), num_workers=1)
    for lang, audio in (("hu", long_hu), ("de", long_de)):
        t0 = time.perf_counter()
        segments, _ = model.transcribe(audio, language=lang, task="transcribe", beam_size=5,
                                       without_timestamps=True, condition_on_previous_text=False,
                                       vad_filter=False)
        text = " ".join(s.text.strip() for s in segments).strip()
        ms = (time.perf_counter() - t0) * 1000
        out[f"{model_name}_{lang}"] = {"audio_s": round(len(audio) / 16000, 2),
                                       "decode_ms": round(ms, 1), "text": text}
        print(f"{model_name} {lang} {len(audio)/16000:5.2f}s -> {ms:8.1f}ms :: {text}")

Path("results/long_turns.json").write_text(json.dumps(out, indent=2, ensure_ascii=False))
