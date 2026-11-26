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
import shutil
import sys
import tempfile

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


def _balanced_block(text: str, marker: str) -> str | None:
    """The `{ ... }` body that follows `marker`, brace-matched."""
    index = text.find(marker)
    if index < 0:
        return None
    start = text.find("{", index)
    if start < 0:
        return None
    depth = 0
    for position in range(start, len(text)):
        if text[position] == "{":
            depth += 1
        elif text[position] == "}":
            depth -= 1
            if depth == 0:
                return text[start:position + 1]
    return None


def microphone_row_checks(app: pathlib.Path | None = None) -> list[str]:
    """The SET-1 `Microphone access` row must route by permission state.

    Owner device report on 1.1 (3): the row opened the app's iOS Settings page for **every**
    non-`granted` state. For `.undetermined` that page has no Microphone entry at all — iOS only
    lists a permission the app has already requested — so the route was a dead end and the
    microphone could not be enabled. Base §10's "opens iOS Settings when the status is Off" was
    written for a permission iOS already knows about; `undetermined` is "never asked", not "Off".

    Rules below are structural, not message-matching: the row is a named view, the policy is
    consulted inside it, every one of the four states has its own arm, and the one
    `openIOSSettings()` call sits inside the `.openSystemSettings` arm only.
    """
    app = app or APP
    path = app / "SettingsView.swift"
    if not path.is_file():
        return ["SettingsView.swift is missing — the SET-1 microphone row cannot be checked"]
    text = _code_only(path)
    problems: list[str] = []

    row = _balanced_block(text, "private var micAccessRow")
    if row is None:
        return ["SettingsView.swift: no `micAccessRow` — the Microphone access row is not a named, "
                "state-routed view"]

    if "MicrophoneRowPolicy.action(for:" not in row:
        problems.append("SettingsView.swift: `micAccessRow` does not consult MicrophoneRowPolicy — "
                        "the row cannot tell `undetermined` (never asked) from `denied` (Off)")

    arms = {
        ".requestPermission": "presentRationale",
        ".openSystemSettings": "openIOSSettings()",
        ".explainRestriction": "restricted",
        ".statusOnly": "status",
    }
    for state_case in arms:
        if f"case {state_case}" not in row:
            problems.append(f"SettingsView.swift: `micAccessRow` has no `{state_case}` arm — that "
                            f"permission state has no defined action")

    if "case .requestPermission" in row and "presentMicrophoneRationale" not in row \
            and "showMicRationale = true" not in row:
        problems.append("SettingsView.swift: the `.requestPermission` arm presents no rationale — "
                        "nothing can raise the system prompt")

    calls = [match.start() for match in re.finditer(r"openIOSSettings\(\)", row)]
    if len(calls) != 1:
        problems.append(f"SettingsView.swift: `micAccessRow` calls openIOSSettings() {len(calls)}× "
                        "— exactly one call, inside the `.openSystemSettings` arm, is allowed")
    elif "case .openSystemSettings" in row:
        denied_at = row.index("case .openSystemSettings")
        later_arms = [row.index(f"case {name}") for name in (".requestPermission", ".explainRestriction",
                                                             ".statusOnly") if f"case {name}" in row]
        arm_end = min([offset for offset in later_arms if offset > denied_at], default=len(row))
        if not denied_at < calls[0] < arm_end:
            problems.append("SettingsView.swift: openIOSSettings() is reachable outside the "
                            "`.openSystemSettings` arm — a never-requested permission would be sent "
                            "to a Settings page that has no microphone toggle")

    if "micAccessRow" not in text.split("settingsSectionMicrophone")[0].rsplit("Section", 1)[-1]:
        problems.append("SettingsView.swift: the Microphone access section no longer renders "
                        "`micAccessRow`")

    if ".sheet(isPresented: $showMicRationale)" not in text:
        problems.append("SettingsView.swift: no rationale sheet is bound to the row — `P1` can only "
                        "be reached from the dock, which `B01` disables on a fresh install")
    elif "RationaleSheet(model: model)" not in text:
        problems.append("SettingsView.swift: the row's sheet does not present RationaleSheet")

    restricted = _balanced_block(text, "private var restrictedExplanation")
    if restricted is None:
        problems.append("SettingsView.swift: no `restrictedExplanation` — `restricted` has no safe "
                        "explanation surface")
    else:
        for key in ("bannerMicRestrictedTitle", "bannerMicRestrictedBody", ".micRestricted"):
            if key not in restricted:
                problems.append(f"SettingsView.swift: `restrictedExplanation` does not reuse the "
                                f"approved `{key}` row")
        if "requestSystemPermissionNow" in restricted or "requestPermission" in restricted:
            problems.append("SettingsView.swift: the restricted explanation asks for the "
                            "microphone — a device policy cannot be overridden and iOS will not prompt")
        if "openIOSSettings" in restricted:
            problems.append("SettingsView.swift: the restricted explanation opens iOS Settings, "
                            "which cannot grant a device policy")

    return problems


def _enum_cases(path: pathlib.Path, enum_name: str) -> list[str]:
    """The `case` names declared directly in one enum body."""
    block = _balanced_block(_code_only(path), f"enum {enum_name}")
    if block is None:
        return []
    return re.findall(r"\bcase\s+([A-Za-z_][A-Za-z0-9_]*)", block)


def banner_dispatch_checks(app: pathlib.Path | None = None,
                           core: pathlib.Path | None = None) -> list[str]:
    """Every banner action must have a destination the app actually executes.

    Owner device report on 1.1 (3): the front page's `Open Settings` did nothing. The reason was in
    this layer — `BannerView.perform` switched over `CopyKey` and handled six keys with a silent
    `default: break`, while `B01`/`B02`/`B05c` ship `action.openAppSettings`. A second, quieter
    defect sat next to it: `action.openSettings` ("Open iOS Settings") was routed to the *in-app*
    screen, because the two keys shared one arm.

    The mapping now lives in `HidCore.BannerActionDispatch`, where unit tests cover every banner and
    every action key. These rules keep the app layer from re-introducing a table of its own: it must
    route through that table, its switch must be exhaustive, and it must not have a `default`.
    """
    app = app or APP
    core = core or CORE
    problems: list[str] = []

    dispatch = core / "BannerDispatch.swift"
    dock = app / "DockView.swift"
    if not dispatch.is_file():
        problems.append("HidCore/BannerDispatch.swift is missing — banner actions have no tested "
                        "destination table")
        return problems
    if not dock.is_file():
        return ["DockView.swift is missing — the banner slot cannot be checked"]

    text = _code_only(dock)

    if "BannerActionDispatch.intent(forBanner:" not in text:
        problems.append("DockView.swift: the banner action is not routed through "
                        "BannerActionDispatch — the app would use an untested mapping")

    if re.search(r"switch\s+key\s*\{", text):
        problems.append("DockView.swift: a `switch key { … }` over CopyKey is back — that is the "
                        "shape whose silent `default: break` made B01's Open Settings do nothing")

    execute = _balanced_block(text, "private func execute(")
    if execute is None:
        problems.append("DockView.swift: no `execute(_ intent: BannerIntent)` — there is no "
                        "exhaustive switch over the intent vocabulary")
    else:
        if re.search(r"\bdefault\s*:", execute):
            problems.append("DockView.swift: the intent switch has a `default:` — an unhandled "
                            "destination must fail to compile, not silently do nothing")
        for name in _enum_cases(dispatch, "BannerIntent"):
            if f"case .{name}" not in execute:
                problems.append(f"DockView.swift: the intent switch has no `case .{name}` arm — that "
                                f"destination is unreachable from a banner")

    if "model.openIOSSettings()" not in text:
        problems.append("DockView.swift: nothing opens iOS Settings — `Open iOS Settings` would "
                        "land in the app instead of the page that can toggle the permission")

    return problems


def settings_persistence_checks(app: pathlib.Path | None = None,
                                core: pathlib.Path | None = None) -> list[str]:
    """The launch must read the durable settings, the switch must write them, and no view may.

    Owner device report on 1.1 (3): settings do not survive close/reopen. `HidApp` builds a fresh
    `AppModel`, `AppModel.init` builds a fresh `AppState`, and the shipped `start()` only re-read the
    microphone, the Keychain item and the local capability — nothing durable carried `autoplay`.
    """
    app = app or APP
    core = core or CORE
    problems: list[str] = []

    model_path = app / "AppModel.swift"
    machine_path = core / "ConversationMachine.swift"
    store_path = app / "SettingsStore.swift"
    for path in (model_path, machine_path, store_path):
        if not path.is_file():
            problems.append(f"{path.name} is missing — durable settings cannot be checked")
    if problems:
        return problems

    model = _code_only(model_path)
    machine = _code_only(machine_path)

    start = _balanced_block(model, "func start()")
    if start is None or "restoreDurableSettings()" not in start:
        problems.append("AppModel.swift: `start()` does not restore durable settings — a relaunch "
                        "still builds a fresh AppState and the owner's preferences vanish")

    restore = _balanced_block(model, "private func restoreDurableSettings()")
    if restore is None or "SettingsPersistence.restore(into: &state, from: settings)" not in restore:
        problems.append("AppModel.swift: no launch read of the injected store — the restore must go "
                        "through `settings`, not through a second store instance")

    if "case .persistSettings" not in model:
        problems.append("AppModel.swift: `.persistSettings` is not performed — the reducer asks for "
                        "a durable write that nothing executes")
    elif "SettingsPersistence.persist(state, to: settings)" not in model:
        problems.append("AppModel.swift: `.persistSettings` does not write the injected store")

    if "return [.persistSettings]" not in machine:
        problems.append("ConversationMachine.swift: `.setAutoplay` does not emit `.persistSettings` "
                        "— the switch would still live only in memory")

    store = _code_only(store_path)
    if "DurableSettingsStore" not in store:
        problems.append("SettingsStore.swift: no DurableSettingsStore implementation")
    if "UserDefaults" in store:
        problems.append("SettingsStore.swift: durable settings must not use UserDefaults — that is "
                        "the keyspace the credential path is forbidden to touch")

    for path in sorted(app.glob("*View.swift")):
        text = _code_only(path)
        if "SettingsPersistence" in text:
            problems.append(f"{path.name}: a view touches SettingsPersistence — only AppModel may "
                            f"read or write the durable file")

    return problems


def local_provider_checks(app: pathlib.Path | None = None,
                          core: pathlib.Path | None = None) -> list[str]:
    """There is no cloud TTS path any more, and the shipped deck may not name a third party.

    Owner decision "no cloud TTS" (ADR-003 §11.1) and audit `t_73f156fd` QCD-104/QCD-105: the
    broker answers `422 tts.voice_unavailable` on `/v1/synthesize`, so a client-side synthesis
    call or a cloud-play control is dead UI that can only fail, and copy that names Azure
    describes a service the deployed stack does not have.
    """
    app = app or APP
    core = core or CORE
    problems: list[str] = []

    playback_path = app / "Playback.swift"
    broker_path = app / "BrokerSession.swift"
    surfaces_path = core / "Surfaces.swift"
    actions_path = core / "Actions.swift"
    deck_path = core / "CopyDeckTable.swift"
    for path in (playback_path, broker_path, surfaces_path, actions_path, deck_path):
        if not path.is_file():
            problems.append(f"{path.name} is missing — the local-provider rules cannot be checked")
    if problems:
        return problems

    playback = _code_only(playback_path)
    if ".synthesize(" in playback:
        problems.append("Playback.swift: a synthesis call is back — `/v1/synthesize` is 422 "
                        "tts.voice_unavailable, so playback must never ask a server for audio")
    for required in ("noVoiceForLocale", "exactVoice(for:"):
        if required not in playback:
            problems.append(f"Playback.swift: `{required}` is gone — a missing exact voice has to be "
                            f"reported (F2), never substituted")

    broker = _code_only(broker_path)
    for banned in ("func synthesize", "synthesizeURL"):
        if banned in broker:
            problems.append(f"BrokerSession.swift: `{banned}` is back — the client must not even be "
                            f"able to address the closed synthesis endpoint")

    surfaces = _code_only(surfaces_path)
    if "cloudPlayEligible" in surfaces:
        problems.append("Surfaces.swift: `cloudPlayEligible` is back — there is no cloud-play control "
                        "in the local pipeline")

    actions = _code_only(actions_path)
    for banned in ("cloudPlayTapped", "requestCloudSpeech"):
        if banned in actions:
            problems.append(f"Actions.swift: `{banned}` is back — no action may request cloud audio")

    deck = deck_path.read_text()
    for banned in ("Azure", "Microsoft"):
        if banned in deck:
            problems.append(f"CopyDeckTable.swift: the deck still names a provider ({banned}) that is "
                            f"not in the deployed stack")

    return problems


def audio_tap_checks(app: pathlib.Path | None = None) -> list[str]:
    """Regression guard for the realtime-tap isolation trap (1.1 (7) device crash).

    A tap block declared as a plain trailing closure inside the `@MainActor` capture class
    inherits main-actor isolation, while AVFoundation calls it on its own RealtimeMessenger
    queue: the first buffer traps with `_dispatch_assert_queue_fail` / SIGTRAP (measured on
    your-phone, crash report `Hid-2026-11-26-220338.ips`). The block must be an explicitly
    `@Sendable` value passed as `block:`.
    """
    path = (app or APP) / "AudioCapture.swift"
    if not path.exists():
        return [f"{path.name}: missing"]
    text = path.read_text()
    problems: list[str] = []
    if not re.search(r"let tapBlock:\s*@Sendable\s*\(", text):
        problems.append("AudioCapture.swift: installTap is not given an explicitly @Sendable block")
    if "block: tapBlock" not in text:
        problems.append("AudioCapture.swift: the tap block is not passed as `block:`")
    if re.search(r"installTap\([^)]*\)\s*\{", text, re.S):
        problems.append(
            "AudioCapture.swift: installTap uses a trailing closure — it would inherit @MainActor "
            "isolation and trap on the audio thread"
        )
    if not re.search(r"^func convertTapBuffer\(", text, re.M):
        problems.append(
            "AudioCapture.swift: convertTapBuffer is not at file scope — a static member of the "
            "@MainActor class inherits its isolation"
        )
    # The gate promises `.opened(preRollFrames:)` also uploads the pre-roll. Dropping it costs the
    # recogniser the first ~200 ms of every sentence (Hungarian fixture: WER 0.12 → 0.25).
    if "_ = preRollFrames" in text:
        problems.append("AudioCapture.swift: the gate's pre-roll is discarded again")
    if "suffix(preRollFrames)" not in text:
        problems.append("AudioCapture.swift: `.opened` does not upload the pre-roll frames")
    return problems


def voice_detector_checks(app: pathlib.Path | None = None) -> list[str]:
    """The voiced/unvoiced floor must live in HidCore, where it is tested (1.1 (9)).

    A hard-coded threshold inside the AVFoundation layer is how the 0.015 floor survived review
    while making every turn at conversational distance report "nothing heard".
    """
    path = (app or APP) / "AudioCapture.swift"
    if not path.exists():
        return [f"{path.name}: missing"]
    text = path.read_text()
    problems: list[str] = []
    if "EnergyVoiceDetector" not in text:
        problems.append("AudioCapture.swift: the classifier does not delegate to HidCore.EnergyVoiceDetector")
    if re.search(r"threshold\s*(?::\s*Float)?\s*=\s*0?\.\d+", text):
        problems.append(
            "AudioCapture.swift: a hard-coded RMS threshold is back in the app layer — the floor "
            "belongs to EnergyVoiceDetector.Config and its tests"
        )
    if "bindMemory(to: Int16.self)" in text:
        problems.append(
            "AudioCapture.swift: bindMemory(to: Int16.self) assumes alignment Data does not "
            "guarantee — decode little-endian byte by byte"
        )
    return problems


def _scratch_trees() -> tuple[pathlib.Path, pathlib.Path]:
    """A throwaway (app, core) pair holding the real files, for negative controls."""
    root = pathlib.Path(tempfile.mkdtemp(prefix="hid-rules-"))
    app = root / "app"
    core = root / "core"
    app.mkdir()
    core.mkdir()
    for path in APP.glob("*.swift"):
        shutil.copy(path, app / path.name)
    for name in ("BannerDispatch.swift", "ConversationMachine.swift", "Preferences.swift",
                 "Surfaces.swift", "Actions.swift", "CopyDeckTable.swift"):
        shutil.copy(CORE / name, core / name)
    return app, core


def _self_test(app: pathlib.Path) -> int:
    """Prove every microphone-row rule can actually fire (negative controls)."""
    source = (app / "SettingsView.swift").read_text()
    controls = {
        "drop the policy call": source.replace("MicrophoneRowPolicy.action(for:", "MicrophonePolicy.action(for:"),
        "drop the requestPermission arm": source.replace("case .requestPermission:", "case .ignoredOne:"),
        "drop the explainRestriction arm": source.replace("case .explainRestriction:", "case .ignoredTwo:"),
        "second openIOSSettings outside the denied arm": source.replace(
            "case .statusOnly:", "case .statusOnly:\n        openIOSSettings()\n        return statusRow"),
        "section stops rendering the row": source.replace("micAccessRow\n", "legacyMicRow\n", 1),
        "rationale sheet unbound": source.replace(".sheet(isPresented: $showMicRationale)", ".sheet(isPresented: $showNothing)"),
        "restricted explanation prompts": source.replace(
            "bannerMicRestrictedBody", "bannerMicRestrictedBody\n            requestSystemPermissionNow()"),
    }
    failures = 0
    baseline = microphone_row_checks(app)
    print(f"control positive (unmutated): {len(baseline)} problem(s) — expected 0")
    failures += 1 if baseline else 0
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="hid-micrule-"))
    for name, mutated in controls.items():
        (tmp / "SettingsView.swift").write_text(mutated)
        found = microphone_row_checks(tmp)
        print(f"control {name!r}: {len(found)} problem(s) — {'FIRED' if found else 'DID NOT FIRE'}")
        failures += 0 if found else 1

    # --- banner dispatch: five controls ---
    dock_ok, core_ok = _scratch_trees()
    baseline = banner_dispatch_checks(dock_ok, core_ok)
    print(f"control positive (banner dispatch, unmutated): {len(baseline)} problem(s) — expected 0")
    failures += 1 if baseline else 0
    dock = (dock_ok / "DockView.swift").read_text()
    banner_controls = {
        "dispatch table bypassed":
            dock.replace("BannerActionDispatch.intent(forBanner:", "legacyIntent(forBanner:"),
        "silent default instead of an arm":
            dock.replace("        case .none:\n            break", "        default:\n            break"),
        "one intent arm dropped":
            dock.replace("        case .reviewConsent:\n            model.openConsentSheet()\n", ""),
        "iOS Settings routed into the app":
            dock.replace("model.openIOSSettings()", "model.openAppSettings()"),
        "CopyKey switch comes back":
            dock.replace("    private func execute(_ intent: BannerIntent) {",
                         "    private func legacy(_ key: CopyKey) {\n"
                         "        switch key {\n        default: break\n        }\n    }\n\n"
                         "    private func execute(_ intent: BannerIntent) {"),
    }
    for name, mutated in banner_controls.items():
        scratch_app, scratch_core = _scratch_trees()
        (scratch_app / "DockView.swift").write_text(mutated)
        found = banner_dispatch_checks(scratch_app, scratch_core)
        print(f"control {name!r}: {len(found)} problem(s) — {'FIRED' if found else 'DID NOT FIRE'}")
        failures += 0 if found else 1

    # --- durable settings: five controls ---
    settings_ok, core_settings = _scratch_trees()
    baseline = settings_persistence_checks(settings_ok, core_settings)
    print(f"control positive (durable settings, unmutated): {len(baseline)} problem(s) — expected 0")
    failures += 1 if baseline else 0
    model = (settings_ok / "AppModel.swift").read_text()
    machine = (core_settings / "ConversationMachine.swift").read_text()
    view = (settings_ok / "SettingsView.swift").read_text()
    settings_controls = {
        "launch stops restoring": (
            "AppModel.swift", model.replace("        restoreDurableSettings()\n", "")),
        "restore builds its own store": (
            "AppModel.swift",
            model.replace("SettingsPersistence.restore(into: &state, from: settings)",
                          "SettingsPersistence.restore(into: &state, "
                          "from: FileDurableSettingsStore())")),
        "the write is dropped": (
            "AppModel.swift",
            model.replace("let saved = SettingsPersistence.persist(state, to: settings)",
                          "let saved = true")),
        "the reducer stops asking": (
            "ConversationMachine.swift",
            machine.replace("            return [.persistSettings]\n", "            return []\n")),
        "a view writes settings": (
            "SettingsView.swift",
            view + "\nfunc _leak() { _ = SettingsPersistence.persist(AppState(), "
                   "to: FileDurableSettingsStore()) }\n"),
    }
    for name, (filename, mutated) in settings_controls.items():
        scratch_app, scratch_core = _scratch_trees()
        target = (scratch_app / filename)
        if not target.exists():
            target = scratch_core / filename
        target.write_text(mutated)
        found = settings_persistence_checks(scratch_app, scratch_core)
        print(f"control {name!r}: {len(found)} problem(s) — {'FIRED' if found else 'DID NOT FIRE'}")
        failures += 0 if found else 1

    # --- local provider (no cloud TTS, no third-party copy): four controls ---
    lp_ok_app, lp_ok_core = _scratch_trees()
    baseline = local_provider_checks(lp_ok_app, lp_ok_core)
    print(f"control positive (local provider, unmutated): {len(baseline)} problem(s) — expected 0")
    failures += 1 if baseline else 0
    playback_src = (lp_ok_app / "Playback.swift").read_text()
    surfaces_src = (lp_ok_core / "Surfaces.swift").read_text()
    deck_src = (lp_ok_core / "CopyDeckTable.swift").read_text()
    local_controls = {
        "broker synthesis call returns": (
            "app", "Playback.swift",
            playback_src.replace("func play() async throws {",
                                 "func _legacy() async throws { _ = try await broker.synthesize(text: \"x\", locale: \"de-DE\") }\n\n"
                                 "    func play() async throws {")),
        "the client can address the closed endpoint": (
            "app", "BrokerSession.swift",
            (lp_ok_app / "BrokerSession.swift").read_text()
            + "\n// regression control\nfunc _unused(_ c: BrokerConfiguration) -> URL { c.synthesizeURL }\n"),
        "cloud play eligibility returns": (
            "core", "Surfaces.swift",
            surfaces_src.replace("    public var retryEnabled: Bool {",
                                 "    public func cloudPlayEligible(voice: LocalVoice) -> Bool { true }\n\n"
                                 "    public var retryEnabled: Bool {")),
        "the deck names a provider again": (
            "core", "CopyDeckTable.swift",
            deck_src.replace('"privacy.data.retention":',
                             '"privacy.legacy.processor": "Microsoft Azure Speech",\n        "privacy.data.retention":')),
    }
    for name, (side, filename, mutated) in local_controls.items():
        scratch_app, scratch_core = _scratch_trees()
        target = (scratch_app if side == "app" else scratch_core) / filename
        target.write_text(mutated)
        found = local_provider_checks(scratch_app, scratch_core)
        print(f"control {name!r}: {len(found)} problem(s) — {'FIRED' if found else 'DID NOT FIRE'}")
        failures += 0 if found else 1

    # --- realtime-tap isolation (1.1 (7) SIGTRAP): four controls ---
    # Every other rule in this file is proved by mutation, so these are too: a guard nobody has
    # seen fire is decoration. Each control requires its *own* message, because a different rule
    # firing (or a crash) is not a detection.
    tap_source = (APP / "AudioCapture.swift").read_text()
    tap_controls = [
        (
            "tap block loses its explicit @Sendable type",
            tap_source.replace(
                "let tapBlock: @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void = {",
                "let tapBlock = {"),
            "not given an explicitly @Sendable block",
        ),
        (
            "tap block is not passed as `block:`",
            tap_source.replace("block: tapBlock", "block: makeTapBlock()"),
            "not passed as `block:`",
        ),
        (
            "installTap takes a trailing closure",
            tap_source.replace(
                "input.installTap(onBus: 0, bufferSize: 1_600, format: inputFormat, block: tapBlock)",
                "input.installTap(onBus: 0, bufferSize: 1_600, format: inputFormat) { buffer, _ in\n"
                "            _ = buffer\n"
                "        }"),
            "trailing closure",
        ),
        (
            "convertTapBuffer becomes a member of the @MainActor class",
            tap_source.replace("\nfunc convertTapBuffer(", "\n    static func convertTapBuffer("),
            "not at file scope",
        ),
    ]
    baseline = audio_tap_checks(APP)
    print(f"control positive (audio tap, unmutated): {len(baseline)} problem(s) — expected 0")
    failures += 1 if baseline else 0
    tap_tmp = pathlib.Path(tempfile.mkdtemp(prefix="hid-taprule-"))
    for name, mutated, expected in tap_controls:
        if mutated == tap_source:
            # A mutation that does not change the source proves nothing: it would "fire" only by
            # accident. Fail loudly instead of counting a vacuous control as passing.
            print(f"control {name!r}: MUTATION WAS A NO-OP — the anchor text no longer exists")
            failures += 1
            continue
        (tap_tmp / "AudioCapture.swift").write_text(mutated)
        found = audio_tap_checks(tap_tmp)
        hit = any(expected in problem for problem in found)
        print(
            f"control {name!r}: {len(found)} problem(s) — "
            f"{'FIRED' if hit else 'DID NOT FIRE'}"
        )
        failures += 0 if hit else 1

    return 1 if failures else 0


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
    problems.extend(microphone_row_checks())
    problems.extend(banner_dispatch_checks())
    problems.extend(settings_persistence_checks())
    problems.extend(local_provider_checks())
    problems.extend(audio_tap_checks())
    problems.extend(voice_detector_checks())

    print(f"AppModel members: {len(app_model)} · Theme members: {len(theme)} · CopyKey cases: {len(copy_keys)}")
    if problems:
        print("\n".join("PROBLEM " + p for p in problems))
        print(f"\n{len(problems)} problem(s) - NOT a compile result.")
        return 1
    print("no dangling member names and no bearer-auth regression found (static grep, not a compiler)")
    return 0


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        raise SystemExit(_self_test(APP))
    raise SystemExit(main())
