import { BTN, type ButtonKey, type ButtonMask, type InputSource, type RawInput } from './InputFrame';

/**
 * Neutral-radius bounds accepted by `setDeadzone`. The upper bound is the
 * original fixed deadzone, so sources that never opt in keep their shipped feel.
 */
export const STICK_DEADZONE_RANGE = { min: 0.05, max: 0.35 } as const;

export interface TouchSourceOptions {
  /** Neutral stick radius in normalized units, clamped to `STICK_DEADZONE_RANGE`. */
  deadzone?: number;
}

export type PreferredInputHint = 'touch' | 'gamepad' | 'keyboard';

function emptyRaw(): RawInput {
  return { held: 0, latch: 0, dirX: 0, dirY: 0 };
}

function clampUnit(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.max(-1, Math.min(1, value));
}

/**
 * True for phones/tablets and other touch-first devices. Combines the primary
 * pointer media query with touch-point capability; safe to call during SSR.
 */
export function isTouchDevice(): boolean {
  if (typeof window === 'undefined') return false;
  let coarse = false;
  if (typeof window.matchMedia === 'function') {
    try {
      coarse = window.matchMedia('(pointer: coarse)').matches;
    } catch {
      // Embedded browsers can reject media queries; fall through to touch points.
    }
  }
  const touchPoints = typeof navigator !== 'undefined' && navigator.maxTouchPoints > 0;
  return coarse || touchPoints || 'ontouchstart' in window;
}

function hasGamepad(): boolean {
  if (typeof navigator === 'undefined' || typeof navigator.getGamepads !== 'function') return false;
  try {
    const pads = navigator.getGamepads();
    if (!pads) return false;
    for (const pad of pads) {
      if (pad && pad.connected !== false) return true;
    }
  } catch {
    // Blocked gamepad access is simply "no pad available".
  }
  return false;
}

/** Best default control scheme for the current device, used by menus/tutorials. */
export function getPreferredInputHint(): PreferredInputHint {
  if (isTouchDevice()) return 'touch';
  if (hasGamepad()) return 'gamepad';
  return 'keyboard';
}

/**
 * Touch source driven by the DOM touch controls. The UI owns hit testing and calls
 * `setStick`/`setButton`; this class only keeps deterministic input state, so it
 * also works in tests and never installs pointer handlers that could fight the UI.
 *
 * Button presses are latched immediately. A tap that begins and ends between two
 * fixed ticks therefore still lands in exactly one InputFrame. Stick movement is
 * intentionally not latched: holding produces held direction bits, releasing
 * clears them.
 */
export class TouchSource implements InputSource {
  readonly kind = 'touch' as const;
  readonly label: string;
  private buttonHeld: ButtonMask = 0;
  private stickHeld: ButtonMask = 0;
  private latch: ButtonMask = 0;
  private dirX = 0;
  private dirY = 0;
  private enabled: boolean;
  private deadzone: number = STICK_DEADZONE_RANGE.max;
  private readonly disposers: Array<() => void> = [];

  constructor(label = 'Touch', options: TouchSourceOptions = {}) {
    this.label = label;
    this.enabled = isTouchDevice();
    if (options.deadzone !== undefined) this.setDeadzone(options.deadzone);
    this.attachSafetyListeners();
  }

  /**
   * Sets the neutral stick radius. Pure configuration for the deterministic
   * sample step: same inputs at the same deadzone always yield the same bits,
   * and changing it mid-match is safe because it only thresholds stateless math.
   */
  setDeadzone(deadzone: number): void {
    const value = Number(deadzone);
    if (!Number.isFinite(value)) return;
    this.deadzone = Math.min(STICK_DEADZONE_RANGE.max, Math.max(STICK_DEADZONE_RANGE.min, value));
  }

  getDeadzone(): number {
    return this.deadzone;
  }

  setEnabled(enabled: boolean): void {
    if (this.enabled === enabled) return;
    this.enabled = enabled;
    this.clearAll();
  }

  connected(): boolean {
    return this.enabled || isTouchDevice();
  }

  /**
   * Accepts a normalized [-1,1] stick vector with positive `y` pointing down.
   * Direction bits exist for digital consumers (combos, movement intents) while
   * `dirX/dirY` keep the original analog values.
   */
  setStick(x: number, y: number): void {
    if (!this.enabled) return;
    const cx = clampUnit(x);
    const cy = clampUnit(y);
    const active = Math.hypot(cx, cy) > this.deadzone;
    this.dirX = active ? cx : 0;
    this.dirY = active ? cy : 0;
    this.stickHeld = 0;
    if (!active) return;
    if (cx < 0) this.stickHeld |= BTN.Left;
    else if (cx > 0) this.stickHeld |= BTN.Right;
    if (cy < 0) this.stickHeld |= BTN.Up;
    else if (cy > 0) this.stickHeld |= BTN.Down;
  }

  /**
   * Adds/removes a button and latches the press. Releasing before the next sample
   * does not erase the latch, so quick taps survive.
   */
  setButton(button: keyof typeof BTN, pressed: boolean): void {
    if (!this.enabled) return;
    const bit = BTN[button];
    if (typeof bit !== 'number' || bit === 0) return;
    if (pressed) {
      if ((this.buttonHeld & bit) === 0) this.latch |= bit;
      this.buttonHeld |= bit;
    } else {
      this.buttonHeld &= ~bit;
    }
  }

  clearAll(): void {
    this.buttonHeld = 0;
    this.stickHeld = 0;
    this.latch = 0;
    this.dirX = 0;
    this.dirY = 0;
  }

  getActiveButtons(): ButtonKey[] {
    if (!this.enabled) return [];
    const held = this.buttonHeld | this.stickHeld;
    return (Object.keys(BTN) as ButtonKey[]).filter((key) => (held & BTN[key]) !== 0);
  }

  sample(): RawInput {
    if (!this.enabled) return emptyRaw();
    const latch = this.latch;
    this.latch = 0;
    return {
      held: this.buttonHeld | this.stickHeld,
      latch,
      dirX: this.dirX,
      dirY: this.dirY,
    };
  }

  dispose(): void {
    for (const remove of this.disposers) remove();
    this.disposers.length = 0;
    this.clearAll();
    this.enabled = false;
  }

  private attachSafetyListeners(): void {
    if (typeof window === 'undefined' || typeof window.addEventListener !== 'function') return;
    const target = window;
    // A backgrounded tab or lost pointer sequence must not leave a button stuck on.
    const onBlur = (): void => this.clearAll();
    target.addEventListener('blur', onBlur);
    this.disposers.push(() => target.removeEventListener('blur', onBlur));

    if (typeof document !== 'undefined' && typeof document.addEventListener === 'function') {
      const doc = document;
      const onVisibilityChange = (): void => {
        if (doc.visibilityState === 'hidden') this.clearAll();
      };
      doc.addEventListener('visibilitychange', onVisibilityChange);
      this.disposers.push(() => doc.removeEventListener('visibilitychange', onVisibilityChange));
    }
  }
}
