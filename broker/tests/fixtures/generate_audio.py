#!/usr/bin/env python3
"""Generate the deterministic synthetic speech fixtures and their manifest.

Everything here is *synthetic*: no recorded speech, no real conversation, no
personal data. The waveforms are amplitude-windowed harmonic bursts on a
per-fixture carrier frequency so that (a) a fixture is identifiable from its
audio, and (b) the bytes are stable across machines and Python versions
(seeded ``random.Random`` + ``struct`` + ``math`` only).

The manifest is the contract between fixtures, the fake providers and the tests:

* ``audio``     one entry per 16 kHz mono PCM16 LE fixture file;
* ``textCases`` typed-input cases for ``POST /v1/translate`` (no audio);
* ``ttsCases``  texts for ``POST /v1/synthesize`` including fault cases.

Fault knobs are fixture-only simulations. They are *not* provider evidence.

Run:  python3 tests/fixtures/generate_audio.py [--check]
      --check regenerates into a temp dir and fails if manifest hashes differ.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import random
import struct
import sys
import tempfile
from pathlib import Path

SAMPLE_RATE = 16000
CHANNELS = 1
FRAME_BYTES = 640
FRAMES_PER_SECOND = 50
PREFIX_BYTES = 8000  # 0.25 s: used to identify a fixture while it streams

HERE = Path(__file__).resolve().parent
AUDIO_DIR = HERE / "audio"
MANIFEST = HERE / "manifest.json"

# --------------------------------------------------------------------------- #
# Fixture definitions (synthetic, non-personal sentences written for the test)
# --------------------------------------------------------------------------- #
# id, locale, seconds, carrier Hz, seed, final text, partials [(atFrame, text)],
# translations, faults, silent
AUDIO_FIXTURES: tuple[dict, ...] = (
    {
        "id": "hu_01_greeting",
        "locale": "hu-HU",
        "seconds": 3.2,
        "carrier": 196.0,
        "seed": 101,
        "finalText": "Jó napot kívánok, hogy van?",
        "partials": [(40, "Jó"), (80, "Jó napot"), (120, "Jó napot kívánok")],
        "translations": {"de-DE": "Guten Tag, wie geht es Ihnen?"},
        "faults": {},
    },
    {
        "id": "de_01_greeting",
        "locale": "de-DE",
        "seconds": 2.8,
        "carrier": 233.0,
        "seed": 102,
        "finalText": "Guten Morgen, ich brauche einen Termin.",
        "partials": [(30, "Guten Morgen"), (70, "Guten Morgen, ich brauche")],
        "translations": {"hu-HU": "Jó reggelt, időpontra van szükségem."},
        "faults": {},
    },
    {
        "id": "hu_02_train",
        "locale": "hu-HU",
        "seconds": 4.0,
        "carrier": 262.0,
        "seed": 103,
        "finalText": "A vonat tíz órakor indul.",
        "partials": [(60, "A vonat"), (130, "A vonat tíz órakor")],
        "translations": {"de-DE": "Der Zug fährt um zehn Uhr ab."},
        "faults": {},
    },
    {
        "id": "de_02_train",
        "locale": "de-DE",
        "seconds": 3.6,
        "carrier": 294.0,
        "seed": 104,
        "finalText": "Der Zug fährt um zehn Uhr ab.",
        "partials": [(50, "Der Zug"), (110, "Der Zug fährt um")],
        "translations": {"hu-HU": "A vonat tíz órakor indul."},
        "faults": {},
    },
    {
        "id": "silence_2s",
        "locale": "hu-HU",
        "seconds": 2.0,
        "carrier": 0.0,
        "seed": 105,
        "finalText": "",
        "partials": [],
        "translations": {},
        "faults": {},
        "silent": True,
    },
    {
        "id": "hu_03_fault_asr_timeout",
        "locale": "hu-HU",
        "seconds": 2.0,
        "carrier": 330.0,
        "seed": 106,
        "finalText": "Ez a mondat nem számít.",
        "partials": [(40, "Ez a mondat")],
        "translations": {"de-DE": "Dieser Satz zählt nicht."},
        "faults": {"asr": "timeout"},
    },
    {
        "id": "hu_04_fault_asr_unavailable",
        "locale": "hu-HU",
        "seconds": 2.0,
        "carrier": 349.0,
        "seed": 107,
        "finalText": "A szolgáltatás nem elérhető.",
        "partials": [],
        "translations": {"de-DE": "Der Dienst ist nicht erreichbar."},
        "faults": {"asr": "unavailable"},
    },
    {
        "id": "hu_05_fault_mt_timeout",
        "locale": "hu-HU",
        "seconds": 2.4,
        "carrier": 370.0,
        "seed": 108,
        "finalText": "Kérem, ismételje meg.",
        "partials": [(50, "Kérem")],
        "translations": {"de-DE": "Bitte wiederholen Sie das."},
        "faults": {"mt": "timeout"},
    },
    {
        "id": "hu_06_fault_mt_transient",
        "locale": "hu-HU",
        "seconds": 2.4,
        "carrier": 392.0,
        "seed": 109,
        "finalText": "Köszönöm szépen.",
        "partials": [(50, "Köszönöm")],
        "translations": {"de-DE": "Vielen Dank."},
        "faults": {"mt": "transient_then_ok"},
    },
    {
        "id": "de_03_fault_tts_first_frame",
        "locale": "de-DE",
        "seconds": 2.4,
        "carrier": 415.0,
        "seed": 110,
        "finalText": "Bitte wiederholen Sie das.",
        "partials": [(50, "Bitte wiederholen")],
        "translations": {"hu-HU": "Kérem, ismételje meg."},
        "faults": {"tts": "first_frame_timeout"},
    },
    {
        "id": "hu_07_short",
        "locale": "hu-HU",
        "seconds": 1.2,
        "carrier": 440.0,
        "seed": 111,
        "finalText": "Igen.",
        "partials": [(20, "I")],
        "translations": {"de-DE": "Ja."},
        "faults": {},
    },
    {
        "id": "hu_08_fault_duplicate_final",
        "locale": "hu-HU",
        "seconds": 2.0,
        "carrier": 494.0,
        "seed": 113,
        "finalText": "Ismétlés tilos.",
        "partials": [(30, "Ismétlés")],
        "translations": {"de-DE": "Wiederholung verboten."},
        "faults": {"asr": "duplicate_final"},
    },
    {
        "id": "hu_09_fault_late_partial",
        "locale": "hu-HU",
        "seconds": 2.0,
        "carrier": 523.0,
        "seed": 114,
        "finalText": "Késői hívás.",
        "partials": [],
        "translations": {"de-DE": "Verspäteter Aufruf."},
        "faults": {"asr": "late_partial"},
    },
    {
        "id": "long_25s",
        "locale": "hu-HU",
        "seconds": 25.0,
        "carrier": 466.0,
        "seed": 112,
        "finalText": "Hosszú beszéd a határérték túllépéséhez.",
        "partials": [(100, "Hosszú")],
        "translations": {"de-DE": "Lange Rede für den Grenzwerttest."},
        "faults": {},
    },
)

TEXT_CASES: tuple[dict, ...] = (
    {
        "id": "typed_hu_01",
        "locale": "hu-HU",
        "text": "Szeretnék egy asztalt foglalni holnapra.",
        "translations": {"de-DE": "Ich möchte einen Tisch für morgen reservieren."},
        "faults": {},
    },
    {
        "id": "typed_de_01",
        "locale": "de-DE",
        "text": "Ich möchte einen Tisch für morgen reservieren.",
        "translations": {"hu-HU": "Szeretnék egy asztalt foglalni holnapra."},
        "faults": {},
    },
    {
        "id": "typed_fault_mt_timeout",
        "locale": "hu-HU",
        "text": "Hiba: időtúllépés.",
        "translations": {"de-DE": "Fehler: Zeitüberschreitung."},
        "faults": {"mt": "timeout"},
    },
    {
        "id": "typed_fault_mt_transient",
        "locale": "hu-HU",
        "text": "Hiba: átmeneti hiba.",
        "translations": {"de-DE": "Fehler: vorübergehender Fehler."},
        "faults": {"mt": "transient_then_ok"},
    },
    {
        "id": "typed_fault_mt_unauthorized",
        "locale": "hu-HU",
        "text": "Hiba: hitelesítés.",
        "translations": {"de-DE": "Fehler: Authentifizierung."},
        "faults": {"mt": "unauthorized"},
    },
)

TTS_CASES: tuple[dict, ...] = (
    {"id": "tts_de_ok", "locale": "de-DE",
     "text": "Guten Tag, wie geht es Ihnen?", "faults": {}},
    {"id": "tts_hu_ok", "locale": "hu-HU",
     "text": "Jó reggelt, időpontra van szükségem.", "faults": {}},
    {"id": "tts_hu_fault_first_frame", "locale": "hu-HU",
     "text": "Fehler: erste Audiodaten zu spät.", "faults": {"tts": "first_frame_timeout"}},
    {"id": "tts_de_fault_unavailable", "locale": "de-DE",
     "text": "Fehler: Synthese nicht verfügbar.", "faults": {"tts": "unavailable"}},
)


def _synth(seconds: float, carrier: float, seed: int, silent: bool) -> bytes:
    total = int(round(seconds * SAMPLE_RATE))
    if silent:
        return b"\x00" * (total * 2)
    rng = random.Random(seed)
    samples = [0] * total
    start = int(0.2 * SAMPLE_RATE)          # 200 ms pre-roll silence
    stop = total - int(0.36 * SAMPLE_RATE)  # 360 ms trailing silence
    pos = start
    while pos < stop:
        syllable = int(rng.uniform(0.10, 0.22) * SAMPLE_RATE)
        gap = int(rng.uniform(0.02, 0.06) * SAMPLE_RATE)
        f0 = carrier * rng.choice((1.0, 1.06, 0.94, 1.12))
        length = max(1, min(syllable, stop - pos))
        for i in range(length):
            t = i / SAMPLE_RATE
            window = math.sin(math.pi * i / length)
            value = 0.30 * window * (
                math.sin(2 * math.pi * f0 * t)
                + 0.5 * math.sin(4 * math.pi * f0 * t)
                + 0.25 * math.sin(6 * math.pi * f0 * t)
            )
            samples[pos + i] = int(max(-1.0, min(1.0, value)) * 32767)
        pos += syllable + gap
    return struct.pack(f"<{total}h", *samples)


def build(out_dir: Path) -> dict:
    audio_dir = out_dir / "audio"
    audio_dir.mkdir(parents=True, exist_ok=True)
    entries: list[dict] = []
    for spec in AUDIO_FIXTURES:
        pcm = _synth(spec["seconds"], spec["carrier"], spec["seed"], bool(spec.get("silent")))
        file_name = f"{spec['id']}.pcm"
        (audio_dir / file_name).write_bytes(pcm)
        frames = len(pcm) // FRAME_BYTES
        entries.append({
            "id": spec["id"],
            "file": f"audio/{file_name}",
            "locale": spec["locale"],
            "sha256": hashlib.sha256(pcm).hexdigest(),
            "prefixSha256": hashlib.sha256(pcm[:PREFIX_BYTES]).hexdigest(),
            "bytes": len(pcm),
            "frames": frames,
            "durationMs": frames * 20,
            "finalText": spec["finalText"],
            "partials": [{"atFrame": at, "text": text} for at, text in spec["partials"]],
            "translations": spec["translations"],
            "faults": spec["faults"],
        })

    manifest = {
        "$comment": "Synthetic fixtures: generated, non-personal, no recorded speech.",
        "version": 1,
        "generator": "tests/fixtures/generate_audio.py",
        "sampleRate": SAMPLE_RATE,
        "channels": CHANNELS,
        "format": "pcm_s16le",
        "frameBytes": FRAME_BYTES,
        "prefixBytes": PREFIX_BYTES,
        "audio": entries,
        "textCases": list(TEXT_CASES),
        "ttsCases": list(TTS_CASES),
    }
    _validate(manifest)
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2,
                                                      ensure_ascii=False) + "\n",
                                           encoding="utf-8")
    return manifest


def _validate(manifest: dict) -> None:
    """Fixture identity must be unambiguous for the fakes and the tests."""
    seen_ids: set[str] = set()
    seen_prefix: dict[str, str] = {}
    seen_text: dict[str, str] = {}
    for entry in manifest["audio"]:
        assert entry["id"] not in seen_ids, f"duplicate fixture id {entry['id']}"
        seen_ids.add(entry["id"])
        assert entry["bytes"] % FRAME_BYTES == 0, f"{entry['id']} is not frame aligned"
        assert entry["frames"] * FRAME_BYTES >= PREFIX_BYTES, \
            f"{entry['id']} is shorter than the 0.25 s identification prefix"
        prefix = entry["prefixSha256"]
        assert prefix not in seen_prefix, \
            f"{entry['id']} shares its 0.25 s prefix with {seen_prefix.get(prefix)}"
        seen_prefix[prefix] = entry["id"]
        for part in entry["partials"]:
            assert 0 < part["atFrame"] < entry["frames"], f"{entry['id']} partial out of range"
        if entry["finalText"]:
            assert entry["finalText"] not in seen_text, \
                f"duplicate final text {entry['finalText']!r}"
            seen_text[entry["finalText"]] = entry["id"]
    for case in manifest["textCases"]:
        assert case["text"] not in seen_text, f"duplicate text {case['text']!r}"
        seen_text[case["text"]] = case["id"]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true",
                        help="verify the committed fixtures match the generator")
    args = parser.parse_args(argv)
    if not args.check:
        manifest = build(HERE)
        print(f"wrote {len(manifest['audio'])} audio fixtures + manifest to {HERE}")
        return 0
    with tempfile.TemporaryDirectory() as tmp:
        fresh = build(Path(tmp))
        current = json.loads(MANIFEST.read_text(encoding="utf-8"))
        if fresh != current:
            print("FIXTURE DRIFT: manifest.json does not match the generator", file=sys.stderr)
            return 1
        for entry in fresh["audio"]:
            committed = (HERE / entry["file"]).read_bytes()
            if hashlib.sha256(committed).hexdigest() != entry["sha256"]:
                print(f"FIXTURE DRIFT: {entry['file']}", file=sys.stderr)
                return 1
    print("fixtures match the generator")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
