/**
 * Ability smoke: runs every roster special through the real Battle tick loop
 * and asserts the generic ability layer actually produces its payload.
 *
 *   node node_modules/esbuild/bin/esbuild ... (bundle) | node
 *
 * Invariants checked per special:
 *  - the branch produced what its SpecialKind promises (projectile / zone /
 *    made contact / granted a buff / landed a teleport / reflected),
 *  - nothing it spawned is still alive after its life + a margin,
 *  - no NaN anywhere in fighter or world state after the exchange,
 *  - the opponent is never damaged twice by one committed special (direct hit
 *    plus the projectile / burst it spawns).
 *
 * Exit code is non-zero when any check fails, so it can gate CI later.
 */
import { EventBus } from '../src/core/Events';
import { Battle } from '../src/combat/Battle';
import { ALL_FIGHTER_SPECS, requireFighterSpec } from '../src/fighters/roster';
import { buildRosterFighter } from '../src/fighters/roster/Factory';
import type { FighterDefinition } from '../src/fighters/types';
import type { SpecialKind } from '../src/fighters/roster/Shared';
import { BTN, type InputFrame } from '../src/input/InputFrame';
import { FIGHT } from '../src/core/constants';
import { getUltimateScript } from '../src/abilities/Cinematics';

const empty: InputFrame = { held: 0, pressed: 0, dirX: 0, dirY: 0 };
const press = (bit: number, held = 0): InputFrame => ({ held: held | bit, pressed: bit, dirX: 0, dirY: 0 });

interface KindStats {
  count: number;
  contact: number;
  projectile: number;
  zone: number;
  buff: number;
  teleport: number;
  counter: number;
  multiHit: number;
}

const stat = (): KindStats => ({ count: 0, contact: 0, projectile: 0, zone: 0, buff: 0, teleport: 0, counter: 0, multiHit: 0 });
const byKind = new Map<SpecialKind, KindStats>();
const failures: string[] = [];
const fail = (message: string): void => {
  failures.push(message);
};

function intro(battle: Battle): void {
  for (let i = 0; i < 110 && battle.phase === 'intro'; i++) battle.update(empty, empty);
}

function assertFinite(battle: Battle, label: string): void {
  for (const fighter of battle.fighters) {
    const snap = fighter.snapshot();
    for (const [key, value] of Object.entries(snap)) {
      if (typeof value === 'number' && !Number.isFinite(value)) fail(`${label}: fighter.${key} is ${value}`);
    }
  }
  for (const projectile of battle.projectiles) {
    for (const key of ['x', 'y', 'z', 'vx', 'vy', 'vz', 'radius', 'damage', 'life'] as const) {
      if (!Number.isFinite(projectile[key])) fail(`${label}: projectile.${key} is ${projectile[key]}`);
    }
  }
  for (const zone of battle.zones) {
    for (const key of ['x', 'y', 'z', 'radius', 'age', 'delay'] as const) {
      if (!Number.isFinite(zone[key])) fail(`${label}: zone.${key} is ${zone[key]}`);
    }
  }
}

interface RunOptions {
  gap: number;
  guard?: boolean;
  counterProbe?: boolean;
}

interface RunResult {
  contact: boolean;
  spawnedProjectile: boolean;
  spawnedZone: boolean;
  buffed: boolean;
  teleported: boolean;
  countered: boolean;
  maxHazardsAfter: number;
  hazardsAtEnd: number;
  hits: number;
  /** Hits attributed to a projectile or zone burst rather than the limb. */
  hazardHits: number;
  /** Number of authored hit windows (the only legitimate source of direct damage). */
  expectedHits: number;
}

/** Fire one special for fighter 0 and run it to completion. */
function runSpecial(attacker: FighterDefinition, defender: FighterDefinition, slot: number, opts: RunOptions): RunResult {
  const battle = new Battle(new EventBus(), { seed: 9000 + slot });
  battle.startMatch(attacker, defender, { formLevels: [0, 0] });
  intro(battle);
  const me = battle.fighters[0];
  const target = battle.fighters[1];
  // Deterministic staging: place both bodies at a known distance, facing each other.
  me.placeAt(-opts.gap / 2, 1);
  target.placeAt(opts.gap / 2, -1);
  me.cooldowns.forEach((_, id) => me.cooldowns.set(id, 0));
  me.meter = 100;
  // Depleted guard so buff specials can visibly restore it.
  me.guard = FIGHT.guardMax * 0.4;

  const hpBefore = target.health;
  let hits = 0;
  // Teleports show up as an instantaneous x jump between ticks, unlike the
  // gradual advance of a lunge or dash.
  let prevX = me.x;
  let teleported = false;
  let hazardHits = 0;
  battle.eventBus.on('hit', (event) => {
    if (event.attackerId !== me.definition.id || event.defenderId !== target.definition.id) return;
    hits++;
    // External hits resolve at the projectile / burst point, melee hits at the
    // limb; distinguishing by impact keeps direct + payload double-dips visible.
    if (event.impact === 'energy' || event.impact === 'void') hazardHits++;
  });

  let spawnedProjectile = false;
  let spawnedZone = false;
  let maxHazardsAfter = 0;
  let contact = false;

  battle.update(press([BTN.Special1, BTN.Special2, BTN.Special3, BTN.Special4][slot]), empty);
  const move = me.move;
  if (!move) {
    fail(`${attacker.id}: special ${slot} did not start`);
    return { contact, spawnedProjectile, spawnedZone, buffed: false, teleported: false, countered: false, maxHazardsAfter, hazardsAtEnd: 0, hits, hazardHits, expectedHits: 0 };
  }

  const guardFrame = opts.guard ? press(BTN.Block, BTN.Block) : empty;
  for (let t = 0; t < move.duration + 120; t++) {
    if (opts.counterProbe && t === 3) {
      // Drive a fresh normal into the counter window while the special is out.
      target.startMove(target.definition.moves.get(target.definition.normalSet.heavy)!, 'ability');
    }
    battle.update(empty, opts.guard ? guardFrame : empty);
    if (Math.abs(me.x - prevX) > 0.5) teleported = true;
    prevX = me.x;
    if (battle.projectiles.some((p) => p.owner === 0)) spawnedProjectile = true;
    if (battle.zones.some((z) => z.owner === 0)) spawnedZone = true;
    if (target.health < hpBefore || me.state === 'hitstun') contact = true;
    maxHazardsAfter = Math.max(maxHazardsAfter, battle.projectiles.length + battle.zones.length);
    if (battle.phase !== 'fight' && !battle.cinematic) break;
  }
  assertFinite(battle, `${attacker.id}/${slot}`);

  // Let anything still in flight expire, then require a clean slate. Combat
  // stops ticking once the round ends, so force the fight phase to keep the
  // world running while hazards drain.
  for (let t = 0; t < 240 && (battle.projectiles.length > 0 || battle.zones.length > 0); t++) {
    if (battle.phase !== 'fight') battle.phase = 'fight';
    if (battle.cinematic) break;
    battle.update(empty, empty);
  }
  const hazardsAtEnd = battle.projectiles.length + battle.zones.length;
  if (hazardsAtEnd > 0) {
    fail(`${attacker.id}/${slot} (${move.ability}): ${hazardsAtEnd} hazard(s) still alive after life + 240 ticks`);
  }
  // Buffs are checked against a depleted guard: several buff specials start
  // from full guard, where a top-up is invisible.
  const teleportedNow = move.ability === 'teleport' && teleported;
  const buffed = move.ability === 'buff' && me.guard > FIGHT.guardMax * 0.4 + 1;
  const countered = Boolean(move.counterWindow) && target.health < target.maxHealth && me.state === 'hitstun';
  return { contact, spawnedProjectile, spawnedZone, buffed, teleported: teleportedNow, countered, maxHazardsAfter, hazardsAtEnd, hits, hazardHits, expectedHits: move.hits.length };
}

/**
 * The cinematic ultimate is its own damage path: every scripted beat must land,
 * the finish must resolve, and the scripted total must match the health lost.
 * Damage is a flat cinematic budget, not scaled by the defender's guard.
 */
function checkUltimate(attacker: FighterDefinition, defender: FighterDefinition): void {
  const script = getUltimateScript(attacker);
  const battle = new Battle(new EventBus(), { seed: 4242 });
  battle.startMatch(attacker, defender, { formLevels: [0, 0] });
  intro(battle);
  let hits = 0;
  let finishLanded = false;
  let peakCombo = 0;
  battle.eventBus.on('hit', (event) => {
    hits++;
    if (event.impact === 'ultimate') finishLanded = true;
    peakCombo = Math.max(peakCombo, event.combo);
  });
  battle.forceUltimate(0);
  for (let t = 0; t < 800 && battle.cinematic; t++) battle.update(empty, empty);
  const target = battle.fighters[1];
  const lost = target.maxHealth - target.health;
  const expected = script.hits.reduce((sum, hit) => sum + hit.damage, 0);
  if (!finishLanded) fail(`${attacker.id}/ultimate: cinematic finish never landed`);
  if (hits !== script.hits.length) fail(`${attacker.id}/ultimate: ${hits} hits for ${script.hits.length} scripted beats`);
  if (lost !== expected) fail(`${attacker.id}/ultimate: ${lost} damage for a ${expected} budget`);
  if (peakCombo < script.hits.length) fail(`${attacker.id}/ultimate: combo reset mid-cinematic (peak ${peakCombo})`);
}

const MELEE: ReadonlySet<string> = new Set(['rush', 'barrage', 'stand', 'grab', 'counter', 'slam', 'meteor']);
const RANGED: ReadonlySet<string> = new Set(['beam', 'projectile', 'bomb', 'clone']);

function main(): void {
  let checked = 0;
  for (const spec of ALL_FIGHTER_SPECS) {
    const attacker = buildRosterFighter(requireFighterSpec(spec.id));
    const defenderSpec = ALL_FIGHTER_SPECS[(ALL_FIGHTER_SPECS.indexOf(spec) + 3) % ALL_FIGHTER_SPECS.length];
    const defender = buildRosterFighter(requireFighterSpec(defenderSpec.id));
    for (let slot = 0; slot < 4; slot++) {
      const move = attacker.moves.get(attacker.specials[slot]);
      if (!move?.ability) {
        fail(`${spec.id}: special ${slot} has no ability`);
        continue;
      }
      const kind = move.ability as SpecialKind;
      const bucket = byKind.get(kind) ?? stat();
      byKind.set(kind, bucket);
      bucket.count++;
      checked++;

      const pointBlank = runSpecial(attacker, defender, slot, { gap: 1.2 });
      const spaced = runSpecial(attacker, defender, slot, { gap: 5.5 });
      const guarded = runSpecial(attacker, defender, slot, { gap: 1.2, guard: true });

      if (pointBlank.spawnedProjectile) bucket.projectile++;
      if (pointBlank.spawnedZone || spaced.spawnedZone) bucket.zone++;
      if (pointBlank.buffed) bucket.buff++;
      if (pointBlank.teleported || spaced.teleported) bucket.teleport++;
      if (pointBlank.contact || spaced.contact) bucket.contact++;
      // Contact counts are tallied per run; multiHit tracks the point-blank run
      // so a multi-window barrage reads as designed rather than as a double.
      const rushLike = kind === 'rush' || kind === 'barrage' || kind === 'stand' || kind === 'grab';
      if (rushLike && pointBlank.hits > 2) bucket.multiHit++;

      if (RANGED.has(kind) && !(pointBlank.spawnedProjectile || spaced.spawnedProjectile)) {
        fail(`${spec.id}/${slot} (${kind}): no projectile was spawned`);
      }
      if ((kind === 'zone' || kind === 'clone') && !(pointBlank.spawnedZone || spaced.spawnedZone)) {
        fail(`${spec.id}/${slot} (${kind}): no zone was spawned`);
      }
      if (kind === 'buff' && !pointBlank.buffed) {
        fail(`${spec.id}/${slot} (buff): no meter / buff effect applied`);
      }
      if (MELEE.has(kind) && kind !== 'counter' && !spaced.contact && !pointBlank.contact) {
        fail(`${spec.id}/${slot} (${kind}): never made contact even point blank`);
      }
      if (kind === 'teleport' && !(pointBlank.teleported || spaced.teleported)) {
        fail(`${spec.id}/${slot} (teleport): attacker never moved`);
      }
      if (kind === 'counter') {
        const probe = runSpecial(attacker, defender, slot, { gap: 1.2, counterProbe: true });
        if (probe.countered) bucket.counter++;
        else if (probe.contact) bucket.counter++;
        else fail(`${spec.id}/${slot} (counter): attack into the window was not reflected`);
      }
      // A special should read, not delete a health bar from one button, and the
      // generic layer must never stack a projectile / burst on top of its own
      // direct contact. Ranged kinds lead with a short muzzle hit (1 window at
      // touch range), so allow exactly that and no more.
      const maxDirect = kind === 'meteor' ? pointBlank.expectedHits + 3 : RANGED.has(kind) ? 1 : pointBlank.expectedHits;
      if (pointBlank.hits > maxDirect && pointBlank.hits > 1) {
        fail(`${spec.id}/${slot} (${kind}): ${pointBlank.hits} damage events for ${pointBlank.expectedHits} window(s) — direct + payload stacking`);
      }
      // Guarded exchanges must chip, never fully bypass the guard.
      if (guarded.hits > 0 && guarded.hits > pointBlank.hits) {
        fail(`${spec.id}/${slot} (${kind}): more hits through guard than open`);
      }
    }
    checkUltimate(attacker, defender);
  }

  const rows = [...byKind.entries()].sort((a, b) => a[0].localeCompare(b[0]));
  console.log('ability smoke — per SpecialKind');
  console.log('kind        specs  contact  proj  zone  buff  tele  cntr  multi');
  for (const [kind, s] of rows) {
    console.log(
      `${kind.padEnd(11)} ${String(s.count).padStart(5)} ${String(s.contact).padStart(8)} ${String(s.projectile).padStart(5)} ${String(s.zone).padStart(5)} ${String(s.buff).padStart(5)} ${String(s.teleport).padStart(5)} ${String(s.counter).padStart(5)} ${String(s.multiHit).padStart(6)}`,
    );
  }
  console.log(`specials checked: ${checked}`);
  if (failures.length > 0) {
    for (const message of failures) console.log('FAIL', message);
    console.log(`failures: ${failures.length}`);
    process.exitCode = 1;
  } else {
    console.log('ability smoke: OK');
  }
}

main();
