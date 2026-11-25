#!/usr/bin/env python3
"""Generate the Swift half of the speech-v1 contract from the broker's own JSON.

The app must not hand-copy field names (bundle `docs/HANDOFF.md` §3.2): the error code
enum, the error registry table and the transport limits are generated from
`contracts/speech-v1.errors.json` and `contracts/speech-v1.events.json`, and a test
re-reads those files and fails if the Swift side drifts in either direction.

Usage:
    python3 tools/generate_contracts.py            # write Sources/HidCore/Generated/
    python3 tools/generate_contracts.py --check     # exit 1 if the files are stale
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CONTRACTS = ROOT / "contracts"
OUT = ROOT / "Sources" / "HidCore" / "Generated"

HEADER = """// GENERATED FILE — do not edit.
//
// Produced by tools/generate_contracts.py from the broker's own contract files:
//   {errors}  sha256 {errors_hash}
//   {events}  sha256 {events_hash}
//
// `ContractConformanceTests` re-reads those JSON files and fails if this file drifts in
// either direction (a code added here, a code added upstream, or a changed attribute).
"""

SWIFT_IDENT = {
    "internal.error": "internalError",
}


def ident(code: str) -> str:
    """`asr.partial` → `asrPartial`, `hu-de` → `huDe`, `direction_change` → `directionChange`."""
    if code in SWIFT_IDENT:
        return SWIFT_IDENT[code]
    words: list[str] = []
    for chunk in code.replace("-", "_").split("."):
        words.extend(part for part in chunk.split("_") if part)
    if not words:
        return code
    camel = words[0] + "".join(w[:1].upper() + w[1:] for w in words[1:])
    if camel == "internal":
        camel = "internalError"
    return camel


def swift_optional(value):
    return "nil" if value is None else str(value)


def swift_bool(value):
    return "true" if value else "false"


def generate(errors: dict, events: dict) -> tuple[str, str]:
    codes = errors["codes"]
    lines: list[str] = []
    lines.append(
        HEADER.format(
            errors="contracts/speech-v1.errors.json",
            errors_hash=sha(codes.__class__),  # replaced below
            events="contracts/speech-v1.events.json",
            events_hash="",
        )
    )
    return "", ""


def sha(obj) -> str:
    return obj


def build(errors_path: pathlib.Path, events_path: pathlib.Path) -> dict[str, str]:
    errors_bytes = errors_path.read_bytes()
    events_bytes = events_path.read_bytes()
    errors = json.loads(errors_bytes)
    events = json.loads(events_bytes)

    lines: list[str] = []
    lines.append(
        HEADER.format(
            errors="contracts/speech-v1.errors.json",
            errors_hash=hashlib.sha256(errors_bytes).hexdigest(),
            events="contracts/speech-v1.events.json",
            events_hash=hashlib.sha256(events_bytes).hexdigest(),
        ).rstrip()
    )
    lines.append("")
    lines.append("import Foundation")
    lines.append("")
    lines.append("/// Every stable error code the broker can emit (closed registry, contract v%s)." % errors.get("version", "?"))
    lines.append("public enum ErrorCode: String, Sendable, CaseIterable, Codable, Hashable {")
    for code in errors["codes"]:
        lines.append(f'    case {ident(code)} = "{code}"')
    lines.append("}")
    lines.append("")
    lines.append("/// One registry row: stage, transport mapping and retryability.")
    lines.append("public struct ErrorRegistryEntry: Sendable, Equatable {")
    lines.append("    public let stage: String")
    lines.append("    public let http: Int?")
    lines.append("    public let wsClose: Int?")
    lines.append("    public let retryable: Bool")
    lines.append("    public let message: String")
    lines.append("}")
    lines.append("")
    lines.append("public enum ErrorRegistry {")
    lines.append("    public static let byCode: [ErrorCode: ErrorRegistryEntry] = [")
    for code, row in errors["codes"].items():
        lines.append(
            "        .%s: ErrorRegistryEntry(stage: \"%s\", http: %s, wsClose: %s, retryable: %s, message: \"%s\"),"
            % (
                ident(code),
                row["stage"],
                swift_optional(row.get("http")),
                swift_optional(row.get("wsClose")),
                swift_bool(row["retryable"]),
                row["message"].replace('"', '\\"'),
            )
        )
    lines.append("    ]")
    lines.append("")
    lines.append("    public static func entry(for code: ErrorCode) -> ErrorRegistryEntry {")
    lines.append("        // Every case is present by construction (drift test).")
    lines.append("        byCode[code]!")
    lines.append("    }")
    lines.append("")
    lines.append("    public static var closeCodes: Set<Int> {")
    lines.append("        Set(byCode.values.compactMap(\\.wsClose))")
    lines.append("    }")
    lines.append("}")
    lines.append("")
    limits = events["transport"]["limits"]
    lines.append("/// Transport limits published as data by the wire contract.")
    lines.append("public enum WireLimits {")
    for key, value in limits.items():
        lines.append(f"    public static let {key} = {value}")
    lines.append("}")
    lines.append("")
    # Event names, so the codec cannot invent one.
    defs = events["$defs"]
    event_types = sorted(
        d["properties"]["type"]["const"]
        for name, d in defs.items()
        if name.startswith("server") and "properties" in d and "const" in d["properties"].get("type", {})
    )
    lines.append("/// Server event `type` values (from the wire schema).")
    lines.append("public enum WireEventType: String, Sendable, CaseIterable, Codable {")
    for value in event_types:
        lines.append(f'    case {ident(value)} = "{value}"')
    lines.append("}")
    lines.append("")
    directions = defs["direction"]["enum"]
    lines.append("/// Wire `direction` enum.")
    lines.append("public enum WireDirection: String, Sendable, CaseIterable, Codable {")
    for value in directions:
        lines.append(f'    case {ident(value)} = "{value}"')
    lines.append("}")
    lines.append("")
    end_reasons = defs["clientEnd"]["properties"]["reason"]["enum"]
    lines.append("/// `end` frame reasons.")
    lines.append("public enum WireEndReason: String, Sendable, CaseIterable, Codable {")
    for value in end_reasons:
        lines.append(f'    case {ident(value)} = "{value}"')
    lines.append("}")
    lines.append("")
    cancel_reasons = defs["clientCancel"]["properties"]["reason"]["enum"]
    lines.append("/// `cancel` frame reasons.")
    lines.append("public enum WireCancelReason: String, Sendable, CaseIterable, Codable {")
    for value in cancel_reasons:
        lines.append(f'    case {ident(value)} = "{value}"')
    lines.append("}")
    lines.append("")

    return {"ContractGenerated.swift": "\n".join(lines)}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    files = build(CONTRACTS / "speech-v1.errors.json", CONTRACTS / "speech-v1.events.json")
    OUT.mkdir(parents=True, exist_ok=True)
    stale = []
    for name, content in files.items():
        path = OUT / name
        if args.check:
            current = path.read_text() if path.exists() else ""
            if current != content:
                stale.append(name)
        else:
            path.write_text(content)
            print(f"wrote {path.relative_to(ROOT)}")
    if args.check:
        if stale:
            print("STALE: " + ", ".join(stale), file=sys.stderr)
            return 1
        print("generated contract sources are up to date")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
