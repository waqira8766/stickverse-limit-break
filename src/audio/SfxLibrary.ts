/**
 * Procedural SFX catalogue.
 *
 * Every id below is synthesized from oscillators, filtered noise and envelopes.
 * Layering follows a simple rule: transient -> body -> air -> space. Transients
 * give the hit its "click", the body gives weight, the air layer gives motion,
 * and the per-voice reverb send places it inside the shrine.
 */

import { clamp, VoiceBuilder } from './dsp';
import {
  bowl,
  choirNote,
  hornNote,
  pluck,
  taiko,
  type TaikoKind,
} from './instruments';

export interface SfxDefinition {
  /** Used to collapse an EventBus cue and a manual cue fired in the same frame. */
  readonly family: string;
  /** Duplicate suppression window in milliseconds within the family. */
  readonly dedupeMs: number;
  /** Nominal source tail in seconds (reverb tail excluded). */
  readonly duration: number;
  /** 0..1 send into the shrine convolver. */
  readonly reverb: number;
  readonly render: (b: VoiceBuilder) => void;
}

/** Inharmonic metal cluster used by bells, parries and clangs. */
function metal(
  b: VoiceBuilder,
  base: number,
  time: number,
  ratios: readonly number[],
  decays: readonly number[],
  peak: number,
  scales?: readonly number[],
): void {
  for (let i = 0; i < ratios.length; i++) {
    const decay = decays[Math.min(i, decays.length - 1)];
    const osc = b.osc('sine', b.hz(base * ratios[i]), decay, time, (i % 2 === 0 ? 1 : -1) * (1 + i * 0.7));
    const gain = b.env(peak * (scales?.[i] ?? 1 / Math.sqrt(i + 1)), 0.002, decay, time);
    b.chain(osc, gain);
  }
}

const SWING_LIGHT: SfxDefinition = {
  family: 'swing',
  dedupeMs: 0,
  duration: 0.32,
  reverb: 0.12,
  render(b) {
    const t = b.time;
    const air = b.noise(0.27, t, 1.05);
    const band = b.filter('bandpass', b.hz(420), 1.35);
    b.sweep(band.frequency, b.hz(380), b.hz(2450), t, 0.075);
    band.frequency.exponentialRampToValueAtTime(b.hz(640), t + 0.25);
    const gain = b.env(0.44, 0.018, 0.21, t, 0.03);
    b.chain(air, band, gain);

    const top = b.noise(0.16, t + 0.015, 1.4);
    const high = b.filter('highpass', b.hz(2900), 0.7);
    const topGain = b.env(0.065, 0.012, 0.12, t + 0.015);
    b.chain(top, high, topGain);
  },
};

const SWING_HEAVY: SfxDefinition = {
  family: 'swing',
  dedupeMs: 0,
  duration: 0.46,
  reverb: 0.18,
  render(b) {
    const t = b.time;
    const air = b.noise(0.4, t, 0.95);
    const band = b.filter('bandpass', b.hz(260), 1.1);
    b.sweep(band.frequency, b.hz(230), b.hz(1550), t, 0.11);
    band.frequency.exponentialRampToValueAtTime(b.hz(220), t + 0.38);
    const gain = b.env(0.48, 0.025, 0.33, t, 0.04);
    b.chain(air, band, gain);

    const body = b.osc('sine', b.hz(96), 0.24);
    b.sweep(body.frequency, b.hz(104), b.hz(46), t, 0.2);
    const bodyGain = b.env(0.3, 0.004, 0.2, t);
    b.chain(body, bodyGain);

    const high = b.noise(0.2, t + 0.02, 1.3);
    const highFilter = b.filter('highpass', b.hz(2600), 0.8);
    const highGain = b.env(0.06, 0.02, 0.16, t + 0.02);
    b.chain(high, highFilter, highGain);
  },
};

const HIT_LIGHT: SfxDefinition = {
  family: 'impact',
  dedupeMs: 14,
  duration: 0.24,
  reverb: 0.16,
  render(b) {
    const t = b.time;
    const crack = b.noise(0.028, t, 1.2);
    const crackFilter = b.filter('highpass', b.hz(2400), 0.7);
    const crackGain = b.env(0.36, 0.001, 0.022, t);
    b.chain(crack, crackFilter, crackGain);

    const body = b.osc('sine', b.hz(198), 0.18);
    b.sweep(body.frequency, b.hz(198), b.hz(64), t, 0.13);
    const bodyGain = b.env(0.4, 0.002, 0.16, t);
    b.chain(body, bodyGain);

    const click = b.osc('triangle', b.hz(1180), 0.035);
    b.sweep(click.frequency, b.hz(1180), b.hz(620), t, 0.03);
    const clickGain = b.env(0.07, 0.001, 0.03, t);
    b.chain(click, clickGain);
  },
};

const HIT_HEAVY: SfxDefinition = {
  family: 'impact',
  dedupeMs: 14,
  duration: 0.5,
  reverb: 0.24,
  render(b) {
    const t = b.time;
    const crack = b.noise(0.08, t, 1);
    const crackFilter = b.filter('lowpass', b.hz(1750), 0.8);
    const crackGain = b.env(0.32, 0.001, 0.075, t);
    b.chain(crack, crackFilter, crackGain);

    const body = b.osc('sine', b.hz(126), 0.34);
    b.sweep(body.frequency, b.hz(126), b.hz(43), t, 0.28);
    const bodyGain = b.env(0.52, 0.002, 0.31, t);
    b.chain(body, bodyGain);

    const sub = b.osc('sine', b.hz(63), 0.4);
    b.sweep(sub.frequency, b.hz(64), b.hz(36), t, 0.34);
    const subGain = b.env(0.34, 0.003, 0.37, t);
    b.chain(sub, subGain);

    const spark = b.noise(0.06, t, 1.4);
    const sparkFilter = b.filter('bandpass', b.hz(3200), 1.6);
    const sparkGain = b.env(0.06, 0.001, 0.055, t);
    b.chain(spark, sparkFilter, sparkGain);
  },
};

const HIT_SLAM: SfxDefinition = {
  family: 'impact',
  dedupeMs: 20,
  duration: 0.95,
  reverb: 0.3,
  render(b) {
    const t = b.time;
    const sub = b.osc('sine', b.hz(67), 0.6);
    b.sweep(sub.frequency, b.hz(70), b.hz(27), t, 0.52);
    const subGain = b.env(0.5, 0.002, 0.55, t);
    b.chain(sub, subGain);

    const crack = b.noise(0.1, t, 0.9);
    const crackFilter = b.filter('lowpass', b.hz(2100), 0.7);
    const crackGain = b.env(0.3, 0.001, 0.09, t);
    b.chain(crack, crackFilter, crackGain);

    const rumble = b.noise(0.85, t, 0.45);
    const rumbleFilter = b.filter('lowpass', b.hz(150), 0.9);
    const rumbleGain = b.env(0.2, 0.01, 0.8, t);
    b.chain(rumble, rumbleFilter, rumbleGain);

    for (let i = 0; i < 3; i++) {
      const debris = b.noise(0.04, t + 0.07 + i * 0.06, 1.4);
      const debrisFilter = b.filter('bandpass', b.hz(2600 + i * 500), 1.8);
      const debrisGain = b.env(0.05 / (i + 1), 0.001, 0.04, t + 0.07 + i * 0.06);
      b.chain(debris, debrisFilter, debrisGain);
    }
  },
};

const HIT_ENERGY: SfxDefinition = {
  family: 'impact',
  dedupeMs: 14,
  duration: 0.4,
  reverb: 0.3,
  render(b) {
    const t = b.time;
    const carrier = b.osc('sine', b.hz(340), 0.3);
    const modulator = b.osc('sine', b.hz(710), 0.3);
    const modDepth = b.gain(b.hz(1000));
    modulator.connect(modDepth);
    modDepth.connect(carrier.frequency);
    b.sweep(carrier.frequency, b.hz(360), b.hz(110), t, 0.24);
    b.sweep(modDepth.gain, b.hz(1200), b.hz(80), t, 0.2);
    const carrierGain = b.env(0.24, 0.002, 0.26, t);
    b.chain(carrier, carrierGain);

    const sizzle = b.noise(0.2, t, 1.4);
    const sizzleFilter = b.filter('highpass', b.hz(2300), 0.8);
    const sizzleGain = b.env(0.13, 0.002, 0.18, t);
    b.chain(sizzle, sizzleFilter, sizzleGain);

    const zap = b.osc('sine', b.hz(1040), 0.14);
    b.sweep(zap.frequency, b.hz(1040), b.hz(280), t, 0.12);
    const zapGain = b.env(0.08, 0.001, 0.12, t);
    b.chain(zap, zapGain);
  },
};

const HIT_VOID: SfxDefinition = {
  family: 'impact',
  dedupeMs: 18,
  duration: 0.62,
  reverb: 0.5,
  render(b) {
    const t = b.time;
    const body = b.osc('sine', b.hz(235), 0.48);
    b.sweep(body.frequency, b.hz(235), b.hz(34), t, 0.38);
    const bodyGain = b.env(0.38, 0.004, 0.43, t);
    b.chain(body, bodyGain);

    const hollow = b.noise(0.44, t, 0.8);
    const band = b.filter('bandpass', b.hz(900), 5.5);
    b.sweep(band.frequency, b.hz(1500), b.hz(170), t, 0.4);
    const hollowGain = b.env(0.19, 0.035, 0.38, t);
    b.chain(hollow, band, hollowGain);

    const sub = b.osc('sine', b.hz(54), 0.55);
    b.sweep(sub.frequency, b.hz(58), b.hz(27), t, 0.45);
    const subGain = b.env(0.3, 0.01, 0.5, t);
    b.chain(sub, subGain);
  },
};

const BLOCK: SfxDefinition = {
  family: 'block',
  dedupeMs: 14,
  duration: 0.24,
  reverb: 0.18,
  render(b) {
    const t = b.time;
    const wood = b.noise(0.055, t, 1.25);
    const woodFilter = b.filter('bandpass', b.hz(2150), 3.2);
    const woodGain = b.env(0.34, 0.001, 0.05, t);
    b.chain(wood, woodFilter, woodGain);

    const body = b.osc('triangle', b.hz(430), 0.1);
    b.sweep(body.frequency, b.hz(440), b.hz(300), t, 0.08);
    const bodyGain = b.env(0.2, 0.001, 0.09, t);
    b.chain(body, bodyGain);

    const ring = b.osc('sine', b.hz(1380), 0.11, t, 3);
    const ringGain = b.env(0.05, 0.002, 0.1, t);
    b.chain(ring, ringGain);
  },
};

const PARRY: SfxDefinition = {
  family: 'parry',
  dedupeMs: 60,
  duration: 1.0,
  reverb: 0.62,
  render(b) {
    const t = b.time;
    const carrier = b.osc('sine', b.hz(1620), 0.9);
    const modulator = b.osc('sine', b.hz(2450), 0.9);
    const modDepth = b.gain(b.hz(620));
    modulator.connect(modDepth);
    modDepth.connect(carrier.frequency);
    const carrierGain = b.env(0.18, 0.002, 0.85, t);
    b.chain(carrier, carrierGain);

    metal(b, 2400, t + 0.001, [1, 1.51, 2.24], [0.7, 0.55, 0.4], 0.07, [1, 0.5, 0.28]);

    const spark = b.noise(0.13, t, 1.5);
    const sparkFilter = b.filter('highpass', b.hz(3400), 0.8);
    const sparkGain = b.env(0.09, 0.001, 0.12, t);
    b.chain(spark, sparkFilter, sparkGain);

    const lift = b.osc('sine', b.hz(105), 0.16);
    b.sweep(lift.frequency, b.hz(120), b.hz(190), t, 0.12);
    const liftGain = b.env(0.16, 0.002, 0.14, t);
    b.chain(lift, liftGain);
  },
};

const COUNTER: SfxDefinition = {
  family: 'parry',
  dedupeMs: 80,
  duration: 1.15,
  reverb: 0.6,
  render(b) {
    const t = b.time;
    metal(b, 1180, t, [1, 1.47, 2.09, 2.83], [0.8, 0.65, 0.5, 0.34], 0.1, [1, 0.6, 0.35, 0.18]);

    const sub = b.osc('sine', b.hz(98), 0.55);
    b.sweep(sub.frequency, b.hz(102), b.hz(36), t, 0.46);
    const subGain = b.env(0.44, 0.002, 0.5, t);
    b.chain(sub, subGain);

    const sweep = b.noise(0.4, t, 0.9);
    const sweepFilter = b.filter('bandpass', b.hz(300), 1.2);
    b.sweep(sweepFilter.frequency, b.hz(240), b.hz(2900), t, 0.1);
    sweepFilter.frequency.exponentialRampToValueAtTime(b.hz(320), t + 0.36);
    const sweepGain = b.env(0.19, 0.005, 0.34, t);
    b.chain(sweep, sweepFilter, sweepGain);

    const tine = b.osc('sine', b.hz(3100), 0.45, t, 2);
    const tineGain = b.env(0.05, 0.002, 0.42, t);
    b.chain(tine, tineGain);
  },
};

const DASH: SfxDefinition = {
  family: 'dash',
  dedupeMs: 0,
  duration: 0.36,
  reverb: 0.1,
  render(b) {
    const t = b.time;
    const air = b.noise(0.3, t, 1.1);
    const band = b.filter('bandpass', b.hz(420), 1.1);
    b.sweep(band.frequency, b.hz(380), b.hz(1850), t, 0.08);
    band.frequency.exponentialRampToValueAtTime(b.hz(360), t + 0.28);
    const gain = b.env(0.36, 0.03, 0.24, t, 0.02);
    b.chain(air, band, gain);

    const tail = b.noise(0.2, t + 0.04, 1.35);
    const high = b.filter('highpass', b.hz(2400), 0.7);
    const tailGain = b.env(0.07, 0.025, 0.16, t + 0.04);
    b.chain(tail, high, tailGain);
  },
};

const DASH_AIR: SfxDefinition = {
  family: 'dash',
  dedupeMs: 0,
  duration: 0.3,
  reverb: 0.22,
  render(b) {
    const t = b.time;
    const air = b.noise(0.24, t, 1.25);
    const band = b.filter('bandpass', b.hz(900), 1.4);
    b.sweep(band.frequency, b.hz(780), b.hz(3300), t, 0.065);
    band.frequency.exponentialRampToValueAtTime(b.hz(720), t + 0.22);
    const gain = b.env(0.3, 0.024, 0.2, t, 0.02);
    b.chain(air, band, gain);

    const edge = b.noise(0.14, t + 0.02, 1.6);
    const high = b.filter('highpass', b.hz(3600), 0.8);
    const edgeGain = b.env(0.045, 0.015, 0.12, t + 0.02);
    b.chain(edge, high, edgeGain);
  },
};

const JUMP: SfxDefinition = {
  family: 'jump',
  dedupeMs: 0,
  duration: 0.24,
  reverb: 0.1,
  render(b) {
    const t = b.time;
    const cloth = b.noise(0.15, t, 0.9);
    const low = b.filter('lowpass', b.hz(900), 0.7);
    b.sweep(low.frequency, b.hz(1100), b.hz(360), t, 0.12);
    const clothGain = b.env(0.17, 0.008, 0.12, t);
    b.chain(cloth, low, clothGain);

    const lift = b.osc('sine', b.hz(190), 0.1);
    b.sweep(lift.frequency, b.hz(190), b.hz(125), t, 0.08);
    const liftGain = b.env(0.1, 0.003, 0.09, t);
    b.chain(lift, liftGain);
  },
};

const JUMP_DOUBLE: SfxDefinition = {
  family: 'jump',
  dedupeMs: 0,
  duration: 0.4,
  reverb: 0.4,
  render(b) {
    const t = b.time;
    const air = b.noise(0.24, t, 1.3);
    const band = b.filter('bandpass', b.hz(1150), 1.2);
    b.sweep(band.frequency, b.hz(1000), b.hz(3400), t, 0.08);
    band.frequency.exponentialRampToValueAtTime(b.hz(900), t + 0.22);
    const airGain = b.env(0.23, 0.015, 0.2, t);
    b.chain(air, band, airGain);

    const chime = b.osc('sine', b.hz(760), 0.24);
    b.sweep(chime.frequency, b.hz(760), b.hz(1010), t, 0.14);
    const chimeGain = b.env(0.06, 0.002, 0.22, t);
    b.chain(chime, chimeGain);
  },
};

const JUMP_HEAVY: SfxDefinition = {
  family: 'jump',
  dedupeMs: 0,
  duration: 0.65,
  reverb: 0.25,
  render(b) {
    const t = b.time;
    const riser = b.noise(0.4, t, 1.1);
    const band = b.filter('bandpass', b.hz(260), 1.1);
    b.sweep(band.frequency, b.hz(240), b.hz(2900), t, 0.3);
    const riserGain = b.env(0.24, 0.04, 0.24, t);
    b.chain(riser, band, riserGain);

    const body = b.osc('sine', b.hz(78), 0.45);
    b.sweep(body.frequency, b.hz(82), b.hz(40), t, 0.38);
    const bodyGain = b.env(0.3, 0.004, 0.4, t);
    b.chain(body, bodyGain);

    const shimmer = b.noise(0.2, t + 0.1, 1.5);
    const high = b.filter('highpass', b.hz(3600), 0.8);
    const shimmerGain = b.env(0.035, 0.03, 0.16, t + 0.1);
    b.chain(shimmer, high, shimmerGain);
  },
};

const LAND: SfxDefinition = {
  family: 'land',
  dedupeMs: 0,
  duration: 0.28,
  reverb: 0.12,
  render(b) {
    const t = b.time;
    const body = b.osc('sine', b.hz(108), 0.2);
    b.sweep(body.frequency, b.hz(108), b.hz(46), t, 0.15);
    const bodyGain = b.env(0.3, 0.002, 0.17, t);
    b.chain(body, bodyGain);

    const dust = b.noise(0.12, t, 0.8);
    const low = b.filter('lowpass', b.hz(520), 0.7);
    const dustGain = b.env(0.13, 0.002, 0.1, t);
    b.chain(dust, low, dustGain);
  },
};

const BODY_FALL: SfxDefinition = {
  family: 'bodyfall',
  dedupeMs: 0,
  duration: 0.55,
  reverb: 0.2,
  render(b) {
    const t = b.time;
    const body = b.osc('sine', b.hz(82), 0.34);
    b.sweep(body.frequency, b.hz(86), b.hz(36), t, 0.28);
    const bodyGain = b.env(0.38, 0.002, 0.3, t);
    b.chain(body, bodyGain);

    const thud = b.noise(0.14, t, 0.75);
    const thudFilter = b.filter('lowpass', b.hz(680), 0.7);
    const thudGain = b.env(0.2, 0.001, 0.12, t);
    b.chain(thud, thudFilter, thudGain);

    for (let i = 0; i < 3; i++) {
      const grit = b.noise(0.03, t + 0.05 + i * 0.055, 1.3);
      const gritFilter = b.filter('highpass', b.hz(2500), 0.8);
      const gritGain = b.env(0.035 / (i + 1), 0.001, 0.03, t + 0.05 + i * 0.055);
      b.chain(grit, gritFilter, gritGain);
    }
  },
};

const KO_CALL: SfxDefinition = {
  family: 'ko_call',
  dedupeMs: 400,
  duration: 3.4,
  reverb: 0.72,
  render(b) {
    const t = b.time;
    taiko(b, 'don', t, 0.95);
    taiko(b, 'don', t + 0.17, 0.7);
    bowl(b, 50, t, 0.8);

    metal(b, 98, t, [1, 1.49, 2.12, 2.76, 3.42], [3, 2.6, 2.2, 1.9, 1.6], 0.055, [1, 0.7, 0.5, 0.35, 0.22]);

    const sub = b.osc('sine', b.hz(72), 1.0);
    b.sweep(sub.frequency, b.hz(76), b.hz(25), t, 0.88);
    const subGain = b.env(0.46, 0.004, 0.95, t);
    b.chain(sub, subGain);

    const swell = b.noise(1.1, t, 0.7);
    const swellFilter = b.filter('bandpass', b.hz(220), 0.8);
    b.sweep(swellFilter.frequency, b.hz(200), b.hz(900), t, 0.55);
    const swellGain = b.env(0.11, 0.35, 0.7, t);
    b.chain(swell, swellFilter, swellGain);
  },
};

const FIGHT_CALL: SfxDefinition = {
  family: 'fight_call',
  dedupeMs: 400,
  duration: 2.0,
  reverb: 0.55,
  render(b) {
    const t = b.time;
    taiko(b, 'don', t, 0.9);
    taiko(b, 'don', t + 0.13, 0.72);
    bowl(b, 62, t, 0.55);
    pluck(b, 74, t + 0.04, 1.2, 0.065, 'shamisen');
    pluck(b, 81, t + 0.18, 1.0, 0.045, 'shamisen');
    hornNote(b, 38, t, 0.5, 0.8, 0.055);

    const air = b.noise(0.7, t, 0.8);
    const high = b.filter('highpass', b.hz(3200), 0.7);
    const airGain = b.env(0.03, 0.1, 0.5, t);
    b.chain(air, high, airGain);
  },
};

const TRANSFORM: SfxDefinition = {
  family: 'transform',
  dedupeMs: 400,
  duration: 2.4,
  reverb: 0.58,
  render(b) {
    const t = b.time;
    const riser = b.noise(1.1, t, 1);
    const band = b.filter('bandpass', b.hz(180), 1.4);
    b.sweep(band.frequency, b.hz(170), b.hz(4400), t, 0.95);
    const riserGain = b.env(0.25, 0.12, 0.5, t);
    b.chain(riser, band, riserGain);

    const sub = b.osc('sine', b.hz(46), 1.2);
    b.sweep(sub.frequency, b.hz(46), b.hz(168), t, 1.0);
    const subGain = b.env(0.3, 0.12, 0.8, t);
    b.chain(sub, subGain);

    choirNote(b, 50, t + 0.1, 0.9, 0.55, 0.055);
    choirNote(b, 57, t + 0.16, 0.85, 0.55, 0.045);
    bowl(b, 57, t + 0.95, 0.5);

    const bloom = b.osc('sine', b.hz(72), 0.9);
    b.sweep(bloom.frequency, b.hz(90), b.hz(34), t + 0.9, 0.7);
    const bloomGain = b.env(0.4, 0.003, 0.8, t + 0.9);
    b.chain(bloom, bloomGain);
  },
};

const CHARGE_START: SfxDefinition = {
  family: 'charge',
  dedupeMs: 0,
  duration: 1.9,
  reverb: 0.35,
  render(b) {
    const t = b.time;
    const drone = b.osc('sawtooth', b.hz(55), 1.6);
    const fifth = b.osc('sawtooth', b.hz(82.5), 1.6, t, 4);
    const lowpass = b.filter('lowpass', b.hz(220), 2.2);
    b.sweep(lowpass.frequency, b.hz(220), b.hz(1650), t, 1.05);
    const tremolo = b.gain(1);
    const envelope = b.env(0.22, 0.08, 0.4, t, 0.9);
    b.chain(drone, lowpass, tremolo, envelope);
    fifth.connect(lowpass);

    const lfo = b.osc('sine', 7.4, 1.5, t);
    const lfoDepth = b.gain(0.34);
    b.chain(lfo, lfoDepth);
    lfoDepth.connect(tremolo.gain);

    const body = b.osc('sine', b.hz(110), 1.4);
    b.sweep(body.frequency, b.hz(110), b.hz(220), t, 1.1);
    const bodyGain = b.env(0.1, 0.12, 0.35, t, 0.8);
    b.chain(body, bodyGain);

    const dust = b.noise(1.0, t, 1.2);
    const dustFilter = b.filter('highpass', b.hz(1200), 0.7);
    const dustGain = b.env(0.035, 0.3, 0.5, t);
    b.chain(dust, dustFilter, dustGain);
  },
};

const CHARGE_TICK: SfxDefinition = {
  family: 'charge_tick',
  dedupeMs: 0,
  duration: 0.14,
  reverb: 0.2,
  render(b) {
    const t = b.time;
    const ping = b.osc('sine', b.hz(1180), 0.1);
    b.sweep(ping.frequency, b.hz(1180), b.hz(1660), t, 0.06);
    const pingGain = b.env(0.07, 0.001, 0.09, t);
    b.chain(ping, pingGain);

    const body = b.osc('sine', b.hz(190), 0.12);
    b.sweep(body.frequency, b.hz(200), b.hz(118), t, 0.1);
    const bodyGain = b.env(0.075, 0.002, 0.1, t);
    b.chain(body, bodyGain);

    const tick = b.noise(0.03, t, 1.6);
    const band = b.filter('bandpass', b.hz(3200), 2);
    const tickGain = b.env(0.03, 0.001, 0.026, t);
    b.chain(tick, band, tickGain);
  },
};

const BEAM_FIRE: SfxDefinition = {
  family: 'beam',
  dedupeMs: 0,
  duration: 1.3,
  reverb: 0.34,
  render(b) {
    const t = b.time;
    const blast = b.noise(1.0, t, 0.9);
    const blastFilter = b.filter('bandpass', b.hz(1500), 0.7);
    b.sweep(blastFilter.frequency, b.hz(2400), b.hz(420), t, 0.85);
    const blastGain = b.env(0.23, 0.012, 0.5, t, 0.3);
    b.chain(blast, blastFilter, blastGain);

    const carrier = b.osc('sawtooth', b.hz(168), 1.0);
    const modulator = b.osc('sine', b.hz(224), 1.0);
    const modDepth = b.gain(b.hz(420));
    modulator.connect(modDepth);
    modDepth.connect(carrier.frequency);
    b.sweep(carrier.frequency, b.hz(180), b.hz(82), t, 0.8);
    const toneFilter = b.filter('lowpass', b.hz(1700), 1.1);
    const toneGain = b.env(0.17, 0.01, 0.45, t, 0.32);
    b.chain(carrier, toneFilter, toneGain);

    const sub = b.osc('sine', b.hz(62), 0.9);
    b.sweep(sub.frequency, b.hz(68), b.hz(30), t, 0.8);
    const subGain = b.env(0.3, 0.006, 0.8, t);
    b.chain(sub, subGain);

    const sizzle = b.noise(0.7, t, 1.5);
    const high = b.filter('highpass', b.hz(4200), 0.8);
    const sizzleGain = b.env(0.06, 0.008, 0.6, t);
    b.chain(sizzle, high, sizzleGain);
  },
};

const VOID_RELEASE: SfxDefinition = {
  family: 'void',
  dedupeMs: 0,
  duration: 1.1,
  reverb: 0.55,
  render(b) {
    const t = b.time;
    const carrier = b.osc('sine', b.hz(310), 0.85);
    const modulator = b.osc('sine', b.hz(148), 0.85);
    const modDepth = b.gain(b.hz(520));
    modulator.connect(modDepth);
    modDepth.connect(carrier.frequency);
    b.sweep(carrier.frequency, b.hz(320), b.hz(40), t, 0.72);
    b.sweep(modDepth.gain, b.hz(620), b.hz(40), t, 0.65);
    const carrierGain = b.env(0.24, 0.008, 0.7, t);
    b.chain(carrier, carrierGain);

    const draw = b.noise(0.9, t, 0.75);
    const band = b.filter('bandpass', b.hz(1300), 2.2);
    b.sweep(band.frequency, b.hz(1600), b.hz(170), t, 0.75);
    const drawGain = b.env(0.16, 0.1, 0.65, t);
    b.chain(draw, band, drawGain);

    const sub = b.osc('sine', b.hz(56), 0.9);
    b.sweep(sub.frequency, b.hz(58), b.hz(26), t, 0.8);
    const subGain = b.env(0.3, 0.01, 0.8, t);
    b.chain(sub, subGain);
  },
};

const VOID_ZONE: SfxDefinition = {
  family: 'void',
  dedupeMs: 0,
  duration: 2.0,
  reverb: 0.6,
  render(b) {
    const t = b.time;
    const rumble = b.noise(1.7, t, 0.4);
    const low = b.filter('lowpass', b.hz(190), 1);
    const rumbleGain = b.env(0.2, 0.28, 0.8, t, 0.55);
    b.chain(rumble, low, rumbleGain);

    const partials = [66, 88, 123, 165] as const;
    for (let i = 0; i < partials.length; i++) {
      const osc = b.osc('sine', b.hz(partials[i]), 1.6, t, i * 3 - 4);
      const gain = b.env(0.05 / (i + 1), 0.22, 0.9, t, 0.5);
      b.chain(osc, gain);
    }

    const shimmer = b.noise(1.2, t, 1.6);
    const high = b.filter('highpass', b.hz(5200), 0.9);
    const shimmerGain = b.env(0.025, 0.35, 0.7, t);
    b.chain(shimmer, high, shimmerGain);
  },
};

const VOID_BURST: SfxDefinition = {
  family: 'void',
  dedupeMs: 0,
  duration: 1.6,
  reverb: 0.65,
  render(b) {
    const t = b.time;
    const implode = b.noise(0.38, t, 0.9);
    const band = b.filter('bandpass', b.hz(340), 1.6);
    b.sweep(band.frequency, b.hz(320), b.hz(2100), t, 0.3);
    const implodeGain = b.env(0.14, 0.22, 0.1, t);
    b.chain(implode, band, implodeGain);

    const boomAt = t + 0.21;
    const sub = b.osc('sine', b.hz(74), 0.7, boomAt);
    b.sweep(sub.frequency, b.hz(78), b.hz(27), boomAt, 0.6);
    const subGain = b.env(0.46, 0.002, 0.65, boomAt);
    b.chain(sub, subGain);

    const blast = b.noise(0.6, boomAt, 0.8);
    const blastFilter = b.filter('lowpass', b.hz(420), 0.8);
    const blastGain = b.env(0.25, 0.002, 0.55, boomAt);
    b.chain(blast, blastFilter, blastGain);

    metal(b, 118, boomAt, [1, 1.47, 2.11, 2.9], [0.9, 0.7, 0.5, 0.35], 0.055, [1, 0.6, 0.35, 0.2]);

    const tail = b.noise(1.0, boomAt + 0.05, 0.6);
    const tailFilter = b.filter('lowpass', b.hz(560), 0.7);
    const tailGain = b.env(0.08, 0.08, 0.85, boomAt + 0.05);
    b.chain(tail, tailFilter, tailGain);
  },
};

const TELEPORT: SfxDefinition = {
  family: 'teleport',
  dedupeMs: 0,
  duration: 0.5,
  reverb: 0.48,
  render(b) {
    const t = b.time;
    const rise = b.noise(0.15, t, 1.3);
    const band = b.filter('bandpass', b.hz(320), 1.8);
    b.sweep(band.frequency, b.hz(300), b.hz(5200), t, 0.12);
    const riseGain = b.env(0.2, 0.01, 0.13, t);
    b.chain(rise, band, riseGain);

    const blip = b.osc('sine', b.hz(1180), 0.24, t + 0.1);
    b.sweep(blip.frequency, b.hz(1220), b.hz(620), t + 0.1, 0.2);
    const blipGain = b.env(0.08, 0.002, 0.22, t + 0.1);
    b.chain(blip, blipGain);

    const sub = b.osc('sine', b.hz(130), 0.3, t + 0.04);
    b.sweep(sub.frequency, b.hz(130), b.hz(45), t + 0.04, 0.25);
    const subGain = b.env(0.14, 0.003, 0.24, t + 0.04);
    b.chain(sub, subGain);
  },
};

const SLAM: SfxDefinition = {
  family: 'impact',
  dedupeMs: 60,
  duration: 1.2,
  reverb: 0.42,
  render(b) {
    const t = b.time;
    const sub = b.osc('sine', b.hz(68), 0.62);
    b.sweep(sub.frequency, b.hz(72), b.hz(25), t, 0.55);
    const subGain = b.env(0.52, 0.002, 0.58, t);
    b.chain(sub, subGain);

    const crack = b.noise(0.1, t, 0.9);
    const crackFilter = b.filter('lowpass', b.hz(2200), 0.7);
    const crackGain = b.env(0.32, 0.001, 0.09, t);
    b.chain(crack, crackFilter, crackGain);

    const rumble = b.noise(0.9, t + 0.02, 0.4);
    const low = b.filter('lowpass', b.hz(140), 0.9);
    const rumbleGain = b.env(0.18, 0.02, 0.85, t + 0.02);
    b.chain(rumble, low, rumbleGain);

    const debris = b.noise(0.08, t + 0.13, 1.4);
    const debrisFilter = b.filter('bandpass', b.hz(3100), 1.8);
    const debrisGain = b.env(0.05, 0.001, 0.08, t + 0.13);
    b.chain(debris, debrisFilter, debrisGain);
  },
};

const RUSH_START: SfxDefinition = {
  family: 'rush',
  dedupeMs: 0,
  duration: 0.9,
  reverb: 0.25,
  render(b) {
    const t = b.time;
    const kinds: TaikoKind[] = ['ka', 'tsu', 'ka', 'tsu', 'ka', 'don'];
    for (let i = 0; i < kinds.length; i++) {
      taiko(b, kinds[i], t + i * 0.055, 0.2 + i * 0.045);
    }

    const riser = b.noise(0.55, t, 1.1);
    const band = b.filter('bandpass', b.hz(380), 1.1);
    b.sweep(band.frequency, b.hz(360), b.hz(3200), t, 0.45);
    const riserGain = b.env(0.16, 0.05, 0.3, t);
    b.chain(riser, band, riserGain);

    const sub = b.osc('sine', b.hz(60), 0.45);
    b.sweep(sub.frequency, b.hz(64), b.hz(32), t, 0.4);
    const subGain = b.env(0.22, 0.004, 0.4, t);
    b.chain(sub, subGain);
  },
};

const BARRIER: SfxDefinition = {
  family: 'barrier',
  dedupeMs: 0,
  duration: 1.5,
  reverb: 0.6,
  render(b) {
    const t = b.time;
    const layers = [660, 990, 1320] as const;
    for (let i = 0; i < layers.length; i++) {
      const carrier = b.osc('sine', b.hz(layers[i]), 1.2, t, i * 4 - 4);
      const modulator = b.osc('sine', b.hz(layers[i] * 1.71), 1.2, t);
      const modDepth = b.gain(b.hz(60 + i * 30));
      modulator.connect(modDepth);
      modDepth.connect(carrier.frequency);
      const gain = b.env(0.06 / (i + 1), 0.12, 0.65, t, 0.4);
      b.chain(carrier, gain);
    }

    const hum = b.osc('sine', b.hz(110), 1.2);
    const humGain = b.env(0.08, 0.2, 0.7, t, 0.3);
    b.chain(hum, humGain);

    const shimmer = b.noise(0.9, t, 1.5);
    const high = b.filter('highpass', b.hz(4600), 0.8);
    const shimmerGain = b.env(0.03, 0.15, 0.65, t);
    b.chain(shimmer, high, shimmerGain);
  },
};

const CLASH: SfxDefinition = {
  family: 'clash',
  dedupeMs: 0,
  duration: 0.8,
  reverb: 0.5,
  render(b) {
    const t = b.time;
    metal(b, 740, t, [1, 1.33, 1.87, 2.62, 3.41], [0.5, 0.42, 0.35, 0.28, 0.22], 0.09, [1, 0.7, 0.45, 0.28, 0.16]);

    const spark = b.noise(0.14, t, 1.5);
    const high = b.filter('highpass', b.hz(2600), 0.8);
    const sparkGain = b.env(0.18, 0.001, 0.12, t);
    b.chain(spark, high, sparkGain);

    const sub = b.osc('sine', b.hz(94), 0.28);
    b.sweep(sub.frequency, b.hz(96), b.hz(48), t, 0.24);
    const subGain = b.env(0.2, 0.002, 0.24, t);
    b.chain(sub, subGain);

    const tine = b.osc('sine', b.hz(2860), 0.4, t, 2);
    const tineGain = b.env(0.045, 0.001, 0.36, t);
    b.chain(tine, tineGain);
  },
};

const DENIED: SfxDefinition = {
  family: 'denied',
  dedupeMs: 0,
  duration: 0.22,
  reverb: 0.06,
  render(b) {
    const t = b.time;
    const buzz = b.osc('square', b.hz(168), 0.14);
    b.sweep(buzz.frequency, b.hz(172), b.hz(106), t, 0.11);
    const low = b.filter('lowpass', b.hz(620), 0.9);
    const buzzGain = b.env(0.075, 0.002, 0.12, t);
    b.chain(buzz, low, buzzGain);

    const tick = b.noise(0.022, t, 1.2);
    const tickFilter = b.filter('bandpass', b.hz(950), 2);
    const tickGain = b.env(0.035, 0.001, 0.02, t);
    b.chain(tick, tickFilter, tickGain);
  },
};

const GUARD_BREAK: SfxDefinition = {
  family: 'guardbreak',
  dedupeMs: 200,
  duration: 1.2,
  reverb: 0.4,
  render(b) {
    const t = b.time;
    const crack = b.noise(0.08, t, 1);
    const crackFilter = b.filter('lowpass', b.hz(2700), 0.7);
    const crackGain = b.env(0.3, 0.001, 0.075, t);
    b.chain(crack, crackFilter, crackGain);

    metal(b, 520, t, [1, 1.48, 2.15, 3.1], [0.65, 0.52, 0.38, 0.26], 0.12, [1, 0.65, 0.4, 0.2]);

    const sub = b.osc('sine', b.hz(112), 0.4);
    b.sweep(sub.frequency, b.hz(114), b.hz(44), t, 0.34);
    const subGain = b.env(0.3, 0.002, 0.37, t);
    b.chain(sub, subGain);

    for (let i = 0; i < 4; i++) {
      const shard = b.noise(0.035, t + 0.05 + i * 0.045, 1.6);
      const high = b.filter('highpass', b.hz(3500 + i * 400), 0.9);
      const shardGain = b.env(0.055 / (i + 1), 0.001, 0.035, t + 0.05 + i * 0.045);
      b.chain(shard, high, shardGain);
    }
  },
};

const GUARD_UP: SfxDefinition = {
  family: 'guardup',
  dedupeMs: 0,
  duration: 0.2,
  reverb: 0.1,
  render(b) {
    const t = b.time;
    const wood = b.noise(0.04, t, 1.3);
    const woodFilter = b.filter('bandpass', b.hz(1900), 3.4);
    const woodGain = b.env(0.17, 0.001, 0.035, t);
    b.chain(wood, woodFilter, woodGain);

    const body = b.osc('triangle', b.hz(380), 0.09);
    b.sweep(body.frequency, b.hz(390), b.hz(290), t, 0.07);
    const bodyGain = b.env(0.12, 0.001, 0.08, t);
    b.chain(body, bodyGain);
  },
};

const ULTIMATE_START: SfxDefinition = {
  family: 'ultimate',
  dedupeMs: 500,
  duration: 3.5,
  reverb: 0.66,
  render(b) {
    const t = b.time;
    const riser = b.noise(2.2, t, 0.9);
    const band = b.filter('bandpass', b.hz(160), 1.1);
    b.sweep(band.frequency, b.hz(150), b.hz(5800), t, 2.0);
    const riserGain = b.env(0.18, 0.5, 0.4, t);
    b.chain(riser, band, riserGain);

    const drone = b.osc('sine', b.hz(38), 2.4);
    b.sweep(drone.frequency, b.hz(38), b.hz(57), t, 2.2);
    const droneGain = b.env(0.22, 0.5, 0.4, t, 1.2);
    b.chain(drone, droneGain);

    choirNote(b, 50, t + 0.2, 1.5, 0.7, 0.05);
    choirNote(b, 57, t + 0.28, 1.4, 0.7, 0.04);

    taiko(b, 'don', t, 0.75);
    taiko(b, 'don', t + 1.55, 0.7);
    bowl(b, 62, t + 2.05, 0.55);

    const bloomAt = t + 2.1;
    const bloom = b.osc('sine', b.hz(72), 0.9, bloomAt);
    b.sweep(bloom.frequency, b.hz(88), b.hz(30), bloomAt, 0.75);
    const bloomGain = b.env(0.42, 0.004, 0.85, bloomAt);
    b.chain(bloom, bloomGain);

    const air = b.noise(0.9, bloomAt, 0.7);
    const airFilter = b.filter('highpass', b.hz(2800), 0.7);
    const airGain = b.env(0.05, 0.05, 0.8, bloomAt);
    b.chain(air, airFilter, airGain);
  },
};

const ULTIMATE_FINISH: SfxDefinition = {
  family: 'ultimate',
  dedupeMs: 600,
  duration: 3.8,
  reverb: 0.74,
  render(b) {
    const t = b.time;
    taiko(b, 'don', t, 0.95);
    taiko(b, 'don', t + 0.12, 0.72);
    bowl(b, 50, t, 0.85);

    const sub = b.osc('sine', b.hz(68), 1.2);
    b.sweep(sub.frequency, b.hz(72), b.hz(23), t, 1.05);
    const subGain = b.env(0.55, 0.003, 1.15, t);
    b.chain(sub, subGain);

    metal(b, 98, t, [1, 1.49, 2.12, 2.76, 3.42, 4.1], [3.2, 2.8, 2.4, 2, 1.7, 1.4], 0.06, [1, 0.7, 0.5, 0.34, 0.22, 0.14]);

    choirNote(b, 50, t, 1.4, 1.1, 0.06);
    choirNote(b, 57, t, 1.3, 1.1, 0.05);
    choirNote(b, 62, t + 0.1, 1.2, 1.1, 0.04);

    const blast = b.noise(1.4, t, 0.7);
    const low = b.filter('lowpass', b.hz(800), 0.7);
    const blastGain = b.env(0.14, 0.01, 1.3, t);
    b.chain(blast, low, blastGain);
  },
};

const CINEMATIC_HIT: SfxDefinition = {
  family: 'cinematic_hit',
  dedupeMs: 200,
  duration: 0.8,
  reverb: 0.45,
  render(b) {
    const t = b.time;
    const crack = b.noise(0.07, t, 1);
    const crackFilter = b.filter('lowpass', b.hz(1900), 0.7);
    const crackGain = b.env(0.34, 0.001, 0.065, t);
    b.chain(crack, crackFilter, crackGain);

    const body = b.osc('sine', b.hz(132), 0.4);
    b.sweep(body.frequency, b.hz(136), b.hz(42), t, 0.34);
    const bodyGain = b.env(0.48, 0.002, 0.38, t);
    b.chain(body, bodyGain);

    metal(b, 1750, t, [1, 1.52, 2.31], [0.55, 0.44, 0.32], 0.055, [1, 0.55, 0.3]);

    const sub = b.osc('sine', b.hz(57), 0.5);
    b.sweep(sub.frequency, b.hz(60), b.hz(30), t, 0.45);
    const subGain = b.env(0.3, 0.004, 0.46, t);
    b.chain(sub, subGain);
  },
};

const MENU_HOVER: SfxDefinition = {
  family: 'ui_hover',
  dedupeMs: 28,
  duration: 0.3,
  reverb: 0.3,
  render(b) {
    const t = b.time;
    pluck(b, 81, t, 0.22, 0.045, 'koto');
    const air = b.noise(0.09, t, 1.4);
    const high = b.filter('highpass', b.hz(4200), 0.8);
    const airGain = b.env(0.016, 0.004, 0.07, t);
    b.chain(air, high, airGain);
  },
};

const MENU_SELECT: SfxDefinition = {
  family: 'ui_select',
  dedupeMs: 90,
  duration: 0.75,
  reverb: 0.45,
  render(b) {
    const t = b.time;
    pluck(b, 69, t, 0.5, 0.05, 'koto');
    pluck(b, 74, t + 0.06, 0.6, 0.048, 'koto');
    bowl(b, 74, t + 0.02, 0.16);
  },
};

const MENU_BACK: SfxDefinition = {
  family: 'ui_back',
  dedupeMs: 90,
  duration: 0.55,
  reverb: 0.36,
  render(b) {
    const t = b.time;
    pluck(b, 69, t, 0.34, 0.05, 'koto');
    pluck(b, 65, t + 0.07, 0.4, 0.046, 'koto');
    const air = b.noise(0.18, t + 0.03, 0.9);
    const low = b.filter('lowpass', b.hz(900), 0.8);
    const airGain = b.env(0.024, 0.01, 0.16, t + 0.03);
    b.chain(air, low, airGain);
  },
};

const PAUSE: SfxDefinition = {
  family: 'ui_pause',
  dedupeMs: 150,
  duration: 1.0,
  reverb: 0.58,
  render(b) {
    const t = b.time;
    bowl(b, 45, t, 0.24);
    const mute = b.osc('sine', b.hz(220), 0.7);
    b.sweep(mute.frequency, b.hz(220), b.hz(196), t, 0.6);
    const muteFilter = b.filter('lowpass', b.hz(420), 0.7);
    const muteGain = b.env(0.1, 0.01, 0.65, t);
    b.chain(mute, muteFilter, muteGain);

    const breath = b.noise(0.5, t, 0.7);
    const breathFilter = b.filter('lowpass', b.hz(700), 0.7);
    const breathGain = b.env(0.035, 0.04, 0.4, t);
    b.chain(breath, breathFilter, breathGain);
  },
};

const COMBO_ACCENT: SfxDefinition = {
  family: 'combo',
  dedupeMs: 120,
  duration: 0.3,
  reverb: 0.35,
  render(b) {
    const t = b.time;
    const tick = b.noise(0.035, t, 1.5);
    const band = b.filter('bandpass', b.hz(2800), 3.2);
    const tickGain = b.env(0.05, 0.001, 0.032, t);
    b.chain(tick, band, tickGain);

    const chime = b.osc('sine', b.hz(1420), 0.18);
    b.sweep(chime.frequency, b.hz(1420), b.hz(1760), t, 0.08);
    const chimeGain = b.env(0.035, 0.002, 0.16, t);
    b.chain(chime, chimeGain);
  },
};

const FORM_LOOP: SfxDefinition = {
  family: 'form',
  dedupeMs: 0,
  duration: 0.8,
  reverb: 0.45,
  render(b) {
    const t = b.time;
    const drone = b.osc('sine', b.hz(110), 1.8);
    const fifth = b.osc('sine', b.hz(165), 1.8, t, 7);
    const lowpass = b.filter('lowpass', b.hz(480), 1.2);
    const envelope = b.env(0.18, 0.08, 0.6, t, 0.7);
    b.chain(drone, lowpass, envelope);
    fifth.connect(lowpass);

    const shimmer = b.noise(0.8, t, 1.4);
    const high = b.filter('highpass', b.hz(3200), 0.8);
    const shimmerGain = b.env(0.04, 0.12, 0.5, t);
    b.chain(shimmer, high, shimmerGain);

    const pulse = b.osc('sine', b.hz(440), 0.4, t, 3);
    b.sweep(pulse.frequency, b.hz(440), b.hz(660), t, 0.4);
    const pulseGain = b.env(0.06, 0.002, 0.3, t);
    b.chain(pulse, pulseGain);
  },
};

const FORM_END: SfxDefinition = {
  family: 'form',
  dedupeMs: 200,
  duration: 1.8,
  reverb: 0.55,
  render(b) {
    const t = b.time;
    const drone = b.osc('sine', b.hz(110), 2.2);
    b.sweep(drone.frequency, b.hz(110), b.hz(36), t, 0.9);
    const droneGain = b.env(0.28, 0.004, 0.8, t);
    b.chain(drone, droneGain);

    const sub = b.osc('sine', b.hz(55), 2.0);
    b.sweep(sub.frequency, b.hz(58), b.hz(22), t, 1.1);
    const subGain = b.env(0.32, 0.006, 0.9, t);
    b.chain(sub, subGain);

    const release = b.noise(1.1, t, 0.9);
    const band = b.filter('bandpass', b.hz(800), 1.1);
    b.sweep(band.frequency, b.hz(1200), b.hz(240), t, 0.7);
    const releaseGain = b.env(0.16, 0.08, 0.65, t);
    b.chain(release, band, releaseGain);

    metal(b, 175, t + 0.1, [1, 1.52, 2.31, 3.14], [0.6, 0.48, 0.36, 0.24], 0.06, [1, 0.6, 0.35, 0.2]);
  },
};

const TRANSFORM_LOOP: SfxDefinition = {
  family: 'transform',
  dedupeMs: 0,
  duration: 1.2,
  reverb: 0.5,
  render(b) {
    const t = b.time;
    const base = b.osc('sawtooth', b.hz(82), 1.6);
    const octave = b.osc('sawtooth', b.hz(164), 1.6, t, 5);
    const lowpass = b.filter('lowpass', b.hz(320), 1.4);
    b.sweep(lowpass.frequency, b.hz(320), b.hz(880), t, 0.6);
    const envelope = b.env(0.22, 0.06, 0.5, t, 0.8);
    b.chain(base, lowpass, envelope);
    octave.connect(lowpass);

    const lfo = b.osc('sine', 6.8, 1.2, t);
    const lfoDepth = b.gain(0.28);
    b.chain(lfo, lfoDepth);
    lfoDepth.connect(lowpass.frequency);

    const sparkle = b.noise(0.7, t, 1.5);
    const high = b.filter('highpass', b.hz(4200), 0.9);
    const sparkleGain = b.env(0.045, 0.1, 0.6, t);
    b.chain(sparkle, high, sparkleGain);
  },
};

const TRANSFORM_END: SfxDefinition = {
  family: 'transform',
  dedupeMs: 300,
  duration: 2.2,
  reverb: 0.62,
  render(b) {
    const t = b.time;
    const riser = b.noise(1.4, t, 0.9);
    const band = b.filter('bandpass', b.hz(220), 1.1);
    b.sweep(band.frequency, b.hz(200), b.hz(4800), t, 1.2);
    const riserGain = b.env(0.22, 0.18, 0.55, t);
    b.chain(riser, band, riserGain);

    const drone = b.osc('sine', b.hz(62), 2.0);
    b.sweep(drone.frequency, b.hz(66), b.hz(20), t, 1.4);
    const droneGain = b.env(0.3, 0.006, 0.95, t);
    b.chain(drone, droneGain);

    const bloom = b.osc('sine', b.hz(88), 1.2, t + 0.3);
    b.sweep(bloom.frequency, b.hz(92), b.hz(34), t + 0.3, 0.8);
    const bloomGain = b.env(0.36, 0.004, 0.85, t + 0.3);
    b.chain(bloom, bloomGain);

    choirNote(b, 55, t + 0.4, 1.0, 0.65, 0.045);
    bowl(b, 62, t + 0.8, 0.4);
  },
};

const ULTIMATE_CHARGE: SfxDefinition = {
  family: 'ultimate',
  dedupeMs: 0,
  duration: 2.0,
  reverb: 0.4,
  render(b) {
    const t = b.time;
    const drone = b.osc('sawtooth', b.hz(41), 2.4);
    const fifth = b.osc('sawtooth', b.hz(61.5), 2.4, t, 7);
    const lowpass = b.filter('lowpass', b.hz(180), 1.8);
    b.sweep(lowpass.frequency, b.hz(180), b.hz(1200), t, 1.4);
    const envelope = b.env(0.24, 0.08, 0.6, t, 1.0);
    b.chain(drone, lowpass, envelope);
    fifth.connect(lowpass);

    const lfo = b.osc('sine', 4.2, 1.8, t);
    const lfoDepth = b.gain(0.42);
    b.chain(lfo, lfoDepth);
    lfoDepth.connect(lowpass.frequency);

    const body = b.osc('sine', b.hz(132), 1.6);
    b.sweep(body.frequency, b.hz(132), b.hz(264), t, 1.2);
    const bodyGain = b.env(0.14, 0.12, 0.45, t, 0.9);
    b.chain(body, bodyGain);

    const crackle = b.noise(1.0, t, 1.3);
    const crackleFilter = b.filter('highpass', b.hz(2400), 0.8);
    const crackleGain = b.env(0.05, 0.2, 0.6, t);
    b.chain(crackle, crackleFilter, crackleGain);
  },
};

const CHARGE_STOP: SfxDefinition = {
  family: 'charge',
  dedupeMs: 0,
  duration: 0.22,
  reverb: 0.2,
  render(b) {
    const t = b.time;
    const pop = b.osc('sine', b.hz(220), 0.18);
    b.sweep(pop.frequency, b.hz(220), b.hz(88), t, 0.12);
    const popGain = b.env(0.12, 0.002, 0.16, t);
    b.chain(pop, popGain);

    const click = b.noise(0.04, t, 1.4);
    const clickFilter = b.filter('bandpass', b.hz(1800), 2.2);
    const clickGain = b.env(0.06, 0.001, 0.04, t);
    b.chain(click, clickFilter, clickGain);

    const tail = b.osc('sine', b.hz(110), 0.14);
    b.sweep(tail.frequency, b.hz(110), b.hz(44), t, 0.18);
    const tailGain = b.env(0.08, 0.003, 0.14, t);
    b.chain(tail, tailGain);
  },
};

const FALLBACK: SfxDefinition = {
  family: 'fallback',
  dedupeMs: 45,
  duration: 0.3,
  reverb: 0.14,
  render(b) {
    const t = b.time;
    const puff = b.noise(0.14, t, 1);
    const low = b.filter('lowpass', b.hz(820), 0.8);
    const puffGain = b.env(0.09, 0.003, 0.11, t);
    b.chain(puff, low, puffGain);

    const blip = b.osc('sine', b.hz(220), 0.12);
    b.sweep(blip.frequency, b.hz(230), b.hz(120), t, 0.1);
    const blipGain = b.env(0.055, 0.002, 0.1, t);
    b.chain(blip, blipGain);
  },
};

export const SFX_LIBRARY: Readonly<Record<string, SfxDefinition>> = Object.freeze({
  swing: SWING_LIGHT,
  swing_heavy: SWING_HEAVY,
  hit_light: HIT_LIGHT,
  hit_heavy: HIT_HEAVY,
  hit_slam: HIT_SLAM,
  hit_energy: HIT_ENERGY,
  hit_void: HIT_VOID,
  block: BLOCK,
  parry: PARRY,
  counter: COUNTER,
  dash: DASH,
  dash_air: DASH_AIR,
  jump: JUMP,
  jump_double: JUMP_DOUBLE,
  jump_heavy: JUMP_HEAVY,
  land: LAND,
  body_fall: BODY_FALL,
  ko_call: KO_CALL,
  fight_call: FIGHT_CALL,
  transform: TRANSFORM,
  transform_loop: TRANSFORM_LOOP,
  transform_end: TRANSFORM_END,
  charge_start: CHARGE_START,
  charge_tick: CHARGE_TICK,
  charge_stop: CHARGE_STOP,
  beam_fire: BEAM_FIRE,
  void_release: VOID_RELEASE,
  void_zone: VOID_ZONE,
  void_burst: VOID_BURST,
  teleport: TELEPORT,
  slam: SLAM,
  rush_start: RUSH_START,
  barrier: BARRIER,
  clash: CLASH,
  denied: DENIED,
  guard_break: GUARD_BREAK,
  guard_up: GUARD_UP,
  ultimate_start: ULTIMATE_START,
  ultimate_finish: ULTIMATE_FINISH,
  ultimate_charge: ULTIMATE_CHARGE,
  cinematic_hit: CINEMATIC_HIT,
  menu_hover: MENU_HOVER,
  menu_select: MENU_SELECT,
  menu_back: MENU_BACK,
  pause: PAUSE,
  combo_accent: COMBO_ACCENT,
  form_loop: FORM_LOOP,
  form_end: FORM_END,
  fallback: FALLBACK,
});

/** Convenience aliases for UI/legacy call sites. */
export const ALIASES: Readonly<Record<string, string>> = Object.freeze({
  hit: 'hit_light',
  light_hit: 'hit_light',
  heavy_hit: 'hit_heavy',
  energy_hit: 'hit_energy',
  void_hit: 'hit_void',
  slam_hit: 'hit_slam',
  guard: 'block',
  guard_hit: 'block',
  blocked: 'denied',
  block_light: 'block',
  parry_success: 'parry',
  counter_attack: 'counter',
  counter_hit: 'counter',
  dash_ground: 'dash',
  air_dash: 'dash_air',
  double_jump: 'jump_double',
  jump_land: 'land',
  fall: 'body_fall',
  ko: 'ko_call',
  fight: 'fight_call',
  round_start: 'fight_call',
  transform_start: 'transform',
  transform_loop: 'transform_loop',
  transform_end: 'transform_end',
  charge: 'charge_start',
  charge_loop: 'charge_start',
  charge_end: 'charge_stop',
  beam: 'beam_fire',
  void_orb: 'void_release',
  zone: 'void_zone',
  burst: 'void_burst',
  tp: 'teleport',
  ground_slam: 'slam',
  rush: 'rush_start',
  shield: 'barrier',
  spark: 'clash',
  guardbreak: 'guard_break',
  ultimate: 'ultimate_start',
  ultimate_end: 'ultimate_finish',
  ultimate_charge: 'ultimate_charge',
  cinematic: 'cinematic_hit',
  hover: 'menu_hover',
  select: 'menu_select',
  confirm: 'menu_select',
  menu_confirm: 'menu_select',
  menu_ok: 'menu_select',
  ui_select: 'menu_select',
  back: 'menu_back',
  cancel: 'menu_back',
  menu_cancel: 'menu_back',
  ui_back: 'menu_back',
  ui_hover: 'menu_hover',
  pause_menu: 'pause',
  pause_in: 'pause',
  pause_out: 'pause',
  swing_light: 'swing',
  hit_air: 'hit_light',
  void_release_burst: 'void_burst',
  void_zone_open: 'void_zone',
  energy_beam: 'beam_fire',
  solar_beam: 'beam_fire',
  solar_lance: 'beam_fire',
  repulsion: 'barrier',
  form_loop: 'transform_loop',
  form_end: 'transform_end',
});

/** Token-level fallback so a future id still reads as something plausible. */
function guessFamily(id: string): string {
  if (id.includes('menu') || id === 'hover' || id === 'select' || id === 'back') return 'menu_hover';
  if (id.includes('ult')) return 'ultimate_start';
  if (id.includes('guard')) return 'guard_up';
  if (id.includes('parry')) return 'parry';
  if (id.includes('block')) return 'block';
  if (id.includes('void')) return 'void_release';
  if (id.includes('teleport') || id.includes('rift')) return 'teleport';
  if (id.includes('beam') || id.includes('solar')) return 'beam_fire';
  if (id.includes('swing') || id.includes('slash')) return 'swing';
  if (id.includes('jump')) return 'jump';
  if (id.includes('dash')) return 'dash';
  if (id.includes('land') || id.includes('fall')) return 'land';
  if (id.includes('hit')) return 'hit_light';
  if (id.includes('charge')) return 'charge_start';
  if (id.includes('transform') || id.includes('awaken')) return 'transform';
  return 'fallback';
}

export interface ResolvedSfx {
  readonly id: string;
  readonly definition: SfxDefinition;
  /** True when the raw id was unknown and a heuristic/fallback was used. */
  readonly unknown: boolean;
}

export function resolveSfx(raw: string): ResolvedSfx {
  const id = raw.trim().toLowerCase();
  if (SFX_LIBRARY[id]) return { id, definition: SFX_LIBRARY[id], unknown: false };
  const alias = ALIASES[id];
  if (alias && SFX_LIBRARY[alias]) return { id: alias, definition: SFX_LIBRARY[alias], unknown: false };
  const guess = guessFamily(id);
  return { id: guess, definition: SFX_LIBRARY[guess] ?? FALLBACK, unknown: true };
}

export const SFX_IDS: readonly string[] = Object.freeze(Object.keys(SFX_LIBRARY));

export function isKnownSfxId(id: string): boolean {
  const key = id.trim().toLowerCase();
  return Boolean(SFX_LIBRARY[key] || ALIASES[key]);
}

export function clampSfxVolume(value: number): number {
  return clamp(value, 0, 1.5);
}
