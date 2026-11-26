#!/usr/bin/env python3
"""Generate `Sources/HidCore/CopyDeckTable.swift` from the two normative documents.

Why a generator: the copy deck is a *closed* inventory and every string has to be byte-exact
(U+2019, U+2026, U+00B7, `%@` placeholders, deliberate line breaks). Transcribing ~200 rows by
hand is how a deck drifts from its spec. This script reads the shipped documents and emits one
Swift table; `--check` fails when the tree and the documents disagree.

Sources (both vendored in this tree, both pinned by digest in `MANIFEST.sha256`):

* `docs/translation-ux-spec.md` v1.1.1 — §17.1, §17.2, §17.4, §17.5 (English chrome) and
  §17.6 (paired HU/DE surfaces). §17.3 is the reserve and is not rendered, so it is not
  generated into the shipping table.
* `docs/specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md` — §10.2 (English additions), §10.3
  (paired), §10.4 (accessibility).

Delta rules applied here, not invented:

* §10.1: three character-only edits (ASCII `'` → U+2019) in `banner.offline.title`,
  `banner.pair.title`, `banner.pair.body`; `infoPlist.micUsage` narrowed; `privacy.storage.body`
  superseded (dropped — it must not ship).
* §10.8: `dock.caption.combined` is tombstoned by the caption join rule and is dropped.
* Rows that are patterns rather than a single string (`card.playTarget`, `dock.elapsed`,
  `dock.caption.combined`) are not table entries; their text is composed in code from the
  deck's own fragments and the turn's direction.

Anything the delta does not name is left verbatim, including the base rows whose ASCII
apostrophes the delta did not list as edits — see the handoff's residual observations.
"""

from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
BASE_SPEC = ROOT / "docs" / "translation-ux-spec.md"
DELTA = ROOT / "docs" / "specs" / "HID-UX-BROKER-CONSENT-DELTA-v1.2.md"
# The local-provider delta: removes the third-party processor names and the `T02a` cloud-play
# rows once the engines are local (`ADR-003` §11.1, audit `t_73f156fd` QCD-105).
LOCAL_DELTA = ROOT / "docs" / "specs" / "HID-UX-LOCAL-PROVIDER-DELTA-v1.3.md"
OUTPUT = ROOT / "Sources" / "HidCore" / "CopyDeckTable.swift"

# §10.1 — the three character-only edits.
TYPOGRAPHIC_EDITS = ("banner.offline.title", "banner.pair.title", "banner.pair.body")

# §11.1 of the local-provider delta — rows that only ever rendered the removed cloud control.
# Dropped, never aliased: a `CopyKey` that resolves to nothing fails a test.
LOCAL_DROP = (
    "card.playCloudVoice",
    "a11y.label.playCloud",
    "a11y.hint.playCloud",
    "a11y.announce.playingCloud",
)

# §10.1 — superseded base string: must not ship, must not be aliased.
DROP = {
    "privacy.storage.body",   # superseded by privacy.storage.turns (§3.7)
    "dock.caption.combined",  # replaced by the §10.5 join rule
    "card.playTarget",        # a pattern ("Play German translation / Play Hungarian translation")
    "dock.elapsed",           # a format ("m:ss"), not a string
}

# Base §17.6 lists its paired rows by *surface name*, not by key. These are the key
# assignments for this tree (a naming decision, not new copy). The base rationale body is
# **not** here on purpose: delta §4.1 narrows `mic.rationale.body`, so the base sentence
# ("… a fordítási szolgáltatás dolgozza fel." / "… wird vom Übersetzungsdienst verarbeitet.")
# must not ship — it makes a processing claim at the permission moment.
BASE_PAIRED_KEYS = {
    "Empty state — A row": "paired.empty.row",
    "Empty state caption": "paired.empty.caption",
    "Microphone denied": "paired.micDenied",
    "Microphone restricted": "paired.micRestricted",
    "Offline, no pack": "paired.offline",
    "Offline, typed available": "paired.offlineTyped",
    "Pair unavailable": "paired.pairUnavailable",
    "Clear confirmation": "paired.clearConfirmation",
}

# Rows whose cell is prose about a format, not copy.
FORMAT_CELL = re.compile(r"^`[^`]+`\s*\(")


def _strip_backticks(cell: str) -> str:
    cell = cell.strip()
    if len(cell) >= 2 and cell.startswith("`") and cell.endswith("`"):
        return cell[1:-1]
    return cell


def _unescape_markdown(cell: str) -> str:
    return cell.replace("\\|", "|").strip()


def _row_cells(line: str) -> list[str]:
    inner = line.strip()
    if inner.startswith("|"):
        inner = inner[1:]
    if inner.endswith("|"):
        inner = inner[:-1]
    return [_unescape_markdown(part) for part in inner.split(" | ")]


def section(text: str, start_heading: str, stop_headings: tuple[str, ...]) -> str:
    lines = text.splitlines()
    start = None
    for index, line in enumerate(lines):
        if line.strip().startswith(start_heading):
            start = index + 1
            break
    if start is None:
        raise SystemExit(f"heading not found: {start_heading}")
    end = len(lines)
    for index in range(start, len(lines)):
        if any(lines[index].strip().startswith(stop) for stop in stop_headings):
            end = index
            break
    return "\n".join(lines[start:end])


def parse_key_string(table: str) -> list[tuple[str, str]]:
    """`| `key` | string | … |` rows: key plus every cell after it is ignored."""
    rows: list[tuple[str, str]] = []
    for line in table.splitlines():
        line = line.strip()
        if not line.startswith("| `"):
            continue
        cells = _row_cells(line)
        if len(cells) < 2:
            continue
        key = _strip_backticks(cells[0])
        value = _strip_backticks(cells[1])
        if not key or not value:
            continue
        if FORMAT_CELL.match(cells[1].strip()):
            continue
        rows.append((key, value))
    return rows


def parse_paired(table: str) -> list[tuple[str, str, str]]:
    rows: list[tuple[str, str, str]] = []
    for line in table.splitlines():
        line = line.strip()
        if not line.startswith("|"):
            continue
        cells = _row_cells(line)
        if len(cells) < 3:
            continue
        if cells[0].strip() in ("Surface", "Key set", "Key") or set(cells[0]) <= {"-", ":", " "}:
            continue
        key = _strip_backticks(cells[0])
        hu = _strip_backticks(cells[1])
        de = _strip_backticks(cells[2])
        if not key or not hu or not de:
            continue
        rows.append((key, hu, de))
    return rows


def swift_literal(text: str) -> str:
    out = []
    for char in text:
        if char == "\\":
            out.append("\\\\")
        elif char == '"':
            out.append('\\"')
        elif char == "\n":
            out.append("\\n")
        elif char == "\t":
            out.append("\\t")
        else:
            out.append(char)
    return '"' + "".join(out) + '"'


def normalise(value: str) -> str:
    # "⏎" marks a deliberate line break in the base deck.
    value = re.sub(r"\s*⏎\s*", "\n", value)
    return value


def build() -> tuple[dict[str, str], dict[str, tuple[str, str]]]:
    base_text = BASE_SPEC.read_text(encoding="utf-8")
    english: dict[str, str] = {}
    for heading, stops in (
        ("### 17.1", ("### 17.2",)),
        ("### 17.2", ("### 17.3",)),
        ("### 17.4", ("### 17.5",)),
        ("### 17.5", ("### 17.6",)),
    ):
        for key, value in parse_key_string(section(base_text, heading, stops)):
            english[key] = normalise(value)

    base_paired: dict[str, tuple[str, str]] = {}
    for label, hu, de in parse_paired(section(base_text, "### 17.6", ("### 17.7",))):
        key = BASE_PAIRED_KEYS.get(label)
        if key:
            base_paired[key] = (hu, de)

    delta_text = DELTA.read_text(encoding="utf-8")
    delta_english: dict[str, str] = {}
    for heading, stops in (
        ("### 10.2", ("### 10.3",)),
        ("### 10.4", ("### 10.5",)),
    ):
        for key, value in parse_key_string(section(delta_text, heading, stops)):
            delta_english[key] = value

    delta_paired: dict[str, tuple[str, str]] = {}
    for key, hu, de in parse_paired(section(delta_text, "### 10.3", ("### 10.4",))):
        delta_paired[key] = (hu, de)

    local_text = LOCAL_DELTA.read_text(encoding="utf-8")
    local_english: dict[str, str] = {}
    for key, value in parse_key_string(section(local_text, "### 11.2", ("### 11.3",))):
        local_english[key] = value

    local_paired: dict[str, tuple[str, str]] = {}
    for key, hu, de in parse_paired(section(local_text, "### 11.3", ("### 11.4",))):
        local_paired[key] = (hu, de)

    # Delta rows win over base rows for the same key (they are the later, approved clause).
    merged = dict(english)
    merged.update(delta_english)
    merged.update(local_english)

    for key in TYPOGRAPHIC_EDITS:
        merged[key] = merged[key].replace("'", "\u2019")
    for key in DROP:
        merged.pop(key, None)
    for key in LOCAL_DROP:
        merged.pop(key, None)

    paired = dict(base_paired)
    paired.update(delta_paired)
    paired.update(local_paired)
    for key in LOCAL_DROP:
        paired.pop(key, None)
    return merged, paired


def render(english: dict[str, str], paired: dict[str, tuple[str, str]]) -> str:
    lines = [
        "// Generated by tools/generate_copy_deck.py — do not edit by hand.",
        "//",
        "// Sources: docs/translation-ux-spec.md v1.1.1 §17.1/§17.2/§17.4/§17.5 (English chrome,",
        "// §17.6 paired), docs/specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md §10.2/§10.3/§10.4 and",
        "// docs/specs/HID-UX-LOCAL-PROVIDER-DELTA-v1.3.md §11.1–§11.3, with the v1.2 §10.1",
        "// supersessions applied. `swift test` proves every `CopyKey` resolves through these",
        "// tables; `generate_copy_deck.py --check` proves the tables are still what the documents",
        "// say.",
        "import Foundation",
        "",
        "public enum CopyDeckTable {",
        "    /// English chrome plus the accessibility deck. Chrome is English (base §17, delta §10).",
        "    public static let english: [String: String] = [",
    ]
    for key in sorted(english):
        lines.append(f"        {swift_literal(key)}: {swift_literal(english[key])},")
    lines += [
        "    ]",
        "",
        "    /// The only Hungarian and German that ships: one element per language, HU first.",
        "    public static let paired: [String: (hu: String, de: String)] = [",
    ]
    for key in sorted(paired):
        hu, de = paired[key]
        lines.append(f"        {swift_literal(key)}: (hu: {swift_literal(hu)}, de: {swift_literal(de)}),")
    lines += [
        "    ]",
        "}",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    english, paired = build()
    rendered = render(english, paired)
    if "--check" in sys.argv:
        current = OUTPUT.read_text(encoding="utf-8") if OUTPUT.exists() else ""
        if current != rendered:
            print(f"copy deck drift: {OUTPUT.relative_to(ROOT)} is not what the documents say")
            print(f"  document keys: {len(english)} english, {len(paired)} paired")
            return 1
        print(f"copy deck up to date ({len(english)} English, {len(paired)} paired)")
        return 0
    OUTPUT.write_text(rendered, encoding="utf-8")
    print(f"wrote {OUTPUT.relative_to(ROOT)}: {len(english)} English, {len(paired)} paired")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
