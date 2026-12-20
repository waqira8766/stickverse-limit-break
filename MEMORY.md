# MEMORY.md — project journal

> Running engineering memory. Update after every milestone. Newest milestone at the top of the log.

## Snapshot

- **Project:** Stickverse: Limit Break (original 2.5D anime stickman fighter)
- **Phase:** M2 — 25-fighter functional foundation
- **Build:** dev server renders; production build pending agent integration
- **Roster:** 25 specs across DB / One Piece / Naruto / JoJo / Bleach
- **Roster data:** Goku, One Piece (5), Naruto (5), JoJo (5), Dragon Ball (5) authored; Bleach in progress
- **Parallel workstreams:** physics, VFX, AI, audio, UI, input, rig traits, progression, procedural fighter factory
- **Branch:** `main`
- **Remote:** pending GitHub repository creation
- **Deployment:** not deployed (requires explicit approval)

## Non-negotiable decisions

| # | Decision | Rationale |
| --- | --- | --- |
| D1 | Fixed 60 Hz integer-tick combat; renderer interpolation only | Deterministic hitboxes/timing, testable without a browser |
| D2 | TypeScript + Vite + Three.js r186 | Fast static build; r186 required by `@xymeow/three-anime-style` |
| D3 | Jolt Physics `wasm-compat` | Embedded WASM keeps GitHub Pages/static export self-contained |
| D4 | Original fighters **Ryujin** (sun/energy) and **Shiro** (void/space), archetype-inspired only | Copyright safety; distinct silhouettes and identities |
| D5 | Custom shader VFX rather than Effekseer | Effekseer has no npm package; runtime requires authored `.efkefc` files and a separate WASM host. Custom GLSL gives deterministic, art-directed results with no binary asset pipeline |
| D6 | Custom deterministic frame-based camera timeline rather than Theatre.js | Ultimate cinematics must be reproducible and unit-testable; editor-centric dependency adds weight without runtime benefit |
| D7 | `applyInk` from three-anime-style for cel response + custom outline hulls and pmndrs postprocessing | Integrates the library without pulling a second post-processing stack |
| D8 | Audio is synthesized in WebAudio | Zero licensing risk, zero network, adaptive intensity |
| D9 | CPU emits the same `InputFrame` type as a human | Fairness, replayability and easier tests |
| D10 | GitHub Pages-ready `base: './'`, but **no deploy** until approval | User requirement |

## Research conclusions

- **JoltPhysics.js** 1.1.2 — MIT; ESM; `wasm-compat` entrypoint works without a separate `.wasm`. Use for debris, lanterns, ragdoll and arena props, not the deterministic fighter controller.
- **Three.js** 0.186.0 — MIT; pinned for three-anime-style peer range.
- **EffekseerForWeb** — not distributed on npm; needs binary runtime + `.efkefc` authoring. Excluded (D5).
- **pmndrs/postprocessing** 6.39.x — Zlib; bloom, SMAA, custom impact/speed-line effects.
- **meshoptimizer** 1.3.x — MIT; runtime simplification of decorative rock geometry at low/medium presets.
- **FastNoiseLite** (`fastnoise-lite` 1.1.1) — MIT; generates deterministic canvas textures / noise masks.
- **Theatre.js** 0.7.2 — Apache-2.0; evaluated for camera choreography, excluded (D6).
- **Yuka** 0.7.8 — MIT; steering/perception layer for CPU positioning.
- **three-anime-style** 0.4.3 — MIT; installed from Git tag; peer Three ~0.186. Use `applyInk` for three-tone cel materials. Its `InkPass` is Three-addon-composer based, so we use hull outlines + pmndrs instead.
- **Playwright** 1.66.x — Apache-2.0; Chromium + SwiftShader for headless WebGL QA.

## Scope expansion — 25 fighters + progression

The user expanded the prototype into a functional 25-fighter fan foundation across five universes, plus mastery, unlocks, upgrade trees and form-specific moves. Visual fidelity is explicitly deferred to Astra; the contract is complete systems, modular foundation, documentation of debt.

### Added decisions

| # | Decision | Rationale |
| --- | --- | --- |
| D11 | Fan prototype uses requested character/move names; no copied art/audio/long quotes; not for commercial release | IP is unlicensed; all visuals/audio remain procedural/original |
| D12 | Roster is data-first: `FighterSpec` → `Factory` → `FighterDefinition` | 25 fighters without duplicating combat code; scalable to Astra |
| D13 | Forms are sequential temporary upgrades with stat multipliers + one upgraded special | Functional baseline for 50+ forms; full form movesets documented as Astra debt |
| D14 | Procedural clip factory generates per-fighter animation variants | 325+ move clips cannot be hand-keyed without sacrificing the functional foundation; uniqueness via motion profiles/timing/weapons |
| D15 | Progression uses IndexedDB (versioned) with localStorage/memory fallback | Offline-only, future-proof saves |
| D16 | 5 starting fighters; rest unlocked with earned currency/challenges | Avoid pay-to-win; all 25 data-complete from day one |
| D17 | Effekseer not adopted; custom GLSL VFX is the prototype path, with an adapter boundary for Astra | Effekseer has no npm package and needs authored `.efkefc` assets; documented in RESEARCH |
| D18 | Character select/battle load only 2 rigs at a time, roster is lazy-built | 25 fully compiled rigs/clips would waste memory and boot time |

### New interfaces

- `src/fighters/roster/Shared.ts` — `FighterSpec`, `FormBlueprint`, universe metadata, 25 ids.
- `src/fighters/types.ts` — `FighterDefinition` now supports `universe`, `rosterSpec`, `forms`.
- `src/combat/MoveTypes.ts` — `AbilityData` generic ability tuning.
- `FighterSim` — `availableForms`, `formIndex`, `form()`, `formSpecial()`, `damageMultiplier`, `defenseMultiplier`, `speedMultiplier`; forms cycle on T and consume 50 meter.
- `Cinematics.ts` — `getUltimateScript(definition)` generates per-fighter cinematic timelines from ultimate archetypes; legacy Ryujin/Shiro scripts preserved.

### Roster status

| Universe | Data | Rig silhouette | Clips/moves | Forms |
| --- | --- | --- | --- | --- |
| Dragon Ball | 5/5 authored | via shared rig trait pass | factory pending | authored |
| One Piece | 5/5 authored | via shared rig trait pass | factory pending | authored |
| Naruto | 5/5 authored | via shared rig trait pass | factory pending | authored |
| JoJo | 5/5 authored | via shared rig trait pass | factory pending | authored |
| Bleach | in progress | via shared rig trait pass | factory pending | in progress |

### Known debt introduced by expansion

- Procedural per-fighter clips are a baseline; Astra should replace with bespoke keyframes/weapon trails.
- Forms currently tint aura/apply emissive + upgrade one special; unique outfits/movesets per form still need authoring.
- Stands (JoJo) are baseline VFX/silhouette support, not full synced second rigs.
- 25 unique ultimate camera packages are template-generated; Astra should hand-animate each.
- Five arenas are a stretch target; one core arena is functional.

## Progress

### M0 — discovery + scaffold (in progress)
- [x] Inspected hardware/network: 4 vCPU, 31 GB RAM, no GPU, Node 22, authenticated `gh`.
- [x] Verified npm availability/licenses/peer ranges for candidate libraries.
- [x] Created directory structure and initial config.
- [ ] Dependency install verified.
- [ ] Jolt + three-anime + WebGL smoke test.
- [ ] Docs/attribution/roadmap.
- [ ] First commit + GitHub remote.

## Bugs / risks

| ID | Status | Note |
| --- | --- | --- |
| R1 | open | No GPU. Headless Chromium needs SwiftShader; visual timing/FPS measurements are not representative of real devices |
| R2 | open | `applyInk` converts only opaque standard materials; custom additive VFX must stay transparent and excluded |
| R3 | open | Jolt WASM bundle size (~MB). Lazy-load or include in vendor chunk; acceptable for prototype |
| R4 | open | three-anime-style installed from Git tag, `prepare` builds dist on install; lockfile must pin the commit |
| R5 | open | Mobile landscape HUD has many actions; need compact, customizable touch layout and QA at 844×390 |

## Next tasks

1. Finish install, run Jolt/anime/WebGL smoke tests.
2. Implement core loop + deterministic RNG + typed events.
3. Build skeletal rig factory and arena blockout; capture first screenshots.
4. Implement combat arbiter and one complete fighter move set.
5. Expand to both fighters, specials, ultimates, AI, UI, audio.
6. Verification pass and screenshot review.
7. Commit/push milestones. Do not deploy.

## Test log

| Date | Command | Result |
| --- | --- | --- |
| 2026-12-19 | environment probe | Node 22.23.4, npm 10.8.2, 4 cores, no GPU, gh authenticated |
| 2026-12-19 | `npm view` license/version audit | all pinned libraries available; Effekseer absent from npm |
