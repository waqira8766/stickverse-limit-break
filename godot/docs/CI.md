# CI — Godot rebuild verification

Workflow: `.github/workflows/godot.yml` (name: `godot-verify`).

## What it does

Triggered on push/pull_request touching `godot/**` or the workflow file itself.

| Job | Runs on | Steps |
| --- | --- | --- |
| `godot-verify` | ubuntu-latest | Install Godot **4.8-stable** headless (official `linux.x86_64.zip` from the `godotengine/godot` GitHub release, cached via `actions/cache`); `godot --headless --import` (fails on non-zero); run the orchestrator `tests/run_tests.gd`; then run **every** `godot/tests/*_test.gd` that begins with `extends SceneTree` as `godot --headless -s <script>`, collecting pass/fail per suite and failing the job if any suite fails. |
| `godot-export-linux` | ubuntu-latest | Depends on `godot-verify`. Installs matching **export templates**, then runs `--export-release "Linux Desktop"` into `godot/builds/linux/stickverse.x86_64` and uploads it as artifact `godot-linux-desktop-release` (14-day retention). |
| `browser-verify` | ubuntu-latest | `npm ci` → `npm run typecheck` → `npm run test` → `npm run build` with **Node 22** (`actions/setup-node@v4`). |

## No auto-deploy (hard rule)

This workflow **verifies and produces artifacts only**. It contains no secrets,
no deploy steps, and no Pages publishing. Per `AGENTS.md`, deployment to any
host (GitHub Pages included) requires explicit user approval and must live in a
separate, manually triggered workflow. The export job produces a CI artifact
`godot-linux-desktop-release` — that binary is for local download/testing, never
published automatically.

## Playwright E2E in CI

`browser-verify` intentionally skips `npm run test:e2e` (slow and flaky in CI).
Run it locally or in a dedicated, manually triggered workflow if needed.

## Artifact

- **Name:** `godot-linux-desktop-release`
- **Contents:** the exported `stickverse.x86_64` Linux desktop binary
  (embedded PCK, per `godot/export_presets.cfg` preset "Linux Desktop").
- Download from the run's "Artifacts" section; execute locally after
  `chmod +x`.

## Local equivalents

| CI step | Local script |
| --- | --- |
| Godot verify (import + all suites) | `godot/tools_evidence/run_checks.sh` (set `GODOT=/path/to/godot` if not at the default) |
| Export all targets | `godot/tools_build/build_all.sh` |
| Export Linux only | `godot/tools_build/build_linux.sh` |

## Adding a new test

1. Create `godot/tests/<topic>_test.gd` starting with `extends SceneTree`
   (pure logic only — no rendering, no files written; deterministic per
   `godot/CONTRACTS.md`).
2. Exit `0` on success, non-zero on failure (use `quit(1)`), and print a
   `RESULT: n/m passed` line like `tests/run_tests.gd`.
3. Nothing else is needed: the workflow's glob loop (`godot/tests/*_test.gd`
   with `extends SceneTree`) picks it up automatically. Update
   `godot/docs/QA_GODOT.md` if the suite adds coverage worth documenting.
