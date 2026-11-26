"""Verify relative markdown links in the new docs resolve, and no secret leaked in."""
import re
from pathlib import Path

REPO = Path("/home/user/Documents/GitHub/HiD")
DOCS = [
    REPO / "docs/adr/0003-free-self-hosted-local-pipeline.md",
    REPO / "docs/BENCHMARK-LOCAL-STACK.md",
    REPO / "docs/SPEECH-V1-LOCAL-DELTA.md",
    REPO / "docs/RUNBOOK-LOCAL-STACK.md",
    REPO / "docs/INDEX.md",
    REPO / "docs/INTEGRATION-GATES.md",
    REPO / "docs/CHANGELOG.md",
    REPO / "docs/adr/0001-speech-translation.md",
    REPO / "docs/adr/0002-home-hosting.md",
]
LINK = re.compile(r"\[[^\]]+\]\(([^)]+)\)")

bad, ok = [], 0
for doc in DOCS:
    text = doc.read_text()
    for target in LINK.findall(text):
        if target.startswith(("http://", "https://", "#", "mailto:")):
            continue
        path = (doc.parent / target.split("#")[0]).resolve()
        if path.exists():
            ok += 1
        else:
            bad.append(f"{doc.relative_to(REPO)} -> {target}")

print(f"links checked: {ok + len(bad)}, resolved: {ok}, broken: {len(bad)}")
for b in bad:
    print("  BROKEN", b)

# secret / placeholder sweep over the new documents
PATTERNS = [
    (r"eyJ[A-Za-z0-9_-]{20,}", "JWT-like literal"),
    (r"[0-9a-f]{64}\b", "64-hex (allowed only as a model digest)"),
    (r"Bearer [A-Za-z0-9._~+/-]{20,}", "bearer literal"),
    (r"sk-[A-Za-z0-9]{16,}", "OpenAI-style key"),
    (r"\*\*\*", "redaction sentinel"),
]
ALLOWED_HEX_CONTEXT = ("sha256", "d01c3014", "7f491b29", "de150051", "dcb76c65", "3e305921",
                       "24605418", "de3b166a", "85d8d217", "fb7b6319", "34ce3fe1", "56a6d811",
                       "184c7fc3", "aa47290c", "63cd48e9", "becc2b00", "6cd847f0", "13408666",
                       "fd270eb3", "b46ff1bb", "9f30b29")
hits = 0
for doc in DOCS:
    for i, line in enumerate(doc.read_text().splitlines(), 1):
        for pattern, label in PATTERNS:
            for m in re.finditer(pattern, line):
                if label.startswith("64-hex") and any(a in line for a in ALLOWED_HEX_CONTEXT):
                    continue
                if label == "redaction sentinel" and "redaction sentinel" in line:
                    continue
                hits += 1
                print(f"  {label}: {doc.name}:{i}: {m.group(0)[:40]}")
print(f"secret-sweep findings: {hits}")
