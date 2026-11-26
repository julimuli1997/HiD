# Deployment inventory — Híd broker, `your-host` (pinned audit)

**Audit date:** 2026-11-26 11:10 UTC · **Audited by:** discovery/docs lane (`t_5ebc2ad3`)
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
| HEAD at audit | `28bc68f97e0e7e367196b19305d01b125b24543f` — *"deploy: park the home deployment with an exact resume sheet"* |
| Working tree at audit start | **clean** (`git status --porcelain` → 0 entries) |
| Working tree after this audit | committed as **`docs: ADR-002 home hosting, deployment runbook and pinned inventory`** (`git log -1`) — 4 new docs files, 5 edited, listed in §7. **No source, unit, config, token or service-state file was touched** |
| History pin relevant to hosting | `d71ef0f` personal mode · `7d48bf8` `enable-tailnet.sh` · `28bc68f` parked with `PAUSED.md` |

**Deployed revision = repository revision.** The unit's `WorkingDirectory` is
`…/HiD/broker/services/speech-broker` inside this working copy and the tree was clean, so there
is no deployed-but-uncommitted code and no separate release artifact in flight.

## 2. Service identity

| Item | Value |
|---|---|
| Unit | `hid-broker.service` — systemd **user** unit |
| Unit file | `~/.config/systemd/user/hid-broker.service` (mirrors `broker/deploy/hid-broker.service`) |
| Enabled | yes (`systemctl --user is-enabled` → `enabled`) |
| State | `active (running)` since **2026-11-25 07:25:19 UTC** (1 day 3 h at audit) |
| Boot persistence | `loginctl show-user user -p Linger` → `Linger=yes` |
| Main PID | 544260 (at audit) |
| ExecStart | `…/broker/.venv/bin/python -m uvicorn app.main:create_app --factory --host 127.0.0.1 --port 8090 --no-access-log` |
| Restart policy | `Restart=on-failure`, `RestartSec=3` |
| Memory | `MemoryMax=512M`; observed 9.5 MB resident, 41.9 MB peak |
| Hardening | `NoNewPrivileges`, `PrivateTmp`, `ProtectSystem=strict`, `ProtectHome=read-only`, `ProtectKernelTunables`, `ProtectControlGroups`, `RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX` |
| Runtime | `broker/.venv/bin/python` → Python **3.12.16** |
| Pins | `fastapi==0.133.1`, `uvicorn[standard]==0.54.0`, `pydantic==2.14.1`, `httpx==0.28.1`, `websockets==15.0.1`, `cryptography==50.0.2`, `cbor2==5.7.1` (dev: `pytest==8.4.2`, `jsonschema==4.26.0`, `PyYAML==6.0.2`) |

**Installed unit vs `broker/deploy/hid-broker.service`:** the only differences are cosmetic — the
installed copy has `%h` expanded to `/home/user`, an extra `Documentation=file://…` line, and
one comment re-worded. Every hardening and `ExecStart` line is identical. If the repo unit
changes, the installed copy must be re-installed (`cp` + `systemctl --user daemon-reload`);
systemd does not follow the repo file.

## 3. Network identity and exposure

| Item | Value | State |
|---|---|---|
| Bind address | `127.0.0.1:8090` (loopback only) | **live** — `ss -lntp` shows `LISTEN 127.0.0.1:8090` |
| LAN address of host | `192.0.2.10` | not used by the broker — no listener there |
| Tailnet name | `your-host.tailnet.ts.net` → `100.64.0.10` | DNS resolves |
| Documented app origin | `https://your-host.tailnet.ts.net` | **NOT published** — `tailscale serve status` → `No serve config`; nothing on `:443`; `curl` → exit 7 |
| Tailscale version | `1.104.7-tfb3b9b296-g0651cc45e` | — |
| Operator grant | `tailscale debug prefs` → `"OperatorUser": "user"` | **satisfied** (the `sudo tailscale set --operator` step in `PAUSED.md` is already done) |
| Funnel | `tailscale funnel status` → `No serve config` | correctly **absent** (public exposure excluded) |
| Tailnet peers at audit | `your-host` active; `your-phone` **offline, last seen 4 d ago**; `your-workstation` offline | device-side checks impossible |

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
| anything else | any | — | — | — | `404 {"detail":"Not Found"}` (FastAPI default; not the error registry) |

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
28bc68f97e0e7e367196b19305d01b125b24543f
$ git status --porcelain | wc -l
0            (at audit start)
```

**5.2 Unit, bind, linger**

```
$ systemctl --user is-enabled hid-broker        -> enabled
$ systemctl --user is-active  hid-broker        -> active
$ ss -lntp | grep 8090
LISTEN 0 2048 127.0.0.1:8090 0.0.0.0:* users:(("python",pid=544260,fd=12))
$ ss -lntp | grep -c ':443\b'                   -> 0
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
174 passed, 2 skipped, 1 warning in 13.42s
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
$ tailscale serve status            -> No serve config
$ tailscale serve status --json     -> {}
$ tailscale funnel status           -> No serve config
$ tailscale debug prefs | grep -i operator -> "OperatorUser": "user"
$ curl -s --max-time 8 https://your-host.tailnet.ts.net/v1/healthz -> connection refused (exit 7)
$ getent hosts your-host.tailnet.ts.net -> 100.64.0.10 your-host.tailnet.ts.net
```

**5.10 Provider-key reachability (dummy keys, in-process)**

```
$ .venv/bin/python <scratch>/probe_provider_env.py    (BROKER_MODE=personal, dummy keys set)
mode=personal key_vault_uri=None
A) SecretResolver(settings)                   speech=None translator=None
B) SecretResolver(settings, env=os.environ)   speech=set  translator=set
C) create_app() /v1/healthz providers={'asr':'unconfigured','mt':'unconfigured','tts':'unconfigured'}
VERDICT: provider keys in the process environment are NOT reaching the providers.
```

Defect: `app/main.py:64` (`SecretResolver(settings)`) + `app/secrets.py:42` (`self._env = env or {}`).
Consequence: filling in the owner's keys would change nothing observable. Handed to
`t_94c39bb7`; documented in [`RUNBOOK-DEPLOYMENT.md`](RUNBOOK-DEPLOYMENT.md) §6.1.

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

## 7. What this audit changed

Documentation only, in the canonical repository, as one commit
(`docs: ADR-002 home hosting, deployment runbook and pinned inventory`):

| File | Change |
|---|---|
| `docs/adr/0002-home-hosting.md` | **new** — ADR superseding the Azure hosting scope |
| `docs/RUNBOOK-DEPLOYMENT.md` | **new** — operational runbook |
| `docs/DEPLOYMENT-INVENTORY.md` | **new** — this record |
| `docs/INDEX.md` | links ADR-002, runbook, inventory; broken link paths repaired |
| `docs/INTEGRATION-GATES.md` | gate #5 re-scoped: provider credentials vs home hosting |
| `docs/CHANGELOG.md` | **new** — documentation change log |
| `broker/deploy/PAUSED.md` | stale blocker corrected (operator grant already present); points at the runbook |
| `broker/docs/adr/0001-speech-translation.md` | superseded-notice banner (hosting, mode set, App Attest gate) |

No service restart, no unit change, no config change, no `tailscale serve`, no commit to the
broker code. The running service is untouched and still at `28bc68f`.

## 8. What is *not* verified (do not read this record as approval)

- **No device-side evidence.** `your-phone` was offline for 4 days at audit time; no install, no
  launch, no accuracy, latency, recovery or egress measurement exists.
- **No successful provider turn.** Keys empty, and the env-wiring defect (§5.10) would mask them
  anyway. `cloud.not_configured` is the expected, honest failure.
- **No published origin.** The documented tailnet origin refuses connections right now.
- **No real TLS path exercised.** All probes used loopback HTTP; `tailscale serve` was never
  enabled, so the certificate and WSS-over-443 path are untested in this record.
- **No signed/installed build.** Signing status belongs to the packaging lane (`t_6c085fa7`).
- This is a discovery/documentation handoff, **not** release approval. Independent QC is
  `t_ef222305`.
