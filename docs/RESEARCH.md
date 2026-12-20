# RESEARCH — Library Evaluation and Decisions

> **Status:** All major library decisions finalized. Custom solutions chosen where deterministic control and zero-asset pipelines are required.

This document records the evaluation process, rationale and technical debt for all third-party libraries and major architectural decisions in Stickverse: Limit Break.

---

## Decision Summary

| Library | Version | License | Decision | Rationale |
| --- | --- | --- | --- | --- |
| Three.js | 0.186.0 | MIT | **Adopted** | Rendering foundation; r186 pinned for three-anime-style compatibility |
| Jolt Physics | 1.1.2 | MIT | **Adopted (WASM)** | Cosmetic physics only; debris, ragdolls, arena props |
| pmndrs/postprocessing | 6.39.x | Zlib | **Adopted** | Bloom, SMAA, custom impact/speed-line effects |
| @xymeow/three-anime-style | 0.4.3 | MIT | **Adopted** | Cel shading, hull outlines, painted brush maps |
| Yuka | 0.7.8 | MIT | **Adopted** | Steering/perception layer for CPU positioning |
| FastNoiseLite | 1.1.1 | MIT | **Adopted** | Deterministic canvas textures / noise masks |
| meshoptimizer | 1.3.x | MIT | **Adopted** | Runtime simplification of decorative geometry |
| Theatre.js | 0.7.2 | Apache-2.0 | **Evaluated / Excluded** | Camera choreography; excluded for determinism |
| Effekseer | N/A | N/A | **Evaluated / Excluded** | VFX; excluded for npm absence and binary asset pipeline |
| Playwright | 1.66.x | Apache-2.0 | **Adopted** | Headless WebGL QA with Chromium + SwiftShader |
| Vitest | 3.2.4 | MIT | **Adopted** | Unit/integration testing |
| Vite | 6.4.3 | MIT | **Adopted** | Build toolchain |
| TypeScript | ~5.9.3 | Apache-2.0 | **Adopted** | Type safety, strict mode |

---

## Detailed Evaluations

### Three.js r186

**Status:** Adopted, pinned

**License:** MIT

**Rationale:**
- Industry-standard WebGL abstraction
- Excellent TypeScript support
- Large ecosystem and community
- r186 specifically required by `@xymeow/three-anime-style` peer range
- Stable API surface for 2.5D fighting game needs

**Usage:**
- All rendering: fighters, arenas, VFX, UI
- Cel shading via three-anime-style integration
- Custom GLSL shaders for VFX

**Debt:**
- None; pinned version is intentional for compatibility

---

### Jolt Physics (jolt-physics)

**Status:** Adopted for cosmetic physics

**Version:** 1.1.2

**License:** MIT

**Rationale:**
- WASM build keeps GitHub Pages/static export self-contained
- Excellent performance for debris and ragdoll simulation
- No native dependencies
- `wasm-compat` entrypoint works without separate `.wasm` file

**Usage:**
- **Presentation physics only**: arena shell, lantern debris, KO ragdolls
- Combat positions, hitboxes, hurtboxes and frame data are **never** read back from Jolt
- Physics cannot change the deterministic 60 Hz fight
- Fixed 1/60 s stepping, seeded RNG for variation

**Architecture:**
- Only `JoltAdapter.ts` imports the WASM module
- Wraps `JoltInterface`, `JoltSettings`, body creation, constraints in plain numeric handles
- No `any` leaks into the rest of physics
- Fallback: if WebAssembly is missing or init throws, creates no-op world (`ready === false`)

**Debt:**
- Bundle size (~MB) acceptable for prototype
- Lazy-load or vendor chunk recommended for production

**Evaluation Notes:**
- Considered: Cannon.js, Ammo.js, Rapier
- Rejected: Cannon.js (GPL), Ammo.js (larger, older), Rapier (not yet stable in WASM at evaluation time)

---

### pmndrs/postprocessing

**Status:** Adopted

**Version:** 6.39.x

**License:** Zlib

**Rationale:**
- Lightweight, modular post-processing effects
- Excellent Three.js integration
- Bloom and SMAA effects needed for anime aesthetic
- Custom effect support for impact/speed-line effects

**Usage:**
- Bloom pass for toon look
- SMAA for anti-aliasing
- Custom GLSL effects: impact frames, speed lines, lens distortion

**Integration:**
- `EffectComposer` wraps renderer
- `AnimeScreenEffect` extends `Effect` for custom screen-space effects
- Quality presets gate bloom/SMAA/DPR

**Debt:**
- None significant

---

### @xymeow/three-anime-style

**Status:** Adopted

**Version:** 0.4.3 (from Git tag)

**License:** MIT

**Rationale:**
- Provides `applyInk` for three-tone cel materials
- Hull outlines for toon look
- Painted brush maps support
- Specifically targets Three.js r186

**Usage:**
- `applyInk` converts opaque standard materials to cel-shaded
- Custom outline hulls complement pmndrs postprocessing
- Integrates without pulling a second post-processing stack

**Installation Note:**
- Installed from Git tag: `github:xymeow/three-anime-style#v0.4.3`
- `prepare` script builds dist on install
- Lockfile must pin the commit

**Limitations:**
- `applyInk` converts only opaque standard materials
- Custom additive VFX must stay transparent and excluded from ink conversion

**Debt:**
- Git dependency; consider npm package if published

---

### Yuka

**Status:** Adopted for AI steering

**Version:** 0.7.8

**License:** MIT

**Rationale:**
- Lightweight steering/perception library
- Pure ESM, no dependencies
- Excellent for spatial AI planning
- MIT license compatible with project

**Usage:**
- `Vehicle` + `ArriveBehavior` for spacing/approach/retreat
- `FleeBehavior` and `ObstacleAvoidanceBehavior` for near-wall avoidance
- Targets clamped to arena bounds
- Fixed 1/60 s stepping to match simulation

**Architecture:**
- Only used as spatial planner for CPU
- No Yuka world, entity manager or clock created
- Vehicle re-anchored to fighter's real X each tick
- Narrow typed surface via `yuka.d.ts`

**Debt:**
- None; narrow, controlled usage

---

### FastNoiseLite

**Status:** Adopted

**Version:** 1.1.1

**License:** MIT

**Rationale:**
- Fast, deterministic noise generation
- Zero dependencies
- Small footprint
- Generates reproducible canvas textures / noise masks

**Usage:**
- Procedural canvas textures for VFX
- Noise masks for various effects
- Seeded for determinism

**Debt:**
- None

---

### meshoptimizer

**Status:** Adopted

**Version:** 1.3.x

**License:** MIT

**Rationale:**
- Runtime geometry simplification
- Excellent for decorative geometry LOD
- Zero dependencies
- Small, fast

**Usage:**
- Simplifies decorative rock geometry at low/medium presets
- Reduces draw call count and GPU load

**Debt:**
- None

---

### Theatre.js — EXCLUDED

**Status:** Evaluated and excluded

**Version:** 0.7.2

**License:** Apache-2.0

**Evaluation:**
- Editor-centric dependency
- Adds weight without runtime benefit
- Ultimate cinematics must be reproducible and unit-testable
- Custom deterministic frame-based camera timeline preferred

**Rationale for Exclusion:**
1. **Determinism requirement**: Ultimate cinematics must be reproducible
2. **Testability**: Frame-based approach is unit-testable
3. **Weight**: Editor features not needed for runtime
4. **Control**: Custom solution gives exact control over timing

**Alternative:**
- Custom `Cinematics.ts` with deterministic camera timelines
- Per-fighter cinematic scripts generated from archetypes
- Template-generated for 25 fighters (Astra debt: hand-animate each)

**Debt:**
- 25 hand-choreographed camera timelines needed for polish

---

### Effekseer — EXCLUDED

**Status:** Evaluated and excluded

**License:** N/A (proprietary runtime)

**Evaluation:**
- Not distributed on npm
- Needs binary runtime + `.efkefc` authoring
- EffekseerForWeb has no npm package
- Requires authored `.efkefc` asset files
- Separate WASM host required

**Rationale for Exclusion:**
1. **No npm package**: Cannot be installed via standard tooling
2. **Binary asset pipeline**: Requires authored `.efkefc` files
3. **Determinism**: Custom GLSL gives deterministic, art-directed results
4. **Control**: Custom solution integrates directly with Three.js

**Alternative:**
- Custom GLSL VFX in `src/vfx/`
- Procedural particles, ribbons, shockwaves, afterimages
- All effects are procedural (no images, atlases, spritesheets)

**Debt:**
- VFX authoring is code-based rather than visual editor
- Astra may add Effekseer adapter boundary if needed

---

## Testing Stack

### Vitest

**Status:** Adopted

**Version:** 3.2.4

**License:** MIT

**Rationale:**
- Fast, modern test runner
- Native ESM support
- TypeScript first-class
- Vite integration

**Usage:**
- Unit tests for geometry, frame timing, damage, energy, buffers
- Integration tests for AI determinism
- Type checking via `tsc --noEmit`

**Configuration:**
- `vitest.config.ts` includes `tests/unit/**/*.test.ts`
- `src/ai/AI.test.ts` typechecked by `tsc`, can be included when wired

---

### Playwright

**Status:** Adopted

**Version:** 1.66.x

**License:** Apache-2.0

**Rationale:**
- Full browser automation
- Chromium + SwiftShader for headless WebGL
- Excellent for E2E testing
- Can test visual rendering (screenshots)

**Usage:**
- Boot, menu, select, fight, specials, ultimate, KO, rematch
- Mobile layout testing
- Screenshot inspection

**Configuration:**
- `playwright.config.ts` for test configuration
- `npm run test:e2e` runs full suite

**Note:**
- No GPU in environment; SwiftShader used for WebGL
- Visual timing/FPS measurements not representative of real devices

---

## Build Toolchain

### Vite

**Status:** Adopted

**Version:** 6.4.3

**License:** MIT

**Rationale:**
- Fast static build
- Native ESM
- Excellent TypeScript support
- HMR for development

**Configuration:**
- `vite.config.ts` for build options
- `base: './'` for GitHub Pages readiness
- Production build to `dist/`

---

### TypeScript

**Status:** Adopted

**Version:** ~5.9.3

**License:** Apache-2.0

**Rationale:**
- Type safety for large codebase
- Strict mode enabled
- Excellent tooling support

**Configuration:**
- `tsconfig.json` with strict settings
- `tsc -b` for build verification
- `npm run typecheck` for CI

---

## Dependency Decision Matrix

| Need | Options Considered | Choice | Why |
| --- | --- | --- | --- |
| 3D Rendering | Three.js, Babylon.js, PlayCanvas | Three.js r186 | Ecosystem, compatibility, community |
| Physics | Jolt, Cannon.js, Ammo.js, Rapier | Jolt WASM | Self-contained, MIT, good performance |
| Post-processing | pmndrs, three-addon-composer | pmndrs | Modular, lightweight, good integration |
| Anime Style | three-anime-style, custom | three-anime-style + custom | Provides cel shading foundation |
| AI Steering | Yuka, custom | Yuka | Proven library, MIT, lightweight |
| Noise | FastNoiseLite, custom | FastNoiseLite | Fast, deterministic, small |
| Mesh Optimization | meshoptimizer, custom | meshoptimizer | Battle-tested, small, fast |
| Camera Animation | Theatre.js, custom | Custom | Determinism, testability, control |
| VFX | Effekseer, custom GLSL | Custom GLSL | No binary assets, deterministic, control |

---

## Technical Debt Summary

### High Priority (Astra)

1. **Animation Fidelity**: Replace procedural shared clip baselines with hand-keyed per-fighter clips, weapon trails and form-specific movesets
2. **Rig Fidelity**: 25 custom silhouette passes (hair/cloth/weapon secondary motion), form outfit/hair changes
3. **JoJo Stands**: Full synced second rigs for Stand users
4. **Ultimate Cinematics**: Hand-choreograph 25 camera timelines instead of template generation
5. **Arenas**: Five fully authored universe stages with destructible props and crowd/ambience

### Medium Priority

1. **UI Polish**: Mastery tree, unlock store, challenge browser, transformation gallery, roster pagination
2. **Balance**: Tournament-class frame data/resource normalization, hitbox debug views, counterplay passes
3. **Performance**: GPU particle batching, draw-call merging, LODs, mobile thermal budget

### Low Priority

1. **Netcode**: Rollback netcode out of scope for foundation
2. **Additional Content**: Additional fighters/stages, story mode, unlockables
3. **Asset Pipeline**: Blender/Sculpta/BoneDry/Jolteon integration (not present in environment)

---

## License Compatibility

All adopted libraries use permissive licenses compatible with MIT:

- **MIT**: Three.js, Jolt, Yuka, FastNoiseLite, meshoptimizer, Vitest, Vite
- **Zlib**: pmndrs/postprocessing
- **MIT**: @xymeow/three-anime-style
- **Apache-2.0**: TypeScript, Playwright

No GPL or restrictive licenses in the dependency tree.

---

## Verification

All library licenses verified from:
- npm package.json `license` field
- Package LICENSE/LICENSE.md files
- GitHub repository license information

See [ATTRIBUTION.md](ATTRIBUTION.md) for complete attribution table.
