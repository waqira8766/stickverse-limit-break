import { BlendFunction, Effect } from 'postprocessing';
import {
  Color,
  Uniform,
  Vector2,
  Vector3,
  Vector4,
  type Camera,
  type WebGLRenderer,
  type WebGLRenderTarget,
} from 'three';
import type { EventBus } from '../core/Events';
import type { QualityPreset } from '../core/Settings';
import { clamp, damp } from '../core/math';

/**
 * Art-directed screen effect for Stickverse.
 *
 * This is deliberately not a generic bloom/glow pass. It draws crisp anime
 * language: a one-to-three frame impact invert, radial ink speed lines, hard
 * lens punches around impact points, letterbox bars for cinematics, a
 * domain/void colour grade and a restrained film grain.
 *
 * Add it to a pmndrs EffectComposer:
 *   const effect = new AnimeScreenEffect(bus, camera);
 *   composer.addPass(new EffectPass(camera, effect));
 *
 * Every timer is presentation-only. No combat state is read or written.
 */

export interface AnimeScreenConfig {
  /** Multiplier on impact flashes (0 disables). */
  flash: number;
  /** Multiplier on inverted impact frames. */
  invert: number;
  /** Multiplier on radial speed line opacity. */
  speedlines: number;
  /** Maximum letterbox bar height as a fraction of screen height, per side. */
  letterboxMax: number;
  /** Multiplier on impact lens distortion. */
  distortion: number;
  /** Multiplier on the domain/void colour grade. */
  domain: number;
  /** Film grain gain. The active quality preset must also enable grain. */
  grain: number;
  /** Vignette gain. */
  vignette: number;
  /** Chromatic separation on impact. */
  chromatic: number;
  /** Micro screen shake gain. Camera shake is handled separately by FightCamera. */
  shake: number;
}

export const DEFAULT_ANIME_SCREEN_CONFIG: AnimeScreenConfig = {
  flash: 1,
  invert: 1,
  speedlines: 1,
  letterboxMax: 0.22,
  distortion: 1,
  domain: 1,
  grain: 1,
  vignette: 1,
  chromatic: 1,
  shake: 1,
};

interface ImpactPoint {
  x: number;
  y: number;
  baseStrength: number;
  radius: number;
  age: number;
  life: number;
}

const MAX_IMPACTS = 4;

const SCREEN_FRAGMENT = /* glsl */ `
uniform vec2 uResolution;
uniform float uTime;
uniform vec3 uFlashColor;
uniform float uFlash;
uniform float uInvert;
uniform float uSpeedlines;
uniform float uSpeedlineSeed;
uniform float uLetterbox;
uniform vec3 uDomainColor;
uniform float uDomain;
uniform float uGrain;
uniform float uVignette;
uniform float uChroma;
uniform float uShake;
uniform float uQuality;
uniform vec4 uImpact0;
uniform vec4 uImpact1;
uniform vec4 uImpact2;
uniform vec4 uImpact3;

float screenHash(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

// A crisp radial speed-line field. Two angular frequencies are enough to read
// as hand-inked lines without a texture lookup.
float speedlineMask(vec2 p, float r, float seed, float lanes) {
  float ang = atan(p.y, p.x);
  float a = (ang / 6.2831853 + 0.5) * lanes;
  float lane = abs(fract(a) - 0.5);
  float h = screenHash(vec2(floor(a), seed));
  float width = 0.08 + 0.13 * h;
  float line = smoothstep(width, 0.0, lane) * step(0.68, h);
  float radial = smoothstep(0.07, 0.52, r) * (1.0 - smoothstep(0.62, 1.12, r));
  return line * radial;
}

// The lens punch around a hit. Returns a UV offset. Radius is in UV-Y units.
vec2 impactWarp(vec2 uv, vec4 impact, float aspect) {
  if (impact.z <= 0.0001) return vec2(0.0);
  vec2 d = uv - impact.xy;
  d.x *= aspect;
  float r = length(d);
  float lens = exp(-(r * r) / max(impact.w * impact.w, 0.0001));
  float ring = exp(-pow((r - impact.w * 0.72) / max(impact.w * 0.2, 0.0001), 2.0));
  vec2 dir = r > 0.0001 ? vec2(d.x / aspect, d.y) / r : vec2(0.0);
  return dir * (lens * 0.032 + ring * 0.013) * impact.z;
}

void mainImage(const in vec4 inputColor, const in vec2 uv, out vec4 outputColor) {
  float aspect = uResolution.x / max(uResolution.y, 1.0);
  vec2 p = uv - 0.5;
  p.x *= aspect;
  float r = length(p);

  // Micro shake rides on top of the real camera kick. It is intentionally a
  // subpixel-to-2px wobble, never a replacement for FightCamera shake.
  vec2 shakeOffset = vec2(sin(uTime * 91.0), cos(uTime * 77.0)) * uShake * 0.004;
  vec2 warped = uv + shakeOffset;
  warped += impactWarp(warped, uImpact0, aspect);
  warped += impactWarp(warped, uImpact1, aspect);
  warped += impactWarp(warped, uImpact2, aspect);
  warped += impactWarp(warped, uImpact3, aspect);
  warped = clamp(warped, vec2(0.0), vec2(1.0));

  // Use inputColor for the normal path. This effect is composed after bloom
  // and SMAA in the Game's EffectPass, and resampling inputBuffer would throw
  // their output away. Only resample while a lens punch or chroma is active.
  vec3 color = inputColor.rgb;
  vec2 warpOffset = warped - uv;
  bool needsResample = uChroma > 0.001 || dot(warpOffset, warpOffset) > 0.00000001;
  if (needsResample) {
    // Preserve the bloom/SMAA output carried by inputColor and apply only the
    // local difference introduced by the lens warp (and channel offsets).
    vec3 rawCenter = texture2D(inputBuffer, uv).rgb;
    if (uChroma > 0.001) {
      float ca = uChroma * 0.0045;
      vec3 rawR = texture2D(inputBuffer, clamp(warped + vec2(ca, 0.0), 0.0, 1.0)).rgb;
      vec3 rawG = texture2D(inputBuffer, warped).rgb;
      vec3 rawB = texture2D(inputBuffer, clamp(warped - vec2(ca, 0.0), 0.0, 1.0)).rgb;
      color = vec3(
        inputColor.r + rawR.r - rawCenter.r,
        inputColor.g + rawG.g - rawCenter.g,
        inputColor.b + rawB.b - rawCenter.b
      );
    } else {
      vec3 rawWarp = texture2D(inputBuffer, warped).rgb;
      color = inputColor.rgb + (rawWarp - rawCenter);
    }
  }

  // Invert frames are posterised so they read as ink-on-negative rather than
  // a flat photographic invert.
  if (uInvert > 0.001) {
    vec3 inverted = vec3(1.0) - color;
    float invLuma = dot(inverted, vec3(0.299, 0.587, 0.114));
    inverted = mix(inverted, vec3(step(0.5, invLuma)), 0.32);
    color = mix(color, inverted, uInvert);
  }

  color = mix(color, uFlashColor, clamp(uFlash, 0.0, 0.92));

  if (uDomain > 0.001) {
    float luma = dot(color, vec3(0.299, 0.587, 0.114));
    color = mix(vec3(luma), color, 1.0 - uDomain * 0.18);
    color = mix(color, color * uDomainColor * 1.6 + uDomainColor * 0.03, uDomain * 0.55);
  }

  if (uSpeedlines > 0.001) {
    float lines = speedlineMask(p, r, uSpeedlineSeed, 78.0);
    if (uQuality > 0.5) {
      lines = max(lines, speedlineMask(p, r, uSpeedlineSeed + 19.0, 43.0) * 0.65);
    }
    vec3 lineColor = mix(vec3(1.0), uDomainColor * 1.6, uDomain * 0.4);
    color = mix(color, lineColor, clamp(lines * uSpeedlines * 0.85, 0.0, 0.9));
  }

  float vig = smoothstep(0.32, 0.92, r);
  color *= 1.0 - uVignette * vig * vig;

  if (uGrain > 0.0001) {
    float g = screenHash(uv * uResolution + fract(uTime) * 71.3) - 0.5;
    float luma = dot(color, vec3(0.299, 0.587, 0.114));
    color += g * uGrain * (1.0 - luma * 0.6);
  }

  float bars = 0.0;
  if (uLetterbox > 0.0001) {
    bars = clamp(step(uv.y, uLetterbox) + step(1.0 - uLetterbox, uv.y), 0.0, 1.0);
  }
  color = mix(color, vec3(0.0), bars);

  outputColor = vec4(max(color, vec3(0.0)), inputColor.a);
}
`;

export class AnimeScreenEffect extends Effect {
  private readonly uResolution: Uniform<Vector2>;
  private readonly uTime: Uniform<number>;
  private readonly uFlashColor: Uniform<Color>;
  private readonly uFlash: Uniform<number>;
  private readonly uInvert: Uniform<number>;
  private readonly uSpeedlines: Uniform<number>;
  private readonly uSpeedlineSeed: Uniform<number>;
  private readonly uLetterbox: Uniform<number>;
  private readonly uDomainColor: Uniform<Color>;
  private readonly uDomain: Uniform<number>;
  private readonly uGrain: Uniform<number>;
  private readonly uVignette: Uniform<number>;
  private readonly uChroma: Uniform<number>;
  private readonly uShake: Uniform<number>;
  private readonly uQuality: Uniform<number>;
  private readonly uImpacts: [Uniform<Vector4>, Uniform<Vector4>, Uniform<Vector4>, Uniform<Vector4>];

  private config: AnimeScreenConfig = { ...DEFAULT_ANIME_SCREEN_CONFIG };
  private qualityIndex = 2;
  private qualityGrain = 1;
  private camera: Camera | null = null;
  private sourceBus: EventBus | null = null;
  private busDisposers: Array<() => void> = [];
  private clock = 0;

  private flashPeak = 0;
  private flashTimer = 0;
  private flashDuration = 0;
  private invertPeak = 0;
  private invertTimer = 0;
  private invertDuration = 0;
  private speedlinePeak = 0;
  private speedlineTimer = 0;
  private speedlineDuration = 0;
  private speedlineSeed = 3.17;
  private chromaPulse = 0;
  private shakeAmount = 0;

  private letterboxTarget = 0;
  private letterboxHold = 0;
  private letterboxCurrent = 0;

  private domainTarget = 0;
  private domainHold = 0;
  private domainLocked = false;
  private manualUpdateThisFrame = false;

  private readonly impacts: ImpactPoint[] = Array.from({ length: MAX_IMPACTS }, () => ({
    x: 0.5,
    y: 0.5,
    baseStrength: 0,
    radius: 0.22,
    age: 0,
    life: 0,
  }));

  private readonly tmpPoint = new Vector3();
  private readonly tmpCameraDir = new Vector3();
  private readonly tmpToPoint = new Vector3();

  constructor(bus?: EventBus, camera?: Camera, config: Partial<AnimeScreenConfig> = {}) {
    const uResolution = new Uniform(new Vector2(1920, 1080));
    const uTime = new Uniform(0);
    const uFlashColor = new Uniform(new Color('#ffffff'));
    const uFlash = new Uniform(0);
    const uInvert = new Uniform(0);
    const uSpeedlines = new Uniform(0);
    const uSpeedlineSeed = new Uniform(3.17);
    const uLetterbox = new Uniform(0);
    const uDomainColor = new Uniform(new Color('#6e5cff'));
    const uDomain = new Uniform(0);
    const uGrain = new Uniform(0.01);
    const uVignette = new Uniform(0.16);
    const uChroma = new Uniform(0);
    const uShake = new Uniform(0);
    const uQuality = new Uniform(2);
    const uImpact0 = new Uniform(new Vector4(0.5, 0.5, 0, 0.2));
    const uImpact1 = new Uniform(new Vector4(0.5, 0.5, 0, 0.2));
    const uImpact2 = new Uniform(new Vector4(0.5, 0.5, 0, 0.2));
    const uImpact3 = new Uniform(new Vector4(0.5, 0.5, 0, 0.2));

    super('AnimeScreenEffect', SCREEN_FRAGMENT, {
      blendFunction: BlendFunction.NORMAL,
      uniforms: new Map<string, Uniform>([
        ['uResolution', uResolution],
        ['uTime', uTime],
        ['uFlashColor', uFlashColor],
        ['uFlash', uFlash],
        ['uInvert', uInvert],
        ['uSpeedlines', uSpeedlines],
        ['uSpeedlineSeed', uSpeedlineSeed],
        ['uLetterbox', uLetterbox],
        ['uDomainColor', uDomainColor],
        ['uDomain', uDomain],
        ['uGrain', uGrain],
        ['uVignette', uVignette],
        ['uChroma', uChroma],
        ['uShake', uShake],
        ['uQuality', uQuality],
        ['uImpact0', uImpact0],
        ['uImpact1', uImpact1],
        ['uImpact2', uImpact2],
        ['uImpact3', uImpact3],
      ]),
    });

    this.uResolution = uResolution;
    this.uTime = uTime;
    this.uFlashColor = uFlashColor;
    this.uFlash = uFlash;
    this.uInvert = uInvert;
    this.uSpeedlines = uSpeedlines;
    this.uSpeedlineSeed = uSpeedlineSeed;
    this.uLetterbox = uLetterbox;
    this.uDomainColor = uDomainColor;
    this.uDomain = uDomain;
    this.uGrain = uGrain;
    this.uVignette = uVignette;
    this.uChroma = uChroma;
    this.uShake = uShake;
    this.uQuality = uQuality;
    this.uImpacts = [uImpact0, uImpact1, uImpact2, uImpact3];

    this.config = { ...DEFAULT_ANIME_SCREEN_CONFIG, ...config };
    this.camera = camera ?? null;
    if (bus) this.bindBus(bus);
    this.applyConfig();
  }

  /** Subscribes to the screen-effect events. Rebinding replaces old listeners. */
  bindBus(bus: EventBus): void {
    this.sourceBus = bus;
    for (const dispose of this.busDisposers) dispose();
    this.busDisposers = [
      bus.on('flash', ({ color, opacity, ticks }) => this.flash(color, opacity, ticks)),
      bus.on('impactFrame', ({ strength, invert }) => this.impactFrame(strength, invert)),
      bus.on('speedlines', ({ strength, ticks }) => this.speedlines(strength, ticks)),
      bus.on('letterbox', ({ amount, ticks }) => this.showLetterbox(amount, ticks)),
      bus.on('shake', ({ strength }) => this.kick(strength * 0.5)),
      bus.on('ultimateStart', ({ fighterId }) => {
        const color = fighterId === 'shiro' ? '#a99cff' : '#ffd34d';
        this.setDomain(color, 0.58);
        this.speedlines(0.55, 26);
        this.kick(0.35);
      }),
      bus.on('ultimateEnd', () => this.clearDomain()),
      bus.on('transform', ({ fighterId }) => {
        const color = fighterId === 'shiro' ? '#8f7bff' : '#ffb21f';
        this.flash(color, 0.34, 5);
        this.speedlines(0.38, 18);
        if (!this.domainLocked) this.showDomainPulse(color, 0.34, 1.1);
        this.kick(0.3);
      }),
    ];
  }

  /**
   * EffectPass calls this when (re)initializing the pass. EffectComposer
   * disposal also disposes its effects, which tears down our bus listeners;
   * re-bind them if this effect instance is reused in a rebuilt composer.
   */
  override initialize(renderer: WebGLRenderer, alpha: boolean, frameBufferType: number): void {
    super.initialize(renderer, alpha, frameBufferType);
    if (this.sourceBus && this.busDisposers.length === 0) this.bindBus(this.sourceBus);
  }

  /** Resolution of the composer backbuffer. Called by EffectPass/EffectComposer. */
  setResolution(width: number, height: number): void {
    this.uResolution.value.set(Math.max(1, width), Math.max(1, height));
  }

  override setSize(width: number, height: number): void {
    this.setResolution(width, height);
  }

  setQuality(preset: QualityPreset): void {
    const scale = preset.particleScale;
    this.qualityIndex = scale < 0.5 ? 0 : scale < 0.85 ? 1 : scale < 1.2 ? 2 : 3;
    this.qualityGrain = preset.grain ? 1 : 0;
    this.uQuality.value = this.qualityIndex;
    this.uGrain.value = 0.01 * this.config.grain * this.qualityGrain;
  }

  /** Merge presentation overrides. Safe to call at any time. */
  configure(partial: Partial<AnimeScreenConfig>): void {
    this.config = { ...this.config, ...partial };
    this.applyConfig();
  }

  getConfig(): Readonly<AnimeScreenConfig> {
    return this.config;
  }

  private applyConfig(): void {
    this.uGrain.value = 0.01 * this.config.grain * this.qualityGrain;
    this.uVignette.value = 0.16 * this.config.vignette + this.uDomain.value * 0.12;
  }

  /** One flash of colour. Ticks are simulation ticks at 60 Hz. */
  flash(color: string | Color, opacity = 0.5, ticks = 6): void {
    this.uFlashColor.value.set(color);
    this.flashPeak = Math.max(this.flashPeak * 0.55, clamp(opacity, 0, 1));
    this.flashDuration = Math.max(0.03, ticks / 60);
    this.flashTimer = this.flashDuration;
    if (opacity > 0.45) this.chromaPulse = Math.max(this.chromaPulse, 0.35);
  }

  /**
   * A hard impact frame. With `invert` the whole frame flips to a posterised
   * negative for a few frames; without it, a white-hot frame and a short
   * chromatic punch are used instead.
   */
  impactFrame(strength: number, invert: boolean): void {
    const s = clamp(strength, 0, 1.2);
    if (invert) {
      this.invertPeak = Math.max(this.invertPeak * 0.4, s);
      this.invertDuration = 0.06 + 0.04 * s;
      this.invertTimer = this.invertDuration;
    } else {
      this.flash('#ffffff', 0.2 * s, 2);
    }
    this.chromaPulse = Math.max(this.chromaPulse, 0.55 * s);
    this.kick(0.28 * s);
  }

  /** Radial ink speed lines. Ticks are simulation ticks at 60 Hz. */
  speedlines(strength: number, ticks = 10): void {
    this.speedlinePeak = Math.max(this.speedlinePeak * 0.35, clamp(strength, 0, 1));
    this.speedlineDuration = Math.max(0.05, ticks / 60);
    this.speedlineTimer = this.speedlineDuration;
    this.speedlineSeed = (this.speedlineSeed + 0.6180339) % 17;
  }

  /** amount is 0..1; the configured bar height caps the result. */
  showLetterbox(amount: number, ticks = 30): void {
    const target = clamp(amount, 0, 1) * this.config.letterboxMax;
    this.letterboxTarget = target;
    this.letterboxHold = Math.max(0, ticks / 60);
  }

  /** Micro screen kick. Real camera shake is still owned by FightCamera. */
  kick(strength: number): void {
    this.shakeAmount = Math.min(1.8, this.shakeAmount + clamp(strength, 0, 1) * 0.55);
  }

  /** Locks a domain/void colour grade until clearDomain(). */
  setDomain(color: string | Color, strength = 0.55): void {
    this.uDomainColor.value.set(color);
    this.domainTarget = clamp(strength * this.config.domain, 0, 1);
    this.domainHold = 9999;
    this.domainLocked = true;
  }

  /** Short non-locking colour pulse used by transformations. */
  showDomainPulse(color: string | Color, strength = 0.35, seconds = 1.1): void {
    this.uDomainColor.value.set(color);
    this.domainTarget = clamp(strength * this.config.domain, 0, 1);
    this.domainHold = Math.max(0.05, seconds);
    this.domainLocked = false;
  }

  clearDomain(): void {
    this.domainLocked = false;
    this.domainTarget = 0;
    this.domainHold = 0;
  }

  attachCamera(camera: Camera | null): void {
    this.camera = camera;
  }

  /** Project a world-space impact point and punch the lens there. */
  pulseImpactWorld(point: { x: number; y: number; z: number }, strength: number, radius = 0.22): void {
    const camera = this.camera;
    if (!camera) return;
    camera.updateMatrixWorld();
    this.tmpToPoint.set(point.x, point.y, point.z).sub(camera.position);
    this.tmpCameraDir.set(0, 0, -1).applyQuaternion(camera.quaternion);
    if (this.tmpToPoint.dot(this.tmpCameraDir) <= 0.01) return;
    this.tmpPoint.set(point.x, point.y, point.z).project(camera);
    if (this.tmpPoint.z < -1 || this.tmpPoint.z > 1) return;
    const x = this.tmpPoint.x * 0.5 + 0.5;
    const y = this.tmpPoint.y * 0.5 + 0.5;
    this.pulseImpactScreen(x, y, strength, radius);
  }

  /** Screen-space impact (UV coordinates, origin bottom-left). */
  pulseImpactScreen(x: number, y: number, strength: number, radius = 0.22): void {
    const s = clamp(strength * this.config.distortion, 0, 1.4);
    if (s <= 0.001) return;
    let slot = this.impacts[0];
    let bestScore = Infinity;
    for (const impact of this.impacts) {
      const score = impact.age >= impact.life ? -1 : impact.baseStrength;
      if (score < bestScore) {
        bestScore = score;
        slot = impact;
      }
    }
    slot.x = clamp(x, 0.04, 0.96);
    slot.y = clamp(y, 0.04, 0.96);
    slot.baseStrength = s;
    slot.radius = clamp(radius * (0.75 + s * 0.6), 0.06, 0.45);
    slot.age = 0;
    slot.life = 0.12 + 0.16 * s;
    this.chromaPulse = Math.max(this.chromaPulse, 0.4 * s);
  }

  /**
   * Call once per render frame with wall-clock seconds.
   *
   * `EffectPass` also invokes `update(renderer, inputBuffer, deltaTime)` while
   * composing. The effect advances from that hook when the Game does not call
   * `update(dt)` explicitly, and skips it when the Game already did, so time
   * advances exactly once per presented frame either way.
   */
  override update(renderer: WebGLRenderer, inputBuffer: WebGLRenderTarget, deltaTime?: number): void;
  update(dt: number): void;
  update(rendererOrDt: WebGLRenderer | number, _inputBuffer?: WebGLRenderTarget, _deltaTime?: number): void {
    if (typeof rendererOrDt === 'number') {
      this.manualUpdateThisFrame = true;
      this.advance(rendererOrDt);
      return;
    }
    if (this.manualUpdateThisFrame) {
      this.manualUpdateThisFrame = false;
      return;
    }
    if (typeof _deltaTime === 'number') this.advance(_deltaTime);
  }

  private advance(dt: number): void {
    const step = clamp(dt, 0, 0.1);
    this.clock += step;
    this.uTime.value = this.clock;

    if (this.flashTimer > 0) this.flashTimer = Math.max(0, this.flashTimer - step);
    const flashEnv = this.flashDuration > 0 ? clamp(this.flashTimer / this.flashDuration, 0, 1) : 0;
    this.uFlash.value = this.flashPeak * Math.min(1, flashEnv * 1.8) * this.config.flash;
    if (this.flashTimer <= 0) this.flashPeak = 0;

    if (this.invertTimer > 0) this.invertTimer = Math.max(0, this.invertTimer - step);
    const invertEnv = this.invertDuration > 0 ? clamp(this.invertTimer / this.invertDuration, 0, 1) : 0;
    this.uInvert.value = this.invertPeak * Math.pow(invertEnv, 0.7) * this.config.invert;
    if (this.invertTimer <= 0) this.invertPeak = 0;

    if (this.speedlineTimer > 0) {
      this.speedlineTimer = Math.max(0, this.speedlineTimer - step);
      this.speedlineSeed = (this.speedlineSeed + step * 9.0) % 17;
    }
    const speedEnv = this.speedlineDuration > 0 ? clamp(this.speedlineTimer / this.speedlineDuration, 0, 1) : 0;
    this.uSpeedlines.value = this.speedlinePeak * Math.pow(speedEnv, 0.55) * this.config.speedlines;
    this.uSpeedlineSeed.value = this.speedlineSeed;
    if (this.speedlineTimer <= 0) this.speedlinePeak = 0;

    if (this.letterboxHold > 0) this.letterboxHold = Math.max(0, this.letterboxHold - step);
    else this.letterboxTarget = 0;
    this.letterboxCurrent = damp(this.letterboxCurrent, this.letterboxTarget, this.letterboxHold > 0 ? 20 : 9, step);
    this.uLetterbox.value = this.letterboxCurrent;

    this.shakeAmount *= Math.exp(-7.5 * step);
    this.uShake.value = this.shakeAmount * this.config.shake;

    this.chromaPulse *= Math.exp(-11 * step);
    this.uChroma.value = this.chromaPulse * this.config.chromatic;

    if (this.domainHold > 0) this.domainHold = Math.max(0, this.domainHold - step);
    else if (!this.domainLocked) this.domainTarget = 0;
    this.uDomain.value = damp(this.uDomain.value, this.domainTarget, 4.5, step);
    this.uVignette.value = 0.16 * this.config.vignette + this.uDomain.value * 0.12;

    for (let i = 0; i < MAX_IMPACTS; i++) {
      const impact = this.impacts[i];
      const uniform = this.uImpacts[i];
      if (impact.age < impact.life) impact.age = Math.min(impact.life, impact.age + step);
      const progress = impact.life > 0 ? clamp(impact.age / impact.life, 0, 1) : 1;
      if (progress >= 1 || impact.baseStrength <= 0.0001) {
        uniform.value.set(impact.x, impact.y, 0, impact.radius);
        continue;
      }
      const envelope = Math.pow(1 - progress, 1.5);
      const radius = impact.radius * (0.6 + 0.9 * progress);
      uniform.value.set(impact.x, impact.y, impact.baseStrength * envelope, radius);
    }
  }

  dispose(): void {
    for (const dispose of this.busDisposers) dispose();
    this.busDisposers = [];
    super.dispose();
  }
}
