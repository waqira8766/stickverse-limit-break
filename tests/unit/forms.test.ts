import { describe, expect, it } from 'vitest';
import { EventBus } from '../../src/core/Events';
import { Battle } from '../../src/combat/Battle';
import { RYUJIN } from '../../src/fighters/Ryujin';
import { SHIRO } from '../../src/fighters/Shiro';
import { BTN, type InputFrame } from '../../src/input/InputFrame';
import type { FormBlueprint } from '../../src/fighters/roster/Shared';
import type { FighterDefinition } from '../../src/fighters/types';

const empty: InputFrame = { held: 0, pressed: 0, dirX: 0, dirY: 0 };
const press = (bits: number): InputFrame => ({ held: bits, pressed: bits, dirX: 0, dirY: 0 });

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
