import { MathUtils, PerspectiveCamera, Vector3 } from 'three';
import { CAMERA, ARENA } from '../core/constants';
import { clamp, damp } from '../core/math';
import type { EventBus } from '../core/Events';
import type { Battle } from '../combat/Battle';
import type { CinematicDirector } from '../abilities/Cinematics';

/** Camera modes for different game states */
export type CameraMode = 'fight' | 'menu' | 'showcase' | 'cinematic' | 'result';

/** Safe framing bounds to prevent camera from showing areas outside the arena */
const SAFE_FRAME_BOUNDS = {
  minX: -10,
  maxX: 10,
  minY: 0.5,
  maxY: 8,
  minZ: 5,
  maxZ: 20,
} as const;

/** Framing constants for different aspect ratios */
const ASPECT_RATIO_THRESHOLDS = {
  narrow: 1.3,  // e.g., 390x844 = 0.462, but we check width/height
  wide: 1.8,
} as const;

/** Teleport detection threshold - if fighter moves more than this in one frame, snap camera */
const TELEPORT_THRESHOLD = 3.0;

/** Height multiplier for tall forms (transformed fighters) */
const TALL_FORM_HEIGHT_MULTIPLIER = 1.4;

/** Result camera configuration */
const RESULT_CAMERA = {
  distance: 8,
  height: 3.5,
  lookHeight: 1.2,
  fov: 36,
} as const;

export class FightCamera {
  readonly camera: PerspectiveCamera;
  
  // Current position and look targets
  readonly position = new Vector3(0, 3.2, 11);
  readonly desired = new Vector3(0, 3.2, 11);
  readonly lookAt = new Vector3(0, 1.1, 0);
  readonly desiredLook = new Vector3(0, 1.1, 0);
  
  // State
  mode: CameraMode = 'menu';
  trauma = 0;
  impactZoom = 0;
  
  // Showcase state
  private showcasePosition = new Vector3(0, 0, 0);
  private showcaseFacing: 1 | -1 = 1;
  private showcaseAngle = 0.3;
  
  // Internal state
  private readonly offsets = new Vector3();
  private disposal: Array<() => void> = [];
  private introProgress = 0;
  private lastBattlePhase = '';
  private reduceMotion = false;
  
  // Teleport detection
  private lastFighterPositions: [number, number] | null = null;
  
  // Aspect ratio tracking
  private aspectRatio = 1;
  private isNarrowAspect = false;
  
  // Shake state (deterministic via tick-based RNG simulation)
  private shakeTime = 0;
  private shakeSeed = 0;

  constructor(private readonly eventBus: EventBus) {
    this.camera = new PerspectiveCamera(CAMERA.fov, 1, 0.1, 240);
    this.camera.position.copy(this.position);
    this.camera.lookAt(this.lookAt);
    
    // Subscribe to events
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
      eventBus.on('letterbox', ({ amount }) => {
        // Letterbox affects safe framing bounds
        this.isNarrowAspect = amount > 0.3;
      }),
    );
  }

  setSize(width: number, height: number): void {
    this.aspectRatio = width / height;
    this.camera.aspect = this.aspectRatio;
    this.isNarrowAspect = this.aspectRatio < ASPECT_RATIO_THRESHOLDS.narrow;
    this.camera.updateProjectionMatrix();
  }

  setReduceMotion(value: boolean): void {
    this.reduceMotion = value;
  }

  kick(strength: number, ticks = 10): void {
    this.trauma = Math.min(1.2, this.trauma + strength * clamp(ticks / 12, 0.4, 1.4));
    // Increment seed for deterministic shake pattern
    this.shakeSeed++;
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

  /**
   * Update camera state. dt is in seconds (wall-clock time for presentation).
   * battle is null when not in a match.
   */
  update(dt: number, battle: Battle | null): void {
    // Clear offsets from previous frame
    this.offsets.set(0, 0, 0);
    
    // Update based on mode
    if (this.mode === 'showcase') {
      this.updateShowcase(dt);
    } else if (this.mode === 'menu') {
      this.updateMenu(dt);
    } else if (battle) {
      if (battle.cinematic) {
        this.mode = 'cinematic';
        this.updateCinematic(dt, battle);
      } else {
        // Handle mode transitions
        if (this.mode === 'cinematic') {
          this.mode = battle.phase === 'matchEnd' ? 'result' : 'fight';
        }
        this.updateFight(dt, battle);
      }
    } else {
      this.updateMenu(dt);
    }
    
    // Apply shake after position is set
    this.applyShake(dt);
    
    // Apply position to camera
    this.camera.position.copy(this.position);
    this.camera.lookAt(this.lookAt);
    this.camera.updateProjectionMatrix();
    
    // Decay impact zoom
    this.impactZoom = Math.max(0, this.impactZoom - dt * 0.55);
  }

  private updateFight(dt: number, battle: Battle): void {
    const [a, b] = battle.fighters;
    if (!a || !b) return;

    // Update mode based on battle phase
    this.mode = battle.phase === 'matchEnd' ? 'result' : 'fight';
    
    // Calculate framing based on fighter positions
    const midX = (a.x + b.x) * 0.5;
    const midY = Math.max(a.y, b.y) * 0.28;
    const separation = Math.abs(a.x - b.x);
    const high = Math.max(a.y, b.y);
    
    // Detect teleports by checking large position changes
    const currentPositions: [number, number] = [a.x, b.x];
    if (this.lastFighterPositions) {
      const aDelta = Math.abs(a.x - this.lastFighterPositions[0]);
      const bDelta = Math.abs(b.x - this.lastFighterPositions[1]);
      if (aDelta > TELEPORT_THRESHOLD || bDelta > TELEPORT_THRESHOLD) {
        // Teleport detected - will snap to new position after calculating desired
        this.lastFighterPositions = currentPositions;
        return this.updateFightWithTeleport(dt, battle, midX, midY, separation, high);
      }
    }
    this.lastFighterPositions = currentPositions;
    
    // Check for tall forms (transformed fighters)
    const aIsTall = a.transformed || a.y > 1.5;
    const bIsTall = b.transformed || b.y > 1.5;
    const hasTallForm = aIsTall || bIsTall;
    const heightMultiplier = hasTallForm ? TALL_FORM_HEIGHT_MULTIPLIER : 1.0;

    // Calculate desired camera distance based on separation and height
    const baseDistance = CAMERA.minDistance + separation * 0.26 + high * 0.15;
    const distance = clamp(
      baseDistance * heightMultiplier,
      CAMERA.minDistance + 0.4,
      CAMERA.maxDistance
    );
    
    // Adjust for narrow aspect ratios - pull back slightly
    const aspectMultiplier = this.isNarrowAspect ? 1.1 : 1.0;
    const z = distance * aspectMultiplier;
    
    // Calculate X position with subtle sway
    const x = midX * 0.72 + 1.0 + Math.sin(battle.tick * 0.0009) * 0.12;
    
    // Calculate Y position with height adjustment for tall forms
    const y = CAMERA.height * heightMultiplier + high * 0.22 + Math.sin(battle.tick * 0.0012) * 0.035;
    
    // Phase-based camera adjustments
    let stage = 0;
    if (battle.phase === 'intro') stage = 1 - clamp(battle.phaseTicks / 100, 0, 1);
    if (battle.phase === 'roundEnd') stage = -clamp(battle.phaseTicks / 150, 0, 1) * 0.3;
    if (battle.phase === 'matchEnd') stage = -1;
    
    const push = stage * 1.8;
    this.desired.set(
      x + push,
      y + Math.abs(push) * 0.4,
      z + push * 2.4
    );
    
    // Look at point - adjust for tall forms
    this.desiredLook.set(
      midX + 0.1,
      CAMERA.lookHeight + midY + high * 0.15,
      0
    );

    // Reduce motion mode - static camera
    if (this.reduceMotion) {
      this.desired.x = midX + 1.0;
      this.desired.y = CAMERA.height * heightMultiplier;
      this.desired.z = distance * aspectMultiplier;
      this.desiredLook.set(midX, CAMERA.lookHeight, 0);
    }

    // Result mode - focus on winner
    if (battle.phase === 'matchEnd' && battle.winner !== null) {
      this.updateResultCamera(dt, battle);
      return;
    }

    this.introProgress = 1;
    
    // Smoothing parameters
    const lambda = this.mode === 'result' ? 2.4 : battle.phase === 'intro' ? 3.2 : 5.2;
    
    // Apply damping with safe bounds
    this.position.x = clamp(
      damp(this.position.x, this.desired.x, lambda, dt),
      SAFE_FRAME_BOUNDS.minX,
      SAFE_FRAME_BOUNDS.maxX
    );
    this.position.y = clamp(
      damp(this.position.y, this.desired.y, lambda, dt),
      SAFE_FRAME_BOUNDS.minY,
      SAFE_FRAME_BOUNDS.maxY
    );
    this.position.z = clamp(
      damp(this.position.z, this.desired.z, lambda, dt),
      SAFE_FRAME_BOUNDS.minZ,
      SAFE_FRAME_BOUNDS.maxZ
    );
    
    this.lookAt.x = damp(this.lookAt.x, this.desiredLook.x, 6, dt);
    this.lookAt.y = damp(this.lookAt.y, this.desiredLook.y, 6, dt);
    this.lookAt.z = damp(this.lookAt.z, this.desiredLook.z, 6, dt);
    
    // FOV adjustment based on separation and phase
    const targetFov = CAMERA.fov - clamp(separation * 0.28, 0, 4.4) + 
      (battle.phase === 'roundEnd' ? -3 : 0) - 
      this.impactZoom * 30;
    this.camera.fov = damp(this.camera.fov, targetFov, 5, dt);
  }

  /**
   * Special update for when teleport is detected - snaps camera to new position
   */
  private updateFightWithTeleport(dt: number, battle: Battle, midX: number, midY: number, separation: number, high: number): void {
    const [a, b] = battle.fighters;
    if (!a || !b) return;
    
    // Check for tall forms (transformed fighters)
    const aIsTall = a.transformed || a.y > 1.5;
    const bIsTall = b.transformed || b.y > 1.5;
    const hasTallForm = aIsTall || bIsTall;
    const heightMultiplier = hasTallForm ? TALL_FORM_HEIGHT_MULTIPLIER : 1.0;

    // Calculate desired camera distance based on separation and height
    const baseDistance = CAMERA.minDistance + separation * 0.26 + high * 0.15;
    const distance = clamp(
      baseDistance * heightMultiplier,
      CAMERA.minDistance + 0.4,
      CAMERA.maxDistance
    );
    
    // Adjust for narrow aspect ratios - pull back slightly
    const aspectMultiplier = this.isNarrowAspect ? 1.1 : 1.0;
    const z = distance * aspectMultiplier;
    
    // Calculate X position with subtle sway
    const x = midX * 0.72 + 1.0 + Math.sin(battle.tick * 0.0009) * 0.12;
    
    // Calculate Y position with height adjustment for tall forms
    const y = CAMERA.height * heightMultiplier + high * 0.22 + Math.sin(battle.tick * 0.0012) * 0.035;
    
    // Phase-based camera adjustments
    let stage = 0;
    if (battle.phase === 'intro') stage = 1 - clamp(battle.phaseTicks / 100, 0, 1);
    if (battle.phase === 'roundEnd') stage = -clamp(battle.phaseTicks / 150, 0, 1) * 0.3;
    if (battle.phase === 'matchEnd') stage = -1;
    
    const push = stage * 1.8;
    this.desired.set(
      x + push,
      y + Math.abs(push) * 0.4,
      z + push * 2.4
    );
    
    // Look at point - adjust for tall forms
    this.desiredLook.set(
      midX + 0.1,
      CAMERA.lookHeight + midY + high * 0.15,
      0
    );
    
    // Reduce motion mode - static camera
    if (this.reduceMotion) {
      this.desired.x = midX + 1.0;
      this.desired.y = CAMERA.height * heightMultiplier;
      this.desired.z = distance * aspectMultiplier;
      this.desiredLook.set(midX, CAMERA.lookHeight, 0);
    }
    
    // Snap to desired position immediately for teleport
    this.position.x = this.desired.x;
    this.position.y = this.desired.y;
    this.position.z = this.desired.z;
    this.lookAt.x = this.desiredLook.x;
    this.lookAt.y = this.desiredLook.y;
    this.lookAt.z = this.desiredLook.z;
    
    // Also snap FOV
    const targetFov = CAMERA.fov - clamp(separation * 0.28, 0, 4.4) + 
      (battle.phase === 'roundEnd' ? -3 : 0) - 
      this.impactZoom * 30;
    this.camera.fov = targetFov;
  }

  private updateResultCamera(dt: number, battle: Battle): void {
    const winner = battle.fighters[battle.winner!];
    const loser = battle.fighters[battle.winner! === 0 ? 1 : 0];
    
    // Focus on winner with loser in frame
    const winnerX = winner.x;
    const loserX = loser.x;
    const midX = winnerX * 0.6 + loserX * 0.4;
    const high = Math.max(winner.y, loser.y);
    
    // Result camera is more dramatic
    const distance = RESULT_CAMERA.distance + Math.abs(winnerX - loserX) * 0.15;
    const y = RESULT_CAMERA.height + high * 0.15;
    
    this.desired.set(
      midX * 0.6 + winner.facing * 0.8,
      y,
      distance
    );
    
    this.desiredLook.set(
      midX,
      RESULT_CAMERA.lookHeight + high * 0.1,
      0
    );
    
    // Faster smoothing for result
    const lambda = 3.5;
    this.position.x = damp(this.position.x, this.desired.x, lambda, dt);
    this.position.y = damp(this.position.y, this.desired.y, lambda, dt);
    this.position.z = damp(this.position.z, this.desired.z, lambda, dt);
    
    this.lookAt.x = damp(this.lookAt.x, this.desiredLook.x, 8, dt);
    this.lookAt.y = damp(this.lookAt.y, this.desiredLook.y, 8, dt);
    
    // Target FOV for result
    const targetFov = RESULT_CAMERA.fov - this.impactZoom * 25;
    this.camera.fov = damp(this.camera.fov, targetFov, 6, dt);
  }

  private updateCinematic(dt: number, battle: Battle): void {
    const cinematic = battle.cinematic as CinematicDirector | null;
    if (!cinematic) return;
    
    const key = cinematic.cameraKey;
    
    // For cinematic, we want instant snaps to key positions
    // but with optional smoothing for cuts vs transitions
    if (key.cut) {
      // Instant cut
      this.position.set(key.x, key.y, key.z);
      this.lookAt.set(key.lookX, key.lookY, key.lookZ);
      this.camera.fov = key.fov;
    } else {
      // Smooth transition
      this.desired.set(key.x, key.y, key.z);
      this.desiredLook.set(key.lookX, key.lookY, key.lookZ);
      
      const lambda = 8;
      this.position.x = damp(this.position.x, this.desired.x, lambda, dt);
      this.position.y = damp(this.position.y, this.desired.y, lambda, dt);
      this.position.z = damp(this.position.z, this.desired.z, lambda, dt);
      this.lookAt.x = damp(this.lookAt.x, this.desiredLook.x, lambda, dt);
      this.lookAt.y = damp(this.lookAt.y, this.desiredLook.y, lambda, dt);
      this.lookAt.z = damp(this.lookAt.z, this.desiredLook.z, lambda, dt);
      this.camera.fov = damp(this.camera.fov, key.fov, lambda, dt);
    }
    
    // Apply shake from cinematic key
    if (key.shake) {
      this.trauma = Math.max(this.trauma, key.shake * 0.3);
      this.shakeSeed++;
    }
  }

  private updateMenu(dt: number): void {
    // Use deterministic time based on seed for menu animation
    // This ensures consistent animation even if frame rate varies
    this.shakeTime += dt;
    const time = this.shakeTime * 0.00012;
    
    this.desired.set(
      Math.sin(time) * 1.4 + 0.8,
      3.5 + Math.sin(time * 0.7) * 0.2,
      12.6
    );
    this.desiredLook.set(0.2, 1.5, 0);
    
    // Smooth interpolation for menu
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

  /**
   * Apply camera shake. Uses deterministic noise based on seed and time.
   * This ensures shake is consistent across runs while still being visually interesting.
   */
  private applyShake(dt: number): void {
    this.trauma = Math.max(0, this.trauma - dt * (this.reduceMotion ? 3.2 : 1.6));
    this.impactZoom = Math.max(0, this.impactZoom - dt * 0.5);
    
    if (this.trauma <= 0) return;
    
    // Use seed-based deterministic noise
    const t = this.shakeTime * 1000 + this.shakeSeed * 100;
    const strength = this.trauma * this.trauma * (this.reduceMotion ? 0.15 : 1);
    
    // Simple deterministic noise using seed
    const noiseX1 = this.hash(this.shakeSeed * 37 + Math.floor(t)) / 0x7fffffff;
    const noiseX2 = this.hash(this.shakeSeed * 71 + Math.floor(t * 1.5)) / 0x7fffffff;
    const noiseY = this.hash(this.shakeSeed * 43 + Math.floor(t * 0.7)) / 0x7fffffff;
    const noiseZ = this.hash(this.shakeSeed * 59 + Math.floor(t * 1.2)) / 0x7fffffff;
    
    this.offsets.set(
      (noiseX1 * 2 - 1) * 0.09 * strength + (noiseX2 * 2 - 1) * 0.025 * strength,
      (noiseY * 2 - 1) * 0.075 * strength,
      (noiseZ * 2 - 1) * 0.045 * strength,
    );
    
    this.position.add(this.offsets);
    this.lookAt.x += this.offsets.x * 0.25;
    this.lookAt.y += this.offsets.y * 0.3;
  }

  /**
   * Simple deterministic hash function for noise generation.
   * Based on Thomas Wang's 32-bit integer hash.
   */
  private hash(x: number): number {
    x = (x ^ 61) ^ (x >>> 16);
    x = x + (x << 3);
    x = x ^ (x >>> 4);
    x = x * 0x27d4eb2d;
    x = x ^ (x >>> 15);
    return x;
  }

  get isCinematic(): boolean {
    return this.mode === 'cinematic';
  }

  /**
   * Reset camera to initial state. Useful when starting a new match.
   */
  reset(): void {
    this.position.set(0, 3.2, 11);
    this.desired.set(0, 3.2, 11);
    this.lookAt.set(0, 1.1, 0);
    this.desiredLook.set(0, 1.1, 0);
    this.trauma = 0;
    this.impactZoom = 0;
    this.lastFighterPositions = null;
    this.shakeTime = 0;
    this.shakeSeed = 0;
    this.camera.fov = CAMERA.fov;
    this.camera.updateProjectionMatrix();
  }

  dispose(): void {
    this.disposal.forEach((fn) => fn());
    this.disposal = [];
  }
}
