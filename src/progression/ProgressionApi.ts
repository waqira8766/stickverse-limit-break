import { clampMastery, formKey, getMasteryProgress, masteryStatBonuses, type StatMultipliers } from './Mastery';
import {
  FIGHTER_ARCHETYPES,
  canPurchase,
  getUpgradeEffects,
  getUpgradeTreeForFighter,
  isFighterOwnedForUpgrades,
  purchaseUpgrade,
  requiredMasteryFor,
  upgradeCost,
  type UpgradeEffects,
} from './Upgrades';
import {
  canUnlockFighter,
  canUnlockForm,
  fighterUnlockCost,
  formUnlockCost,
  getBattleStats,
  getFighterProgress,
  getFighterSpec,
  getUnlockedFighters,
  isFighterUnlocked,
  isFormUnlocked,
  registerFighterSpec,
  unlockFighter,
  unlockForm,
  STARTING_ROSTER,
} from './Progression';
import type { ProfileStore } from './ProfileStore';
import type {
  ChallengeCard,
  ChallengeRewards,
  FighterCard,
  FighterUnlockReason,
  FormCard,
  FormUnlockReason,
  MatchFighterCheck,
  MatchStartCheck,
  ProfileSummary,
  ProgressionFailureReason,
  ProgressionMutationResult,
  UpgradeBlockReason,
  UpgradeCard,
} from './ApiTypes';
import type { FighterId, FighterSpec, UniverseId } from '../fighters/roster/Shared';
import type { FighterStats } from '../fighters/types';
import type { PlayerProfile, UpgradeNode, UpgradeNodeId } from './ProfileTypes';

/**
 * UI-facing progression facade.
 *
 * Menus, character select and results call these functions instead of
 * re-deriving prices or thresholds. Reading is pure; every mutation funnels
 * through the economics in `Progression.ts` / `Upgrades.ts` (the single source
 * of truth) and commits through `ProfileStore` so listeners and saves stay
 * consistent.
 *
 * Offline only: `currency` is earned from matches, there is no premium
 * currency and no runtime network access.
 */

export type UnlockTargetKind = 'fighter' | 'form' | 'upgrade';

export interface UnlockTarget {
  kind: UnlockTargetKind;
  id: string;
  label: string;
  cost: number;
}

/** Static, non-persisted multiplier summary for debug panels and results. */
export interface FighterStatProgression {
  masteryMultipliers: StatMultipliers;
  upgradeEffects: UpgradeEffects;
  hasUpgrades: boolean;
}

export const CHALLENGE_TARGET_LABELS = Object.freeze({
  win: 'Win a match',
  ultimate: 'Land an ultimate',
  combo: 'Hit combo',
  parry: 'Parries landed',
  form: 'Distinct forms',
  damage: 'Damage dealt',
} as const);

/** Player-facing copy for exceptions thrown by `ProfileStore.update`. */
export const STORE_ERROR_LABEL = 'Could not save progression';

const UPGRADE_EFFECT_LABELS: Readonly<Record<UpgradeNode['stat'], (percent: number) => string>> = {
  energyCost: (percent) => `-${percent}% energy cost`,
  cooldown: (percent) => `-${percent}% cooldowns`,
  damageTaken: (percent) => `-${percent}% damage taken`,
  mobility: (percent) => `+${percent}% mobility`,
  comboCapacity: (percent) => `+${percent}% combo capacity`,
  specialDamage: (percent) => `+${percent}% special damage`,
};

/**
 * Roster specs are registered by the caller. Registration is refreshed here so
 * challenge/form helpers work even when the caller only holds a spec instance
 * (and so persisted challenges resolve for a freshly loaded profile).
 */
function resolveSpec(spec: FighterSpec): FighterSpec {
  if (!getFighterSpec(spec.id)) registerFighterSpec(spec);
  return spec;
}

function percentLabel(fraction: number): number {
  return Math.round(Math.abs(fraction) * 1000) / 10;
}

function signedMultiplier(value: number): string {
  return Number.isFinite(value) ? `x${value.toFixed(2)}` : 'x1.00';
}

function upgradeNode(fighterId: FighterId, track: string): UpgradeNode | undefined {
  return getUpgradeTreeForFighter(fighterId).find((node) => node.id === track);
}

function hasStore(store: ProfileStore | null | undefined): store is ProfileStore {
  return Boolean(store) && store!.isClosed !== true;
}

/** True for ids that belong to the 25-fighter roster (locked or not). */
export function isRosterFighter(fighterId: string): fighterId is FighterId {
  return (STARTING_ROSTER as readonly string[]).includes(fighterId) || getFighterSpec(fighterId as FighterId) !== undefined;
}

/** Currency, XP, match totals and "anything to spend on" hints for the shell HUD. */
export function getProfileSummary(profile: PlayerProfile, specs: readonly FighterSpec[] = []): ProfileSummary {
  const roster = [...specs];
  let formsUnlocked = 0;
  let formsTotal = 0;
  let hasUnlockableFighter = false;
  let hasUnlockableForm = false;
  let hasPurchasableUpgrade = false;
  let upgradesPurchased = 0;

  for (const spec of roster) {
    resolveSpec(spec);
    const forms = getFormCards(profile, spec);
    formsTotal += forms.length;
    formsUnlocked += forms.filter((card) => card.unlocked).length;
    if (canUnlockFighter(profile, spec.id).ok) hasUnlockableFighter = true;
    if (forms.some((card) => card.canUnlock)) hasUnlockableForm = true;

    const upgrades = getUpgradeCards(profile, spec.id);
    upgradesPurchased += upgrades.reduce((sum, card) => sum + card.rank, 0);
    if (upgrades.some((card) => card.canPurchase)) hasPurchasableUpgrade = true;
  }

  const unlocked = getUnlockedFighters(profile);
  return {
    currency: Math.max(0, Math.floor(profile?.currency ?? 0)),
    totalXp: Math.max(0, Math.floor(profile?.totalXp ?? 0)),
    matches: Math.max(0, Math.floor(profile?.totals?.matches ?? 0)),
    fightersUnlocked: unlocked.length,
    fightersTotal: roster.length > 0 ? roster.length : unlocked.length,
    formsUnlocked,
    formsTotal,
    upgradesPurchased,
    hasUnlockableFighter,
    hasUnlockableForm,
    hasPurchasableUpgrade,
  };
}

/** One card per fighter for character select. */
export function getFighterCards(
  profile: PlayerProfile,
  specs: readonly FighterSpec[],
  options: { readonly includeChallenge?: boolean } = {},
): FighterCard[] {
  const includeChallenge = options.includeChallenge !== false;
  return specs.map((spec) => {
    resolveSpec(spec);
    const fighter = getFighterProgress(profile, spec.id);
    const progress = getMasteryProgress(fighter);
    const unlocked = isFighterUnlocked(profile, spec.id);
    const check = canUnlockFighter(profile, spec.id);
    const unlockCost = unlocked ? 0 : fighterUnlockCost(spec.id);
    let unlockReason: FighterUnlockReason | null = null;
    if (!unlocked) {
      unlockReason = check.reason !== null && check.reason !== 'currency' ? check.reason : 'currency';
    }
    return {
      id: spec.id,
      name: spec.name,
      shortName: spec.shortName,
      epithet: spec.epithet,
      universe: spec.universe as UniverseId,
      mastery: progress.mastery,
      level: progress.mastery,
      xpIntoLevel: progress.xpIntoMastery,
      xpForNext: progress.xpToNext,
      unlocked,
      unlockCost,
      canUnlock: check.ok,
      unlockReason,
      challengeState: includeChallenge ? getChallengeCard(profile, spec) : null,
      statusLabel: unlocked ? `Mastery ${progress.mastery}` : `Locked — ${unlockCost} credits`,
    };
  });
}

/** Form slot cards for one fighter, including a readable effect line. */
export function getFormCards(profile: PlayerProfile, spec: FighterSpec): FormCard[] {
  resolveSpec(spec);
  const mastery = clampMastery(getFighterProgress(profile, spec.id).mastery);
  const currency = Math.max(0, profile?.currency ?? 0);
  return spec.forms.map((form, index) => {
    const check = canUnlockForm(profile, spec, index);
    const cost = formUnlockCost(index);
    const bits = [
      `DMG ${signedMultiplier(form.damageMultiplier)}`,
      `SPD ${signedMultiplier(form.speedMultiplier)}`,
      `DEF ${signedMultiplier(form.defenseMultiplier)}`,
    ];
    if (typeof form.upgradedSpecialName === 'string' && form.upgradedSpecialName.length > 0) {
      bits.push(`Special ${(form.upgradeSpecialIndex ?? 0) + 1}: ${form.upgradedSpecialName}`);
    }
    return {
      index,
      key: formKey(form, index),
      name: form.name,
      shortName: form.shortName,
      unlocked: isFormUnlocked(profile, spec, index),
      masteryRequired: form.unlockMastery,
      mastery,
      masteryMet: mastery >= clampMastery(form.unlockMastery),
      cost,
      affordable: currency >= cost,
      canUnlock: check.ok,
      reason: check.reason,
      effectSummary: bits.join(' · '),
    };
  });
}

/** Current and next-rank effect copy for one upgrade track. */
export function getUpgradeSummary(node: UpgradeNode, rank: number): { now: string; next: string | null; maxed: boolean } {
  const clamped = Math.max(0, Math.min(node.maxRank, Math.floor(Number.isFinite(rank) ? rank : 0)));
  const now = UPGRADE_EFFECT_LABELS[node.stat](percentLabel(node.perRank * clamped));
  if (clamped >= node.maxRank) return { now, next: null, maxed: true };
  return { now, next: UPGRADE_EFFECT_LABELS[node.stat](percentLabel(node.perRank * (clamped + 1))), maxed: false };
}

/**
 * Upgrade cards for one fighter. `archetype` is accepted for callers that
 * already resolved it (results screens); the tree itself follows the roster
 * mapping in `Upgrades.ts` so prices cannot drift between screens.
 */
export function getUpgradeCards(
  profile: PlayerProfile,
  fighterId: FighterId,
  archetype: string = FIGHTER_ARCHETYPES[fighterId] ?? 'balanced',
): UpgradeCard[] {
  const owned = isFighterOwnedForUpgrades(profile, fighterId);
  const mastery = clampMastery(profile?.fighters?.[fighterId]?.mastery ?? 1);
  // Roster tuning stays canonical; the echo documents which tree the UI thinks
  // it is showing, which catches screens that pass a stale archetype.
  const archetypeEcho = archetype as UpgradeCard['archetype'];

  return getUpgradeTreeForFighter(fighterId).map((node) => {
    const raw = profile?.fighters?.[fighterId]?.upgradeRanks?.[node.id] ?? 0;
    const rank = Math.min(node.maxRank, Math.max(0, Math.floor(Number.isFinite(raw) ? raw : 0)));
    const maxed = rank >= node.maxRank;
    const summary = getUpgradeSummary(node, rank);
    const canBuy = canPurchase(profile, fighterId, node.id);
    let reason: UpgradeBlockReason | null = null;
    if (!owned) reason = 'fighter-locked';
    else if (maxed) reason = 'max-rank';
    else if (!canBuy.ok) reason = canBuy.reason;
    return {
      track: node.id,
      name: node.name,
      stat: node.stat,
      archetype: archetypeEcho,
      rank,
      maxRank: node.maxRank,
      maxed,
      cost: maxed ? 0 : upgradeCost(node, rank),
      canPurchase: owned && !maxed && canBuy.ok,
      reason,
      requiredMastery: maxed ? 0 : requiredMasteryFor(node, rank),
      mastery,
      prerequisites: node.prerequisites,
      effectSummary: summary.now,
      nextEffectSummary: summary.next,
    };
  });
}

/** Challenge card with progress clamped to its threshold. */
export function getChallengeCard(profile: PlayerProfile, spec: FighterSpec): ChallengeCard {
  resolveSpec(spec);
  const challenge = spec.challenge;
  const state = getFighterProgress(profile, spec.id).challenge;
  const threshold = Math.max(1, Math.floor(challenge.threshold));
  const rewards: ChallengeRewards = {
    currency: Math.max(0, Math.floor(challenge.rewardCurrency)),
    xp: Math.max(0, Math.floor(challenge.rewardXp)),
  };
  return {
    name: challenge.name,
    description: challenge.description,
    target: challenge.target,
    progress: Math.min(threshold, Math.max(0, Math.floor(state.progress))),
    threshold,
    completed: state.completed === true,
    completedAt: state.completedAt,
    rewards,
  };
}

/**
 * Static multipliers for a match. Reads only `mastery` and `upgradeRanks`;
 * building the roster fighter definition stays with the caller.
 */
export function getFighterStatProgression(profile: PlayerProfile, fighterId: FighterId): FighterStatProgression {
  const mastery = clampMastery(profile?.fighters?.[fighterId]?.mastery ?? 1);
  const upgradeEffects = getUpgradeEffects(profile, fighterId);
  return { masteryMultipliers: masteryStatBonuses(mastery), upgradeEffects, hasUpgrades: upgradeEffects.totalRanks > 0 };
}

/** Presentation wrapper around `Progression.getBattleStats` (identical math). */
export function getFighterBattleStats(base: FighterStats, profile: PlayerProfile, fighterId: FighterId): FighterStats {
  return getBattleStats(base, profile, fighterId);
}

/**
 * Unlocks the profile can currently pay for, cheapest first. Used by the shell
 * to badge menu buttons without knowing price formulas.
 */
export function getAvailableUnlocks(profile: PlayerProfile, specs: readonly FighterSpec[] = [], limit = 12): UnlockTarget[] {
  const targets: UnlockTarget[] = [];
  for (const spec of specs) {
    resolveSpec(spec);
    if (!isFighterUnlocked(profile, spec.id)) {
      if (canUnlockFighter(profile, spec.id).ok) {
        targets.push({ kind: 'fighter', id: spec.id, label: spec.name, cost: fighterUnlockCost(spec.id) });
      }
      continue;
    }
    for (const card of getFormCards(profile, spec)) {
      if (card.canUnlock) {
        targets.push({ kind: 'form', id: `${spec.id}:${card.key}`, label: `${spec.shortName} — ${card.name}`, cost: card.cost });
      }
    }
    for (const card of getUpgradeCards(profile, spec.id)) {
      if (card.canPurchase) {
        targets.push({ kind: 'upgrade', id: `${spec.id}:${card.track}`, label: `${spec.shortName} — ${card.name}`, cost: card.cost });
      }
    }
  }
  return targets.sort((a, b) => a.cost - b.cost).slice(0, Math.max(0, Math.floor(limit)));
}

function syncProfile(target: PlayerProfile, source: PlayerProfile): void {
  target.currency = source.currency;
  target.totalXp = source.totalXp;
  target.unlockedFighters = [...source.unlockedFighters];
  target.unlockedForms = JSON.parse(JSON.stringify(source.unlockedForms)) as Record<string, string[]>;
  target.fighters = JSON.parse(JSON.stringify(source.fighters)) as PlayerProfile['fighters'];
  target.achievements = JSON.parse(JSON.stringify(source.achievements)) as PlayerProfile['achievements'];
  target.totals = { ...source.totals };
  target.flags = { ...source.flags };
  target.updatedAt = source.updatedAt;
}

function fail(profile: PlayerProfile, reason: ProgressionFailureReason): ProgressionMutationResult {
  return { ok: false, reason, cost: 0, profile };
}

/**
 * Purchase order: validate against the store's live profile (the document that
 * will be persisted), mutate inside `store.update`, which snapshots and rolls
 * back on throw, then mirror the result onto the caller's profile so an
 * optimistic UI copy stays in sync.
 */
export function unlockFighterAndPersist(
  profile: PlayerProfile,
  store: ProfileStore,
  fighterId: FighterId,
): ProgressionMutationResult {
  if (!profile || typeof profile !== 'object') return fail(profile, 'invalid-profile');
  if (!hasStore(store)) return fail(profile, 'store-closed');

  let failure: FighterUnlockReason | null = null;
  let spent = 0;
  try {
    store.update((live) => {
      // Read the reason before mutating so a failed unlock never half-applies.
      const check = canUnlockFighter(live, fighterId);
      if (!check.ok) {
        failure = check.reason ?? 'unknown-fighter';
        return;
      }
      const before = live.currency;
      if (!unlockFighter(live, fighterId)) {
        failure = 'unknown-fighter';
        return;
      }
      spent = Math.max(0, before - live.currency);
    });
  } catch {
    return fail(profile, 'store-closed');
  }
  if (failure !== null) return fail(profile, failure);

  const live = store.get();
  if (profile !== live) syncProfile(profile, live);
  return { ok: true, reason: null, cost: spent, profile: live };
}

export function unlockFormAndPersist(
  profile: PlayerProfile,
  store: ProfileStore,
  spec: FighterSpec,
  index: number,
): ProgressionMutationResult {
  if (!profile || typeof profile !== 'object') return fail(profile, 'invalid-profile');
  if (!spec || !Array.isArray(spec.forms)) return fail(profile, 'invalid-target');
  if (!hasStore(store)) return fail(profile, 'store-closed');
  resolveSpec(spec);
  if (!spec.forms[index]) return fail(profile, 'invalid-form');

  let failure: FormUnlockReason | null = null;
  let spent = 0;
  try {
    store.update((live) => {
      resolveSpec(spec);
      const check = canUnlockForm(live, spec, index);
      if (!check.ok) {
        failure = check.reason ?? 'invalid-form';
        return;
      }
      const before = live.currency;
      if (!unlockForm(live, spec, index)) {
        failure = 'invalid-form';
        return;
      }
      spent = Math.max(0, before - live.currency);
    });
  } catch {
    return fail(profile, 'store-closed');
  }
  if (failure !== null) return fail(profile, failure);

  const live = store.get();
  if (profile !== live) syncProfile(profile, live);
  return { ok: true, reason: null, cost: spent, profile: live };
}

export function purchaseUpgradeAndPersist(
  profile: PlayerProfile,
  store: ProfileStore,
  fighterId: FighterId,
  track: string,
): ProgressionMutationResult {
  if (!profile || typeof profile !== 'object') return fail(profile, 'invalid-profile');
  if (!hasStore(store)) return fail(profile, 'store-closed');
  if (!upgradeNode(fighterId, track)) return fail(profile, 'unknown-node');

  const nodeId = track as UpgradeNodeId;
  let failure: UpgradeBlockReason | null = null;
  let spent = 0;
  try {
    store.update((live) => {
      if (!isFighterOwnedForUpgrades(live, fighterId)) {
        failure = 'fighter-locked';
        return;
      }
      const node = upgradeNode(fighterId, track);
      if (!node) {
        failure = 'unknown-node';
        return;
      }
      const rank = live.fighters?.[fighterId]?.upgradeRanks?.[nodeId] ?? 0;
      const expected = upgradeCost(node, rank);
      const before = live.currency;
      const check = canPurchase(live, fighterId, nodeId);
      if (!check.ok) {
        failure = check.reason ?? 'unknown-node';
        return;
      }
      if (!purchaseUpgrade(live, fighterId, nodeId)) {
        failure = 'unknown-node';
        return;
      }
      spent = Math.max(expected, before - live.currency);
    });
  } catch {
    return fail(profile, 'store-closed');
  }
  if (failure !== null) return fail(profile, failure);

  const live = store.get();
  if (profile !== live) syncProfile(profile, live);
  return { ok: true, reason: null, cost: spent, profile: live };
}

export interface CanStartMatchOptions {
  /** Sides the player controls. Defaults to [0] in CPU mode and [0, 1] locally. */
  readonly playerSides?: readonly (0 | 1)[];
  readonly mode?: 'cpu' | 'local';
}

function controllableSides(options: CanStartMatchOptions): readonly (0 | 1)[] {
  if (options.playerSides) return options.playerSides;
  return options.mode === 'local' ? [0, 1] : [0];
}

function matchFighterCheck(side: 0 | 1, fighterId: string, profile: PlayerProfile, controllable: boolean): MatchFighterCheck {
  if (!isRosterFighter(fighterId)) {
    // Legacy handcrafted fighters (`ryujin`, `shiro`) are not roster ids and are
    // not economy-gated; simulation-level availability stays Game's concern.
    return { side, fighterId, controllable, unlocked: true, reason: null, fighter: null };
  }
  const unlocked = isFighterUnlocked(profile, fighterId);
  return {
    side,
    fighterId,
    controllable,
    unlocked,
    reason: !unlocked && controllable ? 'fighter-locked' : null,
    fighter: unlocked ? getFighterProgress(profile, fighterId) : null,
  };
}

/**
 * Gate for the FIGHT button. Only player-controlled sides must own their
 * fighter; a CPU opponent may mirror a locked fighter so vs-CPU works on a
 * fresh save. Mirror matches are legal and never blocked.
 */
export function canStartMatch(
  profile: PlayerProfile,
  p1: string,
  p2: string,
  options: CanStartMatchOptions = {},
): MatchStartCheck {
  const sides = controllableSides(options);
  const fighters: [MatchFighterCheck, MatchFighterCheck] = [
    matchFighterCheck(0, String(p1), profile, sides.includes(0)),
    matchFighterCheck(1, String(p2), profile, sides.includes(1)),
  ];
  const reasons: string[] = [];
  for (const check of fighters) {
    if (check.reason === 'fighter-locked') reasons.push(`${check.fighterId} is locked`);
  }
  return { ok: reasons.length === 0, reasons, fighters };
}
