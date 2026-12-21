#!/usr/bin/env node
/**
 * Export the real 25-fighter TypeScript roster into the Godot 4.8 CONTRACTS
 * JSON schema (`godot/CONTRACTS.md`, "Fighter JSON schema").
 *
 * Run: node tools/export_roster_godot.mjs
 *
 * Inputs are the authored specs in `src/fighters/roster/universes/*.ts`; the
 * frame data comes from the same `buildRosterMoves(spec)` the browser game
 * runs, so the Godot build cannot drift from the frozen TypeScript version.
 * The TS specs are bundled with esbuild (this repo's proven pattern, see
 * MEMORY.md "roster factory repro") and imported as a temp ESM module; nothing
 * is re-implemented here.
 *
 * ---------------------------------------------------------------------------
 * Mapping decisions (TS -> CONTRACTS envelope; envelope keys are fixed)
 * ---------------------------------------------------------------------------
 * 1. name: the contract sample uses "Goku", which is `spec.shortName`; the TS
 *    `spec.name` is the uppercase display form ("GOKU"). Emitted `name` is
 *    `shortName`. `id` stays the canonical lowercase id.
 * 2. stats: TS FighterStats has `jumpVelocity`/`meterGainMultiplier`. TS names
 *    are emitted verbatim (task requirement) plus the contract-sample aliases
 *    `jumpSpeed` (= jumpVelocity, same unit) and `energyRegen`
 *    (= round(meterGainMultiplier * 0.05, 4)). The 0.05 scale is the contract
 *    sample's value for a 1.0 multiplier; TS has no passive regen (meter is
 *    gained from hits), so this only re-expresses `meterGainMultiplier`.
 * 3. moves are flattened from TS `MoveDef.hits[]` (multi-hit specials/rush/
 *    barrage exist) onto the schema's single-hit fields:
 *      startup  = first hit.start
 *      active   = last hit.end - first hit.start + 1   (any hitbox live)
 *      recovery = duration - last hit.end - 1   (inclusive hit windows, so the
 *                 three phases sum to duration exactly)
 *      (startup + active + recovery === duration exactly)
 *      damage   = sum of all hit damages (total move damage)
 *      hitLevel/hitstun/blockstun/hitstop/offset-x/offset-y/radius = first hit
 *      knockback = last hit (the launcher/knockdown), x/y only (z lane dropped
 *      from the envelope; preserved per-hit in `hits[]`)
 *      launch/knockdown = any hit (TS knockdown is `groundBounce`)
 *      impact   = first hit impact (VFX/audio key, kept for the port)
 *    The full per-hit truth is kept in the additive `hits[]` array (start/end/
 *    offsetXYZ/radius/damage/hitLevel/hitstun/blockstun/hitstop/knockback/
 *    launch/knockdown/guardDamage/impact) so W16 abilities and W4 can rebuild
 *    exact multi-hit timelines instead of guessing.
 * 4. reach = hitOffsetX + hitRadius (threat extent, matches the sample's
 *    reach > hitOffsetX relationship); hitOffsetX is the hit-sphere centre.
 * 5. guardDamage: TS only authors it on heavies/overheads. Others derive
 *    round(damage * 0.2) clamped [3,36] — the sample's 30 damage / 6 guard
 *    ratio, and the same guard budget the TS arbiter chips.
 * 6. chains[]: TS `chain` is a bare id list; per-target requiresForward /
 *    requiresDown are read from the *target* move's TS flags (that is what
 *    gates the input in the browser build).
 * 7. energyCost = TS `cost`, cooldownTicks = TS `cooldown` (renamed).
 * 8. motion: normals use the authored `spec.normals[i].motion`. Specials and
 *    ultimates have no motion tag in TS, so they use the documented
 *    SPECIAL_MOTION / ULTIMATE_MOTION tables below purely as a pose hint.
 * 9. ability: TS `MoveDef.abilityData` is copied into the contract shape.
 *    TS `variant` is a string ("fire:beam", or the ultimate kind "rush").
 *    The contract sample types `variant` as 0 (numeric), so the string is
 *    exported as `variantTag` and `variant` is a stable index into the
 *    alphabetical set of all variantTags in the roster (deterministic; same
 *    tag => same int across runs). Consumers may use either.
 * 10. forms: multipliers come from damageMultiplier/defenseMultiplier/
 *     speedMultiplier; `durationTicks` = form.duration (already ticks);
 *     `meterCost` = FIGHT.transformCost (50 — the TS transform cost is global,
 *     forms have no per-form meter price); `upgradedSpecial` = `<id>_s<index>`
 *     when upgradeSpecialIndex is authored, else null; `aura` is always set
 *     (schema requires it); appearance falls back to rig style colours
 *     (hairColor -> style.hair, eyeColor -> style.eye, accent -> aura2 ->
 *     style.accent); vfxTags default to [].
 * 11. challenge: TS `target` is the metric string ('win','ultimate',...), so
 *     it becomes `metric`; TS `threshold` becomes the numeric `target`.
 * 12. style.bulk defaults to 1, style.weapon defaults to "none" when the spec
 *     omits them (both optional in RigStyle).
 * 13. Additive move keys beyond the envelope sample (all needed by the port):
 *     kind, button, input, description, animation, impact, totalHits,
 *     chainWindow, lunge, invuln, counterWindow, hits[]. Envelope keys are
 *     untouched; no envelope key is ever null/undefined.
 */

import { build } from 'esbuild';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const OUT_DIR = path.join(ROOT, 'godot', 'data', 'fighters');
const MANIFEST_PATH = path.join(ROOT, 'godot', 'data', 'roster_manifest.json');

/** MotionTag hints for specials/ultimates (TS only tags normals). */
const SPECIAL_MOTION = {
  beam: 'cast',
  projectile: 'cast',
  bomb: 'cast',
  rush: 'barrage',
  teleport: 'cast',
  slam: 'stomp',
  zone: 'cast',
  counter: 'palm',
  barrage: 'barrage',
  grab: 'grab',
  stand: 'barrage',
  buff: 'cast',
  clone: 'cast',
  meteor: 'stomp',
};

const ULTIMATE_MOTION = {
  rush: 'barrage',
  beam: 'cast',
  domain: 'cast',
  meteor: 'stomp',
  stand: 'barrage',
  barrage: 'barrage',
};

const round = (value, digits = 3) => {
  if (!Number.isFinite(value)) throw new Error(`non-finite number in export: ${value}`);
  const factor = 10 ** digits;
  return Math.round(value * factor) / factor;
};

const clamp = (value, min, max) => Math.min(max, Math.max(min, value));

function vec2(x, y) {
  return { x: round(x), y: round(y) };
}

/* -------------------------------------------------------------------------- */
/* TS bridge                                                                  */
/* -------------------------------------------------------------------------- */

async function loadRoster() {
  const entry = `
export { ALL_FIGHTER_SPECS } from './src/fighters/roster/index.ts';
export { STARTING_FIGHTERS } from './src/fighters/roster/Shared.ts';
export { buildRosterMoves } from './src/fighters/roster/Factory.ts';
export { FIGHT } from './src/core/constants.ts';
`;
  const tempRoot = process.env.OPENCODE_TMP || tmpdir();
  const dir = mkdtempSync(path.join(tempRoot, 'stickverse-roster-'));
  const outfile = path.join(dir, 'roster-bundle.mjs');
  await build({
    stdin: { contents: entry, resolveDir: ROOT, loader: 'ts', sourcefile: 'roster-entry.ts' },
    bundle: true,
    platform: 'node',
    format: 'esm',
    target: 'node20',
    outfile,
    logLevel: 'warning',
    // No externals: the bundle lives in a temp dir, so `three` must be inlined
    // (Rig.ts is reached statically; we never construct a rig here).
  });
  try {
    const mod = await import(pathToFileURL(outfile).href);
    if (!Array.isArray(mod.ALL_FIGHTER_SPECS) || mod.ALL_FIGHTER_SPECS.length !== 25) {
      throw new Error(`expected 25 specs, got ${mod.ALL_FIGHTER_SPECS?.length}`);
    }
    return mod;
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

/* -------------------------------------------------------------------------- */
/* Mappers                                                                    */
/* -------------------------------------------------------------------------- */

function mapStyle(style) {
  return {
    bulk: round(style.bulk ?? 1),
    hairType: style.hairType,
    outfit: style.outfit,
    weapon: style.weapon ?? 'none',
    palette: {
      primary: style.primary,
      secondary: style.secondary,
      accent: style.accent,
      skin: style.skin,
      hair: style.hair,
      energy: style.energy,
    },
  };
}

function mapStats(stats) {
  return {
    maxHealth: round(stats.maxHealth),
    walkSpeed: round(stats.walkSpeed),
    runSpeed: round(stats.runSpeed),
    airSpeed: round(stats.airSpeed),
    jumpVelocity: round(stats.jumpVelocity),
    jumpSpeed: round(stats.jumpVelocity), // contract-sample alias (same unit)
    weight: round(stats.weight),
    damageMultiplier: round(stats.damageMultiplier),
    meterGainMultiplier: round(stats.meterGainMultiplier),
    // contract-sample alias: 0.05 per 1.0 multiplier (see header note 2)
    energyRegen: round(stats.meterGainMultiplier * 0.05, 4),
  };
}

function mapAbility(abilityData) {
  if (!abilityData) return null;
  return {
    kind: abilityData.kind,
    element: abilityData.element ?? null,
    damage: round(abilityData.damage ?? 0),
    speed: round(abilityData.speed ?? 0),
    radius: round(abilityData.radius ?? 0),
    projectileLife: round(abilityData.projectileLife ?? 0),
    zoneRadius: round(abilityData.zoneRadius ?? 0),
    zoneDelay: round(abilityData.zoneDelay ?? 0),
    teleportDistance: round(abilityData.teleportDistance ?? 0),
    color: abilityData.color ?? null,
    accent: abilityData.accent ?? null,
    hits: round(abilityData.hits ?? 0),
    variantTag: abilityData.variant ?? null,
    variant: null, // assigned after the stable tag set is known
  };
}

function mapHit(hit) {
  return {
    start: round(hit.start),
    end: round(hit.end),
    offsetX: round(hit.offset[0]),
    offsetY: round(hit.offset[1]),
    offsetZ: round(hit.offset[2]),
    radius: round(hit.radius),
    damage: round(hit.damage),
    hitLevel: hit.hitLevel,
    hitstun: round(hit.hitstun),
    blockstun: round(hit.blockstun),
    hitstop: round(hit.hitstop),
    knockback: vec2(hit.knockback[0], hit.knockback[1]),
    launch: Boolean(hit.launch),
    knockdown: Boolean(hit.groundBounce),
    guardDamage: round(hit.guardDamage ?? clamp(Math.round(hit.damage * 0.2), 3, 36)),
    impact: hit.impact,
  };
}

function mapMove(move, movesById, motion) {
  if (!move.hits.length) throw new Error(`${move.id}: move has no hits`);
  const hits = [...move.hits].sort((a, b) => a.start - b.start || a.end - b.end);
  const first = hits[0];
  const last = hits[hits.length - 1];
  const startup = first.start;
  const lastEnd = last.end;
  const active = lastEnd - startup + 1;
  // Hit windows are inclusive tick ranges, so the first recovery tick is
  // lastEnd + 1 and startup + active + recovery === duration exactly.
  const recovery = move.duration - lastEnd - 1;
  if (startup < 0 || active <= 0 || recovery < 0) {
    throw new Error(`${move.id}: bad window ${startup}/${active}/${recovery}`);
  }
  const damage = hits.reduce((sum, hit) => sum + hit.damage, 0);
  const reach = first.offset[0] + first.radius;
  const guardDamage =
    first.guardDamage ?? clamp(Math.round(damage * 0.2), 3, 36);

  const chains = (move.chain ?? []).map((target) => {
    const raw = movesById.get(target);
    if (!raw) throw new Error(`${move.id}: chain target ${target} missing`);
    return {
      target,
      requiresForward: Boolean(raw.requiresForward),
      requiresDown: Boolean(raw.requiresDown),
    };
  });

  return {
    id: move.id,
    name: move.name,
    kind: move.kind,
    button: move.button,
    input: move.input,
    description: move.description,
    animation: move.animation,
    startup: round(startup),
    active: round(active),
    recovery: round(recovery),
    duration: round(move.duration),
    damage: round(damage),
    reach: round(reach),
    hitLevel: first.hitLevel,
    hitOffsetX: round(first.offset[0]),
    hitOffsetY: round(first.offset[1]),
    hitRadius: round(first.radius),
    hitstun: round(first.hitstun),
    blockstun: round(first.blockstun),
    hitstop: round(first.hitstop),
    guardDamage: round(guardDamage),
    knockback: vec2(last.knockback[0], last.knockback[1]),
    launch: hits.some((hit) => hit.launch),
    knockdown: hits.some((hit) => hit.groundBounce),
    impact: first.impact,
    chains,
    energyCost: round(move.cost),
    cooldownTicks: round(move.cooldown),
    airOk: Boolean(move.airOk),
    groundOk: Boolean(move.groundOk),
    ability: mapAbility(move.abilityData),
    motion,
    totalHits: hits.length,
    chainWindow: move.chainWindow ? [round(move.chainWindow[0]), round(move.chainWindow[1])] : null,
    lunge: move.lunge
      ? {
          tick: round(move.lunge.tick),
          speed: round(move.lunge.speed),
          ticks: round(move.lunge.ticks),
          vertical: move.lunge.vertical === undefined ? null : round(move.lunge.vertical),
        }
      : null,
    invuln: move.invuln ? [round(move.invuln[0]), round(move.invuln[1])] : null,
    counterWindow: move.counterWindow
      ? [round(move.counterWindow[0]), round(move.counterWindow[1])]
      : null,
    hits: hits.map(mapHit),
  };
}

function mapForm(spec, form) {
  return {
    name: form.name,
    shortName: form.shortName,
    unlockMastery: round(form.unlockMastery),
    cost: round(form.cost),
    multipliers: {
      damage: round(form.damageMultiplier),
      defense: round(form.defenseMultiplier),
      speed: round(form.speedMultiplier),
    },
    upgradedSpecial:
      form.upgradeSpecialIndex === undefined ? null : `${spec.id}_s${form.upgradeSpecialIndex}`,
    meterCost: 50, // FIGHT.transformCost — global in TS, patched by caller
    durationTicks: round(form.duration),
    aura: form.aura,
    vfxTags: [...(form.vfxTags ?? [])],
    appearance: {
      hairColor: form.hairColor ?? spec.style.hair,
      eyeColor: form.eyeColor ?? spec.style.eye,
      accent: form.aura2 ?? spec.style.accent,
    },
  };
}

/* -------------------------------------------------------------------------- */
/* Main                                                                       */
/* -------------------------------------------------------------------------- */

async function main() {
  const { ALL_FIGHTER_SPECS, STARTING_FIGHTERS, buildRosterMoves, FIGHT } = await loadRoster();

  mkdirSync(OUT_DIR, { recursive: true });

  const fighters = [];
  const variantTags = new Set();
  const seenIds = new Set();

  for (const spec of ALL_FIGHTER_SPECS) {
    if (seenIds.has(spec.id)) throw new Error(`duplicate fighter id ${spec.id}`);
    seenIds.add(spec.id);

    const moveSet = buildRosterMoves(spec);
    if (moveSet.moves.size !== 13) {
      throw new Error(`${spec.id}: expected 13 moves, got ${moveSet.moves.size}`);
    }
    const ids = new Set([...moveSet.moves.keys()]);
    for (const id of ids) {
      if (!id.startsWith(`${spec.id}_`)) throw new Error(`${spec.id}: move ${id} not prefixed`);
    }

    const orderedMoves = [...moveSet.moves.values()];
    const ordered = [
      ...spec.normals.map((_, index) => `${spec.id}_n${index}`),
      ...spec.specials.map((_, index) => `${spec.id}_s${index}`),
      `${spec.id}_ult`,
    ];
    for (const id of ordered) {
      if (!ids.has(id)) throw new Error(`${spec.id}: missing authored move ${id}`);
    }

    const moves = ordered.map((id, index) => {
      const move = moveSet.moves.get(id);
      let motion;
      if (index < 8) motion = spec.normals[index].motion;
      else if (index < 12) motion = SPECIAL_MOTION[spec.specials[index - 8].kind] ?? 'cast';
      else motion = ULTIMATE_MOTION[spec.ultimate.kind] ?? 'cast';
      const mapped = mapMove(move, moveSet.moves, motion);
      if (mapped.ability?.variantTag) variantTags.add(mapped.ability.variantTag);
      return mapped;
    });

    if (!moves.every((move) => move.id.startsWith(`${spec.id}_`))) {
      throw new Error(`${spec.id}: emitted move id prefix mismatch`);
    }

    const forms = spec.forms.map((form) => mapForm(spec, form));

    const fighter = {
      id: spec.id,
      universe: spec.universe,
      name: spec.shortName,
      archetype: spec.archetype,
      stats: mapStats(spec.stats),
      style: mapStyle(spec.style),
      normalSet: {
        lightChain: [...moveSet.normalSet.lightChain],
        heavy: moveSet.normalSet.heavy,
        forwardHeavy: moveSet.normalSet.forwardHeavy,
        downHeavy: moveSet.normalSet.downHeavy,
        airLight: moveSet.normalSet.airLight,
        airHeavy: moveSet.normalSet.airHeavy,
      },
      specials: [...moveSet.specials],
      ultimate: moveSet.ultimate,
      moves,
      forms,
      challenge: {
        description: spec.challenge.description,
        metric: spec.challenge.target,
        target: round(spec.challenge.threshold),
        rewardXp: round(spec.challenge.rewardXp),
        rewardCurrency: round(spec.challenge.rewardCurrency),
      },
      unlockCost: round(spec.unlock.cost),
    };

    // meterCost is the global TS transform cost; keep the single source of truth.
    for (const form of fighter.forms) form.meterCost = round(FIGHT.transformCost);

    fighters.push(fighter);
  }

  // Stable alphabetical variant ids (string -> int) so the numeric contract key
  // and the string tag agree between builds.
  const variantList = [...variantTags].sort();
  const variantIndex = new Map(variantList.map((tag, index) => [tag, index]));
  for (const fighter of fighters) {
    for (const move of fighter.moves) {
      if (move.ability) {
        move.ability.variant =
          move.ability.variantTag === null ? 0 : (variantIndex.get(move.ability.variantTag) ?? 0);
      }
    }
  }

  for (const fighter of fighters) {
    writeFileSync(
      path.join(OUT_DIR, `${fighter.id}.json`),
      `${JSON.stringify(fighter, null, 2)}\n`,
      'utf8',
    );
  }

  const manifest = {
    starters: [...STARTING_FIGHTERS],
    fighters: fighters.map((fighter) => ({
      id: fighter.id,
      universe: fighter.universe,
      name: fighter.name,
      archetype: fighter.archetype,
      unlockCost: fighter.unlockCost,
      formCount: fighter.forms.length,
      moveCount: fighter.moves.length,
    })),
  };
  writeFileSync(MANIFEST_PATH, `${JSON.stringify(manifest, null, 2)}\n`, 'utf8');

  const summary = {
    specs: fighters.length,
    files: readdirSync(OUT_DIR).filter((name) => name.endsWith('.json')).length,
    moves: fighters.reduce((sum, fighter) => sum + fighter.moves.length, 0),
    forms: fighters.reduce((sum, fighter) => sum + fighter.forms.length, 0),
    starters: manifest.starters.length,
    variantTags: variantList.length,
    errors: 0,
  };
  console.log(JSON.stringify(summary));
}

main().catch((error) => {
  console.error(error?.stack ?? error);
  process.exitCode = 1;
});
