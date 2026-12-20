import { describe, it } from 'vitest';
import { Battle } from '../combat/Battle';
import { EventBus } from '../core/Events';
import { InputManager } from '../input/InputFrame';
import { RYUJIN } from '../fighters/Ryujin';
import { SHIRO } from '../fighters/Shiro';
import { AISource } from './AdaptiveAI';

describe('smoke', () => {
  it('runs a deterministic AI match', () => {
    const bus = new EventBus();
    const battle = new Battle(bus, { seed: 2026 });
    battle.startMatch(RYUJIN, SHIRO, { seed: 2026 });
    const p1 = new AISource(battle, 0, 'standard', 2037);
    const p2 = new AISource(battle, 1, 'standard', 2048);
    const inputs = new InputManager();
    const counts = { hit: 0, block: 0, parry: 0, ultimate: 0, transform: 0 };
    bus.on('hit', () => {
      counts.hit++;
    });
    bus.on('block', () => {
      counts.block++;
    });
    bus.on('parry', () => {
      counts.parry++;
    });
    bus.on('ultimateStart', () => {
      counts.ultimate++;
    });
    bus.on('transform', () => {
      counts.transform++;
    });
    let nan = false;
    let minD = Infinity;
    let sumD = 0;
    let n = 0;
    for (let i = 0; i < 4200; i++) {
      const a = inputs.makeFrame(p1);
      const b = inputs.makeFrame(p2);
      battle.update(a, b, true);
      if (battle.phase !== 'fight') continue;
      for (const f of battle.fighters) if (!Number.isFinite(f.x) || !Number.isFinite(f.health)) nan = true;
      const d = Math.abs(battle.fighters[0].x - battle.fighters[1].x);
      minD = Math.min(minD, d);
      sumD += d;
      n++;
    }
    console.log(
      JSON.stringify({
        counts,
        phase: battle.phase,
        round: battle.round,
        health: battle.fighters.map((f) => Math.round(f.health)),
        minDistance: Number(minD.toFixed(2)),
        avgDistance: Number((sumD / n).toFixed(2)),
        habits: [p1.ai.habits, p2.ai.habits],
        nan,
      }),
    );
  });
});
