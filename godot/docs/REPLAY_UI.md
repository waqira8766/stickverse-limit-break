# Replay UI — W60

Replay browser + playback transport for the Godot 4.8 rebuild. Presentation
only: this module never simulates, never mutates stored replay frames, and
never branches sim behavior on UI state.

Files (all owned by W60):

| File | Role |
| --- | --- |
| `scripts/replay_ui/replay_library.gd` | Listing/metadata model (`ReplayLibrary` + `ReplayLibrary.Entry`), rename/delete, verify seams |
| `scripts/replay_ui/replay_transport.gd` | Pure tick-cursor math (`ReplayTransport`): clamping, checkpoint-snapping seek plans |
| `scripts/replay_ui/replay_browser.gd` | Browser screen (`ReplayBrowser`): list, play/verify/rename/delete, ink/gold procedural frame |
| `scripts/replay_ui/playback_hud.gd` | Transport bar (`ReplayPlaybackHud`): play/pause, step, scrub, speed, divergence lamp |
| `scripts/replay_ui/replay_menu_button.gd` | Drop-in `REPLAYS` button (`ReplayMenuButton`) |
| `scenes/replay_ui/replay_browser.tscn` | Browser scene (thin root; UI is built in code) |
| `scripts/replay_ui/replay_ui_test.gd` | Headless model tests |

## Replay JSON schema (consumed)

Identical to W38's `scripts/core/replay.gd` save format (`Replay.SCHEMA_VERSION == 1`):

```json
{
  "kind": "stickverse-replay",
  "schema": 1,
  "meta": {
    "fighter_p1": "Goku", "fighter_p2": "Vegeta",
    "stage": "celestial-torii",
    "seed": 12345,
    "duration_ticks": 3600,
    "checkpoint_interval": 30,
    "created_at": 1766265600
  },
  "frames": {
    "p1": [[held, pressed, dirX_bits, dirY_bits], ...],
    "p2": [[held, pressed, dirX_bits, dirY_bits], ...]
  },
  "checkpoints": [[tick, state_hash], ...]
}
```

Assumptions the browser relies on (all mirror `replay.gd` behavior):

- `frames` are per-tick compact frames for BOTH players; held/pressed are
  button **bitfields** (`SimConst.BTN` bits), `dirX_bits`/`dirY_bits` are the
  exact int64 bit patterns of the analog axis doubles.
- `duration_ticks` in `meta` is advisory: the **frame count is authoritative**
  (`Replay.load` and `ReplayLibrary.parse` both take `min(p1, p2)`).
- `checkpoints[i] = [tick, hash]` is the `StateHash.hash_battle` value AFTER
  `tick` sim steps (1-based); multiple entries per tick are tolerated (sorted).
- `created_at` is opaque, supplied by the recorder (unix seconds in practice);
  shown as `YYYY-MM-DD HH:MM`, never fed to the sim.
- Files live in `user://replays/*.json`. Invalid files (bad `kind`, wrong
  `schema`, non-JSON) are listed as `INVALID` with the reason, never hidden.

## Transport semantics

- The transport cursor `tick` is the **last simulated tick**; `0` is the
  pre-match initial state, `duration_ticks` the final one.
- **Play/pause** maps presentation seconds → sim ticks at `speed × 60 Hz`.
  Speed cycles `0.25 / 0.5 / 1 / 2` and is **presentation time scale only** —
  it changes how many ticks a wall-clock second consumes, never the fixed
  60 Hz tick rate and never the input frames.
- **Step forward** (`>|`): one tick; pure advance, no re-simulation
  (`resim_from == -1`).
- **Step back / any backward scrub**: the previous state was never stored —
  replays store inputs. Every backward movement re-simulates from the **last
  checkpoint at or before the target tick** (`ReplayTransport.checkpoint_before`);
  with no preceding checkpoint it re-simulates from tick 0 (initial state).
  This is the documented "back is limited to checkpoints" behavior: backward
  cost is O(ticks since checkpoint), and stored frames are only ever **read**.
- **Scrub slider**: `seek_plan(target)` clamps to `[0, duration_ticks]` and
  returns `{target, resim_from, advance_from}`. Forward seeks carry state;
  after a divergence the player should re-seek with `force_checkpoint = true`
  to rebuild state from checkpoint hashes instead of trusting the diverged run.
- **The player's obligations**: execute a plan by rewinding its battle sim to
  `resim_from` (from the checkpoint state hash snapshot it keeps, or the
  initial state when `resim_from == 0`), re-apply stored frames up to
  `target`, then call `hud.commit(target)`. Never write to the replay object
  during playback; `Replay.next_frame()` is the only frame source.
- **Divergence lamp**: feed every tick's state hash via `hud.report_hash(t, ok)`
  (or compare against `transport.checkpoint_hash_at(t)` at checkpoints). Any
  mismatch turns the lamp and frame counter red and pins the first bad tick;
  playback continues so the divergence can be inspected.

## Verify flow

1. Integrator wires a stepper: `browser.step_provider = func() -> Callable:
   return battle.step_fn()`, where
   `step_fn(p1: Dictionary, p2: Dictionary) -> Dictionary` advances the caller's
   battle exactly one 60 Hz tick and returns the battle state Dictionary.
2. `VERIFY` calls `ReplayLibrary.verify(path, step_fn)` → `Replay.verify()`
   (W38), which re-simulates every frame and compares `StateHash.hash_battle`
   at each recorded checkpoint. Result updates the entry's in-memory status
   (`UNVERIFIED → CLEAN / DIVERGED @tick`) and the browser's status line.
3. Without a provider, verify reports "No sim wired" and changes nothing.
4. **Prefer `ReplayLibrary.verify_replay(replay, step_fn, entry)` for a
   just-recorded (in-memory) replay** — it skips the disk round-trip entirely.

> **KNOWN CORE BUG (route to W38):** Godot's JSON parser returns *floats* for
> int64 literals above 2^53, so checkpoint hashes saved by `Replay.save` lose
> precision on `Replay.load`. Disk-based verify therefore flags a false
> divergence at the first checkpoint even for clean replays. W38's own
> `scripts/core/replay_test.gd` already fails 2 checks because of this
> (`clean replay verifies ok`, `divergence at first checkpoint after
> corruption`). Fix belongs in `replay.gd` (store each hash as hi/lo 32-bit
> ints or a decimal string); the W60 layer needs no change once fixed, and
> this suite's two disk-verify assertions can be tightened back to exact ticks.

## Integration points

**Drop-in button** (progression screen, mode select, pause menu):

```gdscript
const ReplayMenuButton := preload("res://scripts/replay_ui/replay_menu_button.gd")

var replays: ReplayMenuButton = ReplayMenuButton.new()
replays.step_provider = func() -> Callable: return _battle_step_fn()
replays.replay_play_requested.connect(_open_replay_player)
some_menu_column.add_child(replays)
```

Pressing it opens `ReplayBrowser` (scene when available, code-built fallback)
as a full-rect overlay on the window root. Bubble `replay_play_requested(path)`
to whatever owns replay playback; call `close_browser()` (or the browser's own
CLOSE) to dismiss.

**Browser standalone**: instantiate
`res://scenes/replay_ui/replay_browser.tscn`, set `step_provider`, connect
`play_requested` / `exit_requested`. The listing refreshes on `_ready`;
call `library.refresh()` after external file changes.

**Playback wiring sketch** (owner of the sim):

```gdscript
hud.bind_replay(replay.duration_ticks(), replay_checkpoint_array)
hud.seek_requested.connect(func(target: int, resim_from: int) -> void:
    if resim_from >= 0:
        _restore_or_resim_from(resim_from)   # from checkpoint snapshot / tick 0
    while _battle_tick < target:
        var frames := replay.next_frame()    # read-only consumption
        _state_hash_ok(_battle_step(frames[0], frames[1]))
    hud.commit(target))
hud.play_toggled.connect(func(playing): _replay_playing = playing)
hud.speed_changed.connect(func(s): _presentation_ticks_per_second = 60.0 * s)
```

## Tests

```bash
/path/to/Godot_v4.8 --headless --path godot -s scripts/replay_ui/replay_ui_test.gd
```

Covers: synthetic replay written via the real recorder; metadata parsing
(fighters/stage/seed/duration/checkpoints/created_at); date/name sort order;
rename (incl. collision + empty-name refusal) and delete; verify clean
(in-memory) and diverged (corrupted disk file); scrub clamping; backward
step/scrub snapping to checkpoints; forward step never re-simulating;
script/scene compile smoke checks. Current status: **53/53 passing** (exit 0).
