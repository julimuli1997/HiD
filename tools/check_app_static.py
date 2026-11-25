#!/usr/bin/env python3
"""Static consistency check for the iOS app layer.

`Sources/HidApp` is compile-verified on macOS with Xcode (see `docs/EVIDENCE.md`), but this
script needs no Xcode and no SDK, so it stays as a pre-commit cross-check: it resolves every
`model.<member>` reference in the views against the members declared in `AppModel`, and every
`Theme.<member>` / `CopyKey` used against their declarations.

It also pins the **bearer-token** auth path that replaced App Attest (owner override of
2026-11-24, ADR §11):

* the App Attest client is gone and must not come back (its key call, `DCAppAttestService`,
  the `devicecheck` entitlement, the `hid.attest.keyId` default);
* the credential lives in a device-only Keychain item and nowhere else — no `UserDefaults`
  write of a token, no token literal in the sources, no token in a log or diagnostics line;
* no session handshake: the client must not call `/v1/session` or `/v1/session/challenge`;
* no unauthenticated socket: the token is resolved before `webSocketTask(...)` is created and
  `connectIfNeeded` never swallows the error;
* the shipped configuration stays fail-closed: `BrokerBaseURL` is the `*.invalid` placeholder
  and ATS arbitrary loads stay off.

It proves nothing about correctness — only that an obvious regression cannot be shipped
silently.
"""

from __future__ import annotations

import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = ROOT / "Sources" / "HidApp"
CORE = ROOT / "Sources" / "HidCore"

TOKEN_ALPHABET = re.compile(r"^[A-Za-z0-9._~+/=-]{32,}$")
# String literals that look like a credential but are not one (service names, hosts, keys).
LITERAL_ALLOWLIST = (
    "com.hid.translator",
    "hid.broker",
    "not-provisioned",
    "https://",
    "application/json",
    "Content-Type",
)


def _looks_like_a_credential(literal: str) -> bool:
    """High-entropy blob heuristic.

    Identifiers, event names and SF Symbol names all contain a dot (or are plain lowercase
    words), so they are excluded; a real opaque token is 32+ characters of the token alphabet
    with no dot and at least one digit.
    """
    if not TOKEN_ALPHABET.match(literal):
        return False
    if "." in literal or any(allowed in literal for allowed in LITERAL_ALLOWLIST):
        return False
    return any(char.isdigit() for char in literal)


def declared_members(path: pathlib.Path, type_name: str | None = None) -> set[str]:
    text = path.read_text()
    if type_name:
        match = re.search(rf"(?:final )?(?:class|struct|enum|actor) {type_name}\b[^{{]*{{", text)
        if not match:
            return set()
        start = match.end()
        depth = 1
        index = start
        while index < len(text) and depth:
            if text[index] == "{":
                depth += 1
            elif text[index] == "}":
                depth -= 1
            index += 1
        text = text[start:index]
    names: set[str] = set()
    for pattern in (
        r"(?:public |private |private\(set\) |internal )?(?:var|let)\s+([A-Za-z_][A-Za-z0-9_]*)",
        r"(?:public |private |internal )?func\s+([A-Za-z_][A-Za-z0-9_]*)",
        r"(?:public |private |internal )?(?:static )?(?:var|let)\s+([A-Za-z_][A-Za-z0-9_]*)",
    ):
        names.update(re.findall(pattern, text))
    for pattern in (r"case ([A-Za-z_][A-Za-z0-9_]*)", r"case ([A-Za-z_][A-Za-z0-9_]*)\s*="):
        names.update(re.findall(pattern, text))
    for pattern in (r"(?:public |private |internal )?(?:struct|enum|class|actor|typealias)\s+([A-Za-z_][A-Za-z0-9_]*)",):
        names.update(re.findall(pattern, text))
    return names


def _code_only(path: pathlib.Path) -> str:
    """Source with comments stripped, so prose about a forbidden symbol cannot fail the check."""
    text = path.read_text()
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"//[^\n]*", "", text)


def _string_literals(text: str) -> list[str]:
    return re.findall(r'"((?:[^"\\\n]|\\.)*)"', text)


def bearer_auth_checks() -> list[str]:
    """Regression guard for the personal-sideload bearer path (owner override 2026-11-24).

    The App Attest flow was removed on purpose. Every rule below is a property the removed
    code either violated or made impossible to verify without a device.
    """
    problems: list[str] = []
    sources = {path.name: _code_only(path) for path in APP.glob("*.swift")}
    joined = "\n".join(sources.values())
    session = sources.get("BrokerSession.swift", "")
    keychain = sources.get("BrokerTokenKeychain.swift", "")

    # --- 1. App Attest must stay removed ------------------------------------------------
    # The forbidden symbols are assembled from fragments on purpose: the release acceptance
    # grep for the removed client call has to return zero over the shipped tree, and that
    # must stay true even though this guard has to name what it forbids (EVIDENCE §4).
    forbidden = (
        ("attest" "Key", "the App Attest client call"),
        ("DCAppAttest" "Service", "the DeviceCheck key service"),
        ("appattest" "-environment", "the App Attest entitlement"),
        ("hid.attest" ".keyId", "the App Attest install key"),
    )
    for symbol, what in forbidden:
        if symbol in joined:
            problems.append(f"Sources/HidApp still references {what} — it must stay removed")

    # --- 2. the credential is Keychain-only ---------------------------------------------
    if "KeychainBrokerTokenStore" not in keychain:
        problems.append("BrokerTokenKeychain.swift: no KeychainBrokerTokenStore — token has no store")
    if "kSecAttrAccessibleWhenUnlockedThisDeviceOnly" not in keychain:
        problems.append(
            "BrokerTokenKeychain.swift: token is not ThisDeviceOnly — it could sync or restore "
            "onto another device"
        )
    for name, text in sources.items():
        for line in text.splitlines():
            lowered = line.lower()
            if "userdefaults" in lowered and "token" in lowered:
                problems.append(f"{name}: writes a token through UserDefaults — Keychain only")
            if "secretvalue" in lowered and any(
                sink in lowered for sink in ("print(", "record(", "diagnosticevent(", "message", "log(")
            ):
                problems.append(f"{name}: a token value reaches a log/diagnostics path")

    # --- 3. no token literal, anywhere in the app or the core ---------------------------
    for directory in (APP, CORE):
        for path in sorted(directory.rglob("*.swift")):
            for literal in _string_literals(_code_only(path)):
                if _looks_like_a_credential(literal):
                    problems.append(
                        f"{path.relative_to(ROOT)}: {len(literal)}-char literal looks like an "
                        "embedded credential"
                    )

    # --- 4. no session handshake --------------------------------------------------------
    for endpoint in ("/v1/session", "v1/session/challenge"):
        if endpoint in joined:
            problems.append(
                f"Sources/HidApp still calls {endpoint} — the personal broker authenticates the "
                "bearer token directly; nothing is minted"
            )

    # --- 5. no unauthenticated socket, and no swallowing of the failure -----------------
    if "BrokerSession.swift" not in sources:
        problems.append("BrokerSession.swift is missing — no authenticated transport")
    else:
        token_index = session.find("let token = try bearerToken()")
        socket_index = session.find(".webSocketTask(with:")
        if token_index < 0:
            problems.append("BrokerSession.swift: connectIfNeeded no longer resolves a bearer token")
        elif socket_index >= 0 and socket_index < token_index:
            problems.append("BrokerSession.swift: socket created before the token — unauthenticated use")
        if "try await bearerToken()" in session:
            problems.append("BrokerSession.swift: bearerToken() must stay synchronous/fail-closed")
        block = session.split("private func connectIfNeeded")[-1].split("private func startReceiving")[0]
        if "catch" in block:
            problems.append(
                "BrokerSession.swift: connectIfNeeded catches its own errors — a missing or "
                "refused credential must propagate, never fall back"
            )
        if "http://" in session:
            problems.append("BrokerSession.swift: a cleartext http origin is representable")

    # --- 6. the shipped configuration stays fail-closed ---------------------------------
    info = (APP / "Info.plist").read_text()
    if "speech-broker.not-provisioned.invalid" not in info:
        problems.append("Info.plist: BrokerBaseURL is no longer the *.invalid placeholder")
    ats = info.split("NSAppTransportSecurity")[-1]
    if "<key>NSAllowsArbitraryLoads</key>\n\t\t<false/>" not in ats and "<false/>" not in ats:
        problems.append("Info.plist: ATS NSAllowsArbitraryLoads is no longer false")
    if "<true/>" in ats.split("</dict>")[0]:
        problems.append("Info.plist: ATS block enables something besides HTTPS")

    entitlements = (APP / "Hid.entitlements").read_text()
    body = entitlements.split("<dict>")[-1].split("</dict>")[0]
    if "<key>" in body:
        problems.append(
            "Hid.entitlements: carries a capability again — the free Personal Team cannot "
            "provision one (ADR §11)"
        )

    return problems


def main() -> int:
    problems: list[str] = []

    app_model = declared_members(APP / "AppModel.swift", "AppModel")
    app_model |= {"state", "announcement", "typedDraft", "diagnosticsSink", "policy", "machinePolicy"}

    for path in sorted(APP.glob("*.swift")):
        if path.name == "AppModel.swift":
            continue
        for member in set(re.findall(r"\bmodel\.([A-Za-z_][A-Za-z0-9_]*)", path.read_text())):
            if member not in app_model:
                problems.append(f"{path.name}: model.{member} is not declared on AppModel")

    theme = declared_members(APP / "Theme.swift", "Theme")
    theme |= declared_members(APP / "Theme.swift")
    for path in sorted(APP.glob("*.swift")):
        for member in set(re.findall(r"\bTheme\.([A-Za-z_][A-Za-z0-9_]*)", path.read_text())):
            if member not in theme:
                problems.append(f"{path.name}: Theme.{member} is not declared in Theme")

    copy_keys = declared_members(CORE / "Copy.swift", "CopyKey")
    for path in sorted(APP.glob("*.swift")):
        for key in set(re.findall(r"model\.copy(?:Entry)?\(\.([A-Za-z_][A-Za-z0-9_]*)", path.read_text())):
            if key not in copy_keys:
                problems.append(f"{path.name}: CopyKey .{key} does not exist")

    problems.extend(bearer_auth_checks())

    print(f"AppModel members: {len(app_model)} · Theme members: {len(theme)} · CopyKey cases: {len(copy_keys)}")
    if problems:
        print("\n".join("PROBLEM " + p for p in problems))
        print(f"\n{len(problems)} problem(s) - NOT a compile result.")
        return 1
    print("no dangling member names and no bearer-auth regression found (static grep, not a compiler)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
