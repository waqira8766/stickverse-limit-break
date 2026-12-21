# Input Remapping (W44)

`RemapPanel` — the settings-screen binding editor for both players. Lives in
`godot/scripts/ui_ext/remap_panel.gd` + `scenes/ui_ext/remap_panel.tscn`. It
does **not** touch `scripts/input/` (W15) or runtime `InputMap`; it only
produces/consumes a plain binding Dictionary that W15's InputManager applies.

## Files

| File | Class | Purpose |
| --- | --- | --- |
| `scripts/ui_ext/remap_panel.gd` | `RemapPanel` (Control) | Two-column binding editor, listen capture, persistence |
| `scenes/ui_ext/remap_panel.tscn` | — | Root Control; rows are built in code |

## Actions (per player column)

`move_left, move_right, crouch, jump, dash, block, light, heavy, special1,
special2, special3, special4, charge, transform, ultimate, pause` — 16 rows ×
2 columns (P1 | P2).

## Binding Dictionary shape

```gdscript
{
    1: {  # player keys are ints 1 and 2
        "move_left": {"type": "key", "value": KEY_A, "axis_dir": 0},
        "jump":      {"type": "joy_button", "value": JOY_BUTTON_A, "axis_dir": 0},
        "dash":      {"type": "joy_axis", "value": JOY_AXIS_TRIGGER_RIGHT, "axis_dir": 1},
        ...
    },
    2: { ... },
}
```

- `type`: `"key"` | `"joy_button"` | `"joy_axis"`
- `value`: `Key` keycode for keys, `JoyButton` index for joy buttons,
  `JoyAxis` index for axes (always ≥ 0)
- `axis_dir`: `0` for keys/buttons; `-1` or `+1` for joy axes (stick/trigger
  direction). Exactly **one** binding per action per player; P1 and P2 may
  freely share the same physical event.

## Persistence

`user://input_remap.cfg` (ConfigFile). Sections: `meta.version = 1`,
`p1`, `p2`. Each action is stored as the text `"type:value:axis_dir"`, e.g.
`move_left=key:65:0`. Load refuses files whose `version` ≠ 1 and falls back to
defaults; individual unparsable entries also fall back per-action, so callers
never receive a partial dictionary. Defaults live in
`RemapPanel.DEFAULT_BINDINGS` (key-first for P1, arrows/keypad for P2, L3/R3
for special3/4 on both).

## UI behaviour

- **Listen mode**: click or focus+Enter a row (`focus_mode = FOCUS_ALL`, so
  keyboard/gamepad traversal works via standard `ui_*` actions). The next
  `InputEventKey` (no echo), `InputEventJoypadButton`, or
  `InputEventJoypadMotion` with |value| > 0.5 is assigned. **Esc cancels**
  (consequence: the default P1 `pause` binding is Esc, but Esc can never be
  re-captured while listening). A mouse click elsewhere also cancels.
- **Duplicate warning**: assigning an event already used by another action in
  the *same* column swaps the two bindings (both stay reachable) and emits
  `duplicate_detected(player, action, existing_action)` plus a status line.
  Duplicates *across* columns are allowed.
- **Reset to defaults** button restores `DEFAULT_BINDINGS`, saves, and emits
  `bindings_changed`.
- Signals: `bindings_changed(bindings)`, `listen_started(player, action)`,
  `listen_cancelled()`, `duplicate_detected(player, action, existing_action)`.

## Public API (the W15 integration seam)

```gdscript
@onready var remap: RemapPanel = $UI/RemapPanel

# At startup (or after the panel node is ready):
var bindings: Dictionary = remap.load_bindings()   # load + merge defaults
remap.apply(bindings)                              # adopt, persist, emit
# then feed `bindings` into InputManager's player mapping.

# On every `remap.bindings_changed(bindings)`:
input_manager.set_player_bindings(bindings)  # W15's consumption point

# current state at any time:
var now: Dictionary = remap.current_bindings()
```

`apply(bindings)` runs `validate_bindings` first, logs a warning about any
problems, ignores invalid entries (falling back to defaults for them), then
saves and emits `bindings_changed` deferred.

## Validation — `RemapPanel.validate_bindings(dict) -> Array[String]`

Static self-test; empty array means the dictionary is well-formed. It reports:

- empty/non-Dictionary input, unknown player keys (only ints 1 and 2)
- missing actions per column, and entries that are not Dictionaries
- `type` outside the three allowed strings
- `value < 0`
- `joy_axis` with `axis_dir` not exactly `-1` or `+1`; keys/buttons with a
  non-zero `axis_dir`
- **duplicates within one player column** (same type:value:axis_dir on two
  actions); cross-column duplicates are intentional and not flagged

Integration call for W15's tests: `RemapPanel.validate_bindings(dict)`
returns problem strings prefixed `p<player>/<action>:` or `p<player>:`, so
failures are assertable by substring.
