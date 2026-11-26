# ADR-002 — Hosting: the owner's own host, a systemd user service and owner-only Tailscale Serve

- **Status:** Accepted — 2026-11-26. Owner authorization recorded on board card `t_5ebc2ad3`
  ("replace the obsolete Azure HOSTING pipeline with the existing your-host/Tailscale backend").
- **Date:** 2026-11-26
- **Supersedes (hosting scope only):**
  - **ADR-001 §2** — the decision sentence *"…one stateless Python 3.12/FastAPI broker on Azure
    Container Apps (West Europe, one warm replica)"* and the `Broker runtime` table row. The
    broker decision stands; the *place it runs* changes.
  - **ADR-001 §11.3** (Azure Table Storage auth registry + managed identity roles) and
    **§11.4** (Key Vault secrets `azure-speech-key`, `azure-translator-key`,
    `speech-broker-token-key`) — **withdrawn**. Neither resource exists, and a single-owner
    deployment has no identity plane for them to serve.
  - **ADR-001 §9's transport/credential sentence** — `"server TLS 1.2+ (Container Apps
    ingress)"` and `"server-side provider credentials in Key Vault via managed identity"`. TLS and
    the credential store are decided here instead.
  - **`docs/INTEGRATION-GATES.md` gate #5**, in the Azure-hosting form it was written in.
- **Does not supersede — still in force:** ADR-001 §3 (provider matrix), §5 (speech-v1 wire
  contract), §6 (deadlines), §7 (error classification), §8 (privacy, consent, retention),
  §10 (build pins), §11.1–§11.2 (Azure AI Speech and Translator **resources**, re-scoped below
  as provider credentials rather than hosting), §11.5 (personal-sideload signing + static
  bearer). Every client-side rule is untouched: HTTPS-only origin, ATS with
  `NSAllowsArbitraryLoads=false`, device-only Keychain item, no anonymous or fixture fallback.

## 1. Context

ADR-001 was written against a hosting plan — Azure Container Apps, one warm replica, a Key
Vault for three secrets, a Table Storage table for an App Attest registry, managed identity
roles to reach all of it. That plan was never provisioned. There is no Azure subscription on
this project, no Container Apps environment, no Key Vault and no managed identity, so the
hosting half of ADR-001 describes a deployment that does not exist and cannot be verified.

What exists instead is a broker that is already built and already running on the owner's own
machine:

- `broker/services/speech-broker` is a stateless FastAPI/uvicorn service (Python 3.12). It keeps
  no conversation content and, in the mode used here, no auth state either.
- Since commit `d71ef0f` it has an explicit third mode, `BROKER_MODE=personal`, written for
  exactly this case: one static bearer token (digest-only on the host), no App Attest, no Table
  Storage, no Key Vault, no token minting.
- It is bound to loopback on `127.0.0.1:8090` under a **systemd user unit**, and reached from the
  iPhone through the tailnet, where `tailscale serve` terminates TLS with a publicly trusted
  `*.ts.net` certificate.

The forces that decide this ADR:

1. **One owner, one iPhone.** There is no fleet to scale, no tenancy to isolate, no operator to
   page. Container orchestration and a managed identity plane exist to bound many users; applied
   to one, they are attack surface and cost with no threat model behind them.
2. **The credential must not be a hosted secret.** A single static bearer token whose SHA-256
   sits in a mode-600 env file is a smaller surface than a token-minting service plus a key
   vault plus a storage table, and it is verifiable end to end on the host.
3. **No inbound internet exposure.** Nothing may be published to the public internet (no port
   forward, no Tailscale Funnel). The socket must not even be reachable from the plain LAN.
4. **ATS must stay closed.** The app refuses a non-`https://` origin and ships
   `NSAllowsArbitraryLoads=false`, so a LAN URL with a private CA is not an option. A
   publicly trusted certificate on a name that only resolves inside the tailnet is.
5. **Providers are a separate axis.** ~~Azure AI Speech and Translator stay external providers.~~
   **Amended 2026-11-26 by [ADR-003](0003-free-self-hosted-local-pipeline.md)**: they do not stay —
   they are withdrawn and replaced by local engines. The *principle* survives and is why this ADR
   stays readable: whether the recogniser works has nothing to do with whether the host, the
   service, the credential or the transport work, and the health endpoint must keep saying so
   honestly.

## 2. Decision

**Run the existing broker as a systemd *user* service bound to loopback, publish it to the
tailnet only, and authenticate one iPhone with one static bearer token kept as a digest.**

| Concern | Decision |
|---|---|
| Host | `your-host` (the owner's Linux box), tailnet name `your-host.tailnet.ts.net`, tailnet address `100.64.0.10` |
| Process | `hid-broker.service`, systemd **user** unit; `enabled` + `Linger=yes` so it starts at boot without a login |
| Bind | `127.0.0.1:8090` — loopback only. Not `0.0.0.0`; nothing on the LAN or the internet can reach the port |
| Exposure | `tailscale serve` — HTTPS/443 with a Let's Encrypt certificate for the `*.ts.net` name, reachable **only from devices in the owner's tailnet**. No Funnel, no ACL widening, no port forward |
| Client origin | `https://your-host.tailnet.ts.net` — entered at runtime in Settings on the device, never baked into the build |
| Broker mode | `BROKER_MODE=personal` (explicit third mode; **not** a relaxed `cloud`) |
| Credential | One opaque bearer token per install. The host stores only `sha256(token)` in `BROKER_STATIC_TOKEN_SHA256` and compares with `hmac.compare_digest`. The token itself is not on the host except in the one-time `broker-token.txt` the owner types into the app |
| Auth endpoints | `/v1/session` and `/v1/session/challenge` are **closed** — they answer `503 auth.attest_unavailable` (`detail=personal_bearer_only`). No minting, no App Attest, no anonymous path |
| Provider credentials | Read from the environment behind `BROKER_ALLOW_ENV_SECRETS=1`, from `~/.config/hid-broker/env` (mode 600). No Key Vault, no managed identity, no Table Storage |
| Provider readiness | Reported independently by `/v1/healthz` (`unconfigured` / real names). A missing key yields `503 cloud.not_configured` on the first turn — never a fake, never a silent success |
| Auth state | In-memory in personal mode; nothing persisted. `BROKER_AUTH_STORE` must stay `memory` — the service refuses to boot with `table` in this mode |
| Content | Nothing conversational is stored, and access logging is off (`--no-access-log`); the broker logs coarse stage/status codes only (ADR-001 §8) |
| TLS / ATS | TLS terminated by `tailscaled`; the app keeps ATS closed and refuses cleartext or non-`https` origins at configuration time |

### Why not `BROKER_MODE=cloud`

Cloud mode is a different, heavier contract: it requires `BROKER_AUTH_STORE=table`, an
`AZURE_TABLES_ENDPOINT`, a token key from Key Vault or `BROKER_TOKEN_KEY_B64`, and it mints
short-lived scoped tokens through App Attest. Bending `cloud` to mean "one static token on a
home box" would quietly change what `cloud` guarantees for every other deployment of this
contract. `personal` refuses to boot when it is configured as anything it is not:

- `personal` + `AZURE_KEY_VAULT_URI` set → `ConfigError` ("personal mode has no managed identity")
- `personal` + `BROKER_AUTH_STORE` ≠ `memory` → `ConfigError` ("must not touch a production auth store")
- `personal` + missing/malformed `BROKER_STATIC_TOKEN_SHA256` → `ConfigError` (must be 64 hex chars)

That refusal behaviour is the reason this ADR can be enforced by the code rather than by a
paragraph in a document.

## 3. Verified state (2026-11-26 11:18 UTC, executed live)

Everything in this section was executed against the running service, not read from a plan.
Commands and outputs are reproduced in `docs/DEPLOYMENT-INVENTORY.md` §5.

| Item | Observed |
|---|---|
| Repository | `github.com/julimuli1997/HiD`, branch `main`, `e278667eb937955bd488b47a55650f26427a88ec`, working tree clean; `origin/main` read back equal |
| Deployed revision | **identical to `e278667`** — the unit's `WorkingDirectory` is inside that working tree, the service was restarted into it at 11:17:35 UTC, and `git status` is empty |
| Unit | `hid-broker.service` — `enabled`, `active (running)` since 2026-11-26 11:17:35 UTC after three controlled restarts, `Restart=on-failure`, `RestartSec=3`, `MemoryMax=512M` |
| Boot persistence | `loginctl show-user` → `Linger=yes` (so "at boot" is true, not just "while logged in") |
| Bind | `ss -lntp` → `LISTEN 127.0.0.1:8090` only. `:443` is `tailscaled` bound to the tailnet interface (`100.64.0.10%tailscale0`, `[2001:db8::…]%tailscale0`) — never `0.0.0.0` |
| Runtime | `broker/.venv/bin/python` 3.12.16; pins `fastapi==0.133.1`, `uvicorn[standard]==0.54.0`, `pydantic==2.14.1`, `httpx==0.28.1`, `websockets==15.0.1`, `cryptography==50.0.2`, `cbor2==5.7.1` |
| `GET /v1/healthz` | `200`, `mode=personal`, `region=westeurope`, `build=home-your-host`, `auth={store: memory, attest: not_used}`, `providers={asr,mt,tts: unconfigured}` |
| Missing credential | `401 auth.unauthorized` |
| Wrong credential | `401 auth.token_invalid` — a **different** code from missing, so auth is diagnosable |
| Correct credential | clears auth and reaches the next gate: `503 cloud.not_configured` |
| Closed minting | `/v1/session` and `/v1/session/challenge` → `503 auth.attest_unavailable` (schema-valid bodies) |
| WSS end-to-end | `broker/deploy/ws_probe.py --origin https://your-host.tailnet.ts.net` → **PASS**: healthz 200, 401/401 on both bad credentials, real token upgrades, turn machine answers `ready`, then `cloud.not_configured` |
| Test suite | `pytest` → **183 passed, 2 skipped** (skips are the `azure-data-tables` cloud-only cases) |
| Digest ↔ token agreement | `sha256(token file content)` equals `BROKER_STATIC_TOKEN_SHA256` (compared, never printed) |
| Tailnet exposure | `tailscale serve status` → `https://your-host.tailnet.ts.net (tailnet only)` → proxy `http://127.0.0.1:8090`; `curl https://…/v1/healthz` → `200`; `funnel status` shows the same line, marked tailnet-only. **Published, tailnet-only, not public.** |
| Operator grant | `tailscale debug prefs` → `"OperatorUser": "user"` — the one-time `sudo tailscale set --operator` prerequisite **is already satisfied** |
| Provider keys | `AZURE_SPEECH_KEY` and `AZURE_TRANSLATOR_KEY` present but **empty** → providers `unconfigured` |
| Provider-key wiring | **Fixed in `e278667` and proven live with dummy keys:** the resolver now defaults to the process environment, so keys in the env file reach the providers (`providers=azure/azure/azure`), and empty keys leave all three `unconfigured`. Still behind `BROKER_ALLOW_ENV_SECRETS=1`; never a fixture fallback. See [`../archive/2026-11-26-doc-cap/docs/RUNBOOK-DEPLOYMENT.md`](../archive/2026-11-26-doc-cap/docs/RUNBOOK-DEPLOYMENT.md) §6.1 |

**Host readiness ≠ provider readiness.** The host, service, credential, transport and turn
machine are verified. Translation is not: with no provider keys the first turn fails at
`cloud.not_configured`, by design.

## 4. Consequences

**Positive.**

- Zero hosting cost, ~10 MB resident (peak 42 MB observed against a 512 MB cap), no cloud
  control plane to keep patched, no public attack surface at all.
- The credential story is one hash in one file: a config dump leaks nothing usable, and the
  host can never hand the token back out.
- Rotation is one command plus a restart, and it revokes every installed client at once
  (`broker/deploy/issue-token.sh --rotate`).
- The deployment is diagnosable with `curl` and `journalctl` — the failure codes distinguish
  "no credential", "wrong credential", "no provider", "closed endpoint".

**Negative / accepted costs.**

- **One host, no redundancy.** If `your-host` is down or asleep, the app has no cloud path.
  Accepted: one owner, one phone, and the app's failure card is honest about it.
- **The owner is the operator.** systemd restarts a crashed process, but kernel updates, venv
  repairs and certificate renewal are manual. The runbook in
  [`../archive/2026-11-26-doc-cap/docs/RUNBOOK-DEPLOYMENT.md`](../archive/2026-11-26-doc-cap/docs/RUNBOOK-DEPLOYMENT.md) exists to make that cheap.
- **The tailnet is now a dependency.** The iPhone must be in the same tailnet; if the peer is
  offline or on a network that drops tailnet ingress, the app cannot reach the broker.
- **Secrets are protected by file mode, not by an HSM.** `~/.config/hid-broker/env` is 0600 and
  outside the repository. Any process running as this user can read it; full-disk encryption
  and host hygiene are the remaining controls. There is no KMS to lean on, which is the point.
- **A static token is a long-lived capability.** Accepted in ADR-001 §12 for a single-owner
  sideload; its exposure window is bounded only by rotation.
- **No managed identity means the provider keys are readable by the service process** — the
  same trust boundary as the token digest. They are never logged, never returned by an
  endpoint, and never enter the repository.

## 5. Alternatives considered and rejected

| Alternative | Why rejected |
|---|---|
| **Azure Container Apps + Key Vault + managed identity** (ADR-001 as written) | Never provisioned; needs an Azure subscription, a paid resource group and a public ingress to serve one user. The broker's `personal` mode makes the whole identity plane unnecessary |
| **Tailscale Funnel (public HTTPS)** | Explicitly excluded by the owner. Makes a single-user broker reachable from the open internet for no benefit |
| **LAN URL (`https://192.168.x.x:8090`) with a private CA profile** | Would require installing a CA on the phone and relaxing the app's `https`-with-trusted-certificate assumption. `tailscale serve` gives a publicly trusted certificate without touching ATS |
| **Bind `0.0.0.0` and firewall the port** | A firewall rule is one mistake away from exposing an unauthenticated-by-default port. Loopback binding makes the exposure question structural |
| **Keep the App Attest token-minting flow** | The owner override of 2026-11-24 21:39 UTC (ADR-001 §11.5) removed App Attest from this candidate; the free Personal Team cannot carry the entitlement. The client no longer calls the minting endpoints |
| **A second, purpose-built broker** | Duplicate service, duplicate contract drift. The existing broker already implements `personal` and is contract-QC'd |
| **Local on-device engines instead of providers** (whisper.cpp + CTranslate2 + Piper) | Not a hosting decision. It remains a documented possibility in `broker/deploy/PAUSED.md`, but this ADR does not choose it and no such engine is assumed to exist |

## 6. Open items this ADR does not close

1. ~~**Provider credentials (owner action; host side ready).**~~ **Closed as obsolete —
   2026-11-26 by [ADR-003](0003-free-self-hosted-local-pipeline.md).** There is no provider to
   credential: the owner decision removes Azure Speech and Azure Translator entirely, and the local
   engines need no key. `AZURE_SPEECH_KEY` / `AZURE_TRANSLATOR_KEY` stay empty; **do not create
   resources and do not add keys.** What replaces this item is a *model* prerequisite, not a
   credential one: install the pinned local weights per [`../archive/2026-11-26-doc-cap/docs/RUNBOOK-LOCAL-STACK.md`](../archive/2026-11-26-doc-cap/docs/RUNBOOK-LOCAL-STACK.md)
   and wire them behind the existing provider seams. The historical text is kept below for the audit
   trail only.
   <details><summary>withdrawn text</summary>
   `AZURE_SPEECH_KEY` and
   `AZURE_TRANSLATOR_KEY` are empty; both resources must be **West Europe** (the code pins
   `westeurope` and `api-eur.cognitive.microsofttranslator.com`; a key from another region
   yields 401). The `personal`-mode wiring defect recorded in the audit is **fixed in `e278667`**
   and proven live with dummy keys, so an owner-supplied key now reaches the provider. Exact
   steps and the verification sequence are in the runbook §6. Keys go into the file by the
   owner's own hand — never through chat, a task comment, or a commit.
   </details>
2. **Tailnet publication — done 2026-11-26 11:14 UTC.** `broker/deploy/enable-tailnet.sh` ran
   `tailscale serve --bg --https=443 http://127.0.0.1:8090`; the origin answers `200` over HTTPS
   and the serve config is marked `(tailnet only)` (no Funnel). Nothing is exposed beyond the
   owner's tailnet.
3. **Device-side evidence.** No iPhone-side measurement exists; `your-phone` was offline for four
   days. `t_ef222305` owns independent security/readiness QC; nothing in this ADR may be read as a
   release verdict.
4. **Real-provider turn.** Once keys exist, a consented non-personal script must run in both
   directions (`docs/INTEGRATION-GATES.md` gate #7). A health endpoint or a fixture run is not
   that evidence.

## 7. References

- ADR-001 — [`0001-speech-translation.md`](0001-speech-translation.md)
- Deployment runbook — [`../archive/2026-11-26-doc-cap/docs/RUNBOOK-DEPLOYMENT.md`](../archive/2026-11-26-doc-cap/docs/RUNBOOK-DEPLOYMENT.md)
- Pinned audit record — [`../archive/2026-11-26-doc-cap/docs/DEPLOYMENT-INVENTORY.md`](../archive/2026-11-26-doc-cap/docs/DEPLOYMENT-INVENTORY.md)
- Host-side docs — [`../../broker/deploy/README.md`](../../broker/deploy/README.md),
  [`../../broker/deploy/PAUSED.md`](../../broker/deploy/PAUSED.md)
- Implementation — `broker/services/speech-broker/app/{config,auth,api,ws,main}.py`;
  `broker/deploy/{hid-broker.service,issue-token.sh,enable-tailnet.sh,ws_probe.py}`
