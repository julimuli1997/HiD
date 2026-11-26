"""Synthesize the fixture set with local Piper voices (no cloud, no owner audio).

Writes 22050 Hz mono WAV per sentence plus a 16 kHz PCM16 mono copy that matches the
broker's wire format (16 kHz mono PCM s16le), and a manifest with digests.
"""
import hashlib
import json
import time
import wave
from pathlib import Path

import numpy as np
from piper import PiperVoice
from piper.download_voices import download_voice

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
VOICES = {
    "hu": "hu_HU-anna-medium",
    "de": "de_DE-thorsten-medium",
}
VOICE_DIR = BASE / "models" / "piper"
VOICE_DIR.mkdir(parents=True, exist_ok=True)
OUT = BASE / "fixtures" / "audio"
OUT.mkdir(parents=True, exist_ok=True)

spec = json.loads((BASE / "fixtures" / "speech.json").read_text())

# --- voices ---------------------------------------------------------------
models = {}
for lang, name in VOICES.items():
    onnx = VOICE_DIR / f"{name}.onnx"
    cfg = VOICE_DIR / f"{name}.onnx.json"
    if not onnx.exists():
        t0 = time.perf_counter()
        download_voice(name, VOICE_DIR)
        print(f"downloaded {name} in {time.perf_counter() - t0:.1f}s")
    models[lang] = PiperVoice.load(str(onnx), config_path=str(cfg))
    print(f"loaded {name}: sample_rate={models[lang].config.sample_rate} "
          f"onnx={onnx.stat().st_size/2**20:.1f} MiB")


def resample_to_16k(samples: np.ndarray, src_rate: int) -> np.ndarray:
    """Band-limited enough for ASR: FFT resample of the whole utterance."""
    if src_rate == 16000:
        return samples
    n_out = int(round(len(samples) * 16000 / src_rate))
    spec_in = np.fft.rfft(samples)
    freqs = np.fft.rfftfreq(len(samples), d=1.0 / src_rate)
    # keep only content below the new Nyquist, zero the rest (crude but sufficient)
    spec_in[freqs > 7900] = 0
    out_len = n_out // 2 + 1
    spec_out = np.zeros(out_len, dtype=complex)
    keep = min(len(spec_in), out_len)
    spec_out[:keep] = spec_in[:keep]
    out = np.fft.irfft(spec_out, n=n_out)
    return out


def write_wav(path: Path, samples: np.ndarray, rate: int) -> None:
    pcm = np.clip(samples, -1.0, 1.0)
    pcm16 = (pcm * 32767).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(pcm16.tobytes())


manifest = []
for lang, items in spec.items():
    if lang == "note":
        continue
    voice = models[lang]
    rate = voice.config.sample_rate
    for item in items:
        audio = np.concatenate(
            [np.frombuffer(chunk.audio_int16_bytes, dtype="<i2").astype(np.float32) / 32768.0
             for chunk in voice.synthesize(item["ref"])]
        )
        native = OUT / f"{item['id']}.wav"
        wire = OUT / f"{item['id']}.16k.wav"
        write_wav(native, audio, rate)
        write_wav(wire, resample_to_16k(audio, rate), 16000)
        h = hashlib.sha256(wire.read_bytes()).hexdigest()
        duration = len(audio) / rate
        manifest.append({
            "id": item["id"], "lang": lang, "ref": item["ref"], "tags": item["tags"],
            "voice": VOICES[lang], "native_rate": rate, "seconds": round(duration, 3),
            "wire_file": wire.name, "wire_sha256": h,
            "wire_pcm_bytes": int(16000 * 2 * duration),
        })
        print(f"{item['id']:>18}  {duration:5.2f}s  {VOICES[lang]}  {h[:16]}")

(BASE / "fixtures" / "manifest.json").write_text(json.dumps(
    {"voices": VOICES, "piper": "piper-tts 1.8.0", "items": manifest}, indent=2))
print(f"\nwrote {len(manifest)} fixtures")
