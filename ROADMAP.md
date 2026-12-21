# ROADMAP

## Status

- **Current phase:** foundation closed and verified (2026-12-21; repo snapshot dated 2026-12-20).
- **Verified gates:** typecheck, 190 unit/integration tests, 17 Playwright specs, production build; 25 fighters data-complete.
- **Next phase (Astra):** fidelity — hand-keyed animation, rigs/forms, ultimate cinematics, arena art, performance, balance.
- Prioritized debt list and shared contracts: see `ASTRA_HANDOFF.md`.

## North star

A local prototype that feels like a playable anime fighting-game vertical slice: readable silhouettes, weighty handcrafted animation, crunchy hit effects, a cinematic ultimate, an arena that reacts, and a CPU that feels alive.

## M0 — Foundation (done criteria)

- [x] Tool/hardware/license audit.
- [x] Vite + TypeScript + Three.js + Jolt + postprocessing + anime library wired.
- [x] Fixed-step core, seeded RNG, event bus, debug API.
- [x] Docs, attribution, .gitignore, Git initialized.
- [x] Dependency install and WebGL/Jolt smoke test.
- [x] Initial commit, GitHub repository, remote pushed.

## M1 — Visual vertical slice

- [x] Skeletal rig factory with skinned body and ink outline.
- [x] Ryujin + Shiro silhouettes, hair, outfits, emissive eyes/aura.
- [x] Celestial Torii arena: sky, cloud sea, torii, shrine, floating rock, lanterns.
- [x] Fight camera with framing, shake, speed-based dolly.
- [x] Idle/run/jump/dash/block/hit/KO animation loops (procedural baseline; hand-keyed fidelity pending).
- [x] Screenshot review at 1280×720 and mobile landscape.
- [ ] Hand-keyed per-fighter animation replacing procedural clips (pending: Astra debt #1).

## M2 — Deterministic combat

- [x] Typed frame data, 8 normals per fighter, chains, lows/overheads, air attacks.
- [x] Hitbox/hurtbox sphere-capsule math and tests.
- [x] Block, height rules, parry, guard meter, hitstop, hitstun, knockdown.
- [x] Combo scaling, juggles, meter gain, round timer and best-of-three.
- [x] Replay/step debug controls; determinism integration test.

## M3 — Spectacle

- [x] 4 specials per fighter with cooldowns, projectiles, teleports, zones and counters.
- [x] Energy charge and Limit Break transformation states.
- [x] Cinematic ultimates with deterministic camera timelines (template-generated; bespoke choreography pending).
- [x] Aura, trails, smears, afterimages, sparks, shockwaves, impact frames, speed lines, lens distortion.
- [x] Destructible lanterns/rails with Jolt debris; KO ragdolls.
- [ ] Hand-choreographed per-fighter ultimate cinematics, all 25 (pending: Astra debt #3).

## M4 — Opponents & UX

- [x] Adaptive CPU with perception, spacing, punish, anti-air, resource use, habit model.
- [x] Title, character select, move list, settings, pause, results.
- [x] Health/energy/cooldown/combo HUD with delayed damage bar.
- [x] Keyboard remapping, gamepad, touch layout and mobile scaling.
- [x] Graphics/audio/accessibility presets.
- [x] Six selectable stages (Celestial Torii + five universe themes).
- [ ] Fully distinct authored arena art per universe (pending: currently procedural theme reskins).
- [ ] Real-device QA: physical gamepad/tablet and real-GPU profiling (pending: Astra debt #8/#9).

## M5 — Verification & delivery

- [x] Unit suite: geometry, frame timing, damage, energy, buffers, AI determinism.
- [x] Playwright: boot, menu, select, fight, specials, ultimate, KO, rematch, mobile layout.
- [x] Production build + preview served locally.
- [x] Screenshot inspection of menu, fight, ultimate, mobile; fix defects.
- [x] MEMORY.md refreshed; README accurate; push verified milestones.
- [x] GitHub Pages-ready `dist/` confirmed. **No deployment without approval.**

## Deferred quality work

Owner: **Astra**. Fidelity debt carried forward from the verified foundation.

- [ ] Hand-keyed per-fighter animation (attacks, trails, cloth/hair, hit reactions) — preserve contact ticks.
- [ ] Bespoke hand-choreographed ultimate cinematics for all 25 fighters.
- [ ] Distinct authored arena art per universe beyond the shared platform reskin.
- [ ] Real-device QA: physical gamepad/tablet sweeps and real-GPU/mobile performance profiling.

## Post-prototype (not in scope)

- Rollback netcode, online lobbies, ranked progression.
- Additional fighters/stages, story mode, unlockables.
- Asset-authoring pipeline with Blender/Sculpta/BoneDry/Jolteon (not present in this environment).
- Console/mobile store packaging.
