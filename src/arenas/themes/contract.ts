import type { Group } from 'three';
import type { QualityPreset } from '../../core/Settings';
import type { Rng } from '../../core/Rng';
import type { ThemeResources } from './shared';

export interface ThemeContext {
  /** Theme-owned group. Builders add renderables here. */
  readonly root: Group;
  readonly resources: ThemeResources;
  readonly quality: QualityPreset;
  readonly rng: Rng;
  /** Stable integer seed for render-only procedural choices. */
  readonly seed: number;
}

export interface ThemeRuntime {
  update(dt: number, elapsed: number): void;
}

export type ThemeBuilder = (context: ThemeContext) => ThemeRuntime;

export function idleRuntime(): ThemeRuntime {
  return { update: () => undefined };
}
