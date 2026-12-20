# ASTRA_HANDOFF — Stickverse: Limit Break

> Continuation contract for the next engineering phase (Astra). The foundation phase established
> complete, deterministic systems; presentation polish and per-fighter bespoke art are the debt
> listed below. Nothing in this file is claimed complete unless it is in the "verified functional"
> section.

## Where it runs / legal

- **Public build (already deployed, do not redeploy without approval):** https://waqira8766.github.io/stickverse-limit-break/ (GitHub Pages, `gh-pages` branch, status `built`, HTTPS enforced — verified via GitHub API 2026-12-20).
- **Repo:** https://github.com/waqira8766/stickverse-limit-break (public), default branch `main`.
- **Fan-prototype legal note:** this is an **unlicensed fan prototype** using character/move names requested by the user. It is **not cleared for public commercial release**; an original-name rebrand is required before any commercial publication. All models, rigs, animation, textures, VFX and audio are original/procedural — no ripped game assets, music, fonts, logos or copied dialogue. Code is MIT (`LICENSE`); third-party libs are listed with licenses (attribution doc is owed — see debt).

## Verified functional (2026-12-20, `main` @ `769a06e`, re-run on `work/docs-handoff`)

- Fixed 60 Hz deterministic sim: `src/core` (loop, seeded xorshift RNG, event bus, settings), `src/combat/Battle.ts`, `src/fighters/FighterSim.ts`. Combat never reads render time or DOM.
- Combat rules: typed frame data, hitbox/hurtbox pure math (`src/combat/geometry.ts`), height-sensitive block, parry, guard meter, hitstop/hitstun, knockdown, combo scaling/juggles, meter, best-of-three rounds.
- Roster pipeline: **25 specs → `buildRosterFighter` → `FighterDefinition`; 325 moves (8 normals + 4 specials + 1 ultimate each), 775 procedural clips, 74 forms, 0 factory validation errors** (reproduced by running `buildAndValidateRosterFighter` over `ALL_FIGHTER_SPECS`). 5 starters (Goku, Luffy, Naruto, Jotaro, Ichigo), one per universe; rest currency/mastery/challenge unlocked in data.
- Legacy handcrafted fighters Ryujin and Shiro retained alongside the roster.
- Renderer: Three.js r186 pinned, `applyInk` cel shading, hull ink outlines, pmndrs postprocessing (bloom/SMAA/custom impact FX), FastNoiseLite textures, meshoptimizer for low presets.
- Celestial Torii arena is **live in the running game** (sky shader, cloud sea, torii, shrine, breakable lanterns, bell).
- Abilities: projectiles/teleports/zones/counters via `MoveDef.ability` + `AbilitySystem`; per-fighter cinematic ultimate timelines from `src/abilities/Cinematics.ts` (template-generated).
- VFX: pooled particles, aura, trails, afterimages, shockwaves, screen effects (`src/vfx`). Custom GLSL only — Effekseer explicitly rejected (no npm package, needs `.efkefc`).
- AI: adaptive CPU (habit model + Yuka steering) emitting the same `InputFrame` as a human; 7/7 AI tests pass; deterministic per seed.
- Audio: procedural WebAudio SFX library + adaptive music director; unlocked on first input.
- Input: keyboard (P1/P2 maps in README), gamepad auto-detect, touch source; remapping in settings.
- Progression backend: versioned IndexedDB profile (localStorage/memory fallback), mastery 1–100, currency, character/form unlocks, upgrade trees, challenges, match rewards.
- Camera: fight camera (framing/shake/dolly) + cinematic director for ultimates.
- Physics: Jolt WASM (`wasm-compat`) loads in browser (`PhysicsWorld.create`); debris/lantern/ragdoll systems written; `?nophysics=1` escape hatch.
- Boot: `src/main.ts` (78 lines) creates `Game`, auto-starts a match from URL params (`?p1=&p2=&mode=&difficulty=&preview=1&unlock=1`), exposes `window.STICKVERSE` debug API (snapshot, forceUltimate, forceWin, rematch, roster).
- Tests: unit 35/36 pass; AI suite 7/7 pass.

## Current build/test state (honest)

- `npm run build` **fails at `tsc -b`**: exactly 5 errors, all in `src/ai/_smoke.test.ts` (`bus.on` handlers return `number`, expected `void | Promise<void>`). The Vite bundle itself passes.
- Unit: 35/36 — failing test `tests/unit/progression.test.ts > keeps legacy fighter definitions out of roster progression ids` (`TypeError: ... 'debugUnlockAll'` inside `isFighterUnlocked({} as never, RYUJIN.id)`).
- E2E: **none** — no `playwright.config.ts`, no `*.spec.ts` yet.
- Known runtime gaps: no HUD/menus/touch in the running game (orphaned UI, below); unlock enforcement not applied at match start; only one of six arenas wired; AI roster hit rate low (2–11 hits/120 s AI-vs-AI audit); physics runtime untested.

## Architecture map (system → files → status)

| System | Files | Status |
| --- | --- | --- |
| Fixed sim / core | `src/core/{constants,Loop,Rng,Events,Settings,Game,math}.ts` | functional; `Game.attachUi` is a stub (see seams) |
| Combat | `src/combat/{Battle,geometry,MoveTypes}.ts` | functional, unit-tested |
| Fighter runtime | `src/fighters/{FighterSim,FighterView,Rig,types}.ts`, legacy `Ryujin.ts`/`Shiro.ts` | functional |
| Roster data + factory | `src/fighters/roster/{Shared,index,Factory,ClipFactory,PoseLibrary}.ts`, `universes/*.ts` (5 files) | complete & validated (25/325/775/74/0) |
| Animation | `src/animation/**` | functional procedural baseline |
| Abilities/ultimates | `src/abilities/**` | functional; ultimate cameras template-generated |
| Physics | `src/physics/**` | loads; runtime unvalidated |
| VFX / post | `src/vfx/**` | functional; `vfxTags` not yet consumed |
| AI | `src/ai/**` | functional; needs tuning (hit rate) |
| Progression | `src/progression/**` | backend complete; no UI; no startMatch gate |
| UI | `src/ui/{UI,ui.css,Hud,TouchControls,Icons,data,dom,types}.ts` | **authored but orphaned — not mounted** |
| Input | `src/input/**` | functional (kbd/gamepad/touch sources) |
| Arenas | `src/arenas/CelestialArena.ts` live; `src/arenas/themes/**` (5 builders + registry) orphaned | 1 of 6 wired |
| Camera | `src/camera/FightCamera.ts` | functional |
| Audio | `src/audio/**` | functional |
| Entry | `src/main.ts`, `src/core/Game.ts` | boots straight to match; UI mount pending |

## Integration seams (exact, for whoever wires them)

1. **GameUI host.** `src/ui/UI.ts` exports `GameUI` expecting a `UIHost` (`src/ui/types.ts`: `startMatch`, `rematch`, `exitToTitle`, `previewFighter`, `setShowcaseMode`, `setPaused`, `applySettings`, `requestFullscreen`, `setTouchControls`, `touchSource`, `audioEnabled`/`setAudioEnabled`). Today `main.ts:35` calls `game.attachUi({ onFrame: () => undefined })`, and `Game.attachUi` (Game.ts:792–800) only stores `{ onFullscreen, onResults, onFrame }` callbacks. `Game` already has most host primitives (`startMatch`, `rematch`, `setPreviewFighters`, `setShowcaseMode`, `getFighterStatus`, `isUnlocked`, `debugUnlockAll`, settings) — an adapter implementing `UIHost` over `Game` is the missing piece. Importing `UI.ts` pulls in `ui.css` itself.
2. **25-roster mount.** `src/ui/types.ts` declares `FighterId = 'ryujin' | 'shiro'` and `MatchConfig.p1/p2: FighterId` — must be widened to the 25 roster ids (`ALL_FIGHTER_IDS` in `roster/Shared.ts`). `loadFighterDefinition(id)` (`roster/index.ts`) lazy-builds and caches per id; `main.ts` URL params already pass arbitrary ids (`?p1=goku&p2=vegeta`). Roster specs are exposed to the debug API via `game.rosterSpecs`.
3. **HUD.** `BattleHud` (`src/ui/Hud.ts`, 662 lines) is constructed by `GameUI` (UI.ts:126), not by `Game`. Data path: `Game.uiCallbacks.onFrame(fps, battle)` / `onResults(winner, reward)` (Game.ts:748, 789) plus `getFighterStatus(side)` — the HUD should consume these; today nothing does.
4. **Touch.** `TouchControls` (`src/ui/TouchControls.ts`, 261 lines) is constructed by `GameUI` (UI.ts:128) reading `host.touchSource`. `Game` owns the real touch source (`applyTouchToSources`, `shouldUseTouch()` in Game.ts) — the seam is `UIHost.touchSource` + `setTouchControls`.
5. **Stages.** `Game` hardcodes `new CelestialArena(...)` (Game.ts:99, 194). Theme builders exist per universe in `src/arenas/themes/builders/*.ts` with a `registry.ts`/`contract.ts`; a stage-select flow must pick arena per match and add it to `MatchConfig`.
6. **Forms / stands.** `FighterSim` exposes `availableForms`, `formIndex`, `form()`, `formSpecial()`, multipliers; forms cycle on T and cost 50 meter. `FighterView` currently only flips an aura flag on `transform` (FighterView.ts:169–172) — per-form silhouette/outfit/hair is unwired, `vfxTags` (Shared.ts:127) has no consumer, and there are **no Stand rigs** (`'stand'` exists only as an ultimate archetype kind).

## Remaining fidelity debt (exact)

1. **UI mount** (critical): GameUI/HUD/touch orphaned; menus, character select, move list, settings, results, pause do not exist in the running game. Also progression UI: mastery tree, unlock store, challenge browser, form gallery, roster pagination, per-fighter art.
2. **Build/test blockers:** fix 5 tsc errors in `src/ai/_smoke.test.ts`; fix the 1 failing progression unit test; add the missing Playwright E2E suite.
3. **Unlock enforcement:** gate `Game.startMatch` on `isFighterUnlocked` (keep `?unlock=1` debug override); verify saves survive reload.
4. **Arenas:** wire the five universe theme builders + stage select; destructibles/crowd/ambience per theme.
5. **Animation fidelity:** replace procedural shared clip baselines with bespoke per-fighter keyframes, weapon trails, form-specific movesets; do not regress contact timing.
6. **Rig fidelity:** 25 distinct silhouette passes (hair/cloth/weapon secondary motion), form outfit/hair changes, JoJo Stand second rigs, signature props (Truth-Seeking Orbs, Susanoo/wings).
7. **Ultimate cinematics:** hand-choreograph 25 camera timelines instead of template generation.
8. **Forms/stands visuals:** per-form appearance beyond aura tint; consume `vfxTags`; Stand rigs for JoJo fighters.
9. **AI tuning:** roster AI-vs-AI hit rate is 2–11/120 s; raise aggression/blocking/punish quality; difficulty sweep tests.
10. **Physics validation:** scripted checks for lantern debris, KO ragdoll, pillar hits under Jolt; remove reliance on `?nophysics=1`.
11. **Balance:** tournament-class frame-data normalization, hitbox debug views, counterplay passes. Balance lives in data/blueprints, not per-fighter code branches.
12. **Performance:** GPU particle batching, draw-call merging (≤120 calls at low preset on mobile), LODs, thermal budget; SwiftShader numbers here are not representative — verify on real hardware.
13. **Housekeeping:** `docs/` referenced by README/AGENTS does not exist on `main` (create DESIGN/RESEARCH/ATTRIBUTION/QA or fix links); `@theatre/core` is an unused dependency (D6) — remove or justify.
14. **Netcode:** rollback/online is out of scope for this foundation.

## Shared contracts (do not break)

- Combat/AI/abilities never read render time or DOM; integer ticks at 60 Hz; `Rng` seeded per match; `Math.random` forbidden in simulation.
- Hitbox/hurtbox math only via pure functions in `src/combat/geometry.ts`; input sampled once per tick into immutable `InputFrame`.
- Hitstop pauses fighter/attack/projectile ticks only — not VFX, camera or UI.
- Renderer is presentation-only and never mutates combat state.
- `FighterSpec` → `buildRosterFighter` → `FighterDefinition`; forms are `FormBlueprint[]`; specials use `MoveDef.ability`/`abilityData`.
- Progression profile is versioned; never break saved data without a migration.
- No remote asset URLs at runtime; every third-party asset needs an attribution row; assets stay original/procedural.
- Quality presets may only change presentation (DPR, shadows, bloom, particle budget, outlines) — never simulation branches.

## Verification commands

```bash
npm install
npm run dev            # http://localhost:5173  (?p1=goku&p2=vegeta&mode=cpu&difficulty=standard&preview=1&unlock=1)
npm run typecheck      # must be clean (currently 5 errors in src/ai/_smoke.test.ts)
npm run test           # unit: currently 35/36
npx vitest run --config src/ai/vitest.config.ts   # AI suite: 7/7
npm run test:e2e       # no suite yet — being added
npm run build          # currently fails at tsc -b; Vite bundle passes
npm run preview        # http://localhost:4173
node tools/shot.mjs http://127.0.0.1:4173/ screenshots/final-desktop.png 1280 720 6000
node tools/diag.mjs    # AI/battle diagnostics
```

Roster integrity repro: bundle a script importing `ALL_FIGHTER_SPECS` + `buildAndValidateRosterFighter` (see `scripts/check-*.ts`) — must print `{"specs":25,"moves":325,"clips":775,"forms":74,"errors":0}`.

## Definition of done for this foundation

- `npm run typecheck`, `npm run test`, `npm run test:e2e`, `npm run build` all pass.
- Menu → universe/character select (all 25) → battle → specials → ultimate → KO → round end → rematch works with mouse/touch and keyboard; no console errors or unhandled rejections.
- HUD (health/energy/cooldowns/combo), pause, results and touch controls visible and driven by the running game.
- All 8 normals, 4 specials and the ultimate executable and visible in the move list for all 25 fighters.
- Unlock/mastery/form/upgrade saves persist across reload; locked fighters cannot be started outside the debug override.
- Hits, blocks, parries, counters, KO, ragdoll and debris verified in browser; CPU fights back, blocks, punishes and uses specials/ultimate at a sane hit rate.
- Desktop and 390×844-tall / 844×390-wide mobile layouts usable; screenshots captured in `screenshots/` and inspected.
- Arena selection works; Celestial Torii remains the default.
- Known debt above is either closed or explicitly carried with an owner; `MEMORY.md` updated; changes committed.
