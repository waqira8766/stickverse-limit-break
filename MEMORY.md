# MEMORY.md — project journal

> Running engineering memory. Newest entries at the top of the log. This file and
> `ASTRA_HANDOFF.md` are the only files owned by the `work/docs-handoff` branch.

## Snapshot (2026-12-20)

- **Project:** Stickverse: Limit Break — 2.5D anime stickman fighter, fixed 60 Hz deterministic combat, Three.js r186 + Jolt WASM.
- **Phase:** M2 foundation closure — parallel swarm integrating orphaned modules into the running game.
- **Baseline commit:** `769a06e` on `main` ("functional foundation (25 fighters, deterministic combat, Jolt, adaptive AI)").
- **This branch:** `work/docs-handoff` — docs only (`MEMORY.md`, `ASTRA_HANDOFF.md`).
- **Repo:** https://github.com/waqira8766/stickverse-limit-break (public).
- **Public build:** https://waqira8766.github.io/stickverse-limit-break/ — GitHub Pages, source branch `gh-pages`, status `built`, HTTPS enforced. Verified via GitHub API 2026-12-20. Do not redeploy without explicit approval (D10).
- **Legal:** unlicensed fan prototype using user-requested character names; all art/audio procedural/original; code MIT. **Not licensed for commercial publication** — original-name rebrand required before any commercial release (D11).

## Verified baseline (re-verified 2026-12-20 on `work/docs-handoff` @ `769a06e`)

- Roster data: **25 specs** (5 per universe × Dragon Ball / One Piece / Naruto / JoJo / Bleach), **325 moves** (25 × 13: 8 normals + 4 specials + 1 ultimate), **775 clips**, **74 forms**, **0 factory validation errors** — reproduced by running `buildAndValidateRosterFighter` over `ALL_FIGHTER_SPECS`.
- 5 starting fighters, one per universe (`tests/unit/roster-data.test.ts`).
- `npx tsc --noEmit`: **exactly 5 errors, all in `src/ai/_smoke.test.ts`** (`bus.on(...)` handlers return `number`, signature wants `void | Promise<void>`). Therefore `npm run build` (`tsc -b && vite build`) **fails at the tsc step**; the Vite bundle itself passes.
- Unit tests (`npm run test`): **35/36 pass**. Sole failure: `tests/unit/progression.test.ts > keeps legacy fighter definitions out of roster progression ids` — `TypeError: Cannot read properties of undefined (reading 'debugUnlockAll')` from `isFighterUnlocked({} as never, RYUJIN.id)`.
- AI tests (`src/ai/vitest.config.ts`): **7/7 pass** (AI.test.ts 5, _audit.test.ts 1, _smoke.test.ts 1). Smoke sim (Ryujin vs Shiro, 4200 ticks): 45 hits, 4 blocks, 3 parries, 1 ultimate, no NaN.
- E2E: **none at baseline** — no `playwright.config.ts`, no `*.spec.ts`. `npm run test:e2e` is a no-op suite.
- Orphaned UI (the critical gap): `src/ui/UI.ts` (GameUI, 2130 lines), `src/ui/ui.css` (7183), `src/ui/Hud.ts` (662), `src/ui/TouchControls.ts` (261) are imported by **nothing outside `src/ui/`**. `src/main.ts:35` calls `game.attachUi({ onFrame: () => undefined })`, a stub. The running game has **no HUD, no menus, no touch controls** — it boots straight into a match via URL params.
- UI types are legacy-only: `src/ui/types.ts` declares `FighterId = 'ryujin' | 'shiro'`.
- Arenas: `Game.ts` instantiates **only `CelestialArena`** (lines 99, 194). The five theme builders (`src/arenas/themes/builders/{dragonball,onepiece,naruto,jojo,bleach}.ts` + registry) are orphaned.
- Progression backend complete (IndexedDB profile, mastery, unlocks, upgrades, challenges) but **`Game.isUnlocked` (Game.ts:856) is a query only — `startMatch` never gates on it**. Unlock enforcement missing; `?unlock=1` debug path exists (`debugUnlockAll`).
- Forms visuals minimal: `FighterView` reacts to `sim.state === 'transform'` (aura intensity flag) only; no per-form outfit/hair. `vfxTags` is declared in `roster/Shared.ts:127` and set in specs but has **no consumer** outside roster data. No Stand rigs — `'stand'` exists only as an ultimate archetype kind.
- AI roster hit rate low: audit reports **2–11 hits per 120 s AI-vs-AI for roster fighters** (legacy Ryujin/Shiro pair lands 45 hits/70 s in the smoke test). Jolt WASM loads (`PhysicsWorld.create`, Game.ts:247–259, with `?nophysics=1` escape and a warn-and-continue fallback); **physics behavior untested at runtime** (no physics unit tests).

## Non-negotiable decisions (D1–D18 retained)

| # | Decision | Rationale |
| --- | --- | --- |
| D1 | Fixed 60 Hz integer-tick combat; renderer interpolation only | Deterministic hitboxes/timing, testable without a browser |
| D2 | TypeScript + Vite + Three.js r186 | Fast static build; r186 required by `@xymeow/three-anime-style` |
| D3 | Jolt Physics `wasm-compat` | Embedded WASM keeps static export self-contained |
| D4 | Original fighters **Ryujin** (sun/energy) and **Shiro** (void/space) as legacy handcrafted pair, archetype-inspired only | Copyright safety; distinct silhouettes |
| D5 | Custom shader VFX rather than Effekseer | No npm package; needs authored `.efkefc` + separate WASM host; custom GLSL is deterministic and art-directable |
| D6 | Custom deterministic frame-based camera timeline rather than Theatre.js | Ultimate cinematics reproducible and unit-testable |
| D7 | `applyInk` from three-anime-style + custom outline hulls + pmndrs postprocessing | One post stack; InkPass is composer-based so we use hulls instead |
| D8 | Audio synthesized in WebAudio | Zero licensing risk, zero network, adaptive intensity |
| D9 | CPU emits the same `InputFrame` as a human | Fairness, replayability, easier tests |
| D10 | GitHub Pages-ready `base: './'`; **no deploy without explicit user approval** | User requirement; a Pages build already exists (see Snapshot) and must not be refreshed without approval |
| D11 | Fan prototype uses requested character/move names; no copied art/audio/long quotes; not for commercial release | IP unlicensed; visuals/audio stay procedural/original |
| D12 | Roster is data-first: `FighterSpec` → `buildRosterFighter` → `FighterDefinition` | 25 fighters without duplicating combat code |
| D13 | Forms are sequential temporary upgrades: stat multipliers + one upgraded special | Functional baseline for 74 forms; full per-form movesets are documented debt |
| D14 | Procedural clip factory generates per-fighter animation variants | 775 clips cannot be hand-keyed at foundation stage; uniqueness via motion profiles/timing/weapons |
| D15 | Progression uses versioned IndexedDB with localStorage/memory fallback | Offline-only, future-proof saves |
| D16 | 5 starting fighters; rest unlocked with earned currency/challenges | No pay-to-win; all 25 data-complete from day one |
| D17 | Effekseer not adopted; custom GLSL VFX with an adapter boundary for later polish | Documented research decision |
| D18 | Battle loads only 2 rigs at a time; roster definitions lazy-built per id with cache | 25 compiled rigs would waste memory/boot time (`loadFighterDefinition`, `roster/index.ts`) |

## Swarm architecture / ownership (foundation closure)

One **master orchestrator** session owns the integration surface: `src/ui/UI.ts`, `src/main.ts`, `src/core/Game.ts`, `src/ui/ui.css`, and the 25-roster mount (widening `FighterId` beyond `ryujin|shiro`, UIHost adapter, match-start wiring). Worker sessions own disjoint branches:

| Branch | Owns |
| --- | --- |
| `work/combat-hooks` | combat arbiter fixes/hit feedback |
| `work/ai-tuning` | adaptive AI hit-rate/punish tuning |
| `work/forms-stands` | form visuals, Stand rigs |
| `work/arenas` | five theme builders + wiring |
| `work/progression-api` | progression API, unlock enforcement hooks |
| `work/touch-mobile` | touch layout, mobile QA |
| `work/ui-data` | UI data layer |
| `work/ui-progression` | progression panel (mastery/store/challenges) |
| `work/qa-e2e` | Playwright suite, QA matrix |
| `work/docs-legal` | docs/, attribution, legal |
| `work/vfx-forms` | VFX, form auras, `vfxTags` consumers |
| `work/abilities-roster` | abilities/projectiles |
| `work/physics-validation` | Jolt runtime validation |
| `work/camera-cinematics` | camera director, ultimate cinematics |
| `work/input-gamepad` | input/remapping/gamepad |
| `work/audio-forms` | audio engine integration |
| `work/ui-stage-select` | stage select UI |
| `work/tests-foundation` | unit test fixes (`_smoke.test.ts` tsc errors, progression test) |

Two **supervisor** sessions verify merged work against the QA checklist. Workers must not touch the orchestrator's files; the orchestrator merges worker branches.

## Completed to date

- M0/M1 core: Vite+TS+Three r186+Jolt+postprocessing wired; fixed-step loop, seeded RNG, event bus, settings, debug API (`window.STICKVERSE`).
- Deterministic combat: frame data, hitbox/hurtbox geometry, block/parry/guard meter, hitstop/hitstun, combos/juggles, meter, rounds (`src/combat`, `src/fighters/FighterSim.ts`).
- Full 25-fighter roster data + factory + procedural clips (25/325/775/74, 0 validation errors) — **Bleach and factory are done, not pending**.
- Legacy handcrafted fighters Ryujin/Shiro preserved alongside roster.
- Celestial Torii arena live in the running game (sky, cloud sea, torii, lanterns, breakables).
- Adaptive CPU (Yuka steering + habit model), 7/7 AI tests; deterministic AI-vs-AI smoke.
- Procedural WebAudio SFX + adaptive music; keyboard/gamepad/touch input sources; fight camera + cinematic director; custom GLSL VFX + post FX.
- Progression backend: versioned IndexedDB profile, mastery 1–100, currency unlocks, form unlocks, upgrade trees, challenges, rewards.
- GameUI/HUD/TouchControls fully authored (2130+662+261 lines + 7183-line css) — authored but not yet mounted.
- Five arena theme builders authored — not yet wired.
- Public Pages deploy exists (see Snapshot).

## Active workstreams

1. Mount GameUI: UIHost adapter in `Game.ts`/`main.ts` replacing the `attachUi` stub; widen `ui/types.ts` `FighterId` to the 25 roster ids; import `ui.css` via UI mount; HUD + TouchControls come alive with it.
2. Fix build blockers: `src/ai/_smoke.test.ts` tsc errors (5) and the failing progression unit test.
3. Unlock enforcement in `startMatch` (gate on `isFighterUnlocked`, keep `?unlock=1` debug override).
4. Stage select: wire the five theme builders + registry into `Game` (currently hardcoded Celestial Torii).
5. Forms/stands visuals: per-form appearance, `vfxTags` consumers, JoJo Stand rigs.
6. AI tuning: raise roster AI-vs-AI hit rate above the 2–11/120 s audit floor; more blocking/punishing.
7. Physics runtime validation (debris, lanterns, ragdolls) beyond WASM load.
8. E2E: create Playwright config + specs (boot, menu, select, fight, specials, ultimate, KO, rematch, mobile 390×844 / 844×390).
9. Progression UI panel (mastery tree, store, challenges, form gallery).

## Known defects / risks

| ID | Status | Note |
| --- | --- | --- |
| K1 | open | `npm run build` fails at tsc: 5 errors in `src/ai/_smoke.test.ts` (`bus.on` handler returns number) |
| K2 | open | 1/36 unit tests fail: progression test hits `debugUnlockAll` of undefined in `isFighterUnlocked({} as never, ...)` |
| K3 | open | GameUI/HUD/TouchControls/ui.css orphaned — no menus/HUD/touch in the running game (critical) |
| K4 | open | `ui/types.ts` `FighterId = 'ryujin' \| 'shiro'` — blocks 25-roster UI mount |
| K5 | open | Unlock enforcement missing in `startMatch`; any id can be fought via URL params |
| K6 | open | Only Celestial Torii wired; 5 theme builders orphaned |
| K7 | open | Roster AI-vs-AI hit rate 2–11/120 s (audit); needs tuning |
| K8 | open | Physics loads (Jolt WASM) but runtime behavior untested; `?nophysics=1` fallback masks failures |
| K9 | open | No E2E suite (no playwright config/specs) |
| K10 | open | Form visuals minimal (aura tint only); `vfxTags` unused; no Stand rigs |
| K11 | open | README/AGENTS reference `docs/` (DESIGN/RESEARCH/ATTRIBUTION/QA) but **no `docs/` directory exists on `main`** — dangling links |
| K12 | open | `@theatre/core` still in `package.json` dependencies but never imported in `src/` (D6) — unused dep |
| R1 | open | No GPU in this environment; headless Chromium uses SwiftShader — FPS/visual timing not representative |
| R2 | open | `applyInk` converts only opaque standard materials; additive VFX must stay transparent/excluded |
| R3 | open | Jolt WASM bundle size (~MB); acceptable for prototype, monitor chunk size |
| R4 | open | three-anime-style installed from Git tag; lockfile pins the commit |
| R5 | open | Mobile landscape HUD density; needs touch-layout QA at 844×390 |

## Exact next tasks

1. `work/tests-foundation`: fix the 5 tsc errors in `src/ai/_smoke.test.ts` (wrap `counts.x++` handlers in braces or loosen `EventBus.on`) and the `isFighterUnlocked` TypeError in `tests/unit/progression.test.ts`. Target: `tsc --noEmit` clean, unit 36/36.
2. Master orchestrator: implement `UIHost` on/adapter for `Game` (`startMatch`, `rematch`, `exitToTitle`, `previewFighter`, `setShowcaseMode`, `setPaused`, `applySettings`, `requestFullscreen`, `setTouchControls`, `touchSource`, audio hooks), replace the `attachUi` stub in `main.ts` with `new GameUI(host, ...)`, widen `FighterId` to roster ids.
3. `work/progression-api`: enforce `isFighterUnlocked` in `startMatch`; keep `debugUnlockAll` behind `?unlock=1`.
4. `work/ui-stage-select` + `work/arenas`: stage select UI and wiring `themes/registry.ts` into `Game` (arena per universe/fighter, Celestial Torii default).
5. `work/qa-e2e`: Playwright config + full flow specs incl. mobile layouts; first run after UI mount.
6. `work/ai-tuning`: raise roster AI hit rate; verify with `_audit`/`diag` tools.
7. `work/physics-validation`: scripted Jolt checks (lantern break → debris, KO ragdoll) with and without `nophysics`.
8. `work/forms-stands` + `work/vfx-forms`: per-form visuals, `vfxTags` consumers, Stand rigs.
9. `work/docs-legal`: create `docs/` (DESIGN/RESEARCH/ATTRIBUTION/QA) or fix README links; remove/ justify `@theatre/core`.
10. Supervisors: re-run `typecheck`, `test`, `test:e2e`, `build` after each merge; screenshots in `screenshots/`.

## Test log

| Date | Command | Result |
| --- | --- | --- |
| 2026-12-19 | environment probe | Node 22.23.4, npm 10.8.2, 4 vCPU, no GPU, `gh` authenticated |
| 2026-12-19 | `npm view` license/version audit | pinned libs available; Effekseer absent from npm |
| 2026-12-20 | GitHub API: repo + Pages | repo public; Pages `https://waqira8766.github.io/stickverse-limit-break/` status `built`, source `gh-pages`, HTTPS enforced |
| 2026-12-20 | `tsc --noEmit` | 5 errors, all `src/ai/_smoke.test.ts` (TS2322 on `bus.on` handlers) |
| 2026-12-20 | `vitest run` (unit) | 35/36 pass; fail = `progression.test.ts` legacy-ids test (`debugUnlockAll` of undefined) |
| 2026-12-20 | `vitest run --config src/ai/vitest.config.ts` | 7/7 pass (AI.test 5, _audit 1, _smoke 1); smoke: 45 hits/4200 ticks, no NaN |
| 2026-12-20 | roster factory repro (esbuild bundle of `buildAndValidateRosterFighter` over all specs) | `{"specs":25,"moves":325,"clips":775,"forms":74,"errors":0}` |
| 2026-12-20 | source audit (grep/wc) | UI.ts 2130 / ui.css 7183 / Hud.ts 662 / TouchControls.ts 261 lines, zero external importers; Game.ts hardcodes CelestialArena; `vfxTags` declared-only; no playwright config/specs; no `docs/` on main |
