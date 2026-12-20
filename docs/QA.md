# QA — Verification Matrix and Quality Assurance

> **Status:** Verification infrastructure in place. Current status tracked below.

This document describes the verification matrix, test commands, current status, manual QA checklist, debug API and screenshot process for Stickverse: Limit Break.

---

## Verification Commands

### Core Commands

```bash
# Type checking
npm run typecheck

# Unit and integration tests (Vitest)
npm run test

# E2E browser tests (Playwright)
npm run test:e2e

# Production build
npm run build

# Preview production build
npm run preview

# Full verification (typecheck + test + test:e2e)
npm run verify
```

### Test File Locations

| Category | Location | Runner |
| --- | --- | --- |
| Unit tests | `tests/unit/**/*.test.ts` | Vitest |
| Integration tests | `tests/integration/**/*.test.ts` | Vitest |
| E2E tests | `tests/e2e/**/*.spec.ts` | Playwright |
| AI tests | `src/ai/AI.test.ts` | Vitest (typechecked, can be wired in) |

---

## Current Verification Status

> **Note:** As a subagent, I do not run the actual tests. This section documents the expected state based on project documentation.

### TypeCheck

| Command | Status | Notes |
| --- | --- | --- |
| `npm run typecheck` | ⚠️ Pending | TypeScript strict mode; may have WIP diagnostics in `src/ai` and `src/ui` |

**Expected:** Should pass with no errors for production. Known WIP diagnostics in AI and UI modules need resolution.

### Unit Tests (Vitest)

| Suite | Status | Coverage |
| --- | --- | --- |
| Geometry | ⚠️ Pending | Hitbox/hurtbox math in `src/combat/geometry.ts` |
| Frame timing | ⚠️ Pending | Move timing, startup/active/recovery |
| Damage/energy | ⚠️ Pending | Damage calculation, energy costs |
| Buffers | ⚠️ Pending | Input buffer, move buffer |
| AI determinism | ⚠️ Pending | `src/ai/AI.test.ts` covers determinism |

**Expected:** All unit tests should pass. AI test can be included when wired into verification suite.

### E2E Tests (Playwright)

| Test | Status | Description |
| --- | --- | --- |
| Boot | ⚠️ Pending | Application starts, no errors |
| Menu navigation | ⚠️ Pending | Main menu to character select |
| Character select | ⚠️ Pending | Select fighter, confirm |
| Battle start | ⚠️ Pending | Fight begins, both fighters visible |
| Normals | ⚠️ Pending | All 8 normals executable |
| Specials | ⚠️ Pending | All 4 specials executable |
| Ultimate | ⚠️ Pending | Cinematic ultimate triggers at 100 meter |
| KO | ⚠️ Pending | KO state, ragdoll, round end |
| Rematch | ⚠️ Pending | Rematch works, new fight starts |
| Mobile layout | ⚠️ Pending | 390×844 and 844×390 layouts |

**Expected:** All E2E tests should pass with no console errors or unhandled promise rejections.

### Build

| Command | Status | Notes |
| --- | --- | --- |
| `npm run build` | ⚠️ Pending | TypeScript compilation + Vite build |
| Production output | ⚠️ Pending | Static files in `dist/` |
| GitHub Pages ready | ⚠️ Pending | `base: './'` configured |

**Expected:** Build should complete successfully with no errors. Output is GitHub Pages-ready but **not deployed** without explicit approval.

---

## Manual QA Checklist

### Desktop (1280×720 minimum)

- [ ] Menu → character select → battle → round end → rematch works with mouse
- [ ] Menu → character select → battle → round end → rematch works with keyboard
- [ ] No console errors or unhandled promise rejections
- [ ] All 8 normals executable and visible in move list
- [ ] All 4 specials executable and visible in move list
- [ ] Ultimate executable at 100 meter
- [ ] Hits, blocks, parries work correctly
- [ ] KO, ragdoll and debris work
- [ ] CPU fights back, adapts, blocks, punishes
- [ ] CPU uses specials and ultimate
- [ ] Screenshots captured and visually inspected

### Mobile (390×844-tall / 844×390-wide)

- [ ] Touch controls appear and work
- [ ] Character select usable with touch
- [ ] Battle controls usable with touch
- [ ] All 8 normals executable with touch
- [ ] All 4 specials executable with touch
- [ ] Ultimate executable with touch
- [ ] No layout overlap or clipping
- [ ] Screenshots captured and visually inspected

### Gamepad

- [ ] Auto-detected on connection
- [ ] All buttons mapped correctly
- [ ] Movement responsive
- [ ] Attacks register correctly
- [ ] Specials and ultimate work
- [ ] Menu navigation works

---

## Debug API

### Core Debug

| Function | Description |
| --- | --- |
| `DEBUG.enabled` | Global debug flag |
| `DEBUG.log(...)` | Debug logging |
| `DEBUG.assert(condition, message)` | Debug assertions |
| `DEBUG.trace(label)` | Performance tracing |

### Combat Debug

| Function | Description |
| --- | --- |
| `battle.debug = true` | Enable combat debug logging |
| `battle.dumpState()` | Log current battle state |
| `battle.dumpFighter(side)` | Log fighter state for side |
| `fighter.dumpMoves()` | Log all moves for fighter |

### Input Debug

| Function | Description |
| --- | --- |
| `inputManager.debug = true` | Log all input frames |
| `inputManager.dumpBuffer()` | Log current input buffer |

### AI Debug

| Function | Description |
| --- | --- |
| `ai.debug = true` | Enable AI decision logging |
| `ai.dumpHabits()` | Log learned player habits |
| `ai.dumpPlan()` | Log current AI plan |

### Physics Debug

| Function | Description |
| --- | --- |
| `physics.debug = true` | Enable physics debug logging |
| `physics.dumpBodies()` | Log all physics bodies |
| `physics.drawDebug()` | Draw physics debug visualization |

### VFX Debug

| Function | Description |
| --- | --- |
| `vfx.debug = true` | Enable VFX debug logging |
| `vfx.dumpParticles()` | Log particle counts |
| `vfx.dumpDrawCalls()` | Log draw call counts |

### Camera Debug

| Function | Description |
| --- | --- |
| `camera.debug = true` | Enable camera debug logging |
| `camera.dumpState()` | Log camera state |

---

## Screenshot Process

### Capture Commands

```bash
# Capture desktop screenshot
node tools/shot.mjs http://127.0.0.1:4173/ screenshots/final-desktop.png 1280 720 6000

# Capture mobile portrait screenshot
node tools/shot.mjs http://127.0.0.1:4173/ screenshots/final-mobile.png 390 844 6000

# Capture mobile landscape screenshot
node tools/shot.mjs http://127.0.0.1:4173/ screenshots/final-mobile-land.png 844 390 6000
```

### Screenshot Tool (tools/shot.mjs)

```javascript
// Usage: node tools/shot.mjs <url> <output> <width> <height> <delay>
// - url: URL to capture
// - output: Output file path
// - width: Viewport width
// - height: Viewport height
// - delay: Delay in ms before capture (for page load)
```

### Required Screenshots

| Name | Dimensions | Description |
| --- | --- | --- |
| `screenshots/menu-desktop.png` | 1280×720 | Main menu |
| `screenshots/select-desktop.png` | 1280×720 | Character select |
| `screenshots/fight-desktop.png` | 1280×720 | Battle in progress |
| `screenshots/ultimate-desktop.png` | 1280×720 | Cinematic ultimate |
| `screenshots/ko-desktop.png` | 1280×720 | KO state |
| `screenshots/menu-mobile.png` | 390×844 | Main menu (portrait) |
| `screenshots/fight-mobile.png` | 390×844 | Battle (portrait) |
| `screenshots/fight-mobile-land.png` | 844×390 | Battle (landscape) |

### Visual Inspection Checklist

- [ ] No visual glitches or artifacts
- [ ] Correct colors and contrast
- [ ] All UI elements visible and legible
- [ ] Fighter silhouettes clear
- [ ] Arena elements visible
- [ ] VFX rendering correctly
- [ ] No missing textures or black squares
- [ ] No layout overlap

---

## Quality Presets

### Preset Definitions

| Preset | DPR | Shadows | Bloom | Particle Budget | Outline | Draw Call Limit |
| --- | --- | --- | --- | --- | --- | --- |
| Low | 1.0 | Off | Off | ~239 | On | ≤ 120 |
| Medium | 1.5 | On | On | ~350 | On | ≤ 120 |
| High | 2.0 | On | On | ~450 | On | ≤ 120 |
| Ultra | 2.5 | On | On | ~550 | On | ≤ 120 |

### Mobile Target

- **Preset**: Low
- **FPS**: 60
- **Draw calls**: ≤ 120
- **Particle budget**: ~239
- **Zero runtime network requests**

---

## Performance Budget

| Metric | Target | Notes |
| --- | --- | --- |
| FPS (desktop) | 60 | At high preset |
| FPS (mobile) | 60 | At low preset |
| Draw calls | ≤ 120 | All presets |
| Particle count | ≤ 550 | Ultra preset |
| Texture memory | ≤ 256px | Theme textures |
| Bundle size | TBD | Production build |
| Load time | < 5s | Cold start |

---

## Known Issues and Risks

| ID | Status | Issue | Impact | Mitigation |
| --- | --- | --- | --- | --- |
| R1 | Open | No GPU in headless environment | Visual QA not representative | Use SwiftShader; test on real hardware |
| R2 | Open | `applyInk` converts only opaque materials | Additive VFX must stay transparent | Keep additive materials excluded from ink |
| R3 | Open | Jolt WASM bundle size | Larger initial load | Lazy-load or vendor chunk |
| R4 | Open | three-anime-style from Git tag | Lockfile must pin commit | Pin commit in lockfile |
| R5 | Open | Mobile landscape HUD | Many actions in compact space | Customizable touch layout needed |

---

## Acceptance Criteria (Definition of Done)

A milestone is **not done** until all of the following pass:

- [ ] `npm run typecheck` — no errors
- [ ] `npm run test` — all unit/integration tests pass
- [ ] `npm run test:e2e` — all browser tests pass
- [ ] `npm run build` — production build succeeds
- [ ] No console errors or unhandled promise rejections
- [ ] All required screenshots captured and inspected
- [ ] `MEMORY.md` updated with decisions, bugs, tests and next tasks
- [ ] Changes committed with descriptive message

---

## CI/CD Integration

### GitHub Actions (not yet configured)

```yaml
name: Verify
on: [push, pull_request]
jobs:
  verify:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: '22'
      - run: npm ci
      - run: npm run typecheck
      - run: npm run test
      - run: npm run test:e2e
      - run: npm run build
```

**Note:** Deployment to GitHub Pages is **intentionally not configured** and requires explicit user approval.

---

## Test Data

### Determinism Tests

- Same seed → identical simulation results
- Same input frames → identical battle state
- Same RNG seed → identical AI decisions
- Same battle seed → identical visual/AI variation

### Replay Tests

- Record input frames from a match
- Replay with same seed → identical results
- Replay with different seed → different visual/AI but same combat outcome

---

## Reporting Issues

When reporting QA issues, include:

1. **Environment**: Browser, OS, device, screen size
2. **Preset**: Quality preset used
3. **Steps**: How to reproduce
4. **Expected**: What should happen
5. **Actual**: What actually happens
6. **Screenshots**: Visual evidence if applicable
7. **Console log**: Any errors or warnings

---

## Links

- [Design Document](DESIGN.md) — Combat rules, roster, controls, visual direction
- [Research Document](RESEARCH.md) — Library evaluation and decisions
- [Attribution Document](ATTRIBUTION.md) — Third-party licenses and credits
- [AGENTS.md](../AGENTS.md) — Contributor/agent contract
- [ROADMAP.md](../ROADMAP.md) — Milestones and acceptance criteria
- [MEMORY.md](../MEMORY.md) — Live engineering journal
- [ASTRA_HANDOFF.md](../ASTRA_HANDOFF.md) — Continuation contract and known debt
