# Data tooling — `tools_data/validate.gd`

Standalone data-integrity validator for everything under `godot/data/`. It is
a pure `SceneTree` script: it loads **no gameplay classes**, so it can run in
CI, on a fresh clone, or while another worker's data is mid-edit.

## Run it

```bash
godot/tools_data/validate.sh                # normal check
godot/tools_data/validate.sh --fix-dry-run  # report proposed fixes, write nothing
GODOT_BIN=/path/to/godot godot/tools_data/validate.sh   # custom binary
```

The wrapper tees full output to `godot/tools_data/last_report.txt` and exits
nonzero on any failure. Direct invocation:

```bash
godot --headless --path godot --script res://tools_data/validate.gd
```

## What is validated

| Data | Checks |
| --- | --- |
| All `.json` under `godot/data/` | parses as JSON; every number is finite (no NaN/Inf) |
| `fighters/*.json` | schema keys present with correct types; fighter ids unique across files; move ids prefixed `<fighter>_`; `normalSet`/`specials`/`ultimate`/`chains`/`forms[].upgradedSpecial` resolve to moves in the same file; stats and frame data in plausible ranges; `duration >= startup + active`; hit windows inside duration; palette/aura/appearance colours valid `#RRGGBB` |
| `cinematics/*.json` | beats monotonic by `tick`; exactly one final damage beat; referenced fighter ids exist |
| `stages.json` | exactly 6 stages; ids in the `ArenaThemeId` set (`celestial-torii`, `dragonball`, `onepiece`, `naruto`, `jojo`, `bleach`); no duplicate ids; palettes valid hex |
| `roster_manifest.json` | roster ids ↔ fighter files both directions; `starters` ⊆ roster; cinematic fighter refs resolve |
| `balance_report.json`, `ai_benchmark_report.json`, `sim_report.json` | optional; if present, referenced fighter ids exist and all numbers are finite |

Output is per-file `PASS`/`FAIL` with `file + field` error lines, then a
summary (files scanned, failure count, elapsed ms).

## Dry-run policy

`--fix-dry-run` **only reports** proposed fixes (missing keys, bad move-id
prefixes, dangling chain targets, empty palettes) as plain text. It never
writes. Automatic writes to data are forbidden: another worker may own the
file. Apply fixes by hand or in a dedicated, reviewed commit.

## CI hook

W39's workflow can call the wrapper after checkout; no Godot project import
or editor scan is needed because the script only uses `FileAccess`/`JSON`:

```yaml
- run: godot/tools_data/validate.sh
```

## Adding a new data type

1. Add the file/dir name to the table above and to `_scan_all_json` inputs
   (anything under `godot/data/` is parsed automatically).
2. Add a `_validate_<type>()` function following the existing pattern:
   collect errors via `_error(path, message)`, gaps via `_note(...)`,
   proposed fixes via `_propose_fix(...)` (only reported in dry-run mode).
3. Register the call in `_initialize()` between scanning and reporting.
4. Keep the validator dependency-free: pure JSON checks, no `class_name`
   lookups, no autoloads, no wall-clock input into pass/fail decisions.
