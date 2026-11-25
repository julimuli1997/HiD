#!/usr/bin/env python3
"""End-to-end probe for a running broker: TLS, credential, upgrade, turn machine.

    python3 ws_probe.py --origin https://your-host.tailnet.ts.net
    python3 ws_probe.py --origin http://127.0.0.1:8090 --token-file ~/.config/hid-broker/broker-token.txt

What a PASS means: the origin answers /v1/healthz, rejects a bad token with 401,
accepts the real token on the WSS upgrade, and the turn machine answers a schema-
valid `start` frame. The first `error` frame is reported verbatim -- in a host
without provider keys it is `cloud.not_configured`, which is the expected gate, not
a failure of this probe.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import pathlib
import ssl
import sys
import urllib.error
import urllib.request
import uuid

try:
    import websockets
    from websockets.exceptions import InvalidStatus
except ImportError:  # pragma: no cover
    sys.exit("needs the `websockets` package (broker venv: .venv/bin/python)")


def get_json(url: str, timeout: float = 10.0) -> tuple[int, dict]:
    request = urllib.request.Request(url, headers={"Accept": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, json.loads(response.read())
    except urllib.error.HTTPError as exc:
        return exc.code, json.loads(exc.read() or b"{}")


async def probe(origin: str, token: str, timeout: float) -> int:
    ws_origin = origin.replace("https://", "wss://").replace("http://", "ws://")
    ssl_context = ssl.create_default_context() if ws_origin.startswith("wss://") else None
    failures = 0

    status, health = get_json(f"{origin}/v1/healthz")
    print(f"healthz            {status} mode={health.get('mode')} "
          f"attest={health.get('auth', {}).get('attest')} providers={health.get('providers')}")
    if status != 200:
        failures += 1

    for label, headers in (("no token", {}),
                           ("wrong token", {"Authorization": f"Bearer {token}x"})):
        try:
            async with websockets.connect(f"{ws_origin}/v1/conversation",
                                          additional_headers=headers, ssl=ssl_context,
                                          open_timeout=timeout):
                print(f"upgrade/{label:<12} ACCEPTED -- should have been refused")
                failures += 1
        except InvalidStatus as exc:
            body = json.loads(exc.response.body or b"{}")
            print(f"upgrade/{label:<12} {exc.response.status_code} {body.get('code')}")
            if exc.response.status_code != 401:
                failures += 1
        except Exception as exc:  # noqa: BLE001
            print(f"upgrade/{label:<12} {type(exc).__name__}: {exc}")
            failures += 1

    try:
        async with websockets.connect(f"{ws_origin}/v1/conversation",
                                      additional_headers={"Authorization": f"Bearer {token}"},
                                      ssl=ssl_context, open_timeout=timeout) as socket:
            await socket.send(json.dumps({"v": 1, "type": "start", "turnId": str(uuid.uuid4()),
                                          "seq": 1, "direction": "hu-de", "sampleRate": 16000,
                                          "format": "pcm_s16le", "channels": 1}))
            first = json.loads(await asyncio.wait_for(socket.recv(), timeout))
            print(f"turn machine       first frame type={first.get('type')}"
                  + (f" code={first.get('code')}" if first.get("code") else ""))
            if first.get("type") not in ("ready",):
                failures += 1
            if first.get("type") == "ready":
                second = json.loads(await asyncio.wait_for(socket.recv(), timeout))
                print(f"provider gate      type={second.get('type')} code={second.get('code')}")
    except Exception as exc:  # noqa: BLE001
        print(f"turn machine       {type(exc).__name__}: {exc}")
        failures += 1

    print("RESULT", "PASS" if failures == 0 else f"FAIL ({failures})")
    return 1 if failures else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--origin", required=True, help="https://host or http://host:port")
    parser.add_argument("--token-file", default=str(pathlib.Path.home() /
                                                    ".config/hid-broker/broker-token.txt"))
    parser.add_argument("--token", default=None, help="overrides --token-file")
    parser.add_argument("--timeout", type=float, default=10.0)
    args = parser.parse_args()

    token = args.token or pathlib.Path(args.token_file).read_text().strip()
    return asyncio.run(probe(args.origin.rstrip("/"), token, args.timeout))


if __name__ == "__main__":
    raise SystemExit(main())
