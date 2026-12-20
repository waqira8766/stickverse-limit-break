import { describe, expect, it } from 'vitest';
import { EventBus } from '../../src/core/Events';
import { Battle } from '../../src/combat/Battle';
import { FIGHT } from '../../src/core/constants';
import { RYUJIN } from '../../src/fighters/Ryujin';
import { SHIRO } from '../../src/fighters/Shiro';
import { BTN, type InputFrame } from '../../src/input/InputFrame';
import { buildRosterFighter } from '../../src/fighters/roster/Factory';
import { GOKU } from '../../src/fighters/roster/universes/dragonball.goku';
import type { FormBlueprint } from '../../src/fighters/roster/Shared';
import type { FighterDefinition } from '../../src/fighters/types';
import type { FighterSim } from '../../src/fighters/FighterSim';

const empty: InputFrame = { held: 0, pressed: 0, dirX: 0, dirY: 0 };
const press = (bits: number): InputFrame => ({ held: bits, pressed: bits, dirX: 0, dirY: 0 });

const GOKU_DEF = buildRosterFighter(GOKU);

const FORM: FormBlueprint = {
  name: 'Test Ascension',
  shortName: 'TEST',
  aura: '#ffd34d',
  unlockMastery: 1,
  cost: 50,
  duration: 240,
  damageMultiplier: 1.3,
  speedMultiplier: 1.1,
  defenseMultiplier: 1.1,
  upgradeSpecialIndex: 0,
  upgradedSpecialName: 'Test Beam',
  upgradedSpecialDamageMultiplier: 1.5,
};

function formFighter(): FighterDefinition {
  return { ...RYUJIN, id: 'form-test', forms: [FORM] };
}

function intro(battle: Battle): void {
  for (let i = 0; i < 110; i++) battle.update(empty, empty);
}

/** Fast-forwards the 64-tick transform wind-up without relying on wall-clock frames. */
function finishTransform(battle: Battle, sim: FighterSim): void {
  for (let i = 0; i < 70 && sim.state === 'transform'; i++) battle.update(empty, empty);
}

describe('form / transformation baseline', () => {
  it('transforms, applies multipliers, upgrades a special and expires', () => {
    const battle = new Battle(new EventBus(), { seed: 12 });
    battle.startMatch(formFighter(), SHIRO, { formLevels: [1, 0] });
    intro(battle);
    const sim = battle.fighters[0];
    sim.meter = 100;
    expect(sim.canTransform).toBe(true);
    battle.update(press(BTN.Transform), empty);
    expect(sim.state).toBe('transform');
    expect(sim.meter).toBe(50);
    for (let i = 0; i < 70; i++) battle.update(empty, empty);
    expect(sim.transformed).toBe(true);
    expect(sim.form?.name).toBe('Test Ascension');
    expect(sim.damageMultiplier).toBeCloseTo(RYUJIN.stats.damageMultiplier * 1.3, 3);
    const upgraded = sim.formSpecial(0);
    expect(upgraded?.name).toBe('Test Beam');
    expect(upgraded!.hits[0].damage).toBeGreaterThan(RYUJIN.moves.get('solar_lance')!.hits[0].damage);
    for (let i = 0; i < 260; i++) battle.update(empty, empty);
    expect(sim.transformed).toBe(false);
    expect(sim.formIndex).toBe(0);
  });

  it('cannot transform with zero unlocked forms or insufficient meter', () => {
    const battle = new Battle(new EventBus(), { seed: 13 });
    battle.startMatch(formFighter(), SHIRO, { formLevels: [0, 0] });
    intro(battle);
    const sim = battle.fighters[0];
    sim.meter = 100;
    expect(sim.canTransform).toBe(false);
    battle.update(press(BTN.Transform), empty);
    expect(sim.transformed).toBe(false);
    battle.fighters[0].availableForms = 1;
    battle.fighters[0].meter = 10;
    expect(sim.canTransform).toBe(false);
  });
});

/* -------------------------------------------------------------------------- */
/* Roster form cycling, gating and expiry                                     */
/* -------------------------------------------------------------------------- */

describe('form cycling (roster data)', () => {
  it('cycles 1 → 2 → 3 → 1 across two unlocked forms and charges 50 meter each time', () => {
    const battle = new Battle(new EventBus(), { seed: 21 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [2, 0] });
    intro(battle);
    const sim = battle.fighters[0];
    expect(sim.availableForms).toBe(2);

    const seen: number[] = [];
    for (let cycle = 0; cycle < 3; cycle++) {
      sim.meter = FIGHT.maxMeter;
      expect(sim.canTransform).toBe(true);
      battle.update(press(BTN.Transform), empty);
      expect(sim.meter).toBe(FIGHT.maxMeter - FIGHT.transformCost);
      finishTransform(battle, sim);
      expect(sim.transformed).toBe(true);
      seen.push(sim.formIndex);
    }
    // Cycling wraps to 1 instead of drifting past the unlocked count.
    expect(seen).toEqual([1, 2, 1]);
    expect(sim.form?.name).toBe('Super Saiyan');
  });

  it('never exposes a form above availableForms', () => {
    const battle = new Battle(new EventBus(), { seed: 22 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [1, 0] });
    intro(battle);
    const sim = battle.fighters[0];
    for (let cycle = 0; cycle < 3; cycle++) {
      sim.meter = FIGHT.maxMeter;
      battle.update(press(BTN.Transform), empty);
      finishTransform(battle, sim);
      expect(sim.formIndex).toBe(1);
      expect(sim.form?.name).toBe('Super Saiyan');
    }
  });

  it('rejects Transform without a full 50 meter and does not consume form state', () => {
    const battle = new Battle(new EventBus(), { seed: 23 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [1, 0] });
    intro(battle);
    const sim = battle.fighters[0];
    sim.meter = FIGHT.transformCost - 1;
    expect(sim.canTransform).toBe(false);
    battle.update(press(BTN.Transform), empty);
    expect(sim.state).not.toBe('transform');
    expect(sim.meter).toBe(FIGHT.transformCost - 1);
    expect(sim.formIndex).toBe(0);
  });

  it('expires after the form duration and clears the upgraded special', () => {
    const battle = new Battle(new EventBus(), { seed: 24 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [1, 0] });
    intro(battle);
    const sim = battle.fighters[0];
    sim.meter = FIGHT.maxMeter;
    battle.update(press(BTN.Transform), empty);
    finishTransform(battle, sim);
    expect(sim.transformed).toBe(true);
    const baseBeam = GOKU_DEF.moves.get(GOKU_DEF.specials[0])!;
    expect(sim.formSpecial(0)?.name).toBe('Super Kamehameha');
    expect(sim.formSpecial(0)!.hits[0].damage).toBeGreaterThan(baseBeam.hits[0].damage);

    const duration = sim.form!.duration;
    // Expiry must be exact: transformed until the last tick, cleared on the next.
    for (let i = 0; i < duration - 1; i++) battle.update(empty, empty);
    expect(sim.transformed).toBe(true);
    battle.update(empty, empty);
    expect(sim.transformed).toBe(false);
    expect(sim.formIndex).toBe(0);
    expect(sim.form).toBeNull();
    expect(sim.formSpecial(0)?.name).toBe(baseBeam.name);
  });

  it('expires mid-attack without stranding the fighter in an unfinished attack', () => {
    const battle = new Battle(new EventBus(), { seed: 25 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [1, 0] });
    intro(battle);
    const sim = battle.fighters[0];
    battle.fighters[1].x = 3.2;
    sim.x = -3.2;
    sim.meter = FIGHT.maxMeter;
    battle.update(press(BTN.Transform), empty);
    finishTransform(battle, sim);
    // Every roster move is shorter than a form, so stage the only reachable variant
    // of this state via the public counter: the form drops during a swing.
    sim.transformTicks = 3;
    battle.update(press(BTN.Heavy), empty);
    expect(sim.state).toBe('attack');
    expect(sim.move?.id).toBe('goku_n3');
    const heavy = GOKU_DEF.moves.get('goku_n3')!;
    let expired = false;
    for (let i = 0; i <= heavy.duration + 2; i++) {
      battle.update(empty, empty);
      if (!sim.transformed) expired = true;
      // While attacking the move must never be dropped, or recovery can never run.
      if (sim.state === 'attack') expect(sim.move).not.toBeNull();
    }
    expect(expired).toBe(true);
    expect(sim.transformed).toBe(false);
    expect(sim.formIndex).toBe(0);
    expect(sim.fullyActionable).toBe(true);
  });

  it('applies the queued form instead of dropping it when KO lands mid-wind-up', () => {
    const battle = new Battle(new EventBus(), { seed: 26 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [1, 0] });
    intro(battle);
    const sim = battle.fighters[0];
    sim.meter = FIGHT.maxMeter;
    battle.update(press(BTN.Transform), empty);
    expect(sim.state).toBe('transform');
    sim.receiveDamage(sim.health);
    expect(sim.state).toBe('ko');
    expect(sim.transformed).toBe(true);
    expect(sim.formIndex).toBe(1);
  });

  it('refunds the cost and drops the queued form when the wind-up is interrupted by a guard break', () => {
    const battle = new Battle(new EventBus(), { seed: 27 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [1, 0] });
    intro(battle);
    const sim = battle.fighters[0];
    sim.meter = FIGHT.maxMeter;
    battle.update(press(BTN.Transform), empty);
    expect(sim.meter).toBe(FIGHT.maxMeter - FIGHT.transformCost);
    sim.breakGuard();
    expect(sim.state).toBe('hitstun');
    expect(sim.meter).toBe(FIGHT.maxMeter);
    expect(sim.transformed).toBe(false);
    // Recovers normally and can transform again afterwards.
    for (let i = 0; i < 90; i++) battle.update(empty, empty);
    expect(sim.fullyActionable).toBe(true);
    expect(sim.canTransform).toBe(true);
  });

  it('keeps form unlocks across round transitions', () => {
    const battle = new Battle(new EventBus(), { seed: 28 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [2, 0] });
    intro(battle);
    expect(battle.fighters[0].availableForms).toBe(2);
    battle.forceWin(0);
    for (let i = 0; i < 250; i++) battle.update(empty, empty);
    expect(battle.round).toBe(2);
    expect(battle.fighters[0].availableForms).toBe(2);
    expect(battle.fighters[0].transformed).toBe(false);
    expect(battle.fighters[0].formIndex).toBe(0);
  });
});

