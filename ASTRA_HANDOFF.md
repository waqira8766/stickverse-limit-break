# ASTRA_HANDOFF — Stickverse: Limit Break

> Continuation contract for the post-foundation phase. The foundation is functionally
> integrated and verified as described below. Everything listed under "Astra debt" is
> intentionally deferred fidelity work, not a missing foundation system.

## Where it runs / legal

- **Public build:** https://waqira8766.github.io/stickverse-limit-break/ — GitHub Pages `gh-pages`, HTTPS.
- **Repo:** https://github.com/waqira8766/stickverse-limit-break (public), default branch `main`.
- **Fan-prototype legal note:** unlicensed fan prototype using character/move names requested by the user. **Not cleared for commercial release**; an original-name rebrand is required before commercial publication. All art, rigs, animation, textures, VFX and audio are procedural/original. No ripped game assets, music, fonts, logos or long copied dialogue. Code is MIT (`LICENSE`); dependencies and fonts are documented in `docs/ATTRIBUTION.md`.

## Foundation delivered (verified)

- **Roster:** 25 specs across Dragon Ball / One Piece / Naruto / JoJo / Bleach; **325 moves** (8 normals + 4 specials + 1 ultimate each), **775 compiled clips**, **74 forms**, **0 factory validation errors**. Five starters (Goku, Luffy, Naruto, Jotaro, Ichigo); the other twenty unlock through earned currency.
- **Simulation:** fixed 60 Hz integer ticks, seeded xorshift RNG, typed event bus, deterministic replay tests. Renderer never mutates combat.
- **Combat:** startup/active/recovery frame data, height-sensitive block, parry, guard meter/break, counters, combo scaling, launches/juggles, knockdowns, hitstop, meter, best-of-three, timeout/double-KO.
- **Chains/forms:** directional chain resolution (forward/down variants), sequential transformations with meter cost, duration, upgraded special, interruption/refund handling, and unlock-gated form levels.
- **Lane integrity:** `vz` is damped and the pushbox resolves on the screen axis, preventing permanent depth drift. This restored roster melee liveness.
- **AI:** adaptive CPU with reaction delay, habits, move knowledge, Yuka steering, four difficulties, specials/parries/ultimates/transforms. AI-vs-AI benchmark now lands **36–64 hits with KOs** (previously 2–17 hits and zero KOs).
- **Abilities:** 13 generic special archetypes (beam/projectile/bomb/rush/barrage/teleport/slam/zone/counter/grab/stand/buff/clone/meteor), projectile/zone cleanup, cinematic ultimate director.
- **VFX:** pooled particles, form-aware auras, wings/truth-orbs/lightning tags, ribbons, afterimages, impact layers, screen effects, bloom/SMAA. Custom GLSL only; Effekseer intentionally not adopted.
- **Forms/Stands:** `FormLayer` consumes `vfxTags`, applies hair/eye/outfit accents and aura/emissive changes, and provides primitive JoJo Stand and Naruto spectral-avatar silhouettes. These are presentation baselines, not skinned second rigs.
- **Arenas:** `StageManager` exposes Celestial Torii + five universe themes (`dragonball`, `onepiece`, `naruto`, `jojo`, `bleach`), with destructible lanterns, debris and bell preserved across stages.
- **UI:** real `GameUI` mounted from `main.ts`; title → mode → 25-fighter select (universe filters, lock states, dossier/move list) → VS → battle HUD (health, KI, timer, combos, cooldowns, form state) → pause → results (reward/XP/mastery) → rematch/title. Settings, fullscreen, move list and controls sheets are connected.
- **Progression:** `ProgressionPanel` covers roster mastery, form gallery, upgrade trees and challenges; purchases persist through IndexedDB + localStorage/memory fallback. `Game.startMatch` enforces `canStartMatch`; locked fighters are blocked in UI and at the sim boundary.
- **Mobile/input:** floating analog stick, simultaneous multitouch, hold/tap latching, scale/opacity/deadzone/left-handed/safe-area options, compact landscape CSS; keyboard P1/P2, gamepad, and fullscreen with standard/WebKit fallbacks.
- **Physics/audio:** Jolt wasm-compat world, arena colliders, debris/ragdolls with cleanup and NaN guards; procedural WebAudio SFX and adaptive music. Both degrade safely if unavailable.
- **Docs:** `docs/DESIGN.md`, `docs/RESEARCH.md`, `docs/ATTRIBUTION.md`, `docs/QA.md`, `LICENSE`, module READMEs, this handoff and `MEMORY.md`.

## Build / test state

**Last verified:** 2026-12-21 (`npm run typecheck`, `npm run test`, `npm run test:e2e` discovery, `npm run build`).

| Gate | Result |
| --- | --- |
| `npm run typecheck` | **pass** |
| `npm run test` | **190/190 pass** (11 files) |
| `npm run build` | **pass** (`tsc -b` + Vite) |
| `npm run test:e2e` | **17 Playwright specs** in 6 files; discovery verified (`ls tests/e2e/*.spec.ts \| wc -l` → 6) |
| Production bundle | ~5.2 MB raw / ~1.4 MB gzip; Jolt ~3.57 MB (945 KB gzip) |
| Live runtime | boots and renders in headless Chromium; no JS console errors; first frame under software GL ~40s, real GPU unmeasured |

## Architecture map

| System | Files | Status |
| --- | --- | --- |
| Core/fixed sim | `src/core/**` | functional; deterministic |
| Combat | `src/combat/**` | functional; unit-tested |
| Fighter runtime | `src/fighters/{FighterSim,FighterView,Rig,FormLayer,types}.ts` | functional |
| Roster | `src/fighters/roster/**` | complete, validated |
| Animation | `src/animation/**` | procedural baseline |
| Abilities/ultimates | `src/abilities/**` | functional; template cinematics |
| Physics | `src/physics/**` | functional; Jolt tests pass |
| VFX/post | `src/vfx/**` | functional; form-aware |
| AI | `src/ai/**` | functional; roster benchmarked |
| Progression | `src/progression/**` | backend + UI integrated |
| UI | `src/ui/**` | mounted; 25-roster, HUD, touch, progression, stage select |
| Input | `src/input/**` | keyboard/gamepad/touch |
| Arenas | `src/arenas/**` | StageManager + 6 stages |
| Camera | `src/camera/**` | functional; framing tests |
| Audio | `src/audio/**` | procedural, full SFX coverage |
| Entry | `src/main.ts`, `src/core/Game.ts` | mounts UI and match flow |

## Astra debt (prioritized fidelity, not foundation blockers)

1. **Animation fidelity:** procedural clips are shared motion grammar. Replace with hand-keyed per-fighter attacks, weapon-specific trails, secondary cloth/hair and bespoke hit reactions. Preserve contact ticks.
2. **Rig/form fidelity (narrowed K10 defect):** Stand users and spectral avatars (JoJo Stands, Naruto Susanoo/chakra constructs) remain **primitive silhouettes**, and **per-form outfits, hair geometry and per-form movesets are absent** — forms currently re-tint the shared body and reuse the base moveset, with form hooks limited to `FormLayer` accents and the upgraded special. This is the concrete, narrowed K10 gap: it is a fidelity defect in the delivered foundation, not a missing system. Build second skinned Stand rigs, Susanoo/chakra structures, per-form outfit/hair geometry, accessory sets and form-specific move data.
3. **Ultimate cinematics:** 25 scripts are template-generated from archetype. Hand-choreograph camera timelines, bespoke staging and finish poses.
4. **Arena art:** six stages are functional reskins of the Celestial Torii platform. Author fully distinct geometry, props, crowds, lighting and destruction per universe.
5. **Progression/UI polish:** the progression panel and select screen are functional, not final art. Add visual hierarchy, roster pagination/portraits, mastery tree presentation, challenge browser detail, accessibility audit.
6. **Combat/audio polish:** `AnimeScreenEffect` transform flash colors still have legacy fallbacks; per-fighter palette hooks and richer transform audio are deferred.
7. **AI depth:** tune ace/limit pacing beyond the standard benchmarks, add difficulty-specific telemetry, and simplify the lane-safe heuristics now that engine damping exists.
8. **Performance:** first-frame shader/rig cost is heavy under software GL; profile on real GPU/mobile. High preset observed ~305 draw calls / 42k triangles. Jolt chunk is large; lazy/idle loading and shader warmup are candidates.
9. **QA:** Playwright specs exist but live execution is sensitive to SwiftShader load; add stable CI, visual regression, 390×844/844×390 device sweeps, real gamepad/touch hardware and save migration tests.
10. **Netcode:** rollback/online is out of scope for this foundation.
11. **Dependency hygiene:** `@theatre/core` `^0.7.2` is still declared in `package.json` `dependencies` (verified `grep -n "theatre" package.json` → line 22) but is **not imported anywhere in `src/`**. Remove it from runtime dependencies or add a written justification; until then it is tracked as unused in `docs/ATTRIBUTION.md`.

## Shared contracts

- Combat never reads render time or DOM. Use integer ticks and seeded RNG.
- `FighterSpec → buildRosterFighter → FighterDefinition`; forms are `FormBlueprint[]`.
- Special abilities use `MoveDef.ability` + `abilityData`; generic handling lives in `AbilitySystem`.
- Screen FX use `AnimeScreenEffect`; world FX use `VFXManager.attachFighters`.
- Stage selection is presentation-only through `StageManager`; combat bounds remain `ARENA`.
- Progression profile is versioned; never break saved data without migration.
- UI talks to the game through `GameUIHost`; the game never imports UI internals.
- Preserve lazy two-rig loading (D18); do not prebuild 25 rigs.

## Verification commands

```bash
npm install
npm run dev
npm run typecheck
npm run test
npm run test:e2e
npm run build
npm run preview
```

## Definition of done for the foundation

- All 25 specs resolve to playable definitions with 8/4/1 moves and form hooks. **Done.**
- Menu → universe/character select → battle → ultimate → KO → rematch works. **Done.**
- Progression saves, unlocks a fighter/form/upgrade and persists. **Done** (IndexedDB; UI + sim gate).
- Touch/gamepad/keyboard usable; fullscreen available. **Done** (real-device QA still recommended).
- Typecheck, unit, production build pass; Playwright suite exists. **Done.**
- Known debt documented here, in `MEMORY.md`, and `docs/QA.md`. **Done.**

Astra owns the next phase: AAA animation, rigs, cinematics, arena art, performance and tournament balance.
