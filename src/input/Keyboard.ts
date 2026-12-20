import { BTN, type ButtonKey, type ButtonMask, type InputSource, type RawInput } from './InputFrame';

export type BindingMap = Record<ButtonKey, string[]>;

const P1_DEFAULT: BindingMap = {
  Left: ['KeyA'],
  Right: ['KeyD'],
  Up: ['KeyW'],
  Down: ['KeyS'],
  Light: ['KeyJ'],
  Heavy: ['KeyK'],
  Special1: ['KeyL'],
  Special2: ['KeyI'],
  Special3: ['KeyO'],
  Special4: ['KeyP'],
  Block: ['ShiftLeft'],
  Dash: ['Space'],
  Charge: ['KeyC'],
  Ultimate: ['KeyU'],
  Transform: ['KeyT'],
  Pause: ['Escape'],
  Start: ['Enter'],
};

const P2_DEFAULT: BindingMap = {
  Left: ['ArrowLeft'],
  Right: ['ArrowRight'],
  Up: ['ArrowUp'],
  Down: ['ArrowDown'],
  Light: ['Numpad1', 'Comma'],
  Heavy: ['Numpad2', 'Period'],
  Special1: ['Numpad4'],
  Special2: ['Numpad5'],
  Special3: ['Numpad7'],
  Special4: ['Numpad8'],
  Block: ['ShiftRight', 'Numpad0'],
  Dash: ['NumpadEnter'],
  Charge: ['Numpad3'],
  Ultimate: ['Numpad6'],
  Transform: ['Numpad9'],
  Pause: ['Backspace'],
  Start: ['NumpadAdd'],
};

const STORAGE_KEY = 'stickverse-bindings-v1';

export function defaultBindings(player: 0 | 1): BindingMap {
  return structuredClone(player === 0 ? P1_DEFAULT : P2_DEFAULT);
}

/**
 * Merges persisted bindings over the defaults, rejecting anything a corrupted or
 * hand-edited save could poison us with: unknown actions, non-array code lists and
 * non-string codes. An explicitly empty array is honored (the player unbound the
 * action); unknown keys fall back to their default binding.
 */
export function sanitizeBindings(player: 0 | 1, value: unknown): BindingMap {
  const out = defaultBindings(player);
  if (!value || typeof value !== 'object') return out;
  for (const [action, codes] of Object.entries(value as Record<string, unknown>)) {
    if (!(action in out)) continue;
    if (!Array.isArray(codes)) continue;
    const clean = Array.from(new Set(codes.filter((code): code is string => typeof code === 'string' && code.length > 0)));
    // An empty written array is an intentional unbind; an array that only
    // contained junk is corruption, so keep the default binding instead.
    if (codes.length > 0 && clean.length === 0) continue;
    out[action as ButtonKey] = clean;
  }
  return out;
}

export function loadBindings(player: 0 | 1): BindingMap {
  try {
    const raw = localStorage.getItem(`${STORAGE_KEY}-p${player + 1}`);
    if (raw) return sanitizeBindings(player, JSON.parse(raw));
  } catch {
    // Corrupt JSON or blocked storage: defaults are safe.
  }
  return defaultBindings(player);
}

export function saveBindings(player: 0 | 1, bindings: BindingMap): void {
  try {
    localStorage.setItem(`${STORAGE_KEY}-p${player + 1}`, JSON.stringify(bindings));
  } catch {
    // ignore
  }
}

export const KEY_LABELS: Record<string, string> = {
  KeyA: 'A', KeyB: 'B', KeyC: 'C', KeyD: 'D', KeyE: 'E', KeyF: 'F', KeyG: 'G', KeyH: 'H',
  KeyI: 'I', KeyJ: 'J', KeyK: 'K', KeyL: 'L', KeyM: 'M', KeyN: 'N', KeyO: 'O', KeyP: 'P',
  KeyQ: 'Q', KeyR: 'R', KeyS: 'S', KeyT: 'T', KeyU: 'U', KeyV: 'V', KeyW: 'W', KeyX: 'X',
  KeyY: 'Y', KeyZ: 'Z', ArrowLeft: '←', ArrowRight: '→', ArrowUp: '↑', ArrowDown: '↓',
  ShiftLeft: 'L-SHIFT', ShiftRight: 'R-SHIFT', Space: 'SPACE', Escape: 'ESC', Enter: 'ENTER',
  NumpadEnter: 'PAD ↵', NumpadAdd: 'PAD +', Numpad0: 'PAD 0', Numpad1: 'PAD 1', Numpad2: 'PAD 2',
  Numpad3: 'PAD 3', Numpad4: 'PAD 4', Numpad5: 'PAD 5', Numpad6: 'PAD 6', Numpad7: 'PAD 7',
  Numpad8: 'PAD 8', Numpad9: 'PAD 9', Comma: ',', Period: '.',
};

export function keyLabel(code: string): string {
  return KEY_LABELS[code] ?? code.replace(/^Key/, '').replace(/^Digit/, '');
}

const BLOCKED_KEYS = new Set(['Tab', 'F5', 'F12']);

/**
 * Physical-key source. Uses event.code so keyboard layout doesn't break binds.
 * Key repeats are ignored; taps shorter than one tick survive in `latch`.
 *
 * The class is DOM-optional: with no `window` (tests, workers) it still holds
 * state and is driven through the deterministic `simulateKey*` hooks.
 */
export class KeyboardSource implements InputSource {
  readonly kind = 'keyboard' as const;
  readonly label: string;
  private down = new Set<string>();
  private latch = 0;
  private enabled = true;
  private disposers: Array<() => void> = [];

  constructor(
    private bindings: BindingMap,
    label = 'Keyboard',
    private readonly onPause?: () => void,
  ) {
    this.label = label;
    if (typeof window === 'undefined' || typeof window.addEventListener !== 'function') return;
    const keyDown = (event: KeyboardEvent) => {
      if (!this.enabled) return;
      const target = event.target as HTMLElement | null;
      if (target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable)) return;
      // Blocked keys must not be preventDefault'ed (F5/F12/Tab keep browser behavior).
      if (BLOCKED_KEYS.has(event.code)) return;
      if (!this.actionForCode(event.code)) return;
      event.preventDefault();
      this.applyKey(event.code, event.repeat);
    };
    const keyUp = (event: KeyboardEvent) => {
      // Releases are processed even while disabled so a keydown that raced a
      // disable cannot leave the action stuck on.
      this.down.delete(event.code);
    };
    const blur = () => this.resetTransient();
    const visibility = () => {
      if (document.visibilityState === 'hidden') this.resetTransient();
    };
    window.addEventListener('keydown', keyDown, { passive: false });
    window.addEventListener('keyup', keyUp);
    window.addEventListener('blur', blur);
    const disposers: Array<() => void> = [
      () => window.removeEventListener('keydown', keyDown),
      () => window.removeEventListener('keyup', keyUp),
      () => window.removeEventListener('blur', blur),
    ];
    if (typeof document !== 'undefined' && typeof document.addEventListener === 'function') {
      document.addEventListener('visibilitychange', visibility);
      disposers.push(() => document.removeEventListener('visibilitychange', visibility));
    }
    this.disposers.push(...disposers);
  }

  /** Shared keydown state mutation for the DOM listener and the test hooks. */
  private applyKey(code: string, repeat: boolean): void {
    if (!this.enabled || BLOCKED_KEYS.has(code)) return;
    const action = this.actionForCode(code);
    if (!action) return;
    if (action === 'Pause') {
      // OS autorepeat must not toggle pause repeatedly; drop taps queued before
      // the pause so they cannot fire as phantom presses on unpause.
      if (!repeat) {
        this.onPause?.();
        this.latch = 0;
      }
      return;
    }
    if (!this.down.has(code)) this.latch |= BTN[action];
    this.down.add(code);
  }

  /** Deterministic keydown for tests/replay; mirrors the DOM listener minus target checks. */
  simulateKeyDown(code: string, repeat = false): void {
    this.applyKey(code, repeat);
  }

  /** Deterministic keyup for tests/replay; always clears the held code. */
  simulateKeyUp(code: string): void {
    this.down.delete(code);
  }

  /** Simulates the window losing focus; drops held keys and pending taps. */
  simulateBlur(): void {
    this.resetTransient();
  }

  /** Drops held keys and pending taps (blur, visibility loss, disable). */
  resetTransient(): void {
    this.down.clear();
    this.latch = 0;
  }

  setBindings(bindings: BindingMap): void {
    this.bindings = bindings;
  }

  setEnabled(enabled: boolean): void {
    if (this.enabled === enabled) return;
    this.enabled = enabled;
    // A disabled source must not leak held keys or queued taps into a later enable.
    this.down.clear();
    this.latch = 0;
  }

  actionForCode(code: string): ButtonKey | null {
    for (const [action, codes] of Object.entries(this.bindings) as Array<[ButtonKey, string[]]>) {
      if (Array.isArray(codes) && codes.includes(code)) return action;
    }
    return null;
  }

  sample(): RawInput {
    // Pause is callback-driven; Start travels with the normal mask so the
    // contract matches touch/gamepad consumers.
    let held: ButtonMask = 0;
    for (const action of Object.keys(this.bindings) as ButtonKey[]) {
      if (action === 'Pause') continue;
      if (this.bindings[action].some((code) => this.down.has(code))) held |= BTN[action];
    }
    const latch = this.latch;
    this.latch = 0;
    return { held, latch, dirX: 0, dirY: 0 };
  }

  dispose(): void {
    this.disposers.forEach((fn) => fn());
    this.disposers.length = 0;
    this.resetTransient();
  }
}
