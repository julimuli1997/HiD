"""Regenerate MANIFEST.sha256 over the app-lane tree (same scope as before, refreshed).

Scope: contracts/, docs/, evidence/, Sources/, Tests/, tools/ plus the three root files.
Explicitly excluded: broker/ (its own lane, unchanged by this card) and MANIFEST.sha256 itself
(a file cannot contain its own digest).
"""
import hashlib
import subprocess
from pathlib import Path

REPO = Path("/home/user/Documents/GitHub/HiD")
ROOTS = ["contracts", "docs", "evidence", "Sources", "Tests", "tools"]
ROOT_FILES = ["Package.swift", "project.yml", "README.md"]

tracked = subprocess.run(["git", "ls-files"], cwd=REPO, capture_output=True, text=True,
                         check=True).stdout.splitlines()

selected = []
for rel in sorted(tracked):
    p = Path(rel)
    if rel == "MANIFEST.sha256":
        continue
    if rel in ROOT_FILES or any(rel.startswith(f"{r}/") for r in ROOTS):
        selected.append(p)

# untracked new files that belong to the scope (added by this card, before `git add`)
extra = subprocess.run(["git", "ls-files", "--others", "--exclude-standard"], cwd=REPO,
                       capture_output=True, text=True, check=True).stdout.splitlines()
for rel in sorted(extra):
    if rel in ROOT_FILES or any(rel.startswith(f"{r}/") for r in ROOTS):
        if rel not in [str(s) for s in selected]:
            selected.append(Path(rel))

selected.sort()
lines = []
missing = []
for rel in selected:
    path = REPO / rel
    if not path.exists():
        missing.append(str(rel))
        continue
    h = hashlib.sha256(path.read_bytes()).hexdigest()
    lines.append(f"{h}  ./{rel}")

(REPO / "MANIFEST.sha256").write_text("\n".join(lines) + "\n")
print(f"manifest entries: {len(lines)} (was 78)")
print(f"missing tracked files (skipped): {missing or 'none'}")
print("new entries include:")
for rel in ("docs/adr/0003-free-self-hosted-local-pipeline.md", "docs/BENCHMARK-LOCAL-STACK.md",
            "docs/SPEECH-V1-LOCAL-DELTA.md", "docs/RUNBOOK-LOCAL-STACK.md",
            "docs/evidence/local-benchmark.json"):
    print(f"  {rel}: {'yes' if any(str(rel) in l for l in lines) else 'NO'}")
