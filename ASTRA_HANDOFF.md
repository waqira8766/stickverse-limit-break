# ASTRA_HANDOFF — Stickverse: Limit Break

> Continuation contract for Astra. This prototype establishes the full functional foundation. Polish is intentionally deferred.

## Current state (prototype baseline)

- 2.5D deterministic fighter core at fixed 60 Hz (`FighterSim`, `Battle`).
- Three.js r186 renderer, cel/ink materials, sky shader, Celestial Torii arena, camera director.
- Jolt Physics integration for debris/ragdolls (agent module; verify import path/API after merge).
- Custom GLSL VFX + pmndrs postprocessing (no Effekseer; documented research decision).
- Procedural WebAudio score/SFX.
- Adaptive CPU AI (Yuka steering + habit model).
- Keyboard/gamepad/touch input.
- 25 fighter specs across Dragon Ball, One Piece, Naruto, JoJo, Bleach.
- Data-driven fighter factory for 8 normals, 4 specials, 1 ultimate, forms, procedural per-fighter animation variants.
- Progression/persistence foundation: mastery 1–100, currency unlocks, form unlocks, upgrade tree, challenges, IndexedDB v1.
- UI: custom SVG icon system, menus, character select, HUD, mobile controls (verify final agent merge).

## Fan-prototype / legal

This is an unlicensed fan prototype using character names requested by the user. It is **not cleared for public commercial release**. Do not publish it as a commercial product without IP permissions. All art/audio is procedurally generated; no ripped game assets. Keep a build flag/rebrand path if commercialization is pursued.

## Highest-priority Astra work

1. **Verify integration** of all agent modules, remove duplicate/conflicting WIP files, typecheck, run unit/E2E, build.
2. **Animation fidelity**: replace procedural shared clip baselines with hand-keyed per-fighter clips, weapon trails and form-specific movesets.
3. **Rig fidelity**: 25 custom silhouette passes (hair/cloth/weapon secondary motion), form outfit/hair changes, JoJo Stand second rigs, Truth-Seeking Orbs, Susanoo/wings.
4. **Ultimate cinematics**: hand-choreograph 25 camera timelines instead of template generation.
5. **Arenas**: five fully authored universe stages; destructible props; crowd/ambience.
6. **UI**: mastery tree, unlock store, challenge browser, transformation gallery, roster pagination and per-fighter art.
7. **Balance**: tournament-class frame data/resource normalization, hitbox debug views, counterplay passes.
8. **Performance**: GPU particle batching, draw-call merging, LODs, mobile thermal budget.
9. **Netcode**: rollback is out of scope for this foundation.
10. **Testing**: snapshot/visual regression, full move matrix, AI difficulty sweeps, touch ergonomics.

## Architecture map

| System | Files |
| --- | --- |
| Fixed sim | `src/core/constants.ts`, `src/core/Rng.ts`, `src/fighters/FighterSim.ts`, `src/combat/Battle.ts` |
| Frame data/hitboxes | `src/combat/MoveTypes.ts`, `src/combat/geometry.ts`, `src/fighters/**` |
| Roster data | `src/fighters/roster/Shared.ts`, `universes/*.ts` |
| Roster factory | `src/fighters/roster/Factory.ts`, `ClipFactory.ts`, `PoseLibrary.ts` |
| Rig/animation | `src/fighters/Rig.ts`, `src/animation/**` |
| Abilities/ultimates | `src/abilities/**` |
| Physics | `src/physics/**` |
| VFX/post | `src/vfx/**` |
| AI | `src/ai/**` |
| Progression | `src/progression/**` |
| UI/input | `src/ui/**`, `src/input/**` |
| Arena | `src/arenas/**` |
| Entry | `src/main.ts`, `src/core/Game.ts` |

## Shared contracts

- Combat must never read render time or DOM. Use integer ticks, seed Rng.
- `FighterSpec` → `buildRosterFighter` → `FighterDefinition`; forms are `FormBlueprint[]`.
- Special abilities use `MoveDef.ability` + `MoveDef.abilityData`; generic abilities in `AbilitySystem`.
- Screen FX use `AnimeScreenEffect`; world FX use `VFXManager.attachFighters`.
- Progression profile is versioned; never break saved data without migration.
- Balance changes belong in data/blueprints, not hardcoded per-fighter branches.

## Known incomplete / placeholder baseline

- Procedural attack animations are parameterized, not fully bespoke; some universes share motion grammar.
- Transformations currently advance one form at a time with aura/stat changes and one upgraded special.
- Character selection/preview may load only one or two rigs at once; roster pagination still in progress.
- Some GPU effects under SwiftShader may be slow; visual QA on real hardware required.
- Arena count/themes may be below five depending on final merge.
- `src/ai/diagnose.test.ts`, `src/physics/_*.ts`, `src/audio` WIP may need cleanup.
- IP names stay in a clearly marked fan build; provide original-name override tables before any public release.

## Verification commands

```bash
npm run typecheck
npm run test
npm run test:e2e
npm run build
npm run preview
node tools/shot.mjs http://127.0.0.1:4173/ screenshots/final-desktop.png 1280 720 6000
```

## Definition of done for this foundation

- All 25 fighter specs resolve to playable `FighterDefinition`s with 8/4/1 moves and form hooks.
- Menu → universe/character select → battle → ultimate → KO → rematch works.
- Progression saves, unlocks a fighter/form/upgrade and persists across reload.
- Touch/gamepad/keyboard usable.
- No type errors/build errors; unit and Playwright suites pass.
- Known debt documented here and in MEMORY.md.
