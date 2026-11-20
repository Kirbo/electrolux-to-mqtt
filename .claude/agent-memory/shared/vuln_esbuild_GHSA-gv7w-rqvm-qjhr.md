---
name: vuln-esbuild-ghsa-gv7w-rqvm-qjhr
description: esbuild <0.28.1 vulns (high GHSA-gv7w-rqvm-qjhr + low GHSA-g7r4-m6w7-qqqr) — override in telemetry-backend/pnpm-workspace.yaml only (root dropped 2026-11-20, esbuild left its tree)
metadata: 
  node_type: memory
  type: project
  originSessionId: 8e79790b-579f-46f5-90c1-46337a5c35c3
  modified: 2026-08-29T17:57:19.360Z
---

esbuild versions >=0.17.0 <0.28.1 carry two vulns: GHSA-gv7w-rqvm-qjhr (high, CVSS 8.1 — missing binary integrity verification enabling RCE via NPM_CONFIG_REGISTRY) and GHSA-g7r4-m6w7-qqqr (low, CVSS 2.5 — arbitrary file read on Windows dev server).

Fixed via `overrides: esbuild: ">=0.28.1"` in both `/home/kirbo/Projects/electrolux-to-mqtt/pnpm-workspace.yaml` and `/home/kirbo/Projects/electrolux-to-mqtt/telemetry-backend/pnpm-workspace.yaml` (added June 2026).

The vuln is transitive dev-only (via vite→esbuild and tsx→esbuild). Remove the override once vite, tsx, and vitest bump their own dep floor past 0.28.0.

**Why:** direct fix (upgrade esbuild in upstream) not yet available; override is the correct pnpm 11 pattern.

**How to apply:** Check if vite/tsx/vitest have bumped their esbuild floor to >=0.28.1 before removing the override. Run `pnpm why esbuild` to confirm resolved version.

Re-checked 2026-07-29 (tsx 4.23.1): tsx still declares `esbuild: ~0.28.0`, whose floor is the vulnerable 0.28.0, so the override remains load-bearing in both files. Resolves to esbuild@0.28.1. Do not remove.

Re-checked 2026-08-29 (vite 8.2.2, tsx 4.23.12): both still declare `esbuild: ~0.28.0` — floor unchanged, override stays. Resolves to esbuild@0.28.2.

Re-checked 2026-11-20 (vite 8.3.8, tsx 4.23.15, pnpm 12.22.0): the **root** tree no longer contains esbuild at all (root has no tsx; pnpm 12.22 pruned the orphaned tsx/esbuild lock entries), so the root override and its `allowBuilds: esbuild` entry were removed. **telemetry-backend** still needs it: tsx declares `esbuild: ~0.28.0`. If esbuild ever re-enters the root tree, re-add the override there.
