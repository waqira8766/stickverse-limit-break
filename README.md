# STICKVERSE: LIMIT BREAK

A 2.5D anime stickman fighting game built with **Godot 4.8** (GL Compatibility renderer, GDScript).
25 fighters across five universes: 8 normals, 4 specials, a cinematic ultimate and transformation
paths each. Mastery, unlocks, upgrades, replays, training, and local saves.

> **Fan prototype.** Not affiliated with or licensed by any rights holder. Character names are used
> for a local fan build; all visuals, animation and VFX are procedural/original. Audio is synthesized
> or CC0 (see `godot/docs/AUDIO_ASSETS.md`). Do not publish commercially without IP permission or an
> original-character rebrand.

## Run

```bash
godot --path godot                      # play (Godot 4.8)
godot --headless --path godot --import  # refresh class cache (needed once before tests)
bash godot/tools_test/run_all.sh --strict   # every test suite
bash godot/tools_build/build_web.sh         # web export (needs export templates)
```

## Repository layout

| Path | Purpose |
| --- | --- |
| `godot/` | The game: project, scripts, scenes, data, shaders, assets, tests, tools |
| `godot/data/` | Data-driven fighters, moves, stages (validated by `tools_data/validate.gd`) |
| `godot/tests/`, `godot/scripts/**/*_test.gd` | Headless SceneTree test suites |
| `godot/docs/` | Design, architecture, testing, build and asset docs |
| `.github/workflows/godot.yml` | CI: import, test suites, data validation, attribution audit, Linux export artifact |
| `.github/workflows/pages.yml` | Builds and deploys the Godot 4.8 Web export to GitHub Pages from `main` |

The live web build is deployed from `main` via GitHub Actions (`pages.yml`).

See [godot/README.md](godot/README.md) for architecture and [AGENTS.md](AGENTS.md) for contributor rules.
