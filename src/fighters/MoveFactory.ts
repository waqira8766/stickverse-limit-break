import type { AttackWindow, MoveDef } from '../combat/MoveTypes';

export interface HitPartial extends Partial<AttackWindow> {
  id: string;
  start: number;
  end: number;
  offset: readonly [number, number, number];
  radius: number;
  damage: number;
}

export function hit(partial: HitPartial): AttackWindow {
  return {
    hitLevel: 'mid',
    hitstun: 18,
    blockstun: 10,
    hitstop: 5,
    knockback: [3, 0, 0],
    launch: false,
    impact: 'fist',
    ...partial,
  };
}

export interface MovePartial extends Omit<MoveDef, 'hits'> {
  hits: readonly AttackWindow[];
}

export function move(def: MovePartial): MoveDef {
  return { ...def };
}
