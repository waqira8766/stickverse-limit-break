# Mobile boot wiring (W-F24)

How `scripts/mobile/` is contracted to come alive at boot, and what the tests
prove. Orchestrator integration (`main.gd`) is intentionally **not committed
by this wave** — the exact calls are documented here instead.

## Boot sequence main.gd must run (before the fight scene)

```gdscript
var profile := MobileProfile.detect()            # device snapshot (desktop here)
var cfg := profile.effective_config()            # recommendations + user://mobile.cfg overrides

var budget := RenderBudget.new()
add_child(budget)
budget.apply_preset(int(cfg["quality_preset"])) # presentation only (60 Hz sim untouched)

var orient := OrientationManager.new()
add_child(orient)
orient.add_listener(touch_controls.apply_layout) # relayout overlay on rotation
orient.add_listener(hud.apply_layout_for_size)   # HUD relayout on rotation
```

`apply_preset(level)` (0 low / 1 medium / 2 high) sets render scale, MSAA,
shadow-atlas size and `Engine.max_fps` — never sim state.

## Verified contract — `tests/mobile_boot_test.gd` (43/43, Godot 4.8 headless)

Run: `godot --headless --path godot -s tests/mobile_boot_test.gd`
Verified real result on this host: **RESULT: 43/43 passed, exit 0**
(`tests/mobile_test.gd` also still 29/29).

- `MobileProfile.detect()` on this container reports **desktop** and
  `detect_safe_area()` returns a **zero-inset rect** (no guessed cutouts).
- `RenderBudget.apply_preset(0/1/2)` drives `Engine.max_fps` to 60/60/0 and
  render scale 0.75/0.85/1.0 while `SimConst.FIXED_HZ` stays **60** — asserted
  after **every** level (the presentation-only invariant).
- `OrientationManager` emits `orientation_changed` exactly once per real
  rotation (390x844 → portrait, 844x390/1280x720 → landscape), is silent on
  same-orientation re-settles, and a rapid portrait↔landscape **resize storm
  emits zero signals** until geometry settles 8 frames, then exactly one
  emission (no flapping). Debounce window: `DEBOUNCE_FRAMES = 8`.
- Simulated Android profile (`device_class = "android"`) resolves to low
  preset (0), 0.75 render scale, touch overlay enabled, 60 fps cap, sim
  invariant intact.
- Test caveat: in `-s` SceneTree scripts, nodes added during `_initialize`
  are **not yet in the tree** (`is_inside_tree() == false`), so the orientation
  tests run after the first `await process_frame`.

## Touch overlay + HUD relayout — 1-line wiring (main.gd owner)

```gdscript
orient.add_listener(touch_controls.apply_layout)  # overlay reflow on rotation
orient.add_listener(hud.apply_layout_for_size)    # HUD relayout on rotation
```

`fight_scene.gd` already instantiates the W15 touch overlay (`TouchControls`,
full-rect, visible). Rotation-driven relayout is a listener registration away.

## Android export blocker (truth on this host, verified 2026-12-21)

- `ANDROID_HOME` is **unset** and no SDK exists (`/opt/android-sdk`,
  `/usr/lib/android-sdk`, `~/Android` all absent) — this is the primary
  blocker. `export_presets.cfg` **does** contain a valid `Android` preset
  (`com.stickverse.limitbreak`), so the project side is ready.
- Java: `/usr/bin/java` is OpenJDK **21** (Ubuntu 24.04 default); Godot's
  Android template requires **JDK 17**. `openjdk-17` is now installed at
  `/usr/lib/jvm/java-17-openjdk-amd64` — export must set
  `JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64`.

Exact export command once the SDK is installed:

```bash
export ANDROID_HOME=$HOME/Android/Sdk
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
godot --headless --path godot --export-release "Android" builds/stickverse.apk
```

Expected artifact: `godot/builds/stickverse.apk` (debug-signed APK; the debug
keystore lives at `~/.android/debug.keystore`, never committed). The Android
build template must be installed first
(`godot --headless --install-android-build-template`, needs SDK + network).

Fix once toolchain exists:

```bash
godot/tools_build/android_setup.sh doctor   # offline status report
sudo godot/tools_build/android_setup.sh install   # networked machine only
```

`tools_build/android_setup.sh` is generated but **not executed by this wave**
(no network installs from this wave); it installs JDK 17, cmdline-tools,
platform 34, build-tools 34.0.0 and the debug keystore when run manually on a
networked machine.
