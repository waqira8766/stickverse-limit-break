# AGENTS.md — Stickverse: Limit Break

This file is the contract for anyone (human or agent) changing this repository.

## Mission

Build a playable, extensible 2.5D anime stickman fighting foundation with 25 fighters. The game must remain:

1. **Deterministic at the simulation layer.** Combat runs at a fixed 60 Hz and does not depend on render frame rate.
2. **Data-driven.** Moves, frame data, hitboxes, cooldowns, AI profiles and visual events live in typed data modules.
3. **Fan prototype / no ripped assets.** The user requested canonical character names for a local fan foundation. All models, rigs, animation, textures, VFX and audio must remain original/procedural. No ripped game art, music, fonts, logos or long copied dialogue. The build is **not licensed for commercial publication**; an original-name rebrand is required before any public commercial release.
4. **Verified.** A milestone is not done until `npm run typecheck`, `npm run test`, `npm run test:e2e` and `npm run build` pass.

## Commands

```bash
npm install
npm run dev            # http://localhost:5173
npm run build          # typecheck + production static build in dist/
npm run preview        # serve production build on :4173
npm run typecheck
npm run test           # Vitest unit/integration tests
npm run test:e2e       # Playwright browser gameplay tests
npm run verify         # all of the above except build
```

## Architecture map

| Area | Responsibility |
| --- | --- |
| `src/core` | game state machine, fixed-step loop, deterministic RNG, event bus, settings, debug API |
| `src/physics` | Jolt WASM lifecycle, static colliders, debris, lantern pillars, ragdolls |
| `src/combat` | combat arbiter, frame data types, hitbox/hurtbox math, damage/energy/block/parry/combo rules |
| `src/fighters` | fighter runtime, skeletal rig, legacy handcrafted fighters, roster spec → definition factory |
| `src/fighters/roster` | 25 specs, universe metadata, procedural clips/moves |
| `src/progression` | IndexedDB profile, mastery, unlock economics, upgrade effects |
| `src/animation` | pose library, clip player, easing, procedural locomotion, smear/hitstop timing hooks |
| `src/abilities` | projectiles, teleports, zones, transformations, cinematic ultimate timelines |
| `src/vfx` | pooled particles, aura shaders, trails, shockwaves, afterimages, impact decals, post FX |
| `src/camera` | fight camera, shake, cinematic camera director |
| `src/ai` | adaptive CPU controller + Yuka steering intent |
| `src/audio` | procedural WebAudio SFX and adaptive music |
| `src/arenas` | Celestial Torii arena, destructibles, sky, cloud sea, ambience |
| `src/input` | keyboard, gamepad, touch, remapping, input buffer |
| `src/ui` | DOM HUD, menus, character select, settings, results, touch layout |
| `src/main.ts` | boot + wiring only |

## Determinism rules

- `FIXED_HZ = 60`; all combat state advances in integer ticks.
- Never read `performance.now()` or render `delta` inside combat, AI or ability simulation.
- Use `Rng` (xorshift) seeded per match for visual/AI variation. Math.random is forbidden in simulation.
- Do not branch simulation on quality presets, screen size, gamepad type or audio state.
- Hitbox/hurtbox math must use pure functions from `src/combat/geometry.ts`.
- Input is sampled once per simulation tick into an immutable `InputFrame`.
- Hitstop pauses fighter/attack/projectile ticks, not VFX presentation, camera or UI.

## Rendering rules

- Renderer is a presentation consumer only. It must never mutate combat state.
- Three.js r186 is pinned because `@xymeow/three-anime-style` targets it.
- Toon look: three-tone cel materials, ink outlines, saturated rim light, low fog, bloom. Avoid flat default PBR.
- Every visible attack needs anticipation, contact effects and follow-through. No T-pose or unkeyed interpolation. Roster clips are procedural baselines; do not regress their contact timing.
- Quality presets may only change presentation (DPR, shadows, bloom, particle budget, outline).
- Mobile target: 60 fps budget at low preset, ≤ 120 draw calls, zero runtime network requests.

## Asset rules

- `assets/models`, `rigs`, `animations`, `textures`, `shaders`, `particles`, `audio` contain only original/generated or permissively licensed content.
- Every third-party asset needs a row in `docs/ATTRIBUTION.md` (name, author, license, URL, modifications).
- Generated assets are reproducible via `tools/` or `scripts/`. Do not hand-wave provenance.
- Fonts must be OFL/Apache and committed with their license text.
- No remote asset URLs at runtime.

## QA checklist (every milestone)

- [ ] Menu → character select → battle → round end → rematch works with mouse/touch and keyboard.
- [ ] No console errors or unhandled promise rejections.
- [ ] All 8 normals, 4 specials and ultimate are executable and visible in the move list for all 25 fighters.
- [ ] Unlock, mastery, form and upgrade saves survive reload.
- [ ] Hits, blocks, parries, counters, KO, ragdoll and debris work.
- [ ] CPU fights back, adapts, blocks, punishes and uses specials/ultimate.
- [ ] Desktop and 390×844-tall / 844×390-wide mobile layouts usable.
- [ ] Screenshots captured in `screenshots/` and visually inspected.
- [ ] `MEMORY.md` updated with decisions, bugs, tests and next tasks.
- [ ] Changes committed with a descriptive message.

## Code style

- TypeScript strict. Prefer small pure modules over god classes.
- No `any` unless wrapping an untyped WASM boundary; isolate those in adapters.
- Comments explain *why* and frame-data intent, not obvious syntax.
- Use `readonly` for move data, unit vectors and settings.
- Dispose Three.js resources, audio nodes and Jolt bodies when leaving a match.
- Keep `main.ts` under ~150 lines.

## Do not

- Deploy to GitHub Pages or any host without explicit user approval.
- Add copyrighted character names, logos, art, music or ripped game assets.
- Add a dependency that is not used or documented.
- Replace handcrafted animation with unmodified Mixamo/asset-store clips.
- Commit secrets, `.env`, build output or Playwright artifacts.
