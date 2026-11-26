#!/usr/bin/env python3
"""Live acceptance probe for the local ASR+MT stack, through the real origin.

Feeds the repository's synthetic 16 kHz fixtures through ``WSS /v1/conversation``
exactly as the app does (640-byte PCM frames, one turn per direction), and prints
what the broker actually emitted: ``asr.final`` and ``mt.final`` per turn, with the
latency of each stage. It never prints the bearer token or any header value.

    broker/.venv/bin/python broker/deploy/local_stack_probe.py \
        --origin https://your-host.tailnet.ts.net \
        --token-file ~/.config/hid-broker/broker-token.txt

Exit code 0 only when, for every direction:

* ``/v1/healthz`` names the local engines and reports both as ready;
* a wrong token is refused with ``auth.token_invalid`` (a *different* code than a
  missing one), so authentication is proven rather than assumed;
* the turn emits ``ready`` -> ``asr.final`` -> ``mt.final`` and **no** ``asr.partial``;
* the transcript and the translation are non-empty and in the expected language.

The audio is synthetic (Piper) and the texts are the recorded references; this is a
path proof, not a claim about human speech.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import ssl
import sys
import time
import urllib.error
import urllib.request
import uuid
import wave
from pathlib import Path
from typing import Any

try:
    import websockets
except ImportError:  # pragma: no cover
    sys.exit("needs the `websockets` package (broker venv: .venv/bin/python)")

FRAME_BYTES = 640
REPO = Path(__file__).resolve().parents[2]
FIXTURES = REPO / "broker" / "tests" / "fixtures" / "local"

#: Fixture -> (direction, expected substring in the translation)
CASES = {
    "hu_01_greeting": ("hu-de", "Hauptbahnhof"),
    "de_03_negation": ("de-hu", "kávé"),
}


def read_pcm(path: Path) -> bytes:
    """Read 16 kHz mono PCM16 and trim to whole 640-byte frames.

    The wire format is *exactly* 640 bytes per frame and the broker answers
    ``pcm.bad_frame`` for anything else (a client never sends a short frame: its
    frame buffer is that size). The recorded fixtures are not frame-aligned, so the
    last <20 ms tail is dropped here rather than sent as an invalid frame.
    """
    with wave.open(str(path), "rb") as handle:
        assert handle.getnchannels() == 1 and handle.getsampwidth() == 2, path
        assert handle.getframerate() == 16000, (path, handle.getframerate())
        raw = handle.readframes(handle.getnframes())
    usable = len(raw) - (len(raw) % FRAME_BYTES)
    return raw[:usable]


def http_get(url: str) -> tuple[int, dict[str, Any]]:
    request = urllib.request.Request(url, headers={"Accept": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return response.status, json.loads(response.read())
    except urllib.error.HTTPError as exc:
        body = exc.read() or b"{}"
        return exc.code, json.loads(body)


def http_post(url: str, body: dict[str, Any], token: str | None) -> tuple[int, dict[str, Any]]:
    headers = {"Content-Type": "application/json"}
    if token is not None:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, data=json.dumps(body).encode(), headers=headers,
                                     method="POST")
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return response.status, json.loads(response.read())
    except urllib.error.HTTPError as exc:
        return exc.code, json.loads(exc.read() or b"{}")


async def denial_code(ws_origin: str, token: str) -> tuple[int, str]:
    """Connect with a *wrong* token and report the HTTP status and error code."""
    import websockets.exceptions  # noqa: PLC0415

    try:
        async with websockets.connect(f"{ws_origin}/v1/conversation",
                                      additional_headers={"Authorization": f"Bearer {token}"},
                                      ssl=ssl.create_default_context(),
                                      open_timeout=15):
            return 101, "upgraded"
    except websockets.exceptions.InvalidStatus as exc:
        raw = exc.response.body or b"{}"
        try:
            return exc.response.status_code, json.loads(raw).get("code", "-")
        except json.JSONDecodeError:
            return exc.response.status_code, "-"


async def run_turn(ws_origin: str, token: str, direction: str, pcm: bytes) -> dict[str, Any]:
    """One manual-direction turn, mirroring the app's frame pacing."""
    async with websockets.connect(f"{ws_origin}/v1/conversation",
                                  additional_headers={"Authorization": f"Bearer {token}"},
                                  ssl=ssl.create_default_context(),
                                  open_timeout=15,
                                  max_size=2**20) as socket:
        turn = str(uuid.uuid4())
        await socket.send(json.dumps({"v": 1, "type": "start", "turnId": turn, "seq": 1,
                                      "direction": direction, "sampleRate": 16000,
                                      "format": "pcm_s16le", "channels": 1}))
        ready = json.loads(await asyncio.wait_for(socket.recv(), timeout=10))
        if ready.get("type") != "ready":
            return {"direction": direction, "error": "no ready frame", "frame": ready}

        started = time.perf_counter()
        # The client streams in real time; the probe sends without pacing, which is
        # the harsher case (a full buffer arrives while the broker is idle).
        for offset in range(0, len(pcm), FRAME_BYTES):
            await socket.send(pcm[offset:offset + FRAME_BYTES])
        await socket.send(json.dumps({"v": 1, "type": "end", "turnId": turn, "seq": 2,
                                      "reason": "stop"}))

        events: list[dict[str, Any]] = []
        asr_final = mt_final = None
        event: dict[str, Any] = {}
        deadline = time.perf_counter() + 20
        while time.perf_counter() < deadline:
            event = json.loads(await asyncio.wait_for(socket.recv(), timeout=20))
            events.append(event)
            if event.get("type") == "asr.final":
                asr_final = event
            if event.get("type") == "mt.final":
                mt_final = event
                break
            if event.get("type") == "error":
                break
        elapsed_ms = round((time.perf_counter() - started) * 1000)
        return {
            "direction": direction,
            "types": [event.get("type") for event in events],
            "partials": sum(1 for event in events if event.get("type") == "asr.partial"),
            "transcript": (asr_final or {}).get("text"),
            "translation": (mt_final or {}).get("text"),
            "engine": (mt_final or {}).get("engine"),
            "asr_latency_ms": (asr_final or {}).get("asrLatencyMs"),
            "mt_latency_ms": (mt_final or {}).get("mtLatencyMs"),
            "ready": {"providerMode": ready.get("providerMode"),
                      "asrFinalDeadlineMs": ready.get("asrFinalDeadlineMs"),
                      "mtDeadlineMs": ready.get("mtDeadlineMs")},
            "wall_ms": elapsed_ms,
            "error": (event.get("code") if events and events[-1].get("type") == "error" else None),
        }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--origin", required=True, help="e.g. https://your-host.tailnet.ts.net")
    parser.add_argument("--token-file",
                        default=str(Path.home() / ".config" / "hid-broker" / "broker-token.txt"))
    parser.add_argument("--fixtures", default=str(FIXTURES))
    parser.add_argument("--json-out", default=None)
    args = parser.parse_args()

    origin = args.origin.rstrip("/")
    ws_origin = origin.replace("https://", "wss://", 1)
    token = Path(args.token_file).read_text(encoding="utf-8").strip()
    report: dict[str, Any] = {"origin": origin, "checks": {}, "turns": [], "ok": True}

    def check(name: str, passed: bool, detail: Any = None) -> None:
        report["checks"][name] = {"pass": bool(passed), "detail": detail}
        report["ok"] = report["ok"] and bool(passed)
        print(f"[{'PASS' if passed else 'FAIL'}] {name}" + (f"  {detail}" if detail else ""))

    status, health = http_get(f"{origin}/v1/healthz")
    check("healthz.reachable", status == 200, status)
    providers = health.get("providers", {})
    check("healthz.local_providers",
          str(providers.get("asr", "")).startswith("local:")
          and str(providers.get("mt", "")).startswith("local:")
          and providers.get("tts") == "none", providers)
    check("healthz.local_ready", health.get("local", {}).get("asr", {}).get("ready") is True
          and health.get("local", {}).get("mt", {}).get("ready") is True, health.get("local"))
    check("healthz.deadline_is_advertised",
          health.get("deadlinesMs", {}).get("asrFinal") == 3000,
          health.get("deadlinesMs"))

    # Credential stages: missing, wrong, right. They must be *different* answers.
    status_missing, body_missing = http_post(f"{origin}/v1/translate",
                                             {"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                              "text": "szia"}, None)
    check("auth.missing_is_unauthorized",
          status_missing == 401 and body_missing.get("code") == "auth.unauthorized",
          [status_missing, body_missing.get("code")])
    status_wrong, body_wrong = http_post(f"{origin}/v1/translate",
                                         {"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                          "text": "szia"}, "definitely-not-the-token")
    check("auth.wrong_is_token_invalid",
          status_wrong == 401 and body_wrong.get("code") == "auth.token_invalid",
          [status_wrong, body_wrong.get("code")])

    ws_status, ws_code = asyncio.run(denial_code(ws_origin, "definitely-not-the-token"))
    check("wss.wrong_token_denied_before_upgrade",
          ws_status == 401 and ws_code == "auth.token_invalid", [ws_status, ws_code])

    # The real bearer, the real audio, both directions.
    fixtures = Path(args.fixtures)
    for name, (direction, expected) in CASES.items():
        pcm = read_pcm(fixtures / f"{name}.16k.wav")
        turn = asyncio.run(run_turn(ws_origin, token, direction, pcm))
        report["turns"].append({"fixture": name, **turn})
        print(json.dumps({"fixture": name, **turn}, ensure_ascii=False))
        check(f"turn.{name}.sequence",
              turn.get("types") == ["asr.final", "mt.final"], turn.get("types"))
        check(f"turn.{name}.no_partials", turn.get("partials") == 0, turn.get("partials"))
        check(f"turn.{name}.transcript_nonempty", bool(turn.get("transcript")))
        check(f"turn.{name}.translation_language",
              expected.lower() in str(turn.get("translation", "")).lower(),
              turn.get("translation"))
        check(f"turn.{name}.engine_is_local",
              str(turn.get("engine", "")).startswith("local:opus-mt-"), turn.get("engine"))
        check(f"turn.{name}.advertised_deadline",
              turn.get("ready", {}).get("asrFinalDeadlineMs") == 3000
              and turn.get("ready", {}).get("providerMode") == "local", turn.get("ready"))

    # Synthesis must be closed, with the code the client already understands.
    status, body = http_post(f"{origin}/v1/synthesize",
                             {"locale": "de-DE", "text": "Guten Tag"}, token)
    check("synthesize.closed_with_voice_unavailable",
          status == 422 and body.get("code") == "tts.voice_unavailable",
          [status, body.get("code")])

    if args.json_out:
        Path(args.json_out).write_text(json.dumps(report, indent=2, ensure_ascii=False))
    print(json.dumps({"ok": report["ok"]}, ensure_ascii=False))
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
