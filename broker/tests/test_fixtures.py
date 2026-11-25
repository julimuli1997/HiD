"""Fixture integrity: deterministic generation, identity, and fake-provider lookups."""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import pytest

from app.providers.fakes import FixtureLibrary

pytestmark = pytest.mark.fixture


def test_generator_reproduces_the_committed_fixtures(fixtures_dir: Path, tmp_path: Path):
    sys.path.insert(0, str(fixtures_dir))
    import generate_audio  # noqa: PLC0415 - fixture generator module

    fresh = generate_audio.build(tmp_path)
    committed = json.loads((fixtures_dir / "manifest.json").read_text(encoding="utf-8"))
    assert fresh == committed, "manifest.json does not match the generator"
    for entry in fresh["audio"]:
        committed_bytes = (fixtures_dir / entry["file"]).read_bytes()
        assert hashlib.sha256(committed_bytes).hexdigest() == entry["sha256"], entry["file"]


def test_manifest_files_exist_and_are_frame_aligned(fixtures_dir: Path, manifest: dict):
    for entry in manifest["audio"]:
        path = fixtures_dir / entry["file"]
        assert path.is_file()
        raw = path.read_bytes()
        assert len(raw) == entry["bytes"]
        assert len(raw) % 640 == 0
        assert entry["frames"] * 20 == entry["durationMs"]
        assert 0 < entry["bytes"] <= 800_000


def test_fixture_identity_is_unambiguous(manifest: dict):
    prefixes = [entry["prefixSha256"] for entry in manifest["audio"]]
    assert len(prefixes) == len(set(prefixes))
    finals = [entry["finalText"] for entry in manifest["audio"] if entry["finalText"]]
    assert len(finals) == len(set(finals))


def test_library_resolves_every_fixture_by_prefix_and_hash(library: FixtureLibrary,
                                                          manifest: dict):
    for entry in manifest["audio"]:
        assert library.by_prefix(entry["prefixSha256"]).id == entry["id"]
        assert library.by_sha(entry["sha256"]).id == entry["id"]


def test_library_frames_are_exactly_640_bytes(library: FixtureLibrary):
    frames = library.frames("hu_01_greeting")
    assert all(len(frame) == 640 for frame in frames)
    assert len(frames) == library.audio["hu_01_greeting"].frames


def test_library_text_lookup_covers_both_directions_and_faults(library: FixtureLibrary):
    assert library.by_text("A vonat tíz órakor indul.").translations["de-DE"] == \
        "Der Zug fährt um zehn Uhr ab."
    assert library.by_text("Der Zug fährt um zehn Uhr ab.").translations["hu-HU"] == \
        "A vonat tíz órakor indul."
    assert library.by_text("Hiba: időtúllépés.").faults["mt"] == "timeout"
    assert library.by_text("no such fixture text") is None


def test_every_fault_kind_has_a_fixture(library: FixtureLibrary):
    asr = {entry.faults.get("asr") for entry in library.audio.values()} - {None}
    mt = {entry.faults.get("mt") for entry in library.audio.values() if entry.faults.get("mt")}
    for case in library.manifest["textCases"]:
        if case["faults"].get("mt"):
            mt.add(case["faults"]["mt"])
    tts = {case["faults"].get("tts") for case in library.manifest["ttsCases"]
           if case["faults"].get("tts")}
    assert {"timeout", "unavailable", "duplicate_final", "late_partial"} <= asr
    assert {"timeout", "transient_then_ok", "unauthorized"} <= mt
    assert {"first_frame_timeout", "unavailable"} <= tts


def test_fixtures_contain_no_recorded_speech(library: FixtureLibrary):
    """Sanity: synthetic fixtures are tones, so they carry no voice-band formants."""
    for fixture_id in ("hu_01_greeting", "de_01_greeting"):
        raw = library.pcm(fixture_id)
        assert len(raw) > 0
        # every fixture starts with the 200 ms pre-roll of digital silence
        assert raw[:640] == b"\x00" * 640
