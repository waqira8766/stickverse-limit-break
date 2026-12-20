import type { FighterStats } from '../fighters/types';
import type { FighterSpec, FormBlueprint } from '../fighters/roster/Shared';
import { MASTERY_MAX, MASTERY_MIN, type FighterProgress } from './ProfileTypes';

/**
 * Prototype pacing: level 2 arrives after 50 XP and the full 1 -> 100 climb
 * costs 29,205 XP. A typical winning match grants 250-450 XP, so mastery is
 * reachable in roughly 80-100 matches without grinding.
 */
export const XP_BASE = 50;
export const XP_STEP = 5;

export interface XpApplication {
  xpRequested: number;
  xpApplied: number;
  masteryBefore: number;
  masteryAfter: number;
  levelsGained: number;
  leveledUp: boolean;
  xpIntoMastery: number;
  xpToNext: number;
  mastered: boolean;
}

export interface MasteryProgress {
  mastery: number;
  xp: number;
  xpIntoMastery: number;
  xpToNext: number;
  ratio: number;
  mastered: boolean;
}

export interface MasteryRank {
  readonly id: 'initiate' | 'adept' | 'elite' | 'master' | 'limit' | 'limit-break';
  readonly label: string;
  readonly min: number;
  readonly color: string;
}

export const MASTERY_RANKS: readonly MasteryRank[] = [
  { id: 'initiate', label: 'Initiate', min: 1, color: '#9ca3af' },
  { id: 'adept', label: 'Adept', min: 10, color: '#60a5fa' },
  { id: 'elite', label: 'Elite', min: 25, color: '#a78bfa' },
  { id: 'master', label: 'Master', min: 50, color: '#f59e0b' },
  { id: 'limit', label: 'Limit', min: 75, color: '#fb7185' },
  { id: 'limit-break', label: 'Limit Break', min: 100, color: '#facc15' },
];

export interface FormMasteryCheck {
  form: FormBlueprint;
  index: number;
  key: string;
  requiredMastery: number;
  mastery: number;
  mastered: boolean;
}

export interface StatMultipliers {
  maxHealthMultiplier: number;
  damageMultiplier: number;
  meterGainMultiplier: number;
}

export function clampMastery(value: number): number {
  if (!Number.isFinite(value)) return MASTERY_MIN;
  return Math.min(MASTERY_MAX, Math.max(MASTERY_MIN, Math.floor(value)));
}

/** XP required to advance from `mastery` to `mastery + 1`. 0 at the cap. */
export function xpToNext(mastery: number): number {
  const level = clampMastery(mastery);
  if (level >= MASTERY_MAX) return 0;
  return XP_BASE + XP_STEP * (level - 1);
}

/** Total lifetime XP required to be exactly at `mastery` (level 1 = 0). */
export function totalXpForMastery(mastery: number): number {
  const level = clampMastery(mastery);
  const completed = level - 1;
  return XP_BASE * completed + (XP_STEP * completed * (completed - 1)) / 2;
}

export const TOTAL_XP_TO_MASTERY_MAX = totalXpForMastery(MASTERY_MAX);

/** Highest reachable mastery for a lifetime XP amount. Capped at 100. */
export function masteryFromTotalXp(totalXp: number): number {
  if (!Number.isFinite(totalXp) || totalXp <= 0) return MASTERY_MIN;
  let level = MASTERY_MIN;
  let remaining = Math.floor(totalXp);
  while (level < MASTERY_MAX) {
    const needed = xpToNext(level);
    if (needed <= 0 || remaining < needed) break;
    remaining -= needed;
    level++;
  }
  return level;
}

export function xpIntoMastery(totalXp: number): number {
  const safe = Math.max(0, Math.floor(Number.isFinite(totalXp) ? totalXp : 0));
  const level = masteryFromTotalXp(safe);
  return Math.min(safe, TOTAL_XP_TO_MASTERY_MAX) - totalXpForMastery(level);
}

export function getMasteryProgress(fighter: FighterProgress): MasteryProgress {
  const mastery = clampMastery(fighter.mastery);
  const xp = Math.max(0, Math.min(TOTAL_XP_TO_MASTERY_MAX, fighter.xp));
  const into = xpIntoMastery(xp);
  const next = xpToNext(mastery);
  return {
    mastery,
    xp,
    xpIntoMastery: into,
    xpToNext: next,
    ratio: next === 0 ? 1 : Math.min(1, Math.max(0, into / next)),
    mastered: mastery >= MASTERY_MAX,
  };
}

export function xpToNextFor(fighter: FighterProgress): number {
  return xpToNext(fighter.mastery);
}

/**
 * Mutates `fighter` with earned XP and returns the exact gain. XP is stored as
 * lifetime progress, so a profile whose cached `mastery` drifted is repaired
 * deterministically from `xp` here.
 */
export function applyXp(fighter: FighterProgress, amount: number): XpApplication {
  const requested = Math.max(0, Math.floor(Number.isFinite(amount) ? amount : 0));
  const xpBefore = Math.min(
    TOTAL_XP_TO_MASTERY_MAX,
    Math.max(0, Math.floor(Number.isFinite(fighter.xp) ? fighter.xp : 0)),
  );
  const masteryBefore = Math.max(clampMastery(fighter.mastery), masteryFromTotalXp(xpBefore));
  const syncedXp = Math.max(xpBefore, totalXpForMastery(masteryBefore));
  const cappedXp = Math.min(TOTAL_XP_TO_MASTERY_MAX, syncedXp + requested);
  const masteryAfter = masteryFromTotalXp(cappedXp);

  fighter.xp = cappedXp;
  fighter.mastery = masteryAfter;

  return {
    xpRequested: requested,
    xpApplied: cappedXp - syncedXp,
    masteryBefore,
    masteryAfter,
    levelsGained: Math.max(0, masteryAfter - masteryBefore),
    leveledUp: masteryAfter > masteryBefore,
    xpIntoMastery: xpIntoMastery(cappedXp),
    xpToNext: xpToNext(masteryAfter),
    mastered: masteryAfter >= MASTERY_MAX,
  };
}

/** Sets mastery directly for debug/tests and keeps lifetime XP consistent. */
export function setMastery(fighter: FighterProgress, mastery: number): void {
  const level = clampMastery(mastery);
  fighter.xp = totalXpForMastery(level);
  fighter.mastery = level;
}

export function getMasteryRank(mastery: number): MasteryRank {
  const level = clampMastery(mastery);
  let rank = MASTERY_RANKS[0];
  for (const candidate of MASTERY_RANKS) {
    if (level >= candidate.min) rank = candidate;
  }
  return rank;
}

/**
 * Stable per-fighter form key. Prefer the short display name, fall back to the
 * slot index for unnamed forms. Renaming a form requires a profile migration.
 */
export function formKey(form: FormBlueprint, index: number): string {
  const short = typeof form.shortName === 'string' ? form.shortName.trim() : '';
  if (short.length > 0) return short;
  const name = typeof form.name === 'string' ? form.name.trim() : '';
  return name.length > 0 ? name : `form-${index}`;
}

export function formMasteryChecks(fighter: FighterProgress, spec: FighterSpec): FormMasteryCheck[] {
  const mastery = clampMastery(fighter.mastery);
  return spec.forms.map((form, index) => {
    const requiredMastery = clampMastery(form.unlockMastery);
    return {
      form,
      index,
      key: formKey(form, index),
      requiredMastery,
      mastery,
      mastered: mastery >= requiredMastery,
    };
  });
}

export function isFormMasteryReady(fighter: FighterProgress, form: FormBlueprint): boolean {
  return clampMastery(fighter.mastery) >= clampMastery(form.unlockMastery);
}

export function readyFormIndices(fighter: FighterProgress, spec: FighterSpec): number[] {
  return formMasteryChecks(fighter, spec)
    .filter((check) => check.mastered)
    .map((check) => check.index);
}

/**
 * Mastery itself grants a small, capped baseline so long-term play feels
 * rewarding without overshadowing upgrades. No real-money currency exists.
 */
export function masteryStatBonuses(mastery: number): StatMultipliers {
  const level = clampMastery(mastery);
  const t = (level - MASTERY_MIN) / (MASTERY_MAX - MASTERY_MIN);
  return {
    maxHealthMultiplier: 1 + 0.04 * t,
    damageMultiplier: 1 + 0.02 * t,
    meterGainMultiplier: 1 + 0.02 * t,
  };
}

export function normalizeStat(value: number, fallback: number, min: number, max: number): number {
  if (!Number.isFinite(value)) value = fallback;
  return Math.min(max, Math.max(min, value));
}

export function normalizeFighterStats(stats: FighterStats): FighterStats {
  return {
    maxHealth: Math.round(normalizeStat(stats.maxHealth, 1000, 1, 1_000_000)),
    walkSpeed: normalizeStat(stats.walkSpeed, 6, 0, 100),
    runSpeed: normalizeStat(stats.runSpeed, 7, 0, 100),
    airSpeed: normalizeStat(stats.airSpeed, 6, 0, 100),
    jumpVelocity: normalizeStat(stats.jumpVelocity, 11, 0, 100),
    weight: normalizeStat(stats.weight, 1, 0.1, 10),
    damageMultiplier: normalizeStat(stats.damageMultiplier, 1, 0.1, 5),
    meterGainMultiplier: normalizeStat(stats.meterGainMultiplier, 1, 0, 5),
  };
}

/** Alias used by UI code that normalizes progression-modified stats. */
export function normalizeStats(stats: FighterStats): FighterStats {
  return normalizeFighterStats(stats);
}

export function applyMasteryStats(base: FighterStats, mastery: number): FighterStats {
  const bonuses = masteryStatBonuses(mastery);
  const normalized = normalizeFighterStats(base);
  return normalizeFighterStats({
    ...normalized,
    maxHealth: normalized.maxHealth * bonuses.maxHealthMultiplier,
    damageMultiplier: normalized.damageMultiplier * bonuses.damageMultiplier,
    meterGainMultiplier: normalized.meterGainMultiplier * bonuses.meterGainMultiplier,
  });
}
