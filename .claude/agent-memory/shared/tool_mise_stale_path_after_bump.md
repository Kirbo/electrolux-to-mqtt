---
name: tool-mise-stale-path-after-bump
description: "After bumping a mise tool mid-session, the agent shell keeps the old node/fnox/age on PATH; run verification through `mise exec --`"
metadata:
  node_type: memory
  type: reference
  originSessionId: 2cd6c7b2-3720-4979-ae69-f2831f008f4f
  modified: 2026-12-03T23:46:07.426Z
---

After `versions.env` bump + `mise lock` + `mise install` inside one agent session, plain `node -v` / `fnox --version` / `age --version` still report the OLD versions: the Bash tool's shell environment was captured before the bump (observed 2026-12-04, Node 26.13.1 → 26.14.0; `mise ls --current` already showed the new ones).

**How to apply:** after any mise tool bump, run every verification command as `mise exec -- <cmd>` (e.g. `mise exec -- pnpm test`, `mise exec -- pnpm docker:test all`) so it runs on the bumped toolchain; confirm once with `mise exec -- node -v`. Related: [[tool-fnox-outside-repo-cwd]].
