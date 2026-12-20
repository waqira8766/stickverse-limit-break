import type { ThemeBuilder } from './contract';
import type { ArenaThemeId } from './types';
import { buildBleach } from './builders/bleach';
import { buildDragonBall } from './builders/dragonball';
import { buildJoJo } from './builders/jojo';
import { buildNaruto } from './builders/naruto';
import { buildOnePiece } from './builders/onepiece';

export const THEME_BUILDERS: Record<ArenaThemeId, ThemeBuilder> = {
  dragonball: buildDragonBall,
  onepiece: buildOnePiece,
  naruto: buildNaruto,
  jojo: buildJoJo,
  bleach: buildBleach,
};
