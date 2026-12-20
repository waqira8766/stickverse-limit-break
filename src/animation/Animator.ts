import { Euler, MathUtils, Quaternion } from 'three';
import { clamp, smoothstep } from '../core/math';
import type { FighterRig } from '../fighters/Rig';
import { blendPose, copyPose, makeEmptyPose } from './Pose';
import type { AnimatorSnapshot, BoneName, ClipPlayOptions, LocomotionState } from './types';
import type { CompiledClip } from './Pose';

const scratchEuler = new Euler();
const scratchQuat = new Quaternion();

export interface AnimationContext {
  vy: number;
  vx: number;
  facing: 1 | -1;
  speed: number;
  energy: number;
  transformed: boolean;
  opponentDirection: number;
  time: number;
}

export class FighterAnimator {
  readonly clips: Map<string, CompiledClip>;
  private readonly rig: FighterRig;
  private baseClip: CompiledClip;
  private baseId: string;
  private baseTick = 0;
  private action: CompiledClip | null = null;
  private actionId: string | null = null;
  private actionTick = 0;
  private actionSpeed = 1;
  private lastActionId: string | null = null;
  private readonly target = makeEmptyPose();
  private readonly finalPose = makeEmptyPose();
  private readonly fromPose = makeEmptyPose();
  private transitionTicks = 0;
  private transitionT = 0;
  private actionFinished = false;
  private frozen = false;
  private locomotionMode: LocomotionState['mode'] = 'idle';

  constructor(rig: FighterRig, clips: Map<string, CompiledClip>) {
    this.rig = rig;
    this.clips = clips;
    this.baseClip = clips.get('idle') ?? clips.values().next().value!;
    this.baseId = this.baseClip.id;
  }

  get currentBase(): string {
    return this.baseId;
  }

  get currentAction(): string | null {
    return this.actionId;
  }

  get lastAction(): string | null {
    return this.lastActionId;
  }

  get finished(): boolean {
    return this.actionFinished;
  }

  get progress(): number {
    return this.action ? clamp(this.actionTick / this.action.length, 0, 1) : 0;
  }

  get actionTicks(): number {
    return this.actionTick;
  }

  setFrozen(frozen: boolean): void {
    this.frozen = frozen;
  }

  setBase(id: string, fadeTicks = 6): void {
    if (id === this.baseId) return;
    const next = this.clips.get(id);
    if (!next) return;
    if (!this.action && this.baseClip) {
      copyPose(this.fromPose, this.finalPose);
      this.transitionTicks = Math.max(0, fadeTicks);
      this.transitionT = 0;
    }
    this.baseId = id;
    this.baseClip = next;
    this.baseTick = 0;
  }

  playAction(id: string, options: ClipPlayOptions = {}): boolean {
    const clip = this.clips.get(id);
    if (!clip) {
      console.warn(`[Animator] Missing clip ${id}`);
      return false;
    }
    if (this.actionId === id && !options.restart && this.action) return false;
    copyPose(this.fromPose, this.finalPose);
    this.transitionTicks = Math.max(0, options.fadeTicks ?? 2);
    this.transitionT = 0;
    this.action = clip;
    this.actionId = id;
    this.lastActionId = id;
    this.actionTick = 0;
    this.actionSpeed = options.speed ?? 1;
    this.actionFinished = false;
    return true;
  }

  clearAction(fadeTicks = 7): void {
    if (!this.action) return;
    copyPose(this.fromPose, this.finalPose);
    this.transitionTicks = Math.max(0, fadeTicks);
    this.transitionT = 0;
    this.action = null;
    this.actionId = null;
    this.actionTick = 0;
    this.actionFinished = false;
  }

  chooseLocomotion(mode: LocomotionState['mode'], speed: number, vy: number): string {
    switch (mode) {
      case 'run':
        return speed > 3.6 ? 'run' : 'walk';
      case 'air':
        return vy > -2 ? 'airUp' : 'airDown';
      case 'crouch':
        return 'crouch';
      case 'dash':
        return 'dash';
      case 'block':
        return 'block';
      case 'charge':
        return 'charge';
      case 'win':
        return 'win';
      case 'intro':
        return 'intro';
      case 'ko':
        return 'launched';
      case 'stun':
        return 'hitLight';
      case 'idle':
      default:
        return 'idle';
    }
  }

  setLocomotion(mode: LocomotionState['mode'], speed: number, vy: number, fade = 5): void {
    this.locomotionMode = mode;
    const desired = this.chooseLocomotion(mode, speed, vy);
    if (desired !== this.baseId) this.setBase(desired, fade);
  }

  update(context: AnimationContext, ticks = 1): void {
    if (this.frozen) return;
    this.actionFinished = false;
    this.baseTick += ticks;
    if (this.action) {
      this.actionTick += ticks * this.actionSpeed;
      if (this.actionTick >= this.action.length) {
        // Hold the final authored pose for a single tick, then hand back to locomotion.
        this.actionFinished = true;
        copyPose(this.fromPose, this.finalPose);
        this.transitionTicks = 7;
        this.transitionT = 0;
        this.lastActionId = this.action.id;
        this.action = null;
        this.actionId = null;
        this.actionTick = 0;
      } else {
        this.action.evaluate(this.actionTick, this.target);
        this.compose(context);
        return;
      }
    }
    this.baseClip.evaluate(this.baseTick, this.target);
    this.compose(context);
  }

  private compose(context: AnimationContext): void {
    if (this.transitionTicks > 0 && this.transitionT < this.transitionTicks) {
      this.transitionT += 1;
      const w = smoothstep(this.transitionT / this.transitionTicks);
      blendPose(this.finalPose, this.fromPose, this.target, w);
    } else {
      copyPose(this.finalPose, this.target);
    }
    this.apply(context);
  }

  private apply(context: AnimationContext): void {
    const bones = this.rig.bones;
    for (const [name, bone] of bones) {
      const q = this.finalPose.rotations[name];
      if (q) bone.quaternion.copy(q);
    }
    // Secondary motion: hair and cloth trail against movement. Presentation only.
    const speed = context.speed;
    const time = context.time;
    const drag = clamp(speed / 10, 0, 1);
    const lateral = clamp(context.vx * 0.08, -0.7, 0.7);
    const bounce = Math.sin(time * 0.09) * 0.04;
    const applyOffset = (boneName: BoneName, x: number, y: number, z: number) => {
      const bone = bones.get(boneName);
      if (!bone) return;
      scratchEuler.set(x, y, z, 'XYZ');
      scratchQuat.setFromEuler(scratchEuler);
      bone.quaternion.multiply(scratchQuat);
    };
    applyOffset('hairBack', -drag * 0.5 - lateral * 0.2 + bounce, 0, lateral * 0.4);
    applyOffset('hairL', -drag * 0.35 + bounce * 0.7, 0, drag * 0.25 + lateral * 0.2);
    applyOffset('hairR', -drag * 0.35 - bounce * 0.7, 0, -drag * 0.25 + lateral * 0.2);
    applyOffset('coatL', drag * 0.8 + bounce, 0, lateral * 0.5);
    applyOffset('coatR', drag * 0.8 - bounce, 0, lateral * 0.5);
    applyOffset('sash', drag * 0.7 + bounce, 0, lateral * 0.4);
    applyOffset('bandTail', drag * 0.55 + bounce, 0, lateral * 0.6);

    // The fighters are models facing +Z; the camera sees a 3/4 view. Keep the
    // head turned a touch toward the lens for readable eyes without changing hitboxes.
    const head = bones.get('head');
    if (head) {
      // A larger head cheat than the torso keeps the face readable in the 3/4 fight camera.
      const yaw = MathUtils.clamp(-context.facing * 0.78, -0.85, 0.85);
      scratchEuler.set(-0.03, yaw, 0, 'XYZ');
      scratchQuat.setFromEuler(scratchEuler);
      head.quaternion.multiply(scratchQuat);
    }

    // Keep the rig's authored vertical offset separate from fighter physics.
    this.rig.skeletonRoot.position.y = this.finalPose.rootY;
    this.rig.update(1 / 60, context.energy, context.transformed, context.time * 16.666);
  }

  snapshot(): AnimatorSnapshot {
    return {
      current: this.baseId,
      previous: this.actionId,
      localTick: this.actionId ? this.actionTick : this.baseTick,
      fade: this.transitionTicks > 0 ? this.transitionT / this.transitionTicks : 1,
      frozen: this.frozen,
    };
  }
}

