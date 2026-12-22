# AGENTS.md — Stickverse: Limit Break

Contract for anyone (human or agent) changing this repository.

## Mission

Maintain a playable, extensible 2.5D anime stickman fighting game (Godot 4.8) with 25 fighters:

1. **Deterministic simulation.** Combat runs at a fixed 60 Hz in integer ticks; never depends on render frame rate.
2. **Data-driven.** Moves, frame data, hitboxes, cooldowns and AI profiles live in `godot/data/`.
3. **Fan prototype / original assets.** No ripped art, music, fonts, logos or long copied dialogue. Not licensed for commercial publication without a rebrand.
4. **Verified.** A milestone is done only when `bash godot/tools_test/run_all.sh --strict`, `godot/tools_data/validate.gd` and `bash godot/tools_asset/audit_attribution.sh` pass.

## Commands

```bash
godot --headless --path godot --import          # once, after adding class_name scripts
bash godot/tools_test/run_all.sh --strict       # all suites
godot --headless --path godot --script res://tools_data/validate.gd
bash godot/tools_asset/audit_attribution.sh
```

## Determinism rules

- All combat state advances in integer ticks (`FIXED_HZ = 60`).
- No wall-clock or render `delta` inside combat, AI or ability simulation.
- Use the seeded `Rng` (`scripts/core/rng.gd`); never `randf()`/`randi()` in simulation.
- Do not branch simulation on quality preset, screen size, device type or audio state.
- Input is sampled once per tick into an immutable frame.
- Hitstop pauses fighter/attack/projectile ticks, not VFX, camera or UI.

## Rendering rules

- Presentation never mutates combat state. Quality presets change presentation only.
- Toon look: cel shading, ink outlines, rim light. Every visible attack has anticipation, contact and follow-through.
- Mobile target: 60 fps at low preset; zero runtime network requests.

## Asset rules

- `godot/assets/**` holds only original/generated or permissively licensed content.
- Every third-party asset needs a row in `godot/docs/AUDIO_ASSETS.md` / `ATTRIBUTION_GODOT.md`; the audit script enforces counts.
- Fonts must be OFL/Apache with license text committed. No remote asset URLs at runtime.

## Code style

- Typed GDScript. Small focused modules; comments explain *why* and frame-data intent.
- Free nodes and release resources when leaving a match.
- Tests print `RESULT: <passed>/<total> passed` and exit non-zero on failure.

## Do not

- Deploy (GitHub Pages or elsewhere) without explicit user approval.
- Add copyrighted names/logos/art/music or ripped assets.
- Commit secrets, `.env`, export output (`godot/builds/`) or generated `.import` files.
