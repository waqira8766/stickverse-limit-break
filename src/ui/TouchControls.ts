import type { ButtonKey } from '../input/InputFrame';
import { icon, specialIcon, type IconName } from './Icons';
import type { TouchSource } from './types';
import { esc, prefersReducedMotion } from './dom';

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
  { button: 'Charge', icon: 'charge', label: 'Charge KI', keyHint: 'KI', variant: 'system', hold: true },
  { button: 'Transform', icon: 'transform', label: 'Limit Break', keyHint: 'LIMIT', variant: 'system' },
  { button: 'Ultimate', icon: 'ultimate', label: 'Ultimate', keyHint: 'ULT', variant: 'ultimate' },
];

const CORE_ACTIONS: TouchAction[] = [
  { button: 'Block', icon: 'block', label: 'Block — hold to guard, tap to parry', keyHint: 'GUARD', variant: 'guard', hold: true },
  { button: 'Light', icon: 'lightPunch', label: 'Light attack', keyHint: 'LIGHT', variant: 'attack' },
  { button: 'Heavy', icon: 'heavyStrike', label: 'Heavy attack', keyHint: 'HEAVY', variant: 'attack' },
  { button: 'Up', icon: 'jump', label: 'Jump — double tap to double jump', keyHint: 'JUMP', variant: 'system' },
];

/**
 * Landscape-first touch controller. Buttons are real DOM buttons so keyboard
 * users can reach them too; pointer capture keeps multi-touch stable.
 */
export class TouchControls {
  readonly root: HTMLElement;
  private readonly getSource: () => TouchSource | null;
  private readonly stick: HTMLElement;
  private readonly nub: HTMLElement;
  private active = false;
  private stickPointer: number | null = null;
  private pulseTimers = new Map<ButtonKey, number>();
  private heldPointers = new Map<number, ButtonKey>();
  private readonly onVisibility = (): void => {
    if (document.visibilityState === 'hidden') this.clearAll();
  };

  constructor(getSource: () => TouchSource | null) {
    this.getSource = getSource;
    this.root = document.createElement('div');
    this.root.className = 'sv-touch';
    this.root.setAttribute('aria-label', 'On-screen touch controls');
    this.root.setAttribute('aria-hidden', 'true');
    this.root.innerHTML = `
      <div class="sv-touch__stick-zone">
        <span class="sv-touch__caption">MOVE</span>
        <div class="sv-touch__stick" data-stick role="group" aria-label="Movement stick">
          <span class="sv-touch__tick sv-touch__tick--n"></span>
          <span class="sv-touch__tick sv-touch__tick--e"></span>
          <span class="sv-touch__tick sv-touch__tick--s"></span>
          <span class="sv-touch__tick sv-touch__tick--w"></span>
          <span class="sv-touch__stick-ring" aria-hidden="true"></span>
          <span class="sv-touch__nub" data-nub>${icon('move', { size: 20 })}</span>
        </div>
        <span class="sv-touch__sub">DRAG TO WALK · TAP GUARD TO PARRY</span>
      </div>
      <div class="sv-touch__actions">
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
    this.stick = this.root.querySelector<HTMLElement>('[data-stick]')!;
    this.nub = this.root.querySelector<HTMLElement>('[data-nub]')!;
    this.stick.addEventListener('pointerdown', this.onStickDown);
    this.stick.addEventListener('pointermove', this.onStickMove);
    this.stick.addEventListener('pointerup', this.onStickUp);
    this.stick.addEventListener('pointercancel', this.onStickUp);
    this.stick.addEventListener('lostpointercapture', this.onStickUp);
    for (const button of Array.from(this.root.querySelectorAll<HTMLButtonElement>('[data-button]'))) {
      button.addEventListener('pointerdown', this.onButtonDown);
      button.addEventListener('pointerup', this.onButtonUp);
      button.addEventListener('pointercancel', this.onButtonUp);
      button.addEventListener('lostpointercapture', this.onButtonUp);
      button.addEventListener('contextmenu', (event) => event.preventDefault());
    }
    document.addEventListener('visibilitychange', this.onVisibility);
  }

  private buttonMarkup(action: TouchAction, className: string): string {
    const variant = action.variant ?? 'system';
    return `
      <button type="button" class="sv-touch__btn ${className} sv-touch__btn--${variant}" data-button="${action.button}"
        data-hold="${action.hold ? 'true' : 'false'}" aria-label="${esc(action.label)}">
        <span class="sv-touch__btn-icon">${icon(action.icon, { size: className === 'sv-touch__btn--core' ? 26 : 22 })}</span>
        <span class="sv-touch__btn-key">${esc(action.keyHint)}</span>
      </button>
    `;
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
    this.nub.style.transform = '';
    this.stick.classList.remove('is-active');
    this.getSource()?.clearAll();
  }

  destroy(): void {
    this.clearAll();
    document.removeEventListener('visibilitychange', this.onVisibility);
    this.root.remove();
  }

  private source(): TouchSource | null {
    return this.getSource();
  }

  private onStickDown = (event: PointerEvent): void => {
    if (!this.active) return;
    event.preventDefault();
    this.stickPointer = event.pointerId;
    this.stick.setPointerCapture(event.pointerId);
    this.stick.classList.add('is-active');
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
    this.stick.classList.remove('is-active');
    this.nub.style.transform = '';
    this.source()?.setStick(0, 0);
  };

  private updateStick(event: PointerEvent): void {
    const rect = this.stick.getBoundingClientRect();
    const radius = rect.width * 0.34;
    let dx = event.clientX - (rect.left + rect.width / 2);
    let dy = event.clientY - (rect.top + rect.height / 2);
    const distance = Math.hypot(dx, dy);
    if (distance > radius) {
      dx = (dx / distance) * radius;
      dy = (dy / distance) * radius;
    }
    const x = dx / radius;
    const y = dy / radius;
    const deadzone = 0.14;
    const magnitude = Math.hypot(x, y);
    if (magnitude < deadzone) {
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
    const button = event.currentTarget as HTMLButtonElement;
    const key = button.dataset.button as ButtonKey | undefined;
    if (!key) return;
    this.heldPointers.delete(event.pointerId);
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
