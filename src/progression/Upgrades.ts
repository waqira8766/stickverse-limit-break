import type { FighterId, RosterArchetype } from '../fighters/roster/Shared';
import { STARTING_FIGHTERS } from '../fighters/roster/Shared';
import type { FighterStats } from '../fighters/types';
import type { UpgradeBlockReason } from './ApiTypes';
import { normalizeFighterStats } from './Mastery';
import {
  UPGRADE_NODE_IDS,
  type PlayerProfile,
  type UpgradeNode,
  type UpgradeNodeId,
  type UpgradePrerequisite,
  type UpgradeState,
} from './ProfileTypes';

export const UPGRADE_MAX_RANK = 5;
export const UPGRADE_COST_GROWTH = 1.4;

/**
 * All 25 roster ids mapped to their combat archetype. Kept here as lightweight
 * metadata so progression never imports the full roster spec graph.
 */
export const FIGHTER_ARCHETYPES: Record<FighterId, RosterArchetype> = {
  goku: 'balanced',
  vegeta: 'rushdown',
  broly: 'grappler',
  gohan: 'balanced',
  frieza: 'zoner',
  luffy: 'rushdown',
  zoro: 'weapon',
  sanji: 'speed',
  shanks: 'weapon',
  law: 'trickster',
  naruto: 'balanced',
  sasuke: 'speed',
  madara: 'zoner',
  kakashi: 'trickster',
  obito: 'trickster',
  jotaro: 'stand',
  dio: 'stand',
  giorno: 'stand',
  josuke: 'stand',
  diavolo: 'stand',
  ichigo: 'speed',
  aizen: 'zoner',
  kenpachi: 'tank',
  byakuya: 'weapon',
  yamamoto: 'tank',
};

/** Battle-facing multipliers. Apply these in combat/ability code. */
export interface UpgradeEffects {
  energyCostMultiplier: number;
  cooldownMultiplier: number;
  damageTakenMultiplier: number;
  /** Defense folded into effective health for `applyUpgradeEffects`. */
  maxHealthMultiplier: number;
  mobilityMultiplier: number;
  comboCapacityBonus: number;
  specialDamageMultiplier: number;
  ranks: Readonly<Record<UpgradeNodeId, number>>;
  totalRanks: number;
}

export type { UpgradeBlockReason };

export interface UpgradePurchaseCheck {
  ok: boolean;
  reason: UpgradeBlockReason | null;
  cost: number;
  rank: number;
  nextRank: number;
  maxRank: number;
  requiredMastery: number;
}

interface ArchetypeTuning {
  readonly cost: Partial<Record<UpgradeNodeId, number>>;
  readonly effect: Partial<Record<UpgradeNodeId, number>>;
  readonly masteryOffset: Partial<Record<UpgradeNodeId, number>>;
}

const NO_TUNING: ArchetypeTuning = { cost: {}, effect: {}, masteryOffset: {} };

const ARCHETYPE_TUNING: Record<RosterArchetype, ArchetypeTuning> = {
  balanced: NO_TUNING,
  rushdown: {
    cost: { mobility: 0.8, comboCapacity: 0.8, defense: 1.2 },
    effect: { mobility: 1.15, defense: 0.9 },
    masteryOffset: { mobility: -2, comboCapacity: -3 },
  },
  zoner: {
    cost: { energyEfficiency: 0.8, cooldown: 0.85 },
    effect: { energyEfficiency: 1.2, cooldown: 1.15 },
    masteryOffset: { energyEfficiency: -2, cooldown: -2 },
  },
  grappler: {
    cost: { defense: 0.8, mobility: 1.2 },
    effect: { defense: 1.2 },
    masteryOffset: { defense: -2 },
  },
  weapon: {
    cost: { specialPower: 0.8, cooldown: 0.95 },
    effect: { specialPower: 1.15 },
    masteryOffset: { specialPower: -3 },
  },
  stand: {
    cost: { specialPower: 0.8, energyEfficiency: 1.1 },
    effect: { specialPower: 1.2, energyEfficiency: 1.1 },
    masteryOffset: { specialPower: -3 },
  },
  tank: {
    cost: { defense: 0.75, mobility: 1.15 },
    effect: { defense: 1.3, mobility: 0.9 },
    masteryOffset: { defense: -4 },
  },
  speed: {
    cost: { mobility: 0.75, comboCapacity: 0.9 },
    effect: { mobility: 1.25 },
    masteryOffset: { mobility: -3 },
  },
  trickster: {
    cost: { cooldown: 0.8, mobility: 0.9 },
    effect: { cooldown: 1.2, mobility: 1.1 },
    masteryOffset: { cooldown: -3 },
  },
};

const NODE_TEMPLATES: readonly UpgradeNode[] = [
  {
    id: 'energyEfficiency',
    name: 'Ki Flow',
    description: 'Lower the energy cost of every special.',
    stat: 'energyCost',
    maxRank: UPGRADE_MAX_RANK,
    baseCost: 70,
    costGrowth: UPGRADE_COST_GROWTH,
    masteryRequired: 1,
    prerequisites: [],
    perRank: 0.03,
  },
  {
    id: 'mobility',
    name: 'Footwork',
    description: 'Increase walk, run and air speed.',
    stat: 'mobility',
    maxRank: UPGRADE_MAX_RANK,
    baseCost: 80,
    costGrowth: UPGRADE_COST_GROWTH,
    masteryRequired: 3,
    prerequisites: [],
    perRank: 0.02,
  },
  {
    id: 'defense',
    name: 'Iron Guard',
    description: 'Reduce incoming damage.',
    stat: 'damageTaken',
    maxRank: UPGRADE_MAX_RANK,
    baseCost: 100,
    costGrowth: UPGRADE_COST_GROWTH,
    masteryRequired: 5,
    prerequisites: [{ nodeId: 'energyEfficiency', rank: 1 }],
    perRank: 0.03,
  },
  {
    id: 'cooldown',
    name: 'Quick Recover',
    description: 'Shorten special cooldowns.',
    stat: 'cooldown',
    maxRank: UPGRADE_MAX_RANK,
    baseCost: 110,
    costGrowth: UPGRADE_COST_GROWTH,
    masteryRequired: 8,
    prerequisites: [{ nodeId: 'energyEfficiency', rank: 2 }],
    perRank: 0.04,
  },
  {
    id: 'comboCapacity',
    name: 'Chain Extension',
    description: 'Add one hit of combo capacity per rank.',
    stat: 'comboCapacity',
    maxRank: UPGRADE_MAX_RANK,
    baseCost: 130,
    costGrowth: UPGRADE_COST_GROWTH,
    masteryRequired: 12,
    prerequisites: [{ nodeId: 'mobility', rank: 2 }],
    perRank: 1,
  },
  {
    id: 'specialPower',
    name: 'Signature Force',
    description: 'Increase special move damage.',
    stat: 'specialDamage',
    maxRank: UPGRADE_MAX_RANK,
    baseCost: 150,
    costGrowth: UPGRADE_COST_GROWTH,
    masteryRequired: 18,
    prerequisites: [{ nodeId: 'cooldown', rank: 2 }],
    perRank: 0.04,
  },
];

const TREE_CACHE = new Map<RosterArchetype, readonly UpgradeNode[]>();

function round4(value: number): number {
  return Math.round(value * 10_000) / 10_000;
}

function frozenPrerequisites(prerequisites: readonly UpgradePrerequisite[]): readonly UpgradePrerequisite[] {
  return Object.freeze(prerequisites.map((entry) => Object.freeze({ ...entry })));
}

/** Builds a deterministic, archetype-tuned tree. Cached per archetype. */
export function buildUpgradeTree(archetype: RosterArchetype): readonly UpgradeNode[] {
  const tuning = ARCHETYPE_TUNING[archetype] ?? NO_TUNING;
  const nodes = NODE_TEMPLATES.map((template) =>
    Object.freeze<UpgradeNode>({
      ...template,
      baseCost: Math.max(1, Math.round(template.baseCost * (tuning.cost[template.id] ?? 1))),
      masteryRequired: Math.max(1, template.masteryRequired + (tuning.masteryOffset[template.id] ?? 0)),
      perRank: round4(template.perRank * (tuning.effect[template.id] ?? 1)),
      prerequisites: frozenPrerequisites(template.prerequisites),
    }),
  );
  return Object.freeze(nodes);
}

export function getUpgradeTree(archetype: RosterArchetype): readonly UpgradeNode[] {
  let tree = TREE_CACHE.get(archetype);
  if (!tree) {
    tree = buildUpgradeTree(archetype);
    TREE_CACHE.set(archetype, tree);
  }
  return tree;
}

export function getUpgradeTreeForFighter(fighterId: FighterId): readonly UpgradeNode[] {
  return getUpgradeTree(FIGHTER_ARCHETYPES[fighterId] ?? 'balanced');
}

export function getUpgradeNode(fighterId: FighterId, nodeId: UpgradeNodeId): UpgradeNode | undefined {
  return getUpgradeTreeForFighter(fighterId).find((node) => node.id === nodeId);
}

export function getUpgradeRank(profile: PlayerProfile, fighterId: FighterId, nodeId: UpgradeNodeId): number {
  const fighter = profile.fighters[fighterId];
  const rank = fighter?.upgradeRanks[nodeId] ?? 0;
  const node = getUpgradeNode(fighterId, nodeId);
  return Math.min(node?.maxRank ?? 0, Math.max(0, Math.floor(Number.isFinite(rank) ? rank : 0)));
}

export function requiredMasteryFor(node: UpgradeNode, nextRank: number): number {
  return Math.min(80, node.masteryRequired + Math.max(0, Math.floor(nextRank)) * 3);
}

export function upgradeCost(node: UpgradeNode, currentRank: number): number {
  const rank = Math.max(0, Math.min(node.maxRank, Math.floor(currentRank)));
  if (rank >= node.maxRank) return 0;
  const mastery = requiredMasteryFor(node, rank);
  return Math.max(1, Math.round(node.baseCost * Math.pow(node.costGrowth, rank) * (1 + mastery / 100)));
}

function emptyRankRecord(): Record<UpgradeNodeId, number> {
  const ranks = {} as Record<UpgradeNodeId, number>;
  for (const id of UPGRADE_NODE_IDS) ranks[id] = 0;
  return ranks;
}

export function createEmptyUpgradeEffects(): UpgradeEffects {
  return {
    energyCostMultiplier: 1,
    cooldownMultiplier: 1,
    damageTakenMultiplier: 1,
    maxHealthMultiplier: 1,
    mobilityMultiplier: 1,
    comboCapacityBonus: 0,
    specialDamageMultiplier: 1,
    ranks: emptyRankRecord(),
    totalRanks: 0,
  };
}

export function getUpgradeEffects(
  profile: PlayerProfile,
  fighterId: FighterId,
  archetype: RosterArchetype = FIGHTER_ARCHETYPES[fighterId] ?? 'balanced',
): UpgradeEffects {
  const tree = getUpgradeTree(archetype);
  const fighter = profile.fighters[fighterId];
  const ranks = emptyRankRecord();
  let energyReduction = 0;
  let cooldownReduction = 0;
  let defenseReduction = 0;
  let mobilityBonus = 0;
  let comboBonus = 0;
  let specialBonus = 0;
  let totalRanks = 0;

  for (const node of tree) {
    const raw = fighter?.upgradeRanks[node.id] ?? 0;
    const rank = Math.min(node.maxRank, Math.max(0, Math.floor(Number.isFinite(raw) ? raw : 0)));
    ranks[node.id] = rank;
    totalRanks += rank;
    const amount = node.perRank * rank;
    switch (node.stat) {
      case 'energyCost':
        energyReduction += amount;
        break;
      case 'cooldown':
        cooldownReduction += amount;
        break;
      case 'damageTaken':
        defenseReduction += amount;
        break;
      case 'mobility':
        mobilityBonus += amount;
        break;
      case 'comboCapacity':
        comboBonus += amount;
        break;
      case 'specialDamage':
        specialBonus += amount;
        break;
    }
  }

  const damageTakenMultiplier = clampMultiplier(1 - defenseReduction, 0.55, 1);
  return {
    energyCostMultiplier: clampMultiplier(1 - energyReduction, 0.55, 1),
    cooldownMultiplier: clampMultiplier(1 - cooldownReduction, 0.55, 1),
    damageTakenMultiplier,
    maxHealthMultiplier: 1 / damageTakenMultiplier,
    mobilityMultiplier: clampMultiplier(1 + mobilityBonus, 1, 1.35),
    comboCapacityBonus: Math.min(UPGRADE_MAX_RANK, Math.max(0, Math.round(comboBonus))),
    specialDamageMultiplier: clampMultiplier(1 + specialBonus, 1, 1.5),
    ranks,
    totalRanks,
  };
}

function clampMultiplier(value: number, min: number, max: number): number {
  if (!Number.isFinite(value)) return 1;
  return Math.min(max, Math.max(min, value));
}

export function canPurchase(
  profile: PlayerProfile,
  fighterId: FighterId,
  nodeId: UpgradeNodeId,
): UpgradePurchaseCheck {
  const fail = (reason: UpgradeBlockReason, extra: Partial<UpgradePurchaseCheck> = {}): UpgradePurchaseCheck => ({
    ok: false,
    reason,
    cost: 0,
    rank: 0,
    nextRank: 0,
    maxRank: UPGRADE_MAX_RANK,
    requiredMastery: 0,
    ...extra,
  });

  if (!Object.prototype.hasOwnProperty.call(FIGHTER_ARCHETYPES, fighterId)) {
    return fail('unknown-fighter');
  }
  const fighter = profile.fighters[fighterId];
  const unlocked = profile.flags.debugUnlockAll || profile.unlockedFighters.includes(fighterId);
  if (!unlocked) return fail('fighter-locked');

  const node = getUpgradeNode(fighterId, nodeId);
  if (!node) return fail('unknown-node');

  const rank = Math.min(node.maxRank, Math.max(0, Math.floor(fighter?.upgradeRanks[nodeId] ?? 0)));
  const nextRank = rank + 1;
  if (rank >= node.maxRank) {
    return fail('max-rank', { rank, nextRank: node.maxRank, maxRank: node.maxRank });
  }

  const cost = upgradeCost(node, rank);
  const requiredMastery = requiredMasteryFor(node, rank);
  const base = { rank, nextRank, maxRank: node.maxRank, cost, requiredMastery };

  if ((fighter?.mastery ?? 1) < requiredMastery) return fail('mastery', base);
  for (const prerequisite of node.prerequisites) {
    const owned = fighter?.upgradeRanks[prerequisite.nodeId] ?? 0;
    if (owned < prerequisite.rank) return fail('prerequisite', base);
  }
  if (profile.currency < cost) return fail('currency', base);

  return { ok: true, reason: null, ...base };
}

/** Pure-ish purchase: returns false and leaves the profile untouched on failure. */
export function purchaseUpgrade(profile: PlayerProfile, fighterId: FighterId, nodeId: UpgradeNodeId): boolean {
  const check = canPurchase(profile, fighterId, nodeId);
  if (!check.ok) return false;
  const fighter = profile.fighters[fighterId];
  if (!fighter) return false;
  fighter.upgradeRanks[nodeId] = check.nextRank;
  profile.currency = Math.max(0, profile.currency - check.cost);
  profile.totals.currencySpent += check.cost;
  return true;}

export function getUpgradeStates(profile: PlayerProfile, fighterId: FighterId): UpgradeState[] {
  const tree = getUpgradeTreeForFighter(fighterId);
  const fighter = profile.fighters[fighterId];
  return tree.map((node) => {
    const raw = fighter?.upgradeRanks[node.id] ?? 0;
    const rank = Math.min(node.maxRank, Math.max(0, Math.floor(Number.isFinite(raw) ? raw : 0)));
    const maxed = rank >= node.maxRank;
    const check = canPurchase(profile, fighterId, node.id);
    return {
      node,
      rank,
      nextCost: maxed ? null : upgradeCost(node, rank),
      requiredMastery: maxed ? null : requiredMasteryFor(node, rank),
      canPurchase: check.ok,
      maxed,
      reason: check.reason,
    };
  });
}

/**
 * Fighter ownership gate that also honours `STARTING_FIGHTERS`. `canPurchase`
 * compares against `unlockedFighters` directly, so a partial profile that does
 * not list a starter would block its upgrades; the UI API uses this instead.
 */
export function isFighterOwnedForUpgrades(profile: PlayerProfile, fighterId: FighterId): boolean {
  if (profile?.flags?.debugUnlockAll === true) return true;
  if (STARTING_FIGHTERS.includes(fighterId)) return true;
  return Array.isArray(profile?.unlockedFighters) && profile.unlockedFighters.includes(fighterId);
}

/**
 * Folds upgrade effects into base stats for callers that do not run the
 * per-hit ability pipeline. Defense becomes max health here; special power,
 * cooldowns, energy costs and combo capacity remain live multipliers in
 * `UpgradeEffects` because they are move-specific.
 */
export function applyUpgradeEffects(base: FighterStats, effects: UpgradeEffects): FighterStats {
  const stats = normalizeFighterStats(base);
  const maxHealthMultiplier = clampMultiplier(effects.maxHealthMultiplier, 1, 2);
  const mobilityMultiplier = clampMultiplier(effects.mobilityMultiplier, 1, 2);
  return normalizeFighterStats({
    ...stats,
    maxHealth: stats.maxHealth * maxHealthMultiplier,
    walkSpeed: stats.walkSpeed * mobilityMultiplier,
    runSpeed: stats.runSpeed * mobilityMultiplier,
    airSpeed: stats.airSpeed * mobilityMultiplier,
  });
}
