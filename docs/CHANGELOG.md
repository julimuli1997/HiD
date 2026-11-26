# Changelog — Híd

Notable changes to the **documents that decide things**. Product code changes are described in
the commit log; this file exists so a reader can tell which statement was true when, and which
document supersedes which.

Format: newest first. Each entry names the files, the decision behind the change, and what it
supersedes.

## 2026-11-26 — Broker completed and deployed on the tailnet (`e278667`)

**What changed:** the host-side blocker the previous entry handed off is fixed, and the deployment
is now reachable at its documented origin.

- `personal` mode reads provider keys from the process environment again (the resolver defaulted
  to an empty mapping, so the env file was never consulted). Still double-gated by
  `BROKER_ALLOW_ENV_SECRETS=1`, never a fixture fallback. Proven on the deployed service with
  dummy keys (`providers=azure/azure/azure`), then the keys were removed again.
- Exact-path routing: `redirect_slashes=False`. Starlette's automatic slash redirect answered with
  an absolute `Location` built from the request URL — `http://…` behind the TLS terminator, which
  the app's ATS rule rejects. Unknown paths, including trailing-slash variants, are a plain 404.
- `+9` tests (183 passed / 2 skipped): env keys present/absent/partial/double-opt-in,
  digest-rotation revocation, WSS denial codes, connection-ceiling release, per-identity rate
  limit, no slash redirect. A session-wide fixture keeps ambient `AZURE_*` variables from turning
  the cloud "refused without credentials" tests into real provider calls.
- Deployment: unit restarted into `e278667` (three controlled restarts, each health-checked);
  `tailscale serve --bg --https=443 http://127.0.0.1:8090` published the origin tailnet-only;
  `ws_probe.py` and the endpoint matrix (`acceptance_probe.py`) PASS over HTTPS/WSS.

| File | Change |
|---|---|
| `docs/DEPLOYMENT-INVENTORY.md` | pin `e278667`; exposure, health, evidence and non-verified sections updated |
| `docs/RUNBOOK-DEPLOYMENT.md` | §1 pin, §3 probe over the published origin, §6.1 rewritten as a fix record, §7 publication done, §11 suite count |
| `docs/adr/0002-home-hosting.md` | §3 verified state, §6 open items |
| `docs/CHANGELOG.md` | this entry |

**Still open, unchanged in kind:** the two provider keys are empty (owner action, West Europe),
the real-provider turn is unproven by definition, and no iPhone-side evidence exists (`your-phone`
offline). Host readiness ≠ provider readiness ≠ release approval; independent QC is `t_ef222305`.

## 2026-11-26 — Hosting moved to the owner's host (ADR-002)

**Decision:** the Azure hosting pipeline (Container Apps, Key Vault, managed identity, Table
Storage auth registry) is withdrawn. The existing broker on `your-host` is the deployment:
systemd user unit `hid-broker.service`, loopback `127.0.0.1:8090`, published only to the owner's
tailnet by `tailscale serve`, one static bearer token verified by digest, provider credentials in
a 0600 env file. Azure AI Speech and Translator stay as external providers; whether their keys
exist is tracked separately from whether the host works.

| File | Change |
|---|---|
| `docs/adr/0002-home-hosting.md` | **new** — ADR-002. Supersedes ADR-001 §2 (hosting sentence, `Broker runtime` row), §11.3, §11.4, §9's Container Apps/Key Vault transport sentence, and gate #5 as written |
| `docs/RUNBOOK-DEPLOYMENT.md` | **new** — verify / lifecycle / token issue+rotate / provider provisioning / tailnet publication / rollback / failure-code table |
| `docs/DEPLOYMENT-INVENTORY.md` | **new** — pinned audit: commit `28bc68f`, clean tree, unit and port, endpoint-auth-status contract, command-level evidence, explicit non-verified list |
| `docs/INDEX.md` | links ADR-002, the runbook and the inventory; status paragraph now states host-vs-provider readiness; **7 broken relative links repaired** (the index is at `docs/`, but its links were written repo-root-relative) |
| `docs/INTEGRATION-GATES.md` | gate #5 split into **5a provider credentials** (still open) and **5b hosting** (decided; nothing to build in the cloud); new "Gate #5" section; "the broker itself" no longer described as an external bundle |
| `docs/CHANGELOG.md` | **new** — this file |
| `broker/deploy/PAUSED.md` | stale blocker corrected: the `sudo tailscale set --operator` step is **already done**; the `personal`-mode env-wiring defect recorded; points at the runbook |
| `broker/docs/adr/0001-speech-translation.md` | superseded-notice banner: hosting (§11.3–§11.4), the third `personal` mode (§9) and the withdrawn App Attest gate (§11.5) |

**Verified while writing this (not assumed):** 174 passed / 2 skipped at `28bc68f`; `/v1/healthz`
= `200 mode=personal attest=not_used providers=unconfigured`; `401 auth.unauthorized` vs
`401 auth.token_invalid` vs `503 cloud.not_configured` for missing / wrong / correct credentials;
both minting endpoints `503 auth.attest_unavailable`; `/openapi.json` `404`; `ws_probe.py` PASS on
loopback; token file ↔ configured digest agreement.

**Found and handed off:** `personal` mode never reads provider keys from the environment
(`app/main.py:64` + `app/secrets.py:42`); filling in the owner's keys would currently change
nothing. Owned by `t_94c39bb7` (test-first), documented in runbook §6.1.

**Not changed:** no code, no unit, no config, no service restart, no `tailscale serve`. The
running service is untouched and still at `28bc68f`. No release approval is implied.

## 2026-11-25 — Deployment parked (`28bc68f`)

`broker/deploy/PAUSED.md` records what runs, what is verified, and the remaining human steps.
`7d48bf8` added `broker/deploy/enable-tailnet.sh`; `d71ef0f` added `BROKER_MODE=personal` with
the static-bearer contract, the deploy files and 24 new tests (150 → 174 passing).

## 2026-11-24 — Personal sideload, App Attest removed

Owner override (author `desktop`, `t_73f156fd` comment 156, 21:39 UTC): App Attest is stripped,
authentication becomes one static bearer token kept device-only in the Keychain, signing moves to
the free Personal Team `MGUHXFAC67`. Reflected in ADR-001 §2 and §11.5 and in gate #4 of
`docs/INTEGRATION-GATES.md`. The Container Apps hosting text was **not** touched by that change —
that is what ADR-002 supersedes.

## 2026-11-24 — Initial import

`docs/INDEX.md`, `docs/EVIDENCE.md`, `docs/INTEGRATION-GATES.md`, `docs/SPEC-GAPS.md`,
`docs/translation-ux-spec.md`, `docs/adr/0001-speech-translation.md` (vendored ADR-001 from the
pipeline bundle `t_cec4ab1b`), `docs/upstream/`, `Sources/`, `Tests/`, `tools/`, `project.yml`.
