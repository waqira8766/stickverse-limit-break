import {
  Group,
  Mesh,
  MeshBasicMaterial,
  PlaneGeometry,
  Scene,
  Vector3,
  type Texture,
  DoubleSide,
} from 'three';
import { FighterAnimator, type AnimationContext } from '../animation/Animator';
import type { FighterSim } from './FighterSim';
import type { FighterDefinition } from './types';
import type { FormBlueprint } from './roster/Shared';
import type { FighterRig } from './Rig';
import type { Battle } from '../combat/Battle';
import type { EventBus } from '../core/Events';
import { clamp, damp } from '../core/math';
import { describeFormTags } from './FormLayer';
import type { InputFrame } from '../input/InputFrame';
import { BTN } from '../input/InputFrame';

export interface FighterViewEvents {
  /** Returns true when a physical KO visual (ragdoll) took over the silhouette. */
  onKO?: (view: FighterView, sim: FighterSim) => boolean;
  onAttack?: (view: FighterView, sim: FighterSim) => void;
}

export interface ViewOptions {
  scene: Scene;
  eventBus: EventBus;
  shadowTexture: Texture;
  outlines: boolean;
  castShadows: boolean;
  onKO?: (view: FighterView, sim: FighterSim) => boolean;
  onAttack?: (view: FighterView, sim: FighterSim) => void;
}

export class FighterView {
  readonly definition: FighterDefinition;
  readonly rig: FighterRig;
  readonly animator: FighterAnimator;
  readonly group = new Group();
  readonly bodyRoot = new Group();
  readonly shadow: Mesh;
  private readonly opts: ViewOptions;
  private readonly disposers: Array<() => void> = [];
  private lastMoveId = '';
  private lastState = '';
  private lastClipVersion = -1;
  private lastFlinchVersion = -1;
  private visualYaw = 0;
  private tumble = 0;
  private pendingHit: 'light' | 'heavy' | 'launch' | null = null;
  private pendingCinematicClip: string | null = null;
  private lastTransformState = false;
  private koHandled = false;
  private viewTime = 0;
  private hidden = false;
  private lastPrevX = 0;
  private snapNextFrame = true;
  private facingCheat = 0.52;
  /** Form identity currently painted onto the rig; '' means base appearance. */
  private formKey = '';

  constructor(definition: FighterDefinition, options: ViewOptions) {
    this.definition = definition;
    this.opts = options;
    this.rig = definition.buildRig();
    this.animator = new FighterAnimator(this.rig, definition.clips);
    this.group.name = `${definition.id}-visual`;
    this.group.add(this.bodyRoot);
    this.bodyRoot.add(this.rig.root);
    options.scene.add(this.group);

    const shadowMaterial = new MeshBasicMaterial({
      map: options.shadowTexture,
      transparent: true,
      depthWrite: false,
      opacity: 0.9,
      toneMapped: false,
      side: DoubleSide,
    });
    this.shadow = new Mesh(new PlaneGeometry(1.75, 1.05), shadowMaterial);
    this.shadow.rotation.x = -Math.PI / 2;
    this.shadow.position.y = 0.012;
    this.shadow.renderOrder = 1;
    options.scene.add(this.shadow);
    this.shadow.visible = false;

    this.rig.outline.visible = options.outlines;
    this.rig.body.castShadow = options.castShadows;
    this.rig.body.receiveShadow = false;

    this.disposers.push(
      options.eventBus.on('hit', (event) => {
        if (event.defenderId !== definition.id) return;
        this.rig.setDamageFlash(0.92);
        this.pendingHit = event.impact === 'slam' || event.impact === 'heavy' || event.damage > 55 ? 'heavy' : 'light';
      }),
      options.eventBus.on('parry', (event) => {
        if (event.defenderId === definition.id) {
          this.rig.setDamageFlash(0.45);
        }
      }),
    );
  }

  get visible(): boolean {
    return !this.hidden;
  }

  /** Tag families this fighter's forms can show (QA/debug view of the mapping). */
  get formTags(): readonly string[] {
    const style = this.rig.styleRef;
    const options = { hasStand: this.definition.universe === 'jojo', hairType: style.hairType, traits: style.traits ?? [] };
    const tags: string[] = [];
    for (const form of this.definition.forms ?? []) {
      tags.push(...describeFormTags({ id: form.name, aura: form.aura, vfxTags: form.vfxTags }, options));
    }
    return tags;
  }

  setVisible(visible: boolean): void {
    this.hidden = !visible;
    this.group.visible = visible;
    this.shadow.visible = visible;
  }

  teleportSnap(): void {
    this.snapNextFrame = true;
  }

  fixedUpdate(sim: FighterSim, battle: Battle | null): void {
    this.viewTime++;
    const frozen = Boolean(battle && battle.hitstopTicks > 0);
    this.animator.setFrozen(frozen);
    this.rig.outline.visible = this.opts.outlines;

    if (battle?.cinematic) {
      this.syncCinematic(sim, battle);
      return;
    }

    if (sim.state === 'ko') {
      if (!this.koHandled) {
        this.koHandled = true;
        this.animator.clearAction(0);
        // The rig may only hide once a physical ragdoll has actually taken
        // over the silhouette. Hiding unconditionally left the defeated
        // fighter invisible whenever physics was unavailable or the ragdoll
        // failed to spawn — the KO invisibility defect.
        const replaced = this.opts.onKO?.(this, sim) ?? false;
        this.rig.root.visible = !replaced;
        // Form dressing follows the hidden rig; drop it with the fighter.
        this.setFormKey(null);
      }
      this.shadow.visible = this.rig.root.visible;
      return;
    }
    if (this.koHandled) {
      // Round resets reuse the same FighterSim, so bind()'s new-sim
      // visibility restore never runs between rounds; leaving the KO
      // state must bring the rig back or the fighter stays invisible.
      this.rig.root.visible = true;
      this.koHandled = false;
    }
    this.shadow.visible = true;

    const onGround = sim.grounded;
    let mode: Parameters<FighterAnimator['setLocomotion']>[0] = 'idle';
    if (sim.state === 'intro') mode = 'intro';
    else if (sim.state === 'win') mode = 'win';
    else if (sim.state === 'launched' || sim.state === 'knockdown') mode = 'ko';
    else if (sim.state === 'block') mode = 'block';
    else if (sim.state === 'charge') mode = 'charge';
    else if (sim.state === 'dash') mode = 'dash';
    else if (sim.state === 'transform') mode = 'idle';
    else if (!onGround) mode = 'air';
    else if (sim.state === 'crouch') mode = 'crouch';
    else if (Math.abs(sim.vx) > 0.8) mode = 'run';
    else mode = 'idle';

    this.animator.setLocomotion(mode, Math.abs(sim.vx), sim.vy, 4);

    if (sim.state === 'attack' && sim.move) {
      const moveId = sim.move.id;
      if (moveId !== this.lastMoveId) {
        this.lastMoveId = moveId;
        this.animator.playAction(sim.move.animation, { fadeTicks: 2 });
        // Stands counter-punch on the committed move, not on every hit event.
        this.rig.formLayerRef.punchNow();
        this.opts.onAttack?.(this, sim);
      }
    } else {
      this.lastMoveId = '';
    }

    if (sim.state === 'transform' && !this.lastTransformState) {
      this.animator.playAction('awaken', { fadeTicks: 2 });
    }
    this.lastTransformState = sim.state === 'transform';
    this.syncForm(sim);

    if (sim.state === 'hitstun' && this.lastState !== 'hitstun') {
      this.animator.playAction(sim.hitstunTicks > 26 ? 'hitHeavy' : 'hitLight', { fadeTicks: 1 });
      this.pendingHit = null;
    } else if (sim.state === 'launched' && this.lastState !== 'launched') {
      this.animator.clearAction(2);
      this.tumble = 0;
    } else if (this.pendingHit && (sim.state === 'hitstun' || sim.state === 'launched')) {
      this.animator.playAction(this.pendingHit === 'heavy' ? 'hitHeavy' : 'hitLight', { fadeTicks: 1 });
      this.pendingHit = null;
    }

    if (sim.state === 'win' && this.lastState !== 'win') {
      this.animator.clearAction(4);
    }

    this.lastState = sim.state;

    if (frozen) return;
    this.animator.update(this.context(sim, battle), 1);
    if (sim.state === 'launched') this.tumble += 0.16;
    if (sim.state === 'knockdown') this.tumble = Math.min(this.tumble, 1.2);
    this.bodyRoot.rotation.x = sim.state === 'launched' ? Math.sin(this.tumble) * 0.5 : 0;
    this.bodyRoot.rotation.z = sim.state === 'launched' ? Math.cos(this.tumble * 0.7) * 0.35 : 0;
    this.bodyRoot.position.y = sim.state === 'knockdown' ? -0.15 : 0;
  }

  private syncCinematic(sim: FighterSim, battle: Battle): void {
    const cinematic = battle.cinematic!;
    const isAttacker = (cinematic.attacker === 0 ? 0 : 1) === sim.index;
    this.koHandled = false;
    this.shadow.visible = true;
    this.bodyRoot.rotation.set(0, 0, 0);
    this.bodyRoot.position.set(0, 0, 0);
    const clip = isAttacker ? cinematic.attackerClip : cinematic.defenderClip;
    const version = isAttacker ? cinematic.clipVersion : cinematic.flinchVersion;
    const last = isAttacker ? this.lastClipVersion : this.lastFlinchVersion;
    if (isAttacker) this.lastClipVersion = version;
    else this.lastFlinchVersion = version;
    if (clip && (last !== version || this.animator.currentAction !== clip)) {
      if (clip === 'idle') {
        this.animator.clearAction(3);
        this.animator.setLocomotion('idle', 0, 0, 3);
      } else if (clip === 'win') {
        this.animator.clearAction(3);
        this.animator.setLocomotion('win', 0, 0, 3);
      } else {
        this.animator.playAction(clip, { fadeTicks: 2, restart: version !== last });
      }
    }
    this.lastState = 'cinematic';
    this.animator.update(this.context(sim, battle), 1);
    void this.pendingCinematicClip;
  }

  private context(sim: FighterSim, battle: Battle | null): AnimationContext {
    return {
      vy: sim.vy,
      vx: sim.vx,
      facing: sim.facing,
      speed: Math.abs(sim.vx),
      energy: sim.meter / 100,
      transformed: sim.transformed,
      opponentDirection: sim.facing,
      time: battle?.tick ?? this.viewTime,
    };
  }

  render(alpha: number, dt: number, cameraPosition: Vector3): void {
    if (this.hidden) return;
    const sim = this.currentSim;
    if (!sim) return;
    let x: number;
    let y: number;
    let z: number;
    if (this.snapNextFrame) {
      x = sim.x;
      y = sim.y;
      z = sim.z;
      this.lastPrevX = sim.x;
      this.snapNextFrame = false;
    } else {
      x = sim.prevX + (sim.x - sim.prevX) * alpha;
      y = sim.prevY + (sim.y - sim.prevY) * alpha;
      z = sim.prevZ + (sim.z - sim.prevZ) * alpha;
    }
    if (!Number.isFinite(x)) x = sim.x;
    const targetYaw = sim.facing * (Math.PI / 2 - this.facingCheat);
    this.visualYaw = dampAngle(this.visualYaw, targetYaw, 12, dt);
    this.group.position.set(x, y, z);
    this.group.rotation.y = this.visualYaw;
    this.group.visible = this.rig.root.visible;
    this.shadow.visible = this.rig.root.visible;
    if (!this.rig.root.visible) {
      this.shadow.visible = false;
      return;
    }
    const height = Math.max(0, y);
    const scale = clamp(1 - height * 0.09, 0.55, 1.1);
    this.shadow.position.set(x, 0.012, z);
    this.shadow.scale.set(scale, scale, scale);
    (this.shadow.material as MeshBasicMaterial).opacity = clamp(0.75 - height * 0.1, 0.14, 0.75);
    this.shadow.rotation.z = this.visualYaw;
    const layer = this.rig.formLayerRef;
    const attacking = sim.state === 'attack' && !!sim.move && sim.moveTick <= LOOK_ACTIVE_TICKS;
    const auraTarget = this.formTarget(sim);
    layer.setPose(x, z, sim.facing, sim.stateAge * 0.28, Math.abs(sim.vx) > 0.8);
    layer.update(dt, auraTarget, sim.meter / 100, attacking);
    void cameraPosition;
  }

  /**
   * Aura presence target for the current sim state. Lifecycle (which form is
   * painted onto the rig) is handled in fixedUpdate; this is purely render-side
   * fade and presentation and never feeds back into combat.
   */
  private formTarget(sim: FighterSim): number {
    const form = this.rig.formLayerRef.form;
    if (!form || sim.state === 'ko' || !this.rig.root.visible) return 0;
    // Stay lit through the transform cutscene and brief hitstop so the aura
    // lands with the form instead of popping in after it.
    if (sim.state === 'transform') return 0.85;
    return 1;
  }

  /**
   * Applies the form palette whenever the sim's active form changes. Runs in the
   * fixed step so the visual swap is deterministic with combat, but the palette
   * change itself is presentation only.
   */
  private syncForm(sim: FighterSim): void {
    this.setFormKey(sim.form);
  }

  private setFormKey(form: FormBlueprint | null): void {
    const key = form ? form.name : '';
    if (key === this.formKey) return;
    this.formKey = key;
    this.rig.applyForm(form);
  }

  currentSim: FighterSim | null = null;
  currentBattle: Battle | null = null;

  bind(sim: FighterSim | null, battle: Battle | null): void {
    if (sim && sim !== this.currentSim) {
      this.snapNextFrame = true;
      this.lastState = '';
      this.lastMoveId = '';
      this.koHandled = false;
      this.rig.root.visible = true;
      // A rematch or preview swap re-enters from whatever the new sim holds;
      // clearing the key first guarantees KO-hidden forms are restored.
      this.formKey = '\u0000';
      this.setFormKey(sim.form);
    }
    this.currentSim = sim;
    this.currentBattle = battle;
    if (sim) this.teleportSnap();
  }

  setRenderOrder(order: number): void {
    this.group.traverse((child) => {
      const mesh = child as Mesh;
      if (mesh.isMesh) mesh.renderOrder = order;
    });
  }

  dispose(): void {
    this.disposers.forEach((fn) => fn());
    this.opts.scene.remove(this.group);
    this.opts.scene.remove(this.shadow);
    this.shadow.geometry.dispose();
    (this.shadow.material as MeshBasicMaterial).dispose();
    this.rig.dispose();
  }
}

/** Ticks into an attack that still count as the committed strike for pulses. */
const LOOK_ACTIVE_TICKS = 14;

function dampAngle(current: number, target: number, lambda: number, dt: number): number {
  let diff = target - current;
  while (diff > Math.PI) diff -= Math.PI * 2;
  while (diff < -Math.PI) diff += Math.PI * 2;
  return current + diff * (1 - Math.exp(-lambda * dt));
}

export const PREVIEW_INPUT: InputFrame = { held: 0, pressed: 0, dirX: 0, dirY: 0 };
