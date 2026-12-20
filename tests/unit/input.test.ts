import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  BTN,
  CombinedSource,
  EMPTY_INPUT,
  InputManager,
  ReplaySource,
  mergeRaw,
  type ButtonKey,
  type InputSource,
  type RawInput,
} from '../../src/input/InputFrame';
import {
  KEY_LABELS,
  KeyboardSource,
  defaultBindings,
  keyLabel,
  loadBindings,
  sanitizeBindings,
  saveBindings,
  type BindingMap,
} from '../../src/input/Keyboard';
import {
  DEFAULT_STICK_DEADZONE,
  GamepadSource,
  STANDARD_BUTTON_BITS,
  applyStickDeadzone,
  clampDeadzone,
  readPadButtons,
  readPadRaw,
  type PadSnapshot,
} from '../../src/input/Gamepad';
import { TouchSource } from '../../src/input/Touch';

const ALL_ACTIONS = Object.keys(BTN) as ButtonKey[];

/** Records scripted RawInput samples; simulates AI/replay-style sources. */
function scriptedSource(samples: RawInput[]): InputSource {
  let index = 0;
  return {
    kind: 'ai',
    label: 'scripted',
    sample: () => {
      const raw = samples[Math.min(index, samples.length - 1)] ?? { held: 0, latch: 0, dirX: 0, dirY: 0 };
      index++;
      return raw;
    },
    dispose: () => {},
  };
}

function raw(held = 0, latch = 0, dirX = 0, dirY = 0): RawInput {
  return { held, latch, dirX, dirY };
}

/** Synthetic pad shaped like the DOM Gamepad the mapping helpers consume. */
function makePad(index: number, buttons: Array<{ pressed?: boolean; value?: number }>, axes: number[] = []): Gamepad {
  return { index, connected: true, buttons, axes, mapping: 'standard' } as unknown as Gamepad;
}

/** Mutable 16-button array with every button released. */
function relaxedButtons(): Array<{ pressed?: boolean; value?: number }> {
  return new Array(16).fill({ pressed: false, value: 0 });
}

type StoredPad = Gamepad & { connected: boolean };

function stubPads(pads: Array<StoredPad | null>): void {
  vi.stubGlobal('navigator', { getGamepads: () => pads } as unknown as Navigator);
}

function stubStorage(store: Record<string, string>): void {
  vi.stubGlobal('localStorage', {
    getItem: (key: string) => (key in store ? store[key] : null),
    setItem: (key: string, value: string) => {
      store[key] = value;
    },
    removeItem: (key: string) => {
      delete store[key];
    },
  } as Storage);
}

beforeEach(() => {
  vi.unstubAllGlobals();
});

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('button contract', () => {
  it('assigns a unique bit to every action', () => {
    const bits = Object.values(BTN);
    expect(new Set(bits).size).toBe(bits.length);
    for (const bit of bits) expect(bit).toBeGreaterThan(0);
  });

  it('maps all 17 actions across keyboard bindings for both players', () => {
    for (const player of [0, 1] as const) {
      const bindings = defaultBindings(player);
      for (const action of ALL_ACTIONS) {
        expect(Array.isArray(bindings[action]), action).toBe(true);
        expect(bindings[action].length, action).toBeGreaterThan(0);
      }
    }
  });

  it('keeps P1 and P2 default bindings disjoint', () => {
    const p1 = Object.values(defaultBindings(0)).flat();
    const p2 = Object.values(defaultBindings(1)).flat();
    expect(p1.filter((code) => p2.includes(code))).toEqual([]);
  });

  it('maps standard gamepad buttons to intents', () => {
    expect(STANDARD_BUTTON_BITS[0]).toBe(BTN.Light);
    expect(STANDARD_BUTTON_BITS[1]).toBe(BTN.Heavy);
    expect(STANDARD_BUTTON_BITS[4]).toBe(BTN.Block);
    expect(STANDARD_BUTTON_BITS[6]).toBe(BTN.Charge);
    expect(STANDARD_BUTTON_BITS[7]).toBe(BTN.Ultimate);
    expect(STANDARD_BUTTON_BITS[9]).toBe(BTN.Pause);
    expect(STANDARD_BUTTON_BITS[12]).toBe(BTN.Up);
    expect(STANDARD_BUTTON_BITS[13]).toBe(BTN.Down);
    expect(STANDARD_BUTTON_BITS[14]).toBe(BTN.Left);
    expect(STANDARD_BUTTON_BITS[15]).toBe(BTN.Right);
    expect(STANDARD_BUTTON_BITS).toHaveLength(16);
  });

  it('labels keys for the remap UI', () => {
    expect(keyLabel('KeyJ')).toBe('J');
    expect(keyLabel('ArrowLeft')).toBe(KEY_LABELS.ArrowLeft);
    expect(keyLabel('Numpad5')).toBe(KEY_LABELS.Numpad5);
    expect(keyLabel('Minus')).toBe('Minus');
  });
});

describe('InputManager edge detection', () => {
  it('reports a pressed edge exactly once per hold', () => {
    const manager = new InputManager();
    const source = scriptedSource([raw(BTN.Light), raw(BTN.Light), raw(0), raw(BTN.Light)]);

    const first = manager.makeFrame(source);
    expect(first.held).toBe(BTN.Light);
    expect(first.pressed).toBe(BTN.Light);

    const second = manager.makeFrame(source);
    expect(second.held).toBe(BTN.Light);
    expect(second.pressed).toBe(0);

    expect(manager.makeFrame(source).held).toBe(0);
    expect(manager.makeFrame(source).pressed).toBe(BTN.Light);
  });

  it('folds one-shot latches into pressed without holding', () => {
    const manager = new InputManager();
    const source = scriptedSource([raw(0, BTN.Heavy), raw(0, BTN.Heavy)]);

    const first = manager.makeFrame(source);
    expect(first.pressed).toBe(BTN.Heavy);
    expect(first.held).toBe(0);

    // A repeated latch still reports: it means "tapped again since last sample".
    expect(manager.makeFrame(source).pressed).toBe(BTN.Heavy);
  });

  it('derives digital direction from held bits and clamps analog sum', () => {
    const manager = new InputManager();
    const source = scriptedSource([raw(BTN.Left | BTN.Up, 0, 0.5, -0.25)]);
    const frame = manager.makeFrame(source);
    expect(frame.dirX).toBe(-0.5); // -1 digital + 0.5 analog
    expect(frame.dirY).toBe(-1); // -1 digital - 0.25 analog, clamped to [-1, 1]

    const diagonal = manager.makeFrame(scriptedSource([raw(BTN.Right | BTN.Down, 0, 1, 1)]));
    expect(diagonal.dirX).toBe(1);
    expect(diagonal.dirY).toBe(1);
  });

  it('tracks edges per source independently', () => {
    const manager = new InputManager();
    const a = scriptedSource([raw(BTN.Light), raw(BTN.Light)]);
    const b = scriptedSource([raw(BTN.Light), raw(BTN.Light)]);
    expect(manager.makeFrame(a).pressed).toBe(BTN.Light);
    expect(manager.makeFrame(b).pressed).toBe(BTN.Light);
    expect(manager.makeFrame(a).pressed).toBe(0);
    expect(manager.makeFrame(b).pressed).toBe(0);
  });

  it('reset() re-arms edges after a rematch or source swap', () => {
    const manager = new InputManager();
    const source = scriptedSource([raw(BTN.Light), raw(BTN.Light)]);
    expect(manager.makeFrame(source).pressed).toBe(BTN.Light);
    manager.reset(source);
    expect(manager.makeFrame(source).pressed).toBe(BTN.Light);
  });

  it('never mutates the frozen empty frame', () => {
    expect(Object.isFrozen(EMPTY_INPUT)).toBe(true);
    expect(EMPTY_INPUT.held).toBe(0);
    expect(EMPTY_INPUT.pressed).toBe(0);
  });
});

describe('mergeRaw and CombinedSource', () => {
  it('ORs masks and sums directions with clamping', () => {
    const merged = mergeRaw(raw(BTN.Light, BTN.Dash, 0.4, -1), raw(BTN.Block, BTN.Dash, 1, 0.5));
    expect(merged.held).toBe(BTN.Light | BTN.Block);
    expect(merged.latch).toBe(BTN.Dash);
    expect(merged.dirX).toBe(1); // 0.4 + 1 clamped
    expect(merged.dirY).toBe(-0.5);
  });

  it('merges keyboard and pad samples with independent latches intact', () => {
    const keyboard = scriptedSource([raw(BTN.Left, BTN.Light)]);
    const pad = scriptedSource([raw(BTN.Block, 0, 0.6)]);
    const combined = new CombinedSource('test', [keyboard, pad]);
    const merged = combined.sample();
    expect(merged.held).toBe(BTN.Left | BTN.Block);
    expect(merged.latch).toBe(BTN.Light);
    expect(merged.dirX).toBe(0.6);
  });

  it('reports connected() only when at least one member is connected', () => {
    const off: InputSource = { kind: 'gamepad', label: 'pad', sample: () => raw(), connected: () => false, dispose: () => {} };
    const on: InputSource = { kind: 'keyboard', label: 'kb', sample: () => raw(), connected: () => true, dispose: () => {} };
    expect(new CombinedSource('x', [off]).connected()).toBe(false);
    expect(new CombinedSource('x', [off, on]).connected()).toBe(true);
    // Sources without a connected() contract default to available (AI, replay).
    expect(new CombinedSource('x', [{ kind: 'ai', label: 'ai', sample: () => raw(), dispose: () => {} }]).connected()).toBe(true);
  });

  it('disposes all member sources', () => {
    const disposed: string[] = [];
    const a: InputSource = { kind: 'keyboard', label: 'a', sample: () => raw(), dispose: () => disposed.push('a') };
    const b: InputSource = { kind: 'gamepad', label: 'b', sample: () => raw(), dispose: () => disposed.push('b') };
    new CombinedSource('x', [a, b]).dispose();
    expect(disposed).toEqual(['a', 'b']);
  });
});

describe('ReplaySource', () => {
  it('replays frames as latch, holds the last frame, and rewinds on dispose', () => {
    const frames = [
      { held: BTN.Left, pressed: BTN.Light, dirX: -1, dirY: 0 },
      { held: 0, pressed: BTN.Heavy, dirX: 0, dirY: 0 },
    ];
    const replay = new ReplaySource(frames);
    expect(replay.sample()).toEqual(raw(BTN.Left, BTN.Light, -1, 0));
    expect(replay.sample()).toEqual(raw(0, BTN.Heavy, 0, 0));
    expect(replay.sample()).toEqual(raw(0, BTN.Heavy, 0, 0)); // holds last
    replay.dispose();
    expect(replay.sample()).toEqual(raw(BTN.Left, BTN.Light, -1, 0)); // rewound
  });
});

describe('binding persistence', () => {
  it('sanitizes corrupt saves back to safe bindings', () => {
    const corrupt = {
      Left: 'KeyZ', // string, not array
      Right: [123, null], // non-string codes
      Light: ['KeyQ', 'KeyQ', ''], // duplicates and empties
      Heavy: 'not-an-array',
      Bogus: ['KeyX'], // unknown action
      Special1: [], // explicit unbind is honored
    };
    const cleaned = sanitizeBindings(0, corrupt);
    expect(cleaned.Left).toEqual(defaultBindings(0).Left); // fell back
    expect(cleaned.Right).toEqual(defaultBindings(0).Right); // junk-only array fell back
    expect(cleaned.Light).toEqual(['KeyQ']);
    expect(cleaned.Heavy).toEqual(defaultBindings(0).Heavy);
    expect((cleaned as Record<string, unknown>).Bogus).toBeUndefined();
    expect(cleaned.Special1).toEqual([]);
  });

  it('treats junk payloads as defaults', () => {
    for (const junk of [null, undefined, 42, 'x', [], true]) {
      expect(sanitizeBindings(0, junk)).toEqual(defaultBindings(0));
    }
  });

  it('round-trips through localStorage and survives corrupt JSON', () => {
    const store: Record<string, string> = {};
    stubStorage(store);

    const custom = defaultBindings(0);
    custom.Heavy = ['KeyH'];
    saveBindings(0, custom);
    expect(loadBindings(0).Heavy).toEqual(['KeyH']);
    expect(loadBindings(1)).toEqual(defaultBindings(1));

    store['stickverse-bindings-v1-p1'] = '{not json';
    expect(loadBindings(0)).toEqual(defaultBindings(0));
  });

  it('falls back to defaults when storage is unavailable or throws', () => {
    vi.stubGlobal('localStorage', {
      getItem: () => {
        throw new Error('blocked');
      },
      setItem: () => {
        throw new Error('blocked');
      },
    } as unknown as Storage);
    expect(loadBindings(0)).toEqual(defaultBindings(0));
    expect(() => saveBindings(1, defaultBindings(1))).not.toThrow();
  });
});

describe('KeyboardSource', () => {
  const bindings = defaultBindings(0);

  it('runs without a DOM by holding state for the simulate hooks', () => {
    const keyboard = new KeyboardSource(defaultBindings(0));
    expect(keyboard.kind).toBe('keyboard');
    keyboard.simulateKeyDown('KeyJ');
    const sample = keyboard.sample();
    expect(sample.held).toBe(BTN.Light);
    expect(sample.latch).toBe(BTN.Light);
    keyboard.simulateKeyUp('KeyJ');
    expect(keyboard.sample().held).toBe(0);
  });

  it('suppresses OS key repeats for held actions', () => {
    const keyboard = new KeyboardSource(defaultBindings(0));
    keyboard.simulateKeyDown('KeyJ', false);
    keyboard.simulateKeyDown('KeyJ', true); // OS autorepeat
    keyboard.simulateKeyDown('KeyJ', true);
    const sample = keyboard.sample();
    expect(sample.held).toBe(BTN.Light);
    expect(sample.latch).toBe(BTN.Light); // latched once
  });

  it('keeps taps shorter than one tick in the latch', () => {
    const keyboard = new KeyboardSource(defaultBindings(0));
    keyboard.simulateKeyDown('KeyK');
    keyboard.simulateKeyUp('KeyK');
    const sample = keyboard.sample();
    expect(sample.held).toBe(0);
    expect(sample.latch).toBe(BTN.Heavy);
    expect(keyboard.sample().latch).toBe(0); // consumed exactly once
  });

  it('fires Pause once per press, ignores repeats, and drops pre-pause taps', () => {
    const onPause = vi.fn();
    const keyboard = new KeyboardSource(defaultBindings(0), 'K', onPause);

    keyboard.simulateKeyDown('KeyL'); // queued Special1 tap
    keyboard.simulateKeyDown('Escape');
    expect(onPause).toHaveBeenCalledTimes(1);
    // Tap queued before the pause must not fire as a phantom press on unpause.
    expect(keyboard.sample().latch).toBe(0);

    keyboard.simulateKeyDown('Escape', true); // autorepeat
    expect(onPause).toHaveBeenCalledTimes(1);

    keyboard.simulateKeyUp('Escape');
    keyboard.simulateKeyDown('Escape');
    expect(onPause).toHaveBeenCalledTimes(2);
    // Escape itself never enters the held mask.
    expect(keyboard.sample().held & BTN.Pause).toBe(0);
  });

  it('emits Start like other buttons', () => {
    const keyboard = new KeyboardSource(defaultBindings(0));
    keyboard.simulateKeyDown('Enter');
    const sample = keyboard.sample();
    expect(sample.held & BTN.Start).toBe(BTN.Start);
    expect(sample.latch & BTN.Start).toBe(BTN.Start);
  });

  it('clears held keys and pending latches on blur', () => {
    const keyboard = new KeyboardSource(defaultBindings(0));
    keyboard.simulateKeyDown('KeyA'); // Left held
    keyboard.simulateKeyDown('KeyJ'); // Light tapped, unsampled
    keyboard.simulateBlur();
    const sample = keyboard.sample();
    expect(sample.held).toBe(0);
    expect(sample.latch).toBe(0);
  });

  it('ignores keydown while disabled and does not leak state on re-enable', () => {
    const keyboard = new KeyboardSource(defaultBindings(0));
    keyboard.simulateKeyDown('KeyA');
    keyboard.setEnabled(false);
    expect(keyboard.sample()).toEqual(raw());
    keyboard.simulateKeyDown('KeyJ'); // ignored while disabled
    keyboard.simulateKeyUp('KeyA');
    keyboard.setEnabled(true);
    expect(keyboard.sample()).toEqual(raw());
  });

  it('honors remapped bindings and blocks dangerous codes', () => {
    const remapped: BindingMap = { ...defaultBindings(0), Left: ['KeyZ'] };
    (remapped as Record<string, string[]>).Tab = ['KeyQ']; // deliberately bind a blocked code
    const keyboard = new KeyboardSource(remapped);
    expect(keyboard.actionForCode('KeyZ')).toBe('Left');
    expect(keyboard.actionForCode('KeyA')).toBeNull();
    keyboard.simulateKeyDown('KeyZ');
    expect(keyboard.sample().held).toBe(BTN.Left);
    keyboard.simulateKeyUp('KeyZ');
    keyboard.simulateKeyDown('KeyQ'); // Tab is hard-blocked even when bound
    expect(keyboard.sample()).toEqual(raw());
    keyboard.simulateKeyDown('F5');
    expect(keyboard.sample()).toEqual(raw());
  });

  it('clears state on dispose and is safe to dispose twice', () => {
    const keyboard = new KeyboardSource(defaultBindings(0));
    keyboard.simulateKeyDown('KeyA');
    keyboard.dispose();
    expect(keyboard.sample()).toEqual(raw());
    expect(() => keyboard.dispose()).not.toThrow();
  });
});

describe('gamepad mapping helpers', () => {
  it('reads standard-mapping buttons including analog triggers', () => {
    const buttons = new Array(16).fill(undefined).map(() => ({ pressed: false, value: 0 }));
    buttons[0] = { pressed: true, value: 1 }; // Light
    buttons[4] = { pressed: false, value: 0.7 }; // Block via analog shoulder
    buttons[6] = { pressed: false, value: 0.49 }; // below threshold
    buttons[12] = { pressed: true, value: 0 }; // Up
    expect(readPadButtons(buttons)).toBe(BTN.Light | BTN.Block | BTN.Up);
    expect(readPadButtons(undefined)).toBe(0);
    expect(readPadButtons([])).toBe(0);
  });

  it('ignores buttons beyond the standard mapping', () => {
    const buttons = Array.from({ length: 20 }, (_, i) => ({ pressed: i >= 16, value: 0 }));
    expect(readPadButtons(buttons)).toBe(0);
  });

  it('applies a radial deadzone while preserving analog throw', () => {
    expect(applyStickDeadzone(0.1, 0, DEFAULT_STICK_DEADZONE)).toEqual({ dirX: 0, dirY: 0 });
    expect(applyStickDeadzone(0.22, 0, DEFAULT_STICK_DEADZONE)).toEqual({ dirX: 0, dirY: 0 }); // exactly on the radius
    expect(applyStickDeadzone(0.5, -0.9, DEFAULT_STICK_DEADZONE)).toEqual({ dirX: 0.5, dirY: -0.9 });
    expect(applyStickDeadzone(-1, 0, 0)).toEqual({ dirX: -1, dirY: 0 });
    expect(applyStickDeadzone(Number.NaN, 3, DEFAULT_STICK_DEADZONE)).toEqual({ dirX: 0, dirY: 1 });
    // A zero deadzone only clamps to the unit range.
    expect(applyStickDeadzone(0.05, 0, 0)).toEqual({ dirX: 0.05, dirY: 0 });
  });

  it('computes edges from previous held state plus event latches', () => {
    const buttons = relaxedButtons();
    buttons[1] = { pressed: true, value: 1 };
    const pad: PadSnapshot = { buttons, axes: [0.6, -0.2] };

    const fresh = readPadRaw(pad, 0, 0);
    expect(fresh.held).toBe(BTN.Heavy);
    expect(fresh.latch).toBe(BTN.Heavy); // rising edge
    expect(fresh.dirX).toBeCloseTo(0.6);

    const steady = readPadRaw(pad, BTN.Heavy, 0);
    expect(steady.latch).toBe(0); // no new edge

    const event = readPadRaw(pad, BTN.Heavy, BTN.Light | BTN.Heavy);
    expect(event.latch).toBe(BTN.Light | BTN.Heavy); // event tap folds in
  });

  it('clamps deadzone configuration', () => {
    expect(clampDeadzone(Number.NaN)).toBe(DEFAULT_STICK_DEADZONE);
    expect(clampDeadzone(-1)).toBe(0);
    expect(clampDeadzone(5)).toBe(0.95);
    expect(clampDeadzone(0.4)).toBe(0.4);
  });
});

describe('GamepadSource', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('is inert without a browser pad and reports disconnected', () => {
    const source = new GamepadSource(0);
    expect(source.connected()).toBe(false);
    expect(source.sample()).toEqual(raw());
    source.dispose();
  });

  it('configures the stick deadzone', () => {
    const source = new GamepadSource(0, { deadzone: 0.5 });
    expect(source.getDeadzone()).toBe(0.5);
    source.setDeadzone(0.1);
    expect(source.getDeadzone()).toBe(0.1);
    source.setDeadzone(Number.NaN);
    expect(source.getDeadzone()).toBe(DEFAULT_STICK_DEADZONE);
  });

  it('uses the configured deadzone while polling', () => {
    stubPads([makePad(0, new Array(16).fill({ pressed: false, value: 0 }), [0.3, 0])]);
    const loose = new GamepadSource(0, { deadzone: 0.4 });
    expect(loose.sample().dirX).toBe(0); // below configured deadzone
    loose.setDeadzone(0.2);
    expect(loose.sample().dirX).toBeCloseTo(0.3);
  });

  it('hot-plugs: picks a pad up, tracks edges, and survives disconnects', () => {
    const pads: Array<StoredPad | null> = [null];
    stubPads(pads);
    const source = new GamepadSource(0);
    expect(source.connected()).toBe(false);

    const buttons = relaxedButtons();
    buttons[0] = { pressed: true, value: 1 };
    const pad = makePad(0, buttons, []);
    pads[0] = pad;

    expect(source.connected()).toBe(true);
    const first = source.sample();
    expect(first.held).toBe(BTN.Light);
    expect(first.latch).toBe(BTN.Light); // fresh edge on plug-in

    const second = source.sample();
    expect(second.latch).toBe(0); // steady hold
    expect(second.held).toBe(BTN.Light);

    pads[0] = null; // yanked mid-press
    expect(source.sample()).toEqual(raw());
    pads[0] = pad; // reconnected while still holding
    const again = source.sample();
    expect(again.held).toBe(BTN.Light);
    expect(again.latch).toBe(BTN.Light); // clean re-edge, no stuck state
  });

  it('binds P2 to pad index 1 without stealing P1-only pads', () => {
    const pad1 = makePad(0, [], []);
    stubPads([pad1, null]);
    const p2 = new GamepadSource(1);
    expect(p2.connected()).toBe(false);
    expect(p2.sample()).toEqual(raw());

    const pad2 = makePad(1, [], []);
    stubPads([pad1, pad2]);
    expect(p2.connected()).toBe(true);
    p2.dispose();
  });

  it('lets P1 fall back to a sparse pad index', () => {
    const sparse = makePad(3, [], []);
    stubPads([null, null, null, sparse]);
    const p1 = new GamepadSource(0);
    expect(p1.connected()).toBe(true);
    p1.dispose();
  });

  it('fires onPause once per Start press, not while held', () => {
    const onPause = vi.fn();
    const buttons = relaxedButtons();
    const pad = makePad(0, buttons, []);
    stubPads([pad]);
    const source = new GamepadSource(0, { onPause });

    buttons[9] = { pressed: true, value: 1 };
    source.sample();
    expect(onPause).toHaveBeenCalledTimes(1);
    source.sample(); // still held
    expect(onPause).toHaveBeenCalledTimes(1);

    buttons[9] = { pressed: false, value: 0 };
    source.sample(); // release
    buttons[9] = { pressed: true, value: 1 };
    source.sample(); // press again
    expect(onPause).toHaveBeenCalledTimes(2);
  });

  it('stays silent while disabled', () => {
    const buttons: Array<{ pressed: boolean; value: number }> = new Array(16).fill({ pressed: false, value: 0 });
    buttons[0] = { pressed: true, value: 1 };
    const pad = makePad(0, buttons, [1, 0]);
    stubPads([pad]);
    const onPause = vi.fn();
    const source = new GamepadSource(0, { onPause });
    source.setEnabled(false);
    expect(source.sample()).toEqual(raw());
    expect(onPause).not.toHaveBeenCalled();
    source.setEnabled(true);
    const sample = source.sample();
    expect(sample.held).toBe(BTN.Light); // re-enable re-edges cleanly
    expect(sample.dirX).toBe(1);
  });

  it('drops all state on dispose', () => {
    const pad = makePad(0, new Array(16).fill({ pressed: true, value: 1 }), []);
    stubPads([pad]);
    const source = new GamepadSource(0);
    source.dispose();
    expect(source.sample()).toEqual(raw());
    expect(() => source.dispose()).not.toThrow();
  });
});

describe('source contract parity', () => {
  it('every built-in source emits the same RawInput shape', () => {
    stubPads([makePad(0, new Array(16).fill({ pressed: false, value: 0 }), [])]);
    const sources: InputSource[] = [
      new KeyboardSource(defaultBindings(0)),
      new GamepadSource(0),
      new TouchSource(),
      new ReplaySource([]),
      new CombinedSource('x', []),
    ];
    for (const source of sources) {
      const sample = source.sample();
      expect(Object.keys(sample).sort()).toEqual(['dirX', 'dirY', 'held', 'latch']);
      expect(Number.isFinite(sample.held)).toBe(true);
      expect(Number.isFinite(sample.latch)).toBe(true);
      expect(Number.isFinite(sample.dirX)).toBe(true);
      expect(Number.isFinite(sample.dirY)).toBe(true);
      source.dispose();
    }
  });

  it('an enabled touch source follows the same latch/held semantics', () => {
    const touch = new TouchSource();
    touch.setEnabled(true);
    touch.setButton('Special1', true);
    touch.setStick(-0.8, 0);
    const sample = touch.sample();
    expect(sample.held & BTN.Special1).toBe(BTN.Special1);
    expect(sample.latch & BTN.Special1).toBe(BTN.Special1);
    expect(sample.dirX).toBeCloseTo(-0.8);
    touch.setButton('Special1', false);
    touch.setStick(0, 0);
    const released = touch.sample();
    expect(released.held).toBe(0);
    expect(released.latch).toBe(0); // consumed once
    touch.dispose();
  });
});
