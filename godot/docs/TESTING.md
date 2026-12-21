# Testing — Godot rebuild

All test suites are `SceneTree` scripts (they `extend SceneTree`) that print a
single summary line before quitting:

```
RESULT: <passed>/<total> passed
RESULT: <passed>/<total> passed (<skipped> skipped)
RESULT: <passed>/<total> passed, <skipped> skipped
```

## Running everything

```bash
cd godot
tools_test/run_all.sh            # reporting mode — always exits 0
tools_test/run_all.sh --strict   # CI mode — exits 1 if any suite fails/crashes
```

The runner:

1. Runs `--headless --import` once to refresh `res://` caches.
2. Discovers every suite: any `godot/tests/*_test.gd` or
   `godot/scripts/**/*_test.gd` containing `extends SceneTree`.
3. Runs each suite with `godot --headless -s <suite>` under
   `TIMEOUT_SECS` (default 120; override with env `TIMEOUT_SECS=300`).
4. Parses the `RESULT:` line; a suite with no `RESULT:` line or exit 124
   is reported as **CRASH** with its output tail in the report.
5. Prints one consolidated table and rewrites `docs/TEST_REPORT.md`
   (timestamp, Godot version, table, output tails).

One failing or crashing suite never aborts the run — every suite runs.

## Finding unloadable scripts

```bash
godot --headless --path godot -s tools_test/find_broken.gd
```

Prints `TRY:` before each load attempt, `BROKEN_TOTAL: N`, and one
`BROKEN: <path>` line per script under `res://scripts` / `res://tests`
that fails to load or compile. Error text appears in stderr between
markers. Catches files no test imports.

## Adding a suite

1. Create `godot/tests/<area>_test.gd` or `godot/scripts/<area>/<area>_test.gd`.
2. `extends SceneTree`, implement `_init()`, run checks, print exactly one
   `RESULT: X/Y passed` line (add `(Z skipped)` or `, Z skipped` if needed),
   then `quit(0)` on success / `quit(1)` on failure.
3. Nothing else to register — `run_all.sh` discovers it automatically.

## Strict mode in CI

Default mode always exits 0 so it can be run mid-development for reporting.
Use `--strict` in CI: the job fails if any suite reports failures or crashes
(timeout / missing `RESULT:` line). The import step failing alone does not
fail strict mode; suite results do.
