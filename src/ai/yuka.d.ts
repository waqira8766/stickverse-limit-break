/**
 * Minimal ambient typings for Yuka 0.7.8 (MIT).
 *
 * Yuka ships as plain ESM without declaration files. The AI only needs the
 * steering surface below; keeping the shim narrow means an untyped/3rd-party
 * boundary stays contained to this file instead of leaking `any` into the
 * combat code.
 */
declare module 'yuka' {
  export class Vector3 {
    x: number;
    y: number;
    z: number;
    constructor(x?: number, y?: number, z?: number);
    set(x: number, y: number, z: number): this;
    copy(v: Vector3): this;
    clone(): Vector3;
    add(v: Vector3): this;
    sub(v: Vector3): this;
    subVectors(a: Vector3, b: Vector3): this;
    multiplyScalar(scalar: number): this;
    length(): number;
    squaredLength(): number;
    normalize(): this;
    distanceTo(v: Vector3): number;
    squaredDistanceTo(v: Vector3): number;
  }

  export class GameEntity {
    position: Vector3;
    boundingRadius: number;
    constructor();
  }

  export class MovingEntity extends GameEntity {
    velocity: Vector3;
    maxSpeed: number;
    maxForce: number;
    updateOrientation: boolean;
    update(delta: number): this;
    getSpeed(): number;
  }

  export class Vehicle extends MovingEntity {
    mass: number;
    steering: SteeringManager;
    constructor();
    update(delta: number): this;
  }

  export class SteeringBehavior {
    active: boolean;
    weight: number;
  }

  export class ArriveBehavior extends SteeringBehavior {
    target: Vector3;
    deceleration: number;
    tolerance: number;
    constructor(target?: Vector3, deceleration?: number, tolerance?: number);
  }

  export class SeekBehavior extends SteeringBehavior {
    target: Vector3;
    constructor(target?: Vector3);
  }

  export class FleeBehavior extends SteeringBehavior {
    target: Vector3;
    panicDistance: number;
    constructor(target?: Vector3, panicDistance?: number);
  }

  export class ObstacleAvoidanceBehavior extends SteeringBehavior {
    obstacles: GameEntity[];
    brakingWeight: number;
    dBoxMinLength: number;
    constructor(obstacles?: GameEntity[]);
  }

  export class SteeringManager {
    add(behavior: SteeringBehavior): this;
    remove(behavior: SteeringBehavior): this;
    clear(): void;
  }
}
