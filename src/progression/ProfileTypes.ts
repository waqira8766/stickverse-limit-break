import { ALL_FIGHTER_IDS, STARTING_FIGHTERS, type FighterId } from '../fighters/roster/Shared';
import type { FighterUnlockReason, FormUnlockReason, UpgradeBlockReason } from './ApiTypes';

/**
 * Version of the persisted player profile document. Bump this when the shape
 * changes and add a migration in `ProfileStore.ts` under `PROFILE_MIGRATIONS`.
 */
export const PROFILE_SCHEMA_VERSION = 1;

/** Every new local profile starts with enough currency for one mid-tier unlock. */
export const STARTING_CURRENCY = 500;

export const MASTERY_MIN = 1;
export const MASTERY_MAX = 100;

export const UPGRADE_NODE_IDS = [
  'energyEfficiency',
  'cooldown',
  'defense',
  'mobility',
  'comboCapacity',
  'specialPower',
] as const;

export type UpgradeNodeId = (typeof UPGRADE_NODE_IDS)[number];

/** A single stat effect owned by an upgrade node. */
export type UpgradeStat =
  | 'energyCost'
  | 'cooldown'
  | 'damageTaken'
  | 'mobility'
  | 'comboCapacity'
  | 'specialDamage';

export interface UpgradePrerequisite {
  readonly nodeId: UpgradeNodeId;
  readonly rank: number;
}

/**
 * Data-driven upgrade template. Each fighter gets a copy tuned by archetype
 * (see `Upgrades.ts`); the profile only persists purchased ranks.
 */
export interface UpgradeNode {
  readonly id: UpgradeNodeId;
  readonly name: string;
  readonly description: string;
  readonly stat: UpgradeStat;
  readonly maxRank: number;
  readonly baseCost: number;
  readonly costGrowth: number;
  readonly masteryRequired: number;
  readonly prerequisites: readonly UpgradePrerequisite[];
  /** Improvement per rank. Percent nodes use fractions (0.03 = 3%). */
  readonly perRank: number;
}

/** Resolved view of one node for a particular profile, used by the UI. */
export interface UpgradeState {
  readonly node: UpgradeNode;
  readonly rank: number;
  readonly nextCost: number | null;
  readonly requiredMastery: number | null;
  readonly canPurchase: boolean;
  readonly maxed: boolean;
  /** Why the next rank is blocked, `null` when purchasable or maxed. */
  readonly reason: UpgradeBlockReason | null;
}

export type ChallengeTarget = 'win' | 'ultimate' | 'combo' | 'parry' | 'form' | 'damage';

/** Canonical unlock check shared by `Progression.ts` and the UI API. */
export interface FighterUnlockCheck {
  readonly ok: boolean;
  readonly reason: FighterUnlockReason | null;
  readonly cost: number;
}

export interface ChallengeProgress {
  progress: number;
  completed: boolean;
  completedAt: number | null;
}

export interface AchievementProgress {
  progress: number;
  unlocked: boolean;
  unlockedAt: number | null;
}

/**
 * Static achievement definition. Instances live in `Progression.ts`; the
 * profile stores only `AchievementProgress` keyed by id.
 */
export type AchievementMetric =
  | 'matches'
  | 'wins'
  | 'bestCombo'
  | 'ultimates'
  | 'parries'
  | 'damage'
  | 'mastery'
  | 'fighters'
  | 'forms'
  | 'upgrades';

export interface Achievement {
  readonly id: string;
  readonly name: string;
  readonly description: string;
  readonly metric: AchievementMetric;
  readonly target: number;
  readonly rewardCurrency: number;
  readonly rewardXp: number;
}

/** Per-fighter record. `xp` is lifetime XP; `mastery` is derived and cached. */
export interface FighterProgress {
  fighterId: FighterId;
  xp: number;
  mastery: number;
  matches: number;
  wins: number;
  losses: number;
  draws: number;
  totalDamage: number;
  ultimatesLanded: number;
  parries: number;
  bestCombo: number;
  formsUsed: string[];
  upgradeRanks: Record<string, number>;
  challenge: ChallengeProgress;
  lastPlayedAt: number | null;
}

export interface ProfileTotals {
  matches: number;
  wins: number;
  losses: number;
  draws: number;
  damageDealt: number;
  ultimatesLanded: number;
  parries: number;
  bestCombo: number;
  formsUsed: number;
  playtimeTicks: number;
  xpEarned: number;
  currencyEarned: number;
  currencySpent: number;
}

export interface ProfileFlags {
  /** Debug-only: treats every fighter/form as unlocked and maxes upgrades. */
  debugUnlockAll: boolean;
}

/**
 * Persisted player progression. Deliberately contains no settings, input
 * bindings or presentation preferences so it can be shared across devices.
 */
export interface PlayerProfile {
  schemaVersion: number;
  playerId: string;
  createdAt: number;
  updatedAt: number;
  currency: number;
  totalXp: number;
  unlockedFighters: FighterId[];
  /** Fighter id -> stable form keys (see `formKey` in Progression). */
  unlockedForms: Record<string, string[]>;
  fighters: Record<string, FighterProgress>;
  achievements: Record<string, AchievementProgress>;
  totals: ProfileTotals;
  flags: ProfileFlags;
}

export type MatchOutcome = 'win' | 'loss' | 'draw';

/**
 * Result of one match for the local player. `winner` follows `Battle`:
 * 0 = player/left side, 1 = opponent/right side, null = draw.
 */
export interface MatchSummary {
  winner: 0 | 1 | null;
  fighterId: FighterId;
  opponentId?: FighterId;
  ultimateLanded?: boolean;
  maxCombo?: number;
  parries?: number;
  formsUsed?: readonly string[];
  damageDealt?: number;
  durationTicks?: number;
}

export interface MatchRewardXp {
  outcome: number;
  performance: number;
  combo: number;
  firstWin: number;
  challenge: number;
  achievement: number;
  total: number;
}

export interface MatchRewardCurrency {
  outcome: number;
  performance: number;
  firstWin: number;
  challenge: number;
  achievement: number;
  total: number;
}

export interface MatchReward {
  fighterId: FighterId;
  outcome: MatchOutcome;
  xp: MatchRewardXp;
  currency: MatchRewardCurrency;
  xpTotal: number;
  currencyTotal: number;
  masteryBefore: number;
  masteryAfter: number;
  levelsGained: number;
  firstWinWithFighter: boolean;
  challengeCompleted: boolean;
  /** Form keys whose mastery gate is now met but which are not yet purchased. */
  formsReady: string[];
  achievementsUnlocked: string[];
  timestamp: number;
}

export function createChallengeProgress(): ChallengeProgress {
  return { progress: 0, completed: false, completedAt: null };
}

export function createAchievementProgress(): AchievementProgress {
  return { progress: 0, unlocked: false, unlockedAt: null };
}

export function createProfileTotals(): ProfileTotals {
  return {
    matches: 0,
    wins: 0,
    losses: 0,
    draws: 0,
    damageDealt: 0,
    ultimatesLanded: 0,
    parries: 0,
    bestCombo: 0,
    formsUsed: 0,
    playtimeTicks: 0,
    xpEarned: 0,
    currencyEarned: 0,
    currencySpent: 0,
  };
}

export function createFighterProgress(fighterId: FighterId): FighterProgress {
  return {
    fighterId,
    xp: 0,
    mastery: MASTERY_MIN,
    matches: 0,
    wins: 0,
    losses: 0,
    draws: 0,
    totalDamage: 0,
    ultimatesLanded: 0,
    parries: 0,
    bestCombo: 0,
    formsUsed: [],
    upgradeRanks: {},
    challenge: createChallengeProgress(),
    lastPlayedAt: null,
  };
}

export function createDefaultProfile(now = Date.now()): PlayerProfile {
  const fighters: Record<string, FighterProgress> = {};
  for (const id of ALL_FIGHTER_IDS) fighters[id] = createFighterProgress(id);

  return {
    schemaVersion: PROFILE_SCHEMA_VERSION,
    playerId: 'local-player',
    createdAt: now,
    updatedAt: now,
    currency: STARTING_CURRENCY,
    totalXp: 0,
    unlockedFighters: [...STARTING_FIGHTERS],
    unlockedForms: {},
    fighters,
    achievements: {},
    totals: createProfileTotals(),
    flags: { debugUnlockAll: false },
  };
}
