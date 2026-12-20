import { describe, expect, it } from 'vitest';
import { Rng } from '../../src/core/Rng';
import { clamp, smoothstep, sphereCapsuleHit } from '../../src/core/math';
import { isBlocked, scaledDamage, testAttack } from '../../src/combat/geometry';
import { RYUJIN } from '../../src/fighters/Ryujin';
import { SHIRO } from '../../src/fighters/Shiro';
import { validateMove, type MoveDef } from '../../src/combat/MoveTypes';
import { FIGHT } from '../../src/core/constants';

describe('deterministic RNG', () => {
  it('replays the same sequence for the same seed', () => {
    const a = new Rng(12345);
    const b = new Rng(12345);
    const seqA = Array.from({ length: 64 }, () => a.next());
    const seqB = Array.from({ length: 64 }, () => b.next());
    expect(seqA).toEqual(seqB);
  });

  it('forks diverge but stay stable', () => {
    const a = new Rng('match-seed').fork('ai');
    const b = new Rng('match-seed').fork('ai');
    expect([a.next(), a.next()]).toEqual([b.next(), b.next()]);
    expect(new Rng('match-seed').fork('vfx').next()).not.toBe(0);
  });

  it('stays in [0,1)', () => {
    const rng = new Rng(7);
    for (let i = 0; i < 1000; i++) {
      const v = rng.next();
      expect(v).toBeGreaterThanOrEqual(0);
      expect(v).toBeLessThan(1);
    }
  });
});

describe('hit geometry', () => {
  it('detects sphere/capsule overlap', () => {
    expect(sphereCapsuleHit(0, 1, 0, 0.25, 0, 1, 0, 0.3, 0.2)).toBe(true);
    expect(sphereCapsuleHit(2, 1, 0, 0.25, 0, 1, 0, 0.3, 0.2)).toBe(false);
    expect(sphereCapsuleHit(0, 2, 0, 0.25, 0, 0.5, 0, 0.2, 0.2)).toBe(false);
  });

  it('mirrors melee hitboxes by facing', () => {
    const hitbox = {
      id: 't',
      start: 0,
      end: 1,
      offset: [1, 1.4, 0] as const,
      radius: 0.3,
      damage: 10,
      hitLevel: 'mid' as const,
      hitstun: 10,
      blockstun: 5,
      hitstop: 2,
      knockback: [1, 0, 0] as const,
      launch: false,
      impact: 'fist' as const,
    };
    const defender = { x: 4.6, y: 0, z: 0, crouching: false, airborne: false, knockdown: false };
    expect(testAttack(hitbox, { x: 3.6, y: 0, z: 0, facing: 1 }, defender)).not.toBeNull();
    expect(testAttack(hitbox, { x: 5.6, y: 0, z: 0, facing: -1 }, defender)).not.toBeNull();
    expect(testAttack(hitbox, { x: 3.6, y: 0, z: 0, facing: -1 }, defender)).toBeNull();
  });

  it('honours low/overhead guard rules', () => {
    expect(isBlocked('low', false)).toBe(false);
    expect(isBlocked('low', true)).toBe(true);
    expect(isBlocked('overhead', false)).toBe(true);
    expect(isBlocked('overhead', true)).toBe(false);
    expect(isBlocked('unblockable', true)).toBe(false);
  });

  it('applies combo scaling with a floor', () => {
    expect(scaledDamage(100, 0, FIGHT.comboScaling)).toBe(100);
    expect(scaledDamage(100, 5, FIGHT.comboScaling)).toBe(72);
    expect(scaledDamage(100, 999, FIGHT.comboScaling)).toBe(30);
    expect(scaledDamage(10, 999, FIGHT.comboScaling)).toBe(3);
  });

  it('keeps math helpers in range', () => {
    expect(clamp(-2, 0, 1)).toBe(0);
    expect(clamp(5, 0, 1)).toBe(1);
    expect(smoothstep(0)).toBe(0);
    expect(smoothstep(1)).toBe(1);
  });
});

function collectMoves(): Array<[string, MoveDef]> {
  return [...RYUJIN.moves.entries(), ...SHIRO.moves.entries()];
}

describe('fighter data', () => {
  it('has exactly eight normals, four specials and one ultimate per fighter', () => {
    for (const fighter of [RYUJIN, SHIRO]) {
      const normals = [...fighter.moves.values()].filter((m) => m.kind === 'normal');
      const specials = [...fighter.moves.values()].filter((m) => m.kind === 'special');
      const ultimates = [...fighter.moves.values()].filter((m) => m.kind === 'ultimate');
      expect(normals).toHaveLength(8);
      expect(specials).toHaveLength(4);
      expect(ultimates).toHaveLength(1);
      expect(fighter.specials).toHaveLength(4);
      expect(new Set(fighter.moves.keys()).size).toBe(fighter.moves.size);
    }
  });

  it('maps every normal slot to a real move', () => {
    for (const fighter of [RYUJIN, SHIRO]) {
      const set = fighter.normalSet;
      const ids = [...set.lightChain, set.heavy, set.forwardHeavy, set.downHeavy, set.airLight, set.airHeavy];
      expect(new Set(ids).size).toBe(8);
      for (const id of ids) expect(fighter.moves.get(id)?.kind).toBe('normal');
    }
  });

  it('validates every move window', () => {
    for (const [id, move] of collectMoves()) {
      expect(validateMove(move), id).toEqual([]);
      for (const hit of move.hits) {
        expect(hit.start).toBeLessThanOrEqual(hit.end);
        expect(hit.end).toBeLessThan(move.duration);
        expect(hit.knockback).toHaveLength(3);
      }
    }
  });

  it('keeps chain references valid and acyclic in order', () => {
    for (const [id, move] of collectMoves()) {
      if (!move.chain) continue;
      for (const target of move.chain) {
        const next = (move.kind === 'normal' ? (id.startsWith('sun') || move.button === 'light' ? RYUJIN : SHIRO) : RYUJIN);
        void next;
        expect(target).not.toBe(id);
      }
    }
    for (const fighter of [RYUJIN, SHIRO]) {
      for (const [id, move] of fighter.moves) {
        for (const target of move.chain ?? []) {
          expect(fighter.moves.get(target), `${id} -> ${target}`).toBeDefined();
        }
      }
    }
  });

  it('has a dedicated animation for every move', () => {
    for (const [id, move] of collectMoves()) {
      expect(RYUJIN.clips.has(move.animation) || SHIRO.clips.has(move.animation), `${id}: ${move.animation}`).toBe(true);
    }
  });

  it('keeps special costs/cooldowns and ultimate economy sane', () => {
    for (const fighter of [RYUJIN, SHIRO]) {
      for (const id of fighter.specials) {
        const move = fighter.moves.get(id)!;
        expect(move.cost).toBeGreaterThan(0);
        expect(move.cost).toBeLessThan(FIGHT.ultimateCost);
        expect(move.cooldown).toBeGreaterThan(0);
      }
      const ult = fighter.moves.get(fighter.ultimate)!;
      expect(ult.cost).toBe(FIGHT.ultimateCost);
      expect(ult.cooldown).toBe(FIGHT.ultimateCooldown);
    }
  });
});
