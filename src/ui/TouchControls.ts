import type { ButtonKey } from '../input/InputFrame';
import { icon, specialIcon, type IconName } from './Icons';
import type { TouchSource } from './types';
import { esc, prefersReducedMotion } from './dom';
import './touch-extra.css';

interface TouchAction {
  button: ButtonKey;
  icon: IconName;
  label: string;
  hold?: boolean;
  variant?: 'attack' | 'special' | 'system' | 'guard' | 'ultimate';
  keyHint: string;
}

const SPECIAL_ACTIONS: TouchAction[] = [
  { button: 'Special1', icon: 'solarLance', label: 'Special I', keyHint: 'I', variant: 'special' },
  { button: 'Special2', icon: 'dragonRush', label: 'Special II', keyHint: 'II', variant: 'special' },
  { button: 'Special3', icon: 'heavensfall', label: 'Special III', keyHint: 'III', variant: 'special' },
  { button: 'Special4', icon: 'afterimage', label: 'Special IV', keyHint: 'IV', variant: 'special' },
];

const SYSTEM_ACTIONS: TouchAction[] = [
  { button: 'Dash', icon: 'dash', label: 'Dash', keyHint: 'DASH', variant: 'system' },
  { button: 'Charge', icon: 'charge', label: 'Charge KI — hold', keyHint: 'KI', variant: 'system', hold: true },
  { button: 'Transform', icon: 'transform', label: 'Limit Break', keyHint: 'LIMIT', variant: 'system' },
  { button: 'Ultimate', icon: 'ultimate', label: 'Ultimate', keyHint: 'ULT', variant: 'ultimate' },
];

const CORE_ACTIONS: TouchAction[] = [
  { button: 'Block', icon: 'block', label: 'Block — hold to guard, tap to parry', keyHint: 'GUARD', variant: 'guard', hold: true },
  { button: 'Light', icon: 'lightPunch', label: 'Light attack', keyHint: 'LIGHT', variant: 'attack' },
  { button: 'Heavy', icon: 'heavyStrike', label: 'Heavy attack', keyHint: 'HEAVY', variant: 'attack' },
  { button: 'Up', icon: 'jump', label: 'Jump — double tap to double jump', keyHint: 'JUMP', variant: 'system' },
];

/** Option value ranges enforced by `setOptions`; mirrors the settings sliders. */
export const TOUCH_SCALE_RANGE = { min: 0.8, max: 1.3 } as const;
export const TOUCH_OPACITY_RANGE = { min: 0.35, max: 1 } as const;
export const TOUCH_DEADZONE_RANGE = { min: 0.05, max: 0.35 } as const;

/** Explicit safe-area insets in CSS pixels; `safeArea: true` uses `env()` instead. */
export interface TouchSafeAreaInsets {
  top?: number;
  right?: number;
  bottom?: number;
  left?: number;
}

/** Partial, order-independent layout options. Unspecified keys keep their value. */
export interface TouchLayoutOptions {
  /** Control size multiplier, clamped to `TOUCH_SCALE_RANGE`. */
  scale?: number;
  /** Cluster opacity, clamped to `TOUCH_OPACITY_RANGE`. */
  opacity?: number;
  /** Stick on the right, action cluster on the left. */
  leftHanded?: boolean;
  /** Stick neutral radius, clamped to `TOUCH_DEADZONE_RANGE`; forwarded to the TouchSource. */
  deadzone?: number;
  /**
   * `true` keeps clusters inside notch/home-indicator insets via `env()`,
   * `false` disables them, an insets object applies explicit pixel insets.
   */
  safeArea?: boolean | TouchSafeAreaInsets;
  /** Compact cluster for small landscape phones. */
  compact?: boolean;
}

/** Fully resolved option state returned by `getOptions`. */
export interface TouchLayoutState {
  scale: number;
  opacity: number;
  leftHanded: boolean;
  deadzone: number;
  safeArea: boolean;
  /** Pixel insets when `safeArea` was given an object; `null` means `env()`/off. */
  safeInsets: Required<TouchSafeAreaInsets> | null;
  compact: boolean;
}

/**
 * TouchSource plus the optional deadzone hook on `src/input/Touch.ts`. The
 * intersection keeps working with any structurally compatible source that
 * predates `setDeadzone` (it simply keeps its own neutral radius then).
 */
type DeadzoneCapableSource = TouchSource & { setDeadzone?(deadzone: number): void };

const clamp = (value: number, min: number, max: number): number => Math.min(max, Math.max(min, value));

/**
 * Landscape-first floating touch controller.
 *
 * The stick zone is a large drag surface: the first pointer to land anywhere in
 * it re-centers the stick base under the finger, drags track the nub, and
 * release resets to the home position. Buttons are real DOM buttons so keyboard
 * users can reach them, and per-button pointer capture keeps every finger
 * independent (stick + held guard + taps simultaneously).
 *
 * Standalone mounting (no UI.ts required):
 *
 * ```ts
 * import { TouchSource } from './input/Touch';
 * import { TouchControls } from './ui/TouchControls';
 *
 * const source = new TouchSource('Touch');
 * const controls = new TouchControls(() => source);
 * // Parent must be positioned (the root is `position: absolute; inset: 0`)
 * // and cover the play area.
 * document.querySelector('#stage')!.appendChild(controls.root);
 * controls.setOptions({ scale: 1, opacity: 0.9, safeArea: true });
 * controls.setVisible(true); // during battle; setVisible(false) pauses input
 * // Per fighter change: controls.setSpecials(def.specials, names);
 * // Teardown: controls.destroy() (does not dispose the TouchSource).
 * ```
 *
 * After the first `setOptions`/`applyLayout` call the component owns its
 * layout: it writes `--sv-touch-scale`, `--sv-touch-effective` and the
 * `--sv-safe-*` variables inline on the root, overriding any inherited values.
 * Update layout through `setOptions`, not the global CSS variables.
 */
export class TouchControls {
  readonly root: HTMLElement;
  private readonly getSource: () => DeadzoneCapableSource | null;
  private readonly stickZone: HTMLElement;
  private readonly stick: HTMLElement;
  private readonly nub: HTMLElement;
  private active = false;
  private stickPointer: number | null = null;
  /** Current floating offset of the stick base from its home spot, in px. */
  private stickOffsetX = 0;
  private stickOffsetY = 0;
  private pulseTimers = new Map<ButtonKey, number>();
  private heldPointers = new Map<number, ButtonKey>();
  private options: TouchLayoutState = {
    scale: 1,
    opacity: 1,
    leftHanded: false,
    deadzone: 0.14,
    safeArea: true,
    safeInsets: null,
    compact: false,
  };
  private readonly onVisibility = (): void => {
    if (document.visibilityState === 'hidden') this.clearAll();
  };
  /** Touch devices: block scroll/pinch gestures that start on the controls. */
  private readonly onTouchMove = (event: TouchEvent): void => {
    if (event.cancelable) event.preventDefault();
  };
  private readonly onGesture = (event: Event): void => {
    event.preventDefault();
  };

  constructor(getSource: () => DeadzoneCapableSource | null) {
    this.getSource = getSource;
    this.root = document.createElement('div');
    this.root.className = 'sv-touch';
    this.root.setAttribute('role', 'group');
    this.root.setAttribute('aria-label', 'On-screen touch controls');
    this.root.setAttribute('aria-hidden', 'true');
    this.root.innerHTML = `
      <div class="sv-touch__stick-zone" data-stick-zone role="group"
        aria-label="Movement zone — touch anywhere, drag to move">
        <span class="sv-touch__caption" aria-hidden="true">MOVE</span>
        <div class="sv-touch__stick" data-stick role="img" aria-label="Movement stick home position">
          <span class="sv-touch__tick sv-touch__tick--n" aria-hidden="true"></span>
          <span class="sv-touch__tick sv-touch__tick--e" aria-hidden="true"></span>
          <span class="sv-touch__tick sv-touch__tick--s" aria-hidden="true"></span>
          <span class="sv-touch__tick sv-touch__tick--w" aria-hidden="true"></span>
          <span class="sv-touch__stick-ring" aria-hidden="true"></span>
          <span class="sv-touch__nub" data-nub aria-hidden="true">${icon('move', { size: 20 })}</span>
        </div>
        <span class="sv-touch__sub" aria-hidden="true">DRAG TO WALK · TAP GUARD TO PARRY</span>
      </div>
      <div class="sv-touch__actions" role="group" aria-label="Action buttons">
        <div class="sv-touch__row sv-touch__row--special">
          ${SPECIAL_ACTIONS.map((action) => this.buttonMarkup(action, 'sv-touch__btn--small')).join('')}
        </div>
        <div class="sv-touch__row sv-touch__row--system">
          ${SYSTEM_ACTIONS.map((action) => this.buttonMarkup(action, 'sv-touch__btn--system')).join('')}
        </div>
        <div class="sv-touch__row sv-touch__row--core">
          ${CORE_ACTIONS.map((action) => this.buttonMarkup(action, 'sv-touch__btn--core')).join('')}
        </div>
      </div>
    `;
    this.stickZone = this.root.querySelector<HTMLElement>('[data-stick-zone]')!;
    this.stick = this.root.querySelector<HTMLElement>('[data-stick]')!;
    this.nub = this.root.querySelector<HTMLElement>('[data-nub]')!;
    // The zone (not the stick) is the pointer target so the stick can float to
    // any first contact point inside it; capture keeps the drag on the zone.
    this.stickZone.addEventListener('pointerdown', this.onStickDown);
    this.stickZone.addEventListener('pointermove', this.onStickMove);
    this.stickZone.addEventListener('pointerup', this.onStickUp);
    this.stickZone.addEventListener('pointercancel', this.onStickUp);
    this.stickZone.addEventListener('lostpointercapture', this.onStickUp);
    this.stickZone.addEventListener('contextmenu', this.onGesture);
    for (const button of Array.from(this.root.querySelectorAll<HTMLButtonElement>('[data-button]'))) {
      button.addEventListener('pointerdown', this.onButtonDown);
      button.addEventListener('pointerup', this.onButtonUp);
      button.addEventListener('pointercancel', this.onButtonUp);
      button.addEventListener('lostpointercapture', this.onButtonUp);
      button.addEventListener('contextmenu', (event) => event.preventDefault());
    }
    this.root.addEventListener('touchmove', this.onTouchMove, { passive: false });
    // iOS Safari pinch/zoom gestures do not fire touchmove with cancelable=true.
    this.root.addEventListener('gesturestart', this.onGesture);
    this.root.addEventListener('gesturechange', this.onGesture);
    document.addEventListener('visibilitychange', this.onVisibility);
  }

  private buttonMarkup(action: TouchAction, className: string): string {
    const variant = action.variant ?? 'system';
    return `
      <button type="button" class="sv-touch__btn ${className} sv-touch__btn--${variant}" data-button="${action.button}"
        data-hold="${action.hold ? 'true' : 'false'}" aria-label="${esc(action.label)}" title="${esc(action.label)}">
        <span class="sv-touch__btn-icon" aria-hidden="true">${icon(action.icon, { size: className === 'sv-touch__btn--core' ? 26 : 22 })}</span>
        <span class="sv-touch__btn-key" aria-hidden="true">${esc(action.keyHint)}</span>
      </button>
    `;
  }

  /** Merge partial layout options and re-apply the layout immediately. */
  setOptions(options: TouchLayoutOptions): void {
    if (options.scale !== undefined) this.options.scale = clamp(options.scale, TOUCH_SCALE_RANGE.min, TOUCH_SCALE_RANGE.max);
    if (options.opacity !== undefined) this.options.opacity = clamp(options.opacity, TOUCH_OPACITY_RANGE.min, TOUCH_OPACITY_RANGE.max);
    if (options.deadzone !== undefined) this.options.deadzone = clamp(options.deadzone, TOUCH_DEADZONE_RANGE.min, TOUCH_DEADZONE_RANGE.max);
    if (options.leftHanded !== undefined) this.options.leftHanded = options.leftHanded;
    if (options.compact !== undefined) this.options.compact = options.compact;
    if (options.safeArea !== undefined) {
      if (typeof options.safeArea === 'boolean') {
        this.options.safeArea = options.safeArea;
        this.options.safeInsets = null;
      } else {
        this.options.safeArea = true;
        this.options.safeInsets = {
          top: Math.max(0, options.safeArea.top ?? 0),
          right: Math.max(0, options.safeArea.right ?? 0),
          bottom: Math.max(0, options.safeArea.bottom ?? 0),
          left: Math.max(0, options.safeArea.left ?? 0),
        };
      }
    }
    this.applyLayout();
  }

  /** Snapshot of the resolved layout options. */
  getOptions(): TouchLayoutState {
    return {
      ...this.options,
      safeInsets: this.options.safeInsets ? { ...this.options.safeInsets } : null,
    };
  }

  /**
   * Writes the resolved options onto the root as CSS custom properties and
   * data attributes. Safe to call repeatedly and after re-mounting the root.
   */
  applyLayout(): void {
    const options = this.options;
    const scale = options.scale.toFixed(3);
    // Inline overrides win over the ui.css cascade (including its breakpoint
    // clamp) because an explicit user scale is an explicit user choice.
    this.root.style.setProperty('--sv-touch-scale', scale);
    this.root.style.setProperty('--sv-touch-effective', scale);
    this.root.style.setProperty('--sv-touch-opacity', options.opacity.toFixed(3));
    this.root.classList.toggle('sv-touch--compact', options.compact);
    if (options.leftHanded) this.root.dataset.leftHanded = 'true';
    else delete this.root.dataset.leftHanded;
    const insets = this.safeAreaValue();
    this.root.style.setProperty('--sv-safe-t', insets.top);
    this.root.style.setProperty('--sv-safe-r', insets.right);
    this.root.style.setProperty('--sv-safe-b', insets.bottom);
    this.root.style.setProperty('--sv-safe-l', insets.left);
    this.syncDeadzone();
  }

  private safeAreaValue(): Record<'top' | 'right' | 'bottom' | 'left', string> {
    if (this.options.safeInsets) {
      const { top, right, bottom, left } = this.options.safeInsets;
      return { top: `${top}px`, right: `${right}px`, bottom: `${bottom}px`, left: `${left}px` };
    }
    if (!this.options.safeArea) return { top: '0px', right: '0px', bottom: '0px', left: '0px' };
    return {
      top: 'env(safe-area-inset-top, 0px)',
      right: 'env(safe-area-inset-right, 0px)',
      bottom: 'env(safe-area-inset-bottom, 0px)',
      left: 'env(safe-area-inset-left, 0px)',
    };
  }

  /** Push the UI deadzone into the source so gating happens once, consistently. */
  private syncDeadzone(): void {
    // Called again on stick contact: a source may connect after setOptions.
    this.source()?.setDeadzone?.(this.options.deadzone);
  }

  /** Swap the four special glyphs when P1 changes fighter. */
  setSpecials(moveIds: readonly string[], names: readonly string[] = []): void {
    const buttons = Array.from(this.root.querySelectorAll<HTMLButtonElement>('[data-button^="Special"]'));
    buttons.forEach((button, index) => {
      const id = moveIds[index];
      const name = names[index];
      if (!id) return;
      const glyph = button.querySelector<HTMLElement>('.sv-touch__btn-icon');
      if (glyph) glyph.innerHTML = icon(specialIcon(id), { size: 22 });
      if (name) button.setAttribute('aria-label', name);
    });
  }

  setVisible(visible: boolean): void {
    this.active = visible;
    this.root.classList.toggle('is-visible', visible);
    this.root.setAttribute('aria-hidden', visible ? 'false' : 'true');
    if (visible) {
      this.root.removeAttribute('inert');
    } else {
      this.root.setAttribute('inert', '');
      this.clearAll();
    }
  }

  isVisible(): boolean {
    return this.active;
  }

  clearAll(): void {
    for (const timer of this.pulseTimers.values()) window.clearTimeout(timer);
    this.pulseTimers.clear();
    for (const button of this.heldPointers.values()) this.release(button);
    this.heldPointers.clear();
    for (const button of Array.from(this.root.querySelectorAll<HTMLButtonElement>('[data-button]'))) {
      button.classList.remove('is-down');
    }
    this.stickPointer = null;
    this.stickOffsetX = 0;
    this.stickOffsetY = 0;
    this.stick.style.transform = '';
    this.stick.classList.remove('is-active');
    this.nub.style.transform = '';
    this.getSource()?.clearAll();
  }

  destroy(): void {
    this.clearAll();
    document.removeEventListener('visibilitychange', this.onVisibility);
    this.root.removeEventListener('touchmove', this.onTouchMove);
    this.root.removeEventListener('gesturestart', this.onGesture);
    this.root.removeEventListener('gesturechange', this.onGesture);
    this.root.remove();
  }

  private source(): DeadzoneCapableSource | null {
    return this.getSource();
  }

  private onStickDown = (event: PointerEvent): void => {
    if (!this.active) return;
    if (this.stickPointer !== null) return; // One stick finger; others keep using buttons.
    event.preventDefault();
    this.stickPointer = event.pointerId;
    this.stickZone.setPointerCapture(event.pointerId);
    this.stick.classList.add('is-active');
    this.syncDeadzone();
    this.recenterStick(event.clientX, event.clientY);
    this.updateStick(event);
  };

  private onStickMove = (event: PointerEvent): void => {
    if (this.stickPointer !== event.pointerId) return;
    event.preventDefault();
    this.updateStick(event);
  };

  private onStickUp = (event: PointerEvent): void => {
    if (this.stickPointer !== null && this.stickPointer !== event.pointerId) return;
    this.stickPointer = null;
    this.stickOffsetX = 0;
    this.stickOffsetY = 0;
    this.stick.style.transform = '';
    this.stick.classList.remove('is-active');
    this.nub.style.transform = '';
    this.source()?.setStick(0, 0);
  };

  /**
   * Floating stick: snap the base under the first contact point, clamped so the
   * visible ring never leaves the zone. Falls back to the fixed home position
   * when the zone is too small to contain the stick.
   */
  private recenterStick(x: number, y: number): void {
    this.stick.style.transform = '';
    const rect = this.stick.getBoundingClientRect();
    const zone = this.stickZone.getBoundingClientRect();
    const pad = 4;
    const floatable = rect.width > 0 && zone.width >= rect.width + pad * 2 && zone.height >= rect.height + pad * 2;
    if (!floatable) {
      this.stickOffsetX = 0;
      this.stickOffsetY = 0;
      return;
    }
    const homeX = rect.left + rect.width / 2;
    const homeY = rect.top + rect.height / 2;
    const radius = rect.width / 2;
    this.stickOffsetX = clamp(x - homeX, zone.left + pad + radius - homeX, zone.right - pad - radius - homeX);
    this.stickOffsetY = clamp(y - homeY, zone.top + pad + radius - homeY, zone.bottom - pad - radius - homeY);
    this.stick.style.transform = `translate(${this.stickOffsetX.toFixed(1)}px, ${this.stickOffsetY.toFixed(1)}px)`;
  }

  private updateStick(event: PointerEvent): void {
    const rect = this.stick.getBoundingClientRect();
    const radius = rect.width * 0.34;
    // The rect center already includes the floating offset, so the nub vector
    // is always relative to wherever the base currently sits.
    let dx = event.clientX - (rect.left + rect.width / 2);
    let dy = event.clientY - (rect.top + rect.height / 2);
    const distance = Math.hypot(dx, dy);
    if (distance > radius) {
      dx = (dx / distance) * radius;
      dy = (dy / distance) * radius;
    }
    const x = dx / radius;
    const y = dy / radius;
    const magnitude = Math.hypot(x, y);
    if (magnitude < this.options.deadzone) {
      this.source()?.setStick(0, 0);
      this.nub.style.transform = 'translate(-50%, -50%)';
      return;
    }
    this.source()?.setStick(x, y);
    if (!prefersReducedMotion()) {
      this.nub.style.transform = `translate(calc(-50% + ${dx.toFixed(1)}px), calc(-50% + ${dy.toFixed(1)}px))`;
    }
  }

  private onButtonDown = (event: PointerEvent): void => {
    if (!this.active) return;
    const button = event.currentTarget as HTMLButtonElement;
    event.preventDefault();
    event.stopPropagation();
    const key = button.dataset.button as ButtonKey | undefined;
    if (!key) return;
    button.setPointerCapture(event.pointerId);
    this.heldPointers.set(event.pointerId, key);
    button.classList.add('is-down');
    this.press(key, button.dataset.hold === 'true');
  };

  private onButtonUp = (event: PointerEvent): void => {
    if (!this.active) return;
    const button = event.currentTarget as HTMLButtonElement;
    const key = button.dataset.button as ButtonKey | undefined;
    if (!key) return;
    // Only the pointer that pressed the button may settle it, and only once no
    // other finger is still holding the same key (stacked multi-touch presses).
    if (this.heldPointers.get(event.pointerId) !== key) return;
    this.heldPointers.delete(event.pointerId);
    if (Array.from(this.heldPointers.values()).includes(key)) return;
    button.classList.remove('is-down');
    if (button.dataset.hold === 'true') {
      this.release(key);
      return;
    }
    // Attacks latch briefly so a tap is never lost between 60 Hz samples.
    if (!this.pulseTimers.has(key)) this.scheduleRelease(key);
  };

  private press(key: ButtonKey, hold: boolean): void {
    const prior = this.pulseTimers.get(key);
    if (prior) {
      window.clearTimeout(prior);
      this.pulseTimers.delete(key);
    }
    this.source()?.setButton(key, true);
    if (!hold) this.scheduleRelease(key);
  }

  private scheduleRelease(key: ButtonKey): void {
    const timer = window.setTimeout(() => {
      this.pulseTimers.delete(key);
      this.release(key);
    }, 105);
    this.pulseTimers.set(key, timer);
  }

  private release(key: ButtonKey): void {
    this.source()?.setButton(key, false);
  }
}
