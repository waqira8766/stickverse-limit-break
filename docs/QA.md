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
| AI tests | `src/ai/AI.test.ts` | Vitest, included in the unit suite |

---

## Current Verification Status (foundation closure)

| Gate | Result |
| --- | --- |
| `npm run typecheck` (`tsc --noEmit`) | **Pass** |
| `npm run test` | **190/190 pass** across 11 files |
| `npm run build` (`tsc -b && vite build`) | **Pass** |
| `npm run test:e2e` discovery | **17 specs in 6 files** |
| Integrated browser run | Title, 25-roster select, battle + visible rigs, HUD, pause, results/rematch verified; no JS errors |
| GitHub Pages output | Static `dist/` with `base: './'`; published on the `gh-pages` branch at https://waqira8766.github.io/stickverse-limit-break/ |

### What the suites cover

- **Combat geometry and frame data:** sphere/capsule hits, facing mirroring, low/overhead guard rules, combo scaling, move windows, chain validity, per-move clips.
- **Battle integration:** intro/round flow, light/heavy/special execution, blocking, meter spend, deterministic replay, cinematic ultimate, KO and match advance.
- **Roster matrix:** all 25 definitions build with 13 moves/31 clips, 74 forms, point-blank light/heavy/all specials, transforms, AI matches and replays.
- **Forms:** cycle, multipliers, upgraded special, expiry, gating and interruption/refund.
- **Physics:** real Jolt world, arena colliders, debris pooling/culling, ragdolls, stability and no-op fallback.
- **Progression:** starters, currency gating, purchases, form/upgrade gates, rewards, `canStartMatch`, save/export/parse round-trip, corrupt-data normalization.
- **AI:** deterministic AI-vs-AI and AI-vs-idle, no illegal edges, finite state, rematch; benchmark hits/KOs across roster pairs.
- **Camera/input:** framing modes, teleport snapping, deterministic shake; keyboard/gamepad edge handling and multi-source merge.
- **E2E:** boot, title/menu, 25 cards + universe filters, select → battle → HUD, pause, touch overlay/fullscreen, results and rematch.

### Environment caveats

- SwiftShader software rendering can take ~40s for the first frame and makes the fixed loop advance slowly; E2E helpers use `lite=1`, low quality and generous phase timeouts.
- Because of the slow first frame, run `npm run verify` with generous timeouts; a full E2E pass in this sandbox is load-sensitive and is not a reliable proxy for real-device timing.
- Real-GPU, real tablet and physical gamepad QA are still recommended; see `ASTRA_HANDOFF.md`.
- The Pages build is published on the `gh-pages` branch; refreshing it requires explicit user approval, and Pages deployment automation is intentionally not configured.

### Last verified

- **Date:** 2026-12-21
- **Commands run:** `npm run typecheck`, `npm run test`, `npx playwright test --list`, `npm run build`
- **Results:** typecheck pass; 190/190 unit/integration tests pass across 11 files; 17 E2E specs discovered across 6 files; production build pass.
- E2E execution is sensitive to sandbox load; discovery verified.

---

## Manual QA Checklist

These are **human / real-device** checks. They cannot be completed in the headless SwiftShader sandbox, so none are checked off here. Items marked ` — automated` are additionally covered by the Vitest/Playwright suites, but that coverage is **not** manual sign-off and does not close the checklist item.

### Desktop (1280×720 minimum)

- [ ] Menu → character select → battle → round end → rematch works with mouse — automated
- [ ] Menu → character select → battle → round end → rematch works with keyboard
- [ ] No console errors or unhandled promise rejections — automated
- [ ] All 8 normals executable and visible in move list — automated
- [ ] All 4 specials executable and visible in move list — automated
- [ ] Ultimate executable at 100 meter — automated
- [ ] Hits, blocks, parries work correctly
- [ ] KO, ragdoll and debris work
- [ ] CPU fights back, adapts, blocks, punishes — automated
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
| Bundle size | ~5.2 MB raw / ~1.4 MB gzip | Production build; Jolt WASM dominates at ~3.57 MB |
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

The workflow below is **illustrative only** — it is not committed, and deployment steps are deliberately excluded so no build can be published without explicit user approval (see `AGENTS.md`).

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

**Note:** Pages deployment automation is **intentionally not configured** and requires explicit user approval. A Pages build is published on the `gh-pages` branch at https://waqira8766.github.io/stickverse-limit-break/; refreshing it is a manual, approval-gated step.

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
