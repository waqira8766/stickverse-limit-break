import { MathUtils, PerspectiveCamera, Vector3 } from 'three';
import { CAMERA } from '../core/constants';
import { clamp, damp } from '../core/math';
import type { EventBus } from '../core/Events';
import type { Battle } from '../combat/Battle';

export type CameraMode = 'fight' | 'menu' | 'showcase' | 'cinematic' | 'result';

export class FightCamera {
  readonly camera: PerspectiveCamera;
  readonly position = new Vector3(0, 3.2, 11);
  readonly desired = new Vector3(0, 3.2, 11);
  readonly lookAt = new Vector3(0, 1.1, 0);
  readonly desiredLook = new Vector3(0, 1.1, 0);
  mode: CameraMode = 'menu';
  trauma = 0;
  impactZoom = 0;
  private showcasePosition = new Vector3(0, 0, 0);
  private showcaseFacing = 1;
  private showcaseAngle = 0.3;
  private readonly offsets = new Vector3();
  private disposal: Array<() => void> = [];
  private introProgress = 0;
  private lastBattlePhase = '';
  private reduceMotion = false;

  constructor(private readonly eventBus: EventBus) {
    this.camera = new PerspectiveCamera(CAMERA.fov, window.innerWidth / window.innerHeight, 0.1, 240);
    this.camera.position.copy(this.position);
    this.camera.lookAt(this.lookAt);
    this.disposal.push(
      eventBus.on('shake', ({ strength, ticks }) => {
        this.kick(strength * 0.6, ticks);
      }),
      eventBus.on('hit', (event) => {
        const force = clamp(event.damage / 110, 0.05, 0.8);
        this.kick(force * (event.critical ? 1.25 : 0.75), 12);
        this.impactZoom = Math.min(0.22, this.impactZoom + force * 0.06);
      }),
      eventBus.on('parry', () => {
        this.kick(0.55, 18);
        this.impactZoom = Math.min(0.25, this.impactZoom + 0.08);
      }),
    );
  }

  setSize(width: number, height: number): void {
    this.camera.aspect = width / height;
    this.camera.updateProjectionMatrix();
  }

  setReduceMotion(value: boolean): void {
    this.reduceMotion = value;
  }

  kick(strength: number, ticks = 10): void {
    this.trauma = Math.min(1.2, this.trauma + strength * clamp(ticks / 12, 0.4, 1.4));
  }

  showcase(fighterPosition: Vector3, facing: 1 | -1, instant = false): void {
    this.mode = 'showcase';
    this.showcasePosition.copy(fighterPosition);
    this.showcaseFacing = facing;
    if (instant) this.showcaseAngle = facing === 1 ? -0.45 : 0.45;
  }

  setMode(mode: CameraMode): void {
    this.mode = mode;
  }

  update(dt: number, battle: Battle | null): void {
    if (this.mode === 'showcase') {
      this.updateShowcase(dt);
    } else if (this.mode === 'menu') {
      this.updateMenu(dt);
    } else if (battle) {
      if (battle.cinematic) {
        this.mode = 'cinematic';
        this.updateCinematic(dt, battle);
      } else {
        if (this.mode === 'cinematic') this.mode = battle.phase === 'matchEnd' ? 'result' : 'fight';
        this.updateFight(dt, battle);
      }
    } else {
      this.updateMenu(dt);
    }
    this.applyShake(dt);
    this.camera.position.copy(this.position);
    this.camera.lookAt(this.lookAt);
    this.camera.updateProjectionMatrix();
  }

  private updateFight(dt: number, battle: Battle): void {
    this.mode = battle.phase === 'matchEnd' ? 'result' : 'fight';
    const [a, b] = battle.fighters;
    if (!a || !b) return;
    const midX = (a.x + b.x) * 0.5;
    const midY = Math.max(a.y, b.y) * 0.28;
    const separation = Math.abs(a.x - b.x);
    const high = Math.max(a.y, b.y);
    const distance = clamp(CAMERA.minDistance + separation * 0.26 + high * 0.15, CAMERA.minDistance + 0.4, CAMERA.maxDistance);
    const z = distance;
    const x = midX * 0.72 + 1.0 + Math.sin(battle.tick * 0.0009) * 0.12;
    const y = CAMERA.height + high * 0.22 + Math.sin(battle.tick * 0.0012) * 0.035;

    let stage = 0;
    if (battle.phase === 'intro') stage = 1 - clamp(battle.phaseTicks / 100, 0, 1);
    if (battle.phase === 'roundEnd') stage = -clamp(battle.phaseTicks / 150, 0, 1) * 0.3;
    if (battle.phase === 'matchEnd') stage = -1;
    const push = stage * 1.8;
    this.desired.set(x + push, y + Math.abs(push) * 0.4, z + push * 2.4);
    this.desiredLook.set(midX + 0.1, CAMERA.lookHeight + midY + high * 0.15, 0);

    if (this.reduceMotion) {
      this.desired.x = midX + 1.0;
      this.desired.y = CAMERA.height;
    }

    this.introProgress = 1;
    const lambda = this.mode === 'result' ? 2.4 : battle.phase === 'intro' ? 3.2 : 5.2;
    this.position.x = damp(this.position.x, this.desired.x, lambda, dt);
    this.position.y = damp(this.position.y, this.desired.y, lambda, dt);
    this.position.z = damp(this.position.z, this.desired.z, lambda, dt);
    this.lookAt.x = damp(this.lookAt.x, this.desiredLook.x, 6, dt);
    this.lookAt.y = damp(this.lookAt.y, this.desiredLook.y, 6, dt);
    this.lookAt.z = damp(this.lookAt.z, this.desiredLook.z, 6, dt);
    const targetFov = CAMERA.fov - clamp(separation * 0.28, 0, 4.4) + (battle.phase === 'roundEnd' ? -3 : 0) - this.impactZoom * 30;
    this.camera.fov = damp(this.camera.fov, targetFov, 5, dt);
    this.impactZoom = Math.max(0, this.impactZoom - dt * 0.55);
    this.mode = battle.phase === 'matchEnd' ? 'result' : 'fight';
  }

  private updateCinematic(dt: number, battle: Battle): void {
    const cinematic = battle.cinematic;
    if (!cinematic) return;
    const key = cinematic.cameraKey;
    this.desired.set(key.x, key.y, key.z);
    this.desiredLook.set(key.lookX, key.lookY, key.lookZ);
    this.position.copy(this.desired);
    this.lookAt.copy(this.desiredLook);
    this.camera.fov = key.fov;
    if (key.shake) this.trauma = Math.max(this.trauma, key.shake * 0.3);
    void dt;
  }

  private updateMenu(dt: number): void {
    const time = performance.now() * 0.00012;
    this.desired.set(Math.sin(time) * 1.4 + 0.8, 3.5 + Math.sin(time * 0.7) * 0.2, 12.6);
    this.desiredLook.set(0.2, 1.5, 0);
    this.position.lerp(this.desired, 1 - Math.exp(-1.8 * dt));
    this.lookAt.lerp(this.desiredLook, 1 - Math.exp(-2 * dt));
    this.camera.fov = MathUtils.lerp(this.camera.fov, 40, 1 - Math.exp(-2.4 * dt));
  }

  private updateShowcase(dt: number): void {
    this.showcaseAngle += dt * 0.22;
    const angle = this.showcaseFacing === 1 ? -0.55 + Math.sin(this.showcaseAngle) * 0.24 : 0.55 - Math.sin(this.showcaseAngle) * 0.24;
    const dist = 4.9;
    const y = 1.45;
    this.desired.set(
      this.showcasePosition.x + Math.sin(angle) * dist + this.showcaseFacing * 0.1,
      y + 0.55 + Math.sin(this.showcaseAngle * 0.7) * 0.1,
      this.showcasePosition.z + Math.cos(angle) * dist,
    );
    this.desiredLook.set(this.showcasePosition.x, 1.1, this.showcasePosition.z);
    this.position.lerp(this.desired, 1 - Math.exp(-3 * dt));
    this.lookAt.lerp(this.desiredLook, 1 - Math.exp(-4 * dt));
    this.camera.fov = MathUtils.lerp(this.camera.fov, 33, 1 - Math.exp(-2.5 * dt));
  }

  private applyShake(dt: number): void {
    this.trauma = Math.max(0, this.trauma - dt * (this.reduceMotion ? 3.2 : 1.6));
    this.impactZoom = Math.max(0, this.impactZoom - dt * 0.5);
    if (this.trauma <= 0) return;
    const strength = this.trauma * this.trauma * (this.reduceMotion ? 0.15 : 1);
    const t = performance.now() * 0.001;
    this.offsets.set(
      Math.sin(t * 37.1) * 0.09 * strength + Math.sin(t * 71.3) * 0.025 * strength,
      Math.sin(t * 43.7) * 0.075 * strength,
      Math.sin(t * 59.3) * 0.045 * strength,
    );
    this.position.add(this.offsets);
    this.lookAt.x += this.offsets.x * 0.25;
    this.lookAt.y += this.offsets.y * 0.3;
  }

  get isCinematic(): boolean {
    return this.mode === 'cinematic';
  }

  dispose(): void {
    this.disposal.forEach((fn) => fn());
    this.disposal = [];
  }
}
