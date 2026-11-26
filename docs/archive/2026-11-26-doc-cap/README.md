# Documentation cap archive — 2026-11-26

Everything here was moved, not deleted, from the paths that mirrored them in the repository root
or `docs/`. The relative layout is preserved so a rollback is the reverse `git mv` and `git log
--follow` keeps working.

The active status surface is now [`../../STATUS.md`](../../STATUS.md). Decision records that
remain authoritative are in [`../../docs/adr/`](../../docs/adr/). The integration gates live in
[`../../docs/INTEGRATION-GATES.md`](../../docs/INTEGRATION-GATES.md).

Links inside the archived documents point to paths that no longer exist at their original target.
They were intentionally left frozen: re-writing them would change the bytes these documents are
cited by. Use this index or `STATUS.md` to find the current location.

| Original path | Archived path |
|---|---|
| `CHANGELOG.md` | `CHANGELOG.md` |
| `README.md` | `README.pre-cap.md` |
| `docs/BENCHMARK-LOCAL-STACK.md` | `docs/BENCHMARK-LOCAL-STACK.md` |
| `docs/DEPLOYMENT-INVENTORY.md` | `docs/DEPLOYMENT-INVENTORY.md` |
| `docs/EVIDENCE.md` | `docs/EVIDENCE.md` |
| `docs/INDEX.md` | `docs/INDEX.md` |
| `docs/LOCAL-STACK-EVIDENCE.md` | `docs/LOCAL-STACK-EVIDENCE.md` |
| `docs/RUNBOOK-DEPLOYMENT.md` | `docs/RUNBOOK-DEPLOYMENT.md` |
| `docs/RUNBOOK-LOCAL-STACK.md` | `docs/RUNBOOK-LOCAL-STACK.md` |
| `docs/SPEECH-V1-LOCAL-DELTA.md` | `docs/SPEECH-V1-LOCAL-DELTA.md` |
| `docs/upstream/translation-ux-qc.md` | `docs/upstream/translation-ux-qc.md` |
| `evidence/ios-build/BUILD-EVIDENCE.md` | `evidence/ios-build/BUILD-EVIDENCE.md` |
| `evidence/linux-swift-setup.md` | `evidence/linux-swift-setup.md` |

Files that were **kept** because they are generator inputs or active decision records:
`docs/adr/0001`–`0003`, `docs/INTEGRATION-GATES.md`, `docs/translation-ux-spec.md`,
`docs/specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md`,
`docs/specs/HID-UX-LOCAL-PROVIDER-DELTA-v1.3.md`, `docs/SPEC-GAPS.md`,
`docs/evidence/benchmark-scripts/` and the JSON behind ADR-003 §4/§5.
