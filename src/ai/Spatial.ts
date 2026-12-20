import { ArriveBehavior, FleeBehavior, GameEntity, ObstacleAvoidanceBehavior, Vector3, Vehicle } from 'yuka';
import { ARENA, FIXED_DT } from '../core/constants';
import { clamp } from '../core/math';

/**
 * Spatial intent for the CPU, backed by Yuka 0.7.8.
 *
 * The fighter simulation is 1D along X, so the Yuka vehicle is used as a
 * continuous velocity planner: it is re-anchored to the real fighter position
 * every tick, then Arrive pulls it toward the desired spacing, Flee pushes it
 * away from the nearest arena wall, and ObstacleAvoidance keeps the shared
 * steering pipeline aware of the boundary colliders. Discrete attack/block
 * decisions still come from AdaptiveAI; this layer only answers "where do I
 * want to stand this tick?".
 *
 * Determinism: the update uses a fixed 1/60 delta, no clocks and no RNG.
 */

export interface SteeringResult {
  /** Planned world X after this step (clamped to the arena). */
  readonly x: number;
  /** Screen-space direction: -1 left, 0 hold, +1 right. */
  readonly dir: -1 | 0 | 1;
  /** Signed planned X velocity in world units per second. */
  readonly velocityX: number;
}

const WALL_MARGIN = 1.7;

export class SteeringIntent {
  private readonly vehicle: Vehicle;
  private readonly arrive: ArriveBehavior;
  private readonly flee: FleeBehavior;
  private readonly avoid: ObstacleAvoidanceBehavior;
  private readonly walls: GameEntity[];

  constructor() {
    this.walls = this.makeWalls();
    this.arrive = new ArriveBehavior(new Vector3(), 0.55, 0.05);
    this.flee = new FleeBehavior(new Vector3(), 1.8);
    this.avoid = new ObstacleAvoidanceBehavior(this.walls);

    this.vehicle = new Vehicle();
    this.vehicle.mass = 1;
    this.vehicle.maxSpeed = 7;
    this.vehicle.maxForce = 42;
    this.vehicle.boundingRadius = 0.34;
    this.vehicle.updateOrientation = true;

    this.arrive.weight = 1;
    this.flee.weight = 2.6;
    this.flee.active = false;
    this.avoid.weight = 0.45;
    this.avoid.dBoxMinLength = 1.4;
    this.avoid.brakingWeight = 0.3;

    this.vehicle.steering.add(this.avoid);
    this.vehicle.steering.add(this.arrive);
    this.vehicle.steering.add(this.flee);
  }

  private makeWalls(): GameEntity[] {
    const walls: GameEntity[] = [];
    for (const x of [ARENA.minX - 1.0, ARENA.maxX + 1.0]) {
      for (const z of [ARENA.minZ - 0.9, ARENA.maxZ + 0.9]) {
        const wall = new GameEntity();
        wall.position.set(x, 0, z);
        wall.boundingRadius = 1.25;
        walls.push(wall);
      }
    }
    return walls;
  }

  reset(x: number): void {
    this.vehicle.position.set(clamp(x, ARENA.minX, ARENA.maxX), 0, 0);
    this.vehicle.velocity.set(0, 0, 0);
    this.arrive.target.set(clamp(x, ARENA.minX + 0.5, ARENA.maxX - 0.5), 0, 0);
    this.flee.active = false;
  }

  /**
   * Advance the steering planner one 60 Hz tick.
   *
   * The yuka vehicle stays in the loop as the continuous planner (arrive
   * target, wall flee, boundary avoidance), but the emitted direction is
   * displacement-driven: arrive's deceleration curve scales desired speed
   * down with distance, which made close-range movement crawl at ~10% of run
   * speed and stalled every approach. The fighter's own velocity `approach()`
   * already smooths starts and stops, so the planner only answers "which way".
   *
   * @param selfX current fighter X (used as the anchor)
   * @param targetX world X the AI wants to occupy
   * @param maxSpeed fighter run speed
   */
  steer(selfX: number, targetX: number, maxSpeed: number): SteeringResult {
    const speed = clamp(maxSpeed, 1, 12);
    this.vehicle.maxSpeed = speed;
    this.vehicle.maxForce = speed * 6;
    this.vehicle.position.set(clamp(selfX, ARENA.minX, ARENA.maxX), 0, 0);

    const target = clamp(targetX, ARENA.minX + 0.45, ARENA.maxX - 0.45);
    this.arrive.target.set(target, 0, 0);

    const leftGap = selfX - ARENA.minX;
    const rightGap = ARENA.maxX - selfX;
    if (leftGap < WALL_MARGIN) {
      this.flee.active = true;
      this.flee.target.set(ARENA.minX - 2, 0, 0);
      this.flee.panicDistance = WALL_MARGIN + 0.7;
    } else if (rightGap < WALL_MARGIN) {
      this.flee.active = true;
      this.flee.target.set(ARENA.maxX + 2, 0, 0);
      this.flee.panicDistance = WALL_MARGIN + 0.7;
    } else {
      this.flee.active = false;
    }

    this.vehicle.update(FIXED_DT);

    // The fighter is the source of truth; never let the planner drift through
    // a boundary even for a single tick.
    this.vehicle.position.x = clamp(this.vehicle.position.x, ARENA.minX + 0.35, ARENA.maxX - 0.35);
    this.vehicle.position.z = clamp(this.vehicle.position.z, ARENA.minZ + 0.5, ARENA.maxZ - 0.5);

    const delta = target - selfX;
    const dir: -1 | 0 | 1 = delta > 0.06 ? 1 : delta < -0.06 ? -1 : 0;
    return { x: this.vehicle.position.x, dir, velocityX: dir * speed };
  }
}
