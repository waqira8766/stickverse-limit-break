/**
 * Presentation-only atmosphere data for the five roster universes.
 *
 * The theme layer sits on top of the existing CelestialArena stage: it retints
 * the sky dome and scene fog, then adds a small set of procedural set dressing.
 * No gameplay or simulation code reads these values.
 */

export type ArenaThemeId = 'dragonball' | 'onepiece' | 'naruto' | 'jojo' | 'bleach';

export const ARENA_THEME_IDS: readonly ArenaThemeId[] = [
  'dragonball',
  'onepiece',
  'naruto',
  'jojo',
  'bleach',
];

export function isArenaThemeId(value: string): value is ArenaThemeId {
  return (ARENA_THEME_IDS as readonly string[]).includes(value);
}

export interface FogSpec {
  readonly color: string;
  readonly near: number;
  readonly far: number;
}

export interface SkySpec {
  readonly top: string;
  readonly mid: string;
  readonly horizon: string;
  readonly sunColor: string;
  readonly sunDir: readonly [number, number, number];
}

export interface DirectionalLightSpec {
  readonly kind: 'directional';
  readonly color: string;
  readonly intensity: number;
  readonly position: readonly [number, number, number];
}

export interface PointLightSpec {
  readonly kind: 'point';
  readonly color: string;
  readonly intensity: number;
  readonly position: readonly [number, number, number];
  readonly distance: number;
  readonly decay?: number;
}

export type ThemeLightSpec = DirectionalLightSpec | PointLightSpec;

export interface ThemeAtmosphere {
  readonly fog: FogSpec;
  readonly sky: SkySpec;
  readonly lights: readonly ThemeLightSpec[];
  /** Swatch used by debug UI / result screens that want to echo the arena. */
  readonly accent: string;
}

export const THEME_ATMOSPHERES: Record<ArenaThemeId, ThemeAtmosphere> = {
  dragonball: {
    fog: { color: '#4b2731', near: 42, far: 140 },
    sky: {
      top: '#241433',
      mid: '#6b2f42',
      horizon: '#ffb35c',
      sunColor: '#ffe6b0',
      sunDir: [-0.2, 0.16, -1],
    },
    lights: [
      { kind: 'directional', color: '#ff8a3c', intensity: 1.15, position: [10, 14, -12] },
      { kind: 'point', color: '#ffb45e', intensity: 110, position: [0, 8, -22], distance: 55, decay: 2 },
    ],
    accent: '#ff9a2e',
  },
  onepiece: {
    fog: { color: '#b9d9df', near: 55, far: 175 },
    sky: {
      top: '#1f5c94',
      mid: '#74bdd8',
      horizon: '#ffdf9f',
      sunColor: '#fff2c4',
      sunDir: [-0.3, 0.22, -1],
    },
    lights: [
      { kind: 'directional', color: '#ffd17a', intensity: 1.25, position: [-12, 10, -8] },
      { kind: 'point', color: '#ffe0a0', intensity: 90, position: [20, 6, -30], distance: 60, decay: 2 },
    ],
    accent: '#e23b32',
  },
  naruto: {
    fog: { color: '#33525f', near: 38, far: 125 },
    sky: {
      top: '#152e3c',
      mid: '#467d8b',
      horizon: '#e7905d',
      sunColor: '#ffc27a',
      sunDir: [0.3, 0.1, -1],
    },
    lights: [
      { kind: 'directional', color: '#7cc9e6', intensity: 0.95, position: [-8, 10, -14] },
      { kind: 'point', color: '#ffb066', intensity: 80, position: [0, 4, -18], distance: 55, decay: 2 },
    ],
    accent: '#6f8cff',
  },
  jojo: {
    fog: { color: '#34203f', near: 38, far: 118 },
    sky: {
      top: '#120b2b',
      mid: '#5f2168',
      horizon: '#ff7e9e',
      sunColor: '#ffe0ea',
      sunDir: [-0.35, 0.28, -1],
    },
    lights: [
      { kind: 'point', color: '#ff3f9e', intensity: 120, position: [-14, 6, -10], distance: 45, decay: 2 },
      { kind: 'point', color: '#ffca6b', intensity: 85, position: [14, 4, 6], distance: 40, decay: 2 },
      { kind: 'directional', color: '#7a5cff', intensity: 0.7, position: [-8, 10, -12] },
    ],
    accent: '#a874e8',
  },
  bleach: {
    fog: { color: '#1c2b3e', near: 40, far: 135 },
    sky: {
      top: '#070e1b',
      mid: '#203a58',
      horizon: '#9ab7ce',
      sunColor: '#e8f2ff',
      sunDir: [-0.45, 0.32, -1],
    },
    lights: [
      { kind: 'directional', color: '#a8c8ff', intensity: 1.35, position: [-14, 18, -10] },
      { kind: 'point', color: '#cfe4ff', intensity: 70, position: [0, 9, -24], distance: 50, decay: 2 },
    ],
    accent: '#f2ede2',
  },
};
