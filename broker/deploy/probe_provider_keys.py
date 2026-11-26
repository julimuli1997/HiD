"""Set or clear the two provider keys with **dummy** values, to prove wiring.

This exists for one question: does a key in `~/.config/hid-broker/env` actually
reach the provider registry? It writes fixed dummy strings (never a credential),
restarts nothing, and prints only field names and value lengths.

    broker/.venv/bin/python broker/deploy/probe_provider_keys.py --check   # report state
    broker/.venv/bin/python broker/deploy/probe_provider_keys.py --set     # dummy keys
    systemctl --user restart hid-broker
    curl -s http://127.0.0.1:8090/v1/healthz | jq '.providers'
    broker/.venv/bin/python broker/deploy/probe_provider_keys.py --clear   # back to empty
    systemctl --user restart hid-broker

`--set` overwrites whatever is in those two lines. Run it only on a host whose
keys are already empty or disposable, and keep a copy of the file if they are
not (`cp -p ~/.config/hid-broker/env /tmp/env.bak` is the wrong place for a real
key; use a 0600 backup outside the scratch dirs).
"""
from __future__ import annotations

import argparse
import os
import stat
import sys
import tempfile
from pathlib import Path

ENV_PATH = Path.home() / ".config" / "hid-broker" / "env"
KEYS = {
    "AZURE_SPEECH_KEY": "dummy-speech-key-wiring-probe-0001",
    "AZURE_TRANSLATOR_KEY": "dummy-translator-key-wiring-probe-0001",
}


def rewrite(mode: str) -> None:
    lines = ENV_PATH.read_text(encoding="utf-8").splitlines()
    seen: set[str] = set()
    out: list[str] = []
    for line in lines:
        name = line.split("=", 1)[0] if "=" in line else None
        if name in KEYS:
            seen.add(name)
            out.append(f"{name}={KEYS[name] if mode == 'set' else ''}")
        else:
            out.append(line)
    for name, value in KEYS.items():
        if name not in seen:
            out.append(f"{name}={value if mode == 'set' else ''}")
    fd, tmp = tempfile.mkstemp(dir=ENV_PATH.parent, prefix=".env.", text=True)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write("\n".join(out) + "\n")
        os.chmod(tmp, stat.S_IRUSR | stat.S_IWUSR)
        os.replace(tmp, ENV_PATH)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def report() -> None:
    for line in ENV_PATH.read_text(encoding="utf-8").splitlines():
        if "=" not in line or line.lstrip().startswith("#"):
            continue
        name, value = line.split("=", 1)
        print(f"{name}=<{len(value)} chars>{' EMPTY' if not value else ''}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--set", action="store_true", help="write the dummy values")
    group.add_argument("--clear", action="store_true", help="empty the two key lines")
    group.add_argument("--check", action="store_true", help="print names and lengths only")
    args = parser.parse_args()
    if not ENV_PATH.exists():
        print(f"missing: {ENV_PATH}", file=sys.stderr)
        return 1
    if not args.check:
        rewrite("set" if args.set else "clear")
        print(f"mode={'set' if args.set else 'clear'}")
    print(f"file={ENV_PATH} mode={ENV_PATH.stat().st_mode & 0o777:o}")
    report()
    return 0


if __name__ == "__main__":
    sys.exit(main())
