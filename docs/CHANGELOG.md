# Changelog — Híd

Notable changes to the **documents that decide things**. Product code changes are described in
the commit log; this file exists so a reader can tell which statement was true when, and which
document supersedes which.

Format: newest first. Each entry names the files, the decision behind the change, and what it
supersedes.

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
