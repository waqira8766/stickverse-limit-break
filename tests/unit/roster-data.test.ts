import { describe, expect, it } from 'vitest';
import {
  ALL_FIGHTER_IDS,
  STARTING_FIGHTERS,
  UNIVERSE_META,
  UNIVERSE_ROSTERS,
} from '../../src/fighters/roster/Shared';
import { ALL_FIGHTER_SPECS, getFighterSpec, specsForUniverse } from '../../src/fighters/roster';

describe('25-fighter roster data', () => {
  it('contains exactly the 25 promised ids and no duplicates', () => {
    expect(ALL_FIGHTER_SPECS).toHaveLength(25);
    const ids = ALL_FIGHTER_SPECS.map((spec) => spec.id);
    expect(new Set(ids).size).toBe(25);
    expect([...ALL_FIGHTER_IDS].sort()).toEqual([...ids].sort());
  });

  it('maps five fighters to each universe', () => {
    for (const universe of Object.keys(UNIVERSE_META) as Array<keyof typeof UNIVERSE_META>) {
      expect(UNIVERSE_ROSTERS[universe]).toHaveLength(5);
      expect(specsForUniverse(universe)).toHaveLength(5);
    }
  });

  it('has complete moveset slots and normalized stats', () => {
    for (const spec of ALL_FIGHTER_SPECS) {
      expect(spec.normals, spec.id).toHaveLength(8);
      expect(spec.specials, spec.id).toHaveLength(4);
      expect(spec.normals.every((n) => n.name.length > 0)).toBe(true);
      expect(spec.specials.every((s) => s.name.length > 0)).toBe(true);
      expect(spec.ultimate.name.length).toBeGreaterThan(0);
      expect(spec.stats.maxHealth).toBeGreaterThanOrEqual(850);
      expect(spec.stats.maxHealth).toBeLessThanOrEqual(1200);
      expect(spec.stats.runSpeed).toBeGreaterThanOrEqual(5.5);
      expect(spec.stats.runSpeed).toBeLessThanOrEqual(9);
      expect(spec.stats.damageMultiplier).toBeGreaterThan(0.8);
      expect(spec.stats.damageMultiplier).toBeLessThan(1.25);
      expect(spec.forms.length).toBeGreaterThan(0);
    }
  });

  it('keeps mastery-gated forms ordered and affordable', () => {
    for (const spec of ALL_FIGHTER_SPECS) {
      let last = -1;
      for (const form of spec.forms) {
        expect(form.unlockMastery, `${spec.id}/${form.name}`).toBeGreaterThanOrEqual(0);
        expect(form.unlockMastery).toBeLessThanOrEqual(100);
        expect(form.unlockMastery).toBeGreaterThan(last);
        last = form.unlockMastery;
        expect(form.cost).toBeGreaterThanOrEqual(30);
        expect(form.cost).toBeLessThanOrEqual(75);
        expect(form.duration).toBeGreaterThanOrEqual(300);
        expect(form.damageMultiplier).toBeGreaterThanOrEqual(0.95);
        // Some forms trade speed or defense for raw weight/damage (Gear 3, etc.).
        expect(form.speedMultiplier).toBeGreaterThanOrEqual(0.9);
        expect(form.defenseMultiplier).toBeGreaterThanOrEqual(0.9);
      }
    }
  });

  it('declares exactly five starting fighters, one per universe', () => {
    expect(STARTING_FIGHTERS).toHaveLength(5);
    const universes = new Set(STARTING_FIGHTERS.map((id) => getFighterSpec(id)!.universe));
    expect(universes.size).toBe(5);
    for (const id of STARTING_FIGHTERS) expect(getFighterSpec(id)!.unlock.starting).toBe(true);
  });

  it('gives every fighter a unique special/move naming surface', () => {
    const names = ALL_FIGHTER_SPECS.flatMap((spec) => [
      ...spec.normals.map((n) => `${spec.id}:${n.name}`),
      ...spec.specials.map((s) => `${spec.id}:${s.name}`),
      `${spec.id}:${spec.ultimate.name}`,
    ]);
    expect(names).toHaveLength(25 * 13);
    expect(new Set(names).size).toBe(names.length);
  });

  it('ships distinct rig silhouettes via hair/outfit/weapon/traits', () => {
    const silhouettes = ALL_FIGHTER_SPECS.map((spec) =>
      [
        spec.style.hairType,
        spec.style.hair,
        spec.style.outfit,
        spec.style.weapon ?? 'none',
        ...(spec.style.traits ?? []).sort(),
        spec.style.bulk ?? 1,
      ].join('|'),
    );
    expect(new Set(silhouettes).size).toBeGreaterThanOrEqual(24);
  });

  it('has valid unlock economics and challenge rewards', () => {
    for (const spec of ALL_FIGHTER_SPECS) {
      if (spec.unlock.starting) expect(spec.unlock.cost).toBe(0);
      else {
        expect(spec.unlock.cost).toBeGreaterThanOrEqual(400);
        expect(spec.unlock.cost).toBeLessThanOrEqual(1500);
      }
      expect(spec.challenge.rewardCurrency).toBeGreaterThan(0);
      expect(spec.challenge.rewardXp).toBeGreaterThan(0);
    }
  });
});
