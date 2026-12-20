/**
 * Low-level WebAudio primitives shared by the SFX bank and the adaptive score.
 *
 * Everything here is synthesized at runtime. There are no sample files, no
 * network requests and no `setTimeout`-driven note timing: callers schedule
 * against `AudioContext.currentTime` and the browser's sample clock.
 */

export const clamp01 = (v: number): number => (!Number.isFinite(v) ? 0 : v < 0 ? 0 : v > 1 ? 1 : v);

export const clamp = (v: number, min: number, max: number): number =>
  !Number.isFinite(v) ? min : v < min ? min : v > max ? max : v;

export const midiToHz = (note: number): number => 440 * Math.pow(2, (note - 69) / 12);

/** Timbre wave tables are shared so we do not rebuild spectra per note. */
export interface WaveBank {
  readonly koto: PeriodicWave;
  readonly shamisen: PeriodicWave;
}

export interface ReverbOptions {
  readonly seconds?: number;
  readonly decay?: number;
  readonly predelay?: number;
  /** 0..1 high-frequency damping of the tail. */
  readonly damping?: number;
}

/**
 * Two-second pink-tinted stereo noise. A single buffer feeds every noise-based
 * burst; random read offsets keep repeated hits from phase-locking.
 */
export function createNoiseBuffer(ctx: AudioContext, seconds = 2): AudioBuffer {
  const length = Math.max(1, Math.floor(ctx.sampleRate * seconds));
  const buffer = ctx.createBuffer(2, length, ctx.sampleRate);
  for (let channel = 0; channel < 2; channel++) {
    const data = buffer.getChannelData(channel);
    let smoothed = 0;
    for (let i = 0; i < length; i++) {
      const white = Math.random() * 2 - 1;
      smoothed = smoothed * 0.74 + white * 0.26;
      data[i] = smoothed * 1.3 + white * 0.22;
    }
  }
  return buffer;
}

/**
 * Convolution impulse for the Celestial Torii shrine: a wide stone-and-cedar
 * hall with a long, slightly dark diffuse tail and a handful of early slap
 * reflections off the torii pillars.
 */
export function createReverbImpulse(ctx: AudioContext, options: ReverbOptions = {}): AudioBuffer {
  const seconds = Math.max(0.5, options.seconds ?? 3.1);
  const decay = Math.max(0.4, options.decay ?? 2.5);
  const predelay = Math.max(0, options.predelay ?? 0.019);
  const damping = clamp01(options.damping ?? 0.42);
  const rate = ctx.sampleRate;
  const length = Math.max(1, Math.floor(seconds * rate));
  const buffer = ctx.createBuffer(2, length, rate);
  const preSamples = Math.floor(predelay * rate);
  const fadeSamples = Math.max(1, Math.floor(rate * 0.006));
  const taps = [0.013, 0.026, 0.041, 0.057, 0.079];

  for (let channel = 0; channel < 2; channel++) {
    const data = buffer.getChannelData(channel);
    let smoothed = 0;
    for (let i = 0; i < length; i++) {
      if (i < preSamples) {
        data[i] = 0;
        continue;
      }
      const n = i - preSamples;
      const t = n / Math.max(1, length - preSamples);
      const envelope = Math.pow(1 - t, decay) * Math.min(1, n / fadeSamples);
      const white = Math.random() * 2 - 1;
      // One-pole low-pass darkens the later tail, like air absorption.
      smoothed += (white - smoothed) * (0.55 - damping * 0.3);
      data[i] = smoothed * envelope;
    }

    // Early reflections arrive from different pillars in each ear.
    for (let k = 0; k < taps.length; k++) {
      const index = preSamples + Math.floor(taps[k] * rate) + (channel === 0 ? 0 : Math.floor(rate * 0.0009));
      if (index < length) {
        data[index] += (Math.random() * 2 - 1) * (0.55 / (k + 1));
      }
    }

    let peak = 0;
    for (let i = 0; i < length; i++) peak = Math.max(peak, Math.abs(data[i]));
    if (peak > 0) {
      const scale = 0.72 / peak;
      for (let i = 0; i < length; i++) data[i] *= scale;
    }
  }
  return buffer;
}

/** Bright plucked-string spectra for koto and shamisen. */
export function createWaveBank(ctx: AudioContext): WaveBank {
  const make = (harmonics: number, tilt: number, evenBias: number): PeriodicWave => {
    const real = new Float32Array(harmonics + 1);
    const imag = new Float32Array(harmonics + 1);
    for (let n = 1; n <= harmonics; n++) {
      const parity = n % 2 === 0 ? evenBias : 1;
      imag[n] = (parity / Math.pow(n, tilt)) * (n === 1 ? 1 : 0.85);
    }
    return ctx.createPeriodicWave(real, imag, { disableNormalization: false });
  };
  return {
    koto: make(18, 1.24, 0.55),
    shamisen: make(24, 0.92, 0.72),
  };
}

/**
 * Per-voice node factory. Every node created through the builder is tracked and
 * disconnected by a silent `ConstantSourceNode` timer that fires on the audio
 * clock after the tail has decayed. That keeps the graph clean without relying
 * on wall-clock timers.
 */
export class VoiceBuilder {
  readonly ctx: AudioContext;
  readonly out: AudioNode;
  readonly waves: WaveBank;
  readonly start: number;
  readonly pitch: number;
  private readonly noiseBuffer: AudioBuffer;
  private readonly nodes: AudioNode[] = [];
  private endTime: number;
  private finished = false;

  constructor(
    ctx: AudioContext,
    out: AudioNode,
    waves: WaveBank,
    noiseBuffer: AudioBuffer,
    start: number,
    pitch = 1,
  ) {
    this.ctx = ctx;
    this.out = out;
    this.waves = waves;
    this.noiseBuffer = noiseBuffer;
    this.start = start;
    this.pitch = Math.max(0.25, pitch);
    this.endTime = start + 0.05;
  }

  get time(): number {
    return this.start;
  }

  /** Scale a frequency by the voice pitch multiplier. */
  hz(freq: number): number {
    return Math.max(1, freq * this.pitch);
  }

  midi(note: number): number {
    return this.hz(midiToHz(note));
  }

  gain(value = 1): GainNode {
    const node = this.ctx.createGain();
    node.gain.value = value;
    this.nodes.push(node);
    return node;
  }

  filter(type: BiquadFilterType, frequency: number, q = 0.7, gainDb = 0): BiquadFilterNode {
    const node = this.ctx.createBiquadFilter();
    node.type = type;
    node.frequency.value = Math.max(10, frequency);
    node.Q.value = Math.max(0.0001, q);
    node.gain.value = gainDb;
    this.nodes.push(node);
    return node;
  }

  /** Start an oscillator and schedule its stop on the audio clock. */
  osc(type: OscillatorType, frequency: number, duration: number, start = this.start, detuneCents = 0): OscillatorNode {
    const node = this.ctx.createOscillator();
    node.type = type;
    node.frequency.setValueAtTime(Math.max(1, frequency), start);
    node.detune.setValueAtTime(detuneCents, start);
    const life = Math.max(0.02, duration);
    node.start(start);
    node.stop(start + life);
    this.nodes.push(node);
    this.markEnd(start + life + 0.03);
    return node;
  }

  /** Start a noise burst from a random offset in the shared buffer. */
  noise(duration: number, start = this.start, playbackRate = 1): AudioBufferSourceNode {
    const node = this.ctx.createBufferSource();
    node.buffer = this.noiseBuffer;
    node.loop = true;
    node.playbackRate.value = clamp(playbackRate, 0.25, 4);
    const offset = Math.random() * Math.max(0.001, this.noiseBuffer.duration - 0.1);
    node.start(start, offset);
    const life = Math.max(0.01, duration);
    node.stop(start + life + 0.02);
    this.nodes.push(node);
    this.markEnd(start + life + 0.04);
    return node;
  }

  /**
   * Percussive or sustained envelope. `hold` is the plateau length; `decay` is
   * the release after the plateau. The returned gain is already wired to `out`.
   */
  env(peak: number, attack: number, decay: number, start = this.start, hold = 0): GainNode {
    const gain = this.gain(0);
    gain.connect(this.out);
    const t = start;
    const a = Math.max(0.001, attack);
    const d = Math.max(0.01, decay);
    const level = Math.max(0.0002, peak);
    gain.gain.setValueAtTime(0.0001, t);
    gain.gain.exponentialRampToValueAtTime(level, t + a);
    if (hold > 0) gain.gain.setValueAtTime(level, t + a + hold);
    gain.gain.exponentialRampToValueAtTime(0.0001, t + a + hold + d);
    gain.gain.linearRampToValueAtTime(0, t + a + hold + d + 0.01);
    this.markEnd(t + a + hold + d + 0.04);
    return gain;
  }

  /** Schedule an exponential or linear parameter sweep. */
  sweep(param: AudioParam, from: number, to: number, start: number, seconds: number, curve: 'exp' | 'linear' = 'exp'): void {
    const a = Math.max(0.0001, from);
    const b = Math.max(0.0001, to);
    const span = Math.max(0.005, seconds);
    param.cancelScheduledValues(start);
    param.setValueAtTime(a, start);
    if (curve === 'exp') param.exponentialRampToValueAtTime(b, start + span);
    else param.linearRampToValueAtTime(b, start + span);
  }

  /** Connect a chain of nodes left to right. */
  chain(...nodes: AudioNode[]): void {
    for (let i = 0; i < nodes.length - 1; i++) nodes[i].connect(nodes[i + 1]);
  }

  /**
   * Install the deferred cleanup timer. Safe to call once per voice. The
   * optional callback runs on the audio clock after the tail has decayed, which
   * lets the engine release the per-voice pan/gain chain too.
   */
  finish(onEnd?: () => void): void {
    if (this.finished) return;
    this.finished = true;
    const end = Math.max(this.endTime, this.ctx.currentTime + 0.05, this.start + 0.05);
    const timer = this.ctx.createConstantSource();
    timer.offset.value = 0;
    timer.connect(this.out);
    timer.start(this.start);
    timer.stop(end + 0.02);
    timer.onended = () => {
      timer.disconnect();
      for (const node of this.nodes) {
        try {
          node.disconnect();
        } catch {
          // Already detached by the browser on context close.
        }
      }
      this.nodes.length = 0;
      if (onEnd) {
        try {
          onEnd();
        } catch {
          // Cleanup must never throw back into the game loop.
        }
      }
    };
  }

  private markEnd(time: number): void {
    if (time > this.endTime) this.endTime = time;
  }
}
