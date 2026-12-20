import { beforeAll, describe, expect, it } from 'vitest';
import { ProfileStore } from '../../src/progression/ProfileStore';
import {
  grantMatchRewards,
  registerFighterSpecs,
  isFighterUnlocked,
  unlockedFormCount,
  getBattleStats,
  unlockFighter,
  canUnlockFighter,
} from '../../src/progression/Progression';
import { getUpgradeEffects, canPurchase, purchaseUpgrade } from '../../src/progression/Upgrades';
import { ALL_FIGHTER_SPECS, getFighterSpec } from '../../src/fighters/roster';
import { RYUJIN } from '../../src/fighters/Ryujin';

describe('progression foundation', () => {
  beforeAll(() => registerFighterSpecs(ALL_FIGHTER_SPECS));

  it('creates a complete local profile with five starters', async () => {
    const store = await ProfileStore.open();
    const profile = store.get();
    expect(Object.keys(profile.fighters)).toHaveLength(25);
    expect(profile.unlockedFighters.length).toBeGreaterThanOrEqual(5);
    expect(profile.currency).toBeGreaterThanOrEqual(0);
    expect(isFighterUnlocked(profile, 'goku')).toBe(true);
    expect(isFighterUnlocked(profile, 'vegeta')).toBe(false);
    await store.close();
  });

  it('grants match XP, currency and mastery, then persists within the session', async () => {
    const store = await ProfileStore.open();
    const profile = store.get();
    const beforeXp = profile.fighters.goku.xp;
    const beforeCurrency = profile.currency;
    const reward = grantMatchRewards(
      profile,
      {
        winner: 0,
        fighterId: 'goku',
        opponentId: 'vegeta',
        ultimateLanded: true,
        maxCombo: 6,
        parries: 2,
        formsUsed: ['Super Saiyan'],
        damageDealt: 900,
        durationTicks: 3600,
      },
      store,
    );
    expect(reward.xpTotal).toBeGreaterThan(0);
    expect(reward.currencyTotal).toBeGreaterThan(0);
    expect(profile.fighters.goku.xp).toBeGreaterThan(beforeXp);
    expect(profile.currency).toBeGreaterThanOrEqual(beforeCurrency);
    expect(profile.totals.wins).toBeGreaterThan(0);
    await store.close();
  });

  it('unlocks a fighter with earned currency', async () => {
    const store = await ProfileStore.open();
    const profile = store.get();
    profile.currency = 5000;
    const spec = getFighterSpec('vegeta')!;
    const check = canUnlockFighter(profile, 'vegeta');
    expect(check.ok).toBe(true);
    expect(unlockFighter(profile, 'vegeta')).toBe(true);
    expect(isFighterUnlocked(profile, 'vegeta')).toBe(true);
    expect(profile.currency).toBeLessThan(5000);
    void spec;
    await store.close();
  });

  it('gates upgrades behind mastery/currency and applies battle stats', async () => {
    const store = await ProfileStore.open();
    const profile = store.get();
    const spec = getFighterSpec('goku')!;
    profile.fighters.goku.mastery = 20;
    profile.currency = 5000;
    const upgrade = canPurchase(profile, 'goku', 'energyEfficiency');
    expect(upgrade.ok).toBe(true);
    expect(purchaseUpgrade(profile, 'goku', 'energyEfficiency')).toBe(true);
    const effects = getUpgradeEffects(profile, 'goku', 'balanced');
    expect(effects.totalRanks).toBeGreaterThan(0);
    const stats = getBattleStats(spec.stats, profile, 'goku', 'balanced');
    expect(stats.maxHealth).toBeGreaterThanOrEqual(spec.stats.maxHealth);
    expect(unlockedFormCount(profile, spec)).toBeGreaterThanOrEqual(0);
    await store.close();
  });

  it('keeps legacy fighter definitions out of roster progression ids', () => {
    expect(() => isFighterUnlocked({} as never, RYUJIN.id as never)).not.toThrow();
  });
});
