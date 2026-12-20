import { QUALITY_PRESETS, type GameSettings, type QualitySetting } from '../core/Settings';
import { BUTTON_LABELS, type FighterDefinition } from '../fighters/types';
import { RYUJIN } from '../fighters/Ryujin';
import { SHIRO } from '../fighters/Shiro';
import { moveActive, moveRecovery, moveStartup, type MoveDef } from '../combat/MoveTypes';
import { fighterSigil, specialIcon, type IconName } from './Icons';
import type { AIDifficulty, FighterId, MatchMode } from './types';
import {
  STARTING_FIGHTERS,
  UNIVERSE_META,
  UNIVERSE_ROSTERS,
  type UniverseId,
  type UniverseMeta,
} from '../fighters/roster/Shared';

/* -------------------------------------------------------------------------- */
/* Runtime fighter registry                                                    */
/* -------------------------------------------------------------------------- */

/**
 * The UI never throws on an unknown fighter. Before the Game registers the
 * roster (or when a save references an id that no longer exists) every lookup
 * resolves to this stub so screens still render and the failure is visible
 * instead of blank.
 */
const PLACEHOLDER_ID = 'unknown';
const PLACEHOLDER_STYLE: FighterDefinition['style'] = {
  id: 'placeholder',
  skin: '#cbb391',
  skinShadow: '#9a8465',
  hair: '#39333a',
  hairShadow: '#232028',
  primary: '#5c5866',
  secondary: '#33303a',
  accent: '#8d8a99',
  trim: '#b9b6c2',
  boots: '#26232b',
  eye: '#1a1a1e',
  aura: '#8d8a99',
  energy: '#c9c6d2',
  hairType: 'short',
  outfit: 'gi',
  scale: 1,
};

const PLACEHOLDER: FighterDefinition = {
  id: PLACEHOLDER_ID,
  name: 'UNKNOWN',
  epithet: 'Unsummoned',
  title: 'ROSTER NOT LOADED',
  archetype: 'placeholder',
  bio: 'This fighter has not been registered with the interface yet. The gate is still closed.',
  quote: '“Wait for the gate to open.”',
  style: PLACEHOLDER_STYLE,
  stats: {
    maxHealth: 1000,
    walkSpeed: 6,
    runSpeed: 7,
    airSpeed: 6,
    jumpVelocity: 11,
    weight: 1,
    damageMultiplier: 1,
    meterGainMultiplier: 1,
  },
  normalSet: {
    lightChain: ['placeholder_light1', 'placeholder_light2', 'placeholder_light3'],
    heavy: 'placeholder_heavy',
    forwardHeavy: 'placeholder_forwardHeavy',
    downHeavy: 'placeholder_downHeavy',
    airLight: 'placeholder_airLight',
    airHeavy: 'placeholder_airHeavy',
  },
  moves: new Map<string, MoveDef>(),
  specials: ['placeholder_special1', 'placeholder_special2', 'placeholder_special3', 'placeholder_special4'],
  ultimate: 'placeholder_ultimate',
  transformName: 'LIMIT BREAK',
  transformTag: 'Limit Break',
  ultimateName: 'UNWRITTEN FINISH',
  theme: { primary: '#5c5866', secondary: '#33303a', glow: '#c9c6d2', css: PLACEHOLDER_ID },
  clips: new Map(),
  buildRig: () => {
    throw new Error('[ui/data] placeholder fighter has no rig');
  },
};

/** Unregister everything; lookups then resolve to the placeholder stub. */
export function clearUiFighters(): void {
  registry.clear();
  syncPublishedIds();
}

/**
 * Register the roster subset the UI should show (typically everything the
 * profile has unlocked). Replaces any previous registration, so call
 * clear-then-register without stale ids. Returns the ids now available in
 * registration order.
 */
export function registerUiFighters(defs: readonly FighterDefinition[]): readonly FighterId[] {
  registry.clear();
  for (const def of defs) {
    if (def && typeof def.id === 'string' && def.id.length > 0) registry.set(def.id, def);
  }
  syncPublishedIds();
  return FIGHTER_IDS;
}

const registry = new Map<FighterId, FighterDefinition>();

/**
 * Proxy target. It must stay *extensible* so the `ownKeys` trap may report the
 * live registry instead of the target's own keys; freezing the proxy itself
 * would freeze this target and make every key that is not literally present
 * here illegal.
 */
const FIGHTER_TARGET: Record<FighterId, FighterDefinition> = Object.create(null) as Record<
  FighterId,
  FighterDefinition
>;

const FIGHTER_PROXY = new Proxy(FIGHTER_TARGET, {
  get(target, key) {
    if (typeof key !== 'string') return Reflect.get(target, key);
    const def = registry.get(key);
    if (def) return def;
    // Fallback instead of `undefined`: callers such as `FIGHTERS[this.p1].name`
    // predate the roster and must not crash on an early or stale id.
    if (key === 'toJSON' || key === 'then') return undefined;
    return PLACEHOLDER;
  },
  has(target, key) {
    if (typeof key === 'string') return registry.has(key);
    return Reflect.has(target, key);
  },
  ownKeys(target) {
    return [...registry.keys(), ...Reflect.ownKeys(target)];
  },
  getOwnPropertyDescriptor(target, key) {
    if (typeof key === 'string') {
      const def = registry.get(key);
      if (def) return { configurable: true, enumerable: true, value: def };
    }
    return Reflect.getOwnPropertyDescriptor(target, key);
  },
});

/**
 * Live, read-only-by-convention view over the runtime registry. Typed as a
 * plain `Record` so `FIGHTERS[id]` keeps assigning straight to
 * `FighterDefinition` inside the existing UI.ts/Hud.ts call sites; a miss
 * resolves to the placeholder stub instead of `undefined`, so early or stale
 * ids render a fallback card rather than throwing. Registration goes through
 * `registerUiFighters`/`clearUiFighters`, never by writing here.
 *
 * The proxy is intentionally not frozen: `Object.freeze(proxy)` also freezes
 * the target, which makes the live `ownKeys` trap illegal.
 */
export const FIGHTERS: Record<FighterId, FighterDefinition> = FIGHTER_PROXY;

/**
 * Live id list. Mutated in place (never reassigned) so a module that imported
 * it before `registerUiFighters` still observes the registered roster.
 */
export const FIGHTER_IDS: readonly FighterId[] = [];

function syncPublishedIds(): void {
  (FIGHTER_IDS as FighterId[]).splice(0, FIGHTER_IDS.length, ...registry.keys());
}

export function getUiFighter(id: string | null | undefined): FighterDefinition {
  if (!id) return PLACEHOLDER;
  return registry.get(id) ?? PLACEHOLDER;
}

export function hasUiFighter(id: string): boolean {
  return registry.has(id);
}

/** True when the definition came from the registry rather than the fallback. */
export function isPlaceholderFighter(def: FighterDefinition): boolean {
  return def.id === PLACEHOLDER_ID;
}

export function uiFighterCount(): number {
  return registry.size;
}

/**
 * Second player's pick: the registered fighter after `id`, wrapping. This is
 * the deterministic "next" used by the UI defaults.
 */
export function otherFighter(id: FighterId): FighterId {
  const ids = FIGHTER_IDS;
  if (ids.length === 0) return id;
  const index = ids.indexOf(id);
  return ids[(index + 1) % ids.length] ?? ids[0];
}

/**
 * A different registered fighter chosen by the caller's deterministic RNG
 * (`Rng.next()` lives in core; the UI only consumes a `[0,1)` sample).
 * Falls back to `otherFighter` when there is nothing else registered.
 */
export function pickFreshOpponent(id: FighterId, sample: () => number): FighterId {
  const pool = FIGHTER_IDS.filter((candidate) => candidate !== id);
  if (pool.length === 0) return otherFighter(id);
  const index = Math.min(pool.length - 1, Math.floor(Math.max(0, sample()) * pool.length));
  return pool[Math.max(0, index)];
}

// ---------------------------------------------------------------------------
// Universes
// ---------------------------------------------------------------------------

/**
 * Ordered universes with their roster slice. Membership comes from
 * `UNIVERSE_ROSTERS`, so the 25-fighter grid and the universe groups cannot
 * disagree; labels/colors come from `UNIVERSE_META`.
 */
export const UNIVERSE_ORDER: readonly UniverseId[] = [
  'dragonball',
  'onepiece',
  'naruto',
  'jojo',
  'bleach',
] as const;

export interface UniverseEntry {
  id: UniverseId;
  label: string;
  short: string;
  color: string;
  accent: string;
  ink: string;
  arena: string;
  description: string;
  fighters: readonly FighterId[];
}

function universeEntry(meta: UniverseMeta): UniverseEntry {
  return {
    id: meta.id,
    label: meta.name,
    short: meta.short,
    color: meta.color,
    accent: meta.accent,
    ink: meta.ink,
    arena: meta.arena,
    description: meta.description,
    fighters: UNIVERSE_ROSTERS[meta.id],
  };
}

export const UNIVERSES: readonly UniverseEntry[] = UNIVERSE_ORDER.map((id) => universeEntry(UNIVERSE_META[id]));

const UNIVERSE_BY_ID: ReadonlyMap<string, UniverseEntry> = new Map(UNIVERSES.map((entry) => [entry.id, entry]));

const UNIVERSE_OF: ReadonlyMap<string, UniverseId> = new Map(
  UNIVERSES.flatMap((entry) => entry.fighters.map((id) => [id, entry.id] as const)),
);

export function getUniverse(universe: UniverseId): UniverseEntry {
  return UNIVERSE_BY_ID.get(universe) ?? UNIVERSES[0];
}

/** Universe a fighter belongs to, or `null` for legacy/unknown ids. */
export function universeOf(id: string): UniverseId | null {
  return UNIVERSE_OF.get(id) ?? null;
}

/** A fighter's universe, or the first universe when unknown (never undefined). */
export function universeFor(id: string): UniverseId {
  return UNIVERSE_OF.get(id) ?? UNIVERSES[0].id;
}

/**
 * Roster order for a universe, then filtered down to whatever is actually
 * registered. Without a filter (tests, pre-boot) the full roster slice is
 * returned — ids remain resolvable to the placeholder stub.
 */
export function fightersForUniverse(universe: UniverseId): readonly FighterId[] {
  const entry = UNIVERSE_BY_ID.get(universe);
  if (!entry) return [];
  if (registry.size === 0) return entry.fighters;
  return entry.fighters.filter((id) => registry.has(id));
}

/** Starting roster (one per universe by design). */
const STARTING_SET: ReadonlySet<string> = new Set(STARTING_FIGHTERS);

export function isStartingFighter(id: string): boolean {
  return STARTING_SET.has(id);
}

/** Fighter ids in roster/spec order, restricted to registered ones. */
export function rosterOrder(ids: readonly string[]): readonly FighterId[] {
  return ids.filter((id) => registry.size === 0 || registry.has(id));
}

export interface RosterUiGroup {
  /** `null` only for the trailing "legacy" group holding non-roster ids. */
  universe: UniverseEntry | null;
  fighters: readonly FighterId[];
}

/**
 * Select-screen groups: the five universes with their fighters in roster
 * order, filtered to registered fighters. A trailing group with
 * `universe: null` appears only when non-roster ids (the legacy pair) are
 * registered, so nothing becomes unreachable.
 */
export function rosterUiGroups(): readonly RosterUiGroup[] {
  const groups: RosterUiGroup[] = UNIVERSES.map((universe) => ({
    universe,
    fighters: fightersForUniverse(universe.id),
  }));
  const stray = FIGHTER_IDS.filter((id) => !UNIVERSE_OF.has(id));
  if (stray.length > 0) groups.push({ universe: null, fighters: stray });
  return groups;
}

/** Total registered fighters (0 before boot — the roster is runtime data). */
export function fighterCount(): number {
  return registry.size;
}

/**
 * Register just the two handcrafted legacy fighters. Useful for tests and for
 * a pre-roster boot state; the Game normally calls `registerUiFighters` with
 * the full loaded roster instead.
 */
export function registerLegacyFighters(): readonly FighterId[] {
  return registerUiFighters([RYUJIN, SHIRO]);
}

export interface DifficultyMeta {
  id: AIDifficulty;
  label: string;
  short: string;
  description: string;
}

export const DIFFICULTIES: readonly DifficultyMeta[] = [
  { id: 'rookie', label: 'ROOKIE', short: 'ROOKIE', description: 'Reads slowly. Teaches the pace.' },
  { id: 'standard', label: 'STANDARD', short: 'STD', description: 'Adapts to habits. Punishes greed.' },
  { id: 'ace', label: 'ACE', short: 'ACE', description: 'Fast reads. Tight spacing.' },
  { id: 'limit', label: 'LIMIT BREAK', short: 'LIMIT', description: 'No mercy. Break the wall.' },
];

export function difficultyMeta(id: AIDifficulty): DifficultyMeta {
  return DIFFICULTIES.find((entry) => entry.id === id) ?? DIFFICULTIES[1];
}

export interface QualityMeta {
  id: QualitySetting;
  label: string;
  sub: string;
}

export const QUALITY_OPTIONS: readonly QualityMeta[] = [
  { id: 'auto', label: 'AUTO', sub: 'Adapt' },
  { id: 'low', label: QUALITY_PRESETS.low.label.toUpperCase(), sub: 'Speed' },
  { id: 'medium', label: QUALITY_PRESETS.medium.label.toUpperCase(), sub: 'Balance' },
  { id: 'high', label: QUALITY_PRESETS.high.label.toUpperCase(), sub: 'Cinema' },
  { id: 'ultra', label: QUALITY_PRESETS.ultra.label.toUpperCase(), sub: 'Max' },
];

export type DeviceKind = 'keyboard' | 'gamepad' | 'touch';

export const DEVICE_LABELS: Record<DeviceKind, string> = {
  keyboard: 'KEYBOARD',
  gamepad: 'GAMEPAD',
  touch: 'TOUCH',
};

const P2_LABELS: Record<string, string> = {
  light: '.',
  heavy: '/',
  special1: 'N4',
  special2: 'N5',
  special3: 'N7',
  special4: 'N8',
  ultimate: 'N6',
};

/** Key badge shown in move lists and command hints. */
export function keyForButton(button: string, player: 0 | 1): string {
  if (player === 1) return P2_LABELS[button] ?? '—';
  return BUTTON_LABELS[button as keyof typeof BUTTON_LABELS] ?? '—';
}

export interface SystemControl {
  icon: IconName;
  name: string;
  keyP1: string;
  keyP2: string;
  action: string;
  detail: string;
}

export const SYSTEM_CONTROLS: readonly SystemControl[] = [
  {
    icon: 'move',
    name: 'MOVE / CROUCH',
    keyP1: 'A / D · S',
    keyP2: '← / → · ↓',
    action: 'Footsies',
    detail: 'Walk, retreat and crouch. Crouch blocks lows.',
  },
  {
    icon: 'jump',
    name: 'JUMP / AIR JUMP',
    keyP1: 'W',
    keyP2: '↑',
    action: 'Aerial',
    detail: 'Press twice for a double jump. Air dashes are available once.',
  },
  {
    icon: 'dash',
    name: 'DASH',
    keyP1: 'SPACE',
    keyP2: 'PAD ↵',
    action: 'Mobility',
    detail: 'Ground and air dash. Cancels some recovery on hit.',
  },
  {
    icon: 'block',
    name: 'GUARD',
    keyP1: 'SHIFT',
    keyP2: 'R-SHIFT',
    action: 'Defence',
    detail: 'Hold to block. Guard meter breaks under sustained pressure.',
  },
  {
    icon: 'parry',
    name: 'PARRY',
    keyP1: 'TAP SHIFT',
    keyP2: 'TAP R-SHIFT',
    action: 'Turn steal',
    detail: 'Tap guard as a strike lands to steal the turn and gain 16 KI.',
  },
  {
    icon: 'charge',
    name: 'CHARGE',
    keyP1: 'C',
    keyP2: 'N3',
    action: 'Resource',
    detail: 'Hold to gather KI. You are vulnerable while charging.',
  },
  {
    icon: 'transform',
    name: 'LIMIT BREAK',
    keyP1: 'T',
    keyP2: 'N9',
    action: '50 KI',
    detail: 'Transform for 12 seconds of increased damage. Cannot be repeated.',
  },
  {
    icon: 'ultimate',
    name: 'ULTIMATE',
    keyP1: 'U',
    keyP2: 'N6',
    action: '100 KI',
    detail: 'Unleash the cinematic finish. Unblockable once it connects.',
  },
  {
    icon: 'pause',
    name: 'PAUSE',
    keyP1: 'ESC',
    keyP2: 'BACKSPACE',
    action: 'System',
    detail: 'Open the pause menu at any time during a match.',
  },
];

/** Ordered eight normals, independent of insertion order. */
export function normalMoves(def: FighterDefinition): MoveDef[] {
  const set = def.normalSet;
  const ids = [...set.lightChain, set.heavy, set.forwardHeavy, set.downHeavy, set.airLight, set.airHeavy];
  return ids.map((id) => def.moves.get(id)).filter((move): move is MoveDef => Boolean(move));
}

export function specialMoves(def: FighterDefinition): MoveDef[] {
  return def.specials.map((id) => def.moves.get(id)).filter((move): move is MoveDef => Boolean(move));
}

export function ultimateMove(def: FighterDefinition): MoveDef | null {
  return def.moves.get(def.ultimate) ?? null;
}

export function totalDamage(move: MoveDef): number {
  return move.hits.reduce((sum, hit) => sum + hit.damage, 0);
}

export interface MoveSummary {
  startup: number;
  active: number;
  recovery: number;
  damage: number;
  cost: number;
  cooldown: number;
}

export function moveSummary(move: MoveDef): MoveSummary {
  return {
    startup: moveStartup(move),
    active: moveActive(move),
    recovery: moveRecovery(move),
    damage: totalDamage(move),
    cost: move.cost,
    cooldown: move.cooldown,
  };
}

export function moveIcon(move: MoveDef): IconName {
  if (move.kind === 'special' || move.kind === 'ultimate') return specialIcon(move.id);
  return move.button === 'heavy' ? 'heavyStrike' : 'lightPunch';
}

export function cooldownSeconds(ticks: number): string {
  return `${(ticks / 60).toFixed(1)}s`;
}

export interface StatBar {
  label: string;
  value: number;
  display: string;
}

/**
 * Stat bars normalize against a fixed ceiling. Roster fighters have wider
 * health/damage ranges than the legacy pair (see `FighterStats` per universe),
 * so the ceilings come from the authored spec when present.
 */
function statCeiling(def: FighterDefinition): { health: number; damage: number; speed: number } {
  const spec = def.rosterSpec;
  if (!spec) return { health: 1030, damage: 1.03, speed: 7.4 };
  // Roster damage multipliers are ~0.9–1.25; keep Power readable near 100%.
  return { health: Math.max(1200, spec.stats.maxHealth), damage: 1.3, speed: 7.6 };
}

export function fighterStatBars(def: FighterDefinition): StatBar[] {
  const ceiling = statCeiling(def);
  return [
    {
      label: 'VITALITY',
      value: Math.min(1, def.stats.maxHealth / ceiling.health),
      display: `${def.stats.maxHealth}`,
    },
    {
      label: 'POWER',
      value: Math.min(1, def.stats.damageMultiplier / ceiling.damage),
      display: `${Math.round(def.stats.damageMultiplier * 100)}%`,
    },
    {
      label: 'VELOCITY',
      value: Math.min(1, def.stats.runSpeed / ceiling.speed),
      display: `${def.stats.runSpeed.toFixed(1)}`,
    },
  ];
}

// ---------------------------------------------------------------------------
// Select-screen summaries
// ---------------------------------------------------------------------------

export interface RosterCardSummary {
  id: FighterId;
  name: string;
  epithet: string;
  archetype: string;
  universe: UniverseId | null;
  sigil: IconName;
  stats: StatBar[];
  starting: boolean;
}

/** Everything one roster card needs, without touching moves or rigs. */
export function rosterCardSummary(def: FighterDefinition): RosterCardSummary {
  return {
    id: def.id,
    name: def.name,
    epithet: def.epithet,
    archetype: def.archetype,
    universe: universeOf(def.id),
    sigil: fighterSigil(def.id),
    stats: fighterStatBars(def),
    starting: isStartingFighter(def.id),
  };
}

export function rosterCardSummaries(ids: readonly FighterId[] = FIGHTER_IDS): RosterCardSummary[] {
  return ids.map((id) => rosterCardSummary(getUiFighter(id)));
}

export function modeLabel(mode: MatchMode): string {
  return mode === 'cpu' ? 'CPU CHALLENGE' : 'LOCAL VERSUS';
}

export function modeShort(mode: MatchMode): string {
  return mode === 'cpu' ? 'CPU' : 'LOCAL';
}

export function touchEnabled(settings: GameSettings): boolean {
  if (settings.touchControls === 'on') return true;
  if (settings.touchControls === 'off') return false;
  if (typeof window === 'undefined') return false;
  return window.matchMedia('(pointer: coarse)').matches || (navigator.maxTouchPoints ?? 0) > 1;
}
