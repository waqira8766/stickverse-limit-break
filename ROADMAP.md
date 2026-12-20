# ROADMAP

## North star

A local prototype that feels like a playable anime fighting-game vertical slice: readable silhouettes, weighty handcrafted animation, crunchy hit effects, a cinematic ultimate, an arena that reacts, and a CPU that feels alive.

## M0 — Foundation (done criteria)

- [x] Tool/hardware/license audit.
- [x] Vite + TypeScript + Three.js + Jolt + postprocessing + anime library wired.
- [x] Fixed-step core, seeded RNG, event bus, debug API.
- [x] Docs, attribution, .gitignore, Git initialized.
- [ ] Dependency install and WebGL/Jolt smoke test.
- [ ] Initial commit, GitHub repository, remote pushed.

## M1 — Visual vertical slice

- [ ] Skeletal rig factory with skinned body and ink outline.
- [ ] Ryujin + Shiro silhouettes, hair, outfits, emissive eyes/aura.
- [ ] Celestial Torii arena: sky, cloud sea, torii, shrine, floating rock, lanterns.
- [ ] Fight camera with framing, shake, speed-based dolly.
- [ ] Idle/run/jump/dash/block/hit/KO animation loops.
- [ ] Screenshot review at 1280×720 and mobile landscape.

## M2 — Deterministic combat

- [ ] Typed frame data, 8 normals per fighter, chains, lows/overheads, air attacks.
- [ ] Hitbox/hurtbox sphere-capsule math and tests.
- [ ] Block, height rules, parry, guard meter, hitstop, hitstun, knockdown.
- [ ] Combo scaling, juggles, meter gain, round timer and best-of-three.
- [ ] Replay/step debug controls; determinism integration test.

## M3 — Spectacle

- [ ] 4 specials per fighter with cooldowns, projectiles, teleports, zones and counters.
- [ ] Energy charge and Limit Break transformation states.
- [ ] Two cinematic ultimates with deterministic camera timelines.
- [ ] Aura, trails, smears, afterimages, sparks, shockwaves, impact frames, speed lines, lens distortion.
- [ ] Destructible lanterns/rails with Jolt debris; KO ragdolls.

## M4 — Opponents & UX

- [ ] Adaptive CPU with perception, spacing, punish, anti-air, resource use, habit model.
- [ ] Title, character select, move list, settings, pause, results.
- [ ] Health/energy/cooldown/combo HUD with delayed damage bar.
- [ ] Keyboard remapping, gamepad, touch layout and mobile scaling.
- [ ] Graphics/audio/accessibility presets.

## M5 — Verification & delivery

- [ ] Unit suite: geometry, frame timing, damage, energy, buffers, AI determinism.
- [ ] Playwright: boot, menu, select, fight, specials, ultimate, KO, rematch, mobile layout.
- [ ] Production build + preview served locally.
- [ ] Screenshot inspection of menu, fight, ultimate, mobile; fix defects.
- [ ] MEMORY.md refreshed; README accurate; push verified milestones.
- [ ] GitHub Pages-ready `dist/` confirmed. **No deployment without approval.**

## Post-prototype (not in scope)

- Rollback netcode, online lobbies, ranked progression.
- Additional fighters/stages, story mode, unlockables.
- Asset-authoring pipeline with Blender/Sculpta/BoneDry/Jolteon (not present in this environment).
- Console/mobile store packaging.
