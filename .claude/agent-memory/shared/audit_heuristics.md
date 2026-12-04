---
name: audit-heuristics-and-anti-patterns
description: "Grep patterns, known false-positives, and defect-density areas for this codebase"
metadata: 
  node_type: memory
  type: project
  originSessionId: 98905752-6fe7-4789-adc0-1ffdffd4ca26
  modified: 2026-11-04T05:00:00.000Z
---

## Effective grep patterns

- `grep -rn " as " src/ --include="*.ts" | grep -v "// " | grep -v "import " | grep -v "export "` — finds type assertions
- `grep -rn "catch\s*{" src/ telemetry-backend/src/` — finds empty catch blocks
- `grep -rn "parseInt\|parseFloat" src/ | grep -v "Number\."` — finds forbidden globals
- `grep -rn "console\." src/ --include="*.ts"` — finds console usage; only bootstrap files (`config.ts`, `init.ts`, `logger.ts`) permitted

## Known safe patterns (not findings)

- `normalizers.ts`: all `as OnOffState`, `as NormalizedClimateMode`, etc. preceded by `VALID_*.has()` set checks — intentional, not unsafe casts
- `mqtt.ts:11`: `config.mqtt.qos as QoS` — safe because `configSchema` enforces `int().min(0).max(2)` before this executes (comment on prior line documents the guard). (The old `?? 2` fallback was dropped as dead code in the 2026-06-01 review — schema guarantees the default; cast still required for the `0|1|2` narrowing.)
- `telemetry-backend/src/utils.ts:65-67`: the trailing `version.length > 32` check **after** the regex passes is NOT redundant — `validateTelemetryPayload`'s version regex has no upper length bound on the pre-release group, so e.g. `1.0.0-`+30 chars passes the regex at length 36 and only this check rejects it. Do not "simplify" it away. (Nearly mis-flagged as redundant in the 2026-06-01 review.)
- `electrolux.ts`: `tokenPayload as { exp: number; iat: number }` preceded by `typeof` checks both fields — safe
- `normalizers.ts`: `rawState as unknown as Appliance['properties']['reported']` preceded by `'in'` checks on `applianceState` + `dataModelVersion` — safe. It deliberately does NOT check `deviceId` (the live API omits it, and the cache drops the key); same for `isNormalizedState`. Don't "restore" either check.
- Empty catches in `logger.ts` (timezone fallback), `mqtt.ts` (JSON.parse debug log), `electrolux.ts` (URL parse fallback), `health.ts` (read failure returns false), `config.ts` (write failure uses in-memory config) — all documented
- `orchestrator.ts`: the MQTT-reconnect handler (`_registerReconnectHandler`) republishes **state only**, while the HA-birth handler (`_registerBirthHandler` → `republishAll`) republishes **discovery + state**. This asymmetry is INTENTIONAL, not duplicated-logic-gone-wrong — documented in shared memory `project_ha_birth_republish.md`. Do not flag the reconnect handler for "missing" discovery republish, and do not suggest collapsing the two into one. (Re-verified 2026-06-15 audit.)

- 2026-07-02 hardening pass (post-audit fixes) added these — do not re-flag:
  - `electrolux.ts`: `login()`/`refreshTokens()` are thin guards over `performLogin()`/`performRefreshTokens()` with shared in-flight promises; retry timeouts call `startLoginAttempt()`/`startRefreshAttempt()` directly (calling the public wrappers would deadlock/no-op — intentional).
  - `orchestrator.ts`: `pollsInFlight` Set skips a tick when the previous poll hasn't settled; `_startPolling`/`_startIntervalPolling` check instance identity (`get(id) !== appliance`), not key presence.
  - `normalizers.ts` `parseMqttCommand` is the command-boundary validator (orchestrator subscribes through it); `transformMqttCommandToApi` remains the sole denormalization authority downstream.
  - `mqtt.ts` `autoDiscovery` try/catch around JSON.parse is debug-only, documented — not silent swallowing.
  - `getApplianceState` returns `Appliance | NormalizedState | undefined`: the NormalizedState arm is the post-command skip window (healthy skip, counts as API success).
  - `canonical-stringify.ts` `JSON.stringify(value) ?? 'null'` + undefined-key filter = JSON.stringify parity, not dead code.
  - `logger.ts` uses `toLocaleString('sv-SE', …)` deliberately (locale-independent YYYY-MM-DD HH:mm:ss); `?? 'info'` on level guards partial config mocks in tests.
  - telemetry-backend `ip.ts` prefers X-Real-IP, then LAST XFF hop (first hop is client-spoofable); `rate-limit.ts` has MAX_TRACKED_IPS backstop; `regenerate()` returns `{telemetryOk, releasesOk}` and the one-shot job fails on either false.
  - Docker HEALTHCHECK imports `healthCheckEnabled` from dist/health.js (honors YAML config); `CHANGELOG.m[d]` COPY glob makes the CI-artifact file optional for local builds.
  - Compose `3001:3001` binding kept on all interfaces DELIBERATELY (NPM-in-container can't reach host 127.0.0.1 — see compose comment); flagging it needs a topology decision from the user first.

- `logger.ts` passes object args to pino as **fields** (2026-11-02, user choice: colored keys on their own lines); objects with pino-owned keys (`name`, `level`, `time`, `msg`, `err`, …), clashing keys, arrays/Maps go under `data`, `data2`, …, and extra Errors are flattened by `serializeError` (incl. a non-enumerable `cause`, recursively, cycles → `'[Circular]'`, since 2026-11-04) — intentional, not a finding. A raw `AxiosError` would still print `config.headers` via pino's err serializer (as `util.inspect` did); safe only because `handleApiRequest`/`formatAxiosError` stringify axios errors first — re-check if a new call site logs a raw axios error.

## Tooling-config migrations (verify activation, not just acceptance)

When a tooling config key changes during a dep bump (e.g. Biome `linter.rules.recommended: true` → `linter.rules.preset: "recommended"` in Biome 2.5.0), a passing `pnpm check` only proves the config *parsed* — not that rules are still *active*. An unknown/renamed key can be silently ignored. To confirm activation, lint a throwaway snippet that should trip a known recommended rule: `printf 'if (x == 1) {}' > /tmp/t.ts && pnpm biome lint /tmp/t.ts` should flag `lint/suspicious/noDoubleEquals`. If it doesn't, the preset isn't applied. (Verified correct in the 2026-06-14 audit — `preset: "recommended"` does activate the recommended set.)

## Branch-gated SonarCloud skip (not a finding)

`scripts/sonar.sh` exits 0 with "Skipping SonarCloud: branch X is not main (free tier limitation)" on any non-`main` branch. This is documented behavior, not a regression. BUT it means cognitive-complexity analysis does NOT run on non-main work — manually inspect any new/changed function for complexity > 15 when auditing a `next`-branch change set, since Sonar won't catch it.

## `scripts/sync-versions.sh` runs in a pnpm-less CI environment

The CI job `versions in sync` (`.gitlab/ci/02_test.yml`) executes this script on `alpine:latest` with only `apk add --no-cache bash git nodejs` — **there is no pnpm, and no `node_modules`**. Anything added to the script must therefore either be pure bash/node, or be guarded with `command -v <tool>`. An unguarded call emits a raw `command not found` into the CI log, which reads as a broken script when the real failure is the drift the `git diff --exit-code` gate is about to report (hit and fixed 2026-07-29).

Test any change to the script the way CI will run it:

```sh
env PATH="/usr/bin:/bin:$(dirname "$(command -v node)")" bash scripts/sync-versions.sh
```

The script must stay exit-0 and still rewrite the derived files in that environment — the git-diff gate, not the script's exit code, is what fails the job.

## Defect-density areas

- `src/electrolux.ts` — most complex; login tries two payload structures in sequence; watch for new code duplicating pattern
- `src/config.ts` — YAML vs env config loading; `handleValidationError` / `process.exit` must not run in test mode (guarded by `process.env.VITEST`)

## Telemetry-backend observations

Service is a single Node built-in `http` server (no Express, no Redis) that reads Aptabase **ClickHouse** and writes badge SVGs + `telemetry.json` to `OUTPUT_DIR` (served statically by the reverse proxy; `GET /telemetry` serves the cached in-memory JSON); legacy `POST /telemetry` forwards to Aptabase via `AptabaseForwarder`. (The old `express.json({ limit })` size-limit and Redis observations are obsolete — don't re-flag their absence.)
- Rate limiting runs **before** forwarding on `POST /telemetry` — correct per CLAUDE.md checklist.
- Request body is capped at `MAX_BODY_BYTES` (8 KB) in `readBody` (`server.ts`) → 413 + `Connection: close`; covered by a test. (Added in the 2026-06-26 audit — the cap had been missing, an OOM-the-64M-container vector.)
- The per-IP rate-limiter (`rate-limit.ts`) prunes expired entries via an amortized once-per-window sweep and exposes `size()`; covered by a test. (Added in the same audit — the map had grown unbounded.)
- New raw-`http` handlers here have no framework defaults — always confirm resource bounds (body size, per-IP map eviction) on any added endpoint.
- Multi-stage Dockerfile, dev deps stripped — correct.

## Watch patterns

### Coverage thresholds only bite when the test script asks for coverage
`vitest.config.ts` `coverage.thresholds` are checked only under `vitest run --coverage`. A package whose `"test"` script is bare `vitest run` has dead thresholds — locally and in CI. Detection: `grep -n '"test"' package.json telemetry-backend/package.json` and compare with `grep -n thresholds */vitest.config.ts`. (telemetry-backend had 90/90/80 declared since 2026-04 but unenforced until the 2026-09-15 audit; it now runs `--coverage`.)

### Read-once-then-persist state: a failed read must never become an overwrite
Any module that reads a state file once and later writes the same path back (`badge-store.ts` ↔ `peaks-history.json`) must distinguish *missing/corrupt* (start fresh is fine) from *read error* (EACCES/EIO — the file may be intact; skip the write and retry the read next cycle). Treating a transient read error as "empty" silently destroys the history on the next write. Detection: `grep -n "readFile\|writeFile" telemetry-backend/src/*.ts src/*.ts` and check every path that appears in both.

### `noUncheckedIndexedAccess` + index-style loops
`tsconfig.json` has `noUncheckedIndexedAccess: true`. `arr[i]` types as `T | undefined`; TypeScript does NOT narrow from bounds-check loop condition. Prefer `for...of` + `.entries()` over `for (let i = 0; i < arr.length; i++)`. Exception: `(T|undefined) || 0` coerces to number, accepted (see `version-checker.ts`'s `parts1[i] || 0`).

## E2E test gating vs live backends

`tests/e2e/version-checker.e2e.test.ts` "should send telemetry to backend" uses `ctx.skip()` only on `axios 400 + 'userHash length is invalid'` — signalling `ALLOW_TEST_TELEMETRY=false` on live backend. Any other error (e.g. `429` rate-limit) correctly surfaces as a test failure by design (CLAUDE.md "no silent error swallowing"). When auditing, do NOT flag 429 or similar as a code regression — it's environmental flake on the live telemetry backend, not a gating gap.

## Required-but-absent fields: check snapshots, then check the `'in'` guards

A field typed as required in `src/types.d.ts` that the live API never returns becomes `undefined` at runtime, and strict mode will not catch it. Detection — diff snapshot keys against the type:

```sh
node -e "const r=require('./tests/e2e/snapshots/comfort600/appliance-state.json').properties.reported;
  console.log(Object.keys(r).sort().join('\n'))"   # compare against Appliance['properties']['reported']
```

**Extract the type block by brace-matching, not a fixed-size slice.** `Appliance['properties']['reported']` is followed by the capabilities section, whose members are `access` / `type` / `values` / `step` / `schedulable`. A naive `src.slice(idx, idx+4000)` runs straight into it and reports those as required state fields — a false finding produced twice on 2026-07-29. Match braces from `reported: {` and filter to members at exactly 6-space indentation.

As of 2026-07-29 only three `reported` fields are required — `applianceState`, `dataModelVersion`, `networkInterface` — and all three appear in the live snapshot. A new required-but-absent field means someone added one; re-run the check.

The 2026-07-29 audit found `deviceId` this way. Two traps, both hit in that session:

1. **Trace `undefined` through every serializer, not just `JSON.stringify`.** MQTT publish uses `JSON.stringify` (drops the key harmlessly), but `Cache` uses `canonicalStringify` — a *different* path. Grep both: `grep -rn "JSON.stringify\|canonicalStringify" src/`.
2. **Fixing serialization can move the bug rather than close it.** Once `canonicalStringify` omits undefined keys, cached objects lose the key *entirely* — so any `'field' in value` type guard using that field as a discriminator starts silently returning false. Whenever a field becomes optional, grep for it in guards: `grep -rn "'<field>' in " src/`.

Corollary: any field in `normalizeBaseFields` without a `??` default is a raw passthrough that can be `undefined`. Those are the ones to check against snapshots.

## API type union maintenance

`src/types.d.ts` union values must match E2E snapshots exactly. Normalizer transforms value (e.g., `'running'` -> `'on'`): pre-normalization value belongs in `types.d.ts`, NOT post-normalization. Post-normalization values live in `src/types/normalized.ts`. Example: `applianceState` in `types.d.ts` is `'off' | 'running'`, not `'on' | 'off'`.

## `.claude/rules/` directory removed; agents folded into skills

As of 2026-04-13, `.claude/rules/` gone. The per-change-type checklists now live in the `/engineer` skill (`.claude/skills/engineer/SKILL.md`); the audit + dependency workflows live in the `/audit` + `/maintain` skills. `.claude/agents/{engineer,auditor,maintainer}.md` were removed in the 2026-06 single-agent restructure — don't reference `.claude/rules/` or `.claude/agents/` in watch patterns or audit checks.

## Doc/code sync gaps to watch

(Folded in from the former `doc_sync_gaps.md`.)
- `.claude/skills/` change → check `docs/AI_DEVELOPMENT.md` + `docs/CONTRIBUTING.md` for sync, including stale instruction-file paths.
- README env var table vs `envSchema` field list → check after config changes.
- `config.example.yml` vs `configSchema` fields → check after config changes.
- **Post-pull staleness** (two-machine repo, ~monthly cross-pulls): after fast-forwarding through upstream commits, check `.claude/` skills/memories/docs for references to files those commits deleted: `git diff --name-status --diff-filter=D ORIG_HEAD..HEAD` then grep each deleted path across `.claude/ docs/`. The 2026-08-17 audit caught the audit skill still mandating a telemetry gate for `src/migrate.ts`, deleted upstream weeks earlier.

## CI jobs must trigger on the scripts they run

When a job's logic is extracted to `scripts/*.sh`, add that script to the job's `changes:` list — otherwise editing the script skips the job that exercises it (found 2026-08-17: `versions in sync` missing `scripts/sync-versions.sh`, `try to build docker images` missing `scripts/docker-buildx-release.sh`). Detection: for each job, compare `sh scripts/...` invocations in `script:` against its `changes:` list. Exception (intentional): the RELEASE-stage jobs gate on release paths only — `compute-version.sh`, `create-gitlab-release.sh`, `generate-release-notes.sh`, and `docker-buildx-release.sh` in release jobs are deliberately absent so script edits don't cut a release; the try-build job is where buildx-script bugs get caught pre-release.

Recurred 2026-11-02 in two new shapes — check both:
- **Scripts run from shared templates/anchors** (`before_script` of `.docker_build_base`, `*ssh_deploy`, `ci/secrets.sh` → `ci/install-fnox.sh`, `scripts/bootstrap-pnpm.sh` in every node job) are invisible when you only scan each job's own `script:`. Detection: `grep -rn 'sh \(ci\|scripts\)/\|\. ci/' .gitlab-ci.yml .gitlab/ci/` and confirm each path is in some NON-release job's `changes:` (`docker build test` now covers `ci/**/*` + `.gitlab-ci.yml`).
- **Paired rule sets must stay identical**: `.rules_node_changes` and `.rules_node_changes_or_schedule` (the latter gates `install dependencies`, which the node jobs `need`). A path in only one of them makes GitLab refuse the pipeline ("needs job does not exist"). Diff the two `changes:` lists with a YAML load, not by eye.

## A fix in one script has twins — grep them

A hardening fix landed in a local script is often missing from its CI/deploy twin doing the same job. 2026-11-04: `scripts/secrets-env.sh` was made atomic (temp + `mv`) in 3aca466, but the deploy job's `.deploy_backend_env` (`.gitlab/ci/04_release.yml`) still piped `fnox export` into a truncating `cat > .env` on the server — a failed export would empty the prod `.env`. Detection after any "atomic / refuse without key / fail-first" fix: `grep -rnE "> *[^ ]*\.env|cat >" .gitlab-ci.yml .gitlab/ci/ scripts/ ci/` and check each writer of the same file.

## Mechanism migrations leave doc stragglers that grep by NAME misses

After SOPS→fnox, a grep for `sops|SOPS|.env.enc` came back clean, yet `.claude/CLAUDE.md` still said `pnpm sonar` "reads `.env`" and `docs/SONARQUBE.md` said "configure `SONAR_TOKEN` environment variable" (and claimed `pnpm sonar` runs the tests, which `scripts/sonar.sh` never did). Stragglers describe the old mechanism's BEHAVIOR, not its name. Detection: for each script whose plumbing changed, grep docs for the script/command name and re-read every sentence describing what it reads or does: `grep -rn "pnpm sonar\|<script>" .claude/CLAUDE.md docs/ README.md`.

## `sha256sum -c` passes on a malformed checksum line

GNU `sha256sum -c` only WARNS ("1 line is improperly formatted"), skips the line and exits 0 if the remaining lines match — a truncated/typo'd pin silently installs an unverified download. `--strict` fixes it on GNU but busybox lacks it, so `ci/install-fnox.sh` validates each pin as `[0-9a-f]{64}` first (added 2026-11-04). Detection: `grep -rn "sha256sum -c\|shasum -a 256 -c" ci/ scripts/ .gitlab/ docker/` and confirm the pin format is checked (or `--strict` on a GNU-only path). Test with a deliberately short pin, not only a wrong one.

## `config.yml` is gitignored — do not infer absence from git tooling

`config.yml` in project root holds real Electrolux credentials, listed in `.gitignore`. Won't appear in `git status`, `git ls-files`, or git-aware searches, but present on disk for E2E runs. Verify with direct filesystem check (`ls config.yml` or `test -f config.yml`) — never infer absence from git output.

## Pins that the "pinned by digest" sweep misses

`grep '@sha256:'` only shows what IS pinned. To find what is not (2026-12-04 audit found four):
- `grep -rnE '^# syntax=' docker telemetry-backend/Dockerfile` — the BuildKit frontend is an image too (now enforced by `check-version-sync.mjs`).
- `grep -rnE '(image|name): .*\$\{[A-Z_]*VERSION\}$' .gitlab-ci.yml .gitlab/ci/` — a tag built from a `versions.env` version without a `@${…_DIGEST}`.
- `grep -rnE 'wget|curl' .gitlab-ci.yml .gitlab/ci/` — a run-time download needs a sha256 pin in `versions.env` and a version Renovate can see (a literal `vX.Y.Z` in a URL is invisible to it and goes stale).
- An `image:` in a template that every user overrides is dead, and reads as a floating pin.

## Security override floors go stale

A `pnpm-workspace.yaml` override floor is written for one advisory. Compare each floor with the scheduled `AUDIT` pipeline on `main` (`glab api "projects/KirboDev%2Felectrolux-to-mqtt/pipelines?ref=main&source=schedule"`): a red `audit` job there is the first sign of a newer advisory on the same package, even when the branch's lockfile already resolves past it.

## `scripts/` is outside SonarCloud

`sonar.sources=src`: nothing under `scripts/` (e.g. `check-version-sync.mjs`) gets a cognitive-complexity check on any branch. Count it by hand for every new or changed function there.

