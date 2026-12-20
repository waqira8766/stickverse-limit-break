/**
 * AudioEngine — zero-asset, zero-network WebAudio for Stickverse: Limit Break.
 *
 * The context is created only from `init()`/`resume()` (i.e. a user gesture),
 * never at construction and never before interaction. All sound is synthesized
 * locally: no files, no fetch, no sample playback, no copyrighted music.
 */

import type { Announcement, EventBus } from '../core/Events';
import { ARENA } from '../core/constants';
import type { GameSettings } from '../core/Settings';
import { clamp, clamp01, createNoiseBuffer, createReverbImpulse, createWaveBank, VoiceBuilder, type WaveBank } from './dsp';
import { MusicDirector, type MusicMode } from './MusicDirector';
import { resolveSfx, type SfxDefinition } from './SfxLibrary';

interface AudioGraph {
  readonly ctx: AudioContext;
  readonly master: GainNode;
  readonly highpass: BiquadFilterNode;
  readonly compressor: DynamicsCompressorNode;
  readonly limiter: DynamicsCompressorNode;
  readonly sfx: GainNode;
  readonly sfxSend: GainNode;
  readonly musicVolume: GainNode;
  readonly musicTone: BiquadFilterNode;
  readonly convolver: ConvolverNode;
  readonly reverbReturn: GainNode;
  readonly noise: AudioBuffer;
  readonly waves: WaveBank;
}

interface BusAttachment {
  readonly bus: EventBus;
  readonly detach: () => void;
}

type AudioContextConstructor = new (options?: AudioContextOptions) => AudioContext;
interface WebkitWindow extends Window {
  webkitAudioContext?: AudioContextConstructor;
}

const MAX_SFX_VOICES = 30;

/** Same-event cues from Battle's `hit` event and its explicit `sfx` call. */
const HIT_BY_IMPACT: Readonly<Record<string, string>> = Object.freeze({
  heavy: 'hit_heavy',
  slam: 'hit_slam',
  energy: 'hit_energy',
  void: 'hit_void',
  ultimate: 'cinematic_hit',
  parry: 'parry',
  fist: 'hit_light',
  kick: 'hit_light',
  slash: 'hit_light',
});

export class AudioEngine {
  private masterVolume: number;
  private sfxVolume: number;
  private musicVolume: number;

  private ctx: AudioContext | null = null;
  private graph: AudioGraph | null = null;
  private music: MusicDirector | null = null;
  private initPromise: Promise<void> | null = null;
  private disposed = false;

  private pendingMusic: MusicMode | null = null;
  private intensity = 0.4;
  private paused = false;

  private readonly lastFamilyAt = new Map<string, number>();
  private readonly lastIdAt = new Map<string, number>();
  private readonly warnedIds = new Set<string>();
  private readonly failedIds = new Set<string>();
  private activeVoiceEnds: number[] = [];
  private chargeGain: GainNode | null = null;
  private chargeTicks = 0;
  private busAttachments: BusAttachment[] = [];

  constructor(settings: GameSettings) {
    this.masterVolume = clamp01(settings.masterVolume);
    this.sfxVolume = clamp01(settings.sfxVolume);
    this.musicVolume = clamp01(settings.musicVolume);
  }

  /** Create the AudioContext. Call from a click/tap/keydown handler. */
  init(): Promise<void> {
    if (this.disposed) return Promise.resolve();
    if (this.ctx && this.ctx.state !== 'closed') return this.resume();
    if (this.initPromise) return this.initPromise;
    const promise = this.createContext();
    this.initPromise = promise;
    void promise.finally(() => {
      if (this.initPromise === promise) this.initPromise = null;
    });
    return promise;
  }

  /** Resume a suspended context (browser policy, tab switch, menu pause). */
  async resume(): Promise<void> {
    if (this.disposed) return;
    if (!this.ctx) {
      await this.init();
      return;
    }
    if (this.ctx.state === 'closed') return;
    if (this.ctx.state === 'suspended') {
      try {
        await this.ctx.resume();
      } catch {
        // Still blocked; the next real gesture can try again.
      }
    }
    if (this.pendingMusic && this.music) {
      const mode = this.pendingMusic;
      this.pendingMusic = null;
      this.music.start(mode);
    }
  }

  suspend(): void {
    if (this.disposed || !this.ctx || this.ctx.state !== 'running') return;
    void this.ctx.suspend().catch(() => {
      // Ignore; resume() will retry on the next gesture.
    });
  }

  setVolumes(master: number, sfx: number, music: number): void {
    if (this.disposed) return;
    this.masterVolume = clamp01(master);
    this.sfxVolume = clamp01(sfx);
    this.musicVolume = clamp01(music);
    this.applyVolumes(false);
  }

  /** 0 = sparse shrine atmosphere, 1 = full taiko/lead/choir battle. */
  setIntensity(value: number): void {
    this.intensity = clamp01(value);
    this.music?.setIntensity(this.intensity);
  }

  startMusic(mode: MusicMode): void {
    if (this.disposed) return;
    if (!this.ctx || !this.music || this.ctx.state === 'closed') {
      this.pendingMusic = mode;
      return;
    }
    this.music.start(mode);
  }

  stopMusic(fadeSeconds = 0.8): void {
    if (this.disposed) return;
    this.pendingMusic = null;
    this.music?.stop(clamp(fadeSeconds, 0, 10));
  }

  /** Play one synthesized cue. Unknown ids resolve to a safe fallback. */
  playSfx(id: string, opts: { volume?: number; pitch?: number; pan?: number } = {}): void {
    if (this.disposed) return;
    const ctx = this.ctx;
    const graph = this.graph;
    if (!ctx || !graph || ctx.state === 'closed') return;

    try {
      const resolved = resolveSfx(id);
      if (resolved.id === 'charge_stop') {
        this.chargeTicks = 0;
        this.stopCharge(0.14);
        return;
      }
      const def: SfxDefinition = resolved.definition;
      const volume = clamp(opts.volume ?? 1, 0, 1.5);
      if (volume <= 0) return;

      const now = ctx.currentTime;
      this.activeVoiceEnds = this.activeVoiceEnds.filter((end) => end > now);
      if (this.activeVoiceEnds.length >= MAX_SFX_VOICES) return;

      // Exact-id window catches a manual playSfx plus the same EventBus cue in
      // one frame; the family window catches semantic duplicates such as a
      // `hit` event and the Battle layer's explicit `hit_light` sfx.
      const lastId = this.lastIdAt.get(resolved.id) ?? -Infinity;
      if ((now - lastId) * 1000 < 12) return;
      const lastFamily = this.lastFamilyAt.get(def.family) ?? -Infinity;
      if ((now - lastFamily) * 1000 < def.dedupeMs) return;
      this.lastIdAt.set(resolved.id, now);
      this.lastFamilyAt.set(def.family, now);

      if (resolved.unknown && !this.warnedIds.has(id)) {
        this.warnedIds.add(id);
        console.warn(`[AudioEngine] Unknown sfx id "${id}" — using "${resolved.id}".`);
      }

      const pitch = clamp(opts.pitch ?? 1, 0.5, 2);
      const pan = clamp(opts.pan ?? 0, -1, 1);
      const start = now + 0.004;

      if (resolved.id === 'charge_start') this.stopCharge(0.05);

      const voiceGain = ctx.createGain();
      voiceGain.gain.value = volume;
      const panner = ctx.createStereoPanner();
      panner.pan.value = pan;
      voiceGain.connect(panner);
      panner.connect(graph.sfx);

      // Reverb is fed after the panner so the wet image follows the dry side.
      const send = ctx.createGain();
      send.gain.value = clamp01(def.reverb) * 0.9;
      panner.connect(send);
      send.connect(graph.sfxSend);

      const builder = new VoiceBuilder(ctx, voiceGain, graph.waves, graph.noise, start, pitch);
      def.render(builder);
      builder.finish(() => {
        try {
          voiceGain.disconnect();
          panner.disconnect();
          send.disconnect();
        } catch {
          // Context already closed.
        }
        if (this.chargeGain === voiceGain) this.chargeGain = null;
      });

      this.activeVoiceEnds.push(start + def.duration);
      if (resolved.id === 'charge_start') {
        this.chargeGain = voiceGain;
        this.chargeTicks = 0;
      }
    } catch (error) {
      const key = `${id}`;
      if (!this.failedIds.has(key)) {
        this.failedIds.add(key);
        console.warn(`[AudioEngine] Failed to play sfx "${id}".`, error);
      }
    }
  }

  /**
   * Pause ducking for music and the charge bed. SFX stay live so menus and
   * settings previews remain audible. Does not suspend the AudioContext.
   */
  setPaused(paused: boolean): void {
    if (this.disposed) return;
    this.paused = paused;
    this.music?.setPaused(paused);
    if (paused) this.stopCharge(0.12);
  }

  /**
   * Listen to gameplay events and translate them into cues. Returns a detach
   * function. Semantic families collapse cues that a Game layer also plays
   * manually (for example `hit` + `sfx: hit_light` in the same frame).
   */
  attach(bus: EventBus): () => void {
    if (this.disposed) return () => undefined;
    const existing = this.busAttachments.find((a) => a.bus === bus);
    if (existing) return existing.detach;

    const offs: Array<() => void> = [];
    const off = (fn: () => void): void => {
      offs.push(fn);
    };

    off(
      bus.on('sfx', (event) => {
        this.playSfx(event.id, { volume: event.volume, pitch: event.pitch });
      }),
    );

    // Charge holds have no stop event. chargeStart opens the swell and every
    // second chargeTick keeps the pulse alive; Battle emits a tick every 8 frames.
    off(
      bus.on('fighterEvent', (event) => {
        if (event.type === 'chargeStart') {
          this.chargeTicks = 0;
          this.playSfx('charge_start', {
            volume: 0.55,
            pan: event.side === 'left' ? -0.18 : 0.18,
          });
        } else if (event.type === 'chargeTick') {
          this.chargeTicks++;
          // Battle ticks every 8 frames; every second tick gives a ~0.27 s
          // pulse that carries a long hold without turning into a Geiger counter.
          if (this.chargeTicks % 2 === 0) {
            this.playSfx('charge_tick', {
              volume: 0.45,
              pitch: 0.9 + Math.min(0.5, this.chargeTicks * 0.018),
              pan: event.side === 'left' ? -0.18 : 0.18,
            });
          }
        } else if (event.type === 'transformEnd') {
          this.playSfx('transform_end', { volume: 0.9, pan: event.side === 'left' ? -0.22 : 0.22 });
        } else if (event.type === 'formEnd') {
          this.playSfx('form_end', { volume: 0.85, pan: event.side === 'left' ? -0.2 : 0.2 });
        }
      }),
    );

    off(
      bus.on('hit', (event) => {
        const id = HIT_BY_IMPACT[event.impact] ?? 'hit_light';
        const volume = clamp(0.65 + event.damage / 260, 0.55, 1.1);
        const pitch = 1 - Math.min(0.05, event.combo * 0.0025);
        this.playSfx(id, { volume, pitch, pan: this.panForX(event.point.x) });
      }),
    );

    off(
      bus.on('block', (event) => {
        this.playSfx('block', { volume: 0.7, pan: this.panForX(event.point.x) });
      }),
    );

    off(
      bus.on('parry', (event) => {
        const isCounter = event.rawDamage === 0 && event.critical;
        this.playSfx(isCounter ? 'counter' : 'parry', {
          volume: 1,
          pan: this.panForX(event.point.x),
        });
      }),
    );

    off(
      bus.on('announce', (event) => {
        this.handleAnnouncement(event);
      }),
    );

    off(
      bus.on('ultimateStart', (event) => {
        const pitch = event.fighterId === 'shiro' ? 0.92 : 1;
        this.playSfx('ultimate_start', { volume: 1, pitch, pan: event.side === 'left' ? -0.2 : 0.2 });
      }),
    );

    off(
      bus.on('combo', (event) => {
        if (event.hits >= 5 && event.hits % 5 === 0) {
          this.playSfx('combo_accent', {
            volume: 0.12,
            pitch: 0.94 + Math.min(0.35, event.hits * 0.012),
          });
        }
      }),
    );

    off(
      bus.on('transform', (event) => {
        const pitch = event.fighterId === 'shiro' ? 0.93 : 1.02;
        this.playSfx('transform', { volume: 1, pitch, pan: event.side === 'left' ? -0.22 : 0.22 });
      }),
    );

    off(
      bus.on('ultimateEnd', (event) => {
        this.playSfx('ultimate_finish', { volume: 1.1, pan: event.side === 'left' ? -0.2 : 0.2 });
      }),
    );

    const detach = (): void => {
      for (const fn of offs) {
        try {
          fn();
        } catch {
          // EventBus unsubscription must not throw.
        }
      }
      const index = this.busAttachments.findIndex((a) => a.detach === detach);
      if (index >= 0) this.busAttachments.splice(index, 1);
    };
    this.busAttachments.push({ bus, detach });
    return detach;
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;

    for (const attachment of [...this.busAttachments]) attachment.detach();
    this.busAttachments = [];

    this.stopCharge(0.03);
    this.music?.dispose();
    this.music = null;
    this.pendingMusic = null;

    const graph = this.graph;
    this.graph = null;
    if (graph) {
      for (const node of [
        graph.master,
        graph.highpass,
        graph.compressor,
        graph.limiter,
        graph.sfx,
        graph.sfxSend,
        graph.musicVolume,
        graph.musicTone,
        graph.convolver,
        graph.reverbReturn,
      ]) {
        try {
          node.disconnect();
        } catch {
          // Already detached.
        }
      }
    }

    const ctx = this.ctx;
    this.ctx = null;
    this.activeVoiceEnds = [];
    this.chargeTicks = 0;
    this.lastFamilyAt.clear();
    this.lastIdAt.clear();
    if (ctx && ctx.state !== 'closed') {
      void ctx.close().catch(() => {
        // Closing is best-effort.
      });
    }
  }

  private async createContext(): Promise<void> {
    if (typeof window === 'undefined') return;
    const Ctor: AudioContextConstructor | undefined =
      window.AudioContext ?? (window as WebkitWindow).webkitAudioContext;
    if (!Ctor) {
      console.warn('[AudioEngine] WebAudio is unavailable in this browser.');
      return;
    }

    let ctx: AudioContext;
    try {
      ctx = new Ctor({ latencyHint: 'interactive' });
    } catch (error) {
      console.warn('[AudioEngine] Could not create an AudioContext.', error);
      return;
    }

    this.ctx = ctx;
    try {
      this.buildGraph(ctx);
    } catch (error) {
      console.warn('[AudioEngine] Could not build the audio graph.', error);
      this.ctx = null;
      try {
        void ctx.close();
      } catch {
        // Ignore.
      }
      return;
    }

    this.applyVolumes(true);
    this.music?.setIntensity(this.intensity);
    this.music?.setPaused(this.paused);

    if (ctx.state !== 'running') {
      try {
        await ctx.resume();
      } catch {
        // Autoplay policy: the next gesture calls resume().
      }
    }

    if (this.disposed) {
      try {
        void ctx.close();
      } catch {
        // Ignore.
      }
      return;
    }

    if (this.pendingMusic && this.music) {
      const mode = this.pendingMusic;
      this.pendingMusic = null;
      this.music.start(mode);
    }
  }

  private buildGraph(ctx: AudioContext): void {
    const noise = createNoiseBuffer(ctx, 2);
    const waves = createWaveBank(ctx);

    const master = ctx.createGain();
    const highpass = ctx.createBiquadFilter();
    highpass.type = 'highpass';
    highpass.frequency.value = 22;
    highpass.Q.value = 0.4;

    const compressor = ctx.createDynamicsCompressor();
    compressor.threshold.value = -16;
    compressor.knee.value = 20;
    compressor.ratio.value = 2.4;
    compressor.attack.value = 0.007;
    compressor.release.value = 0.28;

    const limiter = ctx.createDynamicsCompressor();
    limiter.threshold.value = -3;
    limiter.knee.value = 0;
    limiter.ratio.value = 16;
    limiter.attack.value = 0.002;
    limiter.release.value = 0.1;

    master.connect(highpass);
    highpass.connect(compressor);
    compressor.connect(limiter);
    limiter.connect(ctx.destination);

    const sfx = ctx.createGain();
    sfx.connect(master);

    const musicVolume = ctx.createGain();
    const musicTone = ctx.createBiquadFilter();
    musicTone.type = 'lowpass';
    musicTone.frequency.value = 9600;
    musicTone.Q.value = 0.4;
    musicVolume.connect(musicTone);
    musicTone.connect(master);

    const convolver = ctx.createConvolver();
    convolver.buffer = createReverbImpulse(ctx, { seconds: 3.2, decay: 2.4, damping: 0.45 });
    convolver.normalize = true;
    const reverbReturn = ctx.createGain();
    reverbReturn.gain.value = 0.85;
    convolver.connect(reverbReturn);
    reverbReturn.connect(master);

    const sfxSend = ctx.createGain();
    sfxSend.gain.value = 0.5;
    sfxSend.connect(convolver);

    this.graph = {
      ctx,
      master,
      highpass,
      compressor,
      limiter,
      sfx,
      sfxSend,
      musicVolume,
      musicTone,
      convolver,
      reverbReturn,
      noise,
      waves,
    };

    this.music?.dispose();
    this.music = new MusicDirector(ctx, musicVolume, convolver, noise, waves, this.intensity);
  }

  private applyVolumes(immediate: boolean): void {
    const graph = this.graph;
    if (!graph) return;
    const now = graph.ctx.currentTime;
    const apply = (param: AudioParam, volume: number): void => {
      const target = Math.pow(clamp01(volume), 1.3);
      param.cancelScheduledValues(now);
      if (immediate) {
        param.value = target;
        return;
      }
      param.setValueAtTime(param.value, now);
      param.linearRampToValueAtTime(target, now + 0.06);
    };
    apply(graph.master.gain, this.masterVolume);
    apply(graph.sfx.gain, this.sfxVolume);
    apply(graph.musicVolume.gain, this.musicVolume);
  }

  private stopCharge(fade = 0.15): void {
    const ctx = this.ctx;
    const gain = this.chargeGain;
    this.chargeGain = null;
    if (!ctx || !gain) return;
    const now = ctx.currentTime;
    const param = gain.gain;
    const current = Math.max(0, param.value);
    param.cancelScheduledValues(now);
    param.setValueAtTime(current, now);
    param.linearRampToValueAtTime(0, now + Math.max(0.01, fade));
  }

  private panForX(x: number): number {
    return clamp(x / ARENA.maxX, -0.78, 0.78);
  }

  private handleAnnouncement(announcement: Announcement): void {
    const text = announcement.text.trim().toUpperCase();
    if (text === 'FIGHT!') {
      this.playSfx('fight_call', { volume: 1 });
    } else if (text === 'K.O.' || text === 'DOUBLE K.O.') {
      this.playSfx('ko_call', { volume: 1.1 });
    } else if (text === 'GUARD BREAK') {
      this.playSfx('guard_break', { volume: 0.9 });
    }
  }
}
