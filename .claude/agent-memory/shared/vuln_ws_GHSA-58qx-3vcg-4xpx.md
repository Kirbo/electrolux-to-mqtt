---
name: vuln-ws-ghsa-58qx-3vcg-4xpx
description: ws advisories (GHSA-58qx-3vcg-4xpx, GHSA-37g9-w4hg-h9qr) held by the root pnpm-workspace.yaml override ws>=8.23.0
metadata: 
  node_type: memory
  type: project
  originSessionId: 8e79790b-579f-46f5-90c1-46337a5c35c3
  modified: 2026-07-29T12:50:23.032Z
---

ws@<8.20.1 has uninitialized memory disclosure (GHSA-58qx-3vcg-4xpx, moderate). Transitive via `mqtt>ws`.

Fix applied May 2026: `overrides.ws = ">=8.20.1"` in root `pnpm-workspace.yaml` only. ws@8.20.1 is the patched version.

`telemetry-backend/pnpm-workspace.yaml` previously carried the same override but it was inert — telemetry-backend has no `ws` in its dep tree (deps: express, helmet, redis). Override removed from telemetry-backend in May 2026; lockfile diff confirmed only the stanza was removed, no resolution changed.

**Why:** mqtt's declared dep `^8.18.3` resolved to vulnerable version in lockfile; direct upgrade of mqtt not possible since latest mqtt still uses same constraint. pnpm.overrides in package.json was deprecated/ignored in pnpm 11 — migrated to pnpm-workspace.yaml in commit 21009b8 (May 2026).

**How to apply:** Keep root override in place until mqtt bumps its dep floor past 8.20.1 and lockfile naturally resolves to >=8.20.1. Then remove from root `pnpm-workspace.yaml`. Check: `grep '"ws"' node_modules/mqtt/package.json`.

Re-checked 2026-07-29 (mqtt 5.15.2): floor is still `^8.18.3`, i.e. inside the vulnerable range, so the override remains load-bearing. Resolves to ws@8.21.1. Do not remove.

Floor raised 2026-12-04 to `>=8.23.0`: GHSA-37g9-w4hg-h9qr (high, fixed in 8.23.0) failed the scheduled `audit` job on `main` (ws 8.22.1) while the override still said `>=8.20.1`. mqtt 5.17.0 still declares `^8.18.3`, so the override stays. **An override floor only covers the advisory it was written for: when a new advisory lands on the same package, raise the floor, do not rely on the lockfile having moved.**
