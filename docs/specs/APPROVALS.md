# Owner approval ledger

All seven r1 specifications were drafts until the owner approved them. For each actual approval, record the stage, revision, spec Git blob/hash, owner, date, the exact statement or a reference to it, the accepted decision IDs and any exclusions. A change of scope invalidates the affected approvals. Keep host paths in the private local ledger.

## S00 r1 · Native shell

| Field | Value |
|---|---|
| Stage / revision | S00 r1 (docs/specs/S00.md) |
| Spec Git blob | `ae116ef7ee80738ca536b45c81fa9a8ebfb909a1` (`git hash-object`, uncommitted working tree) |
| Spec SHA-256 | `8ab5297c92ff843f046b59b0a8a419f55ae3ca3e85f3e106d2975034442cd1af` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-02 |
| Statement | "I approve S00 r1 as written in docs/specs/S00.md. Start implementing it now." |
| Accepted decisions | Only the S00 text. D10 applies only as S00 states it: the numeric minimum is selected from inspected tooling and recorded in the checkpoint. |
| Exclusions | S01–S06 are not approved. D01–D09, D11 (license) and D12 are not approved. No host-path exception is recorded. Integration and UI tests run only in GitHub CI. Stop after S00 for the owner's trial. |
