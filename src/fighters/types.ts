import type { FighterRig, RigStyle } from './Rig';
import type { CompiledClip } from '../animation/Pose';
import type { MoveDef, MoveButton, NormalSet } from '../combat/MoveTypes';

export interface FighterStats {
  maxHealth: number;
  walkSpeed: number;
  runSpeed: number;
  airSpeed: number;
  jumpVelocity: number;
  weight: number;
  damageMultiplier: number;
  meterGainMultiplier: number;
}

export interface FighterDefinition {
  id: string;
  name: string;
  epithet: string;
  title: string;
  archetype: string;
  bio: string;
  quote: string;
  universe?: string;
  rosterSpec?: import('./roster/Shared').FighterSpec;
  style: RigStyle;
  stats: FighterStats;
  normalSet: NormalSet;
  moves: Map<string, MoveDef>;
  /** Ordered special buttons for HUD. */
  specials: readonly [string, string, string, string];
  ultimate: string;
  transformName: string;
  transformTag: string;
  ultimateName: string;
  theme: {
    primary: string;
    secondary: string;
    glow: string;
    css: string;
  };
  clips: Map<string, CompiledClip>;
  forms?: import('./roster/Shared').FormBlueprint[];
  buildRig(): FighterRig;
}

export const BUTTON_LABELS: Record<MoveButton, string> = {
  light: 'J',
  heavy: 'K',
  special1: 'L',
  special2: 'I',
  special3: 'O',
  special4: 'P',
  ultimate: 'U',
};

export function movesFrom(defs: readonly MoveDef[]): Map<string, MoveDef> {
  return new Map(defs.map((m) => [m.id, m]));
}
