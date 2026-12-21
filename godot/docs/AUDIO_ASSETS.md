# Audio assets — `godot/assets/audio`

Optional, higher-fidelity replacement SFX and ambience beds for the Godot 4.8
build. The primary audio system is W14's procedural WebAudio-style synth engine
(ported from `src/audio/`); when `godot/data/audio_manifest.json` lists a file
for a canonical SFX id, the engine should prefer that file, otherwise it
synthesizes the cue.

**Music is NOT downloaded.** The score is the bespoke original 8-bar 92 BPM
shrine cue synthesized at runtime by the music director (see
`src/audio/README.md`). No music files exist in this tree and none should be
downloaded — the entire soundtrack is original, generated in-engine.

## Fallback contract

1. The engine looks up the canonical SFX id in `audio_manifest.json`.
2. If present, load `file` and play it (apply `gain_db`, pitch variance in
   engine). `unmapped_ids` are synthesized by the procedural engine instead.
3. If a listed file is missing at runtime, fall back to synthesis for that id —
   a missing/failed asset must never break gameplay.
4. Ambience beds loop (`loop: true`); play them via looping
   `AudioStreamOggVorbis` with the manifest `gain_db`.

## Provenance & normalization

Every file was re-encoded with FFmpeg 6.1.1: **44.1 kHz, OGG Vorbis q5**.
SFX are silence-trimmed and loudness-normalized to **-16 LUFS integrated**
(true peak ≤ -1.5 dBTP). Ambience beds are **not** silence-trimmed (loop
integrity) and normalized to **-20 LUFS** so they sit under the SFX bus.
No other processing was applied.

| File (relative to `godot/assets/audio/`) | Source pack / file | Author | License | URL | Modifications |
| --- | --- | --- | --- | --- | --- |
| `sfx/swing.ogg` | Kenney "Impact Sounds"→ n/a; Swishes Sound Pack `swish-2.wav` | artisticdude | CC0 1.0 | https://opengameart.org/content/swishes-sound-pack | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/swing_heavy.ogg` | Swishes Sound Pack `swish-7.wav` | artisticdude | CC0 1.0 | https://opengameart.org/content/swishes-sound-pack | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/dash.ogg` | Swishes Sound Pack `swish-5.wav` | artisticdude | CC0 1.0 | https://opengameart.org/content/swishes-sound-pack | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/dash_air.ogg` | Swishes Sound Pack `swish-11.wav` | artisticdude | CC0 1.0 | https://opengameart.org/content/swishes-sound-pack | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/jump_heavy.ogg` | Swishes Sound Pack `swish-9.wav` | artisticdude | CC0 1.0 | https://opengameart.org/content/swishes-sound-pack | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/hit_light.ogg` | Kenney Impact Sounds `impactPunch_medium_000.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/hit_heavy.ogg` | Kenney Impact Sounds `impactPunch_heavy_000.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/hit_slam.ogg` | Kenney Sci-Fi Sounds `lowFrequency_explosion_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/hit_energy.ogg` | Kenney Sci-Fi Sounds `laserSmall_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/hit_void.ogg` | Kenney Sci-Fi Sounds `laserRetro_002.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/block.ogg` | Kenney Impact Sounds `impactWood_medium_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/parry.ogg` | Kenney Impact Sounds `impactBell_heavy_003.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/counter.ogg` | Kenney Impact Sounds `impactMetal_heavy_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/guard_up.ogg` | Kenney RPG Audio `cloth2.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/rpg-audio | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/guard_break.ogg` | Kenney Impact Sounds `impactGlass_heavy_002.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/denied.ogg` | Kenney Interface Sounds `error_006.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/interface-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/clash.ogg` | Kenney Impact Sounds `impactMetal_light_002.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/jump.ogg` | Kenney RPG Audio `cloth1.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/rpg-audio | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/jump_double.ogg` | Kenney RPG Audio `cloth3.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/rpg-audio | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/land.ogg` | Kenney Impact Sounds `impactSoft_medium_000.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/body_fall.ogg` | Kenney Impact Sounds `impactSoft_heavy_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/slam.ogg` | Kenney Sci-Fi Sounds `explosionCrunch_000.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/fight_call.ogg` | Kenney Impact Sounds `impactBell_heavy_000.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/ko_call.ogg` | Kenney Impact Sounds `impactBell_heavy_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/pause.ogg` | Kenney Interface Sounds `bong_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/interface-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/menu_hover.ogg` | Kenney Interface Sounds `tick_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/interface-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/menu_select.ogg` | Kenney Interface Sounds `confirmation_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/interface-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/menu_back.ogg` | Kenney Interface Sounds `back_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/interface-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/transform.ogg` | Kenney Sci-Fi Sounds `spaceEngine_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/charge_start.ogg` | Kenney Sci-Fi Sounds `spaceEngineLow_002.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/charge_tick.ogg` | Kenney Interface Sounds `tick_004.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/interface-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/beam_fire.ogg` | Kenney Sci-Fi Sounds `laserLarge_000.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/void_release.ogg` | Kenney Sci-Fi Sounds `laserRetro_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/void_zone.ogg` | Kenney Sci-Fi Sounds `spaceEngineLow_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/void_burst.ogg` | Kenney Sci-Fi Sounds `explosionCrunch_002.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/teleport.ogg` | Kenney Sci-Fi Sounds `glitch_002.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/rush_start.ogg` | Kenney Sci-Fi Sounds `laserSmall_004.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/barrier.ogg` | Kenney Sci-Fi Sounds `forceField_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/ultimate_start.ogg` | Kenney Sci-Fi Sounds `spaceEngineLarge_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/ultimate_finish.ogg` | Kenney Sci-Fi Sounds `lowFrequency_explosion_000.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/sci-fi-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/cinematic_hit.ogg` | Kenney Impact Sounds `impactPlate_heavy_000.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/impact-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/combo_accent.ogg` | Kenney Interface Sounds `pluck_001.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/interface-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `sfx/fallback.ogg` | Kenney Interface Sounds `select_002.ogg` | Kenney | CC0 1.0 | https://kenney.nl/assets/interface-sounds | trim silence, -16 LUFS, 44.1k ogg q5 |
| `ambience/wind.ogg` | "Space Winds" `space-wind.mp3` | aquinn | CC0 1.0 | https://opengameart.org/content/space-winds | -20 LUFS, 44.1k ogg q5 (no trim: loop) |
| `ambience/wind_cold.ogg` | "Winter Wind" `winter-wind.mp3` | wipics | CC0 1.0 | https://opengameart.org/content/winter-wind | -20 LUFS, 44.1k ogg q5 (no trim: loop) |
| `ambience/wind_gusts.ogg` | "wind whoosh loop" `wind woosh loop.ogg` | sketchman3 | CC0 1.0 | https://opengameart.org/content/wind-whoosh-loop | -20 LUFS, 44.1k ogg q5 (no trim: loop) |
| `ambience/fire.ogg` | "Fireplace Sound loop" `fire.wav` | pagdev | CC0 1.0 | https://opengameart.org/content/fireplace-sound-loop | -20 LUFS, 44.1k ogg q5 (no trim: loop) |
| `ambience/water.ogg` | "Sea and river wave sounds" `Vistula.mp3` (0:30–1:00) | randommind | CC0 1.0 | https://opengameart.org/content/sea-and-river-wave-sounds | cut 0:30–1:00, -20 LUFS, 44.1k ogg q5 |
| `ambience/crowd.ogg` | "Crowd Shouting/Speaking Ambience" `crowd_shouting.ogg` | starninjas | CC0 1.0 | https://opengameart.org/content/crowd-shoutingspeaking-ambience | -20 LUFS, 44.1k ogg q5 (no trim: loop) |

## License summary

- Kenney packs (impact / interface / sci-fi / RPG): **CC0 1.0**, © Kenney.
- OpenGameArt files above: **CC0 1.0** (verified on each asset page).
- No CC-BY files shipped; CC-BY-SA (e.g. "Free General Ambience Sounds") was
  evaluated and **rejected** because share-alike is outside the allowed set.

## Blocked / not used

- **Freesound.org**: requires an account for downloads — blocked per rules; not used.
- **YouTube rips, game audio, commercial sample libraries**: not used.
- **"Free General Ambience Sounds" (OGA)**: CC-BY-SA 4.0 — rejected license.
- **Mixamo**: account-gated — not used (and audio is not its purpose).

## Canonical id coverage

All 43 canonical SFX ids from `src/audio/README.md` (14 combat + 8 movement +
6 flow + 14 abilities + `fallback`) have a file in
`godot/assets/audio/sfx/<id>.ogg` and an entry in the manifest.
`unmapped_ids` is empty. Ambience beds: `wind`, `wind_cold`, `wind_gusts`,
`fire`, `water`, `crowd`.
