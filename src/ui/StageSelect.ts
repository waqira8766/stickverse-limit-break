/**
 * Standalone stage-select overlay for Stickverse: Limit Break.
 *
 * Owns nothing but its own DOM: no Game, no Battle, no UI.ts internals.
 * The host passes the stage list plus callbacks; this component renders the
 * ink/paper selection sheet, manages focus + keyboard input and reports
 * intents back. Styling lives in ./stage-select.css under `.sv-stage-select`.
 *
 * Intended wiring for the future StageManager:
 *
 *   const stages = new StageSelect({
 *     mount,
 *     stages: STAGE_OPTIONS,
 *     selectedId: currentStageId,
 *     onSelect: (id) => stageManager.preview(id),
 *     onClose: () => stageManager.closePicker(),
 *   });
 *   stages.open();
 *
 * `onSelect` fires whenever the selection changes (click or arrow browse) and
 * once more from the confirm button right before `onClose`. Themed stage ids
 * mirror `ArenaThemeId`, so selected ids can be handed straight to
 * `ArenaThemeLayer` / the StageManager without translation.
 */
import './stage-select.css';

import type { ArenaThemeId } from '../arenas/themes/types';
import { esc, focusElement, focusables, q, qa } from './dom';

export interface StageOption {
  /** Stable id for the future StageManager. Themed ids mirror ArenaThemeId. */
  readonly id: string;
  /** Display name shown on the card and in the footer readout. */
  readonly label: string;
  /** Universe / circuit label shown above the stage name. */
  readonly universe: string;
  readonly description: string;
  /** Arena theme driving the 3D re-skin; null for the core stage. */
  readonly theme: ArenaThemeId | null;
  /** Primary accent (CSS color): selection bar, art wash, universe dot. */
  readonly accent: string;
  /** Secondary accent (CSS color): gradient partner / glow. */
  readonly accent2: string;
  /** Ink color legible on top of the accent gradient. */
  readonly ink: string;
  /** Small badge rendered beside the universe label: CORE / THEME. */
  readonly tag: string;
}

/**
 * The six launch stages. Accent pairs mirror `UNIVERSE_META.color/accent` and
 * `THEME_ATMOSPHERES[...].accent` so the menu, HUD and 3D sky stay in one
 * palette. Pure data: no assets, no network, CSS colors and inline SVG only.
 */
export const STAGE_OPTIONS: readonly StageOption[] = [
  {
    id: 'celestial-torii',
    label: 'CELESTIAL TORII',
    universe: 'CELESTIAL OPEN',
    description: 'The core stage. Torii gates over a sea of clouds, and a horizon that remembers every fight.',
    theme: null,
    accent: '#e04427',
    accent2: '#f2ad32',
    ink: '#f7f0df',
    tag: 'CORE',
  },
  {
    id: 'dragonball',
    label: 'CRATER OF BROKEN LIMITS',
    universe: 'DRAGON BALL',
    description: 'Shattered spires and a molten ring light, where warriors break their limits under an ember sky.',
    theme: 'dragonball',
    accent: '#ff7a1a',
    accent2: '#ffd23f',
    ink: '#1b1630',
    tag: 'THEME',
  },
  {
    id: 'onepiece',
    label: 'GRAND LINE SHRINE',
    universe: 'ONE PIECE',
    description: 'Sea haze, festival pennants and ship silhouettes drifting past the shrine gate.',
    theme: 'onepiece',
    accent: '#e23b32',
    accent2: '#f6d365',
    ink: '#101a2b',
    tag: 'THEME',
  },
  {
    id: 'naruto',
    label: 'VALLEY OF THE END',
    universe: 'NARUTO',
    description: 'Twin guardian statues watch a waterfall thunder beneath storm light and falling leaves.',
    theme: 'naruto',
    accent: '#f28a22',
    accent2: '#6f8cff',
    ink: '#1a1624',
    tag: 'THEME',
  },
  {
    id: 'jojo',
    label: 'MORIOH NIGHT PARADE',
    universe: "JOJO'S BIZARRE ADVENTURE",
    description: 'Ferris wheel glow, street lamps and floating manga panels over a restless night town.',
    theme: 'jojo',
    accent: '#a874e8',
    accent2: '#f6d365',
    ink: '#130f22',
    tag: 'THEME',
  },
  {
    id: 'bleach',
    label: 'SOUL SOCIETY ROOFTOPS',
    universe: 'BLEACH',
    description: 'White towers under a cold moon while reishi motes drift between split banners.',
    theme: 'bleach',
    accent: '#8e8e9a',
    accent2: '#f2ede2',
    ink: '#0c0c13',
    tag: 'THEME',
  },
];

/** Convenience lookup for hosts that only hold an id. */
export function stageOptionById(id: string): StageOption | null {
  return STAGE_OPTIONS.find((stage) => stage.id === id) ?? null;
}

export interface StageSelectOptions {
  /** Element the overlay is appended to (usually the UI root or body). */
  readonly mount: HTMLElement;
  readonly stages: readonly StageOption[];
  readonly selectedId: string | null;
  /** Fired when the selection changes, and once more on confirm. */
  readonly onSelect: (id: string) => void;
  /** Fired after the overlay closes (Escape, scrim, back or confirm). */
  readonly onClose: () => void;
}

let instanceCount = 0;

function pad2(value: number): string {
  return String(value).padStart(2, '0');
}

/**
 * Inline SVG glyphs on the shared 24-unit / 1.8-stroke ink grid. Drawn inline
 * (not via the shared sprite) so the component renders correctly even when
 * mounted without GameUI's icon sprite. All original geometry.
 */
const STAGE_GLYPHS: Record<string, string> = {
  'celestial-torii': `
    <path d="M3 4.6c2.8 1.5 6 2.2 9 2.2s6.2-.7 9-2.2"/>
    <path d="M4.6 9.8h14.8"/>
    <path d="M12 6.8v3"/>
    <path d="M6.8 9.8V20M17.2 9.8V20"/>
    <path d="M3.5 20.3h17"/>`,
  dragonball: `
    <circle cx="12" cy="12" r="8.4"/>
    <path fill="currentColor" stroke="none" d="m12 8.2.9 2 2 .9-2 .9-.9 2-.9-2-2-.9 2-.9z"/>
    <circle cx="7.9" cy="8.4" r=".8" fill="currentColor" stroke="none"/>
    <circle cx="16.1" cy="8.4" r=".8" fill="currentColor" stroke="none"/>
    <circle cx="12" cy="16.6" r=".8" fill="currentColor" stroke="none"/>`,
  onepiece: `
    <path d="M5.2 13.4c0-4.1 3-7.2 6.8-7.2s6.8 3.1 6.8 7.2"/>
    <path d="M2.8 13.4h18.4"/>
    <path d="M2.8 13.4c2.6 1.8 5.6 2.7 9.2 2.7s6.6-.9 9.2-2.7"/>
    <path d="M7.6 9.4c2.9.7 5.9.7 8.8 0"/>`,
  naruto: `
    <path d="M12 3.4c4.6 2.9 6.9 6.6 6.9 10.4a6.9 6.9 0 0 1-13.8 0C5.1 10 7.4 6.3 12 3.4Z"/>
    <path d="M12 7v10.6M12 10.4 9.4 8.7M12 13.8l2.7-1.8"/>`,
  jojo: `
    <path d="m12 3.6 2.1 5 5.4.4-4.1 3.5 1.3 5.3-4.7-2.9-4.7 2.9 1.3-5.3-4.1-3.5 5.4-.4z"/>`,
  bleach: `
    <path d="M19.8 4.2 8.9 15.1"/>
    <path d="M19.8 4.2 17 4.5M19.8 4.2l-.3 2.8"/>
    <path d="m6.8 13 4.2 4.2"/>
    <path d="m4.6 19.4 3.2-3.2"/>`,
};

/** Fallback for host-supplied stages without a dedicated glyph. */
const FALLBACK_GLYPH = `
  <path d="M12 3.2 20.8 12 12 20.8 3.2 12z"/>
  <path class="sv-stage-select__glyph-dot" d="M12 9.6 14.4 12 12 14.4 9.6 12z" fill="currentColor" stroke="none"/>`;

const BACK_GLYPH = `<path d="M20.5 12H4.2M10.6 5.6 4.2 12l6.4 6.4"/>`;
const CHECK_GLYPH = `<path d="m4.5 12.5 4.6 4.6L19.8 6.4"/>`;

function glyphSvg(paths: string, size = 30): string {
  return (
    `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor"` +
    ` stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false">` +
    `${paths}</svg>`
  );
}

/**
 * Self-contained stage selection sheet. Renders once, then only mutates
 * classes/attributes; never touches simulation state.
 */
export class StageSelect {
  private readonly mount: HTMLElement;
  private readonly el: HTMLElement;
  private readonly onSelect: (id: string) => void;
  private readonly onClose: () => void;
  private readonly id: string;

  private stages: readonly StageOption[];
  private selectedId: string | null;
  private openState = false;
  private opener: HTMLElement | null = null;
  private focusTimer = 0;

  constructor(options: StageSelectOptions) {
    this.mount = options.mount;
    this.stages = options.stages;
    this.selectedId = options.selectedId;
    this.onSelect = options.onSelect;
    this.onClose = options.onClose;
    this.id = `sv-stage-select-${++instanceCount}`;

    this.el = document.createElement('div');
    this.el.className = 'sv-stage-select';
    this.el.setAttribute('role', 'dialog');
    this.el.setAttribute('aria-modal', 'true');
    this.el.setAttribute('aria-labelledby', `${this.id}-title`);
    this.el.hidden = true;
    this.el.setAttribute('aria-hidden', 'true');
    this.el.innerHTML = this.template();
    this.mount.appendChild(this.el);

    this.renderStages();
    this.el.addEventListener('click', this.onClick);
    // Keydown lives on the document (gated by openState) so Escape and the
    // arrow keys keep working even when focus sits outside the overlay —
    // e.g. in the gap between open() and the deferred focus call.
    document.addEventListener('keydown', this.onKeyDown);
  }

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  get isOpen(): boolean {
    return this.openState;
  }

  get selected(): string | null {
    return this.selectedId;
  }

  /** Root element, for hosts that need to tag or measure the overlay. */
  get root(): HTMLElement {
    return this.el;
  }

  open(): void {
    if (this.openState) {
      this.focusSelected();
      return;
    }
    this.openState = true;
    this.opener = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    this.el.hidden = false;
    this.el.setAttribute('aria-hidden', 'false');
    this.syncSelection();
    this.syncMeta();
    this.focusSelected();
  }

  close(): void {
    if (!this.openState) return;
    this.openState = false;
    window.clearTimeout(this.focusTimer);
    this.el.hidden = true;
    this.el.setAttribute('aria-hidden', 'true');
    const opener = this.opener;
    this.opener = null;
    if (opener && opener.isConnected && opener.offsetParent !== null) focusElement(opener);
  }

  /**
   * Swap the stage list and/or selection at runtime. Rebuilds the cards only
   * when the id sequence actually changed, so selection pulses stay cheap.
   */
  refresh(stages: readonly StageOption[], selectedId: string | null): void {
    const idsChanged =
      stages.length !== this.stages.length ||
      stages.some((stage, index) => stage.id !== this.stages[index]?.id);
    this.stages = stages;
    this.selectedId = selectedId;
    if (idsChanged) this.renderStages();
    else {
      this.syncSelection();
      this.syncMeta();
    }
  }

  destroy(): void {
    window.clearTimeout(this.focusTimer);
    this.el.removeEventListener('click', this.onClick);
    document.removeEventListener('keydown', this.onKeyDown);
    this.el.remove();
  }

  // ---------------------------------------------------------------------------
  // Markup
  // ---------------------------------------------------------------------------

  private template(): string {
    return `
      <button type="button" class="sv-stage-select__scrim" data-action="close" aria-label="Close stage select" tabindex="-1"></button>
      <div class="sv-stage-select__panel">
        <header class="sv-stage-select__head">
          <button type="button" class="sv-stage-select__back" data-action="close">
            ${glyphSvg(BACK_GLYPH, 18)} <span>BACK</span>
          </button>
          <div class="sv-stage-select__heading">
            <span class="sv-stage-select__kicker"><i aria-hidden="true"></i>STAGE SELECT</span>
            <h2 id="${this.id}-title">CHOOSE THE BATTLEGROUND</h2>
          </div>
          <span class="sv-stage-select__index" data-stage-index>01 / 06</span>
        </header>
        <div class="sv-stage-select__body">
          <div class="sv-stage-select__grid" data-stage-list role="radiogroup" aria-label="Stage"></div>
          <p class="sv-stage-select__empty" data-stage-empty hidden>NO STAGES REGISTERED</p>
        </div>
        <footer class="sv-stage-select__foot">
          <div class="sv-stage-select__keyhints">
            <span><kbd>←</kbd><kbd>→</kbd> BROWSE</span>
            <span><kbd>ENTER</kbd> SELECT</span>
            <span><kbd>ESC</kbd> BACK</span>
          </div>
          <strong class="sv-stage-select__current" data-stage-current>—</strong>
          <div class="sv-stage-select__actions">
            <button type="button" class="sv-stage-select__btn sv-stage-select__btn--ghost" data-action="close">BACK</button>
            <button type="button" class="sv-stage-select__btn sv-stage-select__btn--primary" data-action="confirm" data-confirm-btn disabled>FIGHT</button>
          </div>
        </footer>
        <div class="sv-stage-select__sr" role="status" aria-live="polite" data-stage-live></div>
      </div>
    `;
  }

  private cardMarkup(stage: StageOption, index: number): string {
    return `
      <button type="button" class="sv-stage-select__card" role="radio" aria-checked="false"
        data-action="pick" data-stage-id="${esc(stage.id)}"
        style="--stage:${esc(stage.accent)};--stage-glow:${esc(stage.accent2)};--stage-ink:${esc(stage.ink)};--i:${index}">
        <span class="sv-stage-select__num" aria-hidden="true">${pad2(index + 1)}</span>
        <span class="sv-stage-select__art" aria-hidden="true">${glyphSvg(STAGE_GLYPHS[stage.id] ?? FALLBACK_GLYPH)}<span class="sv-stage-select__mark">${glyphSvg(CHECK_GLYPH, 12)}</span></span>
        <span class="sv-stage-select__copy">
          <span class="sv-stage-select__meta">
            <em class="sv-stage-select__universe"><i aria-hidden="true"></i>${esc(stage.universe)}</em>
            <span class="sv-stage-select__tag">${esc(stage.tag)}</span>
          </span>
          <b class="sv-stage-select__name">${esc(stage.label)}</b>
          <span class="sv-stage-select__desc">${esc(stage.description)}</span>
        </span>
      </button>
    `;
  }

  // ---------------------------------------------------------------------------
  // Rendering
  // ---------------------------------------------------------------------------

  private renderStages(): void {
    q(this.el, '[data-stage-list]').innerHTML = this.stages
      .map((stage, index) => this.cardMarkup(stage, index))
      .join('');
    this.syncSelection();
    this.syncMeta();
  }

  private syncSelection(): void {
    for (const card of this.cardElements()) {
      const selected = card.dataset.stageId === this.selectedId;
      card.classList.toggle('is-selected', selected);
      card.setAttribute('aria-checked', selected ? 'true' : 'false');
    }
    const empty = this.el.querySelector<HTMLElement>('[data-stage-empty]');
    if (empty) empty.hidden = this.stages.length > 0;
    q<HTMLButtonElement>(this.el, '[data-confirm-btn]').disabled = !this.selectedId;
  }

  private syncMeta(): void {
    const total = this.stages.length;
    const index = this.stages.findIndex((stage) => stage.id === this.selectedId);
    q(this.el, '[data-stage-index]').textContent =
      total > 0 ? `${pad2(index >= 0 ? index + 1 : 1)} / ${pad2(total)}` : '00 / 00';
    q(this.el, '[data-stage-current]').textContent =
      index >= 0 ? this.stages[index].label : 'NO STAGE';
  }

  private announce(message: string): void {
    const live = this.el.querySelector<HTMLElement>('[data-stage-live]');
    if (live) live.textContent = message;
  }

  private cardElements(): HTMLButtonElement[] {
    return qa<HTMLButtonElement>(this.el, '.sv-stage-select__card');
  }

  // ---------------------------------------------------------------------------
  // Interaction
  // ---------------------------------------------------------------------------

  private readonly onClick = (event: MouseEvent): void => {
    const target = event.target instanceof Element ? event.target : null;
    const actionEl = target?.closest<HTMLElement>('[data-action]');
    if (!actionEl) return;
    switch (actionEl.dataset.action) {
      case 'close':
        this.closeAndNotify();
        break;
      case 'confirm':
        this.confirm();
        break;
      case 'pick': {
        const id = actionEl.dataset.stageId;
        if (id) this.select(id);
        break;
      }
      default:
        break;
    }
  };

  private readonly onKeyDown = (event: KeyboardEvent): void => {
    if (!this.openState || event.defaultPrevented) return;
    const key = event.key;

    if (key === 'Escape') {
      event.preventDefault();
      this.closeAndNotify();
      return;
    }
    if (key === 'Tab') {
      this.trapTab(event);
      return;
    }
    if (key === 'Home' || key === 'End') {
      const cards = this.cardElements();
      if (!cards.length) return;
      event.preventDefault();
      const card = key === 'Home' ? cards[0] : cards[cards.length - 1];
      focusElement(card);
      const id = card.dataset.stageId;
      if (id) this.select(id);
      return;
    }
    if (key === 'ArrowUp' || key === 'ArrowDown' || key === 'ArrowLeft' || key === 'ArrowRight') {
      event.preventDefault();
      this.moveSelection(key === 'ArrowLeft' || key === 'ArrowUp' ? -1 : 1);
    }
  };

  /** Select a stage, refresh visuals and report to the host. */
  private select(id: string): void {
    if (this.selectedId === id) return;
    this.selectedId = id;
    this.syncSelection();
    this.syncMeta();
    const option = this.stages.find((stage) => stage.id === id);
    if (option) this.announce(`${option.label}. ${option.universe}.`);
    this.safeCall('onSelect', () => this.onSelect(id));
  }

  /** Confirm button: report the current pick, then hand closing to the host. */
  private confirm(): void {
    if (!this.selectedId) return;
    const id = this.selectedId;
    const option = this.stages.find((stage) => stage.id === id);
    if (option) this.announce(`${option.label}. Fight!`);
    this.safeCall('onSelect', () => this.onSelect(id));
    this.closeAndNotify();
  }

  private closeAndNotify(): void {
    this.close();
    this.safeCall('onClose', () => this.onClose());
  }

  private moveSelection(direction: number): void {
    const cards = this.cardElements();
    if (!cards.length) return;
    const active = document.activeElement;
    const index = active instanceof HTMLElement ? cards.findIndex((card) => card === active || card.contains(active)) : -1;
    const next =
      index === -1 ? (direction > 0 ? 0 : cards.length - 1) : (index + direction + cards.length) % cards.length;
    const card = cards[next];
    focusElement(card);
    const id = card.dataset.stageId;
    if (id) this.select(id);
  }

  private trapTab(event: KeyboardEvent): void {
    const items = focusables(this.el);
    if (items.length === 0) {
      event.preventDefault();
      return;
    }
    const active = document.activeElement;
    const index = active instanceof HTMLElement ? items.indexOf(active) : -1;
    if (!event.shiftKey && (index === -1 || index === items.length - 1)) {
      event.preventDefault();
      focusElement(items[0]);
    } else if (event.shiftKey && index <= 0) {
      event.preventDefault();
      focusElement(items[items.length - 1]);
    }
  }

  private focusSelected(): void {
    window.clearTimeout(this.focusTimer);
    this.focusTimer = window.setTimeout(() => {
      if (!this.openState) return;
      const cards = this.cardElements();
      const target = cards.find((card) => card.dataset.stageId === this.selectedId) ?? cards[0];
      focusElement(target ?? null);
    }, 30);
  }

  /** Host callbacks must never break the overlay (mirrors GameUI.callHost). */
  private safeCall(label: string, fn: () => void): void {
    try {
      fn();
    } catch (error) {
      console.error(`[StageSelect] ${label} failed`, error);
    }
  }
}
