import type { Vec3 } from './math';

export interface HitEvent {
  attackerId: string;
  defenderId: string;
  damage: number;
  rawDamage: number;
  point: Vec3;
  guard: boolean;
  parry: boolean;
  critical: boolean;
  combo: number;
  impact: string;
  attackerSide: 'left' | 'right';
  facing: 1 | -1;
}

export interface VfxEvent {
  kind: string;
  x: number;
  y: number;
  z: number;
  dirX?: number;
  dirY?: number;
  dirZ?: number;
  color?: string;
  scale?: number;
  intensity?: number;
  side?: 'left' | 'right';
  moveId?: string;
  variant?: string;
}

export interface Announcement {
  text: string;
  sub?: string;
  tone?: 'neutral' | 'hero' | 'void' | 'danger';
  ticks?: number;
}

export interface GameEventMap {
  announce: Announcement;
  hit: HitEvent;
  block: HitEvent;
  parry: HitEvent;
  combo: { side: 'left' | 'right'; hits: number; damage: number };
  meterFull: { side: 'left' | 'right' };
  roundStart: { round: number };
  roundEnd: { winner: 0 | 1 | null; reason: 'ko' | 'timeout' | 'double-ko'; round: number };
  matchEnd: { winner: 0 | 1 | null };
  ultimateStart: { side: 'left' | 'right'; fighterId: string; name: string };
  ultimateEnd: { side: 'left' | 'right' };
  transform: { side: 'left' | 'right'; fighterId: string };
  shake: { strength: number; ticks: number };
  flash: { color: string; opacity: number; ticks: number };
  slowmo: { scale: number; ticks: number };
  letterbox: { amount: number; ticks: number };
  speedlines: { strength: number; ticks: number };
  impactFrame: { strength: number; invert: boolean };
  sfx: { id: string; volume?: number; pitch?: number };
  hitstop: { ticks: number };
  vfx: VfxEvent;
  fighterEvent: { side: 'left' | 'right'; type: string; moveId?: string };
  quality: { tier: string };
  pause: { paused: boolean };
  toast: { text: string };
  debug: { label: string; value: string | number };
}

export type GameEventKey = keyof GameEventMap;
type Handler<K extends GameEventKey> = (payload: GameEventMap[K]) => void | Promise<void>;

/** Small typed event bus. Never throws into the simulation if a listener fails. */
export class EventBus {
  private handlers = new Map<GameEventKey, Set<(payload: unknown) => void>>();

  on<K extends GameEventKey>(key: K, handler: Handler<K>): () => void {
    let set = this.handlers.get(key);
    if (!set) {
      set = new Set();
      this.handlers.set(key, set);
    }
    set.add(handler as (payload: unknown) => void);
    return () => set?.delete(handler as (payload: unknown) => void);
  }

  emit<K extends GameEventKey>(key: K, payload: GameEventMap[K]): void {
    const set = this.handlers.get(key);
    if (!set) return;
    for (const handler of set) {
      try {
        void handler(payload);
      } catch (error) {
        console.error(`[EventBus] ${String(key)} handler failed`, error);
      }
    }
  }

  clear(): void {
    this.handlers.clear();
  }
}

export type { Vec3 };
