"""Fetch + prepare the DIRECT opus-mt hu<->de pair as CTranslate2 int8.

- de->hu: ready-made ct2 conversion (gaudi/opus-mt-de-hu-ctranslate2, apache-2.0)
- hu->de: no ct2 conversion published, so convert the apache-2.0 Helsinki model ourselves
Digests and sizes are recorded for the ADR/evidence.
"""
import hashlib
import json
import time
from pathlib import Path

from huggingface_hub import snapshot_download

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench/models/direct")
BASE.mkdir(parents=True, exist_ok=True)
records = []


def digests(path: Path) -> dict:
    out = {}
    for f in sorted(path.rglob("*")):
        if f.is_file() and f.stat().st_size > 0:
            h = hashlib.sha256(f.read_bytes()).hexdigest()
            out[str(f.relative_to(path))] = {"sha256": h, "bytes": f.stat().st_size}
    return out


# --- de -> hu (ready ct2) -------------------------------------------------
t0 = time.perf_counter()
de_hu = Path(snapshot_download(
    "gaudi/opus-mt-de-hu-ctranslate2", local_dir=str(BASE / "de-hu-ct2"),
    allow_patterns=["model.bin", "shared_vocabulary.json", "source.spm", "target.spm",
                    "config.json", "vocab.json", "tokenizer_config.json"]))
print(f"de-hu downloaded in {time.perf_counter()-t0:.1f}s -> {de_hu}")
records.append({"pair": "de-hu", "repo": "gaudi/opus-mt-de-hu-ctranslate2",
                "license": "apache-2.0", "files": digests(de_hu)})

# --- hu -> de (convert apache-2.0 Helsinki model to ct2 int8) --------------
t0 = time.perf_counter()
hu_de_src = Path(snapshot_download(
    "Helsinki-NLP/opus-mt-hu-de", local_dir=str(BASE / "hu-de-pt"),
    allow_patterns=["pytorch_model.bin", "source.spm", "target.spm", "config.json",
                    "vocab.json", "tokenizer_config.json", "generation_config.json"]))
print(f"hu-de pytorch downloaded in {time.perf_counter()-t0:.1f}s -> {hu_de_src}")

import ctranslate2  # noqa: E402

out_dir = BASE / "hu-de-ct2"
if not (out_dir / "model.bin").exists():
    t0 = time.perf_counter()
    conv = ctranslate2.converters.TransformersConverter(str(hu_de_src))
    conv.convert(str(out_dir), quantization="int8", force=True)
    print(f"converted hu-de to ct2 int8 in {time.perf_counter()-t0:.1f}s")
# ct2 conversion does not copy the sentencepiece files; do it explicitly
import shutil  # noqa: E402
for name in ("source.spm", "target.spm"):
    if not (out_dir / name).exists():
        shutil.copy2(hu_de_src / name, out_dir / name)
records.append({"pair": "hu-de", "repo": "Helsinki-NLP/opus-mt-hu-de (self-converted int8)",
                "license": "apache-2.0", "files": digests(out_dir)})

for rec in records:
    total = sum(v["bytes"] for v in rec["files"].values())
    print(f"\n{rec['pair']}: {total/2**20:.1f} MiB, {len(rec['files'])} files")
    for name, meta in rec["files"].items():
        print(f"   {meta['bytes']/2**20:8.2f} MiB  {meta['sha256'][:16]}  {name}")

(BASE / "digests.json").write_text(json.dumps(records, indent=2))
print(f"\nwrote {BASE/'digests.json'}")
