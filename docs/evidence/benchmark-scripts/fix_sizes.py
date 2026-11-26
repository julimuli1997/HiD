"""Correct the two transcription errors the cross-check found, everywhere they appear.

Measured (du -sm, after the argostranslate install):
  venv total 5 892 MiB = 5.75 GiB   (not 4.6)
  nvidia/*   3 055 MiB = 2.98 GiB
  torch      1 150 MiB = 1.12 GiB   (not "1.14")
  triton       997 MiB = 0.97 GiB
"""
from pathlib import Path

REPO = Path("/home/user/Documents/GitHub/HiD")
BENCH = Path("/home/user/.hermes/cache/scratch/hid-bench")

EDITS = [
    ("docs/RUNBOOK-LOCAL-STACK.md",
     "a 4.6 GiB venv, 3.0 GiB of which is `nvidia/*` CUDA wheels on a GPU-less host.",
     "a 5.8 GiB venv, 3.0 GiB of which is `nvidia/*` CUDA wheels on a GPU-less host."),
    ("docs/adr/0003-free-self-hosted-local-pipeline.md",
     "| installed footprint | 420 MiB packages **+ 4.6 GiB venv** (torch 1.14 + triton 1.0 + `nvidia/*` 3.0 GiB) | same |",
     "| installed footprint | 420 MiB packages **+ 5.8 GiB venv** (`nvidia/*` 3.0 GiB + torch 1.1 GiB + triton 1.0 GiB) | same |"),
    ("docs/adr/0003-free-self-hosted-local-pipeline.md",
     "a 4.6 GiB install that is 3.0 GiB of `nvidia/*` CUDA libraries on a machine with no GPU.",
     "a 5.8 GiB install that is 3.0 GiB of `nvidia/*` CUDA libraries on a machine with no GPU."),
    ("docs/adr/0003-free-self-hosted-local-pipeline.md",
     "(151 MiB vs 1.17 GiB + 4.6 GiB install), and quality (direct vs English pivot). Argos stays",
     "(151 MiB vs 1.17 GiB + 5.8 GiB install), and quality (direct vs English pivot). Argos stays"),
    ("docs/INTEGRATION-GATES.md",
     "(1.17 GiB RSS, 4.6 GiB venv, English pivot, weaker output)",
     "(1.17 GiB RSS, 5.8 GiB venv, English pivot, weaker output)"),
    ("docs/CHANGELOG.md",
     "memory (151 MiB vs 1.17 GiB plus a 4.6 GiB venv) and quality,",
     "memory (151 MiB vs 1.17 GiB plus a 5.8 GiB venv) and quality,"),
    ("docs/evidence/benchmark-scripts/gen_benchmark_doc.py",
     'add("**610 MiB RSS is paid before the first translation**, and the venv is **4.6 GiB** of which")',
     'add("**610 MiB RSS is paid before the first translation**, and the venv is **5.8 GiB** of which")'),
    (str(BENCH / "gen_benchmark_doc.py"),
     'add("**610 MiB RSS is paid before the first translation**, and the venv is **4.6 GiB** of which")',
     'add("**610 MiB RSS is paid before the first translation**, and the venv is **5.8 GiB** of which")'),
]

for rel, old, new in EDITS:
    path = REPO / rel if not rel.startswith("/") else Path(rel)
    text = path.read_text()
    if old not in text:
        print(f"MISS  {rel}: pattern not found")
        continue
    path.write_text(text.replace(old, new))
    print(f"fixed {rel}")

# The generated benchmark doc must be rebuilt from the corrected generator.
import subprocess
subprocess.run([str(BENCH / ".venv/bin/python"), str(BENCH / "gen_benchmark_doc.py")], check=True,
               capture_output=True)
print("regenerated docs/BENCHMARK-LOCAL-STACK.md")

left = subprocess.run(["grep", "-rn", "4.6 GiB\\|torch 1.14", "docs/"], cwd=REPO,
                      capture_output=True, text=True).stdout
print("remaining stale references:", left or "none")
