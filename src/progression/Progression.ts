import {
  ALL_FIGHTER_IDS,
  STARTING_FIGHTERS,
  type FighterId,
  type FighterSpec,
} from '../fighters/roster/Shared';
import type { FighterStats } from '../fighters/types';
import {
  applyMasteryStats,
  applyXp,
  formKey,
  formMasteryChecks,
  TOTAL_XP_TO_MASTERY_MAX,
  type FormMasteryCheck,
} from './Mastery';
import {
  applyUpgradeEffects,
  FIGHTER_ARCHETYPES,
  getUpgradeEffects,
  getUpgradeStates,
  getUpgradeTreeForFighter,
  purchaseUpgrade,
  type UpgradeEffects,
  type UpgradePurchaseCheck,
} from './Upgrades';
import {
  createAchievementProgress,
  createFighterProgress,
  STARTING_CURRENCY,
  type Achievement,
  type AchievementProgress,
  type FighterProgress,
  type FighterUnlockCheck,
  type MatchOutcome,
  type MatchReward,
  type MatchRewardCurrency,
  type MatchRewardXp,
  type MatchSummary,
  type PlayerProfile,
} from './ProfileTypes';
import type { ProfileStore } from './ProfileStore';
import type { FormUnlockReason } from './ApiTypes';

export { canPurchase as canPurchaseUpgrade } from './Upgrades';
export { ProfileStore } from './ProfileStore';
export type { ProfileStorageMode, StoredProfileRecord } from './ProfileStore';
export {
  applyXp,
  formKey,
  getMasteryProgress,
  getMasteryRank,
  masteryFromTotalXp,
  totalXpForMastery,
  xpToNext,
} from './Mastery';
export { applyUpgradeEffects, FIGHTER_ARCHETYPES, getUpgradeEffects, getUpgradeStates, purchaseUpgrade };
export type { UpgradeEffects, UpgradePurchaseCheck };

/** Starting roster is always unlocked, independent of profile contents. */
export const STARTING_ROSTER: readonly FighterId[] = STARTING_FIGHTERS;

export const FIGHTER_UNLOCK_COSTS: Record<FighterId, number> = {
  goku: 0,
  vegeta: 450,
  broly: 900,
  gohan: 600,
  frieza: 800,
  luffy: 0,
  zoro: 500,
  sanji: 500,
  shanks: 850,
  law: 700,
  naruto: 0,
  sasuke: 550,
  madara: 1000,
  kakashi: 600,
  obito: 850,
  jotaro: 0,
  dio: 900,
  giorno: 850,
  josuke: 650,
  diavolo: 900,
  ichigo: 0,
  aizen: 1000,
  kenpachi: 800,
  byakuya: 700,
  yamamoto: 1000,
};

/** Currency price for form slots 0..5, flat beyond. Mastery is also required. */
export const FORM_UNLOCK_COSTS: readonly number[] = [200, 350, 500, 700, 900, 1200];

export const PROGRESSION_RULES = Object.freeze({
  startingCurrency: STARTING_CURRENCY,
  outcomeXp: { win: 120, loss: 55, draw: 70 } as Record<MatchOutcome, number>,
  outcomeCurrency: { win: 100, loss: 30, draw: 45 } as Record<MatchOutcome, number>,
  performanceXpMax: 100,
  parryXpMax: 30,
  ultimateXp: 15,
  comboXpMax: 60,
  comboXpPerHit: 5,
  firstWinXp: 150,
  firstWinCurrency: 100,
  performanceCurrencyMax: 70,
  parryCurrencyMax: 20,
});

export type AchievementEvaluation = {
  unlocked: string[];
  xpGained: number;
  currencyGained: number;
};

export type AchievementState = AchievementProgress & {
  achievement: Achievement;
};

/**
 * Canonical reason unions live in `ApiTypes.ts` and are re-exported here so
 * existing imports from `Progression` keep type-checking unchanged.
 */
export type {
  ChallengeCard,
  ChallengeRewards,
  FighterCard,
  FighterUnlockReason,
  FormCard,
  FormUnlockReason,
  MatchBlockReason,
  MatchFighterCheck,
  MatchStartCheck,
  ProfileSummary,
  ProgressionFailureReason,
  ProgressionMutationResult,
  UpgradeBlockReason,
  UpgradeCard,
} from './ApiTypes';
export type { FighterUnlockCheck } from './ProfileTypes';
export {
  canStartMatch,
  getAvailableUnlocks,
  getChallengeCard,
  getFighterBattleStats,
  getFighterCards,
  getFighterStatProgression,
  getFormCards,
  getProfileSummary,
  getUpgradeCards,
  getUpgradeSummary,
  isRosterFighter,
  purchaseUpgradeAndPersist,
  unlockFighterAndPersist,
  unlockFormAndPersist,
} from './ProgressionApi';
export type { CanStartMatchOptions, FighterStatProgression, UnlockTarget, UnlockTargetKind } from './ProgressionApi';

export type FormUnlockCheck = {
  ok: boolean;
  reason: FormUnlockReason | null;
  cost: number;
  requiredMastery: number;
  mastery: number;
};

export type FormState = {
  index: number;
  key: string;
  name: string;
  shortName: string;
  unlocked: boolean;
  masteryRequired: number;
  masteryMet: boolean;
  cost: number;
  affordable: boolean;
  canUnlock: boolean;
  reason: FormUnlockReason | null;
};

export const ACHIEVEMENTS: readonly Achievement[] = [
  {
    id: 'first_blood',
    name: 'First Blood',
    description: 'Win your first match.',
    metric: 'wins',
    target: 1,
    rewardCurrency: 100,
    rewardXp: 50,
  },
  {
    id: 'ten_wins',
    name: 'Tenfold',
    description: 'Win 10 matches.',
    metric: 'wins',
    target: 10,
    rewardCurrency: 300,
    rewardXp: 150,
  },
  {
    id: 'combo_10',
    name: 'Chain Artist',
    description: 'Reach a 10-hit combo.',
    metric: 'bestCombo',
    target: 10,
    rewardCurrency: 150,
    rewardXp: 75,
  },
  {
    id: 'parry_adept',
    name: 'Perfect Read',
    description: 'Land 25 parries across all matches.',
    metric: 'parries',
    target: 25,
    rewardCurrency: 200,
    rewardXp: 100,
  },
  {
    id: 'ultimate_five',
    name: 'Finisher',
    description: 'Land 5 ultimates.',
    metric: 'ultimates',
    target: 5,
    rewardCurrency: 250,
    rewardXp: 100,
  },
  {
    id: 'damage_10k',
    name: 'Wall Breaker',
    description: 'Deal 10,000 total damage.',
    metric: 'damage',
    target: 10_000,
    rewardCurrency: 250,
    rewardXp: 100,
  },
  {
    id: 'veteran_25',
    name: 'Veteran',
    description: 'Play 25 matches.',
    metric: 'matches',
    target: 25,
    rewardCurrency: 300,
    rewardXp: 150,
  },
  {
    id: 'mastery_25',
    name: 'Adept',
    description: 'Reach mastery 25 with any fighter.',
    metric: 'mastery',
    target: 25,
    rewardCurrency: 300,
    rewardXp: 150,
  },
  {
    id: 'mastery_100',
    name: 'Limit Break',
    description: 'Reach mastery 100 with any fighter.',
    metric: 'mastery',
    target: 100,
    rewardCurrency: 1000,
    rewardXp: 500,
  },
  {
    id: 'roster_10',
    name: 'Gathering Storm',
    description: 'Unlock 10 fighters.',
    metric: 'fighters',
    target: 10,
    rewardCurrency: 400,
    rewardXp: 100,
  },
  {
    id: 'form_collector',
    name: 'Beyond Form',
    description: 'Unlock 5 forms.',
    metric: 'forms',
    target: 5,
    rewardCurrency: 350,
    rewardXp: 100,
  },
  {
    id: 'upgraded_15',
    name: 'Forged',
    description: 'Purchase 15 total upgrade ranks.',
    metric: 'upgrades',
    target: 15,
    rewardCurrency: 300,
    rewardXp: 100,
  },
];

const SPEC_REGISTRY = new Map<FighterId, FighterSpec>();

/**
 * Roster specs are registered by the UI/roster loader rather than imported
 * here. This keeps progression decoupled from all 25 fighter bundles while
 * enabling spec-driven challenges and form gates when specs are available.
 */
export function registerFighterSpec(spec: FighterSpec): void {
  SPEC_REGISTRY.set(spec.id, spec);
}

export function registerFighterSpecs(specs: readonly FighterSpec[]): void {
  for (const spec of specs) registerFighterSpec(spec);
}

export function getFighterSpec(fighterId: FighterId): FighterSpec | undefined {
  return SPEC_REGISTRY.get(fighterId);
}

export function clearFighterSpecRegistry(): void {
  SPEC_REGISTRY.clear();
}

/**
 * Defensive reads for legacy/partial profiles. `RYUJIN`/`SHIRO` and older saves
 * can hand progression a document without `flags`, `fighters` or the unlock
 * arrays; these guards keep menu code total instead of throwing mid-render.
 */
function isRosterFighterId(value: unknown): value is FighterId {
  return typeof value === 'string' && (ALL_FIGHTER_IDS as readonly string[]).includes(value);
}

function debugUnlockAll(profile: PlayerProfile | null | undefined): boolean {
  return profile?.flags?.debugUnlockAll === true;
}

function unlockedFighterList(profile: PlayerProfile | null | undefined): readonly unknown[] {
  return Array.isArray(profile?.unlockedFighters) ? profile.unlockedFighters : [];
}

export function getFighterProgress(profile: PlayerProfile, fighterId: FighterId): FighterProgress {
  if (!profile || typeof profile !== 'object') {
    // Detached record: callers still get a sane, non-shared shape instead of a throw.
    return createFighterProgress(fighterId);
  }
  if (!profile.fighters || typeof profile.fighters !== 'object') profile.fighters = {};
  let fighter = profile.fighters[fighterId];
  if (!fighter) {
    fighter = createFighterProgress(fighterId);
    profile.fighters[fighterId] = fighter;
  }
  return fighter;
}

export function getUnlockedFighters(profile: PlayerProfile): FighterId[] {
  if (!profile || typeof profile !== 'object') return [...STARTING_FIGHTERS];
  if (debugUnlockAll(profile)) return [...ALL_FIGHTER_IDS];
  const unlocked = new Set<FighterId>(STARTING_FIGHTERS);
  for (const id of unlockedFighterList(profile)) {
    // Saves from the legacy handcrafted fighters must never leak into the roster.
    if (isRosterFighterId(id)) unlocked.add(id);
  }
  return ALL_FIGHTER_IDS.filter((id) => unlocked.has(id));
}

export function isFighterUnlocked(profile: PlayerProfile, fighterId: FighterId): boolean {
  // Only roster ids are unlockable; legacy ids (`ryujin`, `shiro`) resolve to false.
  if (!isRosterFighterId(fighterId)) return false;
  if (!profile || typeof profile !== 'object') return STARTING_FIGHTERS.includes(fighterId);
  if (debugUnlockAll(profile)) return true;
  if (STARTING_FIGHTERS.includes(fighterId)) return true;
  return unlockedFighterList(profile).includes(fighterId);
}

export function fighterUnlockCost(fighterId: FighterId): number {
  return FIGHTER_UNLOCK_COSTS[fighterId] ?? 10_000;
}

export function canUnlockFighter(profile: PlayerProfile, fighterId: FighterId): FighterUnlockCheck {
  if (!Object.prototype.hasOwnProperty.call(FIGHTER_UNLOCK_COSTS, fighterId)) {
    return { ok: false, reason: 'unknown-fighter', cost: 0 };
  }
  if (isFighterUnlocked(profile, fighterId)) {
    return { ok: false, reason: 'already-unlocked', cost: 0 };
  }
  const cost = fighterUnlockCost(fighterId);
  if (profile.currency < cost) return { ok: false, reason: 'currency', cost };
  return { ok: true, reason: null, cost };
}

/** Spends currency and unlocks a fighter. Idempotent failure leaves profile untouched. */
export function unlockFighter(profile: PlayerProfile, fighterId: FighterId): boolean {
  const check = canUnlockFighter(profile, fighterId);
  if (!check.ok) return false;
  const cost = check.cost;
  profile.currency = Math.max(0, profile.currency - cost);
  profile.totals.currencySpent += cost;
  if (!profile.unlockedFighters.includes(fighterId)) profile.unlockedFighters.push(fighterId);
  getFighterProgress(profile, fighterId);
  return true;
}

export function formUnlockCost(index: number): number {
  if (!Number.isFinite(index)) return FORM_UNLOCK_COSTS[0];
  const slot = Math.max(0, Math.floor(index));
  if (slot < FORM_UNLOCK_COSTS.length) return FORM_UNLOCK_COSTS[slot];
  return FORM_UNLOCK_COSTS[FORM_UNLOCK_COSTS.length - 1] + (slot - FORM_UNLOCK_COSTS.length + 1) * 250;
}

export function isFormUnlocked(profile: PlayerProfile, spec: FighterSpec, formIndex: number): boolean {
  if (profile.flags.debugUnlockAll) return true;
  const form = spec.forms[formIndex];
  if (!form) return false;
  const keys = new Set(profile.unlockedForms[spec.id] ?? []);
  return formAliases(form, formIndex).some((alias) => keys.has(alias));
}

function formAliases(form: FighterSpec['forms'][number], index: number): string[] {
  const aliases = new Set<string>();
  aliases.add(formKey(form, index));
  const short = typeof form.shortName === 'string' ? form.shortName.trim() : '';
  const name = typeof form.name === 'string' ? form.name.trim() : '';
  if (short.length > 0) aliases.add(short);
  if (name.length > 0) aliases.add(name);
  aliases.add(`form-${index}`);
  return [...aliases];
}

export function unlockedFormCount(profile: PlayerProfile, spec: FighterSpec): number {
  if (profile.flags.debugUnlockAll) return spec.forms.length;
  const keys = new Set(profile.unlockedForms[spec.id] ?? []);
  const seen = new Set<string>();
  let count = 0;
  spec.forms.forEach((form, index) => {
    const key = formKey(form, index);
    if (seen.has(key)) return;
    seen.add(key);
    if (formAliases(form, index).some((alias) => keys.has(alias))) count++;
  });
  return count;
}

export function canUnlockForm(
  profile: PlayerProfile,
  spec: FighterSpec,
  formIndex: number,
): FormUnlockCheck {
  const form = spec.forms[formIndex];
  const mastery = getFighterProgress(profile, spec.id).mastery;
  if (!form) {
    return { ok: false, reason: 'invalid-form', cost: 0, requiredMastery: 0, mastery };
  }
  if (isFormUnlocked(profile, spec, formIndex)) {
    return { ok: false, reason: 'already-unlocked', cost: 0, requiredMastery: form.unlockMastery, mastery };
  }
  if (!isFighterUnlocked(profile, spec.id)) {
    return {
      ok: false,
      reason: 'fighter-locked',
      cost: formUnlockCost(formIndex),
      requiredMastery: form.unlockMastery,
      mastery,
    };
  }
  const cost = formUnlockCost(formIndex);
  if (mastery < form.unlockMastery) {
    return { ok: false, reason: 'mastery', cost, requiredMastery: form.unlockMastery, mastery };
  }
  if (profile.currency < cost) {
    return { ok: false, reason: 'currency', cost, requiredMastery: form.unlockMastery, mastery };
  }
  return { ok: true, reason: null, cost, requiredMastery: form.unlockMastery, mastery };
}

/** Spends currency and permanently unlocks a form for its fighter. */
export function unlockForm(profile: PlayerProfile, spec: FighterSpec, formIndex: number): boolean {
  const check = canUnlockForm(profile, spec, formIndex);
  if (!check.ok) return false;
  const form = spec.forms[formIndex];
  if (!form) return false;
  const key = formKey(form, formIndex);
  const forms = profile.unlockedForms[spec.id] ?? [];
  if (!forms.includes(key)) forms.push(key);
  profile.unlockedForms[spec.id] = forms;
  profile.currency = Math.max(0, profile.currency - check.cost);
  profile.totals.currencySpent += check.cost;
  return true;
}

export function getFormStates(profile: PlayerProfile, spec: FighterSpec): FormState[] {
  return spec.forms.map((form, index) => {
    const check = canUnlockForm(profile, spec, index);
    return {
      index,
      key: formKey(form, index),
      name: form.name,
      shortName: form.shortName,
      unlocked: isFormUnlocked(profile, spec, index),
      masteryRequired: form.unlockMastery,
      masteryMet: check.mastery >= form.unlockMastery,
      cost: formUnlockCost(index),
      affordable: profile.currency >= formUnlockCost(index),
      canUnlock: check.ok,
      reason: check.reason,
    };
  });
}

export function readyFormKeys(profile: PlayerProfile, spec: FighterSpec): string[] {
  if (!isFighterUnlocked(profile, spec.id) || profile.flags.debugUnlockAll) return [];
  return getFormStates(profile, spec)
    .filter((state) => !state.unlocked && state.masteryMet)
    .map((state) => state.key);
}

export function formMasteryStatus(profile: PlayerProfile, spec: FighterSpec): FormMasteryCheck[] {
  return getFormMasteryChecks(profile, spec);
}

/** Combines mastery baseline with purchased upgrades into battle-ready stats. */
export function getBattleStats(
  base: FighterStats,
  profile: PlayerProfile,
  fighterId: FighterId,
  archetype = FIGHTER_ARCHETYPES[fighterId] ?? 'balanced',
): FighterStats {
  const fighter = getFighterProgress(profile, fighterId);
  return applyUpgradeEffects(applyMasteryStats(base, fighter.mastery), getUpgradeEffects(profile, fighterId, archetype));
}

export function outcomeFor(winner: 0 | 1 | null): MatchOutcome {
  if (winner === 0) return 'win';
  if (winner === 1) return 'loss';
  return 'draw';
}

function clampInt(value: number | undefined, fallback: number, min: number, max: number): number {
  if (typeof value !== 'number' || !Number.isFinite(value)) return fallback;
  return Math.min(max, Math.max(min, Math.floor(value)));
}

function grantCurrency(profile: PlayerProfile, amount: number): number {
  const gained = Math.max(0, Math.floor(Number.isFinite(amount) ? amount : 0));
  profile.currency += gained;
  profile.totals.currencyEarned += gained;
  return gained;
}

function grantFighterXp(profile: PlayerProfile, fighter: FighterProgress, amount: number): number {
  const result = applyXp(fighter, amount);
  profile.totalXp += result.xpApplied;
  profile.totals.xpEarned += result.xpApplied;
  return result.xpApplied;
}

function updateChallenge(
  profile: PlayerProfile,
  fighter: FighterProgress,
  spec: FighterSpec,
  summary: MatchSummary,
  outcome: MatchOutcome,
  now: number,
): { completed: boolean; currency: number; xp: number } {
  const challenge = spec.challenge;
  if (!challenge || fighter.challenge.completed) {
    return { completed: false, currency: 0, xp: 0 };
  }
  const threshold = Math.max(1, Math.floor(Number.isFinite(challenge.threshold) ? challenge.threshold : 1));

  let value = 0;
  switch (challenge.target) {
    case 'win':
      value = outcome === 'win' ? 1 : 0;
      break;
    case 'ultimate':
      value = summary.ultimateLanded === true ? 1 : 0;
      break;
    case 'combo':
      value = clampInt(summary.maxCombo, 0, 0, 999);
      break;
    case 'parry':
      value = clampInt(summary.parries, 0, 0, 999);
      break;
    case 'form':
      value = Array.isArray(summary.formsUsed) ? new Set(summary.formsUsed).size : 0;
      break;
    case 'damage':
      value = clampInt(summary.damageDealt, 0, 0, 1_000_000);
      break;
  }

  const nextProgress =
    challenge.target === 'combo'
      ? Math.max(fighter.challenge.progress, value)
      : fighter.challenge.progress + value;
  fighter.challenge.progress = Math.min(threshold, Math.max(0, nextProgress));
  if (fighter.challenge.progress < threshold) {
    return { completed: false, currency: 0, xp: 0 };
  }

  fighter.challenge.completed = true;
  fighter.challenge.completedAt = now;
  const currency = grantCurrency(profile, challenge.rewardCurrency);
  const xp = grantFighterXp(profile, fighter, challenge.rewardXp);
  return { completed: true, currency, xp };
}

function achievementMetric(profile: PlayerProfile, metric: Achievement['metric']): number {
  switch (metric) {
    case 'matches':
      return profile.totals.matches;
    case 'wins':
      return profile.totals.wins;
    case 'bestCombo':
      return profile.totals.bestCombo;
    case 'ultimates':
      return profile.totals.ultimatesLanded;
    case 'parries':
      return profile.totals.parries;
    case 'damage':
      return profile.totals.damageDealt;
    case 'mastery':
      return Math.max(1, ...Object.values(profile.fighters).map((fighter) => fighter.mastery));
    case 'fighters':
      return profile.flags.debugUnlockAll ? ALL_FIGHTER_IDS.length : profile.unlockedFighters.length;
    case 'forms': {
      if (profile.flags.debugUnlockAll) return 999;
      let total = 0;
      for (const forms of Object.values(profile.unlockedForms)) {
        total += new Set(forms).size;
      }
      return total;
    }
    case 'upgrades': {
      let ranks = 0;
      for (const fighter of Object.values(profile.fighters)) {
        for (const rank of Object.values(fighter.upgradeRanks)) {
          if (Number.isFinite(rank)) ranks += Math.max(0, Math.floor(rank));
        }
      }
      return ranks;
    }
  }
}

/** Read-only catalog state for menus; missing entries show zero progress. */
export function getAchievementStates(profile: PlayerProfile): AchievementState[] {
  return ACHIEVEMENTS.map((achievement) => {
    const state = profile.achievements[achievement.id] ?? createAchievementProgress();
    return {
      achievement,
      progress: state.progress,
      unlocked: state.unlocked,
      unlockedAt: state.unlockedAt,
    };
  });
}

/** Evaluates every achievement, awarding newly completed ones exactly once. */
export function evaluateAchievements(
  profile: PlayerProfile,
  fighterId: FighterId,
  now = Date.now(),
): AchievementEvaluation {
  const fighter = getFighterProgress(profile, fighterId);
  const unlocked: string[] = [];
  let xpGained = 0;
  let currencyGained = 0;

  for (const achievement of ACHIEVEMENTS) {
    const state = profile.achievements[achievement.id] ?? createAchievementProgress();
    profile.achievements[achievement.id] = state;
    const metric = achievementMetric(profile, achievement.metric);
    state.progress = Math.min(achievement.target, Math.max(state.progress, metric));
    if (state.unlocked || metric < achievement.target) continue;

    state.progress = achievement.target;
    state.unlocked = true;
    state.unlockedAt = now;
    unlocked.push(achievement.id);
    currencyGained += grantCurrency(profile, achievement.rewardCurrency);
    xpGained += grantFighterXp(profile, fighter, achievement.rewardXp);
  }

  return { unlocked, xpGained, currencyGained };
}

/**
 * Main gameplay hook. Mutates the profile and, when a store is supplied,
 * notifies subscribers and schedules its debounced save.
 */
export function grantMatchRewards(
  profile: PlayerProfile,
  summary: MatchSummary,
  store?: ProfileStore,
  now = Date.now(),
): MatchReward {
  if (!ALL_FIGHTER_IDS.includes(summary.fighterId)) {
    throw new Error(`Unknown fighter id for progression: ${String(summary.fighterId)}`);
  }

  const fighter = getFighterProgress(profile, summary.fighterId);
  const outcome = outcomeFor(summary.winner);
  const damageDealt = clampInt(summary.damageDealt, 0, 0, 1_000_000);
  const maxCombo = clampInt(summary.maxCombo, 0, 0, 999);
  const parries = clampInt(summary.parries, 0, 0, 999);
  const formsUsed = Array.isArray(summary.formsUsed)
    ? [...new Set(summary.formsUsed.filter((form): form is string => typeof form === 'string' && form.length > 0))]
    : [];
  const ultimateLanded = summary.ultimateLanded === true;
  const durationTicks = clampInt(summary.durationTicks, 0, 0, 100_000_000);
  const masteryBefore = fighter.mastery;
  const firstWinWithFighter = outcome === 'win' && fighter.wins === 0;

  const xp: MatchRewardXp = {
    outcome: grantFighterXp(profile, fighter, PROGRESSION_RULES.outcomeXp[outcome]),
    performance: 0,
    combo: grantFighterXp(profile, fighter, Math.min(PROGRESSION_RULES.comboXpMax, maxCombo * PROGRESSION_RULES.comboXpPerHit)),
    firstWin: grantFighterXp(profile, fighter, firstWinWithFighter ? PROGRESSION_RULES.firstWinXp : 0),
    challenge: 0,
    achievement: 0,
    total: 0,
  };

  const performanceXp =
    Math.min(PROGRESSION_RULES.performanceXpMax, Math.round(damageDealt / 10)) +
    Math.min(PROGRESSION_RULES.parryXpMax, parries * 6) +
    (ultimateLanded ? PROGRESSION_RULES.ultimateXp : 0);
  xp.performance = grantFighterXp(profile, fighter, performanceXp);

  const performanceCurrency =
    Math.min(PROGRESSION_RULES.performanceCurrencyMax, Math.round(damageDealt / 15)) +
    Math.min(PROGRESSION_RULES.parryCurrencyMax, parries * 2);
  const firstWinCurrency = firstWinWithFighter
    ? grantCurrency(profile, PROGRESSION_RULES.firstWinCurrency)
    : 0;
  const currency: MatchRewardCurrency = {
    outcome: grantCurrency(profile, PROGRESSION_RULES.outcomeCurrency[outcome]),
    performance: grantCurrency(profile, performanceCurrency),
    firstWin: firstWinCurrency,
    challenge: 0,
    achievement: 0,
    total: 0,
  };

  // Fighter/totals bookkeeping happens before achievements so metrics are current.
  fighter.matches++;
  if (outcome === 'win') fighter.wins++;
  else if (outcome === 'loss') fighter.losses++;
  else fighter.draws++;
  fighter.totalDamage += damageDealt;
  if (ultimateLanded) fighter.ultimatesLanded++;
  fighter.parries += parries;
  fighter.bestCombo = Math.max(fighter.bestCombo, maxCombo);
  for (const form of formsUsed) if (!fighter.formsUsed.includes(form)) fighter.formsUsed.push(form);
  fighter.lastPlayedAt = now;

  profile.totals.matches++;
  if (outcome === 'win') profile.totals.wins++;
  else if (outcome === 'loss') profile.totals.losses++;
  else profile.totals.draws++;
  profile.totals.damageDealt += damageDealt;
  if (ultimateLanded) profile.totals.ultimatesLanded++;
  profile.totals.parries += parries;
  profile.totals.bestCombo = Math.max(profile.totals.bestCombo, maxCombo);
  profile.totals.formsUsed += formsUsed.length;
  profile.totals.playtimeTicks += durationTicks;

  const spec = getFighterSpec(summary.fighterId);
  let challengeCompleted = false;
  if (spec) {
    const challenge = updateChallenge(profile, fighter, spec, summary, outcome, now);
    challengeCompleted = challenge.completed;
    xp.challenge = challenge.xp;
    currency.challenge = challenge.currency;
  }

  const achievements = evaluateAchievements(profile, summary.fighterId, now);
  xp.achievement = achievements.xpGained;
  currency.achievement = achievements.currencyGained;

  xp.total = xp.outcome + xp.performance + xp.combo + xp.firstWin + xp.challenge + xp.achievement;
  currency.total =
    currency.outcome +
    currency.performance +
    currency.firstWin +
    currency.challenge +
    currency.achievement;

  const formsReady = spec ? readyFormKeys(profile, spec) : [];
  const masteryAfter = fighter.mastery;
  profile.updatedAt = now;

  if (store) {
    store.update((current) => {
      if (current !== profile) Object.assign(current, profile);
    });
  }

  return {
    fighterId: summary.fighterId,
    outcome,
    xp,
    currency,
    xpTotal: xp.total,
    currencyTotal: currency.total,
    masteryBefore,
    masteryAfter,
    levelsGained: Math.max(0, masteryAfter - masteryBefore),
    firstWinWithFighter,
    challengeCompleted,
    formsReady,
    achievementsUnlocked: achievements.unlocked,
    timestamp: now,
  };
}

/**
 * Debug helper: unlocks every fighter, maxes mastery and upgrades, and grants
 * a large currency buffer. `flags.debugUnlockAll` also bypasses form ownership
 * for specs that are not registered in this module.
 */
export function unlockAllForDebug(profile: PlayerProfile, now = Date.now()): void {
  profile.flags.debugUnlockAll = true;
  profile.unlockedFighters = [...ALL_FIGHTER_IDS];
  profile.currency = Math.max(profile.currency, 1_000_000);

  for (const fighterId of ALL_FIGHTER_IDS) {
    const fighter = getFighterProgress(profile, fighterId);
    fighter.xp = TOTAL_XP_TO_MASTERY_MAX;
    fighter.mastery = 100;
    for (const node of getUpgradeTreeForFighter(fighterId)) {
      fighter.upgradeRanks[node.id] = node.maxRank;
    }
  }
  profile.totalXp = Math.max(profile.totalXp, TOTAL_XP_TO_MASTERY_MAX * ALL_FIGHTER_IDS.length);

  for (const achievement of ACHIEVEMENTS) {
    const state = profile.achievements[achievement.id] ?? createAchievementProgress();
    state.progress = achievement.target;
    state.unlocked = true;
    state.unlockedAt = state.unlockedAt ?? now;
    profile.achievements[achievement.id] = state;
  }

  for (const spec of SPEC_REGISTRY.values()) {
    const forms = spec.forms.map((form, index) => formKey(form, index));
    profile.unlockedForms[spec.id] = [...new Set(forms)];
    const fighter = getFighterProgress(profile, spec.id);
    fighter.challenge.progress = Math.max(1, Math.floor(spec.challenge.threshold));
    fighter.challenge.completed = true;
    fighter.challenge.completedAt = fighter.challenge.completedAt ?? now;
  }
  profile.updatedAt = now;
}

/** Re-exported so UI code can show the same mastery gates as gameplay. */
export function getFormMasteryChecks(profile: PlayerProfile, spec: FighterSpec): FormMasteryCheck[] {
  return formMasteryChecks(getFighterProgress(profile, spec.id), spec);
}
