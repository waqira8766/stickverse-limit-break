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
import type { FighterRig } from './Rig';
import type { Battle } from '../combat/Battle';
import type { EventBus } from '../core/Events';
import { clamp, damp } from '../core/math';
import type { InputFrame } from '../input/InputFrame';
import { BTN } from '../input/InputFrame';

export interface FighterViewEvents {
  onKO?: (view: FighterView, sim: FighterSim) => void;
  onAttack?: (view: FighterView, sim: FighterSim) => void;
}

export interface ViewOptions {
  scene: Scene;
  eventBus: EventBus;
  shadowTexture: Texture;
  outlines: boolean;
  castShadows: boolean;
  onKO?: (view: FighterView, sim: FighterSim) => void;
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
        this.rig.root.visible = false;
        this.opts.onKO?.(this, sim);
      }
      this.shadow.visible = false;
      return;
    }
    this.koHandled = false;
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
        this.opts.onAttack?.(this, sim);
      }
    } else {
      this.lastMoveId = '';
    }

    if (sim.state === 'transform' && !this.lastTransformState) {
      this.animator.playAction('awaken', { fadeTicks: 2 });
    }
    this.lastTransformState = sim.state === 'transform';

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
    this.group.position.set(x, y, z);
    const targetYaw = sim.facing * (Math.PI / 2 - this.facingCheat);
    this.visualYaw = dampAngle(this.visualYaw, targetYaw, 12, dt);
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
    this.rig.getBone('head');
    void cameraPosition;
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

function dampAngle(current: number, target: number, lambda: number, dt: number): number {
  let diff = target - current;
  while (diff > Math.PI) diff -= Math.PI * 2;
  while (diff < -Math.PI) diff += Math.PI * 2;
  return current + diff * (1 - Math.exp(-lambda * dt));
}

export const PREVIEW_INPUT: InputFrame = { held: 0, pressed: 0, dirX: 0, dirY: 0 };
