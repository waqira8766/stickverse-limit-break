import type { FighterId, RosterArchetype, UniverseId } from '../fighters/roster/Shared';
import type { ChallengeTarget, FighterProgress } from './ProfileTypes';

/**
 * Types for the UI-facing progression API (`ProgressionApi.ts`).
 *
 * These live in their own module so `ProfileTypes.ts` can import the shared
 * reason unions without a runtime cycle with `Progression.ts` / `Upgrades.ts`.
 * `Progression.ts` re-exports everything here for backwards compatibility.
 */

/** Why a fighter cannot be unlocked. `null` means the purchase is allowed. */
export type FighterUnlockReason = 'already-unlocked' | 'unknown-fighter' | 'currency';

/**
 * The legacy form reasons plus `fighter-locked`: a form cannot be bought before
 * its fighter is owned, and the UI should be able to say so explicitly.
 */
export type FormUnlockReason = 'already-unlocked' | 'invalid-form' | 'fighter-locked' | 'mastery' | 'currency';

/** Why an upgrade rank cannot be bought. `null` means the purchase is allowed. */
export type UpgradeBlockReason =
  | 'unknown-fighter'
  | 'fighter-locked'
  | 'unknown-node'
  | 'max-rank'
  | 'mastery'
  | 'prerequisite'
  | 'currency';

/** Why a match cannot start. `null` means every gate passed. */
export type MatchBlockReason = 'unknown-fighter' | 'fighter-locked';

/** Non-economic failures shared by the persist wrappers. */
export type ProgressionFailureReason =
  | FighterUnlockReason
  | FormUnlockReason
  | UpgradeBlockReason
  | 'invalid-profile'
  | 'invalid-target'
  | 'invalid-form'
  | 'unknown-node'
  | 'store-closed'
  | 'store-error';

export interface ProfileSummary {
  currency: number;
  totalXp: number;
  matches: number;
  fightersUnlocked: number;
  fightersTotal: number;
  formsUnlocked: number;
  formsTotal: number;
  upgradesPurchased: number;
  hasUnlockableFighter: boolean;
  hasUnlockableForm: boolean;
  hasPurchasableUpgrade: boolean;
}

export interface FighterCard {
  id: FighterId;
  name: string;
  shortName: string;
  epithet: string;
  universe: UniverseId;
  mastery: number;
  /** Same value as `mastery`; exposed under both names for HUD copy. */
  level: number;
  xpIntoLevel: number;
  xpForNext: number;
  unlocked: boolean;
  /** 0 when already unlocked. */
  unlockCost: number;
  canUnlock: boolean;
  unlockReason: FighterUnlockReason | null;
  challengeState: ChallengeCard | null;
  /** Player-facing gate text, e.g. `"Locked — 900 credits"`. */
  statusLabel: string;
}

export interface FormCard {
  index: number;
  key: string;
  name: string;
  shortName: string;
  unlocked: boolean;
  masteryRequired: number;
  mastery: number;
  masteryMet: boolean;
  cost: number;
  affordable: boolean;
  canUnlock: boolean;
  reason: FormUnlockReason | null;
  /** Multiplier line plus the upgraded special, e.g. `"DMG x1.35 · SPD x1.10"`. */
  effectSummary: string;
}

export interface UpgradeCard {
  track: string;
  name: string;
  stat: string;
  /** Echo of the caller-supplied archetype (roster tuning stays canonical). */
  archetype: RosterArchetype | null;
  rank: number;
  maxRank: number;
  maxed: boolean;
  /** 0 once maxed. */
  cost: number;
  canPurchase: boolean;
  reason: UpgradeBlockReason | null;
  requiredMastery: number;
  mastery: number;
  prerequisites: readonly { readonly nodeId: string; readonly rank: number }[];
  /** Current bonus from owned ranks, e.g. `"-9% energy cost"`. */
  effectSummary: string;
  /** Bonus at the next rank, `null` once maxed. */
  nextEffectSummary: string | null;
}

export interface ChallengeRewards {
  currency: number;
  xp: number;
}

export interface ChallengeCard {
  name: string;
  description: string;
  target: ChallengeTarget;
  progress: number;
  threshold: number;
  completed: boolean;
  completedAt: number | null;
  rewards: ChallengeRewards;
}

/**
 * Envelope returned by every mutating API call. `cost` is the currency actually
 * deducted (0 on failure); on failure the reason comes from the same check the
 * economics used, so the UI never re-derives purchase rules.
 */
export interface ProgressionMutationResult<T = unknown> {
  ok: boolean;
  reason: ProgressionFailureReason | null;
  cost: number;
  /**
   * The store's live profile after a successful commit, or the profile passed
   * in on failure. Typed as `unknown` here to keep this module free of a
   * circular import; callers can treat it as `PlayerProfile`.
   */
  profile: T;
}

export interface MatchFighterCheck {
  side: 0 | 1;
  fighterId: string;
  controllable: boolean;
  unlocked: boolean;
  reason: MatchBlockReason | null;
  fighter: FighterProgress | null;
}

export interface MatchStartCheck {
  ok: boolean;
  reasons: readonly string[];
  fighters: readonly [MatchFighterCheck, MatchFighterCheck];
}
