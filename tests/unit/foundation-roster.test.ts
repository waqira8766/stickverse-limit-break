import { beforeAll, describe, expect, it } from 'vitest';
import { ALL_FIGHTER_SPECS, getFighterSpec } from '../../src/fighters/roster';
import { STARTING_FIGHTERS, UNIVERSE_ROSTERS, type FighterId, type FighterSpec } from '../../src/fighters/roster/Shared';
import {
  buildRosterFighter,
  buildRosterMoves,
  validateRosterFighter,
} from '../../src/fighters/roster/Factory';
import { ROSTER_COMMON_CLIP_IDS } from '../../src/fighters/roster/ClipFactory';
import { validateMove } from '../../src/combat/MoveTypes';
import { FIGHT } from '../../src/core/constants';
import type { FighterDefinition } from '../../src/fighters/types';
import { makeEmptyPose, quatAngle } from '../../src/animation/Pose';
import { BONE_NAMES } from '../../src/animation/types';

/**
 * Foundation contract for the full 25-fighter roster.
 *
 * Every roster fighter is built through the same spec -> definition factory, so
 * these checks assert the *compiled* output (moves + clips), not just the specs:
 * a spec that reads well but compiles to a broken move or a missing animation
 * would ship an invisible or unusable attack otherwise.
 */

const built = new Map<string, FighterDefinition>();

function definitionFor(id: FighterId): FighterDefinition {
  const existing = built.get(id);
  if (existing) return existing;
  const spec = getFighterSpec(id);
  if (!spec) throw new Error(`missing spec for ${id}`);
  const definition = buildRosterFighter(spec);
  built.set(id, definition);
  return definition;
}

function specOf(id: FighterId): FighterSpec {
  return getFighterSpec(id)!;
}

describe('25-fighter foundation: compiled roster', () => {
  beforeAll(() => {
    // Warm the cache once; all assertions below read the same compiled objects.
    for (const spec of ALL_FIGHTER_SPECS) definitionFor(spec.id);
  }, 60_000);

  it('compiles all 25 specs into fighters with no structural validation errors', { timeout: 20_000 }, () => {
    expect(ALL_FIGHTER_SPECS).toHaveLength(25);
    expect(built.size).toBe(25);
    const errors: string[] = [];
    for (const spec of ALL_FIGHTER_SPECS) {
      errors.push(...validateRosterFighter(definitionFor(spec.id)));
    }
    expect(errors).toEqual([]);
  });

  it('gives every fighter exactly 13 moves and 31 clips', () => {
    for (const spec of ALL_FIGHTER_SPECS) {
      const definition = definitionFor(spec.id);
      expect(definition.moves.size, `${spec.id} moves`).toBe(13);
      expect(definition.clips.size, `${spec.id} clips`).toBe(31);
      expect(new Set(definition.moves.keys()).size).toBe(13);
      expect(new Set(definition.clips.keys()).size).toBe(31);
    }
    const totalMoves = [...built.values()].reduce((n, d) => n + d.moves.size, 0);
    const totalClips = [...built.values()].reduce((n, d) => n + d.clips.size, 0);
    expect(totalMoves).toBe(25 * 13);
    expect(totalClips).toBe(25 * 31);
  });

  it('splits moves into 8 normals, 4 specials and 1 ultimate in every fighter', () => {
    for (const spec of ALL_FIGHTER_SPECS) {
      const definition = definitionFor(spec.id);
      const moves = [...definition.moves.values()];
      const normals = moves.filter((m) => m.kind === 'normal');
      const specials = moves.filter((m) => m.kind === 'special');
      const ultimates = moves.filter((m) => m.kind === 'ultimate');

      expect(normals, `${spec.id} normals`).toHaveLength(8);
      expect(specials, `${spec.id} specials`).toHaveLength(4);
      expect(ultimates, `${spec.id} ultimate`).toHaveLength(1);

      expect(definition.specials).toHaveLength(4);
      for (const id of definition.specials) {
        expect(definition.moves.get(id)?.kind, `${spec.id}/${id}`).toBe('special');
      }
      expect(definition.moves.get(definition.ultimate)?.kind).toBe('ultimate');
      expect(normals.map((m) => m.id).sort()).toEqual(
        Array.from({ length: 8 }, (_, i) => `${spec.id}_n${i}`).sort(),
      );
    }
  });

  it('maps all 8 normal slots to distinct normal moves', () => {
    for (const spec of ALL_FIGHTER_SPECS) {
      const definition = definitionFor(spec.id);
      const set = definition.normalSet;
      const ids = [
        ...set.lightChain,
        set.heavy,
        set.forwardHeavy,
        set.downHeavy,
        set.airLight,
        set.airHeavy,
      ];
      expect(new Set(ids).size, `${spec.id} unique normal ids`).toBe(8);
      for (const id of ids) {
        const move = definition.moves.get(id);
        expect(move, `${spec.id}/${id}`).toBeDefined();
        expect(move!.kind).toBe('normal');
      }
      expect(set.lightChain).toHaveLength(3);
      expect(definition.moves.get(set.airLight)?.airAttack).toBe(true);
      expect(definition.moves.get(set.airHeavy)?.airAttack).toBe(true);
      expect(definition.moves.get(set.forwardHeavy)?.requiresForward).toBe(true);
      expect(definition.moves.get(set.downHeavy)?.requiresDown).toBe(true);
    }
  });

  it('validates every move window, chain target and dedicated clip', () => {
    for (const spec of ALL_FIGHTER_SPECS) {
      const definition = definitionFor(spec.id);
      for (const [id, move] of definition.moves) {
        expect(validateMove(move), `${spec.id}/${id}`).toEqual([]);
        expect(move.duration).toBeGreaterThan(0);
        expect(move.hits.length).toBeGreaterThan(0);
        for (const hit of move.hits) {
          expect(hit.start, `${id}/${hit.id} start`).toBeGreaterThanOrEqual(0);
          expect(hit.start, `${id}/${hit.id}`).toBeLessThanOrEqual(hit.end);
          expect(hit.end, `${id}/${hit.id}`).toBeLessThan(move.duration);
          expect(hit.damage).toBeGreaterThan(0);
          expect(hit.knockback).toHaveLength(3);
        }
        expect(definition.clips.has(move.animation), `${id} animation ${move.animation}`).toBe(true);
        for (const target of move.chain ?? []) {
          const next = definition.moves.get(target);
          expect(next, `${spec.id}/${id} -> ${target}`).toBeDefined();
          expect(target).not.toBe(id);
          expect(next!.kind).toBe('normal');
        }
        if (move.chain) {
          expect(move.chainWindow).toBeDefined();
          const [a, b] = move.chainWindow!;
          expect(a).toBeLessThanOrEqual(b);
          expect(b).toBeLessThanOrEqual(move.duration);
        }
        if (move.kind === 'special') {
          expect(move.abilityData, `${id} abilityData`).toBeDefined();
          expect(move.ability, `${id} ability kind`).toBeTruthy();
          expect(move.cost).toBeGreaterThan(0);
          expect(move.cost).toBeLessThan(FIGHT.ultimateCost);
          expect(move.cooldown).toBeGreaterThan(0);
        }
        if (move.kind === 'ultimate') {
          expect(move.cost).toBe(FIGHT.ultimateCost);
          expect(move.cooldown).toBe(FIGHT.ultimateCooldown);
          expect(move.hits[0].hitLevel).toBe('unblockable');
        }
      }
    }
  });

  it('ships every common clip and the three ultimate cinematic clips', () => {
    expect(ROSTER_COMMON_CLIP_IDS).toHaveLength(16);
    for (const spec of ALL_FIGHTER_SPECS) {
      const definition = definitionFor(spec.id);
      for (const id of ROSTER_COMMON_CLIP_IDS) {
        expect(definition.clips.has(id), `${spec.id} common clip ${id}`).toBe(true);
      }
      for (const suffix of ['ult_charge', 'ult_barrage', 'ult_finish']) {
        expect(definition.clips.has(`${spec.id}_${suffix}`), `${spec.id} ${suffix}`).toBe(true);
      }
      // 16 common + 8 normal + 4 special + 3 ultimate = 31.
      expect(definition.clips.size).toBe(16 + 8 + 4 + 3);
    }
  });

  it('keys every strike clip on contact and anticipation with the right length', () => {
    // AGENTS.md: "Every visible attack needs anticipation, contact effects and
    // follow-through." CompiledClip keeps keys private, so probe the evaluated
    // pose around the contact tick: the contact pose must be reached exactly on
    // the first active frame and the windup must already differ from the pose
    // the clip started from.
    const scrub = makeEmptyPose();
    const probe = makeEmptyPose();
    for (const spec of ALL_FIGHTER_SPECS) {
      const definition = definitionFor(spec.id);
      for (const [id, move] of definition.moves) {
        const clip = definition.clips.get(move.animation)!;
        expect(clip.length, `${spec.id}/${id} clip length`).toBe(move.duration);
        expect(clip.id).toBe(move.animation);
        const start = move.hits[0].start;
        expect(start, `${spec.id}/${id} startup`).toBeGreaterThanOrEqual(3);

        // Ultimates open on a charge beat that legitimately starts away from
        // the stance, so only strikes are compared against tick 0.
        if (move.kind !== 'ultimate') {
          clip.evaluate(0, scrub);
          const windTick = Math.max(1, start - 2);
          clip.evaluate(windTick, probe);
          const windDelta = BONE_NAMES.reduce((sum, bone) => sum + quatAngle(scrub.rotations[bone], probe.rotations[bone]), 0);
          expect(windDelta, `${spec.id}/${id} anticipation before tick ${start}`).toBeGreaterThan(0.05);
        }

        // Contact pose must be struck exactly on the first active tick and held
        // across the active window (no interpolation drift between keys).
        const hold = Math.min(move.hits[0].end, clip.length - 1);
        clip.evaluate(start, scrub);
        clip.evaluate(hold, probe);
        const holdDelta = BONE_NAMES.reduce((sum, bone) => sum + quatAngle(scrub.rotations[bone], probe.rotations[bone]), 0);
        expect(holdDelta, `${spec.id}/${id} contact hold to ${hold}`).toBeLessThan(0.0001);
      }
    }
  });

  it('builds each fighter definition deterministically from its spec', { timeout: 30_000 }, () => {
    // Rebuild (no cache) and compare against the shared compiled cache. One
    // fighter per universe keeps this inside a few seconds of pure-CPU work.
    const sample = ALL_FIGHTER_SPECS.filter((_, index) => index % 5 === 0);
    const fresh: FighterDefinition[] = [];
    for (const spec of sample) fresh.push(buildRosterFighter(specOf(spec.id)));
    const scrub = makeEmptyPose();
    const probe = makeEmptyPose();
    fresh.forEach((definition, i) => {
      const spec = sample[i];
      const cached = definitionFor(spec.id);
      for (const [id, move] of definition.moves) {
        expect(move).toEqual(cached.moves.get(id));
      }
      expect(definition.clips.size).toBe(cached.clips.size);
      for (const [id, clip] of definition.clips) {
        const other = cached.clips.get(id)!;
        expect(clip.length, `${spec.id} clip ${id} length`).toBe(other.length);
        for (const tick of [0, Math.floor(clip.length / 3), clip.length]) {
          clip.evaluate(tick, scrub);
          other.evaluate(tick, probe);
          for (const bone of BONE_NAMES) {
            expect(Math.abs(scrub.rotations[bone].dot(probe.rotations[bone])), `${spec.id} ${id} @${tick} ${bone}`).toBeGreaterThan(0.999_999);
          }
        }
      }
    });
  });

  it('exposes the data contract the UI needs for the move list', () => {
    for (const spec of ALL_FIGHTER_SPECS) {
      const definition = definitionFor(spec.id);
      expect(definition.id).toBe(spec.id);
      expect(definition.name.length).toBeGreaterThan(0);
      expect(definition.universe).toBe(spec.universe);
      expect(definition.ultimateName).toBe(spec.ultimate.name);
      expect(definition.transformName.length).toBeGreaterThan(0);
      const labels = definition.specials.map((id) => definition.moves.get(id)!.input);
      expect(new Set(labels).size).toBe(4);
      const buttons = definition.specials.map((id) => definition.moves.get(id)!.button);
      expect(buttons).toEqual(['special1', 'special2', 'special3', 'special4']);
      // Every move must be reachable from an input label; no orphan frame data.
      const inputs = [...definition.moves.values()].map((m) => m.input);
      expect(inputs.every((label) => label.length > 0)).toBe(true);
    }
  });

  it('totals 74 unlockable forms across the roster', () => {
    const total = ALL_FIGHTER_SPECS.reduce((n, spec) => n + spec.forms.length, 0);
    expect(total).toBe(74);
    for (const spec of ALL_FIGHTER_SPECS) {
      expect(definitionFor(spec.id).forms).toHaveLength(spec.forms.length);
      expect(spec.forms.length).toBeGreaterThanOrEqual(1);
      expect(spec.forms.length).toBeLessThanOrEqual(6);
      expect(new Set(spec.forms.map((form) => form.shortName)).size, `${spec.id} form keys`).toBe(spec.forms.length);
      for (const form of spec.forms) {
        expect(form.name.length).toBeGreaterThan(0);
        expect(form.shortName.length).toBeGreaterThan(0);
        expect(form.aura).toMatch(/^#[0-9a-fA-F]{6}$/);
        expect(form.duration).toBeGreaterThan(0);
      }
    }
    let masteryReachable = 0;
    for (const spec of ALL_FIGHTER_SPECS) {
      for (const form of spec.forms) if (form.unlockMastery <= 100) masteryReachable++;
    }
    expect(masteryReachable).toBe(74);
  });

  it('keeps lists, universes and starters consistent for all 25 ids', () => {
    const listed = Object.values(UNIVERSE_ROSTERS).flat();
    expect(listed).toHaveLength(25);
    expect(new Set(listed).size).toBe(25);
    expect([...listed].sort()).toEqual(ALL_FIGHTER_SPECS.map((s) => s.id).sort());
    expect(STARTING_FIGHTERS).toHaveLength(5);
    for (const id of STARTING_FIGHTERS) {
      const spec = specOf(id);
      expect(spec.unlock.starting).toBe(true);
      expect(spec.unlock.cost).toBe(0);
    }
    for (const spec of ALL_FIGHTER_SPECS) {
      const universeList = UNIVERSE_ROSTERS[spec.universe] as readonly string[];
      expect(universeList.includes(spec.id), `${spec.id} in ${spec.universe}`).toBe(true);
      expect(spec.stats.maxHealth).toBeGreaterThan(0);
      expect(spec.stats.runSpeed).toBeGreaterThan(0);
      expect(spec.stats.damageMultiplier).toBeGreaterThan(0);
      expect(Number.isFinite(spec.stats.jumpVelocity)).toBe(true);
    }
  });

  it('compiles special slot damage without losing the slot identity', { timeout: 20_000 }, () => {
    // buildRosterMoves is pure frame-data generation (no clips), so building
    // twice must be byte-identical for every fighter.
    for (const spec of ALL_FIGHTER_SPECS) {
      const a = buildRosterMoves(specOf(spec.id));
      const b = buildRosterMoves(specOf(spec.id));
      expect(a.specials).toEqual(b.specials);
      expect(a.ultimate).toBe(b.ultimate);
      expect(a.normalSet).toEqual(b.normalSet);
      for (const [id, move] of a.moves) {
        expect(move).toEqual(b.moves.get(id));
        expect(move.hits[0].damage).toBeGreaterThan(0);
      }
    }
  });
});
