export type QualityTier = 'low' | 'medium' | 'high' | 'ultra';
export type QualitySetting = QualityTier | 'auto';

export interface QualityPreset {
  label: string;
  pixelRatio: number;
  shadowMap: 0 | 512 | 1024 | 2048;
  bloom: boolean;
  outlines: boolean;
  particleScale: number;
  postScale: number;
  terrainDetail: number;
  anisotropy: number;
  grain: boolean;
  rimLight: boolean;
}

export const QUALITY_PRESETS: Record<QualityTier, QualityPreset> = {
  low: {
    label: 'Swift',
    pixelRatio: 1,
    shadowMap: 0,
    bloom: false,
    outlines: true,
    particleScale: 0.38,
    postScale: 0.75,
    terrainDetail: 0.45,
    anisotropy: 2,
    grain: false,
    rimLight: false,
  },
  medium: {
    label: 'Balanced',
    pixelRatio: 1.25,
    shadowMap: 1024,
    bloom: true,
    outlines: true,
    particleScale: 0.75,
    postScale: 1,
    terrainDetail: 0.72,
    anisotropy: 4,
    grain: true,
    rimLight: true,
  },
  high: {
    label: 'Cinematic',
    pixelRatio: 1.5,
    shadowMap: 2048,
    bloom: true,
    outlines: true,
    particleScale: 1,
    postScale: 1,
    terrainDetail: 1,
    anisotropy: 8,
    grain: true,
    rimLight: true,
  },
  ultra: {
    label: 'Limit Break',
    pixelRatio: 2,
    shadowMap: 2048,
    bloom: true,
    outlines: true,
    particleScale: 1.4,
    postScale: 1.25,
    terrainDetail: 1,
    anisotropy: 16,
    grain: true,
    rimLight: true,
  },
};

export interface GameSettings {
  quality: QualitySetting;
  screenShake: number;
  flashIntensity: number;
  reduceMotion: boolean;
  masterVolume: number;
  sfxVolume: number;
  musicVolume: number;
  showFps: boolean;
  touchControls: 'auto' | 'on' | 'off';
  touchScale: number;
  touchOpacity: number;
  touchDeadzone: number;
  leftHanded: boolean;
  showHitboxes: boolean;
  language: 'en';
}

const STORAGE_KEY = 'stickverse-settings-v1';

export function isMobileViewport(): boolean {
  if (typeof navigator === 'undefined') return false;
  return /Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent) || (navigator.maxTouchPoints > 1 && window.innerWidth < 1100);
}

export function defaultSettings(): GameSettings {
  return {
    quality: 'auto',
    screenShake: 1,
    flashIntensity: 1,
    reduceMotion: false,
    masterVolume: 0.8,
    sfxVolume: 0.85,
    musicVolume: 0.55,
    showFps: false,
    touchControls: 'auto',
    touchScale: 1,
    touchOpacity: 0.9,
    touchDeadzone: 0.14,
    leftHanded: false,
    showHitboxes: false,
    language: 'en',
  };
}

export function resolveQuality(setting: QualitySetting): QualityTier {
  if (setting !== 'auto') return setting;
  if (typeof window === 'undefined') return 'high';
  const mobile = isMobileViewport();
  const memory = (navigator as Navigator & { deviceMemory?: number }).deviceMemory ?? 8;
  if (mobile) return window.devicePixelRatio >= 2.5 ? 'low' : 'medium';
  if (memory <= 4) return 'medium';
  return 'high';
}

export function loadSettings(): GameSettings {
  const defaults = defaultSettings();
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return defaults;
    const parsed = JSON.parse(raw) as Partial<GameSettings>;
    return { ...defaults, ...parsed };
  } catch {
    return defaults;
  }
}

export function saveSettings(settings: GameSettings): void {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(settings));
  } catch {
    // Storage can be blocked in private mode; settings are non-critical.
  }
}
