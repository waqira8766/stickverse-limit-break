# Godot 4.8 Build & Export — Stickverse: Limit Break

Worker W23 owns this pipeline. `godot/builds/` is **gitignored**; artifacts are
rebuildable, never committed.

## Prerequisites

- Godot `4.8.stable.official.6b1d9928d` binary at
  `/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64` (override with
  `GODOT_BIN`). Run `godot --headless --import` once before first export.
- Export templates installed at
  `~/.local/share/godot/export_templates/4.8.stable` (already present here —
  linux debug/release, web nothreads, android apk/aab, ios).
- `python3` (web serve smoke test), `curl`.
- Android: **blocked on this image** — see below.

## Presets (`godot/export_presets.cfg`)

| Preset | Platform | Notes |
| --- | --- | --- |
| `Linux Desktop` | `Linux` (x86_64, embedded pck) | release template |
| `Web` | `Web` (wasm, GL Compatibility) | `variant/extensions_support=false`, `variant/thread_support=false` → single-threaded, **no COOP/COEP headers required to serve** |
| `Android` | `Android` (arm64, debug apk) | prebuilt template, `gradle_build/use_gradle_build=false`, keystore fields empty |

All presets use `export_filter="all_resources"` with empty include/exclude
filters; no remote asset URLs.

## Commands

```bash
cd godot
bash tools_build/build_linux.sh     # import + export + headless boot smoke test
bash tools_build/build_web.sh       # export + serve on :8417 + curl 200 check
bash tools_build/build_android.sh   # toolchain check + APK attempt (soft-fail)
bash tools_build/build_all.sh       # all three + summary table
```

## Artifacts

| Preset | Path |
| --- | --- |
| Linux | `godot/builds/linux/stickverse.x86_64` (single file, pck embedded) |
| Web | `godot/builds/web/index.html` + `index.wasm` + `index.pck` (+ worklet/icon files) |
| Android | `godot/builds/android/stickverse.apk` |

Web sidecars are named after the export filename (`index.*`), not the game name.

## Known blockers

- **Android SDK absent.** `build_android.sh` detects a missing `ANDROID_HOME`,
  sdkmanager/build-tools and debug keystore, prints install instructions, and
  exits 0 so the pipeline continues. To unblock: install Android SDK
  cmdline-tools + platform-tools + build-tools, JDK 17, and generate
  `~/.android/debug.keystore` with `keytool` (storepass/keypass `android`).
- Mid-flight parse errors in other workers' scripts (e.g. a `derive(String)`
  type error in `scripts/training/`) do not block export — resources are
  packed regardless; only runtime scenes loading those scripts would fail.
- Linux export is large (~78 MiB as of 2026-12-21, see `EXPORT_REPORT.md`)
  because the release template embeds the full pck; expected for a fan prototype.
- The exported Linux binary also boots the fight directly:
  `./stickverse.x86_64 --headless --quit-after 120 -- --fight` prints
  `[boot] fight: goku vs naruto`, proving the fight scene + `godot/data/`
  ship inside the embedded pck.

## How Astra rebuilds

1. Ensure the Godot 4.8 binary path in `GODOT_BIN` (or the default above).
2. `bash godot/tools_build/build_all.sh`.
3. Read the summary table; exit code is non-zero only if **both** Linux and
   Web fail (Android is non-blocking).
4. To serve web locally: `python3 -m http.server 4173 -d godot/builds/web`
   then open `http://localhost:4173/` (no special headers needed —
   single-threaded build).
