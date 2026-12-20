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

export function loadBindings(player: 0 | 1): BindingMap {
  try {
    const raw = localStorage.getItem(`${STORAGE_KEY}-p${player + 1}`);
    if (raw) {
      const parsed = JSON.parse(raw) as Partial<BindingMap>;
      return { ...defaultBindings(player), ...parsed };
    }
  } catch {
    // ignore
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
    const keyDown = (event: KeyboardEvent) => {
      if (!this.enabled) return;
      const target = event.target as HTMLElement | null;
      if (target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable)) return;
      if (BLOCKED_KEYS.has(event.code)) return;
      const action = this.actionForCode(event.code);
      if (!action) return;
      event.preventDefault();
      if (action === 'Pause') {
        if (!event.repeat) this.onPause?.();
        return;
      }
      if (!this.down.has(event.code)) this.latch |= BTN[action];
      this.down.add(event.code);
    };
    const keyUp = (event: KeyboardEvent) => {
      this.down.delete(event.code);
    };
    const blur = () => this.down.clear();
    window.addEventListener('keydown', keyDown, { passive: false });
    window.addEventListener('keyup', keyUp);
    window.addEventListener('blur', blur);
    this.disposers.push(
      () => window.removeEventListener('keydown', keyDown),
      () => window.removeEventListener('keyup', keyUp),
      () => window.removeEventListener('blur', blur),
    );
  }

  setBindings(bindings: BindingMap): void {
    this.bindings = bindings;
  }

  setEnabled(enabled: boolean): void {
    this.enabled = enabled;
    if (!enabled) this.down.clear();
  }

  actionForCode(code: string): ButtonKey | null {
    for (const [action, codes] of Object.entries(this.bindings) as Array<[ButtonKey, string[]]>) {
      if (codes.includes(code)) return action;
    }
    return null;
  }

  sample(): RawInput {
    let held: ButtonMask = 0;
    for (const action of Object.keys(this.bindings) as ButtonKey[]) {
      if (action === 'Pause' || action === 'Start') continue;
      if (this.bindings[action].some((code) => this.down.has(code))) held |= BTN[action];
    }
    const latch = this.latch;
    this.latch = 0;
    return { held, latch, dirX: 0, dirY: 0 };
  }

  dispose(): void {
    this.disposers.forEach((fn) => fn());
    this.down.clear();
  }
}
