import { Scene, Vector3 } from 'three';
import type { QualityPreset } from '../core/Settings';
import { CelestialArena, type BreakableLantern } from './CelestialArena';
import { ArenaThemeLayer } from './themes/ArenaThemeLayer';
import { isArenaThemeId, type ArenaThemeId } from './themes/types';

/** Id of the handcrafted core stage every theme re-skins. */
export const CORE_STAGE_ID = 'celestial-torii';

export type StageId = typeof CORE_STAGE_ID | ArenaThemeId;

export interface StageDescriptor {
  readonly id: StageId;
  /** Short display name for menus and result screens. */
  readonly label: string;
  /** Roster universe id the stage echoes; 'limit-break' for the core stage. */
  readonly universe: string;
  readonly description: string;
  /** True only for the core Celestial Torii stage. */
  readonly isCore: boolean;
}

/**
 * Presentation-only stage catalogue. Themed stages are the Celestial Torii
 * platform with an ArenaThemeLayer re-skin on top (see themes/README.md), so
 * every entry shares one platform build per StageManager.
 */
export const STAGES: readonly StageDescriptor[] = [
  {
    id: 'celestial-torii',
    label: 'Celestial Torii',
    universe: 'limit-break',
    description: 'Floating shrine island above a sea of sunset clouds.',
    isCore: true,
  },
  {
    id: 'dragonball',
    label: 'Broken Planet',
    universe: 'dragonball',
    description: 'Cratered wasteland ringed by molten energy and floating rubble.',
    isCore: false,
  },
  {
    id: 'onepiece',
    label: 'Grand Line Harbor',
    universe: 'onepiece',
    description: 'Sunlit sea horizon with ship silhouettes and festival pennants.',
    isCore: false,
  },
  {
    id: 'naruto',
    label: 'Valley of Guardians',
    universe: 'naruto',
    description: 'Twin colossal statues behind a storm-fed waterfall.',
    isCore: false,
  },
  {
    id: 'jojo',
    label: 'Morioh Night Carnival',
    universe: 'jojo',
    description: 'Ferris wheel silhouette, string lights and floating manga panels.',
    isCore: false,
  },
  {
    id: 'bleach',
    label: 'Soul Society Rooftops',
    universe: 'bleach',
    description: 'White plaster rooftops and towers under a cold moon.',
    isCore: false,
  },
];

export function isStageId(value: string): value is StageId {
  return value === CORE_STAGE_ID || isArenaThemeId(value);
}

export function getStageDescriptor(id: StageId): StageDescriptor {
  const descriptor = STAGES.find((stage) => stage.id === id);
  // STAGES is exhaustive over StageId by construction; keep the guard anyway.
  if (!descriptor) throw new Error(`[StageManager] Unknown stage id "${id}"`);
  return descriptor;
}

/**
 * Uniform facade over the fight stages.
 *
 * - `celestial-torii` wraps a bare CelestialArena.
 * - The five universe stages reuse the same CelestialArena platform (built
 *   once, kept across switches) and own one ArenaThemeLayer at a time.
 *   `setStage` disposes the previous theme layer before building the next, so
 *   sky/fog ownership and theme lights never stack.
 *
 * Presentation only: it advances the arena visuals and never touches combat
 * state. Call `update(dt, time)` with the same elapsed clock as before, then
 * `followCamera(camera.position)` once per render frame.
 */
export class StageManager {
  /** Factory matching the requested `create(scene, quality)` entry point. */
  static create(scene: Scene, quality: QualityPreset, stageId: StageId = CORE_STAGE_ID): StageManager {
    return new StageManager(scene, quality, stageId);
  }

  private readonly scene: Scene;
  private readonly quality: QualityPreset;
  private platform: CelestialArena | null;
  private themeLayer: ArenaThemeLayer | null = null;
  private _stageId: StageId;
  private disposed = false;

  constructor(scene: Scene, quality: QualityPreset, stageId: StageId = CORE_STAGE_ID) {
    this.scene = scene;
    this.quality = quality;
    // One platform for every stage: building it twice would double the
    // canvas-texture cost for zero visual gain. The platform captures and
    // restores scene.fog itself.
    this.platform = new CelestialArena(scene, quality);
    this._stageId = stageId;
    if (stageId !== CORE_STAGE_ID) {
      this.themeLayer = new ArenaThemeLayer(scene, stageId, quality);
    }
  }

  get stageId(): StageId {
    return this._stageId;
  }

  get descriptor(): StageDescriptor {
    return getStageDescriptor(this._stageId);
  }

  /** The shared CelestialArena platform, present on every stage while live. */
  get arena(): CelestialArena | null {
    return this.platform;
  }

  /** Active universe theme, or null on the core stage. */
  get theme(): ArenaThemeId | null {
    return this._stageId === CORE_STAGE_ID ? null : this._stageId;
  }

  setStage(id: StageId): void {
    if (this.disposed || id === this._stageId) return;
    if (!this.platform) return;
    // Dispose the previous layer first: ArenaThemeLayer restores the captured
    // sky/fog baseline on dispose, so the next layer re-captures cleanly.
    if (this.themeLayer) {
      this.themeLayer.dispose();
      this.themeLayer = null;
    }
    this._stageId = id;
    if (id !== CORE_STAGE_ID) {
      this.themeLayer = new ArenaThemeLayer(this.scene, id, this.quality);
    }
  }

  update(dt: number, time: number): void {
    this.platform?.update(dt, time);
    this.themeLayer?.update(dt, time);
  }

  followCamera(cameraPosition: Vector3): void {
    this.platform?.followCamera(cameraPosition);
  }

  // Destructible/bell hooks. The stone lanterns and bell live on the shared
  // platform, so the hooks stay live on every stage that has one; whenever no
  // platform is loaded they degrade to safe no-ops (-1 / null / nothing) and
  // never throw. Callers get identical behavior on core and themed stages.

  get breakables(): readonly BreakableLantern[] {
    return this.platform?.breakables ?? [];
  }

  nearestBreakable(x: number, z: number, radius = 2.4): number {
    return this.platform ? this.platform.nearestBreakable(x, z, radius) : -1;
  }

  breakLantern(index: number): BreakableLantern | null {
    return this.platform ? this.platform.breakLantern(index) : null;
  }

  ringBell(strength = 1): void {
    this.platform?.ringBell(strength);
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    if (this.themeLayer) {
      this.themeLayer.dispose();
      this.themeLayer = null;
    }
    if (this.platform) {
      this.platform.dispose();
      this.platform = null;
    }
  }
}
