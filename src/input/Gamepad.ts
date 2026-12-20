import { BTN, type ButtonMask, type InputSource, type RawInput } from './InputFrame';

/** Radial deadzone for the left stick; smaller values are hardware drift. */
const STICK_DEADZONE = 0.22;

/** Analog buttons (triggers) count as pressed once they pass this value. */
const BUTTON_VALUE_THRESHOLD = 0.5;

/**
 * W3C standard-mapping button index -> game intent.
 *
 * Triggers are buttons 6/7 on the standard mapping, so they arrive as Charge and
 * Ultimate. Button 9 is Start on the pad but only the Pause intent is exposed; the
 * UI can decide what Pause means outside a match.
 */
const BUTTON_BITS: readonly ButtonMask[] = [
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

function isButtonDown(button: GamepadButton | undefined): boolean {
  if (!button) return false;
  return button.pressed === true || button.value > BUTTON_VALUE_THRESHOLD;
}

function clampUnit(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.max(-1, Math.min(1, value));
}

function readStick(pad: Gamepad): { dirX: number; dirY: number } {
  const axes = pad.axes ?? [];
  const x = clampUnit(axes[0] ?? 0);
  const y = clampUnit(axes[1] ?? 0);
  if (Math.hypot(x, y) <= STICK_DEADZONE) return { dirX: 0, dirY: 0 };
  // Preserve the analog throw; InputManager clamps the final frame. Dpad directions
  // are the only source of held direction bits so the stick stays truly analog.
  return { dirX: x, dirY: y };
}

/**
 * Polled standard-mapping gamepad source. Sampling is edge-based: buttons that
 * became held since the previous sample are reported through `latch`, which
 * InputManager folds into the frame's `pressed` mask exactly once.
 */
export class GamepadSource implements InputSource {
  readonly kind = 'gamepad' as const;
  readonly label: string;
  readonly playerIndex: number;
  private enabled = true;
  private lastHeld: ButtonMask = 0;
  private eventLatch: ButtonMask = 0;
  private readonly disposers: Array<() => void> = [];

  constructor(playerIndex = 0) {
    this.playerIndex = Number.isFinite(playerIndex) ? Math.max(0, Math.trunc(playerIndex)) : 0;
    this.label = `Gamepad ${this.playerIndex + 1}`;
    this.attachButtonEvents();
  }

  setEnabled(enabled: boolean): void {
    if (this.enabled === enabled) return;
    this.enabled = enabled;
    this.lastHeld = 0;
    this.eventLatch = 0;
  }

  connected(): boolean {
    return findPad(this.playerIndex) !== null;
  }

  sample(): RawInput {
    if (!this.enabled) return emptyRaw();

    const pad = findPad(this.playerIndex);
    if (!pad) {
      // Forget the previous pad's state so a reconnect starts with a clean edge.
      this.lastHeld = 0;
      this.eventLatch = 0;
      return emptyRaw();
    }

    const buttons = pad.buttons ?? [];
    let held: ButtonMask = 0;
    const count = Math.min(buttons.length, BUTTON_BITS.length);
    for (let index = 0; index < count; index++) {
      if (isButtonDown(buttons[index])) held |= BUTTON_BITS[index] ?? 0;
    }

    const { dirX, dirY } = readStick(pad);
    const latch = (held & ~this.lastHeld) | this.eventLatch;
    this.lastHeld = held;
    this.eventLatch = 0;
    return { held, latch, dirX, dirY };
  }

  dispose(): void {
    for (const remove of this.disposers) remove();
    this.disposers.length = 0;
    this.lastHeld = 0;
    this.eventLatch = 0;
    this.enabled = false;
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
      const bit = BUTTON_BITS[button] ?? 0;
      if (bit !== 0) this.eventLatch |= bit;
    };
    target.addEventListener('gamepadbuttondown', onButtonDown);
    this.disposers.push(() => target.removeEventListener('gamepadbuttondown', onButtonDown));
  }
}
