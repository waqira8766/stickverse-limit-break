import type { GameSettings } from '../core/Settings';
import type { ButtonKey } from '../input/InputFrame';

/**
 * Presentation-facing contract for the touch source owned by the Game.
 * `src/input/Touch.ts` is intentionally not imported so the UI can be built
 * and reviewed independently of that module. A real TouchSource is structurally
 * compatible.
 */
export interface TouchSource {
  setStick(x: number, y: number): void;
  setButton(button: ButtonKey, down: boolean): void;
  clearAll(): void;
}

/** Difficulty ids shared with the adaptive CPU. */
export type AIDifficulty = 'rookie' | 'standard' | 'ace' | 'limit';

export type FighterId = 'ryujin' | 'shiro';
export type MatchMode = 'cpu' | 'local';

export interface MatchConfig {
  p1: FighterId;
  p2: FighterId;
  mode: MatchMode;
  difficulty: AIDifficulty;
}

/**
 * The Game owns state, persistence and 3D presentation. The UI only asks for
 * intents, never mutates the game directly.
 */
export interface UIHost {
  startMatch(config: MatchConfig): void;
  rematch(): void;
  exitToTitle(): void;
  previewFighter(slot: 0 | 1, id: FighterId): void;
  setShowcaseMode(mode: 'roster' | 'duel' | 'none'): void;
  setPaused(paused: boolean): void;
  applySettings(settings: GameSettings): void;
  requestFullscreen(on: boolean): void;
  setTouchControls(enabled: boolean): void;
  touchSource: TouchSource | null;
  audioEnabled(): boolean;
  setAudioEnabled(on: boolean): void;
}

export type UiSoundId =
  | 'hover'
  | 'focus'
  | 'select'
  | 'tab'
  | 'toggle'
  | 'back'
  | 'start'
  | 'pause'
  | 'resume'
  | 'error';

/**
 * UI audio bridge. The Game listens for this event and maps ids onto its
 * procedural WebAudio kit.
 *
 *   window.addEventListener('stickverse-ui-sound', (event) => {
 *     const { id } = (event as CustomEvent<{ id: UiSoundId }>).detail;
 *   });
 */
export function emitUiSound(id: UiSoundId): void {
  if (typeof window === 'undefined') return;
  window.dispatchEvent(new CustomEvent('stickverse-ui-sound', { detail: { id } }));
}
