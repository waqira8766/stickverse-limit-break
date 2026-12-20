import { BTN, type ButtonMask, type InputSource, type RawInput } from './InputFrame';

/** Radial deadzone for the left stick; smaller values are hardware drift. */
export const DEFAULT_STICK_DEADZONE = 0.22;

/** Deadzones above this would swallow most of the stick's throw. */
const MAX_STICK_DEADZONE = 0.95;

/** Analog buttons (triggers) count as pressed once they pass this value. */
const BUTTON_VALUE_THRESHOLD = 0.5;

/**
 * W3C standard-mapping button index -> game intent.
 *
 * Triggers are buttons 6/7 on the standard mapping, so they arrive as Charge and
 * Ultimate. Button 9 is Start on the pad and also drives the optional pause hook;
 * the UI can decide what Pause means outside a match.
 */
export const STANDARD_BUTTON_BITS: readonly ButtonMask[] = [
  BTN.Light, // 0  south face
  BTN.Heavy, // 1  east face
  BTN.Special1, // 2  west face
  BTN.Special2, // 3  north face
  BTN.Block, // 4  left shoulder
  BTN.Dash, // 5  right shoulder
  BTN.Charge, // 6  left trigger
  BTN.Ultimate, // 7  right trigger
  BTN.Transform, // 8  back/select
  BTN.Pause, // 9  start
  BTN.Special3, // 10 left stick click
  BTN.Special4, // 11 right stick click
  BTN.Up, // 12 dpad up
  BTN.Down, // 13 dpad down
  BTN.Left, // 14 dpad left
  BTN.Right, // 15 dpad right
];

/**
 * Chrome exposes `gamepadbuttondown` as an experimental event. It lets a tap that
 * starts and ends between two fixed ticks still reach the latch. The listener is
 * registered by name and ignored by browsers that do not implement it.
 */
interface GamepadButtonDownEventLike extends Event {
  readonly button?: number;
  readonly gamepad?: Gamepad;
}

/** Structural view of a pad so the mapping helpers run on synthetic state in tests. */
export interface PadSnapshot {
  readonly buttons?: ReadonlyArray<{ readonly pressed?: boolean; readonly value?: number } | undefined>;
  readonly axes?: ReadonlyArray<number>;
}

function emptyRaw(): RawInput {
  return { held: 0, latch: 0, dirX: 0, dirY: 0 };
}

function readGamepads(): Array<Gamepad | null> {
  if (typeof navigator === 'undefined' || typeof navigator.getGamepads !== 'function') return [];
  try {
    const pads = navigator.getGamepads();
    return pads ? Array.from(pads) : [];
  } catch {
    // Some privacy modes reject gamepad access; treat that as "no pad".
    return [];
  }
}

function isUsablePad(pad: Gamepad | null | undefined): pad is Gamepad {
  return pad !== null && pad !== undefined && pad.connected !== false;
}

function findPad(playerIndex: number): Gamepad | null {
  const pads = readGamepads();
  const exact = pads.find((pad): pad is Gamepad => isUsablePad(pad) && pad.index === playerIndex);
  if (exact) return exact;
  const slot = pads[playerIndex];
  if (isUsablePad(slot)) return slot;
  // Single-player convenience: P1 may use a pad whose browser index is sparse
  // (e.g. only index 3 is connected). P2 never falls back, so two players cannot
  // accidentally bind the same pad.
  if (playerIndex !== 0) return null;
  return pads.find(isUsablePad) ?? null;
}

function isButtonDown(button: { pressed?: boolean; value?: number } | undefined): boolean {
  if (!button) return false;
  return button.pressed === true || (button.value ?? 0) > BUTTON_VALUE_THRESHOLD;
}

function clampUnit(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.max(-1, Math.min(1, value));
}

/** Clamps a requested deadzone into the useful [0, 0.95] range; junk falls back to the default. */
export function clampDeadzone(value: number): number {
  if (!Number.isFinite(value)) return DEFAULT_STICK_DEADZONE;
  return Math.max(0, Math.min(MAX_STICK_DEADZONE, value));
}

/**
 * Radial deadzone on the left stick. Inside the radius the stick reads neutral;
 * outside it, the analog throw is preserved (InputManager clamps the final frame).
 */
export function applyStickDeadzone(x: number, y: number, deadzone: number): { dirX: number; dirY: number } {
  const cx = clampUnit(x);
  const cy = clampUnit(y);
  if (Math.hypot(cx, cy) <= Math.max(0, deadzone)) return { dirX: 0, dirY: 0 };
  return { dirX: cx, dirY: cy };
}

/** Standard-mapping button list -> intent bitmask. Extra/home buttons are ignored. */
export function readPadButtons(buttons: PadSnapshot['buttons']): ButtonMask {
  let held: ButtonMask = 0;
  const count = Math.min(buttons?.length ?? 0, STANDARD_BUTTON_BITS.length);
  for (let index = 0; index < count; index++) {
    if (isButtonDown(buttons?.[index])) held |= STANDARD_BUTTON_BITS[index] ?? 0;
  }
  return held;
}

/**
 * Pure pad polling step, shared by `GamepadSource.sample()` and tests:
 * edges come from `held & ~prevHeld`, plus any event-latched taps.
 */
export function readPadRaw(pad: PadSnapshot, prevHeld: ButtonMask, eventLatch: ButtonMask, deadzone: number = DEFAULT_STICK_DEADZONE): RawInput {
  const held = readPadButtons(pad.buttons);
  const axes = pad.axes ?? [];
  const { dirX, dirY } = applyStickDeadzone(axes[0] ?? 0, axes[1] ?? 0, deadzone);
  return { held, latch: (held & ~prevHeld) | eventLatch, dirX, dirY };
}

export interface GamepadSourceOptions {
  /** Left-stick radial deadzone; defaults to {@link DEFAULT_STICK_DEADZONE}. */
  deadzone?: number;
  /** Invoked once per rising edge of the pad's Start/Pause button. */
  onPause?: () => void;
}

/**
 * Polled standard-mapping gamepad source. Sampling is edge-based: buttons that
 * became held since the previous sample are reported through `latch`, which
 * InputManager folds into the frame's `pressed` mask exactly once.
 *
 * Disconnect, disable and lost-focus paths all drop held/latched state so a
 * removed pad can never leave an input stuck on.
 */
export class GamepadSource implements InputSource {
  readonly kind = 'gamepad' as const;
  readonly label: string;
  readonly playerIndex: number;
  private deadzone: number;
  private readonly onPause?: () => void;
  private enabled = true;
  private lastHeld: ButtonMask = 0;
  private eventLatch: ButtonMask = 0;
  /** Set while the Start/Pause button is physically down; dedupes event vs poll reporting. */
  private pauseDown = false;
  private readonly disposers: Array<() => void> = [];

  constructor(playerIndex = 0, options: GamepadSourceOptions = {}) {
    this.playerIndex = Number.isFinite(playerIndex) ? Math.max(0, Math.trunc(playerIndex)) : 0;
    this.label = `Gamepad ${this.playerIndex + 1}`;
    this.deadzone = clampDeadzone(options.deadzone ?? DEFAULT_STICK_DEADZONE);
    this.onPause = options.onPause;
    this.attachButtonEvents();
  }

  setDeadzone(deadzone: number): void {
    this.deadzone = clampDeadzone(deadzone);
  }

  getDeadzone(): number {
    return this.deadzone;
  }

  setEnabled(enabled: boolean): void {
    if (this.enabled === enabled) return;
    this.enabled = enabled;
    this.resetTransient();
  }

  connected(): boolean {
    return findPad(this.playerIndex) !== null;
  }

  sample(): RawInput {
    if (!this.enabled) return emptyRaw();

    const pad = findPad(this.playerIndex);
    if (!pad) {
      // Forget the previous pad's state so a reconnect starts with a clean edge.
      this.resetTransient();
      return emptyRaw();
    }

    const raw = readPadRaw(pad, this.lastHeld, this.eventLatch, this.deadzone);
    this.lastHeld = raw.held;
    this.eventLatch = 0;

    // Poll-based Pause edge; the event listener pre-latches it when available.
    if ((raw.held & BTN.Pause) !== 0) {
      if (!this.pauseDown) {
        this.pauseDown = true;
        this.onPause?.();
      }
    } else {
      this.pauseDown = false;
    }
    return raw;
  }

  dispose(): void {
    for (const remove of this.disposers) remove();
    this.disposers.length = 0;
    this.resetTransient();
    this.enabled = false;
  }

  /** Drops latched/edge state; held buttons re-report cleanly on the next poll. */
  private resetTransient(): void {
    this.lastHeld = 0;
    this.eventLatch = 0;
    this.pauseDown = false;
  }

  private attachButtonEvents(): void {
    if (typeof window === 'undefined' || typeof window.addEventListener !== 'function') return;
    const target = window;
    const onButtonDown = (event: Event): void => {
      if (!this.enabled) return;
      const detail = event as GamepadButtonDownEventLike;
      const pad = detail.gamepad;
      const button = detail.button;
      if (!pad || typeof button !== 'number') return;
      const active = findPad(this.playerIndex);
      if (!active || active.index !== pad.index) return;
      const bit = STANDARD_BUTTON_BITS[button] ?? 0;
      if (bit === BTN.Pause) {
        // Report Pause through the event path too (it works while the fixed loop
        // is paused); sample() dedupes via pauseDown.
        if (!this.pauseDown) {
          this.pauseDown = true;
          this.onPause?.();
        }
        return;
      }
      if (bit !== 0) this.eventLatch |= bit;
    };
    const onDisconnected = (event: Event): void => {
      const pad = (event as GamepadEvent).gamepad;
      // Clear edges for our slot so no button stays stuck between polls. The
      // next sample() also self-heals when the pad is simply gone.
      if (pad && pad.index === this.playerIndex) this.resetTransient();
    };
    target.addEventListener('gamepadbuttondown', onButtonDown);
    target.addEventListener('gamepaddisconnected', onDisconnected);
    this.disposers.push(
      () => target.removeEventListener('gamepadbuttondown', onButtonDown),
      () => target.removeEventListener('gamepaddisconnected', onDisconnected),
    );
  }
}
