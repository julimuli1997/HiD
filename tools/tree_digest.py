#!/usr/bin/env python3
"""The documented tree digest — one hash over the shipped tree, reproducible on any host.

Why this exists: a previous candidate published a "tree digest" whose recipe nobody could
reproduce (six plausible recipes gave six answers, audit `t_73f156fd` §1), which made the number
useless as evidence. This tool *is* the recipe: run it in a fresh extraction of the archive and
you get the same value on Linux and macOS, because it only ever hashes file bytes and relative
POSIX paths in byte order.

Recipe (exactly what this script does):

1. Walk the tree from the given root (default: `.`).
2. Take every **regular file**, skipping VCS/toolchain scratch and generated build products:
   `.git/`, `.build/`, `Hid.xcodeproj/`, `.DS_Store`, `__pycache__/`, `*.pyc`.
3. Sort the relative paths with `LC_ALL=C` byte ordering.
4. For each file, emit one line `"<sha256 hex>  <relative path>\\n"` (`sha256sum` format, two
   spaces, `/` separators, no leading `./`).
5. The digest is `sha256` over the UTF-8 bytes of that concatenation.

`MANIFEST.sha256` **is** included when present: it does not hash itself, so there is no cycle,
and the tree digest then covers both the shipped bytes and their manifest. Pass
`--exclude-manifest` if you need the digest without it (the value will differ).

Usage:
    python3 tools/tree_digest.py .              # print "<digest>  <files> files"
    python3 tools/tree_digest.py . --list       # also print the hashed listing
"""

from __future__ import annotations

import hashlib
import os
import pathlib
import sys

SKIP_DIRS = {".git", ".build", "Hid.xcodeproj", "__pycache__", ".swiftpm", ".venv"}
SKIP_NAMES = {".DS_Store"}
SKIP_SUFFIXES = {".pyc"}


def shipped_files(root: pathlib.Path) -> list[pathlib.Path]:
    files: list[pathlib.Path] = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
        for name in filenames:
            if name in SKIP_NAMES or pathlib.Path(name).suffix in SKIP_SUFFIXES:
                continue
            path = pathlib.Path(dirpath) / name
            if path.is_symlink() or not path.is_file():
                continue
            files.append(path)
    return files


def listing(root: pathlib.Path, exclude_manifest: bool) -> list[str]:
    entries: list[tuple[str, str]] = []
    for path in shipped_files(root):
        relative = path.relative_to(root).as_posix()
        if exclude_manifest and relative == "MANIFEST.sha256":
            continue
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        entries.append((relative, f"{digest}  {relative}"))
    entries.sort(key=lambda item: item[0].encode("utf-8"))
    return [line for _, line in entries]


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    root = pathlib.Path(args[0] if args else ".").resolve()
    if not root.is_dir():
        print(f"not a directory: {root}", file=sys.stderr)
        return 2

    lines = listing(root, exclude_manifest="--exclude-manifest" in sys.argv)
    payload = "".join(line + "\n" for line in lines).encode("utf-8")
    digest = hashlib.sha256(payload).hexdigest()

    if "--list" in sys.argv:
        for line in lines:
            print(line)
        print()
    print(f"{digest}  {len(lines)} files")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
