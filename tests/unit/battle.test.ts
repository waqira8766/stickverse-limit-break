import { beforeEach, describe, expect, it } from 'vitest';
import { EventBus } from '../../src/core/Events';
import { Battle } from '../../src/combat/Battle';
import { RYUJIN } from '../../src/fighters/Ryujin';
import { SHIRO } from '../../src/fighters/Shiro';
import type { InputFrame } from '../../src/input/InputFrame';
import { BTN } from '../../src/input/InputFrame';

const empty: InputFrame = { held: 0, pressed: 0, dirX: 0, dirY: 0 };
const hold = (bits: number): InputFrame => ({ held: bits, pressed: 0, dirX: bits & BTN.Right ? 1 : bits & BTN.Left ? -1 : 0, dirY: 0 });
const press = (bits: number, held = 0): InputFrame => ({ held: held | bits, pressed: bits, dirX: held & BTN.Right ? 1 : 0, dirY: 0 });

function runIntro(battle: Battle): void {
  for (let i = 0; i < 110; i++) battle.update(empty, empty);
}

function simulate(battle: Battle, p1: InputFrame[], p2: InputFrame[]): void {
  const ticks = Math.max(p1.length, p2.length);
  for (let i = 0; i < ticks; i++) {
    battle.update(p1[i] ?? empty, p2[i] ?? empty);
  }
}

describe('Battle integration', () => {
  let battle: Battle;

  beforeEach(() => {
    battle = new Battle(new EventBus(), { seed: 4242 });
    battle.startMatch(RYUJIN, SHIRO);
    runIntro(battle);
  });

  it('leaves intro and starts round one', () => {
    expect(battle.phase).toBe('fight');
    expect(battle.round).toBe(1);
    expect(battle.fighters[0].health).toBe(RYUJIN.stats.maxHealth);
    expect(battle.fighters[1].health).toBe(SHIRO.stats.maxHealth);
  });

  it('lands a light attack after closing the gap', () => {
    const p1: InputFrame[] = [];
    const p2: InputFrame[] = [];
    for (let i = 0; i < 100; i++) {
      p1.push(hold(BTN.Right));
      p2.push(empty);
    }
    p1.push(press(BTN.Light));
    for (let i = 0; i < 40; i++) {
      p1.push(empty);
      p2.push(empty);
    }
    simulate(battle, p1, p2);
    expect(battle.fighters[1].health).toBeLessThan(SHIRO.stats.maxHealth);
    expect(battle.fighters[0].comboHits).toBeGreaterThanOrEqual(1);
  });

  it('blocks a light attack when holding guard', () => {
    const p1: InputFrame[] = [];
    const p2: InputFrame[] = [];
    for (let i = 0; i < 100; i++) {
      p1.push(hold(BTN.Right));
      p2.push(hold(BTN.Block));
    }
    p1.push(press(BTN.Light));
    for (let i = 0; i < 35; i++) {
      p1.push(empty);
      p2.push(hold(BTN.Block));
    }
    simulate(battle, p1, p2);
    expect(battle.fighters[1].state).not.toBe('hitstun');
    expect(battle.fighters[1].health).toBe(SHIRO.stats.maxHealth);
  });

  it('respects meter costs for specials', () => {
    const fighter = battle.fighters[0];
    fighter.meter = 0;
    simulate(battle, [press(BTN.Special1)], [empty]);
    expect(fighter.move).toBeNull();
    fighter.meter = 100;
    simulate(battle, [press(BTN.Special1)], [empty]);
    expect(fighter.move?.id).toBe('solar_lance');
    expect(fighter.meter).toBe(75);
  });

  it('replays identically with the same seed and inputs', () => {
    const makeBattle = () => {
      const b = new Battle(new EventBus(), { seed: 998877 });
      b.startMatch(RYUJIN, SHIRO);
      runIntro(b);
      return b;
    };
    const a = makeBattle();
    const b = makeBattle();
    const script = (seed: number): [InputFrame[], InputFrame[]] => {
      let state = seed;
      const next = () => {
        state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
        return state;
      };
      const pa: InputFrame[] = [];
      const pb: InputFrame[] = [];
      for (let i = 0; i < 900; i++) {
        const r = next();
        if (i < 80) {
          pa.push(hold(BTN.Right));
          pb.push(hold(BTN.Left));
          continue;
        }
        const buttons = [BTN.Light, BTN.Heavy, BTN.Special1, BTN.Special2, BTN.Dash, BTN.Up, BTN.Block, BTN.Transform];
        const bit = buttons[r % buttons.length];
        pa.push(r % 17 === 0 ? press(bit, BTN.Right) : r % 7 === 0 ? hold(BTN.Right) : empty);
        pb.push(r % 13 === 0 ? press(buttons[(r >> 4) % buttons.length], BTN.Left) : r % 5 === 0 ? hold(BTN.Block) : empty);
      }
      return [pa, pb];
    };
    const [pa, pb] = script(77);
    simulate(a, pa, pb);
    simulate(b, pa, pb);
    expect(a.fighters[0].snapshot()).toEqual(b.fighters[0].snapshot());
    expect(a.fighters[1].snapshot()).toEqual(b.fighters[1].snapshot());
    expect(a.phase).toBe(b.phase);
    expect(a.roundTimerTicks).toBe(b.roundTimerTicks);
  });

  it('can trigger and finish a cinematic ultimate', () => {
    battle.fighters[0].meter = 100;
    battle.fighters[0].ultimateCooldown = 0;
    const before = battle.fighters[1].health;
    battle.update(press(BTN.Ultimate), empty);
    expect(battle.cinematic).not.toBeNull();
    for (let i = 0; i < 700 && battle.cinematic; i++) {
      battle.update(empty, empty);
    }
    expect(battle.cinematic).toBeNull();
    expect(battle.fighters[1].health).toBeLessThan(before);
    expect(battle.fighters[0].meter).toBe(0);
  });

  it('ends the round on a forced KO and advances the match', () => {
    battle.forceWin(0);
    expect(battle.phase).toBe('roundEnd');
    for (let i = 0; i < 250; i++) battle.update(empty, empty);
    expect(battle.round).toBe(2);
    expect(battle.fighters[0].roundsWon).toBe(1);
  });
});
