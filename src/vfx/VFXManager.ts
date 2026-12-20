import { AdditiveBlending, Color, Group, NormalBlending, Vector3, type Scene } from 'three';
import type { Battle } from '../combat/Battle';
import type { EventBus, HitEvent, VfxEvent } from '../core/Events';
import type { QualityPreset } from '../core/Settings';
import type { FighterView } from '../fighters/FighterView';
import type { FormBlueprint } from '../fighters/roster/Shared';
import type { BoneName } from '../animation/types';
import { Rng } from '../core/Rng';
import { clamp } from '../core/math';
import type { AnimeScreenEffect } from './AnimeScreenEffect';
import { AuraLayer } from './AuraLayer';
import { AfterimageLayer } from './AfterimageLayer';
import {
  DecalLayer,
  RingLayer,
  SmearLayer,
  type DecalSpawn,
  type SmearSpawn,
} from './ImpactLayers';
import { ParticlePool } from './ParticlePool';
import { ProjectileLayer, ZoneLayer } from './ProjectileLayer';
import { RibbonTrail } from './RibbonTrail';
import { clampNumber, effectColor, vfxColor } from './common';
import { EMBER_FRAGMENT, INK_FRAGMENT, SPARK_FRAGMENT } from './shaders';

export type { VfxEvent };

interface WorldPoint {
  x: number;
  y: number;
  z: number;
}

interface BurstOptions {
  dirX?: number;
  heavy?: boolean;
  smoke?: boolean;
  decal?: boolean;
  ring?: boolean;
}

/** Per-side classification of the active form's visual traits. Preallocated. */
interface FormProfile {
  /** Draw the additive wing shells (susanoo / wing tags). */
  wings: boolean;
  /** 0 none, 1 small orbiting motes, 2 large slow orbs (godKi / truthOrbs / stand). */
  orbit: 0 | 1 | 2;
  /** Jittered lightning sparks around the torso. */
  crackle: boolean;
  /** Aura shader mode override; -1 keeps the fighter's base mode. */
  mode: number;
}

const CRACKLE_TAGS: ReadonlySet<string> = new Set([
  'lightning',
  'crackle',
  'blueLightning',
  'purpleLightning',
  'crimsonLightning',
]);
const WING_TAGS: ReadonlySet<string> = new Set(['wings', 'wingedArmor', 'susanoo']);

/** Pure tag → profile mapping. Writes into `out`; called only on form change. */
function classifyFormVfx(tags: readonly string[] | undefined, out: FormProfile): void {
  out.wings = false;
  out.orbit = 0;
  out.crackle = false;
  out.mode = -1;
  if (!tags) return;
  for (const tag of tags) {
    if (CRACKLE_TAGS.has(tag)) {
      out.crackle = true;
      out.mode = 2;
    } else if (WING_TAGS.has(tag)) {
      out.wings = true;
    } else if (tag === 'truthOrbs') {
      out.orbit = 2;
    } else if (tag === 'godKi' || tag === 'stand' || tag === 'standAura') {
      out.orbit = out.orbit === 0 ? 1 : out.orbit;
    }
    if ((tag === 'susanoo' || tag === 'stand' || tag === 'standAura') && out.mode < 0) out.mode = 1;
  }
}

/** Shared empty lists so syncing a battleless frame never allocates. */
const EMPTY_PROJECTILES: readonly never[] = [];
const EMPTY_ZONES: readonly never[] = [];

const RIBBON_BONES: readonly BoneName[] = ['handL', 'handR', 'footL', 'footR'];
const KICK_MOVE = /kick|tail|heel|sweep|meteor|skyfall|gravity|rising|hammer|lotus|crescent/i;

/**
 * Stickverse VFX director.
 *
 * Presentation only: this class reads Battle state and EventBus events, never
 * mutates simulation state. It owns every GPU resource it creates and pools all
 * of them so quality changes and rematches do not churn materials.
 *
 * Integration:
 *   const vfx = new VFXManager(scene, bus, quality);
 *   vfx.attachFighters([leftView, rightView]);
 *   vfx.bindScreenEffect(screenEffect);       // optional distortion bridge
 *   // every render frame:
 *   vfx.update(dt, elapsedSeconds, battle);
 *   // leaving the match:
 *   vfx.dispose();
 */
export class VFXManager {
  readonly root = new Group();
  readonly postQuality: { bloom: boolean; postScale: number } = { bloom: true, postScale: 1 };

  private readonly scene: Scene;
  private readonly bus: EventBus;
  private readonly rng = new Rng(0x51c7_1b0a);
  private readonly disposers: Array<() => void> = [];
  private readonly auras: AuraLayer;
  private readonly afterimages: AfterimageLayer;
  private readonly sparks: ParticlePool;
  private readonly ink: ParticlePool;
  private readonly embers: ParticlePool;
  private readonly rings: RingLayer;
  private readonly smears: SmearLayer;
  private readonly decals: DecalLayer;
  private readonly projectiles: ProjectileLayer;
  private readonly zones: ZoneLayer;
  private readonly ribbons: RibbonTrail[][] = [[], []];
  private readonly autoAfterimageTimer: [number, number] = [0, 0];
  private readonly auraEmberTimer: [number, number] = [0, 0];
  private readonly auraPulse: [number, number] = [0, 0];
  // Form-aura bookkeeping. Profiles are mutated in place; blueprints are
  // compared by reference so form transitions cost zero allocations.
  private readonly formKeys: [FormBlueprint | null, FormBlueprint | null] = [null, null];
  private readonly formProfiles: [FormProfile, FormProfile] = [
    { wings: false, orbit: 0, crackle: false, mode: -1 },
    { wings: false, orbit: 0, crackle: false, mode: -1 },
  ];
  private readonly formMoteTimer: [number, number] = [0, 0];
  private readonly formCrackleTimer: [number, number] = [0, 0];
  private readonly tmpPoint = new Vector3();
  private readonly tmpBone = new Vector3();
  private readonly lastImpact = new Vector3();

  private views: [FighterView, FighterView] | null = null;
  private lastBattle: Battle | null = null;
  private screen: AnimeScreenEffect | null = null;
  private quality: QualityPreset;
  private density = 1;
  private auraQuality = 1;
  private time = 0;
  private shakeDustTimer = 0;
  private hasLastImpact = false;
  private disposed = false;

  constructor(scene: Scene, bus: EventBus, quality: QualityPreset) {
    this.scene = scene;
    this.bus = bus;
    this.quality = quality;
    this.root.name = 'vfx-root';
    scene.add(this.root);

    this.sparks = new ParticlePool(this.root, 480, SPARK_FRAGMENT, AdditiveBlending, 7, 'vfx-sparks');
    this.embers = new ParticlePool(this.root, 140, EMBER_FRAGMENT, AdditiveBlending, 7, 'vfx-embers');
    this.ink = new ParticlePool(this.root, 160, INK_FRAGMENT, NormalBlending, 3, 'vfx-ink-smoke');
    this.auras = new AuraLayer(this.root);
    this.afterimages = new AfterimageLayer(this.root);
    this.rings = new RingLayer(this.root, 30);
    this.smears = new SmearLayer(this.root, 22);
    this.decals = new DecalLayer(this.root, 16);
    this.projectiles = new ProjectileLayer(this.root, 8);
    this.zones = new ZoneLayer(this.root, 4);

    for (let side = 0; side < 2; side++) {
      const handWidth = side === 0 ? 0.14 : 0.15;
      this.ribbons[side].push(
        new RibbonTrail(this.root, `vfx-ribbon-${side}-handL`, 14, handWidth, '#ffffff'),
        new RibbonTrail(this.root, `vfx-ribbon-${side}-handR`, 14, handWidth, '#ffffff'),
        new RibbonTrail(this.root, `vfx-ribbon-${side}-footL`, 14, handWidth * 1.35, '#ffffff'),
        new RibbonTrail(this.root, `vfx-ribbon-${side}-footR`, 14, handWidth * 1.35, '#ffffff'),
      );
    }

    this.bindEvents(bus);
    this.applyQuality(quality);
  }

  /** Bind or unbind the two fighter views. Does not own or dispose the views. */
  attachFighters(views: [FighterView, FighterView] | null): void {
    if (this.disposed) return;
    this.views = views;
    for (let side = 0; side < 2; side++) {
      const view = views?.[side] ?? null;
      if (view) {
        const auraColor = vfxColor(view.definition.style.aura, '#ffd34d');
        this.auras.bind(side, auraColor, view.definition.id === 'shiro' ? 1 : 0, view.definition.style.scale);
        const energy = vfxColor(view.definition.style.energy, '#ffffff');
        for (const ribbon of this.ribbons[side]) ribbon.setColor(energy);
      } else {
        this.auras.hide(side);
        for (const ribbon of this.ribbons[side]) ribbon.clear();
      }
    }
    // bind() repaints materials with the base aura; force form re-detection on
    // the next update so a re-attached mid-form fighter gets its repaint back.
    for (let side = 0; side < 2; side++) {
      this.formKeys[side] = null;
      this.formProfiles[side].wings = false;
      this.formProfiles[side].orbit = 0;
      this.formProfiles[side].crackle = false;
      this.formProfiles[side].mode = -1;
      this.auras.clearForm(side);
      this.auras.hideWings(side);
    }
    this.afterimages.clear();
  }

  /** Optional bridge so impact points can punch the postprocessing lens. */
  bindScreenEffect(effect: AnimeScreenEffect | null): void {
    if (this.disposed) return;
    this.screen = effect;
    if (effect) effect.setQuality(this.quality);
  }

  setQuality(quality: QualityPreset): void {
    if (this.disposed) return;
    this.applyQuality(quality);
  }

  private applyQuality(quality: QualityPreset): void {
    this.quality = quality;
    this.density = clampNumber(quality.particleScale, 0.35, 1.4);
    this.sparks.setBudget(Math.min(480, Math.round(400 * this.density)));
    this.ink.setBudget(Math.min(160, Math.round(130 * this.density)));
    this.embers.setBudget(Math.min(140, Math.round(100 * this.density)));
    this.afterimages.setMaxSlots(this.density < 0.5 ? 3 : this.density < 0.85 ? 5 : this.density < 1.2 ? 9 : 14);
    this.auraQuality = this.density < 0.5 ? 0.82 : 1;
    this.postQuality.bloom = quality.bloom;
    this.postQuality.postScale = quality.postScale;
    this.screen?.setQuality(quality);
  }

  /**
   * Called once per render frame, not per simulation tick. `elapsed` is the
   * renderer's elapsed seconds; VFX narration is allowed to continue through
   * hitstop, so this method ignores battle.hitstopTicks.
   */
  update(dt: number, elapsed: number, battle: Battle | null): void {
    if (this.disposed) return;
    const step = clampNumber(Number.isFinite(dt) ? dt : 0, 0, 0.05);
    this.time += step;
    this.lastBattle = battle;
    void elapsed;

    for (let side = 0; side < 2; side++) {
      const view = this.views?.[side] ?? null;
      this.updateAura(side, view, battle, step);
      this.updateRibbons(side, view, battle, step);
      this.updateAutoAfterimages(side, view, battle, step);
    }

    this.afterimages.update(step, this.time);
    this.sparks.update(step);
    this.embers.update(step);
    this.ink.update(step);
    this.rings.update(step);
    this.smears.update(step);
    this.decals.update(step);
    this.projectiles.sync(battle?.projectiles ?? EMPTY_PROJECTILES, this.time);
    this.zones.sync(battle?.zones ?? EMPTY_ZONES, this.time);
  }

  get particleCount(): number {
    return this.sparks.active + this.embers.active + this.ink.active;
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    for (const dispose of this.disposers) dispose();
    this.disposers.length = 0;
    this.views = null;
    this.lastBattle = null;
    this.screen = null;

    this.sparks.dispose();
    this.embers.dispose();
    this.ink.dispose();
    this.auras.dispose();
    this.afterimages.dispose();
    this.rings.dispose();
    this.smears.dispose();
    this.decals.dispose();
    this.projectiles.dispose();
    this.zones.dispose();
    for (const group of this.ribbons) {
      for (const ribbon of group) ribbon.dispose();
    }
    this.scene.remove(this.root);
  }

  /* ---------------------------------------------------------------- */
  /* Per-frame fighter presentation                                    */
  /* ---------------------------------------------------------------- */

  private updateAura(side: number, view: FighterView | null, battle: Battle | null, dt: number): void {
    const sim = view?.currentSim ?? battle?.fighters?.[side] ?? null;
    if (!view || !sim || !view.visible || !view.rig.root.visible) {
      this.auras.hide(side);
      // Wings must follow or they freeze at the last pose (e.g. on KO).
      this.auras.hideWings(side);
      this.auraPulse[side] = Math.max(0, this.auraPulse[side] - dt * 2);
      return;
    }

    // Form detection: repaint the aura when the active blueprint changes and
    // restore the base aura automatically when the form expires.
    const form = sim.form ?? null;
    if (form !== this.formKeys[side]) this.applyFormState(side, view, form);
    const profile = this.formProfiles[side];
    const formColor = form ? vfxColor(form.aura, view.definition.style.energy) : null;

    const meter = clamp(sim.meter / 100, 0, 1);
    const charged = sim.state === 'charge' ? 1 : 0;
    const transformed = sim.transformed ? 1 : 0;
    const cinematic = battle?.cinematic && battle.cinematic.attacker === side ? 1 : 0;
    let intensity = 0.08 + meter * 0.32 + transformed * 0.48 + charged * 0.24 + cinematic * 0.34;
    // Forms breathe: a slow per-side-phase pulse on top of the meter envelope.
    if (form) intensity += 0.18 + Math.sin(this.time * 6.4 + side * 2.3) * 0.06;
    intensity += this.auraPulse[side];
    this.auraPulse[side] = Math.max(0, this.auraPulse[side] - dt * 1.8);
    intensity = Math.min(1.4, intensity);
    this.auras.update(side, sim.x, sim.y, sim.z, intensity > 0.09 ? intensity * this.auraQuality : 0, this.time, dt);
    if (profile.wings) {
      this.auras.updateWings(side, sim.x, sim.y, sim.z, sim.facing, intensity * this.auraQuality, this.time);
    }

    this.auraEmberTimer[side] -= dt;
    if (intensity > 0.24 && this.auraEmberTimer[side] <= 0) {
      this.auraEmberTimer[side] = 0.18 - Math.min(0.1, intensity * 0.08);
      const color = formColor ?? vfxColor(view.definition.style.energy, '#ffffff');
      const white = this.rng.range(0, 0.45);
      this.embers.spawn({
        x: sim.x + this.rng.range(-0.38, 0.38),
        y: sim.y + this.rng.range(0.15, 1.9),
        z: sim.z + this.rng.range(-0.22, 0.22),
        vx: this.rng.range(-0.28, 0.28),
        vy: this.rng.range(0.25, 1.1) * (0.6 + intensity * 0.7),
        vz: this.rng.range(-0.16, 0.16),
        life: this.rng.range(0.5, 1.15),
        gravity: 0.25,
        drag: 1.1,
        sizeX: this.rng.range(0.035, 0.075),
        sizeY: this.rng.range(0.07, 0.16),
        angle: this.rng.range(-0.4, 0.4),
        r: color.r + (1 - color.r) * white,
        g: color.g + (1 - color.g) * white,
        b: color.b + (1 - color.b) * white,
        fadeIn: 0.08,
        fadePower: 1.2,
        seed: this.rng.next(),
      });
    }

    if (profile.orbit > 0) this.updateFormOrbit(side, sim, formColor, profile.orbit, dt);
    if (profile.crackle) this.updateFormCrackle(side, sim, formColor, dt);
  }

  /** Orbiting motes for godKi / truthOrbs / stand forms. Pooled embers only. */
  private updateFormOrbit(
    side: number,
    sim: { x: number; y: number; z: number },
    color: Color | null,
    orbit: 0 | 1 | 2,
    dt: number,
  ): void {
    const big = orbit > 1;
    const rate = 1 / this.auraQuality;
    this.formMoteTimer[side] -= dt;
    if (this.formMoteTimer[side] > 0) return;
    this.formMoteTimer[side] = (big ? 0.22 : 0.13) * rate;
    const tint = color ?? vfxColor('#ffffff', '#ffffff');
    // deterministic presentation rng; angle rides on renderer time only.
    const angle = this.time * (big ? 1.15 : 2.3) + side * 2.4 + (big ? 2.09 : 0);
    const radiusX = big ? 0.62 : 0.42;
    const white = big ? 0.2 : 0.35;
    this.embers.spawn({
      x: sim.x + Math.cos(angle) * radiusX,
      y: sim.y + (big ? 0.9 : 1.05) + Math.sin(angle * 1.9) * (big ? 0.42 : 0.22),
      z: sim.z + Math.sin(angle) * 0.3,
      vx: Math.cos(angle + Math.PI / 2) * (big ? 0.5 : 0.9),
      vy: big ? 0.12 : 0.3,
      vz: Math.cos(angle + Math.PI) * 0.35,
      life: big ? 0.9 : 0.55,
      gravity: 0,
      drag: 0.4,
      sizeX: big ? 0.1 : 0.05,
      sizeY: big ? 0.1 : 0.08,
      r: tint.r + (1 - tint.r) * white,
      g: tint.g + (1 - tint.g) * white,
      b: tint.b + (1 - tint.b) * white,
      fadeIn: 0.1,
      fadePower: 1,
      seed: this.rng.next(),
    });
  }

  /** Crackle sparks for lightning-tagged forms. Pooled sparks only. */
  private updateFormCrackle(
    side: number,
    sim: { x: number; y: number; z: number },
    color: Color | null,
    dt: number,
  ): void {
    const rate = 1 / this.auraQuality;
    this.formCrackleTimer[side] -= dt;
    if (this.formCrackleTimer[side] > 0) return;
    this.formCrackleTimer[side] = 0.11 * rate;
    const tint = color ?? vfxColor('#ffffff', '#ffffff');
    const white = this.rng.range(0.45, 0.85);
    this.sparks.spawn({
      x: sim.x + this.rng.range(-0.34, 0.34),
      y: sim.y + this.rng.range(0.85, 1.85),
      z: sim.z + this.rng.range(-0.16, 0.16),
      vx: this.rng.range(-1.5, 1.5),
      vy: this.rng.range(-0.7, 0.9),
      vz: this.rng.range(-0.4, 0.4),
      life: this.rng.range(0.08, 0.2),
      gravity: 0,
      drag: 3,
      sizeX: 0.028,
      sizeY: this.rng.range(0.1, 0.26),
      angle: this.rng.range(-1.1, 1.1),
      r: tint.r + (1 - tint.r) * white,
      g: tint.g + (1 - tint.g) * white,
      b: tint.b + (1 - tint.b) * white,
      fadePower: 1.5,
      seed: this.rng.next(),
    });
  }

  /** Repaint/hide form extras when the active blueprint changes per side. */
  private applyFormState(side: number, view: FighterView, form: FormBlueprint | null): void {
    this.formKeys[side] = form;
    const profile = this.formProfiles[side];
    classifyFormVfx(form?.vfxTags, profile);
    if (!form) {
      this.auras.clearForm(side);
      this.auras.hideWings(side);
      this.formMoteTimer[side] = 0;
      this.formCrackleTimer[side] = 0;
      return;
    }
    const aura = vfxColor(form.aura, view.definition.style.aura);
    const aura2 = form.aura2 ? vfxColor(form.aura2, form.aura) : null;
    this.auras.setForm(side, aura, aura2, profile.mode);
    if (profile.wings) this.auras.setWingColor(side, aura, aura2 ?? aura);
    else this.auras.hideWings(side);
    // Form activation pop; the typed transform event carries the big burst.
    this.auraPulse[side] = Math.max(this.auraPulse[side], 0.55);
  }

  private updateRibbons(side: number, view: FighterView | null, battle: Battle | null, dt: number): void {
    const ribbons = this.ribbons[side];
    const sim = view?.currentSim ?? null;
    if (!view || !sim || !view.visible || !view.rig.root.visible) {
      for (const ribbon of ribbons) ribbon.clear();
      return;
    }

    const cinematic = Boolean(battle?.cinematic && battle.cinematic.attacker === side);
    const attacking = sim.state === 'attack';
    const dashing = sim.state === 'dash';
    const active = attacking || dashing || cinematic;
    const animation = sim.move?.animation ?? '';
    const kicking = KICK_MOVE.test(animation);
    let strength = dashing ? 0.85 : attacking ? 0.55 : 0.4;
    if (sim.move?.kind === 'special' || sim.move?.kind === 'ultimate') strength += 0.25;
    if (sim.transformed) strength += 0.15;
    if (cinematic) strength = Math.max(strength, 0.9);

    if (!active) {
      for (const ribbon of ribbons) ribbon.update(dt, false, 0, 0, 0, 0);
      return;
    }

    view.group.updateMatrixWorld(true);
    for (let b = 0; b < RIBBON_BONES.length; b++) {
      const isHand = b < 2;
      const emphasis = isHand ? (kicking ? 0.4 : 1) : kicking ? 1 : 0.35;
      const position = view.rig.getBonePosition(RIBBON_BONES[b], this.tmpBone);
      ribbons[b].update(dt, true, position.x, position.y, position.z, clampNumber(strength * emphasis, 0, 1.35));
    }
  }

  private updateAutoAfterimages(side: number, view: FighterView | null, battle: Battle | null, dt: number): void {
    const sim = view?.currentSim ?? null;
    if (!view || !sim || !view.visible || !view.rig.root.visible) {
      this.autoAfterimageTimer[side] = 0;
      return;
    }
    const cinematic = Boolean(battle?.cinematic && battle.cinematic.attacker === side);
    const dashing = sim.state === 'dash';
    const aggressive = sim.state === 'attack' && sim.transformed;
    if (!cinematic && !dashing && !aggressive) {
      this.autoAfterimageTimer[side] = 0;
      return;
    }
    this.autoAfterimageTimer[side] -= dt;
    if (this.autoAfterimageTimer[side] > 0) return;
    this.autoAfterimageTimer[side] = dashing ? 0.1 : 0.16;
    const color = vfxColor(view.definition.style.energy, '#ffffff');
    this.afterimages.spawn(view, color, 1, sim.facing);
  }

  /* ---------------------------------------------------------------- */
  /* Event subscription                                                */
  /* ---------------------------------------------------------------- */

  private bindEvents(bus: EventBus): void {
    this.disposers.push(
      bus.on('vfx', (event) => this.onVfx(event)),
      bus.on('hit', (event) => this.onHit(event)),
      bus.on('block', (event) => this.onBlock(event)),
      bus.on('parry', (event) => this.onParry(event)),
      bus.on('transform', (event) => this.onTransform(event.side, event.fighterId)),
      bus.on('ultimateStart', (event) => this.onUltimateStart(event.side, event.fighterId)),
      bus.on('ultimateEnd', () => this.onUltimateEnd()),
      bus.on('combo', (event) => this.onCombo(event.side, event.hits)),
      bus.on('shake', (event) => this.onShake(event.strength)),
      bus.on('impactFrame', (event) => this.onImpactFrame(event.strength)),
    );
  }

  private onHit(event: HitEvent): void {
    const color = effectColor(this.energyForFighter(event.attackerId), this.energyForSide(event.attackerSide));
    const power = clampNumber((event.damage / 72) * (event.critical ? 1.22 : 1), 0.3, 1.9);
    this.lastImpact.set(event.point.x, event.point.y, event.point.z);
    this.hasLastImpact = true;
    const heavy = event.impact === 'heavy' || event.impact === 'slam' || event.impact === 'ultimate' || event.damage > 65;
    this.impactBurst(event.point, color, power, {
      dirX: event.facing,
      heavy,
      smoke: true,
      decal: heavy,
      ring: true,
    });
    const side = event.attackerSide === 'left' ? 0 : 1;
    this.auraPulse[side] = Math.min(1, this.auraPulse[side] + 0.1 + power * 0.1);
    if (event.combo >= 4 && event.combo % 4 === 0) {
      this.spawnComboAccent(event.point, color, power);
    }
    this.screen?.pulseImpactWorld(event.point, clampNumber(0.45 + power * 0.32, 0, 1.15), 0.16 + power * 0.07);
  }

  private onBlock(event: HitEvent): void {
    const color = effectColor(this.energyForFighter(event.defenderId), this.energyForSide(event.attackerSide === 'left' ? 'right' : 'left'));
    const power = clampNumber(0.25 + event.damage / 180, 0.22, 0.7);
    this.lastImpact.set(event.point.x, event.point.y, event.point.z);
    this.hasLastImpact = true;
    this.impactBurst(event.point, color, power, { dirX: event.facing, smoke: false, decal: false, ring: true });
    this.screen?.pulseImpactWorld(event.point, 0.22 + power * 0.2, 0.15);
  }

  private onParry(event: HitEvent): void {
    const color = vfxColor('#ffffff', '#ffffff');
    this.lastImpact.set(event.point.x, event.point.y, event.point.z);
    this.hasLastImpact = true;
    this.impactBurst(event.point, color, 1.25, { smoke: true, decal: false, ring: true });
    this.rings.spawn({
      x: event.point.x,
      y: event.point.y,
      z: event.point.z,
      color: vfxColor(this.energyForFighter(event.defenderId), '#ffffff'),
      startRadius: 0.25,
      endRadius: 2.1,
      life: 0.3,
      alpha: 0.9,
      mode: 1,
    });
    this.screen?.pulseImpactWorld(event.point, 1, 0.27);
  }

  private onTransform(side: 'left' | 'right', fighterId: string): void {
    const index = side === 'left' ? 0 : 1;
    this.auraPulse[index] = Math.max(this.auraPulse[index], 1.15);
    const sim = this.fighterSim(index);
    const color = effectColor(this.energyForFighter(fighterId), this.energyForSide(side));
    const point = sim ? { x: sim.x, y: sim.y + 1, z: sim.z } : { x: 0, y: 1, z: 0 };
    this.impactBurst(point, color, 1.3, { smoke: true, decal: false, ring: true });
    this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.35, endRadius: 4.2, life: 0.6, alpha: 0.75, mode: 0 });
    const view = this.views?.[index];
    if (view) this.afterimages.spawn(view, color, 2, sim?.facing ?? 1);
    this.screen?.showDomainPulse(color, 0.34, 1.1);
    this.screen?.pulseImpactWorld(point, 0.7, 0.3);
  }

  private onUltimateStart(side: 'left' | 'right', fighterId: string): void {
    const index = side === 'left' ? 0 : 1;
    this.auraPulse[index] = Math.max(this.auraPulse[index], 1.5);
    const sim = this.fighterSim(index);
    const color = effectColor(this.energyForFighter(fighterId), this.energyForSide(side));
    const point = sim ? { x: sim.x, y: sim.y + 1.1, z: sim.z } : { x: 0, y: 1.2, z: 0 };
    this.impactBurst(point, color, 1.6, { smoke: true, decal: false, ring: true });
    this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.4, endRadius: 5.2, life: 0.8, alpha: 0.6, mode: 0 });
    this.screen?.setDomain(color, 0.6);
  }

  private onUltimateEnd(): void {
    this.screen?.clearDomain();
  }

  private onCombo(side: 'left' | 'right', hits: number): void {
    if (hits < 4 || hits % 4 !== 0) return;
    const sim = this.fighterSim(side === 'left' ? 0 : 1);
    if (!sim) return;
    const color = vfxColor(this.energyForSide(side), '#ffffff');
    this.spawnComboAccent({ x: sim.x, y: sim.y + 1.15, z: sim.z }, color, 0.8);
  }

  private onShake(strength: number): void {
    if (strength < 0.8) return;
    this.shakeDustTimer -= 0.016;
    if (this.shakeDustTimer > 0) return;
    this.shakeDustTimer = 0.16;
    const fighters = this.lastBattle?.fighters;
    if (!fighters || fighters.length < 2) return;
    for (const sim of fighters) {
      this.ink.spawn({
        x: sim.x + this.rng.range(-0.5, 0.5),
        y: 0.06,
        z: sim.z + this.rng.range(-0.2, 0.2),
        vx: this.rng.range(-1.2, 1.2),
        vy: this.rng.range(0.2, 0.8),
        vz: this.rng.range(-0.2, 0.2),
        life: this.rng.range(0.3, 0.55),
        gravity: 0.15,
        drag: 2.2,
        sizeX: this.rng.range(0.14, 0.28),
        sizeY: this.rng.range(0.12, 0.24),
        grow: 0.35,
        r: 0.55,
        g: 0.47,
        b: 0.4,
        fadeIn: 0.03,
        fadePower: 1.2,
        seed: this.rng.next(),
      });
    }
    if (this.hasLastImpact && strength > 1.1) {
      this.rings.spawn({
        x: this.lastImpact.x,
        y: this.lastImpact.y,
        z: this.lastImpact.z,
        color: vfxColor('#ffffff', '#ffffff'),
        startRadius: 0.3,
        endRadius: 2.2,
        life: 0.24,
        alpha: 0.35,
        mode: 1,
      });
    }
  }

  private onImpactFrame(strength: number): void {
    if (!this.hasLastImpact) return;
    const point = this.lastImpact;
    this.rings.spawn({
      x: point.x,
      y: point.y,
      z: point.z,
      color: vfxColor('#ffffff', '#ffffff'),
      startRadius: 0.18,
      endRadius: 0.9 + strength * 1.4,
      life: 0.2,
      alpha: 0.55 + strength * 0.3,
      mode: 1,
    });
    for (let i = 0; i < 2 + Math.round(strength * 3); i++) {
      const angle = this.rng.range(0, Math.PI * 2);
      const speed = this.rng.range(2, 7);
      this.sparks.spawn({
        x: point.x + this.rng.range(-0.15, 0.15),
        y: point.y + this.rng.range(-0.15, 0.15),
        z: point.z + this.rng.range(-0.1, 0.1),
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed,
        life: this.rng.range(0.12, 0.22),
        gravity: -3,
        drag: 2.5,
        sizeX: 0.035,
        sizeY: this.rng.range(0.16, 0.32),
        angle: angle - Math.PI / 2,
        r: 1,
        g: 1,
        b: 1,
        fadePower: 1.4,
        seed: this.rng.next(),
      });
    }
  }

  /* ---------------------------------------------------------------- */
  /* VFX event dispatch                                                */
  /* ---------------------------------------------------------------- */

  private onVfx(event: VfxEvent): void {
    const fallback = this.energyForSide(event.side);
    const color = effectColor(event.color, fallback);
    const scale = clampNumber(event.scale ?? 1, 0.2, 5);
    const point = this.tmpPoint.set(event.x, event.y, event.z);
    const dirX = event.dirX ?? (event.side === 'right' ? -1 : 1);
    const power = clampNumber(scale, 0.3, 2.4);

    switch (event.kind) {
      case 'hit_spark':
      case 'counter_hit':
      case 'block_spark':
      case 'parry_flash':
      case 'counter_reflect':
      case 'solar_hit':
      case 'void_hit':
      case 'energy_projectile_hit':
      case 'ultimate_hit':
      case 'ultimate_finish':
      case 'void_finish':
      case 'cinematic_enter':
        // These always accompany typed hit/block/parry/ultimateStart events.
        // Rendering both would double the particles on every exchange.
        break;
      case 'jump_puff':
        this.spawnSmokeBurst(point, color, 0.35, 0.6);
        break;
      case 'jump_ring': {
        this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.3, endRadius: 1.15, life: 0.28, alpha: 0.45, mode: 1 });
        break;
      }
      case 'dash_burst':
      case 'air_dash':
        this.impactBurst(point, color, 0.55, { dirX, smoke: false, decal: false, ring: false });
        this.spawnSmear(point, color, 0.55, dirX);
        break;
      case 'land_dust':
      case 'ground_dust':
        this.spawnSmokeBurst(point, color, 0.6, 1);
        this.rings.spawn({ x: point.x, y: 0.02, z: point.z, color, startRadius: 0.25, endRadius: 1.4, life: 0.3, alpha: 0.35, mode: 0 });
        if (event.kind === 'land_dust') this.spawnDecal(point, color, 0.8);
        break;
      case 'transform_burst':
        // The typed `transform` event owns the burst; this payload would
        // otherwise spawn a second identical explosion on the same frame.
        break;
      case 'transform_ring':
        this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.3, endRadius: 3.8, life: 0.55, alpha: 0.7, mode: 0 });
        this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.2, endRadius: 2.2, life: 0.4, alpha: 0.5, mode: 1 });
        break;
      case 'charge_wisp':
        this.embers.spawn({
          x: point.x,
          y: point.y,
          z: point.z,
          vx: this.rng.range(-0.2, 0.2),
          vy: this.rng.range(0.4, 1.1),
          vz: this.rng.range(-0.1, 0.1),
          life: this.rng.range(0.35, 0.8),
          gravity: 0.2,
          drag: 1,
          sizeX: 0.05,
          sizeY: 0.1,
          r: color.r,
          g: color.g,
          b: color.b,
          fadeIn: 0.04,
          fadePower: 1.1,
          seed: this.rng.next(),
        });
        break;
      case 'guard_break':
        this.impactBurst(point, color, 1.1, { smoke: true, decal: false, ring: true });
        break;
      case 'ko_burst':
        this.impactBurst(point, color, 1.7, { heavy: true, smoke: true, decal: true, ring: true });
        this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.5, endRadius: 5.5, life: 0.7, alpha: 0.7, mode: 0 });
        this.screen?.pulseImpactWorld(point, 1.1, 0.3);
        break;
      case 'wakeup':
        this.spawnSmokeBurst(point, color, 0.3, 0.4);
        break;
      case 'afterimage':
        this.spawnAfterimage(this.sideIndex(event.side), Math.max(1, Math.round(scale)));
        break;
      case 'teleport_streak':
      case 'behind_teleport':
        this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.15, endRadius: 1.3, life: 0.24, alpha: 0.7, mode: 1 });
        this.impactBurst(point, color, 0.55, { smoke: false, decal: false, ring: false });
        this.spawnAfterimage(this.sideIndex(event.side), 1);
        break;
      case 'projectile_spawn':
      case 'void_projectile_spawn':
        this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.12, endRadius: 0.65, life: 0.2, alpha: 0.5, mode: 1 });
        break;
      case 'solar_fire':
        this.impactBurst(point, color, 1, { dirX, smoke: false, decal: false, ring: true });
        this.spawnSmear(point, color, 1, dirX);
        break;
      case 'void_orb_spawn':
        this.spawnSmokeBurst(point, color, 0.55, 0.7);
        this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.18, endRadius: 0.9, life: 0.28, alpha: 0.55, mode: 1 });
        break;
      case 'void_zone_open':
        this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.25, endRadius: 2.9, life: 0.55, alpha: 0.5, mode: 0 });
        this.spawnDecal(point, color, 1.5);
        break;
      case 'void_zone_burst':
        this.impactBurst(point, color, 1.4, { heavy: true, smoke: true, decal: true, ring: true });
        this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.4, endRadius: 3.8, life: 0.5, alpha: 0.6, mode: 0 });
        this.screen?.pulseImpactWorld(point, 0.7, 0.27);
        break;
      case 'rift_enter':
      case 'rift_exit':
      case 'afterimage_burst':
        this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.15, endRadius: 1.45, life: 0.28, alpha: 0.7, mode: 1 });
        this.spawnAfterimage(this.sideIndex(event.side), event.kind === 'afterimage_burst' ? 2 : 1);
        break;
      case 'launch_pillar':
        this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.3, endRadius: 1.9, life: 0.4, alpha: 0.55, mode: 0 });
        this.spawnEmbers(point, color, 8, 2.2);
        break;
      case 'dive_trail':
        this.spawnSmear(point, color, 1.1, dirX);
        this.spawnSparkTrail(point, color, 7, 0, -1);
        break;
      case 'ground_impact':
        this.impactBurst(point, color, 1.7, { heavy: true, smoke: true, decal: true, ring: true });
        this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.4, endRadius: 5.4, life: 0.65, alpha: 0.7, mode: 0 });
        this.screen?.pulseImpactWorld(point, 1, 0.3);
        break;
      case 'rush_aura':
        this.auraPulse[this.sideIndex(event.side)] = Math.max(this.auraPulse[this.sideIndex(event.side)], 0.55);
        this.spawnEmbers(point, color, 6, 1.4);
        break;
      case 'flurry_swing':
        this.spawnSmear(point, color, 0.85, dirX);
        this.spawnSparkTrail(point, color, 3, dirX, 0);
        break;
      case 'barrier_form':
        this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.2, endRadius: 1.6, life: 0.45, alpha: 0.65, mode: 1 });
        this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.3, endRadius: 1.4, life: 0.4, alpha: 0.4, mode: 0 });
        break;
      case 'projectile_clash':
        this.impactBurst(point, vfxColor('#ffffff', '#ffffff'), 1.25, { smoke: true, decal: false, ring: true });
        this.rings.spawn({ x: point.x, y: point.y, z: point.z, color: vfxColor('#ffffff', '#ffffff'), startRadius: 0.2, endRadius: 1.8, life: 0.3, alpha: 0.75, mode: 1 });
        break;
      default:
        this.dispatchComplexKind(event.kind, point, color, power, dirX, event.side);
        break;
    }
  }

  private dispatchComplexKind(
    kind: string,
    point: Vector3,
    color: Color,
    power: number,
    dirX: number,
    side: 'left' | 'right' | undefined,
  ): void {
    const index = this.sideIndex(side);
    // AbilitySystem emits element-prefixed template kinds for the generic
    // ability layer (`${element}_projectile_spawn`, `${element}_zone_open`, …).
    // Give each family the same treatment as its named counterpart instead of
    // letting them fall through to the anonymous accent.
    if (kind.endsWith('_projectile_spawn')) {
      this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.12, endRadius: 0.65, life: 0.2, alpha: 0.5, mode: 1 });
      this.spawnEmbers(point, color, 3, 1);
      return;
    }
    if (kind.endsWith('_zone_open')) {
      this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.25, endRadius: 2.9, life: 0.55, alpha: 0.5, mode: 0 });
      this.spawnDecal(point, color, 1.5);
      return;
    }
    if (kind.endsWith('_ground_impact')) {
      this.impactBurst(point, color, Math.max(1.2, power), { heavy: power > 1.8, smoke: true, decal: true, ring: true });
      this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.4, endRadius: 4.4 + power, life: 0.6, alpha: 0.65, mode: 0 });
      this.screen?.pulseImpactWorld(point, clampNumber(power * 0.6, 0, 1.1), 0.28);
      return;
    }
    if (kind.endsWith('_launch')) {
      this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.3, endRadius: 1.9, life: 0.4, alpha: 0.55, mode: 0 });
      this.spawnEmbers(point, color, 8, 2.2);
      return;
    }
    if (kind.endsWith('_teleport')) {
      this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.2, endRadius: 1.7, life: 0.35, alpha: 0.6, mode: 1 });
      this.spawnAfterimage(index, 1);
      return;
    }
    if (kind.endsWith('_barrier')) {
      this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.2, endRadius: 1.6, life: 0.45, alpha: 0.65, mode: 1 });
      this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.3, endRadius: 1.4, life: 0.4, alpha: 0.4, mode: 0 });
      return;
    }
    if (kind.endsWith('_buff')) {
      this.auraPulse[index] = Math.max(this.auraPulse[index], 0.5);
      this.spawnEmbers(point, color, 6, 1.5);
      return;
    }
    if (kind.endsWith('_grab')) {
      this.impactBurst(point, color, Math.max(1, power), { dirX, smoke: true, decal: false, ring: true });
      this.spawnSmear(point, color, 1, dirX);
      return;
    }
    if (kind.endsWith('_rush_hit') || kind.endsWith('_barrage_hit') || kind.endsWith('_stand_hit') || kind.endsWith('_clone_hit')) {
      this.spawnSmear(point, color, 0.9, dirX);
      this.spawnSparkTrail(point, color, 4, dirX, 0);
      return;
    }
    if (kind === 'void_threads') {
      this.spawnEmbers(point, color, 7, 1.2);
      return;
    }
    if (kind === 'void_pull' || kind === 'void_teleport' || kind === 'ultimate_teleport') {
      this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.2, endRadius: 1.7, life: 0.35, alpha: 0.6, mode: 1 });
      this.spawnAfterimage(index, 1);
      return;
    }
    if (kind.includes('slash') || kind.includes('beam') || kind.includes('sun_beam')) {
      this.spawnSmear(point, color, Math.max(1, power), dirX);
      this.spawnSmear(point, vfxColor('#ffffff', '#ffffff'), Math.max(0.6, power * 0.7), dirX);
      this.impactBurst(point, color, power, { dirX, smoke: true, decal: false, ring: true });
      this.screen?.pulseImpactWorld(point, clampNumber(power * 0.55, 0, 1.1), 0.2);
      return;
    }
    if (kind.startsWith('domain_') || kind.startsWith('black_hole_')) {
      this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.4, endRadius: 3.2 + power * 1.5, life: 0.6, alpha: 0.55, mode: 0 });
      this.spawnSmokeBurst(point, color, Math.min(1.4, power), 1.2);
      this.spawnDecal(point, color, 2.2);
      if (kind.includes('collapse') || kind.includes('ring')) {
        this.impactBurst(point, color, power, { smoke: true, decal: false, ring: true });
        this.screen?.pulseImpactWorld(point, 0.8, 0.28);
      }
      return;
    }
    if (kind.startsWith('void_')) {
      this.rings.spawn({ x: point.x, y: point.y, z: point.z, color, startRadius: 0.15, endRadius: 1.2 + power * 0.7, life: 0.28, alpha: 0.6, mode: 1 });
      this.spawnSmear(point, color, power * 0.8, dirX);
      this.spawnEmbers(point, color, 3, 0.8);
      return;
    }
    if (kind.startsWith('ultimate_')) {
      if (kind.includes('aura') || kind.includes('charge') || kind.includes('gather')) {
        this.auraPulse[index] = Math.max(this.auraPulse[index], 1);
        this.spawnEmbers(point, color, 10, 1.8);
        this.spawnSmokeBurst(point, color, 0.8, 0.8);
        return;
      }
      if (kind.includes('afterglow')) {
        this.rings.spawn({ x: point.x, y: 0.03, z: point.z, color, startRadius: 0.3, endRadius: 3.4, life: 0.8, alpha: 0.4, mode: 0 });
        this.spawnSmokeBurst(point, color, 0.8, 1.4);
        return;
      }
      this.impactBurst(point, color, Math.max(1.1, power), { smoke: true, decal: false, ring: true });
      this.screen?.pulseImpactWorld(point, clampNumber(power * 0.5, 0, 1.1), 0.24);
      return;
    }
    // Unknown/modded kinds still get a readable accent rather than silence.
    if (power > 1.1) {
      this.impactBurst(point, color, power, { smoke: true, decal: false, ring: true });
    } else {
      this.spawnEmbers(point, color, 3, 0.8);
    }
  }

  /* ---------------------------------------------------------------- */
  /* Effect primitives                                                 */
  /* ---------------------------------------------------------------- */

  private impactBurst(point: WorldPoint, color: Color, power: number, options: BurstOptions = {}): void {
    const p = clampNumber(power, 0.25, 2.2);
    const dirX = options.dirX ?? (this.rng.chance(0.5) ? 1 : -1);
    const baseAngle = dirX >= 0 ? 0 : Math.PI;

    const sparkCount = this.scaled(6 + 11 * p);
    for (let i = 0; i < sparkCount; i++) {
      const forward = this.rng.chance(0.72);
      const angle = forward ? baseAngle + this.rng.range(-1.05, 1.05) : this.rng.range(0, Math.PI * 2);
      const speed = this.rng.range(3.2, 10.5) * (0.65 + p * 0.42);
      const vx = Math.cos(angle) * speed;
      const vy = Math.sin(angle) * speed * 0.82 + this.rng.range(-0.8, 1.8);
      const white = this.rng.range(0, 0.75);
      this.sparks.spawn({
        x: point.x + this.rng.range(-0.09, 0.09),
        y: point.y + this.rng.range(-0.09, 0.09),
        z: point.z + this.rng.range(-0.12, 0.12),
        vx,
        vy,
        vz: this.rng.range(-1.2, 1.2),
        life: this.rng.range(0.16, 0.36),
        gravity: -7,
        drag: 1.9,
        sizeX: this.rng.range(0.022, 0.052) * (0.8 + p * 0.25),
        sizeY: this.rng.range(0.16, 0.42) * (0.8 + p * 0.35),
        angle: Math.atan2(vy, vx) - Math.PI / 2,
        r: color.r + (1 - color.r) * white,
        g: color.g + (1 - color.g) * white,
        b: color.b + (1 - color.b) * white,
        fadeIn: 0.012,
        fadePower: 1.35,
        seed: this.rng.next(),
      });
    }

    this.spawnEmbers(point, color, this.scaled(2 + 3 * p), 1 + p);

    if (options.smoke !== false) {
      const smokeCount = this.scaled(1 + 2.4 * p);
      for (let i = 0; i < smokeCount; i++) {
        this.ink.spawn({
          x: point.x + this.rng.range(-0.16, 0.16),
          y: point.y + this.rng.range(-0.16, 0.16),
          z: point.z + this.rng.range(-0.12, 0.12),
          vx: this.rng.range(-0.55, 0.55),
          vy: this.rng.range(0.1, 0.85),
          vz: this.rng.range(-0.18, 0.18),
          life: this.rng.range(0.42, 0.9),
          gravity: 0.3,
          drag: 1.5,
          sizeX: this.rng.range(0.18, 0.38) * (0.8 + p * 0.2),
          sizeY: this.rng.range(0.16, 0.34) * (0.8 + p * 0.2),
          grow: this.rng.range(0.35, 0.7),
          angle: this.rng.range(0, Math.PI * 2),
          spin: this.rng.range(-0.5, 0.5),
          r: color.r,
          g: color.g,
          b: color.b,
          fadeIn: 0.05,
          fadePower: 1.15,
          seed: this.rng.next(),
        });
      }
    }

    if (options.ring !== false) {
      this.rings.spawn({
        x: point.x,
        y: point.y,
        z: point.z,
        color,
        startRadius: 0.18 + p * 0.13,
        endRadius: 0.8 + 1.15 * p,
        life: 0.22 + 0.08 * p,
        alpha: 0.72,
        mode: 1,
      });
      if (point.y < 0.95) {
        this.rings.spawn({
          x: point.x,
          y: 0.025,
          z: point.z,
          color,
          startRadius: 0.28,
          endRadius: 1.2 + 1.15 * p,
          life: 0.3 + 0.08 * p,
          alpha: 0.48,
          mode: 0,
        });
      }
    }

    if (options.heavy) {
      this.rings.spawn({
        x: point.x,
        y: 0.02,
        z: point.z,
        color,
        startRadius: 0.45,
        endRadius: 1.8 + 1.6 * p,
        life: 0.42 + 0.08 * p,
        alpha: 0.32,
        mode: 0,
      });
    }

    if (p > 0.35) {
      this.spawnSmear(point, color, p, dirX);
      if (p > 1.15) this.spawnSmear(point, vfxColor('#ffffff', '#ffffff'), p * 0.7, -dirX);
    }

    if (options.decal && point.y < 0.85) {
      this.spawnDecal(point, color, 1 + p * 0.8);
    }
  }

  private spawnSparkTrail(point: WorldPoint, color: Color, count: number, dirX: number, dirY: number): void {
    for (let i = 0; i < count; i++) {
      const angle = this.rng.range(0, Math.PI * 2);
      this.sparks.spawn({
        x: point.x + this.rng.range(-0.1, 0.1),
        y: point.y + this.rng.range(-0.1, 0.1),
        z: point.z,
        vx: dirX * this.rng.range(1.5, 4.5) + Math.cos(angle) * 1.4,
        vy: dirY * this.rng.range(1.5, 4.5) + Math.sin(angle) * 1.4,
        vz: this.rng.range(-0.5, 0.5),
        life: this.rng.range(0.14, 0.3),
        gravity: -2,
        drag: 2,
        sizeX: 0.03,
        sizeY: this.rng.range(0.14, 0.28),
        angle: angle - Math.PI / 2,
        r: color.r,
        g: color.g,
        b: color.b,
        fadePower: 1.4,
        seed: this.rng.next(),
      });
    }
  }

  private spawnComboAccent(point: WorldPoint, color: Color, power: number): void {
    const count = this.scaled(3 + power * 3);
    for (let i = 0; i < count; i++) {
      const angle = this.rng.range(0, Math.PI * 2);
      const speed = this.rng.range(0.8, 3.2);
      this.sparks.spawn({
        x: point.x + this.rng.range(-0.4, 0.4),
        y: point.y + this.rng.range(-0.3, 0.3),
        z: point.z + this.rng.range(-0.15, 0.15),
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed,
        life: this.rng.range(0.2, 0.4),
        gravity: -1,
        drag: 2.4,
        sizeX: 0.028,
        sizeY: this.rng.range(0.1, 0.2),
        angle: angle - Math.PI / 2,
        r: color.r,
        g: color.g,
        b: color.b,
        fadePower: 1.2,
        seed: this.rng.next(),
      });
    }
  }

  private spawnEmbers(point: WorldPoint, color: Color, count: number, upward = 1): void {
    for (let i = 0; i < count; i++) {
      this.embers.spawn({
        x: point.x + this.rng.range(-0.3, 0.3),
        y: point.y + this.rng.range(-0.25, 0.35),
        z: point.z + this.rng.range(-0.2, 0.2),
        vx: this.rng.range(-1.2, 1.2),
        vy: this.rng.range(0.2, 1.4) * upward,
        vz: this.rng.range(-0.4, 0.4),
        life: this.rng.range(0.45, 1.1),
        gravity: 0.25,
        drag: 1.2,
        sizeX: this.rng.range(0.035, 0.08),
        sizeY: this.rng.range(0.07, 0.17),
        angle: this.rng.range(-0.4, 0.4),
        r: color.r,
        g: color.g,
        b: color.b,
        fadeIn: 0.06,
        fadePower: 1.1,
        seed: this.rng.next(),
      });
    }
  }

  private spawnSmokeBurst(point: WorldPoint, color: Color, power: number, spread: number): void {
    const count = this.scaled(2 + 3 * power);
    for (let i = 0; i < count; i++) {
      this.ink.spawn({
        x: point.x + this.rng.range(-0.3, 0.3) * spread,
        y: point.y + this.rng.range(-0.08, 0.2),
        z: point.z + this.rng.range(-0.24, 0.24) * spread,
        vx: this.rng.range(-0.8, 0.8),
        vy: this.rng.range(0.2, 0.9),
        vz: this.rng.range(-0.25, 0.25),
        life: this.rng.range(0.35, 0.8),
        gravity: 0.25,
        drag: 1.8,
        sizeX: this.rng.range(0.14, 0.3) * (0.7 + power * 0.4),
        sizeY: this.rng.range(0.12, 0.28) * (0.7 + power * 0.4),
        grow: this.rng.range(0.3, 0.6),
        angle: this.rng.range(0, Math.PI * 2),
        spin: this.rng.range(-0.7, 0.7),
        r: color.r,
        g: color.g,
        b: color.b,
        fadeIn: 0.05,
        fadePower: 1.15,
        seed: this.rng.next(),
      });
    }
  }

  private spawnSmear(point: WorldPoint, color: Color, power: number, dirX: number): void {
    const angle = dirX >= 0 ? this.rng.range(-0.95, 0.55) : this.rng.range(Math.PI - 0.55, Math.PI + 0.95);
    const options: SmearSpawn = {
      x: point.x,
      y: point.y,
      z: point.z + 0.015,
      color,
      radius: 0.55 + power * 0.38,
      angle,
      span: this.rng.range(0.9, 1.6),
      thickness: this.rng.range(0.055, 0.115),
      life: this.rng.range(0.13, 0.22),
      alpha: 0.55,
    };
    this.smears.spawn(options);
  }

  private spawnDecal(point: WorldPoint, color: Color, power: number): void {
    const options: DecalSpawn = {
      x: point.x,
      y: 0.026,
      z: point.z,
      color,
      radius: 0.9 + power * 0.6,
      life: 5.5 + power * 1.5,
      alpha: 0.55,
    };
    this.decals.spawn(options);
  }

  private spawnAfterimage(index: 0 | 1, count: number): void {
    const view = this.views?.[index];
    if (!view || !view.visible || !view.rig.root.visible) return;
    const sim = view.currentSim;
    if (!sim) return;
    const color = vfxColor(view.definition.style.energy, '#ffffff');
    this.afterimages.spawn(view, color, Math.max(1, Math.min(3, count)), sim.facing);
  }

  /* ---------------------------------------------------------------- */
  /* Lookup helpers                                                    */
  /* ---------------------------------------------------------------- */

  private scaled(count: number): number {
    return Math.max(1, Math.round(count * this.density));
  }

  private sideIndex(side: 'left' | 'right' | undefined): 0 | 1 {
    return side === 'right' ? 1 : 0;
  }

  private fighterSim(index: 0 | 1) {
    return this.views?.[index]?.currentSim ?? this.lastBattle?.fighters?.[index] ?? null;
  }

  private energyForSide(side: 'left' | 'right' | undefined): string {
    const index = this.sideIndex(side);
    return this.views?.[index]?.definition.style.energy ?? (index === 0 ? '#ffd34d' : '#a99cff');
  }

  private energyForFighter(id: string): string {
    if (this.views) {
      for (const view of this.views) {
        if (view.definition.id === id) return view.definition.style.energy;
      }
    }
    if (id === 'shiro') return '#a99cff';
    if (id === 'ryujin') return '#ffd34d';
    return '#ffffff';
  }
}
