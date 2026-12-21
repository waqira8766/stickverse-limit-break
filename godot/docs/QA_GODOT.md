# QA — Godot 4.8 Rebuild Verification Matrix

All commands assume repo root `godot/` and the binary at
`/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64` (override with `$GODOT`).
Evidence tooling lives in `godot/tools_evidence/`.

## 1. Headless boot (parse/import sanity)

```bash
godot --headless --path godot --import          # import; count SCRIPT ERROR lines
godot --headless --path godot --quit            # boot main scene, quit first frame
```
Pass = rc 0 and zero `SCRIPT ERROR`/`Parse Error` lines. Tolerates missing
features from unfinished workers; does not tolerate parse errors in owned files.

## 2. Unit tests

```bash
godot --headless -s tests/run_tests.gd          # prints "RESULT: N/M passed", rc 0 = all pass
bash tools_evidence/run_checks.sh               # import + run_tests + all tests/*_test.gd
```
Pass = `RESULT:` shows 0 failures and every `*_test.gd` SceneTree script PASSes.

## 3. Screenshot capture

```bash
bash tools_evidence/capture_frame.sh main /tmp/opencode/boot.png        # 1280x720
bash tools_evidence/capture_frame.sh main /tmp/opencode/boot_sm.png 480 270
```
Runs xvfb + `--write-movie` (2 s @ 60 fps), extracts frame 60 with FFmpeg.
Pass = printed PNG path exists, non-trivial size (>5 KB), visually shows the
main scene (debug label is acceptable in early waves). Verify with `read`/`file`.

## 4. mp4 recording

```bash
bash tools_evidence/record_clip.sh main /tmp/opencode/clip 5
```
Prints `<mp4> <contact-sheet.png>`. Pass = mp4 plays (`ffprobe` duration ≈ 5 s,
h264 yuv420p +faststart), sheet is a 4x2 grid of 8 distinct frames.

## 5. KO visibility check (core gameplay evidence)

1. `record_clip.sh` a fight scene for ≥ 30 s, or run the game under xvfb with
   a scripted input autoplay that drives HP to 0.
2. Verify in the contact sheet / frame captures:
   - **KO without ragdoll:** loser enters hitstun/KO flash and round banner
     appears (frame where HP bar empties is visible).
   - **KO with ragdoll:** loser's limb physics activate — no snap-to-pose.
   - **Round 2:** HP bars reset and fighters re-spawn at start positions
     (frames after the round banner differ from KO frames).
3. Save frames as `screenshots/godot_ko_<variant>.png` for the manifest.

## 6. Parity checks vs browser build

| Item | Browser (src/) | Godot (godot/) | Check |
| --- | --- | --- | --- |
| Fighters | 25 roster specs | `roster` data | unit test asserts count == 25 |
| Moves | 325 (13/fighter × 25) | same spec source | unit test asserts count == 325 |
| Forms | 74 | form metadata | unit test asserts count == 74 |
| RNG | xorshift128, seeded | `Rng.gd` | identical 64-draw streams (run_tests.gd) |
| Fixed step | 60 Hz | `FIXED_HZ == 60` (run_tests.gd) | tick counts match on same input |

Re-run `run_checks.sh` after any data regeneration; a parity regression fails
the summary and must be fixed before evidence sign-off.

## 7. Known limitations

- GL Compatibility renderer under xvfb: some post effects may differ from web.
- `--write-movie` forces fixed 60 fps capture; realtime feel is not measured.
