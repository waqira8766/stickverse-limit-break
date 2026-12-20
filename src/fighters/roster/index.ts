import {
  ALL_FIGHTER_IDS,
  STARTING_FIGHTERS,
  UNIVERSE_META,
  UNIVERSE_ROSTERS,
  type FighterId,
  type FighterSpec,
  type UniverseId,
} from './Shared';
import { DRAGONBALL_ROSTER } from './universes/dragonball';
import { ONEPIECE_ROSTER } from './universes/onepiece';
import { NARUTO_ROSTER } from './universes/naruto';
import { JOJO_ROSTER } from './universes/jojo';
import { BLEACH_ROSTER } from './universes/bleach';
import type { FighterDefinition } from '../types';

export const ALL_FIGHTER_SPECS: readonly FighterSpec[] = [
  ...DRAGONBALL_ROSTER,
  ...ONEPIECE_ROSTER,
  ...NARUTO_ROSTER,
  ...JOJO_ROSTER,
  ...BLEACH_ROSTER,
];

const specById = new Map<string, FighterSpec>(ALL_FIGHTER_SPECS.map((spec) => [spec.id, spec]));
const definitionCache = new Map<string, FighterDefinition>();
const definitionPromises = new Map<string, Promise<FighterDefinition>>();

export function getFighterSpec(id: FighterId | string): FighterSpec | undefined {
  return specById.get(id);
}

export function requireFighterSpec(id: FighterId | string): FighterSpec {
  const spec = specById.get(id);
  if (!spec) throw new Error(`Unknown fighter spec: ${id}`);
  return spec;
}

export function specsForUniverse(universe: UniverseId): readonly FighterSpec[] {
  return UNIVERSE_ROSTERS[universe]
    .map((id) => specById.get(id))
    .filter((spec): spec is FighterSpec => Boolean(spec));
}

export async function loadFighterDefinition(id: FighterId | string): Promise<FighterDefinition> {
  const cached = definitionCache.get(id);
  if (cached) return cached;
  const existing = definitionPromises.get(id);
  if (existing) return existing;
  const promise = import('./Factory')
    .then(({ buildRosterFighter }) => {
      const spec = requireFighterSpec(id);
      const definition = buildRosterFighter(spec);
      definitionCache.set(id, definition);
      return definition;
    })
    .finally(() => {
      definitionPromises.delete(id);
    });
  definitionPromises.set(id, promise);
  return promise;
}

/** Preload the two definitions needed by a match; resolves in parallel. */
export async function loadMatchFighters(
  p1: FighterId | string,
  p2: FighterId | string,
): Promise<[FighterDefinition, FighterDefinition]> {
  return Promise.all([loadFighterDefinition(p1), loadFighterDefinition(p2)]);
}

export function clearDefinitionCache(): void {
  definitionCache.clear();
  definitionPromises.clear();
}

export function isStartingFighter(id: string): boolean {
  return (STARTING_FIGHTERS as readonly string[]).includes(id);
}

export const ROSTER_IDS = ALL_FIGHTER_IDS;
export const ROSTER_UNIVERSE_META = UNIVERSE_META;

export type { FighterId, FighterSpec, UniverseId };
