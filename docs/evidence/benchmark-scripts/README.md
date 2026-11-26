# Benchmark scripts (verbatim)

Copied unmodified from the throwaway benchmark directory so the numbers in
[`../../archive/2026-11-26-doc-cap/docs/BENCHMARK-LOCAL-STACK.md`](../../archive/2026-11-26-doc-cap/docs/BENCHMARK-LOCAL-STACK.md) can be re-derived.
They are **not** part of the broker and are not imported by it.

Run order and prerequisites are in §8 of the benchmark document. The scripts import
`faster-whisper==1.2.1`, `ctranslate2==4.9.1`, `argostranslate==1.11.0`, `piper-tts==1.8.0`,
`sentencepiece` and `numpy`; they write only into their own directory.

`fix_decoder_start.py`, `prepare_direct_mt.py` and `probe_*.py` are diagnostics that document
how the Marian conversion defect (ADR-003 §5.5) was found — they are evidence, not tooling.
