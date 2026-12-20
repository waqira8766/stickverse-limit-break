import { QUALITY_PRESETS, type GameSettings, type QualitySetting } from '../core/Settings';
import { BUTTON_LABELS, type FighterDefinition } from '../fighters/types';
import { RYUJIN } from '../fighters/Ryujin';
import { SHIRO } from '../fighters/Shiro';
import { moveActive, moveRecovery, moveStartup, type MoveDef } from '../combat/MoveTypes';
import type { IconName } from './Icons';
import { specialIcon } from './Icons';
import type { AIDifficulty, FighterId, MatchMode } from './types';

export const FIGHTER_IDS: readonly FighterId[] = ['ryujin', 'shiro'] as const;

export const FIGHTERS: Record<FighterId, FighterDefinition> = {
  ryujin: RYUJIN,
  shiro: SHIRO,
};

export function otherFighter(id: FighterId): FighterId {
  return id === 'ryujin' ? 'shiro' : 'ryujin';
}

export interface DifficultyMeta {
  id: AIDifficulty;
  label: string;
  short: string;
  description: string;
}

export const DIFFICULTIES: readonly DifficultyMeta[] = [
  { id: 'rookie', label: 'ROOKIE', short: 'ROOKIE', description: 'Reads slowly. Teaches the pace.' },
  { id: 'standard', label: 'STANDARD', short: 'STD', description: 'Adapts to habits. Punishes greed.' },
  { id: 'ace', label: 'ACE', short: 'ACE', description: 'Fast reads. Tight spacing.' },
  { id: 'limit', label: 'LIMIT BREAK', short: 'LIMIT', description: 'No mercy. Break the wall.' },
];

export function difficultyMeta(id: AIDifficulty): DifficultyMeta {
  return DIFFICULTIES.find((entry) => entry.id === id) ?? DIFFICULTIES[1];
}

export interface QualityMeta {
  id: QualitySetting;
  label: string;
  sub: string;
}

export const QUALITY_OPTIONS: readonly QualityMeta[] = [
  { id: 'auto', label: 'AUTO', sub: 'Adapt' },
  { id: 'low', label: QUALITY_PRESETS.low.label.toUpperCase(), sub: 'Speed' },
  { id: 'medium', label: QUALITY_PRESETS.medium.label.toUpperCase(), sub: 'Balance' },
  { id: 'high', label: QUALITY_PRESETS.high.label.toUpperCase(), sub: 'Cinema' },
  { id: 'ultra', label: QUALITY_PRESETS.ultra.label.toUpperCase(), sub: 'Max' },
];

export type DeviceKind = 'keyboard' | 'gamepad' | 'touch';

export const DEVICE_LABELS: Record<DeviceKind, string> = {
  keyboard: 'KEYBOARD',
  gamepad: 'GAMEPAD',
  touch: 'TOUCH',
};

const P2_LABELS: Record<string, string> = {
  light: '.',
  heavy: '/',
  special1: 'N4',
  special2: 'N5',
  special3: 'N7',
  special4: 'N8',
  ultimate: 'N6',
};

/** Key badge shown in move lists and command hints. */
export function keyForButton(button: string, player: 0 | 1): string {
  if (player === 1) return P2_LABELS[button] ?? '—';
  return BUTTON_LABELS[button as keyof typeof BUTTON_LABELS] ?? '—';
}

export interface SystemControl {
  icon: IconName;
  name: string;
  keyP1: string;
  keyP2: string;
  action: string;
  detail: string;
}

export const SYSTEM_CONTROLS: readonly SystemControl[] = [
  {
    icon: 'move',
    name: 'MOVE / CROUCH',
    keyP1: 'A / D · S',
    keyP2: '← / → · ↓',
    action: 'Footsies',
    detail: 'Walk, retreat and crouch. Crouch blocks lows.',
  },
  {
    icon: 'jump',
    name: 'JUMP / AIR JUMP',
    keyP1: 'W',
    keyP2: '↑',
    action: 'Aerial',
    detail: 'Press twice for a double jump. Air dashes are available once.',
  },
  {
    icon: 'dash',
    name: 'DASH',
    keyP1: 'SPACE',
    keyP2: 'PAD ↵',
    action: 'Mobility',
    detail: 'Ground and air dash. Cancels some recovery on hit.',
  },
  {
    icon: 'block',
    name: 'GUARD',
    keyP1: 'SHIFT',
    keyP2: 'R-SHIFT',
    action: 'Defence',
    detail: 'Hold to block. Guard meter breaks under sustained pressure.',
  },
  {
    icon: 'parry',
    name: 'PARRY',
    keyP1: 'TAP SHIFT',
    keyP2: 'TAP R-SHIFT',
    action: 'Turn steal',
    detail: 'Tap guard as a strike lands to steal the turn and gain 16 KI.',
  },
  {
    icon: 'charge',
    name: 'CHARGE',
    keyP1: 'C',
    keyP2: 'N3',
    action: 'Resource',
    detail: 'Hold to gather KI. You are vulnerable while charging.',
  },
  {
    icon: 'transform',
    name: 'LIMIT BREAK',
    keyP1: 'T',
    keyP2: 'N9',
    action: '50 KI',
    detail: 'Transform for 12 seconds of increased damage. Cannot be repeated.',
  },
  {
    icon: 'ultimate',
    name: 'ULTIMATE',
    keyP1: 'U',
    keyP2: 'N6',
    action: '100 KI',
    detail: 'Unleash the cinematic finish. Unblockable once it connects.',
  },
  {
    icon: 'pause',
    name: 'PAUSE',
    keyP1: 'ESC',
    keyP2: 'BACKSPACE',
    action: 'System',
    detail: 'Open the pause menu at any time during a match.',
  },
];

/** Ordered eight normals, independent of insertion order. */
export function normalMoves(def: FighterDefinition): MoveDef[] {
  const set = def.normalSet;
  const ids = [...set.lightChain, set.heavy, set.forwardHeavy, set.downHeavy, set.airLight, set.airHeavy];
  return ids.map((id) => def.moves.get(id)).filter((move): move is MoveDef => Boolean(move));
}

export function specialMoves(def: FighterDefinition): MoveDef[] {
  return def.specials.map((id) => def.moves.get(id)).filter((move): move is MoveDef => Boolean(move));
}

export function ultimateMove(def: FighterDefinition): MoveDef | null {
  return def.moves.get(def.ultimate) ?? null;
}

export function totalDamage(move: MoveDef): number {
  return move.hits.reduce((sum, hit) => sum + hit.damage, 0);
}

export interface MoveSummary {
  startup: number;
  active: number;
  recovery: number;
  damage: number;
  cost: number;
  cooldown: number;
}

export function moveSummary(move: MoveDef): MoveSummary {
  return {
    startup: moveStartup(move),
    active: moveActive(move),
    recovery: moveRecovery(move),
    damage: totalDamage(move),
    cost: move.cost,
    cooldown: move.cooldown,
  };
}

export function moveIcon(move: MoveDef): IconName {
  if (move.kind === 'special' || move.kind === 'ultimate') return specialIcon(move.id);
  return move.button === 'heavy' ? 'heavyStrike' : 'lightPunch';
}

export function cooldownSeconds(ticks: number): string {
  return `${(ticks / 60).toFixed(1)}s`;
}

export interface StatBar {
  label: string;
  value: number;
  display: string;
}

export function fighterStatBars(def: FighterDefinition): StatBar[] {
  return [
    {
      label: 'VITALITY',
      value: Math.min(1, def.stats.maxHealth / 1030),
      display: `${def.stats.maxHealth}`,
    },
    {
      label: 'POWER',
      value: Math.min(1, def.stats.damageMultiplier / 1.03),
      display: `${Math.round(def.stats.damageMultiplier * 100)}%`,
    },
    {
      label: 'VELOCITY',
      value: Math.min(1, def.stats.runSpeed / 7.4),
      display: `${def.stats.runSpeed.toFixed(1)}`,
    },
  ];
}

export function modeLabel(mode: MatchMode): string {
  return mode === 'cpu' ? 'CPU CHALLENGE' : 'LOCAL VERSUS';
}

export function modeShort(mode: MatchMode): string {
  return mode === 'cpu' ? 'CPU' : 'LOCAL';
}

export function touchEnabled(settings: GameSettings): boolean {
  if (settings.touchControls === 'on') return true;
  if (settings.touchControls === 'off') return false;
  if (typeof window === 'undefined') return false;
  return window.matchMedia('(pointer: coarse)').matches || (navigator.maxTouchPoints ?? 0) > 1;
}
