/**
 * Physically-flavoured acoustic instrument voices for the shrine score and for
 * the diegetic fight calls. Each instrument uses only oscillators, filtered
 * noise and envelopes — no sampled material.
 */

import { clamp, VoiceBuilder } from './dsp';

export type TaikoKind = 'don' | 'ka' | 'tsu' | 'shime';
export type PluckTimbre = 'koto' | 'shamisen';

/**
 * Plucked string with a pick transient and a small downward pitch bend. The
 * shared periodic waves carry the harmonic fingerprint; the low-pass removes
 * the glassy top as the note decays.
 */
export function pluck(
  b: VoiceBuilder,
  midi: number,
  time: number,
  decay: number,
  peak: number,
  timbre: PluckTimbre = 'koto',
): void {
  const frequency = b.midi(midi);
  const wave = timbre === 'koto' ? b.waves.koto : b.waves.shamisen;
  const osc = b.osc('sine', frequency, decay, time, (Math.random() * 2 - 1) * 2.5);
  osc.setPeriodicWave(wave);
  const tone = b.filter('lowpass', b.hz(timbre === 'koto' ? 4400 : 6600), 0.8);
  const envelope = b.env(peak, 0.002, decay, time);
  b.chain(osc, tone, envelope);
  b.sweep(osc.frequency, frequency * 1.007, frequency * 0.997, time, 0.07);

  const pick = b.noise(0.022, time, timbre === 'koto' ? 1.1 : 1.5);
  const pickFilter = b.filter('bandpass', b.hz(timbre === 'koto' ? 2700 : 3600), 1.7);
  const pickGain = b.env(peak * 0.16, 0.001, 0.028, time);
  b.chain(pick, pickFilter, pickGain);
}

/**
 * Low, breathy shakuhachi-like lead. A sine fundamental with a soft octave
 * harmonic, a breath-noise band, slow vibrato and a grace-note slide into each
 * phrase note. Long release so it blooms into the shrine reverb.
 */
export function shakuhachi(
  b: VoiceBuilder,
  midi: number,
  time: number,
  duration: number,
  peak: number,
  brightness = 1,
): void {
  const frequency = b.midi(midi);
  const fundamental = b.osc('sine', frequency, duration, time);
  const harmonic = b.osc('triangle', frequency * 2, duration, time, 4);
  const tone = b.filter('lowpass', b.hz(1900 * brightness), 0.55);
  const envelope = b.env(peak, 0.1, 0.55, time, Math.max(0.08, duration - 0.65));
  b.chain(fundamental, tone, envelope);
  const harmonicGain = b.gain(0.15);
  b.chain(harmonic, harmonicGain, tone);

  // Grace slide from just below the target, then a dying fall at the end.
  b.sweep(fundamental.frequency, frequency * 0.955, frequency, time, 0.15);
  fundamental.frequency.setValueAtTime(frequency, time + Math.max(0.2, duration - 0.42));
  fundamental.frequency.exponentialRampToValueAtTime(frequency * 0.935, time + duration);

  const vibrato = b.osc('sine', 5.1, duration, time);
  const vibratoDepth = b.gain(7);
  b.chain(vibrato, vibratoDepth);
  vibratoDepth.connect(fundamental.detune);

  const breath = b.noise(duration, time, 1);
  const breathBand = b.filter('bandpass', b.hz(2350 * brightness), 1.15);
  const breathGain = b.env(peak * 0.1, 0.14, 0.5, time, Math.max(0.08, duration - 0.68));
  b.chain(breath, breathBand, breathGain);
}

/**
 * Taiko family. `don` is the big low drum, `ka` the rim, `tsu` a mid tom and
 * `shime` a tight high drum. Velocity 0..1 scales all layers.
 */
export function taiko(b: VoiceBuilder, kind: TaikoKind, time: number, velocity: number): void {
  const v = clamp(velocity, 0.02, 1.2);
  if (kind === 'don') {
    const body = b.osc('sine', b.hz(140), 0.5);
    b.sweep(body.frequency, b.hz(140), b.hz(51), time, 0.24);
    const bodyGain = b.env(0.34 * v, 0.002, 0.44, time);
    b.chain(body, bodyGain);

    const sub = b.osc('sine', b.hz(69), 0.42);
    b.sweep(sub.frequency, b.hz(69), b.hz(43), time, 0.3);
    const subGain = b.env(0.16 * v, 0.003, 0.34, time);
    b.chain(sub, subGain);

    const skin = b.noise(0.09, time, 1);
    const skinFilter = b.filter('lowpass', b.hz(760), 0.9);
    const skinGain = b.env(0.11 * v, 0.001, 0.085, time);
    b.chain(skin, skinFilter, skinGain);
    return;
  }

  if (kind === 'ka') {
    const rim = b.noise(0.05, time, 1.35);
    const rimFilter = b.filter('bandpass', b.hz(2650), 2.1);
    const rimGain = b.env(0.13 * v, 0.001, 0.055, time);
    b.chain(rim, rimFilter, rimGain);
    const click = b.osc('sine', b.hz(880), 0.06);
    b.sweep(click.frequency, b.hz(880), b.hz(660), time, 0.05);
    const clickGain = b.env(0.07 * v, 0.001, 0.05, time);
    b.chain(click, clickGain);
    return;
  }

  if (kind === 'tsu') {
    const body = b.osc('sine', b.hz(238), 0.24);
    b.sweep(body.frequency, b.hz(238), b.hz(118), time, 0.18);
    const bodyGain = b.env(0.18 * v, 0.002, 0.2, time);
    b.chain(body, bodyGain);
    const cloth = b.noise(0.06, time, 1.1);
    const clothFilter = b.filter('bandpass', b.hz(1400), 1.4);
    const clothGain = b.env(0.07 * v, 0.001, 0.06, time);
    b.chain(cloth, clothFilter, clothGain);
    return;
  }

  // shime
  const tight = b.noise(0.035, time, 1.6);
  const tightFilter = b.filter('highpass', b.hz(3800), 1);
  const tightGain = b.env(0.09 * v, 0.001, 0.04, time);
  b.chain(tight, tightFilter, tightGain);
  const snap = b.osc('sine', b.hz(1250), 0.05);
  b.sweep(snap.frequency, b.hz(1250), b.hz(940), time, 0.04);
  const snapGain = b.env(0.06 * v, 0.001, 0.04, time);
  b.chain(snap, snapGain);
}

/** Soft woven shaker, used sparingly at high intensity. */
export function shaker(b: VoiceBuilder, time: number, velocity: number): void {
  const noise = b.noise(0.055, time, 1.5);
  const filter = b.filter('bandpass', b.hz(6800), 0.9);
  const gain = b.env(0.06 * clamp(velocity, 0.05, 1), 0.001, 0.05, time);
  b.chain(noise, filter, gain);
}

/**
 * Temple singing bowl. Inharmonic partials with long independent decays give
 * the metallic shimmer that defines the shrine's air.
 */
export function bowl(b: VoiceBuilder, midi: number, time: number, velocity: number): void {
  const base = b.midi(midi);
  const ratios = [1, 2.01, 2.98, 4.13, 5.43] as const;
  const decays = [4.2, 3.4, 2.8, 2.2, 1.7] as const;
  const levels = [1, 0.38, 0.24, 0.12, 0.07] as const;
  const v = clamp(velocity, 0.02, 1);
  for (let i = 0; i < ratios.length; i++) {
    const osc = b.osc('sine', base * ratios[i], decays[i], time, (i % 2 === 0 ? 1 : -1) * (1 + i));
    const gain = b.env(0.055 * v * levels[i], 0.004, decays[i], time);
    b.chain(osc, gain);
  }
  const strike = b.noise(0.03, time, 1.4);
  const strikeFilter = b.filter('bandpass', base * 4, 2.2);
  const strikeGain = b.env(0.05 * v, 0.001, 0.04, time);
  b.chain(strike, strikeFilter, strikeGain);
}

/** Warm choir-like pad note with a slow swell. */
export function choirNote(
  b: VoiceBuilder,
  midi: number,
  time: number,
  hold: number,
  release: number,
  peak: number,
): void {
  const frequency = b.midi(midi);
  const life = hold + release + 0.1;
  const left = b.osc('sawtooth', frequency, life, time, -7);
  const right = b.osc('sawtooth', frequency, life, time, 8);
  const lowpass = b.filter('lowpass', b.hz(1150), 0.65);
  const formant = b.filter('bandpass', b.hz(820), 2.4);
  const envelope = b.env(peak, Math.max(0.4, hold * 0.35), release, time, hold * 0.5);
  b.chain(left, lowpass, formant, envelope);
  right.connect(lowpass);

  // A hushed upper harmonic keeps the vowel from sounding like a synth saw.
  const airy = b.osc('sine', frequency * 2, life, time, 3);
  const airyGain = b.gain(0.12);
  b.chain(airy, airyGain, formant);
}

/** Round analogue-style pad voice (root/fifth/colour tones). */
export function padNote(
  b: VoiceBuilder,
  midi: number,
  time: number,
  hold: number,
  release: number,
  peak: number,
): void {
  const frequency = b.midi(midi);
  const life = hold + release + 0.1;
  const left = b.osc('sawtooth', frequency, life, time, -6);
  const right = b.osc('sawtooth', frequency, life, time, 7);
  const lowpass = b.filter('lowpass', b.hz(680), 0.8);
  b.sweep(lowpass.frequency, b.hz(520), b.hz(980), time, Math.min(1.2, hold));
  // A soft vowel resonance keeps the pad from reading as a plain synth saw.
  const formant = b.filter('peaking', b.hz(780), 1.1, 5);
  const envelope = b.env(peak, Math.min(1.1, hold * 0.4), release, time, hold * 0.4);
  b.chain(left, lowpass, formant, envelope);
  right.connect(lowpass);
}

/** Sub drone with a slow beat between two detuned voices. */
export function droneNote(b: VoiceBuilder, midi: number, time: number, hold: number, release: number, peak: number): void {
  const frequency = b.midi(midi);
  const life = hold + release + 0.1;
  const a = b.osc('sine', frequency, life, time, 0);
  const beat = b.osc('sine', frequency, life, time, 4.5);
  const envelope = b.env(peak, Math.min(1.6, hold * 0.35), release, time, hold * 0.35);
  b.chain(a, envelope);
  beat.connect(envelope);
}

/** Low plucked bass pulse; the pitch dip makes it read as a struck skin. */
export function bassPulse(b: VoiceBuilder, midi: number, time: number, velocity: number): void {
  const frequency = b.midi(midi);
  const v = clamp(velocity, 0.02, 1);
  const body = b.osc('sine', frequency, 0.5);
  b.sweep(body.frequency, frequency * 1.02, frequency * 0.985, time, 0.12);
  const bodyGain = b.env(0.24 * v, 0.004, 0.3, time);
  b.chain(body, bodyGain);

  const pluckTone = b.osc('triangle', frequency * 2, 0.26);
  const pluckFilter = b.filter('lowpass', b.hz(480), 1);
  const pluckGain = b.env(0.06 * v, 0.003, 0.18, time);
  b.chain(pluckTone, pluckFilter, pluckGain);

  const click = b.noise(0.014, time, 1);
  const clickFilter = b.filter('bandpass', b.hz(1100), 1.8);
  const clickGain = b.env(0.025 * v, 0.001, 0.018, time);
  b.chain(click, clickFilter, clickGain);
}

/** Low shrine horn for cinematic mode. */
export function hornNote(b: VoiceBuilder, midi: number, time: number, hold: number, release: number, peak: number): void {
  const frequency = b.midi(midi);
  const life = hold + release + 0.1;
  const left = b.osc('sawtooth', frequency, life, time, -4);
  const right = b.osc('sawtooth', frequency, life, time, 5);
  const lowpass = b.filter('lowpass', b.hz(230), 0.7);
  const envelope = b.env(peak, Math.min(1.6, hold * 0.5), release, time, hold * 0.35);
  b.chain(left, lowpass, envelope);
  right.connect(lowpass);
}

/** Very quiet moving-air bed, scheduled per phrase so it stops with the music. */
export function airSwell(b: VoiceBuilder, time: number, duration: number, peak: number): void {
  const noise = b.noise(duration, time, 0.65);
  const filter = b.filter('bandpass', b.hz(720), 0.55);
  b.sweep(filter.frequency, b.hz(520), b.hz(1050), time, duration * 0.6);
  const gain = b.env(peak, duration * 0.35, duration * 0.35, time, duration * 0.2);
  b.chain(noise, filter, gain);
}
