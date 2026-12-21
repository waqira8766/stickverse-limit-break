# Godot UI Flow — W36 (versus splash + round intro)

Owner: W36 (`godot/scripts/ui_ext/`, `godot/scenes/ui_ext/`). All controls are
built procedurally in code; the `.tscn` files are minimal roots so there are no
external textures or assets to attribute.

## Versus Splash (`scripts/ui_ext/versus.gd` + `scenes/ui_ext/versus.tscn`)

VS splash shown between character select and battle. Diagonal two-tone ink
split background (`#0d0c14` / `#141220` with a gold seam), two fighter panels
(name, universe, archetype, three normalized stat bars: health / speed /
energy), a center "VS" burst label, and a stage-name banner along the bottom.

- **API:** `show_matchup(p1: Dictionary, p2: Dictionary, stage: Dictionary) -> void`
  - `p1`/`p2` are fighter JSON nodes (at minimum `name`, `universe`,
    `archetype`, `stats { maxHealth, walkSpeed, energyRegen }`).
  - `stage` needs at least `{"name": String}`.
- **Signals:** `finished` — emitted on accept/click/enter key skip (after a
  0.4 s grace) or auto-advance at ~2.4 s.
- **Flow:** select → `show_matchup(...)` → on `finished`, transition to the
  stage intro / battle scene.

## Round Intro (`scripts/ui_ext/round_intro.gd` + `scenes/ui_ext/round_intro.tscn`)

Transparent full-rect overlay: letterbox ink-splatter banners (procedural
polygons, ember accent lines) slide in, "ROUND N" shows for 75 presentation
ticks, then "FIGHT!" for 30 ticks. Never hides the fighters and holds no
combat state — battle logic just plays it over the arena.

- **API:** `play(round: int) -> void` and `finished` signal (emitted after the
  FIGHT banner).
- **Flow:** battle scene loads → `play(round_number)` → on `finished`, unfreeze
  the simulation.

## Recommended full flow order

title → mode → select → **versus splash** → **stage intro** → **round intro**
→ battle → **results** → rematch (loops back through versus → stage intro).
