"""Live acceptance probe for the personal broker (read-only).

Walks the credential hierarchy and the closed surfaces against a real origin and
prints the stage each request reached, because "not 200" alone can pass for the
wrong reason. Never prints the bearer token or any header value.

    broker/.venv/bin/python broker/deploy/acceptance_probe.py \
        --origin https://your-host.tailnet.ts.net \
        --token-file ~/.config/hid-broker/broker-token.txt

Exit code 0 only when every row matches. A `200 /v1/healthz` proves TLS, serve
and the service; it does **not** prove translation — with empty provider keys the
expected terminal state is `503 cloud.not_configured`.
"""
from __future__ import annotations

import argparse
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

TRANSLATE = {"sourceLocale": "hu-HU", "targetLocale": "de-DE", "text": "szia"}
CHALLENGE = {"installId": "inst-0000000001", "appVersion": "1.0",
             "bundleId": "com.hid.translator.Hid"}
SESSION = {"installId": "inst-0000000001", "challenge": "c" * 16,
           "proof": {"kind": "attest", "keyId": "k" * 16, "payloadB64": "AAAAAAAAAAA"}}


def call(origin: str, path: str, *, method: str = "GET", body: dict | None = None,
         token: str | None = None):
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Content-Type": "application/json"}
    if token is not None:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(f"{origin}{path}", data=data, headers=headers,
                                     method=method)
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read()


def code_of(raw: bytes) -> str:
    try:
        return str(json.loads(raw).get("code", "-"))
    except Exception:
        return "-"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--origin", required=True, help="e.g. https://your-host.tailnet.ts.net")
    parser.add_argument("--token-file", default=str(Path.home() / ".config" / "hid-broker"
                                                   / "broker-token.txt"))
    args = parser.parse_args()
    token = Path(args.token_file).read_text(encoding="utf-8").strip()
    origin = args.origin.rstrip("/")

    rows: list[tuple[str, bool, str]] = []

    def check(label: str, path: str, expect_status: int, expect_code: str, **kwargs) -> None:
        status, raw = call(origin, path, **kwargs)
        code = code_of(raw)
        ok = status == expect_status and (expect_code == "-" or code == expect_code)
        rows.append((label, ok, f"{status} {code} (expected {expect_status} {expect_code})"))

    check("GET /v1/healthz", "/v1/healthz", 200, "-")
    check("POST /v1/translate (no credential)", "/v1/translate", 401, "auth.unauthorized",
          method="POST", body=TRANSLATE)
    check("POST /v1/translate (wrong token)", "/v1/translate", 401, "auth.token_invalid",
          method="POST", body=TRANSLATE, token="wrong-token-000")
    check("POST /v1/translate (valid token -> provider gate)", "/v1/translate", 503,
          "cloud.not_configured", method="POST", body=TRANSLATE, token=token)
    check("POST /v1/session/challenge (closed)", "/v1/session/challenge", 503,
          "auth.attest_unavailable", method="POST", body=CHALLENGE)
    check("POST /v1/session (closed)", "/v1/session", 503, "auth.attest_unavailable",
          method="POST", body=SESSION)
    check("GET /openapi.json (not published)", "/openapi.json", 404, "-")
    check("POST /v1/translate/ (no slash redirect)", "/v1/translate/", 404, "-",
          method="POST", body=TRANSLATE)
    check("GET /v1/nope (unknown path)", "/v1/nope", 404, "-")

    width = max(len(row[0]) for row in rows)
    for label, ok, detail in rows:
        print(f"{'ok  ' if ok else 'FAIL'} {label:<{width}}  {detail}")
    failures = sum(1 for row in rows if not row[1])
    print("RESULT", "PASS" if not failures else f"FAIL ({failures})")
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
