import { describe, it } from 'vitest';
import { Battle } from '../combat/Battle';
import { EventBus } from '../core/Events';
import { InputManager } from '../input/InputFrame';
import { RYUJIN } from '../fighters/Ryujin';
import { SHIRO } from '../fighters/Shiro';
import { AdaptiveAI, AISource } from './AdaptiveAI';

type Loose = Record<string, (...args: never[]) => unknown>;

describe('audit', () => {
  it('counts', () => {
    const proto = AdaptiveAI.prototype as unknown as Loose;
    const counts: Record<string, number> = {};
    const returns: Record<string, number> = {};
    const notes: Record<string, number> = {};
    const cc: Record<string, number> = {};
    const names = ['maybeMelee', 'spacingPlan', 'maybeSpecial', 'maybeProjectile', 'maybeJumpIn', 'maybeDashIn', 'choosePlan', 'attackPlan', 'maybeCharge'];
    for (const name of names) {
      const original = proto[name];
      proto[name] = function (this: never, ...args: never[]) {
        counts[name] = (counts[name] ?? 0) + 1;
        const result = original.apply(this, args) as { note?: string } | null;
        if (result) {
          returns[name] = (returns[name] ?? 0) + 1;
          if (result.note) notes[`${name}:${result.note}`] = (notes[`${name}:${result.note}`] ?? 0) + 1;
        }
        return result;
      };
    }
    const zlog: Record<string, number> = {};
    const origZ = proto['zSafe'] as unknown as (...args: unknown[]) => boolean;
    proto['zSafe'] = function (this: never, ...args: unknown[]) {
      const r = origZ.apply(this, args);
      const f = args[0] as { id: string; knockbackZ: number };
      const k = `${f.id}:${f.knockbackZ}:${r ? 'Y' : 'N'}`;
      zlog[k] = (zlog[k] ?? 0) + 1;
      return r;
    };
    const lightLog: unknown[] = [];
    const origCommit = proto['commitRaw'] as unknown as (...args: unknown[]) => unknown;
    proto['commitRaw'] = function (this: never, ...args: unknown[]) {
      const pressed = args[1] as number;
      if ((pressed & 16) !== 0) {
        const self = this as unknown as { plan: { kind: string; note: string; moveId: string; initialPress: number } | null; deferredPress: number };
        lightLog.push({ kind: self.plan?.kind, note: self.plan?.note, move: self.plan?.moveId, initial: self.plan?.initialPress, pressed, held: args[0] });
      }
      return origCommit.apply(this, args);
    };
    const origCC = proto['canConnect'] as unknown as (...args: unknown[]) => boolean;
    proto['canConnect'] = function (this: never, ...args: unknown[]) {
      const r = origCC.apply(this, args);
      const f = args[0] as { id: string };
      cc[`${f.id}:${r ? 'Y' : 'N'}`] = (cc[`${f.id}:${r ? 'Y' : 'N'}`] ?? 0) + 1;
      return r;
    };
    const bus = new EventBus();
    const battle = new Battle(bus, { seed: 2026 });
    battle.startMatch(RYUJIN, SHIRO, { seed: 2026 });
    const p1 = new AISource(battle, 0, 'standard', 2037);
    const p2 = new AISource(battle, 1, 'standard', 2048);
    const inputs = new InputManager();
    const states: Record<string, number> = {};
    const moves: Record<string, number> = {};
    const lastMove = ['', ''];
    for (let i = 0; i < 1200; i++) {
      const a = inputs.makeFrame(p1);
      const b = inputs.makeFrame(p2);
      battle.update(a, b, true);
      if (battle.phase !== 'fight') continue;
      for (let si = 0 as 0 | 1; si < 2; si = (si + 1) as 0 | 1) {
        const f = battle.fighters[si];
        states[f.state] = (states[f.state] ?? 0) + 1;
        const id = f.move?.id ?? '';
        if (id && id !== lastMove[si]) {
          moves[id] = (moves[id] ?? 0) + 1;
          if (id === 'sun_jab') console.log('SUNJAB', JSON.stringify({ si, tick: battle.tick, prev: lastMove[si], state: f.state, held: f.held, buffered: f.bufferedPress, input: battle.lastInputs[si], z: f.z, ez: battle.fighters[si === 0 ? 1 : 0].z }));
        }
        lastMove[si] = id;
      }
    }
    console.log(JSON.stringify({ lightLog, zlog, cc, counts, returns, notes, states, moves, z: battle.fighters.map((f) => f.z), distance: Math.abs(battle.fighters[0].x - battle.fighters[1].x) }, null, 2));
  });
});
