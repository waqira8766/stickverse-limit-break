/** Button bitmask shared by keyboard, pad, touch and AI. */
export const BTN = {
  Left: 1 << 0,
  Right: 1 << 1,
  Up: 1 << 2,
  Down: 1 << 3,
  Light: 1 << 4,
  Heavy: 1 << 5,
  Special1: 1 << 6,
  Special2: 1 << 7,
  Special3: 1 << 8,
  Special4: 1 << 9,
  Block: 1 << 10,
  Dash: 1 << 11,
  Charge: 1 << 12,
  Ultimate: 1 << 13,
  Transform: 1 << 14,
  Pause: 1 << 15,
  Start: 1 << 16,
} as const;

export type ButtonKey = keyof typeof BTN;
export type ButtonMask = number;

export const EMPTY_INPUT: InputFrame = Object.freeze({ held: 0, pressed: 0, dirX: 0, dirY: 0 });

export interface InputFrame {
  readonly held: ButtonMask;
  readonly pressed: ButtonMask;
  /** Analog/digital horizontal intent, -1..1. */
  readonly dirX: number;
  /** Vertical intent, -1..1 (positive = down). */
  readonly dirY: number;
}

export interface RawInput {
  held: ButtonMask;
  /** Buttons tapped since the previous sample, including taps shorter than a tick. */
  latch: ButtonMask;
  dirX: number;
  dirY: number;
}

export interface InputSource {
  readonly kind: 'keyboard' | 'gamepad' | 'touch' | 'ai' | 'replay' | 'combined';
  readonly label: string;
  sample(): RawInput;
  pulse?(): RawInput;
  connected?(): boolean;
  dispose(): void;
}

export const isHeld = (frame: InputFrame, button: number): boolean => (frame.held & button) !== 0;
export const wasPressed = (frame: InputFrame, button: number): boolean => (frame.pressed & button) !== 0;

export function heldButtons(frame: InputFrame): ButtonKey[] {
  return (Object.keys(BTN) as ButtonKey[]).filter((key) => isHeld(frame, BTN[key]));
}

export class InputManager {
  private prevHeld = new WeakMap<InputSource, number>();
  last = new WeakMap<InputSource, InputFrame>();

  makeFrame(source: InputSource): InputFrame {
    const raw = source.sample();
    const prior = this.prevHeld.get(source) ?? 0;
    const pressed = (raw.held & ~prior) | raw.latch;
    this.prevHeld.set(source, raw.held);
    let dirX = raw.dirX;
    let dirY = raw.dirY;
    if (raw.held & BTN.Left) dirX -= 1;
    if (raw.held & BTN.Right) dirX += 1;
    if (raw.held & BTN.Up) dirY -= 1;
    if (raw.held & BTN.Down) dirY += 1;
    const frame: InputFrame = {
      held: raw.held,
      pressed,
      dirX: Math.max(-1, Math.min(1, dirX)),
      dirY: Math.max(-1, Math.min(1, dirY)),
    };
    this.last.set(source, frame);
    return frame;
  }

  reset(source?: InputSource): void {
    if (source) {
      this.prevHeld.delete(source);
      this.last.delete(source);
    }
  }
}

export function mergeRaw(a: RawInput, b: RawInput): RawInput {
  return {
    held: a.held | b.held,
    latch: a.latch | b.latch,
    dirX: Math.max(-1, Math.min(1, a.dirX + b.dirX)),
    dirY: Math.max(-1, Math.min(1, a.dirY + b.dirY)),
  };
}

export class CombinedSource implements InputSource {
  readonly kind = 'combined' as const;
  readonly label: string;
  readonly sources: InputSource[];
  constructor(label: string, sources: InputSource[]) {
    this.label = label;
    this.sources = sources;
  }
  sample(): RawInput {
    return this.sources.reduce<RawInput>((acc, source) => mergeRaw(acc, source.sample()), { held: 0, latch: 0, dirX: 0, dirY: 0 });
  }
  connected(): boolean {
    return this.sources.some((s) => s.connected?.() ?? true);
  }
  dispose(): void {
    for (const source of this.sources) source.dispose();
  }
}

/** Replays a scripted sequence of frames; used by tests and the attract mode. */
export class ReplaySource implements InputSource {
  readonly kind = 'replay' as const;
  readonly label = 'replay';
  private index = 0;
  constructor(private readonly frames: readonly InputFrame[]) {}
  sample(): RawInput {
    const frame = this.frames[Math.min(this.index, this.frames.length - 1)] ?? EMPTY_INPUT;
    this.index++;
    return { held: frame.held, latch: frame.pressed, dirX: frame.dirX, dirY: frame.dirY };
  }
  dispose(): void {
    this.index = 0;
  }
}
