# Portraits (W41)

Procedural character preview/portrait pipeline for the Godot 4.8 rebuild.
Generates select-card and hero portraits for all 25 fighters with **zero
external assets** — everything is primitive-mesh geometry lit in-engine.

## Pipeline

`scripts/render_ext/portrait_gen.gd` (`PortraitGen`, `SceneTree` script):

1. Resolves fighter specs from `data/roster_manifest.json` (id, universe,
   archetype).
2. Builds a rig for each fighter:
   - **Rig path** — if a `RigBuilder` exists (engine `ClassDB` check, or a
     script at `res://scripts/render/rig_builder.gd` /
     `res://scripts/render_ext/rig_builder.gd` exposing
     `build_rig(spec: Dictionary) -> Node3D`), it is used. This is consumed
     defensively: a missing script, method, or null return falls through to
     the placeholder. **When W6's real rigs land, they are picked up
     automatically — no changes needed here.**
   - **Placeholder path** — deterministic anime stickman silhouette
     (FNV-1a hash of the fighter id, no `Math.random`) colored from a
     per-universe palette so every fighter always gets a portrait.
3. Renders each rig in a `SubViewport` (`transparent_bg`, own world,
   MSAA 2×) from 3 angles — front 3/4, profile, low hero — with neutral
   3-point lighting (warm key, cool fill, warm rim).
4. Saves PNGs with an alpha channel.

Deterministic: same roster + code ⇒ byte-identical framing; no time,
render-quality, or locale branching.

## CLI

```bash
# All 25 fighters (recommended entry point; prints a summary)
godot/tools_evidence/capture_portraits.sh

# Subset
godot/tools_evidence/capture_portraits.sh goku luffy

# Direct (ids via user args after --)
xvfb-run -a godot --path godot \
  --script res://scripts/render_ext/portrait_gen.gd -- --fighters=goku,luffy
```

Requires `xvfb-run` (GL Compatibility needs a rasterizer; `--headless`
cannot produce pixels).

## Naming convention

```
assets/portraits/<fighter_id>_front34.png   256x256  select card, 3/4 view
assets/portraits/<fighter_id>_profile.png   256x256  select card, side view
assets/portraits/<fighter_id>_lowhero.png   256x256  select card, low angle
assets/portraits/<fighter_id>_hero.png      512x512  results/victory hero shot
```

25 fighters × 4 = 100 PNGs per full run (≈2.2 MB total).

## Consumption (W10 character select)

```gdscript
var path := "res://assets/portraits/%s_front34.png" % fighter_id
var tex: Texture2D = load(path) if ResourceLoader.exists(path) else null
if tex == null:
    card.use_procedural_art(fighter_id)   # fallback: drawn card art
else:
    card.texture = tex
```

Rules for consumers:

- Never assume a portrait exists; always fall back to procedural card art.
  The generator guarantees a file on every run, but a fresh checkout or a
  new fighter added without re-running the capture will not have one.
- `hero.png` is for results/versus screens; the three 256×256 angles are
  for select cards (use `front34` as the default).
- PNGs have transparency — draw the card background behind them.
- Regenerate with `capture_portraits.sh <fighter_id>` after changing a
  fighter's palette/universe; per-fighter runs overwrite only that id.
