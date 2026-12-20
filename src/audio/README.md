# `src/audio` — procedural shrine audio

Zero-asset, zero-network WebAudio for **Stickverse: Limit Break**. Every sound in
this folder is synthesized at runtime from oscillators, filtered noise, FM and
envelopes. There are no audio files, sample packs, remote URLs or copyrighted
melodies. The score is an original 8-bar modal cue written for this project.

```
src/audio/
  AudioEngine.ts    public API, buses, limiter, voice cap, EventBus adapter
  MusicDirector.ts  adaptive 92 BPM shrine score and audio-clock scheduler
  SfxLibrary.ts     every canonical SFX id, aliases and the unknown-id fallback
  instruments.ts    koto/shamisen, shakuhachi, taiko, bowl, pads, bass, horn
  dsp.ts            noise/IR generation, wave tables, VoiceBuilder
  index.ts          convenience exports
```

## Quick start

```ts
import { AudioEngine } from './audio/AudioEngine';
import { defaultSettings } from './core/Settings';

const settings = defaultSettings();
const audio = new AudioEngine(settings);

// Must be called from a user gesture (click / tap / keydown).
button.addEventListener(
  'pointerdown',
  () => {
    void audio.init().then(() => {
      audio.setIntensity(0.25);
      audio.startMusic('menu');
    });
  },
  { once: true },
);

// Later, choose what the game needs:
const detach = audio.attach(battle.eventBus);
audio.setIntensity(0.8);
audio.startMusic('battle');

// On pause / results:
audio.setPaused(true);
audio.stopMusic(0.9);

// On teardown (match, route change, app shutdown):
detach();
audio.dispose();
```

`new AudioEngine(settings)` does **not** create an `AudioContext` and makes no
sound. Nothing is created until `init()` (or `resume()` before init) is called
from a real user interaction, so the game never autoplays before a gesture.

## Public API

```ts
export class AudioEngine {
  constructor(settings: GameSettings);

  init(): Promise<void>;
  resume(): Promise<void>;
  suspend(): void;

  setVolumes(master: number, sfx: number, music: number): void;
  setIntensity(value: number): void;

  startMusic(mode: 'menu' | 'battle' | 'cinematic'): void;
  stopMusic(fadeSeconds?: number): void;

  playSfx(id: string, opts?: { volume?: number; pitch?: number; pan?: number }): void;

  setPaused(paused: boolean): void;
  dispose(): void;

  attach(bus: EventBus): () => void; // optional, returns detach
}
```

| Method | Behaviour |
| --- | --- |
| `init()` | Creates the context and graph. Idempotent. Call from a gesture. If music was requested before init, it starts now. Never throws. |
| `resume()` | Resumes a suspended context (tab return, browser policy). Calls `init()` if no context exists yet. |
| `suspend()` | Suspends the context and frees the audio clock. Music resumes on `resume()`. |
| `setVolumes(m, s, mu)` | 0..1 each. Applied through a perceptual curve with a 60 ms ramp. Pass the settings values whenever they change. |
| `setIntensity(v)` | 0..1. Smoothly (≈320 ms) changes the active music layers. Does not restart the loop. |
| `startMusic(mode)` | Starts, resumes or crossfades the score. Called before init it is stored and applied after init. Calling with the current mode resumes a fade-out; another mode crossfades. |
| `stopMusic(fade)` | Fades the score out (default 0.8 s). The already-scheduled lookahead plays under the fade. |
| `playSfx(id, opts)` | One-shot cue. `volume` 0..1.5 (default 1), `pitch` 0.5..2 (default 1), `pan` -1..1 (default 0). Unknown ids use the fallback; they never throw. |
| `setPaused(p)` | Ducks music to 28% and stops a charge bed while paused. SFX stay available for menus. Does not suspend the context. |
| `dispose()` | Detaches buses, stops music, stops the charge, disconnects nodes and closes the context. Terminal for that instance. |
| `attach(bus)` | Subscribes to gameplay events (see below). Returns a detach function. Attaching twice to the same bus returns the existing detach. |

### Signal flow

```
SFX voices -> per-voice gain -> stereo panner ---> sfx bus ---\
                         \-> per-voice reverb send -> sfx send -\
                                                                  -> convolver -> reverb return -\
music layers -> music fade -> pause duck -> music tone -> music volume ---------------------------> master
                                                                                                    |
                                                                                     high-pass -> compressor -> limiter -> destination
```

- Stereo panning is per SFX voice (`StereoPannerNode`).
- The reverb impulse is generated at init: a wide, dark stone/cedar shrine hall
  (~3.2 s) with predelay and early pillar reflections.
- The master chain has a gentle compressor and a safety limiter, so a busy
  ultimate cannot clip the output.

## Adaptive music

`MusicDirector` is an original 8-bar, 92 BPM shrine battle cue.

- **Key**: D hirajoshi / minor colour. Chords: Dm add9 — Bbmaj7 — Gm add9 —
  A7sus4 — Dm — Fmaj7 — Gm7 — Asus4. The koto hook uses D E F A Bb.
- **Instruments**: taiko (`don`, `ka`, `tsu`, `shime`), low breathy
  shakuhachi-like lead, koto and shamisen plucks, bass pulse, choir-like pad,
  temple bowl, air bed and a low shrine horn. Koto sits slightly left, the lead
  slightly right, the bell left and the air bed right, so the ensemble has width
  even before the stereo shrine reverb.
- **Loop**: 8 bars = 128 sixteenth-note steps (~20.9 s), scheduled seamlessly.
  The scheduler never depends on a sample loop, so there is no seam.
- **Clock**: a 25 ms interval is only a wake-up call. Note times are computed
  from `AudioContext.currentTime` and scheduled 180 ms ahead. There is no
  `setTimeout` note timing and no drift from the JS event loop.
- **Intensity**:
  - `0.0–0.2`: drone, pad, bowl, sparse koto, heartbeat taiko, root bass.
  - `0.2–0.45`: regular taiko, more koto, bass on 1 and 3, first shakuhachi.
  - `0.45–0.7`: full groove, offbeat rim, choir bloom, denser bass.
  - `0.7–1.0`: shime/tsu accents, shaker, fill at the end of each 4-bar phrase,
    full lead and high choir.
- **Modes**:
  - `menu`: caps effective intensity at 0.36, removes the battle groove, keeps
    the shrine bed, bowl, sparse koto and a distant shakuhachi.
  - `battle`: full adaptive layers, capped at 1.
  - `cinematic`: caps at 0.9, removes the groove, adds choir/horn swells and
    sustained shakuhachi, keeps sparse taiko accents.
- **Transitions**: start fades in over 0.9 s; a mode change fades the old grid
  out in 0.44 s and begins the new cue at the bottom of the ramp; stop follows
  the requested fade. The score is scheduled, not streamed.

`setIntensity` is the only required battle hook. Drive it from health/meter
pressure, combo length or a round-state heuristic; the engine also works with a
fixed value.

## EventBus attachment

`attach(bus)` is optional. Use it when the Battle layer emits semantic events
and you do not want to hand-wire every cue. If the game already calls
`playSfx` manually, the dedupe rules below prevent double sounds.

| Event | Cue |
| --- | --- |
| `sfx` | Plays the exact id with the event's `volume` and `pitch`. |
| `hit` | Maps `impact`: `heavy`→`hit_heavy`, `slam`→`hit_slam`, `energy`→`hit_energy`, `void`→`hit_void`, `ultimate`→`cinematic_hit`, everything else→`hit_light`. Volume follows damage and pan follows the hit point. |
| `block` | `block`, panned to the contact point. |
| `parry` | `counter` when `rawDamage === 0 && critical` (the counter/repulsion case), otherwise `parry`. |
| `announce` | `FIGHT!`→`fight_call`, `K.O.` / `DOUBLE K.O.`→`ko_call`, `GUARD BREAK`→`guard_break`. Other announcements stay silent so they do not fight the existing cues. |
| `ultimateStart` | `ultimate_start`, pitched down slightly for Shiro. |
| `combo` | A very quiet `combo_accent` at 5, 10, 15… hits, with rising pitch. |
| `transform` | `transform`, gently pitched per fighter. |
| `fighterEvent` | Extra adapter: `chargeStart` opens the charge swell and resets the charge tick counter. Every second `chargeTick` (≈0.27 s) plays a rising `charge_tick`, so a held charge stays alive until the fighter stops charging; the combat layer has no charge-stop event. |

### Duplicate suppression

Two windows run inside `playSfx`:

1. **Exact id**: the same id is ignored within **12 ms**. This collapses a manual
   `playSfx('swing')` and the same `sfx` event emitted in one frame.
2. **Family**: related cues are ignored within their family window. Key families
   are `impact` (14–20 ms, collapses `hit` + explicit `hit_light`), `parry`
   (60–80 ms, collapses `parry`/`counter`), `block` (14 ms), `ko_call` and
   `fight_call` (400 ms), `transform` (400 ms), `ultimate` (500–600 ms),
   `guardbreak` (200 ms), `charge` (exact-id only) and `combo` (120 ms).

Movement, beam, void and UI cues keep family windows at 0, so intentional rapid
repeats still play; the 12 ms exact-id window is all they need. If you do not
call `attach` at all, manual cues still work and still use the exact-id window.

## Charge bed

- `charge_start` is a ~1.4 s rising, tremolo'd energy swell (not a stuck loop).
- `charge_tick` adds a short rising pulse; the attach adapter emits one every
  second `chargeTick` fighter event (≈0.27 s). The pitch rises with the number
  of ticks, so a long hold builds tension without a long stuck tail or a busy
  Geiger-counter rattle.
- `playSfx('charge_stop')` / `charge_end` fades the bed immediately.
- `setPaused(true)`, a new charge and `dispose()` also stop it.

## Sound ids

Every canonical id below is implemented. Aliases in the right column resolve to
the canonical cue. Any unknown id is token-matched (`hit`, `menu`, `void`,
`beam`, …) and otherwise plays the quiet generic `fallback`; a missing id never
breaks the game.

### Combat

| Id | Description | Aliases |
| --- | --- | --- |
| `swing` | Light air-cut: band-passed noise sweep + high air layer. | `swing_light` |
| `swing_heavy` | Heavy swing with low body thump and a wider air band. | |
| `hit_light` | Fast crack + 198→64 Hz body + tiny click. | `hit`, `light_hit`, `hit_air` |
| `hit_heavy` | Low body, sub drop, crack and spark sizzle. | `heavy_hit` |
| `hit_slam` | Ground-slam variant with rumble and debris. | `slam_hit` |
| `hit_energy` | FM zap with high sizzle and falling pitch. | `energy_hit` |
| `hit_void` | Hollow descending body, resonant suction band, sub. | `void_hit` |
| `block` | Wooden tock with a short metal ring. | `guard`, `guard_hit`, `block_light` |
| `parry` | Bright FM bell, spark and rising lift. | `parry_success` |
| `counter` | Heavier bell cluster, sub impact and space sweep. | `counter_attack`, `counter_hit` |
| `guard_up` | Soft wood snap for entering block. | |
| `guard_break` | Crack, metal clang, shards and sub. | `guardbreak` |
| `denied` | Muted negative buzz and tick. | `blocked` |
| `clash` | Inharmonic metal cluster and spark. | `spark` |

### Movement and body

| Id | Description | Aliases |
| --- | --- | --- |
| `dash` | Ground swoosh with air tail. | `dash_ground` |
| `dash_air` | Higher, tighter air dash. | `air_dash` |
| `jump` | Cloth/air puff and soft lift. | |
| `jump_double` | Airy puff with a small chime. | `double_jump` |
| `jump_heavy` | Launch riser, sub and shimmer. | |
| `land` | Dust thud. | `jump_land` |
| `body_fall` | Heavier ground hit with grit. | `fall` |
| `slam` | Full ground slam: sub, crack, rumble, debris. | `ground_slam` |

### Announcements and flow

| Id | Description | Aliases |
| --- | --- | --- |
| `fight_call` | Double taiko, bowl, shamisen stab, horn. | `fight`, `round_start` |
| `ko_call` | Large gong, taiko, sub drop and swell. | `ko` |
| `pause` | Muted temple bowl and breath. | `pause_menu`, `pause_in`, `pause_out` |
| `menu_hover` | Tiny koto tick. | `hover`, `ui_hover` |
| `menu_select` | Two-note koto rise + bowl. | `select`, `confirm`, `menu_confirm`, `menu_ok`, `ui_select` |
| `menu_back` | Two-note descending koto + air. | `back`, `cancel`, `menu_cancel`, `ui_back` |

### Abilities, transformations and cinematics

| Id | Description | Aliases |
| --- | --- | --- |
| `transform` | Riser, rising sub, choir bloom and bell. | `transform_start` |
| `charge_start` | Tremolo'd rising charge bed. | `charge`, `charge_loop`, `ultimate_charge` |
| `charge_tick` | Short rising charge pulse. | |
| `beam_fire` | Layered laser: noise blast, FM saw, sub, sizzle. | `beam`, `energy_beam`, `solar_beam`, `solar_lance` |
| `void_release` | Downward FM suck and resonant draw. | `void_orb` |
| `void_zone` | Slow void rumble and inharmonic swell. | `zone`, `void_zone_open` |
| `void_burst` | Implosion swell, sub boom, metal and tail. | `burst`, `void_release_burst` |
| `teleport` | Rift riser, blip and sub. | `tp` |
| `rush_start` | Taiko roll and riser. | `rush` |
| `barrier` | Glassy FM dome and hum. | `shield`, `repulsion` |
| `ultimate_start` | Long riser, drone, choir, taiko and gong. | `ultimate` |
| `ultimate_finish` | Huge gong, sub, choir and blast tail. | `ultimate_end` |
| `cinematic_hit` | Heavy cinematic impact with metal ring. | `cinematic` |
| `combo_accent` | Quiet milestone tick/chime used by attach. | |

`fallback` is the last-resort generic cue and is also selectable directly.

## Performance and lifecycle notes

- At most **30 simultaneous SFX voices** (one voice per `playSfx` call, no matter
  how many oscillator layers it contains). Excess cues are dropped rather than
  stealing a critical KO/ultimate cue mid-tail. Music has its own budget.
- Shared resources: one 2 s noise buffer, one koto wave table, one shamisen wave
  table, one generated convolution impulse and one convolver.
- Nodes are one-shot. A silent `ConstantSourceNode` timer on the audio clock
  disconnects each voice's node chain after its tail; per-voice gain, pan and
  send nodes are released by the same callback. There is no polling or
  wall-clock cleanup.
- Music scheduling uses `AudioContext.currentTime` with 180 ms lookahead. If the
  scheduler wakes up late by more than 80 ms, it re-anchors the grid rather than
  scheduling a burst of past notes.
- `suspend()` freezes the audio clock; the scheduler idles while the context is
  not running. `resume()` continues cleanly.
- `dispose()` is terminal: detach the bus, stop music and close the context (or
  let the app unload).

## Constraints and troubleshooting

- **No network**: nothing is fetched. **No binary assets**: there is nothing to
  commit under `assets/audio`. **No copyrighted music**: the cue is an original
  modal composition; the instruments are synthesized approximations.
- No sound on first load is expected until the game calls `init()` from a
  gesture. If the browser still reports a suspended context, call `resume()`
  from the next pointer/key event.
- Unknown ids log one console warning per id and play a quiet fallback. If you
  add a new gameplay cue, add it to `SFX_LIBRARY` or `ALIASES` in
  `SfxLibrary.ts`.
- Volume 0 is respected exactly on the buses. The reverb tail fades with the
  buses because the return feeds the master gain.
