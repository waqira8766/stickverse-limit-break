import { describe, expect, it } from 'vitest';
import { Battle } from '../combat/Battle';
import { EventBus } from '../core/Events';
import { BTN, InputManager, type RawInput } from '../input/InputFrame';
import { RYUJIN } from '../fighters/Ryujin';
import { SHIRO } from '../fighters/Shiro';
import { AdaptiveAI, AISource, DIFFICULTY_PROFILES } from './AdaptiveAI';
import { getMoveBook } from './MoveKnowledge';
import { HabitTracker, type HabitObservation } from './Tracking';

/**
 * Lightweight deterministic checks. The project-wide vitest config is owned by
 * another area and currently includes only tests/unit; these tests are written
 * to run unchanged if src/ai is added to that include list.
 */

const ALLOWED = Object.values(BTN).reduce((mask, bit) => mask | bit, 0) & ~(BTN.Pause | BTN.Start);

function newBattle(seed: number): Battle {
  const battle = new Battle(new EventBus(), { seed });
  battle.startMatch(RYUJIN, SHIRO, { seed });
  return battle;
}

function runFight(seed: number, ticks: number): {
  log: string[];
  snapshot: Array<Record<string, number | string | boolean>>;
} {
  const battle = newBattle(seed);
  const p1 = new AISource(battle, 0, 'ace', seed + 1);
  const p2 = new AISource(battle, 1, 'standard', seed + 2);
  const inputs = new InputManager();
  const log: string[] = [];

  for (let i = 0; i < ticks; i++) {
    const a = inputs.makeFrame(p1);
    const b = inputs.makeFrame(p2);
    log.push(`${a.held}|${a.pressed}|${a.dirX}|${a.dirY}|${b.held}|${b.pressed}|${b.dirX}|${b.dirY}`);
    battle.update(a, b, true);
  }

  return { log, snapshot: battle.fighters.map((f) => f.snapshot()) };
}

function baseObservation(tick: number): HabitObservation {
  return {
    tick,
    distance: 2.4,
    selfHealth: 1000,
    selfState: 'idle',
    selfMoveId: '',
    selfMoveTick: 0,
    selfMoveStartup: 0,
    selfBlockstunTicks: 0,
    selfParryCooldown: 0,
    enemyX: 0,
    enemyY: 0,
    enemyVx: 0,
    enemyVy: 0,
    enemyFacing: -1,
    enemyHealth: 1000,
    enemyState: 'idle',
    enemyStateTicks: 0,
    enemyMoveId: '',
    enemyMoveTick: 0,
    enemyHeld: 0,
    enemyParryCooldown: 0,
    enemyCrouching: false,
    enemyGrounded: true,
    enemyAbility: '',
    enemyMoveKind: '',
  };
}

describe('AdaptiveAI', () => {
  it('is deterministic for a given seed and emits only human button bits', () => {
    const a = runFight(1337, 420);
    const b = runFight(1337, 420);
    expect(b.log).toEqual(a.log);
    expect(b.snapshot).toEqual(a.snapshot);

    for (const line of a.log) {
      const parts = line.split('|').map(Number);
      expect(parts[0] & ~ALLOWED).toBe(0);
      expect(parts[1] & ~ALLOWED).toBe(0);
      expect(parts[4] & ~ALLOWED).toBe(0);
      expect(parts[5] & ~ALLOWED).toBe(0);
      expect(Math.abs(parts[2])).toBeLessThanOrEqual(1);
      expect(Math.abs(parts[3])).toBeLessThanOrEqual(1);
    }
  });

  it('does not mutate fighter or battle state while planning', () => {
    const battle = newBattle(24);
    battle.phase = 'fight';
    battle.phaseTicks = 0;
    for (const fighter of battle.fighters) {
      fighter.state = 'idle';
      fighter.stateTicks = 0;
    }
    const ai = new AdaptiveAI(0, 'limit', 99);
    const before = battle.fighters.map((f) => f.snapshot());
    const phaseBefore = battle.phase;
    const roundBefore = battle.round;

    for (let i = 0; i < 90; i++) {
      battle.tick++;
      const raw: RawInput = ai.tick(battle);
      expect(raw.held & ~ALLOWED).toBe(0);
      expect(raw.latch & ~ALLOWED).toBe(0);
    }

    expect(battle.fighters.map((f) => f.snapshot())).toEqual(before);
    expect(battle.phase).toBe(phaseBefore);
    expect(battle.round).toBe(roundBefore);
  });

  it('builds move knowledge for both fighters', () => {
    for (const definition of [RYUJIN, SHIRO]) {
      const book = getMoveBook(definition);
      expect(book.antiAir.reach).toBeGreaterThan(0.5);
      expect(book.fastestPunish.startup).toBeGreaterThan(0);
      expect(book.projectile?.buttonMask).toBe(BTN.Special1);
      expect(book.low.hitLevels).toContain('low');
      expect(book.overhead.hitLevels).toContain('overhead');
      expect(book.idealRange).toBeGreaterThan(1);
    }
  });

  it('learns block, jump and spacing habits from observations', () => {
    const tracker = new HabitTracker();
    for (let i = 0; i < 720; i++) {
      const obs = baseObservation(i);
      const phase = i % 60;
      if (phase < 18) {
        obs.enemyState = 'block';
        obs.enemyHeld = BTN.Block | BTN.Down;
        obs.enemyCrouching = true;
      }
      if (phase >= 30 && phase < 38) {
        obs.enemyState = 'air';
        obs.enemyY = 1.2;
        obs.enemyGrounded = false;
      }
      if (phase >= 48 && phase < 54) {
        obs.enemyState = 'attack';
        obs.enemyMoveId = 'test_jab';
        obs.enemyMoveKind = 'normal';
        obs.distance = 3.1;
      }
      tracker.observe(obs);
    }
    const habits = tracker.summary();
    expect(habits.blockFrequency).toBeGreaterThan(0.2);
    expect(habits.crouchBlockRatio).toBeGreaterThan(0.5);
    expect(habits.jumpFrequency).toBeGreaterThan(0.5);
    expect(habits.preferredRange).toBeGreaterThan(2.5);
    expect(habits.confidence).toBe(1);
  });

  it('exposes all four difficulty profiles', () => {
    const levels = ['rookie', 'standard', 'ace', 'limit'] as const;
    for (const level of levels) {
      const profile = DIFFICULTY_PROFILES[level];
      expect(profile.reactionTicks).toBeGreaterThan(0);
      expect(profile.parryChance).toBeGreaterThan(0);
      expect(profile.aggression).toBeGreaterThan(0);
    }
    expect(DIFFICULTY_PROFILES.limit.reactionTicks).toBeLessThan(DIFFICULTY_PROFILES.rookie.reactionTicks);
  });
});
