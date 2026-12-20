import type { RigStyle } from '../Rig';
import type { FighterStats } from '../types';

export type UniverseId = 'dragonball' | 'onepiece' | 'naruto' | 'jojo' | 'bleach';

export type RosterArchetype =
  | 'balanced'
  | 'rushdown'
  | 'zoner'
  | 'grappler'
  | 'weapon'
  | 'stand'
  | 'tank'
  | 'speed'
  | 'trickster';

export type MotionTag =
  | 'jab'
  | 'cross'
  | 'palm'
  | 'uppercut'
  | 'kick'
  | 'roundhouse'
  | 'sweep'
  | 'axeKick'
  | 'airKick'
  | 'airSlam'
  | 'weaponSlash'
  | 'weaponThrust'
  | 'greatSlash'
  | 'barrage'
  | 'grab'
  | 'whip'
  | 'cast'
  | 'stomp';

export type SpecialKind =
  | 'beam'
  | 'projectile'
  | 'bomb'
  | 'rush'
  | 'teleport'
  | 'slam'
  | 'zone'
  | 'counter'
  | 'barrage'
  | 'grab'
  | 'stand'
  | 'buff'
  | 'clone'
  | 'meteor';

export type ElementTag =
  | 'fire'
  | 'lightning'
  | 'energy'
  | 'void'
  | 'water'
  | 'wind'
  | 'ice'
  | 'haki'
  | 'stand'
  | 'spirit'
  | 'gravity'
  | 'blade'
  | 'clone'
  | 'ash'
  | 'sound';

export interface NormalBlueprint {
  name: string;
  motion: MotionTag;
  damage: number;
  reach: number;
  startup: number;
  hitLevel?: 'mid' | 'low' | 'overhead';
  hitstop?: number;
  hitstun?: number;
  launch?: boolean;
  knockdown?: boolean;
  impact?: 'fist' | 'kick' | 'heavy' | 'energy' | 'void' | 'slash' | 'slam';
  description: string;
}

export interface SpecialBlueprint {
  name: string;
  kind: SpecialKind;
  description: string;
  element: ElementTag;
  cost?: number;
  cooldown?: number;
  damage?: number;
  startup?: number;
  duration?: number;
  /** Optional behaviour tuning consumed by the generic ability layer. */
  params?: Record<string, number | boolean | string>;
}

export interface UltimateBlueprint {
  name: string;
  description: string;
  kind: 'rush' | 'beam' | 'domain' | 'meteor' | 'stand' | 'barrage';
  element: ElementTag;
  duration?: number;
  damageMultiplier?: number;
}

export interface FormBlueprint {
  name: string;
  shortName: string;
  aura: string;
  aura2?: string;
  hairColor?: string;
  eyeColor?: string;
  unlockMastery: number;
  cost: number;
  duration: number;
  damageMultiplier: number;
  speedMultiplier: number;
  defenseMultiplier: number;
  jumpMultiplier?: number;
  /** Move-list entry replaced while the form is active. */
  upgradeSpecialIndex?: 0 | 1 | 2 | 3;
  upgradedSpecialName?: string;
  upgradedSpecialDamageMultiplier?: number;
  /** Visual-only trait names consumed by VFX (wings, orbs, susanoo, etc.). */
  vfxTags?: string[];
}

export interface ChallengeSpec {
  name: string;
  description: string;
  target: 'win' | 'ultimate' | 'combo' | 'parry' | 'form' | 'damage';
  threshold: number;
  rewardCurrency: number;
  rewardXp: number;
}

export interface FighterSpec {
  id: FighterId;
  name: string;
  shortName: string;
  universe: UniverseId;
  epithet: string;
  title: string;
  archetype: RosterArchetype;
  bio: string;
  quote: string;
  style: RigStyle;
  stats: FighterStats;
  normals: [NormalBlueprint, NormalBlueprint, NormalBlueprint, NormalBlueprint, NormalBlueprint, NormalBlueprint, NormalBlueprint, NormalBlueprint];
  specials: [SpecialBlueprint, SpecialBlueprint, SpecialBlueprint, SpecialBlueprint];
  ultimate: UltimateBlueprint;
  forms: FormBlueprint[];
  unlock: {
    starting: boolean;
    cost: number;
    achievementName: string;
    achievementDescription: string;
  };
  challenge: ChallengeSpec;
  tags: string[];
}

export interface UniverseMeta {
  id: UniverseId;
  name: string;
  short: string;
  color: string;
  accent: string;
  ink: string;
  arena: string;
  sigil: string;
  description: string;
}

export const UNIVERSE_META: Record<UniverseId, UniverseMeta> = {
  dragonball: {
    id: 'dragonball',
    name: 'DRAGON BALL',
    short: 'DB',
    color: '#ff7a1a',
    accent: '#ffd23f',
    ink: '#1b1630',
    arena: 'Celestial Torii',
    sigil: 'four-star',
    description: 'Martial gods, broken limits, and skies split by raw will.',
  },
  onepiece: {
    id: 'onepiece',
    name: 'ONE PIECE',
    short: 'OP',
    color: '#e23b32',
    accent: '#f6d365',
    ink: '#101a2b',
    arena: 'Grand Line Shrine',
    sigil: 'straw-hat',
    description: 'Pirates with impossible dreams and even more impossible bodies.',
  },
  naruto: {
    id: 'naruto',
    name: 'NARUTO',
    short: 'NARUTO',
    color: '#f28a22',
    accent: '#6f8cff',
    ink: '#1a1624',
    arena: 'Valley of the End',
    sigil: 'leaf',
    description: 'Shinobi carrying whole wars in their hands and their histories.',
  },
  jojo: {
    id: 'jojo',
    name: "JOJO'S BIZARRE ADVENTURE",
    short: 'JOJO',
    color: '#a874e8',
    accent: '#f6d365',
    ink: '#130f22',
    arena: 'Morioh Night Parade',
    sigil: 'star',
    description: 'Stands, swagger, and a universe that refuses to pose normally.',
  },
  bleach: {
    id: 'bleach',
    name: 'BLEACH',
    short: 'BLEACH',
    color: '#8e8e9a',
    accent: '#f2ede2',
    ink: '#0c0c13',
    arena: 'Soul Society Rooftops',
    sigil: 'soul-reaper',
    description: 'Soul reapers and hollows trading names at the edge of death.',
  },
};

export const ALL_FIGHTER_IDS = [
  'goku',
  'vegeta',
  'broly',
  'gohan',
  'frieza',
  'luffy',
  'zoro',
  'sanji',
  'shanks',
  'law',
  'naruto',
  'sasuke',
  'madara',
  'kakashi',
  'obito',
  'jotaro',
  'dio',
  'giorno',
  'josuke',
  'diavolo',
  'ichigo',
  'aizen',
  'kenpachi',
  'byakuya',
  'yamamoto',
] as const;

export type FighterId = (typeof ALL_FIGHTER_IDS)[number];

export const STARTING_FIGHTERS: readonly FighterId[] = ['goku', 'luffy', 'naruto', 'jotaro', 'ichigo'];

export const UNIVERSE_ROSTERS: Record<UniverseId, readonly FighterId[]> = {
  dragonball: ['goku', 'vegeta', 'broly', 'gohan', 'frieza'],
  onepiece: ['luffy', 'zoro', 'sanji', 'shanks', 'law'],
  naruto: ['naruto', 'sasuke', 'madara', 'kakashi', 'obito'],
  jojo: ['jotaro', 'dio', 'giorno', 'josuke', 'diavolo'],
  bleach: ['ichigo', 'aizen', 'kenpachi', 'byakuya', 'yamamoto'],
};

export function defineSpec(spec: FighterSpec): FighterSpec {
  return spec;
}

export const NORMAL_SLOT_LABELS = [
  'LIGHT 1',
  'LIGHT 2',
  'LIGHT 3',
  'HEAVY',
  'FORWARD + HEAVY',
  'DOWN + HEAVY',
  'AIR + LIGHT',
  'AIR + HEAVY',
] as const;

export const SPECIAL_SLOT_KEYS = ['special1', 'special2', 'special3', 'special4'] as const;
