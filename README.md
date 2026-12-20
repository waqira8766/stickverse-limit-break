# STICKVERSE: LIMIT BREAK

A 2.5D anime stickman fighting prototype built with TypeScript, Three.js and Jolt Physics.

**25 fighters across five anime universes. 8 normals, 4 specials, a cinematic ultimate and transformation paths each. Mastery, unlocks, upgrades and local saves.**

> Fan prototype. Not affiliated with or licensed by any rights holder. Character names are used as requested for a local fan build; all visuals, animation and audio are procedural/original. Do not commercially publish without IP permissions or an original-character rebrand.

## Play

```bash
npm install
npm run dev
```

Open `http://localhost:5173`. Choose a universe and fighter, then fight.

## Roster

| Universe | Fighters |
| --- | --- |
| Dragon Ball | Goku, Vegeta, Broly, Gohan, Frieza |
| One Piece | Luffy, Zoro, Sanji, Shanks, Law |
| Naruto | Naruto, Sasuke, Madara, Kakashi, Obito |
| JoJo’s Bizarre Adventure | Jotaro, DIO, Giorno, Josuke, Diavolo |
| Bleach | Ichigo, Aizen, Kenpachi, Byakuya, Yamamoto |

Five starters (Goku, Luffy, Naruto, Jotaro, Ichigo) are available immediately. The rest unlock with currency earned from matches, mastery and character challenges. Transformation forms unlock through mastery (target thresholds 2–80).

## Progression

- Mastery 1–100 per fighter with XP from wins, losses, performance and challenges.
- Character-specific upgrade trees: energy efficiency, cooldowns, defense, mobility, combo capacity and special power.
- Versioned IndexedDB profile with localStorage/memory fallback.
- Form previews and form-specific upgraded specials.
- No paid currency, no pay-to-win.

## Functional-foundation note

This build deliberately targets **complete systems over final art**. Per-fighter animation, form outfits, stands, arenas and ultimate camera packages are data-driven baselines. `ASTRA_HANDOFF.md` lists the exact visual/animation debt and upgrade path.

### Keyboard (P1)

| Action | Key |
| --- | --- |
| Move / crouch | `A` `D` / `S` |
| Jump / double jump | `W` |
| Dash (ground / air) | `Space` |
| Block — tap for parry window | `Shift` |
| Light attack (8-hit chain / air / low) | `J` |
| Heavy attack (ground / air) | `K` |
| Special 1 | `L` |
| Special 2 | `I` |
| Special 3 | `O` |
| Special 4 | `P` |
| Charge energy | `C` |
| Transform / Limit Break | `T` |
| Cinematic ultimate (100 meter) | `U` |
| Pause | `Esc` |

P2 uses the arrow keys, `Numpad 1–4`, `.` light, `/` heavy, `Enter` dash, `Shift` (right) block. Gamepads are auto-detected. Touch controls appear on touch devices and can be enabled in Settings.

### Gameplay systems

- **Frame-data combat** — startup / active / recovery, height-sensitive blocking, low/overhead hits, chain cancels.
- **Parry** — tap block just before impact to steal the turn, gain meter and stagger the attacker.
- **Combos & juggles** — damage scaling, launcher routes, air strings and ground bounces.
- **Meter** — build by attacking, charging, parrying and surviving. Spend on specials, Limit Break transformation or a cinematic ultimate.
- **Adaptive CPU** — tracks your habits (jump rate, block rate, preferred range, aggression) and adjusts its own risk profile.
- **Destructible arena** — Jolt-driven stone lanterns and rail debris, plus KO ragdolls.
- **Cinematic ultimates** — frame-based camera choreography, letterboxing, impact frames and a bespoke finish for each fighter.

## Tech

| Layer | Tech |
| --- | --- |
| Build | Vite 6, TypeScript 5.9, strict |
| Render | Three.js r186, pmndrs/postprocessing, custom GLSL |
| Anime look | `@xymeow/three-anime-style` cel shading, hull outlines, painted brush maps |
| Roster | Data-driven 25-fighter spec pipeline + procedural per-fighter clips |
| Progression | Versioned IndexedDB profile, mastery, unlocks, upgrades |
| Physics | Jolt Physics WASM (`jolt-physics`), debris + ragdolls |
| AI | Custom adaptive state machine + Yuka steering intent |
| Noise/LOD | FastNoiseLite, meshoptimizer |
| Audio | Procedural WebAudio SFX + adaptive synth score |
| QA | Vitest, Playwright, screenshot inspection |

## Scripts

```bash
npm run typecheck
npm run test
npm run test:e2e
npm run build
npm run preview
```

Static output goes to `dist/` and is GitHub Pages-ready (`base: './'`). Deployment is intentionally not configured.

## Documentation

- [`ASTRA_HANDOFF.md`](ASTRA_HANDOFF.md) — continuation contract, known debt and polish roadmap
- [`ROADMAP.md`](ROADMAP.md) — milestones and acceptance criteria
- [`MEMORY.md`](MEMORY.md) — live engineering journal
- [`docs/DESIGN.md`](docs/DESIGN.md) — combat, characters, controls and visual direction
- [`docs/RESEARCH.md`](docs/RESEARCH.md) — library evaluation
- [`docs/ATTRIBUTION.md`](docs/ATTRIBUTION.md) — licenses and credits
- [`docs/QA.md`](docs/QA.md) — verification matrix
- [`AGENTS.md`](AGENTS.md) — contributor/agent contract

## License

Code © 2026. Released under the MIT license (see `LICENSE`). Third-party libraries retain their own licenses; fonts and generated assets are documented in `docs/ATTRIBUTION.md`.
