import type { GameSettings } from '../core/Settings';
import type { ButtonKey } from '../input/InputFrame';
import { ALL_FIGHTER_IDS } from '../fighters/roster/Shared';
import type { FighterId as RosterId } from '../fighters/roster/Shared';

/** Every roster id, used to validate `rosterFighterId`. */
const ROSTER_ID_SET: ReadonlySet<string> = new Set(ALL_FIGHTER_IDS);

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

export type FighterId = string;
export type MatchMode = 'cpu' | 'local';

/**
 * Strict roster identity. `FighterId` is deliberately `string` so the UI can
 * preview legacy handcrafted fighters and pre-load placeholders without every
 * call site widening; `RosterFighterId` is the narrowed form for code that
 * needs a guaranteed member of the 25-fighter roster.
 */
export type RosterFighterId = RosterId;

export interface MatchConfig {
  p1: FighterId;
  p2: FighterId;
  mode: MatchMode;
  difficulty: AIDifficulty;
  /** Presentation stage id (StageManager); defaults to Celestial Torii. */
  stage?: string;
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

/** Narrow a UI id to the roster union, or `null` when it is not a roster fighter. */
export function rosterFighterId(id: string): RosterFighterId | null {
  return ROSTER_ID_SET.has(id) ? (id as RosterFighterId) : null;
}
