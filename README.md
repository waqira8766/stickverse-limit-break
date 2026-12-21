# STICKVERSE: LIMIT BREAK

A 2.5D anime stickman fighting prototype built with TypeScript, Three.js and Jolt Physics.

**25 fighters across five anime universes. 8 normals, 4 specials, a cinematic ultimate and transformation paths each. Mastery, unlocks, upgrades and local saves.**

> **Fan prototype.** Not affiliated with or licensed by any rights holder. Character names are used as requested for a local fan build; all visuals, animation and audio are procedural/original. Do not commercially publish without IP permissions or an original-character rebrand.

---

## Play

### Development

```bash
npm install
npm run dev
```

Open `http://localhost:5173`. Choose a universe and fighter, then fight.

### Production Build

```bash
npm run build
npm run preview
```

Serves the production build on `http://localhost:4173`.

### Deployed Demo

A live demo is available at: https://waqira8766.github.io/stickverse-limit-break/

> **Note:** A Pages demo is published from the `gh-pages` branch; source and deployment are kept separate. Deployment automation is intentionally not configured, and any refresh of the published build requires explicit user approval.

---

## Roster

| Universe | Fighters |
| --- | --- |
| Dragon Ball | Goku, Vegeta, Broly, Gohan, Frieza |
| One Piece | Luffy, Zoro, Sanji, Shanks, Law |
| Naruto | Naruto, Sasuke, Madara, Kakashi, Obito |
| JoJo's Bizarre Adventure | Jotaro, DIO, Giorno, Josuke, Diavolo |
| Bleach | Ichigo, Aizen, Kenpachi, Byakuya, Yamamoto |

Five starters (Goku, Luffy, Naruto, Jotaro, Ichigo) are available immediately. The rest unlock with currency earned from matches, mastery and character challenges. Transformation forms unlock through mastery (target thresholds 2-80).

**Status:** All 25 fighter specs are data-complete with procedural animation baselines. See [ASTRA_HANDOFF.md](ASTRA_HANDOFF.md) for the visual polish roadmap and the "Astra debt" list of fidelity work still outstanding (hand-keyed animation, Stand/spectral rigs, form outfits, bespoke cinematics).

---

## Progression

- **Mastery 1-100** per fighter with XP from wins, losses, performance and challenges
- **Character-specific upgrade trees**: energy efficiency, cooldowns, defense, mobility, combo capacity and special power
- **Versioned IndexedDB profile** with localStorage/memory fallback
- **Form previews** and form-specific upgraded specials
- **No paid currency, no pay-to-win** — all currency earned through play

---

## Functional-foundation note

This build deliberately targets **complete systems over final art**. Per-fighter animation, form outfits, stands, arenas and ultimate camera packages are data-driven baselines. [ASTRA_HANDOFF.md](ASTRA_HANDOFF.md) lists the exact visual/animation debt and upgrade path.

### Current Implementation Status

| System | Status |
| --- | --- |
| Core combat (60 Hz deterministic) | ✅ Functional |
| 25 fighter specs + moves | ✅ Data-complete |
| Procedural animation clips | ✅ Baseline (325+ clips) |
| Hitbox/hurtbox math | ✅ Implemented |
| Parry/block/guard systems | ✅ Implemented |
| Meter and combo systems | ✅ Implemented |
| Adaptive CPU AI | ✅ Functional |
| Jolt physics (debris/ragdolls) | ✅ Integrated |
| Cel shading + anime look | ✅ Implemented |
| Procedural VFX | ✅ Implemented |
| Procedural audio | ✅ Implemented |
| Progression (IndexedDB) | ✅ Functional |
| UI (title, 25-fighter select, HUD, results, rematch) | ✅ Integrated |
| Progression screen (mastery/forms/upgrades/challenges) | ✅ Integrated |
| Stage select + 5 universe arena themes | ✅ Integrated |
| Touch controls (floating stick, multitouch, layout options) | ✅ Integrated |
| Fullscreen (with browser fallbacks) | ✅ Integrated |
| Gamepad + keyboard (P1/P2) | ✅ Integrated |
| Unit/integration tests | ✅ 190 passing |
| Typecheck + production build | ✅ Passing |
| Playwright E2E coverage | ✅ 17 specs in 6 files (`npm run test:e2e`) |
| Hand-keyed animation | ❌ Deferred to Astra |
| Bespoke ultimate cinematics | ❌ Deferred to Astra |

---

### Keyboard (P1)

| Action | Key |
| --- | --- |
| Move Left | `A` |
| Move Right | `D` |
| Crouch | `S` |
| Jump / double jump | `W` |
| Dash (ground / air) | `Space` |
| Block — tap for parry window | `Left Shift` |
| Light attack | `J` |
| Heavy attack | `K` |
| Special 1 | `L` |
| Special 2 | `I` |
| Special 3 | `O` |
| Special 4 | `P` |
| Charge energy | `C` |
| Transform / Limit Break | `T` |
| Cinematic ultimate (100 meter) | `U` |
| Pause | `Esc` |

### Keyboard (P2)

| Action | Key |
| --- | --- |
| Move Left | `Arrow Left` |
| Move Right | `Arrow Right` |
| Crouch | `Arrow Down` |
| Jump / double jump | `Arrow Up` |
| Dash | `Enter` |
| Block | `Right Shift` |
| Light attack | `Numpad 1` |
| Heavy attack | `Numpad 2` |
| Special 1 | `Numpad 3` |
| Special 2 | `Numpad 4` |
| Charge energy | `Numpad 5` |
| Transform | `Numpad 6` |
| Ultimate | `Numpad 7` |

P2 can also use `Numpad .` for light and `/` for heavy attacks as alternative mappings.

**Gamepads** are auto-detected. **Touch controls** appear on touch devices and can be enabled in Settings for non-touch devices.

---

### Gameplay systems

- **Frame-data combat** — startup / active / recovery, height-sensitive blocking, low/overhead hits, chain cancels
- **Parry** — tap block just before impact to steal the turn, gain meter and stagger the attacker
- **Combos & juggles** — damage scaling, launcher routes, air strings and ground bounces
- **Meter** — build by attacking, charging, parrying and surviving. Spend on specials, Limit Break transformation or a cinematic ultimate
- **Adaptive CPU** — tracks your habits (jump rate, block rate, preferred range, aggression) and adjusts its own risk profile
- **Destructible arena** — Jolt-driven stone lanterns and rail debris, plus KO ragdolls
- **Cinematic ultimates** — frame-based camera choreography, letterboxing, impact frames and a bespoke finish for each fighter

---

## Tech Stack

| Layer | Tech |
| --- | --- |
| Build | Vite 6, TypeScript 5.9, strict mode |
| Render | Three.js r186, pmndrs/postprocessing, custom GLSL |
| Anime look | `@xymeow/three-anime-style` cel shading, hull outlines, painted brush maps |
| Roster | Data-driven 25-fighter spec pipeline + procedural per-fighter clips |
| Progression | Versioned IndexedDB profile, mastery, unlocks, upgrades |
| Physics | Jolt Physics WASM (`jolt-physics`), debris + ragdolls |
| AI | Custom adaptive state machine + Yuka steering intent |
| Noise/LOD | FastNoiseLite, meshoptimizer |
| Audio | Procedural WebAudio SFX + adaptive synth score |
| QA | Vitest, Playwright, screenshot inspection |

---

## Scripts

```bash
# Development
npm run dev            # Start dev server on :5173

# Verification
npm run typecheck     # TypeScript type checking
npm run test          # Vitest unit/integration tests
npm run test:e2e      # Playwright browser tests
npm run verify        # All verification (typecheck + test + test:e2e)

# Build
npm run build         # Production build to dist/
npm run preview       # Serve production build on :4173
```

Static output goes to `dist/` and is GitHub Pages-ready (`base: './'`). A demo is published from the `gh-pages` branch; **deployment automation is intentionally not configured** and any refresh requires explicit user approval.

---

## Documentation

| Document | Description |
| --- | --- |
| [ASTRA_HANDOFF.md](ASTRA_HANDOFF.md) | Continuation contract, known debt and polish roadmap |
| [ROADMAP.md](ROADMAP.md) | Milestones and acceptance criteria |
| [MEMORY.md](MEMORY.md) | Live engineering journal |
| [docs/DESIGN.md](docs/DESIGN.md) | Combat rules, roster, controls, visual direction and progression |
| [docs/RESEARCH.md](docs/RESEARCH.md) | Library evaluation and architectural decisions |
| [docs/ATTRIBUTION.md](docs/ATTRIBUTION.md) | Third-party licenses, credits and font attribution |
| [docs/QA.md](docs/QA.md) | Verification matrix, test commands and QA checklist |
| [AGENTS.md](AGENTS.md) | Contributor/agent contract |
| [src/*/README.md](src/ai/README.md) | Module-level notes for `src/ai`, `src/audio`, `src/physics`, `src/progression`, `src/vfx` |

---

## Source Code

The source code is available at: https://github.com/waqira8766/stickverse-limit-break

---

## License

Code © 2026. Released under the MIT license (see [LICENSE](LICENSE)).

Third-party libraries retain their own licenses; fonts and generated assets are documented in [docs/ATTRIBUTION.md](docs/ATTRIBUTION.md).

---

## Contributing

See [AGENTS.md](AGENTS.md) for the contributor/agent contract. This project follows strict TypeScript, deterministic simulation and no-ripped-assets policies.

---

## Acknowledgments

- All third-party library authors (see [docs/ATTRIBUTION.md](docs/ATTRIBUTION.md))
- The open-source community for the excellent tools and libraries
- Font authors: Dharma Type (Bebas Neue), Chakra Petch Project (Chakra Petch)
