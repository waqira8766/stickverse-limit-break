/**
 * Adaptive shrine score.
 *
 * An original 8-bar modal cue at 92 BPM. The harmony is a D hirajoshi / minor
 * colour (Dm add9 — Bbmaj7 — Gm add9 — A7sus4), voiced by a low drone, a
 * choir-like pad, plucked koto and a breathy low shakuhachi lead. Taiko and
 * bass pulses carry the propulsion. Nothing here quotes an existing melody.
 *
 * Timing: a 25 ms interval is only a wake-up call. Every note time is derived
 * from `AudioContext.currentTime` on the step grid, so lookahead scheduling
 * never drifts with the JS event loop.
 */

import { clamp01, VoiceBuilder, type WaveBank } from './dsp';
import {
  airSwell,
  bassPulse,
  bowl,
  choirNote,
  droneNote,
  hornNote,
  padNote,
  pluck,
  shakuhachi,
  shaker,
  taiko,
  type TaikoKind,
} from './instruments';

export type MusicMode = 'menu' | 'battle' | 'cinematic';

const BPM = 92;
const BEAT_SECONDS = 60 / BPM;
const STEP_SECONDS = BEAT_SECONDS / 4;
const STEPS_PER_BAR = 16;
const BARS = 8;
const STEPS_PER_LOOP = STEPS_PER_BAR * BARS;
const LOOKAHEAD_SECONDS = 0.18;
const TIMER_MS = 25;

const CHORDS: readonly (readonly number[])[] = [
  [50, 53, 57, 64], // Dm add9: D3 F3 A3 E4
  [46, 50, 53, 57], // Bbmaj7: Bb2 D3 F3 A3
  [43, 46, 50, 57], // Gm add9: G2 Bb2 D3 A3
  [45, 50, 52, 55], // A7sus4: A2 D3 E3 G3
  [50, 53, 57, 64],
  [41, 45, 48, 52], // Fmaj7: F2 A2 C3 E3
  [43, 46, 50, 53], // Gm7: G2 Bb2 D3 F3
  [45, 50, 52, 57], // Asus4: A2 D3 E3 A3
];

const BASS_ROOTS: readonly number[] = [38, 34, 31, 33, 38, 29, 31, 33];

type KotoNote = readonly [step: number, midi: number, velocity: number];
const KOTO: readonly (readonly KotoNote[])[] = [
  [[0, 62, 0.55], [3, 65, 0.4], [6, 69, 0.45], [10, 65, 0.34]],
  [[0, 58, 0.45], [3, 57, 0.34], [7, 62, 0.4], [12, 65, 0.36]],
  [[0, 62, 0.45], [4, 65, 0.38], [8, 69, 0.42], [11, 70, 0.34]],
  [[2, 69, 0.44], [5, 65, 0.35], [9, 64, 0.34], [13, 62, 0.48]],
  [[0, 62, 0.5], [3, 64, 0.34], [6, 65, 0.4], [10, 69, 0.38]],
  [[0, 70, 0.42], [4, 69, 0.35], [8, 65, 0.38], [12, 64, 0.34]],
  [[0, 74, 0.36], [4, 70, 0.34], [8, 69, 0.4], [12, 65, 0.34]],
  [[0, 64, 0.36], [4, 65, 0.34], [8, 69, 0.38], [12, 62, 0.48]],
];

type FluteNote = readonly [step: number, midi: number, steps: number, velocity: number];
const FLUTE: readonly (readonly FluteNote[])[] = [
  [[0, 50, 9, 0.75], [11, 57, 4, 0.5]],
  [[0, 58, 7, 0.62], [9, 57, 6, 0.48]],
  [[2, 50, 7, 0.7], [10, 53, 5, 0.52]],
  [[0, 52, 5, 0.58], [7, 50, 8, 0.72]],
  [],
  [[4, 57, 7, 0.55]],
  [[0, 53, 9, 0.62]],
  [[8, 50, 7, 0.68]],
];

const LAYER_NAMES = ['drone', 'pad', 'bass', 'perc', 'koto', 'lead', 'choir', 'bell', 'air', 'horn'] as const;
type LayerName = (typeof LAYER_NAMES)[number];

// Subtle seating of the ensemble across the stereo field. The convolver adds
// the rest of the width; keeping the rhythm section near centre preserves punch.
const LAYER_PAN: Record<LayerName, number> = {
  drone: 0,
  pad: 0,
  bass: 0,
  perc: 0.05,
  koto: -0.22,
  lead: 0.14,
  choir: 0,
  bell: -0.16,
  air: 0.28,
  horn: 0,
};

interface TaikoHit {
  readonly kind: TaikoKind;
  readonly velocity: number;
}

export class MusicDirector {
  private readonly ctx: AudioContext;
  private readonly noiseBuffer: AudioBuffer;
  private readonly waves: WaveBank;
  private readonly layers: Record<LayerName, GainNode>;
  private readonly layerPanners: StereoPannerNode[] = [];
  private readonly fadeGain: GainNode;
  private readonly duckGain: GainNode;
  private readonly sendGain: GainNode;
  private readonly targets: Record<LayerName, number> = {
    drone: 0.95,
    pad: 0.9,
    bass: 0.7,
    perc: 0.8,
    koto: 0.8,
    lead: 0,
    choir: 0,
    bell: 1,
    air: 0.85,
    horn: 0,
  };
  private readonly lastTargets: Record<LayerName, number> = {
    drone: -1,
    pad: -1,
    bass: -1,
    perc: -1,
    koto: -1,
    lead: -1,
    choir: -1,
    bell: -1,
    air: -1,
    horn: -1,
  };

  private timer: ReturnType<typeof setInterval> | null = null;
  private mode: MusicMode = 'battle';
  private playing = false;
  private scheduling = false;
  private disposed = false;

  private anchor = 0;
  private step = 0;
  private nextTime = 0;
  private stopAt = 0;
  private swapAt = 0;
  private pendingMode: MusicMode | null = null;

  private intensityTarget: number;
  private intensity: number;
  private lastIntensityAt = 0;

  constructor(
    ctx: AudioContext,
    destination: AudioNode,
    reverbInput: AudioNode,
    noiseBuffer: AudioBuffer,
    waves: WaveBank,
    initialIntensity = 0.4,
  ) {
    this.ctx = ctx;
    this.noiseBuffer = noiseBuffer;
    this.waves = waves;
    this.intensityTarget = clamp01(initialIntensity);
    this.intensity = this.intensityTarget;

    this.fadeGain = ctx.createGain();
    this.fadeGain.gain.value = 0;
    this.duckGain = ctx.createGain();
    this.duckGain.gain.value = 1;
    this.fadeGain.connect(this.duckGain);
    this.duckGain.connect(destination);

    this.sendGain = ctx.createGain();
    this.sendGain.gain.value = 0.36;
    this.duckGain.connect(this.sendGain);
    this.sendGain.connect(reverbInput);

    const layers = {} as Record<LayerName, GainNode>;
    for (const name of LAYER_NAMES) {
      const gain = ctx.createGain();
      gain.gain.value = 0;
      const panner = ctx.createStereoPanner();
      panner.pan.value = LAYER_PAN[name];
      gain.connect(panner);
      panner.connect(this.fadeGain);
      layers[name] = gain;
      this.layerPanners.push(panner);
    }
    this.layers = layers;
    this.applyLayerTargets(ctx.currentTime, true);
  }

  setIntensity(value: number): void {
    this.intensityTarget = clamp01(value);
  }

  start(mode: MusicMode): void {
    if (this.disposed || this.ctx.state === 'closed') return;
    this.ensureTimer();
    const now = this.ctx.currentTime;

    if (!this.playing) {
      this.begin(mode, now + 0.12);
      return;
    }

    // Cancel a fade-out. If the caller wants a different mode, go through the
    // normal swap path rather than resuming the outgoing cue.
    if (this.stopAt > 0) {
      this.stopAt = 0;
      if (this.mode === mode) {
        this.scheduling = true;
        this.pendingMode = null;
        this.reanchor(now);
        this.ramp(this.fadeGain.gain, 1, now, 0.35);
      } else {
        this.pendingMode = mode;
        this.scheduling = false;
        this.swapAt = now + 0.3;
        this.ramp(this.fadeGain.gain, 0, now, 0.26);
      }
      return;
    }

    if (this.mode === mode && !this.pendingMode) {
      this.ramp(this.fadeGain.gain, 1, now, 0.2);
      return;
    }

    // Crossfade by stopping the old grid, closing the fade, then starting the
    // new mode exactly at the bottom of the ramp.
    this.pendingMode = mode;
    this.scheduling = false;
    this.swapAt = now + 0.48;
    this.ramp(this.fadeGain.gain, 0, now, 0.44);
  }

  stop(fadeSeconds = 0.8): void {
    if (this.disposed || this.ctx.state === 'closed' || (!this.playing && !this.pendingMode)) return;
    this.ensureTimer();
    const now = this.ctx.currentTime;
    const fade = Math.max(0.01, fadeSeconds);
    this.pendingMode = null;
    this.swapAt = 0;
    this.scheduling = false;
    this.ramp(this.fadeGain.gain, 0, now, fade);
    this.stopAt = now + fade;
  }

  setPaused(paused: boolean): void {
    if (this.disposed || this.ctx.state === 'closed') return;
    const now = this.ctx.currentTime;
    this.ramp(this.duckGain.gain, paused ? 0.28 : 1, now, 0.3);
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.clearTimer();
    this.playing = false;
    this.scheduling = false;
    for (const name of LAYER_NAMES) {
      try {
        this.layers[name].disconnect();
      } catch {
        // Context may already be closed.
      }
    }
    for (const panner of this.layerPanners) {
      try {
        panner.disconnect();
      } catch {
        // Context may already be closed.
      }
    }
    try {
      this.fadeGain.disconnect();
      this.duckGain.disconnect();
      this.sendGain.disconnect();
    } catch {
      // Context may already be closed.
    }
  }

  private readonly tick = (): void => {
    if (this.disposed || !this.playing) return;
    if (this.ctx.state !== 'running') return;
    const now = this.ctx.currentTime;

    if (this.pendingMode && now >= this.swapAt) {
      const next = this.pendingMode;
      this.pendingMode = null;
      this.begin(next, now + 0.05);
    }

    if (this.stopAt > 0 && now >= this.stopAt) {
      this.finishStop();
      return;
    }

    if (this.scheduling) {
      if (this.nextTime < now - 0.08 || this.nextTime > now + 1.5) this.reanchor(now);
      const horizon = now + LOOKAHEAD_SECONDS;
      let guard = 0;
      while (this.nextTime < horizon && guard++ < 64) {
        this.scheduleStep(this.step, this.nextTime);
        this.step++;
        this.nextTime = this.anchor + this.step * STEP_SECONDS;
      }
    }

    this.updateIntensity(now);
  };

  private begin(mode: MusicMode, at: number): void {
    this.mode = mode;
    this.anchor = at;
    this.step = 0;
    this.nextTime = at;
    this.scheduling = true;
    this.playing = true;
    this.stopAt = 0;
    this.pendingMode = null;
    this.lastIntensityAt = this.ctx.currentTime;
    this.ramp(this.fadeGain.gain, 1, this.ctx.currentTime, 0.9);
  }

  private finishStop(): void {
    const now = this.ctx.currentTime;
    this.playing = false;
    this.scheduling = false;
    this.pendingMode = null;
    this.swapAt = 0;
    this.stopAt = 0;
    const gain = this.fadeGain.gain;
    gain.cancelScheduledValues(now);
    gain.setValueAtTime(0, now);
    this.clearTimer();
  }

  private reanchor(now: number): void {
    this.anchor = now + 0.08;
    this.step = 0;
    this.nextTime = this.anchor;
  }

  private scheduleStep(absStep: number, time: number): void {
    const stepInLoop = ((absStep % STEPS_PER_LOOP) + STEPS_PER_LOOP) % STEPS_PER_LOOP;
    const bar = Math.floor(stepInLoop / STEPS_PER_BAR);
    const step = stepInLoop % STEPS_PER_BAR;
    const loopIndex = Math.floor(absStep / STEPS_PER_LOOP);
    const intensity = this.effectiveIntensity();
    if (step === 0) this.scheduleBar(bar, time, intensity, loopIndex);
    this.schedulePulse(bar, step, time, intensity);
  }

  private scheduleBar(bar: number, time: number, intensity: number, loopIndex: number): void {
    const chord = CHORDS[bar];
    const barSeconds = STEPS_PER_BAR * STEP_SECONDS;
    const builder = new VoiceBuilder(this.ctx, this.layers.pad, this.waves, this.noiseBuffer, time);

    // Pad: root/fifth/colour tones, with the ninth sitting high and quiet.
    const padLevel = 0.036 + 0.012 * intensity;
    for (let i = 0; i < chord.length; i++) {
      padNote(builder, chord[i], time, barSeconds * 0.92, 0.85, i === 0 ? padLevel * 1.2 : padLevel);
    }
    // Choir bloom on the two anchor bars once the fight escalates.
    if (intensity > 0.52 && (bar === 0 || bar === 4)) {
      choirNote(builder, chord[2], time + 0.06, barSeconds * 1.1, 1.2, 0.026 + 0.018 * intensity);
      choirNote(builder, chord[3], time + 0.12, barSeconds * 0.9, 1.1, 0.02 + 0.012 * intensity);
    }
    builder.finish();

    if (bar % 4 === 0) {
      const drone = new VoiceBuilder(this.ctx, this.layers.drone, this.waves, this.noiseBuffer, time);
      droneNote(drone, 38, time, barSeconds * 4 * 0.88, 2.2, 0.056);
      droneNote(drone, 45, time, barSeconds * 4 * 0.88, 2.2, 0.038);
      drone.finish();
    }

    if (bar === 0 || (bar === 4 && (this.mode !== 'battle' || intensity > 0.3))) {
      const bell = new VoiceBuilder(this.ctx, this.layers.bell, this.waves, this.noiseBuffer, time);
      if (bar === 0) {
        bowl(bell, 62, time, 0.24 + (loopIndex % 2 === 0 ? 0.05 : 0));
        bowl(bell, 69, time + 0.03, 0.13);
      } else {
        bowl(bell, 69, time, 0.11);
      }
      bell.finish();
    }

    if (bar === 0 || bar === 4) {
      const air = new VoiceBuilder(this.ctx, this.layers.air, this.waves, this.noiseBuffer, time);
      airSwell(air, time, barSeconds * 4, 0.014);
      air.finish();
    }

    // Koto: the melodic hook. Sparse at low intensity, full at high.
    const koto = new VoiceBuilder(this.ctx, this.layers.koto, this.waves, this.noiseBuffer, time);
    let kotoIndex = 0;
    for (const [step, midi, velocity] of KOTO[bar]) {
      const audible = this.kotoAudible(kotoIndex, step, intensity);
      kotoIndex++;
      if (!audible) continue;
      pluck(koto, midi, time + step * STEP_SECONDS, 1.15, 0.072 * velocity, 'koto');
    }
    if (bar === 7 && intensity > 0.52) {
      const strum = [50, 57, 62] as const;
      for (let i = 0; i < strum.length; i++) {
        pluck(koto, strum[i], time + 12 * STEP_SECONDS + i * 0.017, 0.7, 0.032, 'shamisen');
      }
    }
    koto.finish();

    // Shakuhachi-like lead. The low register keeps it under the pad rather
    // than turning into a whistle solo.
    if (this.leadAudible(intensity)) {
      const lead = new VoiceBuilder(this.ctx, this.layers.lead, this.waves, this.noiseBuffer, time);
      for (const [step, midi, durationSteps, velocity] of FLUTE[bar]) {
        if (!this.fluteAudible(bar, intensity)) continue;
        const peak = (this.mode === 'menu' ? 0.05 : 0.085) * velocity;
        shakuhachi(lead, midi, time + step * STEP_SECONDS, durationSteps * STEP_SECONDS, peak, 1);
      }
      lead.finish();
    }

    if (this.mode === 'cinematic' && bar === 0) {
      const horn = new VoiceBuilder(this.ctx, this.layers.horn, this.waves, this.noiseBuffer, time);
      hornNote(horn, 38, time, barSeconds * 2.6, 2.2, 0.05);
      horn.finish();
    }
  }

  private schedulePulse(bar: number, step: number, time: number, intensity: number): void {
    const bass = new VoiceBuilder(this.ctx, this.layers.bass, this.waves, this.noiseBuffer, time);
    const root = BASS_ROOTS[bar];
    let bassPlayed = false;
    if (this.mode === 'menu') {
      if (step === 0) {
        bassPulse(bass, root, time, 0.4 + 0.2 * intensity);
        bassPlayed = true;
      }
    } else if (this.mode === 'cinematic') {
      if (step === 0 || step === 8) {
        bassPulse(bass, root, time, 0.48 + 0.2 * intensity);
        bassPlayed = true;
      }
    } else if (step === 0) {
      bassPulse(bass, root, time, 0.55 + 0.3 * intensity);
      bassPlayed = true;
    } else if (intensity > 0.35 && step === 10) {
      bassPulse(bass, root, time, 0.45 + 0.2 * intensity);
      bassPlayed = true;
    } else if (intensity > 0.7 && step === 6) {
      bassPulse(bass, root, time, 0.4 + 0.2 * intensity);
      bassPlayed = true;
    }
    if (intensity > 0.55 && (bar === 3 || bar === 7) && step === 14) {
      bassPulse(bass, root + 7, time, 0.5);
      bassPlayed = true;
    }
    if (bassPlayed) bass.finish();

    let taikoHit: TaikoHit | null = null;
    if (this.mode === 'menu') {
      if (step === 0) taikoHit = { kind: 'don', velocity: 0.14 + 0.12 * intensity };
      else if (step === 10 && intensity > 0.16) taikoHit = { kind: 'ka', velocity: 0.08 };
    } else if (this.mode === 'cinematic') {
      if (step === 0) taikoHit = { kind: 'don', velocity: 0.28 + 0.24 * intensity };
      else if (bar % 4 === 0 && step === 8) taikoHit = { kind: 'tsu', velocity: 0.16 };
      else if (intensity > 0.6 && bar % 2 === 1 && step === 12) taikoHit = { kind: 'ka', velocity: 0.1 };
    } else {
      taikoHit = this.battleTaiko(step, bar, intensity);
    }
    if (taikoHit) {
      const voice = new VoiceBuilder(this.ctx, this.layers.perc, this.waves, this.noiseBuffer, time);
      taiko(voice, taikoHit.kind, time, taikoHit.velocity);
      voice.finish();
    }

    if (this.mode === 'battle' && intensity > 0.66 && (step === 2 || step === 6 || step === 10 || step === 14)) {
      const shakerVoice = new VoiceBuilder(this.ctx, this.layers.perc, this.waves, this.noiseBuffer, time);
      shaker(shakerVoice, time, 0.34 + 0.2 * intensity);
      shakerVoice.finish();
    }
  }

  private battleTaiko(step: number, bar: number, intensity: number): TaikoHit | null {
    // Turnaround fill on the last bar of each four-bar phrase.
    if (bar % 4 === 3 && step >= 13 && intensity > 0.6) {
      return step === 15
        ? { kind: 'don', velocity: 0.22 + 0.1 * intensity }
        : { kind: 'ka', velocity: 0.13 + (step - 13) * 0.02 };
    }
    if (step === 0) return { kind: 'don', velocity: 0.42 + 0.3 * intensity };
    if (intensity > 0.22 && step === 8) return { kind: 'don', velocity: 0.24 + 0.16 * intensity };
    if (intensity > 0.28 && step === 3) return { kind: 'ka', velocity: 0.18 + 0.1 * intensity };
    if (intensity > 0.46 && step === 6) return { kind: 'don', velocity: 0.2 + 0.1 * intensity };
    if (intensity > 0.42 && step === 11) return { kind: 'ka', velocity: 0.15 };
    if (intensity > 0.54 && step === 14) return { kind: 'ka', velocity: 0.17 };
    if (intensity > 0.68 && step === 4) return { kind: 'shime', velocity: 0.14 };
    if (intensity > 0.68 && step === 12) return { kind: 'shime', velocity: 0.15 };
    if (intensity > 0.8 && step === 7) return { kind: 'tsu', velocity: 0.14 };
    return null;
  }

  private updateIntensity(now: number): void {
    const dt = Math.min(0.1, Math.max(0, now - this.lastIntensityAt));
    this.lastIntensityAt = now;
    const target = this.effectiveIntensity();
    const k = 1 - Math.exp(-dt / 0.32);
    this.intensity += (target - this.intensity) * k;
    this.applyLayerTargets(now, false);
  }

  private effectiveIntensity(): number {
    const cap = this.mode === 'menu' ? 0.36 : this.mode === 'cinematic' ? 0.9 : 1;
    return Math.min(this.intensityTarget, cap);
  }

  private applyLayerTargets(now: number, immediate: boolean): void {
    const i = clamp01(this.intensity);
    const leadCurve = smoothstep((i - 0.3) / 0.38);
    const choirCurve = smoothstep((i - 0.5) / 0.3);
    const hornCurve = smoothstep((i - 0.45) / 0.35);
    this.targets.drone = 0.95;
    this.targets.pad = 0.9;
    this.targets.bass = 0.6 + 0.4 * i;
    this.targets.perc = 0.55 + 0.45 * i;
    this.targets.koto = 0.62 + 0.38 * i;
    this.targets.bell = 1;
    this.targets.air = 0.85;
    this.targets.lead = this.mode === 'menu' ? 0.22 + 0.78 * leadCurve : leadCurve;
    this.targets.choir = this.mode === 'menu' ? 0.25 + 0.75 * choirCurve : choirCurve;
    this.targets.horn = this.mode === 'cinematic' ? hornCurve : 0;

    for (const name of LAYER_NAMES) {
      const target = this.targets[name];
      if (immediate) {
        this.layers[name].gain.value = target;
        this.lastTargets[name] = target;
        continue;
      }
      if (Math.abs(target - this.lastTargets[name]) < 0.004) continue;
      this.layers[name].gain.setTargetAtTime(target, now, 0.35);
      this.lastTargets[name] = target;
    }
  }

  private kotoAudible(index: number, step: number, intensity: number): boolean {
    if (this.mode === 'cinematic') return index === 0 || step === 0;
    if (intensity >= 0.42) return true;
    if (intensity >= 0.18) return index < 2;
    return index === 0;
  }

  private leadAudible(intensity: number): boolean {
    if (this.mode === 'menu') return intensity >= 0.2;
    if (this.mode === 'cinematic') return intensity >= 0.18;
    return intensity >= 0.34;
  }

  private fluteAudible(bar: number, intensity: number): boolean {
    if (this.mode === 'menu') return bar === 0;
    if (this.mode === 'cinematic') return bar === 0 || bar === 2 || bar === 3;
    if (intensity >= 0.6) return true;
    return bar === 0 || bar === 2;
  }

  private ramp(param: AudioParam, target: number, now: number, seconds: number): void {
    const value = Math.max(0, param.value);
    param.cancelScheduledValues(now);
    param.setValueAtTime(value, now);
    param.linearRampToValueAtTime(Math.max(0, target), now + Math.max(0.01, seconds));
  }

  private ensureTimer(): void {
    if (this.timer !== null) return;
    // Wake-up only. Every note time is derived from ctx.currentTime above, so a
    // late interval callback can never shift the groove.
    this.timer = setInterval(this.tick, TIMER_MS);
  }

  private clearTimer(): void {
    if (this.timer === null) return;
    clearInterval(this.timer);
    this.timer = null;
  }
}

function smoothstep(t: number): number {
  const x = clamp01(t);
  return x * x * (3 - 2 * x);
}
