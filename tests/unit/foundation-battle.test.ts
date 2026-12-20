import { afterAll, describe, expect, it } from 'vitest';
import { Battle } from '../../src/combat/Battle';
import { EventBus, type HitEvent } from '../../src/core/Events';
import { FIGHT } from '../../src/core/constants';
import { BTN, InputManager, type InputFrame, type InputSource, type RawInput } from '../../src/input/InputFrame';
import { AdaptiveAI } from '../../src/ai/AdaptiveAI';
import { ALL_FIGHTER_SPECS, loadFighterDefinition } from '../../src/fighters/roster';
import type { FighterDefinition } from '../../src/fighters/types';

/**
 * Whole-roster battle integration.
 *
 * These tests drive the real `Battle` at the fixed 60 Hz step with scripted or
 * AI inputs and assert *emergent* combat facts that the data tests cannot see:
 * a move can whiff, a special can be refused on meter, a form can expire. They
 * intentionally avoid the renderer, audio and physics layers.
 */

const empty: InputFrame = { held: 0, pressed: 0, dirX: 0, dirY: 0 };

function hold(bits: number): InputFrame {
  return {
    held: bits,
    pressed: 0,
    dirX: bits & BTN.Right ? 1 : bits & BTN.Left ? -1 : 0,
    dirY: bits & BTN.Down ? 1 : bits & BTN.Up ? -1 : 0,
  };
}

function press(bits: number, held = 0): InputFrame {
  const frame = hold(held | bits);
  return { ...frame, pressed: bits };
}

function runIntro(battle: Battle): void {
  for (let i = 0; i < FIGHT.introTicks + 10 && battle.phase === 'intro'; i++) battle.update(empty, empty);
}

const definitions = new Map<string, FighterDefinition>();

async function def(id: string): Promise<FighterDefinition> {
  const cached = definitions.get(id);
  if (cached) return cached;
  const loaded = await loadFighterDefinition(id);
  definitions.set(id, loaded);
  return loaded;
}

async function allDefinitions(): Promise<FighterDefinition[]> {
  const out: FighterDefinition[] = [];
  for (const spec of ALL_FIGHTER_SPECS) out.push(await def(spec.id));
  return out;
}

/** Places both fighters point-blank and facing each other. */
function faceOff(battle: Battle, gap = 1.15): void {
  const [a, b] = battle.fighters;
  a.x = 0;
  b.x = gap;
  a.facing = 1;
  b.facing = -1;
}

interface HitLog {
  total: number;
  perAttacker: [number, number];
  damage: [number, number];
  /** Highest single hit on each side; guards against "damage from nowhere". */
  maxHit: number;
}

function listenHits(bus: EventBus): HitLog {
  const log: HitLog = { total: 0, perAttacker: [0, 0], damage: [0, 0], maxHit: 0 };
  bus.on('hit', (event: HitEvent) => {
    const side = event.attackerSide === 'left' ? 0 : 1;
    log.total++;
    log.perAttacker[side]++;
    log.damage[side] += event.damage;
    log.maxHit = Math.max(log.maxHit, event.damage);
  });
  return log;
}

function assertFinite(battle: Battle, label: string): void {
  for (const f of battle.fighters) {
    expect(Number.isFinite(f.x), `${label} ${f.definition.id} x`).toBe(true);
    expect(Number.isFinite(f.y), `${label} ${f.definition.id} y`).toBe(true);
    expect(Number.isFinite(f.vx), `${label} ${f.definition.id} vx`).toBe(true);
    expect(Number.isFinite(f.vy), `${label} ${f.definition.id} vy`).toBe(true);
    expect(Number.isFinite(f.health), `${label} ${f.definition.id} health`).toBe(true);
    expect(Number.isFinite(f.meter), `${label} ${f.definition.id} meter`).toBe(true);
    expect(Number.isFinite(f.guard), `${label} ${f.definition.id} guard`).toBe(true);
    const snap = f.snapshot();
    for (const [key, value] of Object.entries(snap)) {
      if (typeof value === 'number') expect(Number.isFinite(value), `${label} ${f.definition.id} snapshot.${key}`).toBe(true);
    }
  }
  expect(Number.isFinite(battle.roundTimerTicks), `${label} roundTimer`).toBe(true);
}

/* -------------------------------------------------------------------------- */
/* Point-blank offense for every fighter                                      */
/* -------------------------------------------------------------------------- */

describe('every fighter can hit the opponent', () => {
  it('lands light, heavy and a metered special point-blank and deals damage', { timeout: 180_000 }, async () => {
    const all = await allDefinitions();
    const misses: string[] = [];

    for (const attacker of all) {
      // Mirror the same fighter so stats, reach and archetype never bias the
      // result; the defender only stands in neutral.
      const cases: Array<{ label: string; button: number; prep: number }> = [
        { label: 'light', button: BTN.Light, prep: 0 },
        { label: 'heavy', button: BTN.Heavy, prep: 0 },
        { label: 'special1', button: BTN.Special1, prep: 0 },
        { label: 'special2', button: BTN.Special2, prep: 0 },
        { label: 'special3', button: BTN.Special3, prep: 0 },
        { label: 'special4', button: BTN.Special4, prep: 0 },
      ];

      for (const item of cases) {
        const scratch = new Battle(new EventBus(), { seed: 4040 });
        scratch.startMatch(attacker, attacker, { formLevels: [0, 0] });
        runIntro(scratch);
        expect(scratch.phase, `${attacker.id} intro`).toBe('fight');
        faceOff(scratch);
        const attackerSim = scratch.fighters[0];
        const defenderSim = scratch.fighters[1];
        attackerSim.meter = FIGHT.maxMeter;
          // Inflate defender health so a point-blank string can never end the
        // round before the hit resolves; the assertion is about contact, not KO.
        defenderSim.health = defenderSim.maxHealth * 8;
        const before = defenderSim.health;
        let contact = 0;
        scratch.eventBus.on('hit', (event: HitEvent) => {
          if (event.attackerSide === 'left') contact++;
        });

        const ticks = item.button === BTN.Light ? 40 : 90;
        for (let i = 0; i < ticks; i++) {
          const frame = i === 0 ? press(item.button, item.prep) : empty;
          scratch.update(frame, empty);
          for (const f of scratch.fighters) {
            if (!Number.isFinite(f.x) || !Number.isFinite(f.y) || !Number.isFinite(f.health)) {
              misses.push(`${attacker.id}/${item.label} non-finite at tick ${i}`);
            }
          }
        }
        const dealt = before - defenderSim.health;

        if (dealt <= 0 || contact === 0) {
          misses.push(`${attacker.id}/${item.label} dealt=${dealt} hits=${contact} state=${attackerSim.state}`);
        }
      }
    }

    expect(misses).toEqual([]);
  });

  it('refuses every special when the meter is empty', { timeout: 60_000 }, async () => {
    const all = await allDefinitions();
    for (const attacker of all) {
      for (const button of [BTN.Special1, BTN.Special2, BTN.Special3, BTN.Special4]) {
        const battle = new Battle(new EventBus(), { seed: 77 });
        battle.startMatch(attacker, attacker, { formLevels: [0, 0] });
        runIntro(battle);
        faceOff(battle);
        battle.fighters[0].meter = 0;
        const superBefore = battle.fighters[1].health;
        for (let i = 0; i < 20; i++) battle.update(i === 0 ? press(button) : empty, empty);
        expect(battle.fighters[1].health, `${attacker.id} meterless special`).toBe(superBefore);
        expect(battle.fighters[0].meter).toBe(0);
      }
    }
  });

  it('spends exactly the move cost when a special activates', { timeout: 60_000 }, async () => {
    const all = await allDefinitions();
    for (const attacker of all) {
      const battle = new Battle(new EventBus(), { seed: 91 });
      battle.startMatch(attacker, attacker, { formLevels: [0, 0] });
      runIntro(battle);
      faceOff(battle, 6);
      const sim = battle.fighters[0];
      sim.meter = FIGHT.maxMeter;
      battle.update(press(BTN.Special1), empty);
      const move = attacker.moves.get(attacker.specials[0])!;
      const expected = Math.max(0, Math.round(move.cost));
      // startMove deducts the cost on the same tick the swing begins.
      expect(sim.meter, `${attacker.id} ${move.id} meter after start`).toBe(FIGHT.maxMeter - expected);
      expect(sim.move?.id).toBe(move.id);
      expect(sim.state).toBe('attack');
    }
  });

  it('runs each fighter ultimate end-to-end, deals damage and locks the meter', { timeout: 60_000 }, async () => {
    const all = await allDefinitions();
    const failures: string[] = [];
    for (const attacker of all) {
      const battle = new Battle(new EventBus(), { seed: 31 });
      battle.startMatch(attacker, attacker, { formLevels: [0, 0] });
      runIntro(battle);
      const defender = battle.fighters[1];
      const before = defender.health;
      battle.forceUltimate(0);
      if (!battle.cinematic) {
        failures.push(`${attacker.id}: cinematic did not start`);
        continue;
      }
      let ticks = 0;
      while (battle.cinematic && ticks < 1200) {
        battle.update(empty, empty);
        ticks++;
      }
      if (battle.cinematic) {
        failures.push(`${attacker.id}: cinematic stalled after ${ticks} ticks`);
        continue;
      }
      const sim = battle.fighters[0];
      if (defender.health >= before) failures.push(`${attacker.id}: ultimate dealt no damage`);
      if (sim.meter !== 0) failures.push(`${attacker.id}: ultimate meter ${sim.meter} not spent`);
      if (sim.ultimateCooldown < FIGHT.ultimateCooldown - ticks) failures.push(`${attacker.id}: ultimate cooldown not set`);
      // Cinematics are strictly tick-bounded (480-660 ticks by construction).
      if (ticks > 660) failures.push(`${attacker.id}: cinematic ran ${ticks} ticks`);
      assertFinite(battle, `${attacker.id} ultimate`);
    }
    expect(failures).toEqual([]);
  });
});

/* -------------------------------------------------------------------------- */
/* Forms                                                                      */
/* -------------------------------------------------------------------------- */

describe('every fighter can transform with formLevels and expires', () => {
  it('activates the requested form, upgrades its special and returns to base', { timeout: 90_000 }, async () => {
    const all = await allDefinitions();
    const failures: string[] = [];

    for (const definition of all) {
      const forms = definition.forms ?? [];
      expect(forms.length, `${definition.id} forms`).toBeGreaterThanOrEqual(1);
      const wanted = forms.length;

      const bus = new EventBus();
      const battle = new Battle(bus, { seed: 5150 });
      battle.startMatch(definition, definition, { formLevels: [wanted, 0] });
      runIntro(battle);
      const sim = battle.fighters[0];
      const opponent = battle.fighters[1];
      sim.meter = FIGHT.maxMeter;
      opponent.health = opponent.maxHealth * 20;

      const base = {
        speed: sim.speedMultiplier,
        damage: sim.damageMultiplier,
        specials: definition.specials.map((_, index) => sim.formSpecial(index)?.name ?? ''),
      };

      expect(sim.availableForms, `${definition.id} availableForms`).toBe(wanted);
      expect(sim.canTransform, `${definition.id} canTransform`).toBe(true);
      battle.update(press(BTN.Transform), empty);
      expect(sim.state, `${definition.id} transform state`).toBe('transform');
      expect(sim.meter, `${definition.id} transform cost`).toBe(FIGHT.maxMeter - FIGHT.transformCost);

      // Transform animation is 64 ticks (FighterSim).
      for (let i = 0; i < 70 && !sim.transformed; i++) battle.update(empty, empty);
      expect(sim.transformed, `${definition.id} transformed`).toBe(true);

      const form = sim.form;
      if (!form) {
        failures.push(`${definition.id}: form null after transform`);
        continue;
      }
      expect(form.name).toBe(forms[0].name);
      expect(sim.damageMultiplier).toBeCloseTo(definition.stats.damageMultiplier * form.damageMultiplier, 5);
      expect(sim.speedMultiplier).toBeCloseTo(form.speedMultiplier, 5);
      expect(sim.defenseMultiplier).toBeCloseTo(form.defenseMultiplier, 5);
      expect(sim.transformTicks).toBeGreaterThan(0);
      expect(sim.transformTicks).toBeLessThanOrEqual(form.duration);
      expect(sim.transformStacks).toBe(1);

      // Upgraded special panel: either a new name or the same move (base copy).
      const upgradedIndex = form.upgradeSpecialIndex;
      if (upgradedIndex !== undefined && form.upgradedSpecialName) {
        const upgraded = sim.formSpecial(upgradedIndex);
        expect(upgraded?.name, `${definition.id} upgraded special`).toBe(form.upgradedSpecialName);
        const baseMove = definition.moves.get(definition.specials[upgradedIndex])!;
        const baseDamage = baseMove.hits.reduce((n, h) => n + h.damage, 0);
        const upgradedDamage = upgraded!.hits.reduce((n, h) => n + h.damage, 0);
        expect(upgradedDamage).toBeGreaterThanOrEqual(baseDamage);
      }

      // Expiry: tick exactly past the remaining duration.
      const remaining = sim.transformTicks;
      let elapsed = 0;
      while (sim.transformed && elapsed <= remaining + 5) {
        battle.update(empty, empty);
        elapsed++;
      }
      if (sim.transformed) {
        failures.push(`${definition.id}: form did not expire within ${remaining + 5} ticks`);
        continue;
      }
      expect(sim.formIndex).toBe(0);
      expect(sim.form).toBeNull();
      expect(sim.damageMultiplier).toBeCloseTo(base.damage, 5);
      expect(sim.speedMultiplier).toBeCloseTo(base.speed, 5);
      const restored = definition.specials.map((_, index) => sim.formSpecial(index)?.name ?? '');
      expect(restored).toEqual(base.specials);
      assertFinite(battle, `${definition.id} form`);
    }

    expect(failures).toEqual([]);
  });

  it('does not transform without form levels or with an empty meter', { timeout: 30_000 }, async () => {
    const all = await allDefinitions();
    for (const definition of all) {
      const noForms = new Battle(new EventBus(), { seed: 1 });
      noForms.startMatch(definition, definition, { formLevels: [0, 0] });
      runIntro(noForms);
      noForms.fighters[0].meter = FIGHT.maxMeter;
      expect(noForms.fighters[0].canTransform, `${definition.id} gated`).toBe(false);
      noForms.update(press(BTN.Transform), empty);
      expect(noForms.fighters[0].state, `${definition.id} no form state`).not.toBe('transform');
      expect(noForms.fighters[0].transformed).toBe(false);

      const noMeter = new Battle(new EventBus(), { seed: 2 });
      noMeter.startMatch(definition, definition, { formLevels: [1, 0] });
      runIntro(noMeter);
      noMeter.fighters[0].meter = FIGHT.transformCost - 1;
      expect(noMeter.fighters[0].canTransform, `${definition.id} meter gate`).toBe(false);
      noMeter.update(press(BTN.Transform), empty);
      expect(noMeter.fighters[0].state).not.toBe('transform');
      expect(noMeter.fighters[0].meter).toBe(FIGHT.transformCost - 1);
    }
  });
});

/* -------------------------------------------------------------------------- */
/* AI roster matches                                                          */
/* -------------------------------------------------------------------------- */

/** Wraps AdaptiveAI in the InputSource contract the InputManager expects. */
class AIAdapter implements InputSource {
  readonly kind = 'ai' as const;
  readonly label: string;
  constructor(private readonly ai: AdaptiveAI, private readonly battle: Battle) {
    this.label = `CPU ${ai.profile.label}`;
  }
  sample(): RawInput {
    return this.ai.tick(this.battle);
  }
  dispose(): void {
    this.ai.reset();
  }
}

const IDLE: InputSource = {
  kind: 'replay',
  label: 'idle',
  sample: () => ({ held: 0, latch: 0, dirX: 0, dirY: 0 }),
  dispose: () => {},
};

function runAiScenario(
  a: FighterDefinition,
  b: FighterDefinition,
  difficulty: 'rookie' | 'standard' | 'ace' | 'limit',
  p2Ai: boolean,
  seed: number,
  ticks = 1800,
) {
  const bus = new EventBus();
  const battle = new Battle(bus, { seed });
  battle.startMatch(a, b, { seed });
  const p1 = new AIAdapter(new AdaptiveAI(0, difficulty, seed + 1), battle);
  const p2 = p2Ai ? new AIAdapter(new AdaptiveAI(1, difficulty, seed + 2), battle) : IDLE;
  const inputs = new InputManager();
  const hits = listenHits(bus);
  let nanTick = -1;
  const attacks: [number, number] = [0, 0];
  const started: [string[], string[]] = [[], []];
  let transforms = 0;
  bus.on('transform', () => { transforms++; });
  // The CPU must obey the same edge rules as a human: a press bit can only be
  // set on a tick where the button was not already held on the previous tick.
  let illegalEdges = 0;
  const prevHeld: [number, number] = [0, 0];
  for (let i = 0; i < ticks; i++) {
    const f1 = inputs.makeFrame(p1);
    const f2 = inputs.makeFrame(p2);
    [f1, f2].forEach((frame, side) => {
      if (frame.pressed & prevHeld[side] & ~(BTN.Left | BTN.Right | BTN.Down | BTN.Up)) illegalEdges++;
      prevHeld[side] = frame.held;
    });
    battle.update(f1, f2, true);
    // stateTicks resets to 0 on startMove/startSpecial, so a zero is a fresh swing.
    battle.fighters.forEach((f, side) => {
      if (f.state === 'attack' && f.move && f.stateTicks <= 1) {
        attacks[side]++;
        if (!started[side].includes(f.move.id)) started[side].push(f.move.id);
      }
    });
    if (nanTick < 0) {
      for (const f of battle.fighters) {
        if (!Number.isFinite(f.x) || !Number.isFinite(f.y) || !Number.isFinite(f.health) || !Number.isFinite(f.meter) || !Number.isFinite(f.vx)) {
          nanTick = i;
        }
      }
      if (!Number.isFinite(battle.roundTimerTicks)) nanTick = i;
    }
  }
  return { battle, hits, nanTick, transforms, attacks, started, illegalEdges };
}

describe('AI roster matches', () => {
  it('AI-vs-idle runs 1800 ticks, keeps finite state and lands hits', { timeout: 60_000 }, async () => {
    const cases: Array<[string, string, 'rookie' | 'standard' | 'ace' | 'limit']> = [
      ['goku', 'vegeta', 'standard'],
      ['ichigo', 'aizen', 'ace'],
      ['yamamoto', 'kenpachi', 'rookie'],
      ['naruto', 'sasuke', 'limit'],
    ];
    for (const [aId, bId, difficulty] of cases) {
      const a = await def(aId);
      const b = await def(bId);
      const result = runAiScenario(a, b, difficulty, false, 2024);
      const label = `${aId}-vs-idle-${difficulty}`;
      expect(result.nanTick, `${label} NaN tick`).toBe(-1);
      assertFinite(result.battle, label);
      expect(result.hits.total, `${label} hits`).toBeGreaterThan(0);
      expect(result.hits.perAttacker[0], `${label} AI damage`).toBeGreaterThan(0);
      expect(result.illegalEdges, `${label} illegal press edges`).toBe(0);
      expect(result.battle.fighters[1].health, `${label} idle fighter took damage`).toBeLessThan(b.stats.maxHealth);
      // The idle fighter never acts: it must never land a hit.
      expect(result.hits.perAttacker[1], `${label} idle landed hits`).toBe(0);
      // Battle must keep advancing phase bookkeeping.
      expect(result.battle.tick).toBe(1800);
      expect(['intro', 'fight', 'roundEnd', 'matchEnd']).toContain(result.battle.phase);
    }
  });

  it('AI-vs-AI runs 1800 ticks with finite state and real exchanges', { timeout: 60_000 }, async () => {
    const cases: Array<[string, string, 'rookie' | 'standard' | 'ace' | 'limit']> = [
      ['jotaro', 'dio', 'standard'],
      ['luffy', 'zoro', 'ace'],
      ['ichigo', 'aizen', 'ace'],
    ];
    for (const [aId, bId, difficulty] of cases) {
      const a = await def(aId);
      const b = await def(bId);
      const result = runAiScenario(a, b, difficulty, true, 909);
      const label = `${aId}-vs-${bId}-${difficulty}`;
      expect(result.nanTick, `${label} NaN tick`).toBe(-1);
      assertFinite(result.battle, label);
      expect(result.hits.total, `${label} hits`).toBeGreaterThan(0);
      // Both CPUs must actually attack; whiffed swings are reported separately
      // because the AI's spacing layer deliberately plays footsies.
      expect(result.attacks[0], `${label} left attack starts`).toBeGreaterThan(0);
      expect(result.attacks[1], `${label} right attack starts`).toBeGreaterThan(0);
      expect(result.hits.perAttacker[0] + result.hits.perAttacker[1], `${label} directional hits`).toBeGreaterThan(0);
      expect(result.started[0].length + result.started[1].length, `${label} move variety`).toBeGreaterThanOrEqual(1);
      expect(result.illegalEdges, `${label} illegal press edges`).toBe(0);
      // Health can only drop by resolved hits, never below zero.
      for (const f of result.battle.fighters) {
        expect(f.health).toBeGreaterThanOrEqual(0);
        expect(f.health).toBeLessThanOrEqual(f.maxHealth);
      }
      if (result.battle.phase === 'matchEnd') {
        // A matchEnd must be decisive bookkeeping, not a stuck state.
        expect(result.battle.matchWinner === 0 || result.battle.matchWinner === 1 || result.battle.matchWinner === null).toBe(true);
        if (result.battle.matchWinner !== null) {
          expect(result.battle.fighters[result.battle.matchWinner].roundsWon).toBeGreaterThanOrEqual(FIGHT.roundsToWin);
        }
      }
    }
  });

  it('completes a full match to matchEnd from a forced round win', { timeout: 30_000 }, async () => {
    const a = await def('goku');
    const b = await def('vegeta');
    const battle = new Battle(new EventBus(), { seed: 13 });
    battle.startMatch(a, b, { seed: 13 });
    runIntro(battle);
    battle.forceWin(0);
    for (let i = 0; i < FIGHT.roundEndTicks + FIGHT.introTicks + 20; i++) battle.update(empty, empty);
    expect(battle.round, 'round advanced').toBe(2);
    expect(battle.fighters[0].roundsWon).toBe(1);
    runIntro(battle);
    battle.forceWin(0);
    for (let i = 0; i < FIGHT.roundEndTicks + 10; i++) battle.update(empty, empty);
    expect(battle.phase).toBe('matchEnd');
    expect(battle.matchWinner).toBe(0);
    expect(battle.fighters[1].roundsWon).toBe(0);
    // matchEnd is terminal until a rematch.
    const snapshot = battle.fighters[0].snapshot();
    for (let i = 0; i < 30; i++) battle.update(press(BTN.Light), hold(BTN.Right));
    expect(battle.phase).toBe('matchEnd');
    expect(battle.fighters[0].snapshot()).toEqual(snapshot);
    battle.rematch();
    expect(battle.phase).toBe('intro');
    expect(battle.round).toBe(1);
    expect(battle.fighters[0].roundsWon).toBe(0);
    expect(battle.fighters[1].roundsWon).toBe(0);
  });
});

/* -------------------------------------------------------------------------- */
/* Deterministic replay                                                       */
/* -------------------------------------------------------------------------- */

type ScriptedInputs = [InputFrame[], InputFrame[]];

function scriptedInputs(seed: number, ticks: number): ScriptedInputs {
  let state = seed >>> 0 || 1;
  const next = (): number => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state;
  };
  const buttons = [BTN.Light, BTN.Heavy, BTN.Special1, BTN.Special2, BTN.Special3, BTN.Dash, BTN.Up, BTN.Block, BTN.Transform, BTN.Down];
  const p1: InputFrame[] = [];
  const p2: InputFrame[] = [];
  for (let i = 0; i < ticks; i++) {
    const r = next();
    if (i < 70) {
      p1.push(hold(BTN.Right));
      p2.push(i % 20 < 10 ? hold(BTN.Left) : empty);
      continue;
    }
    const button = buttons[r % buttons.length];
    const prep = r % 5 === 0 ? BTN.Right : r % 7 === 0 ? BTN.Down : 0;
    p1.push(r % 3 === 0 ? press(button, prep) : r % 11 === 0 ? hold(prep || BTN.Right) : empty);
    p2.push(r % 4 === 0 ? press(buttons[(r >> 5) % buttons.length], BTN.Left) : r % 6 === 0 ? hold(BTN.Block) : empty);
  }
  return [p1, p2];
}

function replayLog(a: FighterDefinition, b: FighterDefinition, seed: number, inputs: ScriptedInputs): string[] {
  // Event logs only (no listeners on the high-frequency 'vfx'/'sfx' channels):
  // each line is a deterministic fingerprint of the contact sequence.
  const bus = new EventBus();
  const battle = new Battle(bus, { seed });
  battle.startMatch(a, b, { seed });
  const log: string[] = [];
  // Event logs double as the replay fingerprint: timing, damage and guard.
  bus.on('hit', (e: HitEvent) => { log.push(`hit:${e.attackerSide}:${e.damage}:${e.combo}`); });
  bus.on('block', (e: HitEvent) => { log.push(`block:${e.attackerSide}:${e.damage}:${e.guard}`); });
  bus.on('parry', (e: HitEvent) => { log.push(`parry:${e.attackerSide}`); });
  bus.on('roundEnd', (e) => { log.push(`roundEnd:${e.winner}:${e.reason}`); });
  bus.on('transform', (e) => { log.push(`transform:${e.side}`); });
  const [p1, p2] = inputs;
  for (let i = 0; i < p1.length; i++) {
    battle.update(p1[i], p2[i]);
    if (i % 60 === 0 || i === p1.length - 1) {
      log.push(
        `t${i}:${battle.phase}:${battle.round}:${battle.roundTimerTicks}:${battle.fighters.map((f) => JSON.stringify(f.snapshot())).join('|')}`,
      );
    }
  }
  return log;
}

/** Replays a fixed pair of AI sources through the same fingerprint format. */
function aiReplayLog(a: FighterDefinition, b: FighterDefinition, seed: number, ticks: number): string[] {
  const result = runAiScenario(a, b, 'ace', true, seed, ticks);
  const log: string[] = [];
  result.battle.fighters.forEach((f) => log.push(JSON.stringify(f.snapshot())));
  log.push(`hits:${result.hits.total}/${result.hits.perAttacker[0]}/${result.hits.perAttacker[1]}`);
  log.push(`attacks:${result.attacks[0]}/${result.attacks[1]}`);
  log.push(`moves:${result.started[0].join(',')}|${result.started[1].join(',')}`);
  log.push(`phase:${result.battle.phase}/${result.battle.round}/${result.battle.roundTimerTicks}`);
  return log;
}

describe('deterministic replay', () => {
  it('produces identical snapshots and event logs for the same seed and inputs', { timeout: 30_000 }, async () => {
    const pairs: Array<[string, string]> = [
      ['goku', 'vegeta'],
      ['ichigo', 'aizen'],
      ['jotaro', 'dio'],
    ];
    const inputs = scriptedInputs(0x5eed, 900);
    for (const [aId, bId] of pairs) {
      const a = await def(aId);
      const b = await def(bId);
      const first = replayLog(a, b, 2468, inputs);
      const second = replayLog(a, b, 2468, inputs);
      expect(second, `${aId}/${bId}`).toEqual(first);
      expect(first.some((line) => line.startsWith('t'))).toBe(true);
    }
  });

  it('replays an AI-vs-AI match bit-identically for the same AI seeds', { timeout: 30_000 }, async () => {
    for (const [aId, bId] of [['goku', 'vegeta'], ['ichigo', 'aizen']] as Array<[string, string]>) {
      const a = await def(aId);
      const b = await def(bId);
      const first = aiReplayLog(a, b, 777, 1800);
      const second = aiReplayLog(a, b, 777, 1800);
      expect(second, `${aId}/${bId} AI replay`).toEqual(first);
      expect(first[first.length - 1]).toMatch(/^phase:/);
    }
  });

  it('keeps inputs authoritative: the same script beats any seed', { timeout: 30_000 }, async () => {
    // Observed foundation behaviour: the roster battle simulation is fully
    // input-driven. Nothing in FighterSim/Battle/AbilitySystem branches on
    // the match Rng (it is consumed by VFX/audio emitters only), so two
    // different seeds must replay a scripted match identically. If a future
    // change makes simulation RNG-dependent, this test fails loudly and the
    // replay format must start recording the seed fork.
    const a = await def('luffy');
    const b = await def('zoro');
    const inputs = scriptedInputs(0xabcd, 900);
    const one = replayLog(a, b, 1, inputs);
    const two = replayLog(a, b, 2, inputs);
    expect(two).toEqual(one);
    // And the script must produce a real match, not two idle fighters.
    expect(one.some((line) => line.startsWith('hit:') || line.startsWith('block:'))).toBe(true);
  });
});

afterAll(() => {
  definitions.clear();
});
