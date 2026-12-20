import { beforeAll, afterEach, describe, expect, it } from 'vitest';
import { ProfileStore, parseProfileJson } from '../../src/progression/ProfileStore';
import {
  grantMatchRewards,
  registerFighterSpecs,
  isFighterUnlocked,
  getUnlockedFighters,
  unlockedFormCount,
  getBattleStats,
  unlockFighter,
  canUnlockFighter,
  clearFighterSpecRegistry,
  canStartMatch,
  getProfileSummary,
  getFighterCards,
  getFormCards,
  getUpgradeCards,
  getChallengeCard,
  getAvailableUnlocks,
  getFighterStatProgression,
  purchaseUpgradeAndPersist,
  unlockFighterAndPersist,
  unlockFormAndPersist,
} from '../../src/progression/Progression';
import { createDefaultProfile } from '../../src/progression/ProfileTypes';
import { setMastery } from '../../src/progression/Mastery';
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
    expect(isFighterUnlocked({} as never, RYUJIN.id as never)).toBe(false);
  });

  // Guard: profiles from before the economy existed (or hand-built fixtures)
  // must never throw mid-render just because `flags`/`unlockedFighters` are absent.
  it('is defensive for incomplete profiles and legacy ids', () => {
    const legacy = {} as never;
    expect(() => getUnlockedFighters(legacy)).not.toThrow();
    expect(getUnlockedFighters(legacy)).toEqual(['goku', 'luffy', 'naruto', 'jotaro', 'ichigo']);
    expect(isFighterUnlocked(legacy, 'goku')).toBe(true);
    expect(isFighterUnlocked(legacy, 'vegeta')).toBe(false);
    expect(isFighterUnlocked(legacy, 'ryujin' as never)).toBe(false);

    const noFlags = { unlockedFighters: ['goku', 'ryujin', 'vegeta'] } as never;
    expect(getUnlockedFighters(noFlags)).toEqual(['goku', 'vegeta', 'luffy', 'naruto', 'jotaro', 'ichigo']);
    expect(isFighterUnlocked(noFlags, 'ryujin' as never)).toBe(false);

    const partialFlags = { flags: {}, unlockedFighters: undefined } as never;
    expect(() => isFighterUnlocked(partialFlags, 'goku')).not.toThrow();
  });
});

describe('progression UI API', () => {
  let store: ProfileStore | null = null;

  beforeAll(() => registerFighterSpecs(ALL_FIGHTER_SPECS));

  afterEach(() => {
    store?.close();
    store = null;
  });

  async function openStore(): Promise<ProfileStore> {
    store = await ProfileStore.open();
    // Tests share a single local profile document; reset keeps them independent.
    await store.reset();
    return store;
  }

  it('summarises currency, xp, matches and roster coverage', async () => {
    const profile = createDefaultProfile(1);
    const summary = getProfileSummary(profile, ALL_FIGHTER_SPECS);
    expect(summary.currency).toBe(500);
    expect(summary.totalXp).toBe(0);
    expect(summary.matches).toBe(0);
    expect(summary.fightersUnlocked).toBe(5);
    expect(summary.fightersTotal).toBe(ALL_FIGHTER_SPECS.length);
    expect(summary.formsTotal).toBe(ALL_FIGHTER_SPECS.reduce((sum, spec) => sum + spec.forms.length, 0));
    expect(summary.formsUnlocked).toBe(0);
    expect(summary.hasUnlockableFighter).toBe(true);
    expect(summary.hasUnlockableForm).toBe(false);
  });

  it('marks starters unlocked and locks the rest with a purchase price', () => {
    const profile = createDefaultProfile(1);
    const cards = getFighterCards(profile, ALL_FIGHTER_SPECS);
    expect(cards).toHaveLength(25);
    const goku = cards.find((card) => card.id === 'goku')!;
    const vegeta = cards.find((card) => card.id === 'vegeta')!;
    expect(goku.unlocked).toBe(true);
    expect(goku.unlockCost).toBe(0);
    expect(goku.level).toBe(1);
    expect(vegeta.unlocked).toBe(false);
    expect(vegeta.unlockCost).toBe(450);
    expect(vegeta.canUnlock).toBe(true); // 500 starting credits covers 450
    expect(vegeta.statusLabel).toContain('Locked');
    const broly = cards.find((card) => card.id === 'broly')!;
    expect(broly.unlocked).toBe(false);
    expect(broly.canUnlock).toBe(false);
    expect(broly.unlockReason).toBe('currency');
  });

  it('reports form gates (mastery, fighter lock, purchase) without duplicating economics', () => {
    const profile = createDefaultProfile(1);
    const goku = getFighterSpec('goku')!;
    const locked = getFormCards(profile, goku);
    expect(locked[0].unlocked).toBe(false);
    expect(locked[0].cost).toBe(200);
    expect(locked[0].masteryRequired).toBe(2);
    expect(locked[0].reason).toBe('mastery');
    expect(locked[0].effectSummary).toContain('DMG');

    setMastery(profile.fighters.goku, 10);
    const ready = getFormCards(profile, goku)[0];
    expect(ready.masteryMet).toBe(true);
    expect(ready.canUnlock).toBe(true);

    profile.currency = 0;
    expect(getFormCards(profile, goku)[0].reason).toBe('currency');

    const vegeta = getFighterSpec('vegeta')!;
    setMastery(profile.fighters.vegeta, 100);
    profile.currency = 10_000;
    expect(getFormCards(profile, vegeta)[0].reason).toBe('fighter-locked');
  });

  it('exposes upgrade ranks, costs, reasons and effect copy', () => {
    const profile = createDefaultProfile(1);
    const locked = getUpgradeCards(profile, 'vegeta');
    expect(locked).toHaveLength(6);
    expect(locked[0].reason).toBe('fighter-locked');
    expect(locked[0].canPurchase).toBe(false);

    setMastery(profile.fighters.goku, 20);
    const cards = getUpgradeCards(profile, 'goku', 'balanced');
    const energy = cards.find((card) => card.track === 'energyEfficiency')!;
    expect(energy.rank).toBe(0);
    expect(energy.maxRank).toBe(5);
    expect(energy.canPurchase).toBe(true);
    expect(energy.effectSummary).toBe('-0% energy cost');
    expect(energy.nextEffectSummary).toBe('-3% energy cost');

    const defense = cards.find((card) => card.track === 'defense')!;
    expect(defense.reason).toBe('prerequisite');
  });

  it('serialises the per-fighter challenge card', () => {
    const profile = createDefaultProfile(1);
    const goku = getFighterSpec('goku')!;
    const card = getChallengeCard(profile, goku);
    expect(card.name).toBe(goku.challenge.name);
    expect(card.progress).toBe(0);
    expect(card.threshold).toBe(goku.challenge.threshold);
    expect(card.completed).toBe(false);
    expect(card.rewards.currency).toBe(goku.challenge.rewardCurrency);

    const fighter = profile.fighters.goku;
    fighter.challenge.progress = 999;
    expect(getChallengeCard(profile, goku).progress).toBe(card.threshold);
  });

  it('persists a fighter unlock through the store and refreshes the caller profile', async () => {
    const store = await openStore();
    const profile = store.get();
    store.update((live) => {
      live.currency = 2000;
    });
    const before = 2000;

    const result = unlockFighterAndPersist(profile, store, 'vegeta');
    expect(result.ok).toBe(true);
    expect(result.cost).toBe(450);
    expect(store.get().currency).toBe(before - 450);
    expect(isFighterUnlocked(store.get(), 'vegeta')).toBe(true);
    expect(store.get().totals.currencySpent).toBe(450);

    const again = unlockFighterAndPersist(profile, store, 'vegeta');
    expect(again.ok).toBe(false);
    expect(again.reason).toBe('already-unlocked');
    expect(store.get().currency).toBe(before - 450);

    await store.save();
    // Storage is memory in this environment; exported JSON goes through the same
    // migration/normalize path a reload uses, so schema compatibility is proven.
    const reloaded = parseProfileJson(store.exportJson());
    expect(isFighterUnlocked(reloaded, 'vegeta')).toBe(true);
    expect(reloaded.currency).toBe(before - 450);
    expect(isFighterUnlocked(store.get(), 'vegeta')).toBe(true);
  });

  it('rejects an unaffordable fighter unlock without touching the store', async () => {
    const store = await openStore();
    const profile = store.get();
    const before = profile.currency;
    const result = unlockFighterAndPersist(profile, store, 'broly');
    expect(result.ok).toBe(false);
    expect(result.reason).toBe('currency');
    expect(result.cost).toBe(0);
    expect(store.get().currency).toBe(before);
  });

  it('persists a form unlock only once mastery and credits are both met', async () => {
    const store = await openStore();
    const profile = store.get();
    const goku = getFighterSpec('goku')!;
    profile.currency = 2000;

    const gated = unlockFormAndPersist(profile, store, goku, 0);
    expect(gated.ok).toBe(false);
    expect(gated.reason).toBe('mastery');

    store.update((live) => setMastery(live.fighters.goku, 5));
    const result = unlockFormAndPersist(store.get(), store, goku, 0);
    expect(result.ok).toBe(true);
    expect(result.cost).toBe(200);
    expect(unlockedFormCount(store.get(), goku)).toBe(1);
    expect(getFormCards(store.get(), goku)[0].unlocked).toBe(true);

    store.update((live) => setMastery(live.fighters.goku, 20));
    store.update((live) => {
      live.unlockedFighters.push('vegeta');
      setMastery(live.fighters.vegeta, 100);
    });
    const vegeta = getFighterSpec('vegeta')!;
    const outOfRange = unlockFormAndPersist(store.get(), store, vegeta, 99);
    expect(outOfRange.ok).toBe(false);
    expect(outOfRange.reason).toBe('invalid-form');
  });

  it('refuses form unlocks before the fighter is owned', async () => {
    const store = await openStore();
    const profile = store.get();
    setMastery(profile.fighters.vegeta, 100);
    profile.currency = 5000;
    const result = unlockFormAndPersist(profile, store, getFighterSpec('vegeta')!, 0);
    expect(result.ok).toBe(false);
    expect(result.reason).toBe('fighter-locked');
    expect(store.get().currency).toBe(profile.currency);
  });

  it('persists an upgrade purchase and rejects max-rank/unknown tracks', async () => {
    const store = await openStore();
    store.update((live) => {
      live.currency = 5000;
      setMastery(live.fighters.goku, 20);
    });
    const result = purchaseUpgradeAndPersist(store.get(), store, 'goku', 'energyEfficiency');
    expect(result.ok).toBe(true);
    expect(result.cost).toBeGreaterThan(0);
    expect(store.get().fighters.goku.upgradeRanks.energyEfficiency).toBe(1);
    expect(store.get().currency).toBe(5000 - result.cost);

    const unknown = purchaseUpgradeAndPersist(store.get(), store, 'goku', 'not-a-track');
    expect(unknown.ok).toBe(false);
    expect(unknown.reason).toBe('unknown-node');

    const locked = purchaseUpgradeAndPersist(store.get(), store, 'vegeta', 'energyEfficiency');
    expect(locked.ok).toBe(false);
    expect(locked.reason).toBe('fighter-locked');

    store.update((live) => {
      live.fighters.goku.upgradeRanks.energyEfficiency = 5;
    });
    const maxed = purchaseUpgradeAndPersist(store.get(), store, 'goku', 'energyEfficiency');
    expect(maxed.ok).toBe(false);
    expect(maxed.reason).toBe('max-rank');
  });

  it('rejects a detached profile copy whose state the store cannot see', async () => {
    const store = await openStore();
    const copy = createDefaultProfile(1);
    copy.currency = 9000; // rich copy; the store still holds 500 credits
    const result = unlockFighterAndPersist(copy, store, 'broly');
    expect(result.ok).toBe(false);
    expect(result.reason).toBe('currency');
    expect(store.get().currency).toBe(500);
    expect(copy.unlockedFighters).not.toContain('broly');

    const unknown = unlockFighterAndPersist(copy, store, 'ryujin' as never);
    expect(unknown.ok).toBe(false);
    expect(unknown.reason).toBe('unknown-fighter');
  });

  it('allows only unlocked fighters on player-controlled sides', () => {
    const profile = createDefaultProfile(1);
    const fresh = canStartMatch(profile, 'goku', 'vegeta');
    expect(fresh.ok).toBe(true);
    expect(fresh.reasons).toEqual([]);

    const lockedP1 = canStartMatch(profile, 'vegeta', 'goku');
    expect(lockedP1.ok).toBe(false);
    expect(lockedP1.reasons[0]).toContain('vegeta');

    const localBoth = canStartMatch(profile, 'goku', 'vegeta', { mode: 'local' });
    expect(localBoth.ok).toBe(false); // vegeta is locked for a fresh save
    expect(localBoth.fighters[1].reason).toBe('fighter-locked');
    expect(localBoth.fighters[1].controllable).toBe(true);

    const localP2Locked = canStartMatch(profile, 'goku', 'broly', { mode: 'local' });
    expect(localP2Locked.ok).toBe(false);
    expect(localP2Locked.fighters[1].reason).toBe('fighter-locked');

    profile.unlockedFighters.push('vegeta');
    expect(canStartMatch(profile, 'vegeta', 'vegeta', { mode: 'local' }).ok).toBe(true);

    const legacy = canStartMatch(profile, RYUJIN.id, 'goku', { mode: 'local' });
    expect(legacy.ok).toBe(true);
    expect(legacy.fighters[0].fighter).toBeNull();
  });

  it('lists affordable unlocks cheapest first for menu badges', () => {
    const profile = createDefaultProfile(1);
    profile.currency = 1000;
    setMastery(profile.fighters.goku, 20);
    const targets = getAvailableUnlocks(profile, ALL_FIGHTER_SPECS);
    expect(targets.length).toBeGreaterThan(0);
    expect(targets.some((target) => target.kind === 'fighter' && target.id === 'vegeta')).toBe(true);
    for (let i = 1; i < targets.length; i++) expect(targets[i].cost).toBeGreaterThanOrEqual(targets[i - 1].cost);
    expect(targets.every((target) => target.cost <= 1000)).toBe(true);
  });

  it('exposes static battle multipliers without touching profile documents', () => {
    const profile = createDefaultProfile(1);
    const before = JSON.stringify(profile);
    const progression = getFighterStatProgression(profile, 'goku');
    expect(progression.hasUpgrades).toBe(false);
    expect(progression.upgradeEffects.totalRanks).toBe(0);
    expect(progression.masteryMultipliers.maxHealthMultiplier).toBeCloseTo(1, 5);
    expect(JSON.stringify(profile)).toBe(before);
  });

  it('survives a registry reset because specs re-register on first use', () => {
    clearFighterSpecRegistry();
    const profile = createDefaultProfile(1);
    // Pass a spec instance directly: the API re-registers it for challenge data.
    const first = ALL_FIGHTER_SPECS[0];
    expect(() => getChallengeCard(profile, first)).not.toThrow();
    expect(getFighterSpec(first.id)).toBeDefined();
    registerFighterSpecs(ALL_FIGHTER_SPECS);
  });
});
