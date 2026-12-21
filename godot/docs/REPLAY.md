# Replay format & verification — W38 determinism core

The replay recorder/verifier lives in `scripts/core/replay.gd`; state hashing
in `scripts/core/state_hash.gd`. Replays store **inputs only** (plus periodic
state hashes) — never rendered state, and nothing derived from rendering,
audio, camera, quality settings or wall-clock time.

## JSON schema — version 2

```json
{
  "kind": "stickverse-replay",
  "schema": 2,
  "meta": {
    "fighter_p1": "Goku", "fighter_p2": "Vegeta",
    "stage": "celestial-torii",
    "seed": 12345,
    "duration_ticks": 3600,
    "checkpoint_interval": 30,
    "created_at": 1766265600
  },
  "frames": {
    "p1": [[held, pressed, "dirX_bits", "dirY_bits"], ...],
    "p2": [[held, pressed, "dirX_bits", "dirY_bits"], ...]
  },
  "checkpoints": [[tick, "state_hash"], ...]
}
```

### The string-hash change (schema 2)

Godot's `JSON.parse_string` returns a **float64 for every numeric literal**.
Any int64 above 2^53 loses its low bits: a 63-bit `StateHash.hash_battle`
value such as `7453011987323490123` parsed back as `7453011987323490304`, so
disk verification false-diverged at the first checkpoint. Schema 2 therefore
serialises every value that can exceed 2^53 as a **decimal string**:

- `checkpoints[i][1]` — the battle state hash — decimal **string**.
- `frames.*[j][2]` / `[j][3]` — the exact int64 double bit patterns of
  dirX/dirY — decimal **strings** (e.g. `"4613937818241073152"`).

`Replay.load` parses strings with `String.to_int()` (exact for the full int64
range, negative included) and validates canonical form via
`str(parsed) == value`; a non-canonical string is an error and decodes to 0.
In memory everything is a plain GDScript int, so hashing and verification are
unchanged.

Unchanged in schema 2: `held`/`pressed` stay numeric (small bitfields),
`meta.seed` stays numeric — **callers must keep seeds below 2^53** (project
seeds are 32-bit); `duration_ticks`, `checkpoint_interval`, `created_at`,
`tick` are small by construction.

### Exactness guarantee

`Replay.save` → `Replay.load` → `Replay.verify` round-trips bit-exactly:
- every checkpoint hash equals the recorded in-memory hash (asserted per
  checkpoint via `Replay.checkpoint_at(i)` in `replay_test.gd`);
- dirX/dirY expand to the exact recorded doubles via their int64 bit
  patterns;
- a single flipped input bit diverges at the **first checkpoint after the
  corruption** — no earlier, no later.

### Backward-compat rule

`Replay.load` accepts schemas 1..`SCHEMA_VERSION`. A schema-1 file (numeric
hashes/frame bits) loads normally but pushes a warning: those values went
through float64 and may be inexact above 2^53, so disk verify of a schema-1
file can false-diverge. Re-recording (or re-saving through the current
`Replay.save`) upgrades the file to schema 2. Precision lost to float64 is
**not** recoverable from a schema-1 file.

## Verify procedure

```bash
# exactness suite (record → save → load FROM DISK → verify → corruption):
/path/to/Godot_v4.8 --headless --path godot -s scripts/core/replay_test.gd
```

API flow: record with `Replay.record(seed, p1, p2, interval)`, capture
`Replay.checkpoint(tick, state)` as the match simulates, `save(path)`, then
`load(path).verify(step_fn)` where `step_fn(p1, p2) -> Dictionary` advances
the battle exactly one 60 Hz tick. Result:
`{ "ok", "first_divergence_tick", "expected_hash", "actual_hash" }` with
`first_divergence_tick == -1` when clean.

## W60 follow-up (schema gate)

`scripts/replay_ui/replay_library.gd` `parse()` currently rejects
`entry.schema != 1`, so schema-2 replays list as INVALID and
`scripts/replay_ui/replay_ui_test.gd` fails its metadata checks (44/53 at the
time of this change; disk verify itself is now exact). W60 owns the one-line
fix: accept `{1, 2}` (parse is field-compatible — string hashes decode via
`int()` are only used for counts/labels, and per-hash exactness lives in
`Replay.load`). The schema-1 disk-divergence caveat in
`docs/REPLAY_UI.md` is resolved by schema 2.
