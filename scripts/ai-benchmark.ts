/**
 * Headless AI benchmark: roster AI vs AI and AI vs idle dummy.
 *
 * Run (from the repo root):
 *   node_modules/.bin/esbuild scripts/ai-benchmark.ts --bundle --platform=node \
 *     --format=esm --outfile=node_modules/.cache/ai-benchmark.mjs && \
 *     node node_modules/.cache/ai-benchmark.mjs
 *
 * Deterministic: fixed seeds, fixed 60 Hz stepping, no wall-clock reads.
 * Reports hits, damage, KOs and timeouts so roster pacing regressions are
 * visible without launching the game.
 */
import { Battle } from '../src/combat/Battle';
import { EventBus } from '../src/core/Events';
import { InputManager, type InputSource } from '../src/input/InputFrame';
import { AISource, type AIDifficulty } from '../src/ai/AdaptiveAI';
import { buildRosterFighter } from '../src/fighters/roster/Factory';
import { requireFighterSpec } from '../src/fighters/roster/index';
import type { FighterDefinition } from '../src/fighters/types';

const TICK_LIMIT = 60 * 320; // hard stop ~3 full rounds + slack

interface MatchStats {
  pair: string;
  scenario: string;
  hits: [number, number];
  damage: [number, number];
  parries: [number, number];
  roundsWon: [number, number];
  kos: [number, number];
  timeouts: number;
  rounds: number;
  fightTicks: number;
  avgLaneGap: number;
  maxLaneGap: number;
  avgDistance: number;
}

class IdleSource implements InputSource {
  readonly kind = 'ai' as const;
  readonly label = 'idle dummy';
  sample() {
    return { held: 0, latch: 0, dirX: 0, dirY: 0 };
  }
  connected() {
    return true;
  }
  dispose() {}
}

function definition(id: string): FighterDefinition {
  return buildRosterFighter(requireFighterSpec(id));
}

function runMatch(
  aId: string,
  bId: string,
  seed: number,
  difficulty: AIDifficulty,
  idleDummy: boolean,
): MatchStats {
  const bus = new EventBus();
  const battle = new Battle(bus, { seed });
  battle.startMatch(definition(aId), definition(bId), { seed });
  const inputs = new InputManager();
  const p1 = new AISource(battle, 0, difficulty, seed * 7 + 1);
  const p2 = idleDummy ? new IdleSource() : new AISource(battle, 1, difficulty, seed * 7 + 2);

  const hits: [number, number] = [0, 0];
  // Damage from 'hit' events is post-scaling and survives round resets,
  // unlike a final-health delta.
  const damage: [number, number] = [0, 0];
  const parries: [number, number] = [0, 0];
  let timeouts = 0;
  let kos: [number, number] = [0, 0];
  let fightTicks = 0;
  let laneGapSum = 0;
  let laneGapMax = 0;
  let distSum = 0;

  const sideOf = (attackerSide: 'left' | 'right'): 0 | 1 => (attackerSide === 'left' ? 0 : 1);
  const onHit = (e: { attackerSide: 'left' | 'right'; damage: number }) => {
    const i = sideOf(e.attackerSide);
    hits[i]++;
    damage[i] += e.damage;
  };
  const onBlock = (e: { attackerSide: 'left' | 'right'; damage: number }) => {
    damage[sideOf(e.attackerSide)] += e.damage;
  };
  const onParry = (e: { attackerSide: 'left' | 'right' }) => {
    // The parried ATTACKER is the one whose move got stopped.
    parries[sideOf(e.attackerSide)]++;
  };
  const onRoundEnd = (e: { winner: 0 | 1 | null; reason: string }) => {
    if (e.reason === 'timeout') timeouts++;
    if (e.reason === 'ko' && e.winner !== null) kos[e.winner]++;
  };
  const offHit = bus.on('hit', onHit);
  const offBlock = bus.on('block', onBlock);
  const offParry = bus.on('parry', onParry);
  const offRoundEnd = bus.on('roundEnd', onRoundEnd);

  for (let i = 0; i < TICK_LIMIT; i++) {
    const a = inputs.makeFrame(p1);
    const b = inputs.makeFrame(p2);
    battle.update(a, b, true);
    if (battle.phase === 'fight') {
      fightTicks++;
      const gap = Math.abs(battle.fighters[0].z - battle.fighters[1].z);
      laneGapSum += gap;
      if (gap > laneGapMax) laneGapMax = gap;
      distSum += Math.abs(battle.fighters[0].x - battle.fighters[1].x);
    }
    if (battle.phase === 'matchEnd') break;
  }

  const roundsWon: [number, number] = [battle.fighters[0].roundsWon, battle.fighters[1].roundsWon];
  damage[0] = Math.round(damage[0]);
  damage[1] = Math.round(damage[1]);

  offHit();
  offBlock();
  offParry();
  offRoundEnd();

  return {
    pair: `${aId} vs ${bId}`,
    scenario: idleDummy ? 'vs-idle' : 'vs-ai',
    hits,
    damage,
    parries,
    roundsWon,
    kos,
    timeouts,
    rounds: battle.round,
    fightTicks,
    avgLaneGap: fightTicks > 0 ? laneGapSum / fightTicks : 0,
    maxLaneGap: laneGapMax,
    avgDistance: fightTicks > 0 ? distSum / fightTicks : 0,
  };
}

function fmt(n: number): string {
  return Number.isInteger(n) ? String(n) : n.toFixed(2);
}

function main(): void {
  const pairs: Array<[string, string]> = [
    ['luffy', 'zoro'],
    ['frieza', 'broly'],
    ['naruto', 'kenpachi'],
  ];
  const seeds = [11, 23];
  const difficulty: AIDifficulty = 'standard';

  console.log(`=== AI vs AI (${difficulty}, seeds ${seeds.join('/')}) ===`);
  for (const [a, b] of pairs) {
    for (const seed of seeds) {
      const s = runMatch(a, b, seed, difficulty, false);
      console.log(
        [
          `${s.pair} seed=${seed}`,
          `hits ${s.hits[0]}/${s.hits[1]}`,
          `dmg ${s.damage[0]}/${s.damage[1]}`,
          `rounds ${s.roundsWon[0]}-${s.roundsWon[1]}`,
          `ko ${s.kos[0]}-${s.kos[1]}`,
          `timeouts ${s.timeouts}`,
          `parries ${s.parries[0] + s.parries[1]}`,
          `laneGap avg ${fmt(s.avgLaneGap)} max ${fmt(s.maxLaneGap)}`,
          `avgDist ${fmt(s.avgDistance)}`,
        ].join(' | '),
      );
    }
  }

  console.log(`=== AI vs idle dummy (${difficulty}) ===`);
  for (const [a, b] of pairs) {
    for (const seed of seeds) {
      const s = runMatch(a, b, seed, difficulty, true);
      const minutes = s.fightTicks / 3600;
      console.log(
        [
          `${s.pair} seed=${seed}`,
          `hits ${s.hits[0]}/${s.hits[1]}`,
          `dmg ${s.damage[0]}/${s.damage[1]}`,
          `dmg/min (ai side) ${Math.round(s.damage[0] / Math.max(minutes, 0.01))}`,
          `rounds ${s.roundsWon[0]}-${s.roundsWon[1]}`,
          `timeouts ${s.timeouts}`,
          `laneGap avg ${fmt(s.avgLaneGap)} max ${fmt(s.maxLaneGap)}`,
        ].join(' | '),
      );
    }
  }
}

main();
