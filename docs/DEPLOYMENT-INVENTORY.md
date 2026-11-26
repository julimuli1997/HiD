# Deployment inventory — Híd broker, `your-host` (pinned audit)

**Audit date:** 2026-11-26 11:10 UTC · **Deployed again:** 2026-11-26 11:17 UTC
· **Scope:** the broker deployment decided in [`adr/0002-home-hosting.md`](adr/0002-home-hosting.md)

This file is the *evidence record* behind the ADR and the runbook. It answers one question:
**what exactly is deployed, at which revision, reachable where, and what was actually proven** —
so a successor lane never has to guess and never has to trust a summary.

Re-run every command in §5 before relying on this record; the pin is only valid for the commit
named in §1.

---

## 1. Repository and revision

| Item | Value |
|---|---|
| Remote | `https://github.com/julimuli1997/HiD.git` (private) |
| Working copy | `/home/user/Documents/GitHub/HiD` (note the capital **D**) |
| Branch | `main`, tracking `origin/main` |
| HEAD at the discovery audit | `28bc68f97e0e7e367196b19305d01b125b24543f` — *"deploy: park the home deployment with an exact resume sheet"* |
| Docs pin from that audit | `9918505d708becab61a7f25dec6380b6078b72c2` — *"docs: ADR-002 home hosting, deployment runbook and pinned inventory"* |
| **Deployed revision now** | **`e278667eb937955bd488b47a55650f26427a88ec`** — *"broker: personal mode reads provider keys from the environment"* |
| Docs commits after the code commit | `35c2cd3` *"docs: record the deployed e278667 broker, tailnet origin and key fix"*, then `5bff6fa` *"docs: pin the docs commit in the deployment inventory"*; both pushed and read back from `origin/main`. Deployed code stays `e278667` — docs-only commits do not affect the running process |
| Working tree | **clean** before and after each commit in this update (`git status --porcelain` → 0 entries); after each push, `git ls-remote origin refs/heads/main` equalled local `HEAD` |
| History pin relevant to hosting | `d71ef0f` personal mode · `7d48bf8` `enable-tailnet.sh` · `28bc68f` parked with `PAUSED.md` · `e278667` provider-key fix |

**Deployed revision = repository revision.** The unit's `WorkingDirectory` is
`…/HiD/broker/services/speech-broker` inside this working copy and the tree was clean, so there
is no deployed-but-uncommitted code and no separate release artifact in flight. The service was
restarted into `e278667` at **11:17:35 UTC** (`MainPID 710339`), and `curl /v1/healthz` answered
from that process.

## 2. Service identity

| Item | Value |
|---|---|
| Unit | `hid-broker.service` — systemd **user** unit |
| Unit file | `~/.config/systemd/user/hid-broker.service` (mirrors `broker/deploy/hid-broker.service`) |
| Enabled | yes (`systemctl --user is-enabled` → `enabled`) |
| State | `active (running)` since **2026-11-26 11:17:35 UTC** — restarted into `e278667`; three controlled restarts during the deployment, each followed by a health read |
| Boot persistence | `loginctl show-user user -p Linger` → `Linger=yes` |
| Main PID | 710339 (at 11:18 UTC) |
| ExecStart | `…/broker/.venv/bin/python -m uvicorn app.main:create_app --factory --host 127.0.0.1 --port 8090 --no-access-log` |
| Restart policy | `Restart=on-failure`, `RestartSec=3` |
| Memory | `MemoryMax=512M`; observed 9.5 MB resident, 41.9 MB peak |
| Hardening | `NoNewPrivileges`, `PrivateTmp`, `ProtectSystem=strict`, `ProtectHome=read-only`, `ProtectKernelTunables`, `ProtectControlGroups`, `RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX` |
| Runtime | `broker/.venv/bin/python` → Python **3.12.16** |
| Pins | `fastapi==0.133.1`, `uvicorn[standard]==0.54.0`, `pydantic==2.14.1`, `httpx==0.28.1`, `websockets==15.0.1`, `cryptography==50.0.2`, `cbor2==5.7.1` (dev: `pytest==8.4.2`, `jsonschema==4.26.0`, `PyYAML==6.0.2`) |

**Installed unit vs `broker/deploy/hid-broker.service` (re-verified 2026-11-26 11:18 UTC):** the
only differences are cosmetic — the installed copy has `%h` expanded to `/home/user`, an extra
`Documentation=file://…` line, and one comment re-worded. A normalized diff (comments,
`Documentation`, and the `%h` expansion excluded) is **empty**, so `ExecStart` and every
hardening line are identical. `systemctl --user show` reports the hardening as effective:
`NoNewPrivileges=yes`, `PrivateTmp=yes`, `ProtectSystem=strict`, `ProtectHome=read-only`,
`ProtectKernelTunables=yes`, `ProtectControlGroups=yes`,
`RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX`, `MemoryMax=536870912`. If the repo unit
changes, the installed copy must be re-installed (`cp` + `systemctl --user daemon-reload`);
systemd does not follow the repo file.

## 3. Network identity and exposure

| Item | Value | State |
|---|---|---|
| Bind address | `127.0.0.1:8090` (loopback only) | **live** — `ss -lntp` shows `LISTEN 127.0.0.1:8090`; no `0.0.0.0` listener |
| LAN address of host | `192.0.2.10` | not used by the broker — no listener there |
| Tailnet name | `your-host.tailnet.ts.net` → `100.64.0.10` | DNS resolves |
| App origin | `https://your-host.tailnet.ts.net` | **published** — `tailscale serve status` → `https://your-host.tailnet.ts.net (tailnet only) |-- / proxy http://127.0.0.1:8090` |
| Public listener on 443 | only `100.64.0.10%tailscale0:443` and `[2001:db8::10]%tailscale0:443` | **tailnet interfaces only** — no `0.0.0.0:443`, no plaintext ingress |
| HTTPS health | `curl https://your-host.tailnet.ts.net/v1/healthz` → `200`, certificate verified by the default trust store | **live** |
| Tailscale version | `1.104.7` | — |
| Operator grant | `tailscale debug prefs` → `"OperatorUser": "user"` | **satisfied** |
| Funnel | `tailscale funnel status` → same line marked `(tailnet only)` | correctly **not public** |
| Tailnet peers at update | `your-host` active; `your-phone` **offline, last seen 4 d ago**; `your-workstation` offline | device-side checks impossible |

## 4. Endpoint contract (as deployed and observed)

Auth is one static bearer token for every protected path: `Authorization: Bearer <token>`,
verified by `sha256` digest comparison in constant time (`app/auth.py`, `hmac.compare_digest`).
It carries all scopes, never expires, and is revoked by rotating the digest. **No** session
minting, **no** App Attest, **no** anonymous access, **no** fixture fallback in this mode.

| Path | Method | Auth | Request body | Success | Observed / defined failures |
|---|---|---|---|---|---|
| `/v1/healthz` | GET | none (`security: []`) | — | `200` JSON: `status, mode, region, build, auth{store,attest}, providers{asr,mt,tts}, deadlinesMs, caps` | — |
| `/v1/session/challenge` | POST | none | `{installId, appVersion, bundleId, platform:"ios"}` | `200` in cloud mode only | **`503 auth.attest_unavailable`** (personal mode; observed with a schema-valid body) |
| `/v1/session` | POST | none | `{installId, challenge, proof{kind,keyId,payloadB64,publicKeyB64}}` | `200` scoped token in cloud mode only | **`503 auth.attest_unavailable`** (observed) |
| `/v1/translate` | POST | Bearer, scope `translate` | `{sourceLocale, targetLocale, text, requestId?}` — locales limited to `hu-HU`/`de-DE` | `200` `{requestId, sourceLocale, targetLocale, text, engine, latencyMs, attempts}` | `401 auth.unauthorized` (no credential, **observed**), `401 auth.token_invalid` (wrong credential, **observed**), `403 auth.scope_denied`, `422 request.invalid`, `429 limit.rate`, **`503 cloud.not_configured`** (correct credential + no provider keys, **observed**) |
| `/v1/synthesize` | POST | Bearer, scope `synthesize` | `{locale, text, requestId?}` | `200` `audio/L16; rate=16000; channels=1` + headers `X-Speech-Locale/-Voice/-Engine/-Sample-Rate/-Channels/-First-Frame-Ms`, `Cache-Control: no-store` | `401`/`403`/`422`/`429`, `503 tts.*`; fails closed if the first frame misses 900 ms |
| `/v1/conversation` | GET (WebSocket upgrade) | Bearer, scope `conversation` | client frames `start{direction,sampleRate,format,channels}`, `end{reason}`, `cancel{reason}` + binary PCM (640 B frames) | `101`, then server frames `ready`, `asr.partial`, `asr.final`, `mt.final`, `error` | upgrade denied **401** before accept (observed); socket close codes `4400`/`4401`/`4402` |
| `/openapi.json`, `/docs`, `/redoc` | GET | — | — | — | **`404`** — schema surface disabled (observed) |
| anything else | any | — | — | — | `404 {"detail":"Not Found"}` — FastAPI default, not the error registry. Since `e278667` this includes trailing-slash variants of real paths (`/v1/translate/`): `redirect_slashes=False`, because the automatic 307 built its `Location` from the request URL (`http://…` behind the TLS terminator). |

Limits and budgets reported by `/v1/healthz` (authoritative, from the running process):
`caps = {pcmBytes: 640000, frameBytes: 640, textChars: 2000, ttsChars: 1000}`,
`deadlinesMs = {asrFinal: 1500, mt: 1000, ttsFirstFrame: 900, start: 2000}`.

## 5. Evidence log (commands and observed output)

All commands run on `your-host` as `user` on 2026-11-26. No secret value appears in any output
below; the token was read from its 0600 file into a shell variable and never echoed, and the
env file was inspected with values redacted.

**5.1 Repository pin**

```
$ git rev-parse HEAD
e278667eb937955bd488b47a55650f26427a88ec
$ git status --porcelain | wc -l
0
$ git ls-remote origin refs/heads/main
e278667eb937955bd488b47a55650f26427a88ec	refs/heads/main
```

**5.2 Unit, bind, linger**

```
$ systemctl --user is-enabled hid-broker        -> enabled
$ systemctl --user is-active  hid-broker        -> active
$ ss -lntp | grep 8090
LISTEN 0 2048 127.0.0.1:8090 0.0.0.0:* users:(("python",pid=710339,fd=12))
$ ss -lntp | grep ':443'
LISTEN 100.64.0.10%tailscale0:443            (tailscaled; tailnet interface only)
LISTEN [2001:db8::10]%tailscale0:443
$ loginctl show-user user -p Linger             -> Linger=yes
```

**5.3 Health**

```
$ curl -s http://127.0.0.1:8090/v1/healthz | jq
{ "status":"ok","mode":"personal","region":"westeurope","build":"home-your-host",
  "auth":{"store":"memory","attest":"not_used"},
  "providers":{"asr":"unconfigured","mt":"unconfigured","tts":"unconfigured"},
  "deadlinesMs":{"asrFinal":1500,"mt":1000,"ttsFirstFrame":900,"start":2000},
  "caps":{"pcmBytes":640000,"frameBytes":640,"textChars":2000,"ttsChars":1000} }
```

**5.4 Credential gate (three outcomes, distinct codes)**

```
POST /v1/translate  no Authorization      -> 401  {"code":"auth.unauthorized"}
POST /v1/translate  Bearer wrong-token-000 -> 401  {"code":"auth.token_invalid"}
POST /v1/translate  Bearer <real token>    -> 503  {"code":"cloud.not_configured","stage":"provider"}
```

The third result is what proves authentication *worked*: the request cleared auth and reached
the provider gate. `401` for everything would have proved the opposite.

**5.5 Closed minting endpoints (schema-valid bodies, not malformed ones)**

```
POST /v1/session/challenge {installId, appVersion, bundleId}
  -> 503 {"code":"auth.attest_unavailable","detail":"personal_bearer_only"}
POST /v1/session {installId, challenge, proof{...}}
  -> 503 {"code":"auth.attest_unavailable"}
```

Note: an *invalid* body on these endpoints returns `422 request.invalid` before the closure
check, because FastAPI validates the model first. Use schema-valid bodies when testing the gate.

**5.6 End-to-end WSS probe**

```
$ broker/.venv/bin/python broker/deploy/ws_probe.py \
    --origin http://127.0.0.1:8090 --token-file ~/.config/hid-broker/broker-token.txt
healthz            200 mode=personal attest=not_used providers={'asr':'unconfigured',...}
upgrade/no token     401 auth.unauthorized
upgrade/wrong token  401 auth.token_invalid
turn machine       first frame type=ready
provider gate      type=error code=cloud.not_configured
RESULT PASS
```

**5.7 Test suite at the pinned commit**

```
$ cd broker && .venv/bin/python -m pytest -q
183 passed, 2 skipped, 1 warning in 14.20s
   skipped: tests/test_auth.py — azure-data-tables not installed (cloud-only cases)
```

**5.8 Configuration and file modes (values never printed)**

```
$ stat -c '%n mode=%a owner=%U:%G size=%s' ~/.config/hid-broker/env
/home/user/.config/hid-broker/env mode=600 owner=user:user size=524
$ ls -l ~/.config/hid-broker/
-rw------- broker-token.txt (49 B)   # 48-char token + newline
-rw------- env (524 B)
-rw------- token.sha256 (65 B)       # 64 hex chars + newline
drwx------ tls/ (empty)
```

Keys present in `env` (names only): `BROKER_MODE`, `BROKER_STATIC_TOKEN_SHA256` (64 hex),
`BROKER_ALLOW_ENV_SECRETS`, `BROKER_BUILD`, `AZURE_SPEECH_KEY` (**empty**),
`AZURE_TRANSLATOR_KEY` (**empty**).

Digest/token agreement, compared without printing either value:

```
$ [ "$(printf '%s' "$(cat broker-token.txt)" | sha256sum | cut -d' ' -f1)" \
    = "$(awk -F= '/^BROKER_STATIC_TOKEN_SHA256=/{print $2}' env | tr -d '\r')" ]
-> match (the sha256 of the token file's content, newline stripped, equals the configured digest)
```

**5.9 Tailnet exposure**

```
$ tailscale serve status
https://your-host.tailnet.ts.net (tailnet only)
|-- / proxy http://127.0.0.1:8090
$ tailscale funnel status           -> same line, marked "(tailnet only)"  (not public)
$ tailscale debug prefs | grep -i operator -> "OperatorUser": "user"
$ curl -s -o /dev/null -w '%{http_code}' https://your-host.tailnet.ts.net/v1/healthz -> 200
$ getent hosts your-host.tailnet.ts.net -> 100.64.0.10 your-host.tailnet.ts.net
```

The first HTTPS request after `serve` was enabled timed out during certificate issuance and the
retry answered in milliseconds — expected, recorded so it is not mistaken for a fault later.

**5.10 Provider-key reachability — fixed in `e278667`, proven on the deployed service**

Pre-fix evidence (2026-11-26 11:10 UTC, kept for history) showed the resolver never consulted the
process environment: `SecretResolver(settings)` → `speech=None translator=None`, so `/v1/healthz`
reported `unconfigured` even with keys set. That is the defect this deployment fixed.

Proof after the fix, with **dummy values** written into `~/.config/hid-broker/env` and the unit
restarted (no real credential, no outbound provider call — adapters are constructed lazily):

```
$ broker/.venv/bin/python broker/deploy/probe_provider_keys.py --set   # dummy keys, mode 600, names+lengths only
$ systemctl --user try-restart hid-broker
$ curl -s http://127.0.0.1:8090/v1/healthz | jq '.providers'
{ "asr": "azure", "mt": "azure", "tts": "azure" }

$ broker/.venv/bin/python broker/deploy/probe_provider_keys.py --clear      # back to empty keys
$ systemctl --user try-restart hid-broker
$ curl -s http://127.0.0.1:8090/v1/healthz | jq '.providers'
{ "asr": "unconfigured", "mt": "unconfigured", "tts": "unconfigured" }

$ stat -c '%a' ~/.config/hid-broker/env                     -> 600
$ sha256sum ~/.config/hid-broker/env                        -> d082dfed… (equal to the pre-probe backup)
$ grep -c '\*\*\*' ~/.config/hid-broker/env                 -> 0
$ journalctl --user -u hid-broker --since '30 min ago' | grep -F -q -- "$(cat broker-token.txt)" \
    && echo LEAK || echo 'no token in journal'              -> no token in journal
```

Provider **names** are the only provider state that leaves the process; neither key appears in the
health body or the journal. The test suite pins the same behaviour (keys present, keys absent,
`BROKER_ALLOW_ENV_SECRETS` absent, and one-key-only) at `e278667`.

**5.11 Acceptance probe over the published origin (TLS + WSS)**

```
$ broker/.venv/bin/python broker/deploy/acceptance_probe.py --origin https://your-host.tailnet.ts.net
ok   GET /v1/healthz                                    200 - (expected 200 -)
ok   POST /v1/translate (no credential)                 401 auth.unauthorized (expected 401 auth.unauthorized)
ok   POST /v1/translate (wrong token)                   401 auth.token_invalid (expected 401 auth.token_invalid)
ok   POST /v1/translate (valid token -> provider gate)  503 cloud.not_configured (expected 503 cloud.not_configured)
ok   POST /v1/session/challenge (closed)                503 auth.attest_unavailable (expected 503 auth.attest_unavailable)
ok   POST /v1/session (closed)                          503 auth.attest_unavailable (expected 503 auth.attest_unavailable)
ok   GET /openapi.json (not published)                  404 - (expected 404 -)
ok   POST /v1/translate/ (no slash redirect)            404 - (expected 404 -)
ok   GET /v1/nope (unknown path)                        404 - (expected 404 -)
RESULT PASS
```

`ws_probe.py` against the same origin: `RESULT PASS` (401/401, `ready`, `cloud.not_configured`).
Both probes address the host's own tailnet name, so the packets never leave the machine: they prove
TLS, serve, credential and turn machine — **not** that the iPhone can reach it (§8).

## 6. Client-side contract (what the app requires of this deployment)

Read from `Sources/HidCore` / `Sources/HidApp` at the same commit — the app side of the contract
that constrains the host:

| Requirement | Where | Verified |
|---|---|---|
| Origin must be `https`, bare host[:port], no user-info, no path, no query, no fragment; `*.invalid` placeholder rejected | `Sources/HidCore/BrokerAuth.swift` `BrokerOriginRules.parse` | yes (code read) |
| ATS closed: `NSAllowsArbitraryLoads=false`; no cleartext fallback | `Sources/HidApp/Info.plist` | yes |
| Ship origin is the `*.invalid` placeholder, entered at runtime | `Info.plist` `BrokerBaseURL` = `https://speech-broker.not-provisioned.invalid` | yes |
| Token stored device-only, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, `service=com.hid.translator.Hid.broker-token`, `account=broker`; never in `UserDefaults`/bundle/logs | `Sources/HidApp/BrokerTokenKeychain.swift` | yes |
| Socket URL = origin + `v1/conversation`, bearer on the upgrade | `Sources/HidApp/BrokerSession.swift:377` | yes |
| No session minting call, no App Attest, fail-closed when no token | `BrokerSession.swift` + tests | yes (109 XCTest cases on the host) |

## 7. What this deployment changed (2026-11-26, `e278667` + docs)

Code (one commit, `e278667`, pushed and read back from `origin`):

| File | Change |
|---|---|
| `broker/services/speech-broker/app/secrets.py` | resolver defaults to the process environment (`os.environ if env is None`) — the defect that made owner keys invisible; still gated by `BROKER_ALLOW_ENV_SECRETS=1`, never in fixture mode |
| `broker/services/speech-broker/app/main.py` | `FastAPI(..., redirect_slashes=False)` — no automatic 307 whose absolute `Location` would be `http://…` behind the TLS terminator; unknown paths are a plain 404 |
| `broker/tests/test_personal_mode.py` | +9 tests: env keys present/absent/partial/double-opt-in, digest-rotation revocation, WSS denial codes, connection-ceiling release, per-identity rate limit, no slash redirect |
| `broker/tests/conftest.py` | ambient `AZURE_*` / `BROKER_ALLOW_ENV_SECRETS` cleared at session start so the cloud "refused without credentials" tests cannot turn into real provider calls |

Operations (not in git):

| Change | Detail |
|---|---|
| Service restarted into `e278667` | three controlled restarts (code, dummy-key probe, restore); each followed by `is-active` + `/v1/healthz` |
| Live provider-key proof | dummy keys → `providers=azure/azure/azure`; restored empty → `unconfigured`; env file byte-identical to its backup afterwards |
| Tailnet publication | `tailscale serve --bg --https=443 http://127.0.0.1:8090`; `serve status` non-empty; `:443` on the tailnet interface only |
| Docs | this inventory, the runbook (§1, §3, §6, §7, §11), ADR-002 §3 and `CHANGELOG.md` carry the new pin |

Backups taken before the first restart, both 0600:
`hid-broker.service.bak` (`sha256 6b1ba76a…`) and `env.bak` (`sha256 d082dfed…`).

The discovery audit's own documentation commit (`9918505`: ADR-002, this inventory, the runbook,
`INDEX.md`, `INTEGRATION-GATES.md`, `CHANGELOG.md`, the `PAUSED.md` correction and the ADR-001
superseded banner) is unchanged history; this update only edits the files named above.

## 8. What is *not* verified (do not read this record as approval)

- **No device-side evidence.** `your-phone` was offline for 4 days at this update; no install, no
  launch, no accuracy, latency, recovery or egress measurement exists. The iPhone is in the
  tailnet but has not been observed reaching the origin.
- **No successful provider turn.** Keys are still empty, so `cloud.not_configured` is the expected
  and honest answer. The host side is proven ready (§5.10); provider readiness is not.
- **No reboot test.** `enabled` + `Linger=yes` is the configuration; a reboot was deliberately not
  performed on the owner's host. `Restart=on-failure`, `RestartSec=3` were read from the unit, and
  three explicit restarts were exercised.
- **Self-connection only.** TLS + serve were proven from the host itself; the skill's point stands
  — a 200 from the host's own tailnet name is not evidence that a phone can reach it.
- **No signed/installed build.** Signing status belongs to the packaging lane (`t_6c085fa7`).
- This is an implementation/deployment handoff, **not** release approval. Independent QC is
  `t_ef222305`.
