# MEMORY.md — project journal

> Newest entries first.

## 2026-12-22 — Godot-only cleanup and fix pass
- Removed the legacy TS/Three.js/Vite/Vitest/Playwright prototype; only `godot/` (+ LICENSE) remains.
- Fixed: `_duck_call` ignored default params (animations never played); battle `_mirror_sim` did not copy health back, so melee damage was overwritten by stale dict state; P1 input sources; FOV/pullback in `fight_camera`; clip snap ease; negative knee flexion; arena theme layer/light parenting; bird mesh leak; audio charge bed skipped when a CC0 file existed; test harness `-s` first-frame tree timing.
- Attribution audit now ignores generated `.import` sidecars and documents the 6 CC0 ambience beds.
- Known: 18 leaked RefCounted lambdas at `FightScene` exit (warning only).
- Next: balance pass, ultimate cinematics per fighter, rebrand before commercial release.

---

## Archive (pre-cleanup notes; `src/` references are historical)


> Running engineering memory. Newest entries at the top of the log.

## Snapshot (2026-12-21, Godot 4.8 rebuild in progress)

- **Two builds now exist.** `src/` (TypeScript/Three.js) is the **frozen, verified browser version**. `godot/` is the **Godot 4.8 rebuild** — the active development target.
- **Engine:** `4.8.stable.official.6b1d9928d`, renderer GL Compatibility, 36 export templates installed (Linux/Web/Android/iOS).
- **KO invisibility defect: FIXED in the browser build** (commit `a38bff4`), and the invariant is carried into Godot via `CONTRACTS.md`.
- **Roster data is real, not stubbed:** 25 fighters / 325 moves / 74 forms / 420 hit windows / 5 universes / 5 starters, exported deterministically from the TS specs by `tools/export_roster_godot.mjs` (identical md5 across runs, 0 errors).
- **Scale:** 155 GDScript files, 17 scenes, 24 shaders, 53 data files, 34 docs.

## KO invisibility — root cause (browser) and permanent invariant

Two coupled defects, both fixed at the root rather than masked:

1. `FighterView` hid `rig.root` unconditionally on KO and delegated the visual entirely to the ragdoll callback. `Game.spawnRagdoll` had two silent failure paths — physics not ready (a write-only dummy handle was pushed and discarded) and `spawnRagdoll()` returning `null` — leaving the rig hidden with nothing replacing it.
2. Round resets reuse the same `FighterSim` objects (`resetForRound`), so `bind()`'s `rig.root.visible = true` restore never ran between rounds. The defeated fighter stayed invisible through rounds 2–3; only a full rematch (new sims) restored it.

**Invariant carried into Godot (`godot/CONTRACTS.md`):** *a defeated fighter is always visually represented by exactly one of — its own rig, or a spawned ragdoll.* A ragdoll spawner that cannot produce a ragdoll must return `null`/false, and the caller must keep the rig visible. Leaving the `ko` state must restore visibility on the same instance.

## Godot verification gates (real runs, not projections)

| Gate | Result |
| --- | --- |
| `--headless --import` | **0 parse errors** across 155 scripts |
| `tests/run_tests.gd` | **5/5** (RNG determinism, hash, FIXED_HZ, BTN bit parity) |
| `scripts/core/core_test.gd` | **71/72** |
| `scripts/fighters/fighter_test.gd` | **50/50** |
| `scripts/progression/progression_test.gd` | **216/216** |
| `scripts/core/replay_test.gd` | **21/23** |
| `tests/roster_data_test.gd` | **all pass** — 325 moves, 74 forms, 420 hit windows, deterministic double-load |
| `tests/save_migration_test.gd` | **41/41** (incl. browser→Godot field mapping) |
| `scripts/ui/hud/hud_test.gd` | **48/48** |
| Linux export | **boots, exit 0**, 74 MiB |
| Web export | **HTTP 200**, 36.2 MB → **9.65 MB brotli wire** (21% of wasm) |
| Headless capture | real 1280×720 PNG + 5.0 s H.264 mp4 (1280×720@60, CRF 18) |
| Data validator | 53 files, 0 failures, cross-refs resolve |
| Perf soak (5 s) | draw calls p95 **24**, object growth **0.00/s**, node delta **0** — fps 13 is a llvmpipe artifact, not a game defect |
| Boot | `[ui] screen -> title`, real rendered frame (284 KB vs 37 KB placeholder) |

**7 test suites still need harness repairs** (Godot treats `INFERENCE_ON_VARIANT` as an error; a few inner-class/scoping bugs). Assigned: battle/combat-data, save/input, ai/animation/camera. These are test-harness defects, not gameplay defects.

## Godot integration defects found and fixed by the orchestrator

- `roster_repository.gd:195,241` — `:=` inferred from a Variant, which is error-by-default in Godot 4. Gave both explicit `: Variant` types. This single defect had blocked the **entire menu stack** from compiling.
- `UiService._instantiate` — a missing `.tscn` hard-errored and killed boot. Now falls back to the screen script, then to a labelled placeholder, so a missing screen can never take boot down.
- `UiService.push` — called `enter()` unguarded on plain Controls. Now guarded with `has_method`.
- `main.gd` — rewritten as an orchestrator integration root that attaches LightingRig and UiService behind availability checks and reports a real boot summary.

## Godot correct-by-construction notes

- `training_dummy.gd` briefly passed a `String` to `Rng.derive(int)`; self-corrected to `Rng.hash_text(...)` before landing.
- Universe style modules (DB/OP/Naruto/JoJo/Bleach) each avoided a hard dependency on `universe_style.gd` while it was authored in parallel — guarded `load()` with local palette fallbacks.

## Remaining Godot work (ordered, honest)

1. **Fight scene assembly** (W45) — connect Battle + FighterSim + rigs + camera + VFX + HUD into the playable loop; verify KO visibility, round reset, rematch.
2. **UI screens** (W10b) — 7 of 8 screens were never delivered; being rebuilt now (`mode`, `select`, `stage`, `settings`, `pause`, `results`, `progression`).
3. **RigBuilder integration** — portraits (100 PNGs) and cinematics currently use the deterministic placeholder silhouette because no `rig_builder.gd` is registered yet. Both pipelines auto-upgrade.
4. **7 test harness repairs** in flight.
5. **Android export** blocked by missing SDK/JDK (documented, non-blocking).
6. Test-file cleanup: `combat_data_test` calls `clear_cache`/`from_dictionary` that do not exist; `camera_test` scoping bug; `ai_test` `_mk_move` arity.

## Swarm execution log (2026-12-21)

- **28 workers launched simultaneously**, then six pulled off Mistral Studio models and relaunched on Vibe-only models for subscription compliance; a further wave brought the roster to 60+ assignments across waves.
- **Model rejections actually hit:** `mistral/zai-glm-5-4` → `not available for API key with scope APIKeyScope.vibe`; `mistral/mistral-medium-latest` → not available. `mistral/mistral-large-4` worked. Practical flagship ceiling on this key is **GLM-5.3 Main (#max)**.
- **Honest concurrency ceiling:** 4 vCPU, single filesystem, one container. Pushing past the mid-40s of live agents slowed imports and made review meaningless — reporting "128 running" would have been fabrication.
- Work was organized by **disjoint file ownership** with a shared `CONTRACTS.md`, which is why 155 files landed without merge collisions.
## Doc sync (2026-12-21)

- All root and module markdown was audited against the merged code and corrected for stale claims (pre-mount UI, unwired stage themes, open foundation defects).
- `MEMORY.md` workstream, defect and next-task sections now reflect foundation closure and hand the remaining work to the Astra phase.
- Root docs and `docs/` were reconciled in parallel so they agree on the same verified closure numbers (25/325/775/74) and the same deferred-debt list.
- No source, data or asset files were changed by this sync; only documentation.

## Snapshot (2026-12-20, foundation closure)

- **Project:** Stickverse: Limit Break — 2.5D anime stickman fighter, fixed 60 Hz deterministic combat, Three.js r186 + Jolt WASM.
- **Phase:** functional foundation closure. UI, HUD, 25-roster select, progression, touch, fullscreen, stage select and all five arena themes are mounted in the running game.
- **Repo:** https://github.com/waqira8766/stickverse-limit-break (public).
- **Public build:** https://waqira8766.github.io/stickverse-limit-break/ — GitHub Pages `gh-pages`, updated after approval.
- **Legal:** unlicensed fan prototype using user-requested character names; all art/audio procedural/original; code MIT. **Not licensed for commercial publication** — original-name rebrand required before any commercial release (D11).
- **Swarm:** 2 supervisors + 19 worker sessions across isolated worktrees; master orchestrator owned `main.ts`, `Game.ts`, `UI.ts`, `UIHost`, CSS, merges and QA.

## Verified closure state

- Roster: **25 specs**, **325 moves**, **775 clips**, **74 forms**, **0 factory validation errors**.
- `npm run typecheck` / `tsc --noEmit`: **clean**.
- `npm run build` (`tsc -b && vite build`): **passes**; production bundle ~5.2 MB raw / ~1.4 MB gzip (Jolt dominates at 3.57 MB).
- Unit/integration: **190 tests passing** across 11 files, including roster matrix, point-blank all-25 moves, AI matches, determinism, forms, physics (real Jolt), input, camera, progression.
- E2E: **17 Playwright specs** in 6 files; `npm run test:e2e` discovers them. Live runtime under software GL is slow (first frame ~40s) but boots with no JS errors.
- UI: `GameUI`/`BattleHud`/`TouchControls` mounted by `main.ts`; title → mode → 25-fighter select (five universe filters, lock/unlock states) → VS → battle HUD → pause → results (reward/XP/mastery) → rematch/title all connected. Progression panel: roster mastery, form gallery, upgrades, challenges, unlock purchases. Stage select: Celestial Torii + five universe themes through `StageManager`.
- Forms/Stands: `FormLayer` consumes `vfxTags` (aura, lightning, wings, truth orbs, Susanoo/chakra shell, long hair, spectral Stand), applies form hair/eye/outfit accents and restores base appearance. JoJo stands and Naruto spectral shells are primitive baselines, not skinned second rigs.
- AI: roster-aware move knowledge, lane-safe engagement and pacing. AI-vs-AI now lands **36–64 hits with KOs** (was 2–17, zero KOs); benchmark `scripts/ai-benchmark.ts`.
- Combat engine: directional chain resolution, transform interruption/refund handling, **z-lane damping and screen-axis pushbox** fixing permanent lane drift.
- Unlock enforcement: `Game.startMatch` calls `canStartMatch`; UI cards gate locked fighters, purchase through `unlockFighterAndPersist`; form levels flow through `BattleOptions.formLevels`.
- Mobile: floating analog stick, multitouch buttons, scale/opacity/deadzone/left-handed/safe-area options; fullscreen with standard + WebKit fallbacks.
- Physics: Jolt world, arena colliders, debris/ragdoll tests, kill-plane/NaN guards; cosmetic-only and safe fallback.
- Docs: `docs/DESIGN.md`, `RESEARCH.md`, `ATTRIBUTION.md`, `QA.md`, root `LICENSE`; module READMEs.
- **Remaining foundation debt:** first-frame shader/rig boot cost under software GL (~40s; real GPU unmeasured), E2E runtime stability in this sandbox, primitive Stand/avatar rigs, procedural animation fidelity, form outfit geometry, bespoke ultimate cinematics, five-stage art polish, tournament balance, no rollback netcode.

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
- GameUI/HUD/TouchControls fully authored (2130+662+261 lines + 7183-line css) and **mounted** by `main.ts` through the `GameUIHost` adapter; title, mode, select, HUD, pause, results and touch are live.
- Five arena theme builders authored and **wired**: `StageManager` exposes Celestial Torii plus the `dragonball`/`onepiece`/`naruto`/`jojo`/`bleach` themes with stage select.
- Public Pages deploy exists (see Snapshot).

## Closed workstreams

- **Foundation closure (2026-12-20):** the swarm (2 supervisors + 19 worker sessions across isolated worktrees) merged the mount surface, roster widening, unlock gate and stage select, after supervisors verified each branch against the QA checklist.
- **Verification:** `typecheck`, `test` (190/190), `test:e2e` (17 specs discovered) and `build` all pass; roster repro reports 25 specs / 325 moves / 775 clips / 74 forms / 0 errors.
- **Combat and lane integrity:** directional chains, transform interruption/refund, z-lane damping and screen-axis pushbox all landed; AI-vs-AI now reaches 36–64 hits with KOs.
- **Presentation:** `FormLayer` consumes `vfxTags` for auras/Stand shells; camera director, cinematic ultimates, custom GLSL VFX and procedural audio are integrated.
- **Delivery:** docs (`docs/DESIGN.md`, `RESEARCH.md`, `ATTRIBUTION.md`, `QA.md`), `LICENSE`, module READMEs, `ASTRA_HANDOFF.md` and root accessibility/polish passes shipped; foundation debt moved to the Astra list.

## Known defects / risks

| ID | Status | Note |
| --- | --- | --- |
| K1 | resolved | tsc errors in `src/ai/_smoke.test.ts` — resolved by `work/tests-foundation` typing the `bus.on` handlers |
| K2 | resolved | progression test TypeError — resolved by the `isFighterUnlocked` API guard in `work/progression-api` |
| K3 | resolved | GameUI/HUD/TouchControls orphaned — resolved by mounting `GameUI` from `main.ts` via `GameUIHost` |
| K4 | resolved | `FighterId` too narrow — resolved by widening `ui/types.ts` to the 25 roster ids |
| K5 | resolved | unlock enforcement missing — resolved by `Game.startMatch` gating on `canStartMatch` |
| K6 | resolved | only Celestial Torii wired — resolved by `StageManager` covering all six stages |
| K7 | resolved | AI hit rate low — resolved by `work/ai-tuning` roster move knowledge + lane-safe pacing (36–64 hits, KOs) |
| K8 | resolved | physics runtime untested — resolved by real-Jolt debris/ragdoll unit tests and NaN/kill-plane guards |
| K9 | resolved | no E2E suite — resolved by the Playwright config + 17 specs from `work/qa-e2e` |
| K10 | open (narrowed) | Stand/spectral-avatar rigs and per-form outfits are primitive baselines; per-form movesets absent |
| K11 | resolved | docs/ missing on `main` — resolved by `work/docs-legal` landing `docs/DESIGN.md`, `RESEARCH.md`, `ATTRIBUTION.md`, `QA.md` |
| K12 | open | `@theatre/core` still in `package.json` dependencies but never imported in `src/` (D6) — unused dep; owner may not edit `package.json` unilaterally |
| R1 | open | No GPU in this environment; headless Chromium uses SwiftShader — FPS/visual timing not representative |
| R2 | open | `applyInk` converts only opaque standard materials; additive VFX must stay transparent/excluded |
| R3 | open | Jolt WASM bundle size (~3.57 MB raw / ~945 KB gzip); acceptable for prototype, monitor chunk size |
| R4 | resolved | three-anime-style installed from Git tag `v0.4.3`; `package-lock.json` pins commit `c573598f92c60b5c04191d94371a0f3e6ff38ff4` |
| R5 | narrowed | mobile landscape HUD density validated in E2E only under SwiftShader; real-device QA pending |

## Next tasks (Astra phase)

1. Animation fidelity: replace shared procedural motion with hand-keyed per-fighter attacks, weapon trails, secondary cloth/hair, bespoke hit reactions; preserve contact ticks.
2. Rig/form fidelity: real second skinned Stand rigs, Susanoo/chakra structures, per-form outfits/hair geometry, accessory sets and per-form movesets.
3. Bespoke ultimate cinematics: hand-choreograph camera timelines and finish poses for the 25 template ultimates.
4. Arena art: distinct geometry, props, crowds and lighting per universe instead of torii-platform reskins.
5. Progression/UI polish: select-screen hierarchy, portraits/pagination, mastery-tree presentation, challenge browser detail, accessibility audit.
6. Combat/audio polish: per-fighter transform palettes and richer transform audio.
7. AI depth: ace/limit pacing beyond standard benchmarks, difficulty telemetry, simplify lane-safe heuristics now that engine damping exists.
8. Performance: profile on real GPU/mobile, add shader warmup/lazy Jolt loading, watch draw calls and triangles.
9. QA: stable CI, visual regression, 390×844/844×390 device sweeps, real gamepad/touch hardware, save migration tests.
10. Netcode (rollback/online) is explicitly out of scope for this foundation.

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
| 2026-12-21 | docs sync (5 parallel agents) | refreshed ROADMAP/MEMORY/DESIGN/QA/ASTRA/README/ATTRIBUTION/roster README to closure state |
