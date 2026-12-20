import { beforeEach, describe, expect, it } from 'vitest';
import { EventBus } from '../../src/core/Events';
import { Battle } from '../../src/combat/Battle';
import { RYUJIN } from '../../src/fighters/Ryujin';
import { SHIRO } from '../../src/fighters/Shiro';
import { buildRosterFighter } from '../../src/fighters/roster/Factory';
import { GOKU } from '../../src/fighters/roster/universes/dragonball.goku';
import { getFighterSpec } from '../../src/fighters/roster';
import type { InputFrame } from '../../src/input/InputFrame';
import { BTN } from '../../src/input/InputFrame';
import { FIGHT } from '../../src/core/constants';

const empty: InputFrame = { held: 0, pressed: 0, dirX: 0, dirY: 0 };
const hold = (bits: number): InputFrame => ({ held: bits, pressed: 0, dirX: bits & BTN.Right ? 1 : bits & BTN.Left ? -1 : 0, dirY: 0 });
const press = (bits: number, held = 0): InputFrame => ({ held: held | bits, pressed: bits, dirX: held & BTN.Right ? 1 : 0, dirY: 0 });

function runIntro(battle: Battle): void {
  for (let i = 0; i < 110; i++) battle.update(empty, empty);
}

function simulate(battle: Battle, p1: InputFrame[], p2: InputFrame[]): void {
  const ticks = Math.max(p1.length, p2.length);
  for (let i = 0; i < ticks; i++) {
    battle.update(p1[i] ?? empty, p2[i] ?? empty);
  }
}

describe('Battle integration', () => {
  let battle: Battle;

  beforeEach(() => {
    battle = new Battle(new EventBus(), { seed: 4242 });
    battle.startMatch(RYUJIN, SHIRO);
    runIntro(battle);
  });

  it('leaves intro and starts round one', () => {
    expect(battle.phase).toBe('fight');
    expect(battle.round).toBe(1);
    expect(battle.fighters[0].health).toBe(RYUJIN.stats.maxHealth);
    expect(battle.fighters[1].health).toBe(SHIRO.stats.maxHealth);
  });

  it('lands a light attack after closing the gap', () => {
    const p1: InputFrame[] = [];
    const p2: InputFrame[] = [];
    for (let i = 0; i < 100; i++) {
      p1.push(hold(BTN.Right));
      p2.push(empty);
    }
    p1.push(press(BTN.Light));
    for (let i = 0; i < 40; i++) {
      p1.push(empty);
      p2.push(empty);
    }
    simulate(battle, p1, p2);
    expect(battle.fighters[1].health).toBeLessThan(SHIRO.stats.maxHealth);
    expect(battle.fighters[0].comboHits).toBeGreaterThanOrEqual(1);
  });

  it('blocks a light attack when holding guard', () => {
    const p1: InputFrame[] = [];
    const p2: InputFrame[] = [];
    for (let i = 0; i < 100; i++) {
      p1.push(hold(BTN.Right));
      p2.push(hold(BTN.Block));
    }
    p1.push(press(BTN.Light));
    for (let i = 0; i < 35; i++) {
      p1.push(empty);
      p2.push(hold(BTN.Block));
    }
    simulate(battle, p1, p2);
    expect(battle.fighters[1].state).not.toBe('hitstun');
    expect(battle.fighters[1].health).toBe(SHIRO.stats.maxHealth);
  });

  it('respects meter costs for specials', () => {
    const fighter = battle.fighters[0];
    fighter.meter = 0;
    simulate(battle, [press(BTN.Special1)], [empty]);
    expect(fighter.move).toBeNull();
    fighter.meter = 100;
    simulate(battle, [press(BTN.Special1)], [empty]);
    expect(fighter.move?.id).toBe('solar_lance');
    expect(fighter.meter).toBe(75);
  });

  it('replays identically with the same seed and inputs', () => {
    const makeBattle = () => {
      const b = new Battle(new EventBus(), { seed: 998877 });
      b.startMatch(RYUJIN, SHIRO);
      runIntro(b);
      return b;
    };
    const a = makeBattle();
    const b = makeBattle();
    const script = (seed: number): [InputFrame[], InputFrame[]] => {
      let state = seed;
      const next = () => {
        state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
        return state;
      };
      const pa: InputFrame[] = [];
      const pb: InputFrame[] = [];
      for (let i = 0; i < 900; i++) {
        const r = next();
        if (i < 80) {
          pa.push(hold(BTN.Right));
          pb.push(hold(BTN.Left));
          continue;
        }
        const buttons = [BTN.Light, BTN.Heavy, BTN.Special1, BTN.Special2, BTN.Dash, BTN.Up, BTN.Block, BTN.Transform];
        const bit = buttons[r % buttons.length];
        pa.push(r % 17 === 0 ? press(bit, BTN.Right) : r % 7 === 0 ? hold(BTN.Right) : empty);
        pb.push(r % 13 === 0 ? press(buttons[(r >> 4) % buttons.length], BTN.Left) : r % 5 === 0 ? hold(BTN.Block) : empty);
      }
      return [pa, pb];
    };
    const [pa, pb] = script(77);
    simulate(a, pa, pb);
    simulate(b, pa, pb);
    expect(a.fighters[0].snapshot()).toEqual(b.fighters[0].snapshot());
    expect(a.fighters[1].snapshot()).toEqual(b.fighters[1].snapshot());
    expect(a.phase).toBe(b.phase);
    expect(a.roundTimerTicks).toBe(b.roundTimerTicks);
  });

  it('can trigger and finish a cinematic ultimate', () => {
    battle.fighters[0].meter = 100;
    battle.fighters[0].ultimateCooldown = 0;
    const before = battle.fighters[1].health;
    battle.update(press(BTN.Ultimate), empty);
    expect(battle.cinematic).not.toBeNull();
    for (let i = 0; i < 700 && battle.cinematic; i++) {
      battle.update(empty, empty);
    }
    expect(battle.cinematic).toBeNull();
    expect(battle.fighters[1].health).toBeLessThan(before);
    expect(battle.fighters[0].meter).toBe(0);
  });

  it('ends the round on a forced KO and advances the match', () => {
    battle.forceWin(0);
    expect(battle.phase).toBe('roundEnd');
    for (let i = 0; i < 250; i++) battle.update(empty, empty);
    expect(battle.round).toBe(2);
    expect(battle.fighters[0].roundsWon).toBe(1);
  });
});

/* -------------------------------------------------------------------------- */
/* Directional chain resolution (roster data, not the legacy handcrafted pair) */
/* -------------------------------------------------------------------------- */

const GOKU_DEF = buildRosterFighter(GOKU);
const VEGETA_DEF = buildRosterFighter(getFighterSpec('vegeta')!);
const GOKU_MOVES = GOKU_DEF.moves;

const holdDirs = (bits: number): InputFrame => ({
  held: bits,
  pressed: 0,
  dirX: bits & BTN.Right ? 1 : bits & BTN.Left ? -1 : 0,
  dirY: bits & BTN.Down ? 1 : bits & BTN.Up ? -1 : 0,
});

/** Press `bits` on the first tick while holding `held`, then keep holding for `ticks`. */
function pressTicks(bits: number, held: number, ticks: number): InputFrame[] {
  const frames: InputFrame[] = [];
  for (let i = 0; i < ticks; i++) {
    frames.push({ held: held | bits, pressed: i === 0 ? bits : 0, dirX: held & BTN.Right ? 1 : held & BTN.Left ? -1 : 0, dirY: held & BTN.Down ? 1 : 0 });
  }
  return frames;
}

interface ChainProbe {
  battle: Battle;
  firstMove: string;
  chainedTo: string[];
  finalState: string;
}

/**
 * Runs Goku's n3 (HEAVY) starter, then buffers `chainPress` during the chain
 * window with `held` direction — the exact input path a player uses for n3→n4.
 */
function probeHeavyCancel(held: number, chainPress: number): ChainProbe {
  const battle = new Battle(new EventBus(), { seed: 2024 });
  battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [0, 0] });
  runIntro(battle);
  const first = battle.fighters[0];
  // Keep the opponent far away so no hitstun/knockback perturbs the cancel window.
  battle.fighters[1].x = 3.2;
  battle.fighters[0].x = -3.2;
  const heavy = GOKU_MOVES.get('goku_n3')!;
  // simulateAttack compares the buffered press against the *current* moveTick, so
  // a press on the window's first tick resolves one tick late. Land it one tick
  // early — the same timing a human gets from mashing inside the window.
  const chainAt = heavy.chainWindow![0] - 1;
  const frames = pressTicks(BTN.Heavy, 0, 1);
  for (let i = 0; i < chainAt - 1; i++) frames.push(holdDirs(held));
  frames.push(...pressTicks(chainPress, held, 4));
  const chainedTo: string[] = [];
  let last = '';
  for (const frame of frames) {
    battle.update(frame, empty);
    const current = first.move?.id ?? '';
    if (current !== last && current) {
      chainedTo.push(current);
      last = current;
    }
  }
  const firstMove = chainedTo[0] ?? '';
  return { battle, firstMove, chainedTo, finalState: first.state };
}

describe('directional chain resolution', () => {
  it('prefers the directional variant but keeps the neutral fallback for n3', () => {
    const battle = new Battle(new EventBus(), { seed: 11 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [0, 0] });
    runIntro(battle);
    const sim = battle.fighters[0];
    const n3 = GOKU_MOVES.get('goku_n3')!;
    sim.startMove(n3, 'starter');

    // n3 only authors the forward launcher: no direction means no cancel at all.
    sim.held = 0;
    expect(sim.chainOptions(n3, 'heavy').map((m) => m.id)).toEqual([]);

    sim.held = BTN.Right; // facing the opponent → forward variant first
    expect(sim.chainOptions(n3, 'heavy').map((m) => m.id)).toEqual(['goku_n4']);

    sim.held = BTN.Left; // away from the opponent → variant refused
    expect(sim.chainOptions(n3, 'heavy').map((m) => m.id)).toEqual([]);

    // n1 authors neutral n2 *and* neutral n3: forward must not suppress them.
    const n1 = GOKU_MOVES.get('goku_n1')!;
    sim.held = BTN.Right;
    expect(sim.chainOptions(n1, 'light').map((m) => m.id)).toEqual(['goku_n2']);
  });

  it('routes n3 → n4 when the chain press holds forward (held direction)', () => {
    const probe = probeHeavyCancel(BTN.Right, BTN.Heavy);
    expect(probe.firstMove).toBe('goku_n3');
    expect(probe.chainedTo).toContain('goku_n4');
  });

  it('does not reach n4 without the forward direction held', () => {
    const neutral = probeHeavyCancel(0, BTN.Heavy);
    expect(neutral.firstMove).toBe('goku_n3');
    expect(neutral.chainedTo).not.toContain('goku_n4');

    const backward = probeHeavyCancel(BTN.Left, BTN.Heavy);
    expect(backward.chainedTo).not.toContain('goku_n4');
  });

  it('keeps the light chain n0 → n1 → n2 reachable while walking forward', () => {
    const battle = new Battle(new EventBus(), { seed: 77 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [0, 0] });
    runIntro(battle);
    const sim = battle.fighters[0];
    battle.fighters[1].x = 3.2;
    sim.x = -3.2;
    const seen: string[] = [];
    const n1 = GOKU_MOVES.get('goku_n1')!;
    const n2 = GOKU_MOVES.get('goku_n2')!;
    // Hold forward the whole string: the neutral light chain must still resolve.
    // Each press lands one tick before the window opens because the cancel is
    // evaluated against the current moveTick (see simulateAttack ordering).
    const frames = pressTicks(BTN.Light, BTN.Right, 1);
    for (let i = 0; i < n1.chainWindow![0] - 1; i++) frames.push(holdDirs(BTN.Right));
    frames.push(...pressTicks(BTN.Light, BTN.Right, 1));
    for (let i = 0; i < n2.chainWindow![0] - 1; i++) frames.push(holdDirs(BTN.Right));
    frames.push(...pressTicks(BTN.Light, BTN.Right, 1));
    for (let i = 0; i < 8; i++) frames.push(holdDirs(BTN.Right));
    let last = '';
    for (const frame of frames) {
      battle.update(frame, empty);
      const current = sim.move?.id ?? '';
      if (current && current !== last) seen.push(current);
      last = current;
    }
    expect(seen).toEqual(['goku_n0', 'goku_n1', 'goku_n2']);
  });

  it('drops an unresolvable chain press so it cannot leak into recovery', () => {
    const battle = new Battle(new EventBus(), { seed: 88 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [0, 0] });
    runIntro(battle);
    const sim = battle.fighters[0];
    battle.fighters[1].x = 3.2;
    sim.x = -3.2;
    const n3 = GOKU_MOVES.get('goku_n3')!;
    const frames = pressTicks(BTN.Heavy, 0, 1);
    for (let i = 0; i < n3.chainWindow![0] - 1; i++) frames.push(empty);
    // Light during a heavy window resolves no light variant — it must be eaten.
    frames.push(...pressTicks(BTN.Light, 0, 1));
    for (let i = 0; i < n3.duration + 4; i++) frames.push(empty);
    const moves: string[] = [];
    for (const frame of frames) {
      battle.update(frame, empty);
      if (sim.move?.id) moves.push(sim.move.id);
    }
    expect(new Set(moves)).toEqual(new Set(['goku_n3']));
    expect(sim.state).not.toBe('attack');
  });

  it('treats a teleported-behind fighter as not holding forward', () => {
    const battle = new Battle(new EventBus(), { seed: 99 });
    battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [0, 0] });
    runIntro(battle);
    const sim = battle.fighters[0];
    sim.facing = -1;
    sim.held = BTN.Right; // holding away from the opponent
    expect(sim.facingForwardHeld).toBe(false);
    sim.held = BTN.Left;
    expect(sim.facingForwardHeld).toBe(true);
  });
});

/* -------------------------------------------------------------------------- */
/* Determinism regression over roster data + directional chains               */
/* -------------------------------------------------------------------------- */

describe('determinism (roster data, chains and forms)', () => {
  /** Ceiling of scripted events, so a run is reproducible independent of the engine RNG. */
  function rosterScript(seed: number): [InputFrame[], InputFrame[]] {
    let state = seed >>> 0;
    const next = () => {
      state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
      return state;
    };
    const buttons = [BTN.Light, BTN.Heavy, BTN.Special1, BTN.Special2, BTN.Dash, BTN.Up, BTN.Block, BTN.Transform, BTN.Charge];
    const dirs = [0, BTN.Right, BTN.Left, BTN.Down, BTN.Right | BTN.Down, BTN.Left | BTN.Down];
    const pa: InputFrame[] = [];
    const pb: InputFrame[] = [];
    for (let i = 0; i < 700; i++) {
      const r = next();
      const dir = dirs[r % dirs.length];
      const bit = buttons[(r >> 3) % buttons.length];
      // Sparse presses with a held direction exercise directional chain selection.
      const pressA = (r >> 7) % 4 === 0;
      pa.push({ held: dir | (pressA ? bit : 0), pressed: pressA ? bit : 0, dirX: dir & BTN.Right ? 1 : dir & BTN.Left ? -1 : 0, dirY: dir & BTN.Down ? 1 : 0 });
      const dirB = dirs[(r >> 11) % dirs.length];
      const bitB = buttons[(r >> 13) % buttons.length];
      const pressB = (r >> 17) % 4 === 0;
      pb.push({ held: dirB | (pressB ? bitB : 0), pressed: pressB ? bitB : 0, dirX: dirB & BTN.Right ? 1 : dirB & BTN.Left ? -1 : 0, dirY: dirB & BTN.Down ? 1 : 0 });
    }
    return [pa, pb];
  }

  function runRoster(seed: number): { a: Battle; log: string[] } {
    const bus = new EventBus();
    const log: string[] = [];
    bus.on('fighterEvent', (e) => {
      log.push(`fe:${e.side}:${e.type}:${e.moveId ?? ''}`);
    });
    bus.on('hit', (e) => {
      log.push(`hit:${e.attackerId}:${e.defenderId}:${e.damage}`);
    });
    bus.on('block', (e) => {
      log.push(`block:${e.defenderId}:${e.damage}`);
    });
    bus.on('vfx', (e) => {
      log.push(`vfx:${e.kind}:${Math.round(e.x * 1000)}:${Math.round(e.y * 1000)}`);
    });
    const a = new Battle(bus, { seed });
    a.startMatch(GOKU_DEF, VEGETA_DEF, { formLevels: [3, 2] });
    runIntro(a);
    // Fund both fighters so specials/forms are reachable and their paths are pinned.
    a.fighters[0].meter = FIGHT.maxMeter;
    a.fighters[1].meter = FIGHT.maxMeter;
    a.fighters[0].x = -1.2;
    a.fighters[1].x = 1.2;
    const [pa, pb] = rosterScript(seed);
    simulate(a, pa, pb);
    return { a, log };
  }

  it('produces an identical fighter state and event stream for the same seed', () => {
    const first = runRoster(0x51ee);
    const second = runRoster(0x51ee);
    expect(first.a.fighters[0].snapshot()).toEqual(second.a.fighters[0].snapshot());
    expect(first.a.fighters[1].snapshot()).toEqual(second.a.fighters[1].snapshot());
    expect(first.a.tick).toBe(second.a.tick);
    expect(first.a.roundTimerTicks).toBe(second.a.roundTimerTicks);
    expect(first.log).toEqual(second.log);
    expect(first.log.length).toBeGreaterThan(0);
  });

  it('runs the same scripted chain twice to the same n4 outcome', () => {
    const run = (): string[] => {
      const battle = new Battle(new EventBus(), { seed: 0x1234 });
      battle.startMatch(GOKU_DEF, SHIRO, { formLevels: [0, 0] });
      runIntro(battle);
      const sim = battle.fighters[0];
      battle.fighters[1].x = 3.2;
      sim.x = -3.2;
      const n3 = GOKU_MOVES.get('goku_n3')!;
      const frames = pressTicks(BTN.Heavy, 0, 1);
      for (let i = 0; i < n3.chainWindow![0] - 1; i++) frames.push(holdDirs(BTN.Right));
      frames.push(...pressTicks(BTN.Heavy, BTN.Right, 4));
      const trail: string[] = [];
      for (const frame of frames) {
        battle.update(frame, empty);
        if (sim.move) trail.push(`${sim.move.id}@${sim.moveTick}`);
      }
      return trail;
    };
    const a = run();
    const b = run();
    expect(a).toEqual(b);
    expect(a.some((entry) => entry.startsWith('goku_n4@'))).toBe(true);
  });
});


