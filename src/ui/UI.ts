import '../../assets/fonts/fonts.css';
import './ui.css';

import type { GameSettings, QualitySetting } from '../core/Settings';
import { defaultSettings } from '../core/Settings';
import type { Battle } from '../combat/Battle';
import type { MoveDef } from '../combat/MoveTypes';
import type { MatchReward, PlayerProfile } from '../progression/ProfileTypes';
import type { FighterSpec, UniverseId } from '../fighters/roster/Shared';
import { icon, iconSprite, fighterSigil, specialIcon } from './Icons';
import { BattleHud } from './Hud';
import { TouchControls } from './TouchControls';
import { StageSelect, STAGE_OPTIONS } from './StageSelect';
import { ProgressionPanel } from './ProgressionPanel';
import {
  DIFFICULTIES,
  FIGHTERS,
  FIGHTER_IDS,
  UNIVERSES,
  QUALITY_OPTIONS,
  SYSTEM_CONTROLS,
  cooldownSeconds,
  difficultyMeta,
  fighterStatBars,
  isStartingFighter,
  keyForButton,
  modeLabel,
  modeShort,
  moveIcon,
  moveSummary,
  normalMoves,
  specialMoves,
  rosterUiGroups,
  touchEnabled,
  ultimateMove,
  universeOf,
  type DeviceKind,
} from './data';
import { clamp01, esc, focusElement, focusables, prefersReducedMotion, q, qa } from './dom';
import {
  emitUiSound,
  type AIDifficulty,
  type FighterId,
  type MatchConfig,
  type MatchMode,
  type TouchSource,
  type UIHost,
  type UiSoundId,
} from './types';

export type { AIDifficulty, FighterId, MatchConfig, MatchMode, TouchSource, UIHost } from './types';

/**
 * Optional capabilities the Game can expose to the UI. Everything is optional
 * so the original 2-fighter preview harness still typechecks.
 */
export interface GameUIHost extends UIHost {
  isFighterUnlocked?(id: string): boolean;
  unlockFighter?(id: string): boolean;
  fighterUnlockCost?(id: string): number;
  getProfile?(): PlayerProfile | null;
  getSpecs?(): readonly FighterSpec[];
  setStage?(id: string): void;
  getStage?(): string;
  unlockForm?(id: string, index: number): boolean;
  purchaseUpgrade?(id: string, track: string): boolean;
}

type Screen = 'title' | 'mode' | 'select' | 'battle' | 'results';
type SheetKind = 'settings' | 'controls' | null;

interface SideRefs {
  root: HTMLElement;
  combo: HTMLElement;
  comboHits: HTMLElement;
  comboDamage: HTMLElement;
  damage: HTMLElement;
}

const SCREEN_LABELS: Record<Screen, string> = {
  title: 'Main menu',
  mode: 'Match format',
  select: 'Fighter select',
  battle: 'Match in progress',
  results: 'Match results',
};
function pad2(value: number): string {
  return String(value).padStart(2, '0');
}

/**
 * DOM overlay front-end for Stickverse: Limit Break.
 *
 * The Game owns simulation and 3D presentation. This class owns every 2D
 * screen, asks the host for intents and never mutates a Battle.
 */
export class GameUI {
  private readonly host: GameUIHost;
  private readonly mount: HTMLElement;
  private readonly el: HTMLElement;
  private readonly hud: BattleHud;
  private readonly touch: TouchControls;

  private settings: GameSettings;
  private screen: Screen = 'title';
  private p1: FighterId = 'goku';
  private p2: FighterId = 'naruto';
  private mode: MatchMode = 'cpu';
  private difficulty: AIDifficulty = 'standard';
  private focusFighter: FighterId = 'goku';
  private selectReturn: 'title' | 'mode' = 'title';
  private controlsFighter: FighterId = 'goku';
  private universeFilter: UniverseId | 'all' = 'all';
  private stageId = 'celestial-torii';
  private readonly stageSelect: StageSelect;
  private progressionPanel: ProgressionPanel | null = null;
  private controlsDevice: DeviceKind = 'keyboard';
  private controlsPlayer: 0 | 1 = 0;

  private battle: Battle | null = null;
  private lastReward: MatchReward | null = null;
  private battleUnsubs: Array<() => void> = [];
  private resultTimer = 0;
  private vsTimer = 0;
  private bootTimer = 0;
  private sheetTimer = 0;
  private toastTimer = 0;
  private focusTimer = 0;

  private vsOpen = false;
  private pauseOpen = false;
  private bootOpen = false;
  private sheet: SheetKind = null;
  private sheetOpener: HTMLElement | null = null;
  private fullscreen = false;
  private touchOverride: TouchSource | null = null;
  private firstScreen = true;

  private lastPointerAt = 0;
  private fpsShown = 60;
  private lastUpdateAt = 0;
  private gamepadTimer = 0;
  private padButtons: boolean[] = [];
  private padDir = '';
  private padRepeatAt = 0;

  constructor(root: HTMLElement, host: GameUIHost, settings: GameSettings) {
    this.host = host;
    this.mount = root;
    this.settings = { ...settings };
    this.el = document.createElement('div');
    this.el.className = 'sv-ui';
    this.el.dataset.screen = 'title';
    this.el.innerHTML = this.template();
    this.mount.appendChild(this.el);
    this.hud = new BattleHud();
    q(this.el, '[data-hud-mount]').appendChild(this.hud.root);
    this.touch = new TouchControls(() => this.touchOverride ?? this.host.touchSource);
    this.el.appendChild(this.touch.root);
    this.stageId = this.host.getStage?.() ?? this.stageId;
    this.stageSelect = new StageSelect({
      mount: this.el,
      stages: STAGE_OPTIONS,
      selectedId: this.stageId,
      onSelect: (id) => {
        this.stageId = id;
        this.host.setStage?.(id);
        this.refreshStageLabel();
      },
      onClose: () => {
        this.refreshUtility();
      },
    });
    this.buildRoster();
    this.buildRivalChoices();
    this.buildUniverseTabs();
    this.buildControlsTabs();
    this.refreshTitleFighters();
    this.refreshStageLabel();
    this.bind();
    this.applyUiPrefs();
    this.refreshUtility();
    this.refreshMode();
    this.refreshSelect();
    this.refreshCurrency();
    this.refreshSettings();
    this.setFullscreen(Boolean(document.fullscreenElement));
    this.syncTouch();
    this.setScreen('title', false);
    this.showBoot();
    this.startGamepadLoop();
  }

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /** Select two registered fighters before the title screen is shown. */
  setSelection(p1: string, p2: string): void {
    if (!Object.prototype.hasOwnProperty.call(FIGHTERS, p1)) return;
    if (!Object.prototype.hasOwnProperty.call(FIGHTERS, p2)) return;
    this.p1 = p1 as FighterId;
    this.p2 = p2 as FighterId;
    this.focusFighter = this.p1;
    this.controlsFighter = this.p1;
    this.refreshSelect();
  }

  showTitle(): void {
    this.dismissBoot();
    this.refreshCurrency();
    this.clearBattleBinding();
    this.closeSheet(true);
    this.setPauseVisual(false);
    this.finishVs(true);
    window.clearTimeout(this.resultTimer);
    this.setScreen('title');
    this.hud.hide();
    this.hud.setBattle(null);
    this.syncTouch();
    this.callHost(() => this.host.setShowcaseMode('duel'), 'setShowcaseMode');
    this.preview(0, this.p1);
    this.preview(1, this.p2);
    this.announceLive('Main menu. Versus, move list, settings.');
    this.scheduleFocus(() => {
      this.moveFocusTo(this.activeScreen().querySelector<HTMLElement>('.sv-mainmenu__item'));
    }, 30);
  }

  showSelect(): void {
    this.dismissBoot();
    this.closeSheet(true);
    this.setPauseVisual(false);
    this.finishVs(true);
    this.selectReturn = 'title';
    this.setScreen('select');
    this.hud.hide();
    this.syncTouch();
    this.callHost(() => this.host.setShowcaseMode('roster'), 'setShowcaseMode');
    this.refreshSelect();
    this.announceLive('Fighter select. Choose player one and the rival.');
    this.scheduleFocus(() => {
      this.moveFocusTo(q(this.el, `.sv-roster-card[data-id="${this.p1}"]`));
    }, 30);
  }

  showBattle(): void {
    this.dismissBoot();
    this.closeSheet(true);
    this.setPauseVisual(false);
    window.clearTimeout(this.resultTimer);
    this.setScreen('battle');
    this.callHost(() => this.host.setShowcaseMode('none'), 'setShowcaseMode');
    this.hud.show();
    this.hud.setFpsVisible(this.settings.showFps);
    this.syncTouch();
    this.syncTouchSpecials();
    if (!this.vsOpen) this.focusBattle();
  }

  showResults(winner: 0 | 1 | null, reward: MatchReward | null = null): void {
    this.lastReward = reward;
    this.dismissBoot();
    this.closeSheet(true);
    this.setPauseVisual(false);
    this.finishVs(true);
    window.clearTimeout(this.resultTimer);
    this.hud.hide();
    this.setScreen('results');
    this.syncTouch();
    this.renderResults(winner);
    this.refreshCurrency();
    this.callHost(() => this.host.setShowcaseMode('duel'), 'setShowcaseMode');
    this.preview(0, this.p1);
    this.preview(1, this.p2);
    this.announceLive(winner === null ? 'Match drawn.' : `${FIGHTERS[this.p1].name} versus ${FIGHTERS[this.p2].name}. Results.`);
    this.scheduleFocus(() => {
      this.moveFocusTo(q(this.el, '[data-action="results-rematch"]'));
    }, 30);
  }

  showPause(paused: boolean): void {
    if (paused && this.screen !== 'battle') return;
    this.setPauseVisual(paused);
    if (!paused) this.closeSheet(true);
    if (paused) {
      this.refreshPauseScore();
      this.announceLive('Match paused.');
      this.scheduleFocus(() => {
        this.moveFocusTo(q(this.el, '[data-action="pause-resume"]'));
      }, 30);
    }
  }

  update(battle: Battle | null, opts: { fps?: number; paused?: boolean } = {}): void {
    if (battle !== this.battle) this.bindBattle(battle);
    if (opts.fps !== undefined) {
      this.fpsShown = opts.fps;
    } else if (this.lastUpdateAt > 0) {
      const now = performance.now();
      const delta = (now - this.lastUpdateAt) / 1000;
      if (delta > 0.0005) this.fpsShown += (1 / delta - this.fpsShown) * 0.08;
      this.lastUpdateAt = now;
    } else {
      this.lastUpdateAt = performance.now();
    }
    if (this.settings.showFps) this.hud.update(battle, { fps: this.fpsShown, paused: opts.paused });
    else this.hud.update(battle, { paused: opts.paused });
    if (opts.paused && this.screen === 'battle' && !this.pauseOpen && !this.vsOpen && !this.sheet) {
      this.setPauseVisual(true);
      this.refreshPauseScore();
    }
  }

  setTouchSource(source: TouchSource): void {
    this.touchOverride = source;
  }

  setFullscreen(on: boolean): void {
    this.fullscreen = on;
    this.refreshUtility();
    this.el.dataset.fullscreen = on ? 'true' : 'false';
  }

  destroy(): void {
    this.clearBattleBinding();
    window.clearTimeout(this.resultTimer);
    window.clearTimeout(this.vsTimer);
    window.clearTimeout(this.bootTimer);
    window.clearTimeout(this.sheetTimer);
    window.clearTimeout(this.toastTimer);
    window.clearTimeout(this.focusTimer);
    window.clearInterval(this.gamepadTimer);
    window.removeEventListener('keydown', this.onKeyDown, true);
    window.removeEventListener('fullscreenchange', this.onFullscreenChange);
    document.removeEventListener('pointerdown', this.onDocumentPointerDown, true);
    this.el.removeEventListener('click', this.onClick);
    this.el.removeEventListener('pointerover', this.onPointerOver);
    this.el.removeEventListener('focusin', this.onFocusIn);
    this.el.removeEventListener('input', this.onInput);
    this.el.removeEventListener('change', this.onChange);
    this.hud.destroy();
    this.touch.destroy();
    this.stageSelect.destroy();
    this.progressionPanel?.destroy();
    this.el.remove();
  }

  // ---------------------------------------------------------------------------
  // Markup
  // ---------------------------------------------------------------------------

  private template(): string {
    return `
      ${iconSprite()}
      <div class="sv-utility" data-utility>
        <button type="button" class="sv-utility__btn" data-action="pause" data-pause-btn aria-label="Pause match" title="Pause (Esc)" hidden>
          ${icon('pause', { size: 19 })}
        </button>
        <button type="button" class="sv-utility__btn" data-action="audio" data-audio-btn aria-label="Mute sound" aria-pressed="true" title="Sound">
          ${icon('soundOn', { size: 19 })}
        </button>
        <button type="button" class="sv-utility__btn" data-action="fullscreen" data-fs-btn aria-label="Enter fullscreen" aria-pressed="false" title="Fullscreen">
          ${icon('fullscreenEnter', { size: 19 })}
        </button>
      </div>

      <main class="sv-stage">
        ${this.titleMarkup()}
        ${this.modeMarkup()}
        ${this.selectMarkup()}
        ${this.battleMarkup()}
        ${this.resultsMarkup()}
      </main>

      <div class="sv-toast" data-toast role="status" aria-live="polite"></div>
      <div class="sv-wipe" data-wipe aria-hidden="true"></div>

      ${this.settingsMarkup()}
      ${this.controlsMarkup()}
      ${this.pauseMarkup()}
      ${this.vsMarkup()}

      <div class="sv-sr" role="status" aria-live="polite" data-live></div>
      ${this.bootMarkup()}
    `;
  }

  private titleMarkup(): string {
    return `
      <section class="sv-screen sv-title" data-screen-el="title" aria-label="Main menu">
        <div class="sv-title__sun" aria-hidden="true"><i></i><i></i><i></i></div>
        <div class="sv-title__slash" aria-hidden="true"></div>
        <div class="sv-title__halftone" aria-hidden="true"></div>
        <div class="sv-title__frame">
          <header class="sv-title__masthead sv-reveal" style="--i:0">
            <span class="sv-kicker"><i class="sv-kicker__dot"></i> CELESTIAL OPEN · INVITATIONAL 01</span>
            <span class="sv-title__seal" aria-hidden="true"><b>SV</b><small>LIMIT<br>BREAK</small></span>
          </header>
          <div class="sv-title__hero">
            <div class="sv-title__logoblock">
              <p class="sv-overline sv-reveal" style="--i:1">TWO FISTS. ONE SKY. NO CEILING.</p>
              <h1 class="sv-title__logo sv-reveal" style="--i:2" aria-label="Stickverse: Limit Break">
                <span class="sv-title__brand">STICKVERSE</span>
                <span class="sv-title__word">LIMIT</span>
                <span class="sv-title__word sv-title__word--stroke">BREAK</span>
              </h1>
              <p class="sv-title__deck sv-reveal" style="--i:3">
                The tournament at the edge of the sky. Break the wall,
                or become the one who holds it.
              </p>
            </div>
            <aside class="sv-title__card sv-reveal" style="--i:3" aria-label="Tonight's main event">
              <span class="sv-title__card-kicker">MAIN EVENT</span>
              <div class="sv-title__fighter sv-title__fighter--sun">
                <span class="sv-title__fighter-num">01</span>
                <div><b data-title-p1>GOKU</b><small data-title-p1-sub>DRAGON BALL · BALANCED</small></div>
                <i aria-hidden="true"></i>
              </div>
              <div class="sv-title__fighter sv-title__fighter--void">
                <span class="sv-title__fighter-num">02</span>
                <div><b data-title-p2>NARUTO</b><small data-title-p2-sub>NARUTO · BALANCED</small></div>
                <i aria-hidden="true"></i>
              </div>
              <div class="sv-title__card-foot">BEST OF THREE <span></span> 99 SECOND CLOCK</div>
            </aside>
          </div>
          <div class="sv-title__lower">
            <nav class="sv-mainmenu" data-nav-group aria-label="Main menu">
              <button type="button" class="sv-mainmenu__item" data-action="versus">
                <span class="sv-mainmenu__num">01</span>
                <span class="sv-mainmenu__copy"><b>VERSUS</b><small>Pick a format, then pick a fist</small></span>
                <span class="sv-mainmenu__icon">${icon('localVersus', { size: 24 })}</span>
                <span class="sv-mainmenu__chevron">${icon('chevronRight', { size: 20 })}</span>
              </button>
              <button type="button" class="sv-mainmenu__item" data-action="move-list">
                <span class="sv-mainmenu__num">02</span>
                <span class="sv-mainmenu__copy"><b>MOVE LIST</b><small>Normals, specials, frame data</small></span>
                <span class="sv-mainmenu__icon">${icon('keyboard', { size: 24 })}</span>
                <span class="sv-mainmenu__chevron">${icon('chevronRight', { size: 20 })}</span>
              </button>
              <button type="button" class="sv-mainmenu__item" data-action="progression">
                <span class="sv-mainmenu__num">03</span>
                <span class="sv-mainmenu__copy"><b>PROGRESSION</b><small>Mastery, forms, upgrades, challenges</small></span>
                <span class="sv-mainmenu__icon">${icon('charge', { size: 24 })}</span>
                <span class="sv-mainmenu__chevron">${icon('chevronRight', { size: 20 })}</span>
              </button>
              <button type="button" class="sv-mainmenu__item" data-action="settings">
                <span class="sv-mainmenu__num">04</span>
                <span class="sv-mainmenu__copy"><b>SETTINGS</b><small>Image, sound, touch, accessibility</small></span>
                <span class="sv-mainmenu__icon">${icon('sliders', { size: 24 })}</span>
                <span class="sv-mainmenu__chevron">${icon('chevronRight', { size: 20 })}</span>
              </button>
            </nav>
            <div class="sv-title__aside">
              <div class="sv-fs-hint">
                <span>${icon('touch', { size: 20 })}</span>
                <div><b>LANDSCAPE &amp; FULLSCREEN</b><small>Best view for the full arena</small></div>
                <button type="button" class="sv-fs-hint__btn" data-action="fullscreen" aria-label="Enter fullscreen">${icon('fullscreenEnter', { size: 18 })}</button>
              </div>
              <p class="sv-title__note">LOCAL VERSUS <span>·</span> CPU <span>·</span> TOUCH <span>·</span> GAMEPAD</p>
            </div>
          </div>
          <footer class="sv-title__foot">
            <div class="sv-keyhints">
              <span><kbd>↑</kbd><kbd>↓</kbd> NAVIGATE</span>
              <span><kbd>ENTER</kbd> SELECT</span>
              <span><kbd>ESC</kbd> BACK</span>
            </div>
            <span class="sv-build"><span data-currency>0 CR</span> <i>/</i> BUILD 0.5 <i>/</i> FOUNDATION</span>
          </footer>
        </div>
      </section>
    `;
  }

  private modeMarkup(): string {
    return `
      <section class="sv-screen sv-mode" data-screen-el="mode" aria-label="Match format">
        <div class="sv-mode__wash" aria-hidden="true"></div>
        <header class="sv-page-head sv-reveal" style="--i:0">
          <button type="button" class="sv-back" data-action="mode-back">
            ${icon('back', { size: 18 })} <span>TITLE</span>
          </button>
          <div class="sv-page-head__title">
            <span class="sv-kicker">MATCH MAKER</span>
            <h2>CHOOSE THE FORMAT</h2>
          </div>
          <span class="sv-page-head__index">02 <i>/</i> 03</span>
        </header>
        <div class="sv-mode__body">
          <p class="sv-mode__lede sv-reveal" style="--i:1">One screen, two intentions. Choose who shares the sky with you.</p>
          <div class="sv-mode__choices sv-reveal" data-nav-group role="radiogroup" aria-label="Match format" style="--i:2">
            <button type="button" class="sv-mode-choice" data-action="mode-pick" data-mode="cpu" role="radio" aria-checked="true">
              <span class="sv-mode-choice__num">01</span>
              <span class="sv-mode-choice__icon">${icon('cpu', { size: 46 })}</span>
              <div class="sv-mode-choice__copy">
                <h3>CPU CHALLENGE</h3>
                <p>An adaptive rival that reads your habits, punishes your greed and learns your jumps.</p>
                <span class="sv-mode-choice__meta">SOLO · ADAPTIVE AI · UNLOCKED ROSTER</span>
              </div>
              <span class="sv-mode-choice__mark">${icon('check', { size: 22 })}</span>
            </button>
            <button type="button" class="sv-mode-choice" data-action="mode-pick" data-mode="local" role="radio" aria-checked="false">
              <span class="sv-mode-choice__num">02</span>
              <span class="sv-mode-choice__icon">${icon('localVersus', { size: 46 })}</span>
              <div class="sv-mode-choice__copy">
                <h3>LOCAL VERSUS</h3>
                <p>Two players, one machine, no excuses. Keyboard and gamepad profiles stay split.</p>
                <span class="sv-mode-choice__meta">2 PLAYERS · SHARED SCREEN · FULL ROSTER</span>
              </div>
              <span class="sv-mode-choice__mark">${icon('check', { size: 22 })}</span>
            </button>
          </div>
          <div class="sv-mode__difficulty sv-reveal" data-nav-group data-difficulty-group aria-label="CPU difficulty" style="--i:3">
            <span class="sv-mode__difficulty-label">CPU LEVEL</span>
            <div class="sv-difficulty__options" role="radiogroup" aria-label="CPU difficulty">
              ${DIFFICULTIES.map(
                (entry) =>
                  `<button type="button" class="sv-difficulty__btn" data-action="difficulty" data-difficulty="${entry.id}" role="radio" aria-checked="${entry.id === 'standard'}">${entry.label}</button>`,
              ).join('')}
            </div>
            <p class="sv-mode__difficulty-note" data-difficulty-desc>${esc(difficultyMeta('standard').description)}</p>
          </div>
          <div class="sv-mode__rules sv-reveal" aria-label="Match rules" style="--i:4">
            <div><span>RULE 01</span><b>BEST OF THREE</b><small>Two rounds take the sky. The third is only for the stubborn.</small></div>
            <div><span>RULE 02</span><b>99 SECOND CLOCK</b><small>If time runs dry, the larger health bar takes the round.</small></div>
            <div><span>RULE 03</span><b>NO OUTSIDE HELP</b><small>Only fists, space, and whatever the sky remembers.</small></div>
          </div>
        </div>
        <footer class="sv-page-foot">
          <p class="sv-page-foot__note"><span class="sv-rule"></span> BEST OF THREE · 99 SECONDS · BOTH FIGHTERS OPEN</p>
          <div class="sv-page-foot__actions" data-nav-group>
            <button type="button" class="sv-btn sv-btn--ghost" data-action="mode-back">${icon('back', { size: 17 })} BACK</button>
            <button type="button" class="sv-btn sv-btn--primary" data-action="mode-continue">CHOOSE FIGHTERS ${icon('arrowRight', { size: 18 })}</button>
          </div>
        </footer>
      </section>
    `;
  }

  private selectMarkup(): string {
    return `
      <section class="sv-screen sv-select" data-screen-el="select" aria-label="Fighter select">
        <header class="sv-select__top sv-reveal" style="--i:0">
          <button type="button" class="sv-back" data-action="select-back">
            ${icon('back', { size: 18 })} <span>BACK</span>
          </button>
          <div class="sv-select__heading">
            <span class="sv-kicker">ROSTER / MATCH 03</span>
            <h2>CHOOSE YOUR FIST</h2>
          </div>
          <div class="sv-select__modechip">
            <span data-mode-chip>CPU · STANDARD</span>
            <button type="button" data-action="select-mode">CHANGE</button>
            <button type="button" data-action="stage">STAGE · <span data-stage-label>CELESTIAL TORII</span></button>
          </div>
        </header>
        <div class="sv-universe-tabs" data-universe-tabs role="tablist" aria-label="Filter roster by universe"></div>
        <div class="sv-select__stage">
          <aside class="sv-roster sv-reveal" aria-label="Player one roster" style="--i:1">
            <div class="sv-roster__head"><span>PLAYER ONE</span><i class="sv-rule"></i><span class="sv-roster__mark">P1</span></div>
            <div class="sv-roster__list" data-roster data-nav-group role="radiogroup" aria-label="Choose player one fighter"></div>
          </aside>
          <div class="sv-select__center" aria-hidden="true">
            <span class="sv-select__vs">VS</span>
            <i></i>
          </div>
          <aside class="sv-rival sv-reveal" aria-label="Player two or CPU rival" style="--i:3">
            <div class="sv-roster__head"><span>RIVAL</span><i class="sv-rule"></i><span class="sv-roster__mark" data-rival-mark>P2</span></div>
            <div class="sv-rival__display" data-rival-display></div>
            <div class="sv-rival__choices" data-rival-choices data-nav-group role="radiogroup" aria-label="Choose rival fighter"></div>
            <div class="sv-rival__mirror" data-mirror-note></div>
          </aside>
        </div>
        <div class="sv-select__dossier sv-reveal" style="--i:4">
          <div class="sv-dossier__quote">
            <span class="sv-kicker">WORDS BEFORE THE BELL</span>
            <blockquote data-quote>“A limit is just a door. Break it.”</blockquote>
            <span class="sv-dossier__source" data-quote-source>— RYUJIN</span>
          </div>
          <div class="sv-dossier__moves">
            <div class="sv-dossier__head"><span>SPECIAL ARTS</span><span>04 + LIMIT BREAK</span></div>
            <div class="sv-ability-row" data-abilities></div>
          </div>
          <div class="sv-select__actions" data-nav-group>
            <span class="sv-select__hint"><kbd>←</kbd><kbd>→</kbd> FIGHTER <kbd>TAB</kbd> SIDE <kbd>ENTER</kbd> START</span>
            <button type="button" class="sv-btn sv-btn--ghost" data-action="select-back">BACK</button>
            <button type="button" class="sv-btn sv-btn--primary" data-action="select-start">ENTER THE ARENA ${icon('play', { size: 18 })}</button>
          </div>
        </div>
      </section>
    `;
  }

  private battleMarkup(): string {
    return `
      <section class="sv-screen sv-battle" data-screen-el="battle" tabindex="-1" aria-label="Battle">
        <div class="sv-battle__hud" data-hud-mount></div>
        <div class="sv-battle__corner sv-battle__corner--tl" aria-hidden="true"></div>
        <div class="sv-battle__corner sv-battle__corner--tr" aria-hidden="true"></div>
        <div class="sv-battle__corner sv-battle__corner--bl" aria-hidden="true"></div>
        <div class="sv-battle__corner sv-battle__corner--br" aria-hidden="true"></div>
        <div class="sv-rotate-hint" data-rotate-hint>
          ${icon('touch', { size: 20 })}
          <span>ROTATE FOR THE FULL ARENA</span>
          <button type="button" class="sv-rotate-hint__btn" data-action="fullscreen">${icon('fullscreenEnter', { size: 16 })} FULLSCREEN</button>
          <button type="button" class="sv-rotate-hint__close" data-action="dismiss-rotate" aria-label="Dismiss rotate hint">${icon('close', { size: 14 })}</button>
        </div>
      </section>
    `;
  }

  private resultsMarkup(): string {
    return `
      <section class="sv-screen sv-results" data-screen-el="results" aria-label="Match results">
        <div class="sv-results__wash" data-result-wash aria-hidden="true"></div>
        <div class="sv-results__frame">
          <header class="sv-results__head sv-reveal" style="--i:0">
            <span class="sv-kicker">MATCH COMPLETE <i>/</i> CELESTIAL OPEN</span>
            <span class="sv-results__mode" data-result-mode>CPU · STANDARD</span>
          </header>
          <div class="sv-results__body sv-reveal" style="--i:1">
            <div class="sv-results__sigil" data-result-sigil aria-hidden="true"></div>
            <div class="sv-results__copy">
              <span class="sv-results__eyebrow" data-result-eyebrow>PLAYER ONE VICTORY</span>
              <h2 class="sv-results__title" data-result-title>RYUJIN <span>WINS</span></h2>
              <p class="sv-results__quote" data-result-quote></p>
              <div class="sv-results__scoreline">
                <span>ROUNDS</span>
                <strong data-result-score>2 — 0</strong>
                <em data-result-names>RYUJIN / SHIRO</em>
              </div>
            </div>
            <div class="sv-results__stats" data-result-stats></div>
          </div>
          <footer class="sv-results__foot sv-reveal" style="--i:2">
            <div class="sv-keyhints">
              <span><kbd>ENTER</kbd> RUN IT BACK</span>
              <span><kbd>ESC</kbd> TITLE</span>
            </div>
            <div class="sv-results__actions" data-nav-group>
              <button type="button" class="sv-btn sv-btn--ghost" data-action="results-title">${icon('back', { size: 17 })} TITLE</button>
              <button type="button" class="sv-btn sv-btn--primary" data-action="results-rematch">${icon('rematch', { size: 18 })} RUN IT BACK</button>
            </div>
          </footer>
        </div>
      </section>
    `;
  }

  private settingsMarkup(): string {
    return `
      <div class="sv-sheet sv-settings" data-sheet="settings" role="dialog" aria-modal="true" aria-labelledby="sv-settings-title" hidden>
        <button type="button" class="sv-sheet__scrim" data-action="sheet-close" aria-label="Close settings" tabindex="-1"></button>
        <div class="sv-sheet__panel">
          <header class="sv-sheet__head">
            <button type="button" class="sv-back" data-action="sheet-close">${icon('back', { size: 18 })} <span>RETURN</span></button>
            <div class="sv-sheet__title">
              <span class="sv-kicker">SYSTEM / CONFIG</span>
              <h2 id="sv-settings-title">SETTINGS</h2>
            </div>
            <span class="sv-sheet__note">CHANGES AUTO-SAVE</span>
          </header>
          <div class="sv-sheet__scroll">
            <div class="sv-settings__grid">
              <section class="sv-settings__group" aria-labelledby="sv-set-image">
                <header><span>01</span><h3 id="sv-set-image">IMAGE</h3></header>
                <div class="sv-field">
                  <span class="sv-field__label">PRESENTATION</span>
                  <div class="sv-quality" role="radiogroup" aria-label="Quality preset" data-nav-group>
                    ${QUALITY_OPTIONS.map(
                      (option) =>
                        `<button type="button" class="sv-quality__btn" data-action="quality" data-quality="${option.id}" role="radio" aria-checked="${option.id === 'auto'}"><b>${option.label}</b><small>${option.sub}</small></button>`,
                    ).join('')}
                  </div>
                </div>
                ${this.sliderMarkup('screenShake', 'SCREEN SHAKE', 0, 1.25, 0.05, 1, 'IMAGE / MOTION')}
                ${this.sliderMarkup('flashIntensity', 'IMPACT FLASH', 0, 1.25, 0.05, 1, 'IMAGE / IMPACT')}
                ${this.toggleMarkup('reduceMotion', 'REDUCE MOTION', 'Calm wipes, stagger and HUD pulses')}
                ${this.toggleMarkup('showFps', 'FPS COUNTER', 'Show a live frame-rate readout')}
              </section>
              <section class="sv-settings__group" aria-labelledby="sv-set-sound">
                <header><span>02</span><h3 id="sv-set-sound">SOUND</h3></header>
                ${this.sliderMarkup('masterVolume', 'MASTER', 0, 1, 0.05, 0.8)}
                ${this.sliderMarkup('sfxVolume', 'IMPACT SFX', 0, 1, 0.05, 0.85)}
                ${this.sliderMarkup('musicVolume', 'SCORE', 0, 1, 0.05, 0.55)}
                <p class="sv-help">All audio is synthesized at runtime. The score adapts to match intensity.</p>
              </section>
              <section class="sv-settings__group" aria-labelledby="sv-set-control">
                <header><span>03</span><h3 id="sv-set-control">CONTROL SURFACE</h3></header>
                <div class="sv-field">
                  <span class="sv-field__label">TOUCH CONTROLS</span>
                  <div class="sv-segment" role="radiogroup" aria-label="Touch controls" data-touch-group>
                    <button type="button" data-action="touch-mode" data-touch="auto" role="radio" aria-checked="true">AUTO</button>
                    <button type="button" data-action="touch-mode" data-touch="on" role="radio" aria-checked="false">ON</button>
                    <button type="button" data-action="touch-mode" data-touch="off" role="radio" aria-checked="false">OFF</button>
                  </div>
                </div>
                ${this.sliderMarkup('touchScale', 'TOUCH SCALE', 0.8, 1.3, 0.05, 1)}
                ${this.sliderMarkup('touchOpacity', 'TOUCH OPACITY', 0.35, 1, 0.05, 0.9)}
                ${this.sliderMarkup('touchDeadzone', 'STICK DEADZONE', 0.05, 0.35, 0.01, 0.14)}
                ${this.toggleMarkup('leftHanded', 'LEFT-HANDED LAYOUT', 'Mirror stick and action cluster')}
                <div class="sv-field sv-field--input">
                  <span class="sv-field__label">ACTIVE INPUTS</span>
                  <div class="sv-input-icons">
                    <span>${icon('keyboard', { size: 20 })}<small>KEYBOARD</small></span>
                    <span>${icon('gamepad', { size: 20 })}<small>GAMEPAD</small></span>
                    <span>${icon('touch', { size: 20 })}<small>TOUCH</small></span>
                  </div>
                  <p class="sv-help">All three can stay live at once. Touch controls only appear during a match.</p>
                </div>
              </section>
            </div>
            <div class="sv-settings__footer">
              <p>${icon('accessibility', { size: 18 })} Reduced motion follows your OS preference until overridden here.</p>
              <div class="sv-settings__footer-actions">
                <button type="button" class="sv-btn sv-btn--ghost" data-action="move-list">${icon('keyboard', { size: 16 })} MOVE LIST</button>
                <button type="button" class="sv-btn sv-btn--ghost" data-action="fullscreen"><span data-fs-icon>${icon('fullscreenEnter', { size: 16 })}</span> FULLSCREEN</button>
                <button type="button" class="sv-btn sv-btn--ghost" data-action="settings-reset">${icon('rematch', { size: 16 })} RESET DEFAULTS</button>
              </div>
            </div>
          </div>
        </div>
      </div>
    `;
  }

  private controlsMarkup(): string {
    return `
      <div class="sv-sheet sv-controls" data-sheet="controls" role="dialog" aria-modal="true" aria-labelledby="sv-controls-title" hidden>
        <button type="button" class="sv-sheet__scrim" data-action="sheet-close" aria-label="Close move list" tabindex="-1"></button>
        <div class="sv-sheet__panel">
          <header class="sv-sheet__head sv-sheet__head--controls">
            <button type="button" class="sv-back" data-action="sheet-close">${icon('back', { size: 18 })} <span>RETURN</span></button>
            <div class="sv-sheet__title">
              <span class="sv-kicker">COMBAT MANUAL / FRAME DATA</span>
              <h2 id="sv-controls-title">MOVE LIST</h2>
            </div>
            <div class="sv-device" data-nav-group role="radiogroup" aria-label="Input device">
              <button type="button" data-action="device" data-device="keyboard" role="radio" aria-checked="true" aria-label="Keyboard">${icon('keyboard', { size: 18 })}<span>KEYBOARD</span></button>
              <button type="button" data-action="device" data-device="gamepad" role="radio" aria-checked="false" aria-label="Gamepad">${icon('gamepad', { size: 18 })}<span>PAD</span></button>
              <button type="button" data-action="device" data-device="touch" role="radio" aria-checked="false" aria-label="Touch">${icon('touch', { size: 18 })}<span>TOUCH</span></button>
            </div>
          </header>
          <div class="sv-controls__subhead">
            <div class="sv-fighter-tabs" data-fighter-tabs data-nav-group role="tablist" aria-label="Fighter"></div>
            <div class="sv-player-tabs" data-nav-group role="radiogroup" aria-label="Key bindings for player">
              <button type="button" data-action="controls-player" data-player="0" role="radio" aria-checked="true">1P</button>
              <button type="button" data-action="controls-player" data-player="1" role="radio" aria-checked="false">2P</button>
            </div>
            <p class="sv-controls__note" data-controls-note></p>
          </div>
          <div class="sv-sheet__scroll" data-controls-body></div>
        </div>
      </div>
    `;
  }

  private pauseMarkup(): string {
    return `
      <div class="sv-pause" data-pause role="dialog" aria-modal="true" aria-labelledby="sv-pause-title" hidden>
        <div class="sv-pause__scrim" aria-hidden="true"></div>
        <div class="sv-pause__bed" aria-hidden="true"><span>HOLD</span><i></i><span>BREATHE</span></div>
        <div class="sv-pause__slab">
          <header class="sv-pause__head">
            <span class="sv-kicker">MATCH SUSPENDED</span>
            <span class="sv-pause__round" data-pause-round>ROUND 01</span>
          </header>
          <h2 id="sv-pause-title">PAUSED</h2>
          <div class="sv-pause__score">
            <div><span>P1</span><b data-pause-p1>RYUJIN</b><i data-pause-wins1>0</i></div>
            <em>—</em>
            <div><span data-pause-side2>P2</span><b data-pause-p2>SHIRO</b><i data-pause-wins2>0</i></div>
          </div>
          <nav class="sv-pausemenu" data-nav-group aria-label="Pause menu">
            <button type="button" data-action="pause-resume"><span>${icon('play', { size: 20 })}</span><b>RESUME</b><small>Back to the fight</small>${icon('chevronRight', { size: 18 })}</button>
            <button type="button" data-action="pause-controls"><span>${icon('keyboard', { size: 20 })}</span><b>MOVE LIST</b><small>Commands and frame data</small>${icon('chevronRight', { size: 18 })}</button>
            <button type="button" data-action="pause-settings"><span>${icon('sliders', { size: 20 })}</span><b>SETTINGS</b><small>Image, sound, touch</small>${icon('chevronRight', { size: 18 })}</button>
            <button type="button" data-action="pause-rematch"><span>${icon('rematch', { size: 20 })}</span><b>RESTART MATCH</b><small>Reset the score, keep the fire</small>${icon('chevronRight', { size: 18 })}</button>
            <button type="button" data-action="pause-title"><span>${icon('back', { size: 20 })}</span><b>LEAVE MATCH</b><small>Return to the title screen</small>${icon('chevronRight', { size: 18 })}</button>
          </nav>
          <footer class="sv-pause__foot">
            <span><kbd>ESC</kbd> RESUME</span>
            <span class="sv-pause__foot-right">
              <button type="button" class="sv-mini-action" data-action="fullscreen"><span data-fs-icon>${icon('fullscreenEnter', { size: 14 })}</span> FULLSCREEN</button>
              <span>RING OUTSIDE · ROUND <b data-pause-round2>01</b></span>
            </span>
          </footer>
        </div>
      </div>
    `;
  }

  private vsMarkup(): string {
    return `
      <div class="sv-vs" data-vs hidden aria-hidden="true">
        <div class="sv-vs__band sv-vs__band--left">
          <span class="sv-vs__eyebrow" data-vs-label1>PLAYER ONE · SOLAR FANG</span>
          <strong data-vs-name1>RYUJIN</strong>
          <small data-vs-epithet1>HEIR OF THE SOLAR FANG</small>
          <i aria-hidden="true"></i>
        </div>
        <div class="sv-vs__band sv-vs__band--right">
          <span class="sv-vs__eyebrow" data-vs-label2>RIVAL · VOID SOVEREIGN</span>
          <strong data-vs-name2>SHIRO</strong>
          <small data-vs-epithet2>THE HOLLOW SOVEREIGN</small>
          <i aria-hidden="true"></i>
        </div>
        <div class="sv-vs__mark"><span>VS</span><i data-vs-meta>CPU · STANDARD</i></div>
        <div class="sv-vs__foot">CELESTIAL TORII <span>·</span> BEST OF THREE</div>
        <button type="button" class="sv-vs__skip" data-action="vs-skip">SKIP ${icon('chevronRight', { size: 16 })}</button>
      </div>
    `;
  }

  private bootMarkup(): string {
    return `
      <div class="sv-boot" data-boot aria-label="Loading Stickverse" aria-busy="true">
        <div class="sv-boot__sun" aria-hidden="true"></div>
        <div class="sv-boot__stack">
          <span class="sv-boot__monogram" aria-hidden="true">SV</span>
          <span class="sv-boot__kicker">STICKVERSE</span>
          <span class="sv-boot__title">LIMIT BREAK</span>
          <span class="sv-boot__rule" aria-hidden="true"></span>
          <div class="sv-boot__bar" role="progressbar" aria-label="Loading" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0" data-boot-bar><i data-boot-fill></i></div>
          <span class="sv-boot__status" data-boot-status>INKING THE SKY</span>
        </div>
        <span class="sv-boot__foot">CELESTIAL OPEN <span>·</span> BUILD 0.4 <span>·</span> UI SYSTEM</span>
      </div>
    `;
  }

  private sliderMarkup(
    key: keyof GameSettings,
    label: string,
    min: number,
    max: number,
    step: number,
    value: number,
    overline = '',
  ): string {
    return `
      <div class="sv-slider" data-slider-field="${key}">
        ${overline ? `<span class="sv-slider__overline">${esc(overline)}</span>` : ''}
        <div class="sv-slider__row">
          <label for="sv-set-${key}">${esc(label)}</label>
          <output for="sv-set-${key}" data-out="${key}">${this.sliderOutput(key as string, value)}</output>
        </div>
        <input id="sv-set-${key}" type="range" min="${min}" max="${max}" step="${step}" value="${value}" data-setting="${key}" />
      </div>
    `;
  }

  private toggleMarkup(key: 'reduceMotion' | 'showFps' | 'leftHanded', label: string, help: string): string {
    return `
      <button type="button" class="sv-toggle" data-action="toggle" data-setting="${key}" role="switch" aria-checked="false">
        <span class="sv-toggle__copy"><b>${esc(label)}</b><small>${esc(help)}</small></span>
        <span class="sv-toggle__track" aria-hidden="true"><i></i></span>
      </button>
    `;
  }

  private rosterIds(): readonly FighterId[] {
    return FIGHTER_IDS.length > 0 ? FIGHTER_IDS : (['ryujin', 'shiro'] as FighterId[]);
  }

  private buildRoster(): void {
    const host = q(this.el, '[data-roster]');
    host.innerHTML = this.rosterIds()
      .map((id, index) => {
            const def = FIGHTERS[id];
            const locked = !this.isUnlocked(id);
            const universe = universeOf(id) ?? 'legacy';
            const stats = fighterStatBars(def)
              .map(
                (stat) =>
                  `<span class="sv-stat"><small>${stat.label}</small><i><b style="--v:${clamp01(stat.value)}"></b></i></span>`,
              )
              .join('');
            return `
              <button type="button" class="sv-roster-card${locked ? ' is-locked' : ''}" data-action="pick-p1" data-id="${id}" data-universe="${universe}" data-fighter-focus="${id}" role="radio" aria-checked="false">
                <span class="sv-roster-card__num">${pad2(index + 1)}</span>
                <span class="sv-roster-card__sigil" style="--fighter:${def.theme.primary};--fighter-glow:${def.theme.glow}">${icon(fighterSigil(id), { size: 54 })}</span>
                <span class="sv-roster-card__copy">
                  <b>${esc(def.name)}</b>
                  <em>${esc(def.epithet.toUpperCase())}</em>
                  <span class="sv-roster-card__archetype">${esc(def.archetype.toUpperCase())}</span>
                  <span class="sv-roster-card__stats">${stats}</span>
                </span>
                <span class="sv-roster-card__flag" data-card-flag>${locked ? `LOCKED · ${this.unlockCost(id)} CR` : 'SELECT'}</span>
              </button>
            `;
      })
      .join('');
  }

  private buildRivalChoices(): void {
    const host = q(this.el, '[data-rival-choices]');
    host.innerHTML = this.rosterIds()
      .map((id) => {
        const def = FIGHTERS[id];
        const locked = !this.isUnlocked(id);
        const universe = universeOf(id) ?? 'legacy';
        return `
          <button type="button" class="sv-rival-choice${locked ? ' is-locked' : ''}" data-action="pick-p2" data-id="${id}" data-universe="${universe}" data-fighter-focus="${id}" role="radio" aria-checked="false">
            ${icon(fighterSigil(id), { size: 22 })}
            <span>${esc(def.name)}</span>
            ${locked ? `<em class="sv-rival-choice__lock">${this.unlockCost(id)}</em>` : ''}
          </button>
        `;
      })
      .join('');
  }

  private buildUniverseTabs(): void {
    const host = q(this.el, '[data-universe-tabs]');
    if (!host) return;
    const tabs = [
      `<button type="button" class="sv-universe-tab is-selected" data-action="universe" data-universe="all" role="tab" aria-selected="true">ALL <b>${this.rosterIds().length}</b></button>`,
      ...UNIVERSES.map(
        (universe) =>
          `<button type="button" class="sv-universe-tab" data-action="universe" data-universe="${universe.id}" role="tab" aria-selected="false" style="--uni:${universe.color}">${esc(universe.short)} <b>${this.rosterIds().filter((id) => universeOf(id) === universe.id).length}</b></button>`,
      ),
    ];
    host.innerHTML = tabs.join('');
  }

  private buildControlsTabs(): void {
    const host = q(this.el, '[data-fighter-tabs]');
    if (!host) return;
    host.innerHTML = this.rosterIds()
      .map(
        (id) =>
          `<button type="button" data-action="controls-fighter" data-fighter="${id}" role="tab" aria-selected="${id === this.controlsFighter}">${icon(fighterSigil(id), { size: 20 })} ${esc(FIGHTERS[id].name)}</button>`,
      )
      .join('');
  }

  private refreshTitleFighters(): void {
    const p1 = FIGHTERS[this.p1];
    const p2 = FIGHTERS[this.p2];
    const set = (selector: string, text: string): void => {
      const node = this.el.querySelector<HTMLElement>(selector);
      if (node) node.textContent = text;
    };
    set('[data-title-p1]', p1.name);
    set('[data-title-p2]', p2.name);
    set('[data-title-p1-sub]', `${p1.universe ?? 'LIMIT BREAK'} · ${p1.archetype}`.toUpperCase());
    set('[data-title-p2-sub]', `${p2.universe ?? 'LIMIT BREAK'} · ${p2.archetype}`.toUpperCase());
  }

  private refreshStageLabel(): void {
    const stage = STAGE_OPTIONS.find((entry) => entry.id === this.stageId) ?? STAGE_OPTIONS[0];
    for (const node of qa<HTMLElement>(this.el, '[data-stage-label]')) node.textContent = stage.label.toUpperCase();
    this.stageSelect?.refresh(STAGE_OPTIONS, this.stageId);
  }

  private isUnlocked(id: string): boolean {
    return this.host.isFighterUnlocked?.(id) ?? true;
  }

  private unlockCost(id: string): number {
    return this.host.fighterUnlockCost?.(id) ?? 0;
  }

  private tryUnlock(id: string): boolean {
    if (this.isUnlocked(id) || !this.host.unlockFighter) return this.isUnlocked(id);
    const ok = this.host.unlockFighter(id);
    if (ok) {
      this.toast(`${FIGHTERS[id].name} UNLOCKED`);
      this.sound('select');
      this.refreshSelect();
      return true;
    }
    this.toast(`NEED ${this.unlockCost(id)} CR — EARN IT IN BATTLE`);
    this.sound('error');
    return false;
  }

  private applyUniverseFilter(): void {
    const filter = this.universeFilter;
    for (const tab of qa<HTMLElement>(this.el, '.sv-universe-tab')) {
      const active = tab.dataset.universe === filter;
      tab.classList.toggle('is-selected', active);
      tab.setAttribute('aria-selected', active ? 'true' : 'false');
    }
    for (const card of qa<HTMLElement>(this.el, '.sv-roster-card, .sv-rival-choice')) {
      const show = filter === 'all' || card.dataset.universe === filter;
      card.classList.toggle('is-hidden', !show);
      if (show) card.removeAttribute('aria-hidden');
      else card.setAttribute('aria-hidden', 'true');
    }
  }

  // ---------------------------------------------------------------------------
  // Screen state
  // ---------------------------------------------------------------------------

  private setScreen(screen: Screen, focus = true): void {
    const changed = this.screen !== screen;
    this.screen = screen;
    this.el.dataset.screen = screen;
    if (changed && !this.firstScreen && !this.settings.reduceMotion && !prefersReducedMotion()) {
      const wipe = q<HTMLElement>(this.el, '[data-wipe]');
      wipe.classList.remove('is-run');
      void wipe.offsetWidth;
      wipe.classList.add('is-run');
    }
    this.firstScreen = false;
    for (const section of qa<HTMLElement>(this.el, '[data-screen-el]')) {
      const active = section.dataset.screenEl === screen;
      section.classList.toggle('is-active', active);
      section.setAttribute('aria-hidden', active ? 'false' : 'true');
      if (active) section.removeAttribute('inert');
      else section.setAttribute('inert', '');
    }
    this.refreshUtility();
    if (focus && screen === 'title') {
      this.scheduleFocus(() => this.moveFocusTo(q(this.el, '.sv-mainmenu__item')), 30);
    }
    if (screen !== 'battle') this.touch.setVisible(false);
  }

  private activeScreen(): HTMLElement {
    return q<HTMLElement>(this.el, `[data-screen-el="${this.screen}"]`);
  }

  private focusBattle(): void {
    const screen = q<HTMLElement>(this.el, '[data-screen-el="battle"]');
    focusElement(screen);
  }

  private scheduleFocus(callback: () => void, delay = 30): void {
    window.clearTimeout(this.focusTimer);
    this.focusTimer = window.setTimeout(callback, delay);
  }

  private moveFocusTo(el: Element | null | undefined): void {
    if (!(el instanceof HTMLElement)) return;
    if (el.closest('[hidden]') || el.closest('[inert]')) return;
    focusElement(el);
  }

  private topLayer(): { root: HTMLElement; modal: boolean } {
    if (this.bootOpen) {
      return { root: q<HTMLElement>(this.el, '[data-boot]'), modal: true };
    }
    if (this.vsOpen) {
      return { root: q<HTMLElement>(this.el, '[data-vs]'), modal: true };
    }
    if (this.sheet === 'settings') {
      return { root: q<HTMLElement>(this.el, '[data-sheet="settings"]'), modal: true };
    }
    if (this.sheet === 'controls') {
      return { root: q<HTMLElement>(this.el, '[data-sheet="controls"]'), modal: true };
    }
    if (this.pauseOpen) {
      return { root: q<HTMLElement>(this.el, '[data-pause]'), modal: true };
    }
    return { root: this.activeScreen(), modal: false };
  }

  // ---------------------------------------------------------------------------
  // Selection
  // ---------------------------------------------------------------------------

  private openModeSelect(): void {
    this.dismissBoot();
    this.closeSheet(true);
    this.setPauseVisual(false);
    this.finishVs(true);
    this.setScreen('mode');
    this.refreshMode();
    this.hud.hide();
    this.syncTouch();
    this.callHost(() => this.host.setShowcaseMode('duel'), 'setShowcaseMode');
    this.preview(0, this.p1);
    this.preview(1, this.p2);
    this.announceLive('Match format. Choose CPU challenge or local versus.');
    this.scheduleFocus(() => this.moveFocusTo(q(this.el, '.sv-mode-choice[aria-checked="true"]')), 30);
  }

  private enterSelect(): void {
    this.selectReturn = 'mode';
    this.setScreen('select');
    this.callHost(() => this.host.setShowcaseMode('roster'), 'setShowcaseMode');
    this.refreshSelect();
    this.hud.hide();
    this.syncTouch();
    this.announceLive('Fighter select.');
    this.scheduleFocus(() => this.moveFocusTo(q(this.el, `.sv-roster-card[data-id="${this.p1}"]`)), 30);
  }

  private setP1(id: FighterId): void {
    if (!this.tryUnlock(id)) return;
    if (this.p1 === id) return;
    this.p1 = id;
    this.focusFighter = id;
    this.controlsFighter = id;
    this.refreshSelect();
    this.refreshTitleFighters();
    this.sound('select');
  }

  private setP2(id: FighterId): void {
    if (!this.tryUnlock(id)) return;
    if (this.p2 === id) return;
    this.p2 = id;
    this.focusFighter = id;
    this.refreshSelect();
    this.refreshTitleFighters();
    this.sound('select');
  }

  private setFocusFighter(id: FighterId): void {
    if (this.focusFighter === id) return;
    this.focusFighter = id;
    this.refreshDossier();
    this.refreshCardFocus();
    this.sound('hover');
  }

  private refreshMode(): void {
    const screen = q<HTMLElement>(this.el, '[data-screen-el="mode"]');
    screen.dataset.mode = this.mode;
    for (const button of qa<HTMLElement>(screen, '.sv-mode-choice')) {
      const selected = button.dataset.mode === this.mode;
      button.classList.toggle('is-selected', selected);
      button.setAttribute('aria-checked', selected ? 'true' : 'false');
    }
    for (const button of qa<HTMLElement>(screen, '[data-action="difficulty"]')) {
      const selected = button.dataset.difficulty === this.difficulty;
      button.classList.toggle('is-selected', selected);
      button.setAttribute('aria-checked', selected ? 'true' : 'false');
      const disabled = this.mode === 'local';
      button.setAttribute('aria-disabled', disabled ? 'true' : 'false');
      (button as HTMLButtonElement).disabled = disabled;
    }
    const desc = q(screen, '[data-difficulty-desc]');
    desc.textContent = this.mode === 'local' ? 'Local versus ignores CPU level. Both fighters stay open.' : difficultyMeta(this.difficulty).description;
    screen.classList.toggle('is-local', this.mode === 'local');
  }

  private refreshSelect(): void {
    const p1Def = FIGHTERS[this.p1];
    const p2Def = FIGHTERS[this.p2];
    const screen = q<HTMLElement>(this.el, '[data-screen-el="select"]');
    screen.dataset.focus = this.focusFighter;
    screen.style.setProperty('--p1', p1Def.theme.primary);
    screen.style.setProperty('--p2', p2Def.theme.primary);
    q(screen, '[data-mode-chip]').textContent = `${modeShort(this.mode)} · ${this.mode === 'cpu' ? difficultyMeta(this.difficulty).short : 'LOCAL'}`;
    q(screen, '[data-rival-mark]').textContent = this.mode === 'cpu' ? 'CPU' : 'P2';

    for (const card of qa<HTMLElement>(screen, '.sv-roster-card')) {
      const id = card.dataset.id as FighterId;
      const selected = id === this.p1;
      const locked = !this.isUnlocked(id);
      card.classList.toggle('is-selected', selected);
      card.classList.toggle('is-locked', locked);
      card.setAttribute('aria-checked', selected ? 'true' : 'false');
      card.style.setProperty('--fighter', FIGHTERS[id].theme.primary);
      card.style.setProperty('--fighter-glow', FIGHTERS[id].theme.glow);
      const flag = card.querySelector<HTMLElement>('[data-card-flag]');
      if (flag) flag.textContent = selected ? 'PLAYER ONE' : locked ? `LOCKED · ${this.unlockCost(id)} CR` : isStartingFighter(id) ? 'START' : 'SELECT';
    }

    for (const choice of qa<HTMLElement>(screen, '.sv-rival-choice')) {
      const id = choice.dataset.id as FighterId;
      const selected = id === this.p2;
      const locked = !this.isUnlocked(id);
      choice.classList.toggle('is-selected', selected);
      choice.classList.toggle('is-locked', locked);
      choice.setAttribute('aria-checked', selected ? 'true' : 'false');
    }

    const rival = q(screen, '[data-rival-display]');
    rival.style.setProperty('--fighter', p2Def.theme.primary);
    rival.style.setProperty('--fighter-glow', p2Def.theme.glow);
    rival.classList.toggle('is-mirror', this.p1 === this.p2);
    rival.innerHTML = `
      <div class="sv-rival__sigil">${icon(fighterSigil(p2Def.id), { size: 108 })}</div>
      <span class="sv-rival__tag">${this.p1 === this.p2 ? 'MIRROR MATCH' : 'RIVAL'}</span>
      <strong>${esc(p2Def.name)}</strong>
      <em>${esc(p2Def.title)}</em>
      <p>${esc(p2Def.archetype)}</p>
      <div class="sv-rival__statline">
        ${fighterStatBars(p2Def)
          .map(
            (stat) =>
              `<span><small>${stat.label}</small><b>${esc(stat.display)}</b><i><em style="--v:${clamp01(stat.value)}"></em></i></span>`,
          )
          .join('')}
      </div>
    `;
    q(screen, '[data-mirror-note]').textContent =
      this.p1 === this.p2
        ? 'MIRROR MATCH — same art, different intent.'
        : `${modeLabel(this.mode)} · ${this.mode === 'cpu' ? difficultyMeta(this.difficulty).label : 'TWO KEYBOARDS / PADS'}`;

    this.refreshDossier();
    this.refreshCardFocus();
    this.applyUniverseFilter();
    this.refreshTitleFighters();
    this.syncTouchSpecials();
    this.preview(0, this.p1);
    this.preview(1, this.p2);
  }

  private refreshDossier(): void {
    const screen = q<HTMLElement>(this.el, '[data-screen-el="select"]');
    const def = FIGHTERS[this.focusFighter];
    screen.style.setProperty('--focus', def.theme.primary);
    const quote = q(screen, '[data-quote]');
    quote.textContent = def.quote;
    q(screen, '[data-quote-source]').textContent = `— ${def.name}`;
    const specials = specialMoves(def);
    const ultimate = ultimateMove(def);
    const abilities = q(screen, '[data-abilities]');
    const specialItems = specials
      .map(
        (move, index) => `
          <div class="sv-ability" title="${esc(move.name)}">
            <span class="sv-ability__num">${pad2(index + 1)}</span>
            <span class="sv-ability__icon">${icon(specialIcon(move.id), { size: 26 })}</span>
            <span class="sv-ability__copy"><b>${esc(move.name)}</b><small>${esc(move.input)} · ${move.cost} KI</small></span>
          </div>
        `,
      )
      .join('');
    const ultimateItem = ultimate
      ? `
          <div class="sv-ability sv-ability--ultimate">
            <span class="sv-ability__num">UB</span>
            <span class="sv-ability__icon">${icon('ultimate', { size: 28 })}</span>
            <span class="sv-ability__copy"><b>${esc(ultimate.name)}</b><small>${esc(def.transformTag)} · ${ultimate.cost} KI</small></span>
          </div>
        `
      : '';
    abilities.innerHTML = specialItems + ultimateItem;
  }

  private refreshCardFocus(): void {
    for (const el of qa<HTMLElement>(this.el, '[data-fighter-focus]')) {
      el.classList.toggle('is-focused', el.dataset.fighterFocus === this.focusFighter);
    }
  }

  // ---------------------------------------------------------------------------
  // Match flow
  // ---------------------------------------------------------------------------

  private startMatchFlow(): void {
    this.lastReward = null;
    const config: MatchConfig = { p1: this.p1, p2: this.p2, mode: this.mode, difficulty: this.difficulty, stage: this.stageId };
    this.sound('start');
    this.dismissBoot();
    this.closeSheet(true);
    this.finishVs(true);
    try {
      this.host.startMatch(config);
    } catch (error) {
      console.error('[GameUI] startMatch failed', error);
      this.toast('THE GATE DID NOT OPEN. TRY AGAIN.');
      this.sound('error');
      return;
    }
    this.setScreen('battle');
    this.callHost(() => this.host.setShowcaseMode('none'), 'setShowcaseMode');
    this.hud.show();
    this.hud.setFpsVisible(this.settings.showFps);
    this.setPauseVisual(false);
    this.showVs(config);
    this.syncTouch();
    this.syncTouchSpecials();
  }

  private showVs(config: MatchConfig): void {
    const overlay = q<HTMLElement>(this.el, '[data-vs]');
    const p1Def = FIGHTERS[config.p1];
    const p2Def = FIGHTERS[config.p2];
    overlay.hidden = false;
    overlay.setAttribute('aria-hidden', 'false');
    overlay.style.setProperty('--vs-p1', p1Def.theme.primary);
    overlay.style.setProperty('--vs-p2', p2Def.theme.primary);
    q(overlay, '[data-vs-label1]').textContent = `PLAYER ONE · ${p1Def.title}`;
    q(overlay, '[data-vs-label2]').textContent = `${config.mode === 'cpu' ? 'CPU' : 'PLAYER TWO'} · ${p2Def.title}`;
    q(overlay, '[data-vs-name1]').textContent = p1Def.name;
    q(overlay, '[data-vs-name2]').textContent = p2Def.name;
    q(overlay, '[data-vs-epithet1]').textContent = p1Def.epithet.toUpperCase();
    q(overlay, '[data-vs-epithet2]').textContent = p2Def.epithet.toUpperCase();
    q(overlay, '[data-vs-meta]').textContent = `${modeShort(config.mode)} · ${config.mode === 'cpu' ? difficultyMeta(config.difficulty).short : 'LOCAL'}`;
    overlay.classList.remove('is-in', 'is-out');
    void overlay.offsetWidth;
    overlay.classList.add('is-in');
    this.vsOpen = true;
    this.refreshUtility();
    this.syncTouch();
    window.clearTimeout(this.vsTimer);
    this.vsTimer = window.setTimeout(() => this.finishVs(), prefersReducedMotion() ? 380 : 1350);
    this.scheduleFocus(() => this.moveFocusTo(q(overlay, '[data-action="vs-skip"]')), 30);
  }

  private finishVs(immediate = false): void {
    if (!this.vsOpen) {
      const overlay = this.el.querySelector<HTMLElement>('[data-vs]');
      if (overlay && !overlay.hidden) overlay.hidden = true;
      return;
    }
    this.vsOpen = false;
    window.clearTimeout(this.vsTimer);
    const overlay = q<HTMLElement>(this.el, '[data-vs]');
    overlay.classList.add('is-out');
    const hide = () => {
      if (!this.vsOpen) {
        overlay.hidden = true;
        overlay.classList.remove('is-in', 'is-out');
        overlay.setAttribute('aria-hidden', 'true');
      }
    };
    if (immediate || prefersReducedMotion()) hide();
    else window.setTimeout(hide, 360);
    this.refreshUtility();
    if (this.screen === 'battle') {
      this.syncTouch();
      this.focusBattle();
    }
  }

  private pauseGame(): void {
    if (this.screen !== 'battle' || this.vsOpen) return;
    this.setPauseVisual(true);
    this.callHost(() => this.host.setPaused(true), 'setPaused');
    this.refreshPauseScore();
    this.sound('pause');
    this.scheduleFocus(() => this.moveFocusTo(q(this.el, '[data-action="pause-resume"]')), 30);
  }

  private resumeGame(): void {
    if (!this.pauseOpen) return;
    this.callHost(() => this.host.setPaused(false), 'setPaused');
    this.setPauseVisual(false);
    this.sound('resume');
    if (this.screen === 'battle') this.focusBattle();
  }

  private setPauseVisual(open: boolean): void {
    this.pauseOpen = open;
    const overlay = q<HTMLElement>(this.el, '[data-pause]');
    overlay.hidden = !open;
    overlay.setAttribute('aria-hidden', open ? 'false' : 'true');
    this.el.dataset.paused = open ? 'true' : 'false';
    if (open) {
      this.refreshPauseScore();
      this.el.classList.add('sv-is-paused');
    } else {
      this.el.classList.remove('sv-is-paused');
    }
    this.refreshUtility();
    this.syncTouch();
  }

  private refreshPauseScore(): void {
    if (!this.battle || !this.battle.fightersReady) return;
    const [a, b] = this.battle.fighters;
    q(this.el, '[data-pause-round]').textContent = `ROUND ${pad2(this.battle.round)}`;
    q(this.el, '[data-pause-round2]').textContent = pad2(this.battle.round);
    q(this.el, '[data-pause-p1]').textContent = a.definition.name;
    q(this.el, '[data-pause-p2]').textContent = b.definition.name;
    q(this.el, '[data-pause-wins1]').textContent = String(a.roundsWon);
    q(this.el, '[data-pause-wins2]').textContent = String(b.roundsWon);
    q(this.el, '[data-pause-side2]').textContent = this.mode === 'cpu' ? 'CPU' : 'P2';
  }

  private renderResults(winner: 0 | 1 | null): void {
    const screen = q<HTMLElement>(this.el, '[data-screen-el="results"]');
    const fighterA = this.battle?.fighters?.[0];
    const fighterB = this.battle?.fighters?.[1];
    const p1Def = fighterA?.definition ?? FIGHTERS[this.p1];
    const p2Def = fighterB?.definition ?? FIGHTERS[this.p2];
    const winnerDef = winner === null ? null : winner === 0 ? p1Def : p2Def;
    const winsA = fighterA?.roundsWon ?? 0;
    const winsB = fighterB?.roundsWon ?? 0;
    const color = readableAccent(winnerDef?.theme.primary, winnerDef?.theme.glow);
    screen.style.setProperty('--result-color', color);
    screen.style.setProperty('--result-alt', winner === null ? p2Def.theme.primary : winner === 0 ? p2Def.theme.primary : p1Def.theme.primary);
    screen.dataset.winner = winner === null ? 'draw' : String(winner);
    q(screen, '[data-result-mode]').textContent = `${modeShort(this.mode)} · ${this.mode === 'cpu' ? difficultyMeta(this.difficulty).short : 'LOCAL'}`;
    q(screen, '[data-result-names]').textContent = `${p1Def.name} / ${p2Def.name}`;
    q(screen, '[data-result-score]').textContent = `${winsA} — ${winsB}`;

    const sigil = q(screen, '[data-result-sigil]');
    const title = q(screen, '[data-result-title]');
    const eyebrow = q(screen, '[data-result-eyebrow]');
    const quote = q(screen, '[data-result-quote]');
    const stats = q(screen, '[data-result-stats]');
    const wash = q<HTMLElement>(screen, '[data-result-wash]');
    wash.innerHTML = '';

    if (!winnerDef || winner === null) {
      eyebrow.textContent = 'THE SKY HOLDS ITS BREATH';
      title.innerHTML = 'NO VICTOR <span>DECLARED</span>';
      quote.textContent = 'Two wills reached the same limit at the same instant. The tournament waits.';
      sigil.innerHTML = icon('localVersus', { size: 150 });
      sigil.classList.add('is-draw');
      stats.innerHTML = `
        ${this.resultStat('BEST COMBO', `${fighterA?.maxComboThisRound ?? 0} / ${fighterB?.maxComboThisRound ?? 0}`)}
        ${this.resultStat('VITALITY', `${Math.round((fighterA?.healthRatio ?? 0) * 100)}% / ${Math.round((fighterB?.healthRatio ?? 0) * 100)}%`)}
        ${this.resultStat('KI LEFT', `${Math.round(fighterA?.meter ?? 0)} / ${Math.round(fighterB?.meter ?? 0)}`)}
        ${this.rewardStats()}
      `;
      return;
    }
    sigil.classList.remove('is-draw');
    sigil.innerHTML = icon(fighterSigil(winnerDef.id), { size: 158 });
    eyebrow.textContent = `${winnerDef.title} · ${winner === 0 ? 'PLAYER ONE' : this.mode === 'cpu' ? 'CPU' : 'PLAYER TWO'} VICTORY`;
    title.innerHTML = `${esc(winnerDef.name)} <span>WINS</span>`;
    quote.textContent = winnerDef.quote;
    const loserName = winner === 0 ? p2Def.name : p1Def.name;
    stats.innerHTML = `
      ${this.resultStat('BEST COMBO', `${winner === 0 ? fighterA?.maxComboThisRound ?? 0 : fighterB?.maxComboThisRound ?? 0}`)}
      ${this.resultStat('KI REMAINING', `${Math.round(winner === 0 ? fighterA?.meter ?? 0 : fighterB?.meter ?? 0)}`)}
      ${this.resultStat('VITALITY', `${Math.round((winner === 0 ? fighterA?.healthRatio ?? 0 : fighterB?.healthRatio ?? 0) * 100)}%`)}
      ${this.resultStat('OPPONENT', loserName)}
      ${this.rewardStats()}
    `;
  }

  private rewardStats(): string {
    const reward = this.lastReward;
    if (!reward) return '';
    const forms = reward.formsReady.length > 0 ? ` · ${reward.formsReady.length} FORM READY` : '';
    return `
      ${this.resultStat('REWARD', `+${reward.currencyTotal} CR · +${reward.xpTotal} XP`)}
      ${this.resultStat('MASTERY', `${reward.masteryBefore} → ${reward.masteryAfter}${reward.levelsGained ? ` · +${reward.levelsGained}` : ''}${forms}`)}
    `;
  }

  private resultStat(label: string, value: string): string {
    return `<div class="sv-result-stat"><span>${esc(label)}</span><b>${esc(value)}</b></div>`;
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  private openProgression(): void {
    const profile = this.host.getProfile?.();
    const specs = this.host.getSpecs?.();
    if (!profile || !specs || specs.length === 0) {
      this.toast('PROGRESSION DATA UNAVAILABLE');
      return;
    }
    if (!this.progressionPanel) {
      this.progressionPanel = new ProgressionPanel({
        mount: this.el,
        profile,
        specs,
        callbacks: {
          unlockFighter: (id) => this.host.unlockFighter?.(id) ?? false,
          unlockForm: (id, index) => this.host.unlockForm?.(id, index) ?? false,
          purchaseUpgrade: (id, track) => this.host.purchaseUpgrade?.(id, track) ?? false,
          onClose: () => {
            this.refreshCurrency();
            this.refreshSelect();
          },
        },
      });
    } else {
      this.progressionPanel.refresh(profile);
    }
    this.progressionPanel.open();
    this.sound('tab');
  }

  private refreshCurrency(): void {
    const profile = this.host.getProfile?.();
    if (!profile) return;
    for (const node of qa<HTMLElement>(this.el, '[data-currency]')) {
      node.textContent = `${Math.round(profile.currency)} CR`;
    }
  }

  private openSettings(): void {
    if (this.screen === 'battle' && !this.pauseOpen) this.pauseGame();
    if (this.sheet !== 'settings') this.sheetOpener = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    this.sheet = 'settings';
    this.refreshSettings();
    this.showSheet('settings');
    this.sound('tab');
    this.announceLive('Settings.');
    this.scheduleFocus(() => this.moveFocusTo(q(this.el, '[data-sheet="settings"] [data-action="sheet-close"]')), 30);
  }

  private openControls(): void {
    if (this.screen === 'battle' && !this.pauseOpen) this.pauseGame();
    if (this.sheet !== 'controls') this.sheetOpener = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    this.sheet = 'controls';
    this.renderControls();
    this.showSheet('controls');
    this.sound('tab');
    this.announceLive('Move list.');
    this.scheduleFocus(() => this.moveFocusTo(q(this.el, '[data-sheet="controls"] [data-action="sheet-close"]')), 30);
  }

  private showSheet(kind: Exclude<SheetKind, null>): void {
    for (const sheet of qa<HTMLElement>(this.el, '[data-sheet]')) {
      const on = sheet.dataset.sheet === kind;
      sheet.hidden = !on;
      sheet.setAttribute('aria-hidden', on ? 'false' : 'true');
    }
    this.el.dataset.sheet = kind;
    this.refreshUtility();
    this.syncTouch();
  }

  private closeSheet(immediate = false): void {
    if (!this.sheet) return;
    const was = this.sheet;
    this.sheet = null;
    if (immediate) this.sheetOpener = null;
    for (const sheet of qa<HTMLElement>(this.el, '[data-sheet]')) {
      sheet.hidden = true;
      sheet.setAttribute('aria-hidden', 'true');
    }
    this.el.dataset.sheet = '';
    this.refreshUtility();
    this.syncTouch();
    if (!immediate && was) {
      this.sound('back');
      this.scheduleFocus(() => {
        if (this.sheetOpener && this.sheetOpener.isConnected && this.sheetOpener.offsetParent !== null) {
          focusElement(this.sheetOpener);
        } else if (this.pauseOpen) {
          this.moveFocusTo(q(this.el, '[data-action="pause-resume"]'));
        } else {
          this.moveFocusTo(this.activeScreen().querySelector<HTMLElement>('button, [data-action]'));
        }
        this.sheetOpener = null;
      }, 20);
    }
  }

  private refreshSettings(): void {
    const screen = q<HTMLElement>(this.el, '[data-sheet="settings"]');
    for (const button of qa<HTMLElement>(screen, '[data-action="quality"]')) {
      const selected = button.dataset.quality === this.settings.quality;
      button.classList.toggle('is-selected', selected);
      button.setAttribute('aria-checked', selected ? 'true' : 'false');
    }
    for (const toggle of qa<HTMLElement>(screen, '[data-action="toggle"]')) {
      const key = toggle.dataset.setting as 'reduceMotion' | 'showFps' | 'leftHanded';
      toggle.setAttribute('aria-checked', this.settings[key] ? 'true' : 'false');
      toggle.classList.toggle('is-on', this.settings[key]);
    }
    for (const button of qa<HTMLElement>(screen, '[data-action="touch-mode"]')) {
      const selected = button.dataset.touch === this.settings.touchControls;
      button.classList.toggle('is-selected', selected);
      button.setAttribute('aria-checked', selected ? 'true' : 'false');
    }
    for (const input of qa<HTMLInputElement>(screen, 'input[data-setting]')) {
      const key = input.dataset.setting as keyof GameSettings;
      const value = this.settings[key];
      if (typeof value === 'number') {
        input.value = String(value);
        this.updateSliderOutput(key as string, value);
      }
    }
  }

  private applyUiPrefs(): void {
    const reduce = this.settings.reduceMotion || prefersReducedMotion();
    this.el.dataset.reduceMotion = reduce ? 'true' : 'false';
    this.el.dataset.leftHanded = this.settings.leftHanded ? 'true' : 'false';
    this.el.dataset.quality = this.settings.quality;
    this.el.dataset.showFps = this.settings.showFps ? 'true' : 'false';
    this.el.style.setProperty('--sv-touch-scale', this.settings.touchScale.toFixed(2));
    this.touch.setOptions({
      scale: this.settings.touchScale,
      opacity: this.settings.touchOpacity,
      deadzone: this.settings.touchDeadzone,
      leftHanded: this.settings.leftHanded,
      safeArea: true,
      compact: window.innerHeight < 500 && window.innerWidth > window.innerHeight,
    });
    this.hud.setFpsVisible(this.settings.showFps);
  }

  private commitSettings(): void {
    this.applyUiPrefs();
    this.refreshSettings();
    this.refreshUtility();
    this.callHost(() => this.host.applySettings({ ...this.settings }), 'applySettings');
    this.syncTouch();
  }

  private setNumericSetting(key: string, value: number): void {
    switch (key) {
      case 'screenShake':
      case 'flashIntensity':
      case 'masterVolume':
      case 'sfxVolume':
      case 'musicVolume':
      case 'touchScale':
      case 'touchOpacity':
      case 'touchDeadzone':
        this.settings[key] = value;
        break;
      default:
        return;
    }
    this.applyUiPrefs();
    this.updateSliderOutput(key, value);
    this.callHost(() => this.host.applySettings({ ...this.settings }), 'applySettings');
    if (key === 'touchScale') this.syncTouch();
  }

  private updateSliderOutput(key: string, value: number): void {
    for (const output of qa<HTMLOutputElement>(this.el, `[data-out="${key}"]`)) {
      output.textContent = this.sliderOutput(key, value);
    }
  }

  private sliderOutput(key: string, value: number): string {
    if (key === 'touchDeadzone') return `${Math.round(value * 100)}%`;
    if (key === 'screenShake' || key === 'flashIntensity' || key === 'touchScale' || key === 'touchOpacity') return `${Math.round(value * 100)}%`;
    return `${Math.round(value * 100)}%`;
  }

  private resetSettings(): void {
    this.settings = defaultSettings();
    this.applyUiPrefs();
    this.refreshSettings();
    this.callHost(() => this.host.applySettings({ ...this.settings }), 'applySettings');
    this.syncTouch();
    this.sound('back');
  }

  // ---------------------------------------------------------------------------
  // Controls screen
  // ---------------------------------------------------------------------------

  private renderControls(): void {
    const def = FIGHTERS[this.controlsFighter];
    const body = q<HTMLElement>(this.el, '[data-controls-body]');
    const device = this.controlsDevice;
    const player = this.controlsPlayer;
    q(this.el, '[data-controls-note]').textContent =
      device === 'keyboard'
        ? `Keyboard bindings for ${player === 0 ? 'Player One' : 'Player Two'}. Physical key codes are layout-independent.`
        : device === 'gamepad'
          ? 'Gamepads are auto-detected. Face buttons attack; shoulders and triggers fire specials. The command names do not change.'
          : 'Touch cluster: four specials on top, dash / charge / limit / ultimate in the middle, guard / light / heavy / jump on the bottom.';
    for (const tab of qa<HTMLElement>(this.el, '[data-action="controls-fighter"]')) {
      const active = tab.dataset.fighter === this.controlsFighter;
      tab.classList.toggle('is-selected', active);
      tab.setAttribute('aria-selected', active ? 'true' : 'false');
    }
    for (const tab of qa<HTMLElement>(this.el, '[data-action="device"]')) {
      const active = tab.dataset.device === device;
      tab.classList.toggle('is-selected', active);
      tab.setAttribute('aria-checked', active ? 'true' : 'false');
    }
    for (const tab of qa<HTMLElement>(this.el, '[data-action="controls-player"]')) {
      const active = tab.dataset.player === String(player);
      tab.classList.toggle('is-selected', active);
      tab.setAttribute('aria-checked', active ? 'true' : 'false');
    }

    const keyBadge = (move: MoveDef): string => {
      if (device === 'gamepad') return '<span class="sv-key sv-key--pad">PAD</span>';
      if (device === 'touch') return '<span class="sv-key sv-key--touch">TOUCH</span>';
      return `<span class="sv-key">${esc(keyForButton(move.button, player))}</span>`;
    };
    const moveRow = (move: MoveDef): string => {
      const info = moveSummary(move);
      return `
        <tr>
          <th scope="row">
            <span class="sv-move-icon">${icon(moveIcon(move), { size: 20 })}</span>
            <span class="sv-move-name"><b>${esc(move.name)}</b><small>${esc(move.description)}</small></span>
          </th>
          <td><span class="sv-move-input">${esc(move.input)}</span></td>
          <td>${keyBadge(move)}</td>
          <td class="sv-num"><span>${info.startup}</span><i>/</i><span>${info.active}</span><i>/</i><span>${info.recovery}</span></td>
          <td class="sv-num">${info.damage}</td>
        </tr>
      `;
    };

    const specialRow = (move: MoveDef): string => {
      const info = moveSummary(move);
      return `
        <article class="sv-special-row">
          <span class="sv-special-row__icon">${icon(specialIcon(move.id), { size: 30 })}</span>
          <div class="sv-special-row__copy">
            <div><b>${esc(move.name)}</b><span>${esc(move.input)}</span></div>
            <p>${esc(move.description)}</p>
          </div>
          <div class="sv-special-row__meta">
            ${keyBadge(move)}
            <span class="sv-special-row__stat"><small>S/A/R</small><b>${info.startup} / ${info.active} / ${info.recovery}</b></span>
            <span class="sv-special-row__stat"><small>COST</small><b>${info.cost} KI</b></span>
            <span class="sv-special-row__stat"><small>COOLDOWN</small><b>${info.cooldown > 0 ? cooldownSeconds(info.cooldown) : '—'}</b></span>
          </div>
        </article>
      `;
    };

    const normals = normalMoves(def);
    const specials = specialMoves(def);
    const ultimate = ultimateMove(def);
    const systemRows = SYSTEM_CONTROLS.map(
      (control) => `
        <div class="sv-system-row">
          <span class="sv-system-row__icon">${icon(control.icon, { size: 22 })}</span>
          <div><b>${esc(control.name)}</b><small>${esc(control.detail)}</small></div>
          <span class="sv-system-row__keys"><span>${esc(control.keyP1)}</span><em>${esc(control.keyP2)}</em></span>
        </div>
      `,
    ).join('');

    body.innerHTML = `
      <div class="sv-manual__hero">
        <div class="sv-manual__fighter">
          <span class="sv-manual__sigil">${icon(fighterSigil(def.id), { size: 64 })}</span>
          <div><span class="sv-kicker">${esc(def.title)}</span><h3>${esc(def.name)}</h3><p>${esc(def.quote)}</p></div>
        </div>
        <div class="sv-manual__facts">
          <span><b>08</b><small>NORMALS</small></span>
          <span><b>04</b><small>SPECIALS</small></span>
          <span><b>01</b><small>ULTIMATE</small></span>
          <span><b>${def.moves.size}</b><small>COMMANDS</small></span>
        </div>
      </div>
      <section class="sv-manual__section">
        <header><h3>NORMALS</h3><span>8 COMMANDS · S / A / R IN FRAMES</span></header>
        <table class="sv-movelist">
          <thead><tr><th scope="col">MOVE</th><th scope="col">COMMAND</th><th scope="col">${device === 'keyboard' ? 'KEY' : 'INPUT'}</th><th scope="col">S/A/R</th><th scope="col">DMG</th></tr></thead>
          <tbody>${normals.map(moveRow).join('')}</tbody>
        </table>
      </section>
      <section class="sv-manual__section">
        <header><h3>SPECIAL ARTS</h3><span>SPEND KI · RESPECT THE COOLDOWN</span></header>
        <div class="sv-special-list">${specials.map(specialRow).join('')}</div>
      </section>
      ${
        ultimate
          ? `
        <section class="sv-manual__section">
          <header><h3>ULTIMATE</h3><span>100 KI · CINEMATIC · UNBLOCKABLE ON CONTACT</span></header>
          <article class="sv-ultimate-row">
            <span class="sv-ultimate-row__icon">${icon('ultimate', { size: 38 })}</span>
            <div><span class="sv-kicker">${esc(def.transformName)}</span><h4>${esc(ultimate.name)}</h4><p>${esc(ultimate.description)}</p></div>
            <div class="sv-ultimate-row__meta">${keyBadge(ultimate)}<span><b>${ultimate.cost} KI</b><small>FULL METER</small></span><span><b>${cooldownSeconds(ultimate.cooldown)}</b><small>COOLDOWN</small></span></div>
          </article>
        </section>
      `
          : ''
      }
      <section class="sv-manual__section">
        <header><h3>SYSTEM &amp; MOVEMENT</h3><span>P1 KEYS · P2 KEYS</span></header>
        <div class="sv-system-grid">${systemRows}</div>
      </section>
      <footer class="sv-manual__foot">
        <p>${icon('gamepad', { size: 18 })} Gamepads and touch remain live alongside the keyboard. P2 uses arrows and the numeric keypad by default.</p>
        <div class="sv-manual__foot-actions">
          <button type="button" class="sv-mini-action" data-action="fullscreen"><span data-fs-icon>${icon('fullscreenEnter', { size: 14 })}</span> FULLSCREEN</button>
          <p class="sv-manual__foot-mark">STICKVERSE COMBAT MANUAL · REV 04</p>
        </div>
      </footer>
    `;
  }

  // ---------------------------------------------------------------------------
  // Battle binding
  // ---------------------------------------------------------------------------

  private bindBattle(battle: Battle | null): void {
    if (battle === this.battle) return;
    this.clearBattleSubs();
    this.battle = battle;
    if (!battle) return;
    this.battleUnsubs.push(
      battle.eventBus.on('matchEnd', (event) => {
        window.clearTimeout(this.resultTimer);
        const delay = prefersReducedMotion() ? 450 : 2900;
        this.resultTimer = window.setTimeout(() => {
          if (this.screen === 'battle' && this.battle === battle) {
            this.showResults(event.winner);
          }
        }, delay);
      }),
    );
  }

  private clearBattleSubs(): void {
    for (const unsub of this.battleUnsubs) unsub();
    this.battleUnsubs = [];
    window.clearTimeout(this.resultTimer);
  }

  private clearBattleBinding(): void {
    this.clearBattleSubs();
    this.battle = null;
  }

  private syncTouchSpecials(): void {
    const def = FIGHTERS[this.p1];
    this.touch.setSpecials(
      def.specials,
      def.specials.map((id) => def.moves.get(id)?.name ?? ''),
    );
  }

  private syncTouch(): void {
    const visible = this.screen === 'battle' && !this.pauseOpen && !this.vsOpen && touchEnabled(this.settings);
    this.touch.setVisible(visible);
  }

  private preview(slot: 0 | 1, id: FighterId): void {
    this.callHost(() => this.host.previewFighter(slot, id), 'previewFighter');
  }

  private callHost(action: () => void, label: string): void {
    try {
      action();
    } catch (error) {
      console.error(`[GameUI] ${label} failed`, error);
    }
  }

  private sound(id: UiSoundId): void {
    let enabled = true;
    try {
      enabled = this.host.audioEnabled();
    } catch {
      enabled = true;
    }
    if (enabled) emitUiSound(id);
  }

  private announceLive(text: string): void {
    const live = q(this.el, '[data-live]');
    live.textContent = text;
  }

  private toast(text: string): void {
    const toast = q<HTMLElement>(this.el, '[data-toast]');
    toast.textContent = text;
    toast.classList.remove('is-live');
    void toast.offsetWidth;
    toast.classList.add('is-live');
    window.clearTimeout(this.toastTimer);
    this.toastTimer = window.setTimeout(() => toast.classList.remove('is-live'), 2400);
  }

  // ---------------------------------------------------------------------------
  // Utility
  // ---------------------------------------------------------------------------

  private refreshUtility(): void {
    let audioOn = true;
    try {
      audioOn = this.host.audioEnabled();
    } catch {
      audioOn = true;
    }
    const audio = q<HTMLButtonElement>(this.el, '[data-audio-btn]');
    audio.innerHTML = icon(audioOn ? 'soundOn' : 'soundOff', { size: 19 });
    audio.setAttribute('aria-pressed', audioOn ? 'true' : 'false');
    audio.setAttribute('aria-label', audioOn ? 'Mute sound' : 'Enable sound');
    audio.title = audioOn ? 'Sound on — mute' : 'Sound off — enable';

    const fs = q<HTMLButtonElement>(this.el, '[data-fs-btn]');
    fs.innerHTML = icon(this.fullscreen ? 'fullscreenExit' : 'fullscreenEnter', { size: 19 });
    fs.setAttribute('aria-pressed', this.fullscreen ? 'true' : 'false');
    fs.setAttribute('aria-label', this.fullscreen ? 'Exit fullscreen' : 'Enter fullscreen');
    fs.title = this.fullscreen ? 'Exit fullscreen' : 'Fullscreen';
    for (const holder of qa<HTMLElement>(this.el, '[data-fs-icon]')) {
      holder.innerHTML = icon(this.fullscreen ? 'fullscreenExit' : 'fullscreenEnter', { size: 14 });
      const button = holder.closest('button');
      if (button) {
        button.setAttribute('aria-label', this.fullscreen ? 'Exit fullscreen' : 'Enter fullscreen');
        button.setAttribute('aria-pressed', this.fullscreen ? 'true' : 'false');
      }
    }

    const pause = q<HTMLButtonElement>(this.el, '[data-pause-btn]');
    pause.hidden = !(this.screen === 'battle' && !this.pauseOpen && !this.vsOpen && !this.sheet);
    this.el.classList.toggle('sv-is-booting', this.bootOpen);
  }

  private toggleAudio(): void {
    let audioOn = true;
    try {
      audioOn = this.host.audioEnabled();
    } catch {
      audioOn = true;
    }
    const next = !audioOn;
    this.callHost(() => this.host.setAudioEnabled(next), 'setAudioEnabled');
    this.refreshUtility();
    if (next) emitUiSound('toggle');
    this.announceLive(next ? 'Sound enabled.' : 'Sound muted.');
  }

  private toggleFullscreen(): void {
    this.callHost(() => this.host.requestFullscreen(!this.fullscreen), 'requestFullscreen');
  }

  private doRematch(): void {
    this.callHost(() => this.host.setPaused(false), 'setPaused');
    this.setPauseVisual(false);
    this.callHost(() => this.host.rematch(), 'rematch');
    this.showBattle();
    this.sound('start');
  }

  private leaveMatch(): void {
    this.callHost(() => this.host.setPaused(false), 'setPaused');
    this.setPauseVisual(false);
    this.callHost(() => this.host.exitToTitle(), 'exitToTitle');
    this.showTitle();
    this.sound('back');
  }

  private showBoot(message = 'INKING THE SKY'): void {
    const boot = q<HTMLElement>(this.el, '[data-boot]');
    boot.hidden = false;
    boot.removeAttribute('aria-busy');
    boot.setAttribute('aria-busy', 'true');
    boot.classList.remove('is-out');
    boot.classList.add('is-in');
    this.bootOpen = true;
    q(this.el, '[data-boot-status]').textContent = message;
    this.refreshUtility();
    window.clearTimeout(this.bootTimer);
    this.bootTimer = window.setTimeout(() => this.dismissBoot(), 1900);
  }

  private dismissBoot(): void {
    if (!this.bootOpen) return;
    this.bootOpen = false;
    window.clearTimeout(this.bootTimer);
    const boot = q<HTMLElement>(this.el, '[data-boot]');
    boot.setAttribute('aria-busy', 'false');
    boot.classList.remove('is-in');
    boot.classList.add('is-out');
    window.setTimeout(() => {
      if (!this.bootOpen) boot.hidden = true;
    }, 520);
    this.refreshUtility();
  }

  /** Optional boot progress hook for preloaders. */
  setBootProgress(progress: number, status?: string): void {
    const bar = q<HTMLElement>(this.el, '[data-boot-bar]');
    if (!this.bootOpen) {
      this.showBoot(status ?? 'LOADING');
    }
    window.clearTimeout(this.bootTimer);
    q<HTMLElement>(this.el, '[data-boot]').dataset.progress = 'true';
    const value = Math.round(Math.min(100, Math.max(0, progress)));
    bar.setAttribute('aria-valuenow', String(value));
    q<HTMLElement>(this.el, '[data-boot-fill]').style.width = `${value}%`;
    if (status) q(this.el, '[data-boot-status]').textContent = status;
  }

  // ---------------------------------------------------------------------------
  // Events
  // ---------------------------------------------------------------------------

  private bind(): void {
    this.el.addEventListener('click', this.onClick);
    this.el.addEventListener('pointerover', this.onPointerOver);
    this.el.addEventListener('focusin', this.onFocusIn);
    this.el.addEventListener('input', this.onInput);
    this.el.addEventListener('change', this.onChange);
    window.addEventListener('keydown', this.onKeyDown, true);
    window.addEventListener('fullscreenchange', this.onFullscreenChange);
    document.addEventListener('pointerdown', this.onDocumentPointerDown, true);
  }

  private readonly onDocumentPointerDown = (): void => {
    this.lastPointerAt = performance.now();
  };

  private readonly onFullscreenChange = (): void => {
    this.setFullscreen(Boolean(document.fullscreenElement));
  };

  private readonly onClick = (event: MouseEvent): void => {
    const target = (event.target as Element | null)?.closest<HTMLElement>('[data-action]');
    if (!target || !this.el.contains(target)) return;
    const action = target.dataset.action;
    if (!action) return;
    this.lastPointerAt = performance.now();
    if (target instanceof HTMLButtonElement && target.disabled) return;

    switch (action) {
      case 'versus':
        this.sound('select');
        this.openModeSelect();
        break;
      case 'move-list':
        this.sound('select');
        this.openControls();
        break;
      case 'settings':
        this.sound('select');
        this.openSettings();
        break;
      case 'mode-back':
        this.sound('back');
        this.showTitle();
        break;
      case 'mode-pick': {
        const mode = target.dataset.mode as MatchMode | undefined;
        if (mode && mode !== this.mode) {
          this.mode = mode;
          this.sound('tab');
          this.refreshMode();
          this.refreshSelect();
        }
        break;
      }
      case 'difficulty': {
        const difficulty = target.dataset.difficulty as AIDifficulty | undefined;
        if (difficulty && difficulty !== this.difficulty) {
          this.difficulty = difficulty;
          this.sound('tab');
          this.refreshMode();
          this.refreshSelect();
        }
        break;
      }
      case 'mode-continue':
        this.sound('start');
        this.enterSelect();
        break;
      case 'select-back':
        this.sound('back');
        if (this.selectReturn === 'mode') this.openModeSelect();
        else this.showTitle();
        break;
      case 'select-mode':
        this.sound('tab');
        this.openModeSelect();
        break;
      case 'stage':
        this.sound('tab');
        this.stageSelect.refresh(STAGE_OPTIONS, this.stageId);
        this.stageSelect.open();
        break;
      case 'universe': {
        const universe = target.dataset.universe;
        if (universe === 'all' || UNIVERSES.some((entry) => entry.id === universe)) {
          this.universeFilter = universe as UniverseId | 'all';
          this.applyUniverseFilter();
          this.sound('tab');
        }
        break;
      }
      case 'pick-p1': {
        const id = target.dataset.id as FighterId | undefined;
        if (id) this.setP1(id);
        break;
      }
      case 'pick-p2': {
        const id = target.dataset.id as FighterId | undefined;
        if (id) this.setP2(id);
        break;
      }
      case 'select-start':
        this.startMatchFlow();
        break;
      case 'progression':
        this.openProgression();
        break;
      case 'audio':
        this.toggleAudio();
        break;
      case 'fullscreen':
        this.toggleFullscreen();
        break;
      case 'pause':
        this.pauseGame();
        break;
      case 'pause-resume':
        this.resumeGame();
        break;
      case 'pause-controls':
        this.openControls();
        break;
      case 'pause-settings':
        this.openSettings();
        break;
      case 'pause-rematch':
        this.doRematch();
        break;
      case 'pause-title':
        this.leaveMatch();
        break;
      case 'sheet-close':
        this.closeSheet();
        break;
      case 'quality': {
        const quality = target.dataset.quality as QualitySetting | undefined;
        if (quality) {
          this.settings.quality = quality;
          this.commitSettings();
          this.sound('toggle');
        }
        break;
      }
      case 'toggle': {
        const key = target.dataset.setting as 'reduceMotion' | 'showFps' | 'leftHanded' | undefined;
        if (key) {
          this.settings[key] = !this.settings[key];
          this.commitSettings();
          this.sound('toggle');
        }
        break;
      }
      case 'touch-mode': {
        const mode = target.dataset.touch as 'auto' | 'on' | 'off' | undefined;
        if (mode) {
          this.settings.touchControls = mode;
          this.commitSettings();
          this.sound('toggle');
        }
        break;
      }
      case 'settings-reset':
        this.resetSettings();
        break;
      case 'controls-fighter': {
        const fighter = target.dataset.fighter as FighterId | undefined;
        if (fighter) {
          this.controlsFighter = fighter;
          this.renderControls();
          this.sound('tab');
        }
        break;
      }
      case 'device': {
        const device = target.dataset.device as DeviceKind | undefined;
        if (device) {
          this.controlsDevice = device;
          this.renderControls();
          this.sound('tab');
        }
        break;
      }
      case 'controls-player': {
        const player = target.dataset.player;
        if (player === '0' || player === '1') {
          this.controlsPlayer = Number(player) as 0 | 1;
          this.renderControls();
          this.sound('tab');
        }
        break;
      }
      case 'results-rematch':
        this.sound('start');
        this.callHost(() => this.host.rematch(), 'rematch');
        this.showBattle();
        break;
      case 'results-title':
        this.sound('back');
        this.callHost(() => this.host.exitToTitle(), 'exitToTitle');
        this.showTitle();
        break;
      case 'vs-skip':
        this.sound('select');
        this.finishVs();
        break;
      case 'dismiss-rotate': {
        const hint = q<HTMLElement>(this.el, '[data-rotate-hint]');
        hint.hidden = true;
        break;
      }
      default:
        break;
    }
  };

  private readonly onPointerOver = (event: PointerEvent): void => {
    const target = (event.target as Element | null)?.closest<HTMLElement>('button, [data-action]');
    if (!target || !this.el.contains(target)) return;
    if (target.closest('.sv-touch')) return;
    if (target instanceof HTMLButtonElement && target.disabled) return;
    const related = event.relatedTarget as Node | null;
    if (related && target.contains(related)) return;
    this.sound('hover');
  };

  private readonly onFocusIn = (event: FocusEvent): void => {
    const target = event.target as HTMLElement | null;
    if (!target) return;
    if (target.closest('.sv-touch')) return;
    if (target.matches('button, [role="radio"], [role="switch"], input[type="range"]')) {
      if (performance.now() - this.lastPointerAt > 450) this.sound('focus');
    }
    const focusId = target.dataset.fighterFocus as FighterId | undefined;
    if (focusId) this.setFocusFighter(focusId);
  };

  private readonly onInput = (event: Event): void => {
    const input = event.target as HTMLInputElement | null;
    if (!input || input.type !== 'range' || !input.dataset.setting) return;
    const key = input.dataset.setting;
    const value = Number(input.value);
    if (!Number.isFinite(value)) return;
    this.setNumericSetting(key, value);
  };

  private readonly onChange = (event: Event): void => {
    const input = event.target as HTMLInputElement | null;
    if (!input || input.type !== 'range') return;
    this.sound('tab');
  };

  private readonly onKeyDown = (event: KeyboardEvent): void => {
    if (event.defaultPrevented) return;
    if (this.stageSelect?.isOpen) return;
    const key = event.key;

    if (key === 'Escape') {
      if (this.bootOpen) {
        event.preventDefault();
        this.dismissBoot();
        return;
      }
      if (this.vsOpen) {
        event.preventDefault();
        this.finishVs();
        return;
      }
      if (this.sheet) {
        event.preventDefault();
        this.closeSheet();
        return;
      }
      if (this.pauseOpen) {
        // Consume the event so the Game's keyboard source cannot toggle the
        // pause a second time in the same key press.
        event.preventDefault();
        event.stopImmediatePropagation();
        this.resumeGame();
        return;
      }
      if (this.screen === 'mode') {
        event.preventDefault();
        this.sound('back');
        this.showTitle();
        return;
      }
      if (this.screen === 'select') {
        event.preventDefault();
        this.sound('back');
        if (this.selectReturn === 'mode') this.openModeSelect();
        else this.showTitle();
        return;
      }
      if (this.screen === 'results') {
        event.preventDefault();
        this.callHost(() => this.host.exitToTitle(), 'exitToTitle');
        this.showTitle();
        return;
      }
      // During a live fight the Game owns Escape so pause toggles stay 1:1.
      return;
    }

    if (this.vsOpen && (key === 'Enter' || key === ' ')) {
      event.preventDefault();
      this.finishVs();
      return;
    }
    if (this.bootOpen && (key === 'Enter' || key === ' ')) {
      event.preventDefault();
      this.dismissBoot();
      return;
    }

    if (key === 'Tab') {
      const layer = this.topLayer();
      if (layer.modal) this.trapTab(event, layer.root);
      return;
    }

    if (key.startsWith('Arrow')) {
      const target = event.target as HTMLElement | null;
      if (target && (target.matches('input[type="range"]') || target.matches('input, textarea, select'))) return;
      if (this.bootOpen || this.vsOpen) return;
      event.preventDefault();
      const dir = key === 'ArrowUp' || key === 'ArrowLeft' ? -1 : 1;
      this.moveFocus(dir);
    }
  };

  private trapTab(event: KeyboardEvent, root: HTMLElement): void {
    const items = focusables(root).filter((el) => !el.closest('.sv-utility'));
    if (items.length === 0) {
      event.preventDefault();
      return;
    }
    const active = document.activeElement as HTMLElement | null;
    const index = active ? items.indexOf(active) : -1;
    if (!event.shiftKey && (index === items.length - 1 || index === -1)) {
      event.preventDefault();
      focusElement(items[0]);
    } else if (event.shiftKey && index <= 0) {
      event.preventDefault();
      focusElement(items[items.length - 1]);
    }
  }

  private moveFocus(direction: number): void {
    const layer = this.topLayer();
    const active = document.activeElement as HTMLElement | null;
    const group = active?.closest<HTMLElement>('[data-nav-group]');
    const root = group && layer.root.contains(group) ? group : layer.root.querySelector<HTMLElement>('[data-nav-group]');
    if (!root) return;
    const items = focusables(root).filter((el) => !el.closest('.sv-utility'));
    if (items.length === 0) return;
    const index = active ? items.indexOf(active) : -1;
    let next: number;
    if (index === -1) next = direction > 0 ? 0 : items.length - 1;
    else next = (index + direction + items.length) % items.length;
    focusElement(items[next]);
    this.sound('focus');
  }

  // ---------------------------------------------------------------------------
  // Gamepad menu focus (polling only while a menu layer is open)
  // ---------------------------------------------------------------------------

  private startGamepadLoop(): void {
    window.clearInterval(this.gamepadTimer);
    this.gamepadTimer = window.setInterval(() => {
      if (document.visibilityState !== 'visible') return;
      if (this.screen === 'battle' && !this.pauseOpen && !this.sheet) return;
      if (this.bootOpen || this.vsOpen) return;
      const pads = typeof navigator.getGamepads === 'function' ? navigator.getGamepads() : [];
      const pad = pads && pads[0];
      if (!pad) return;
      const pressed = pad.buttons.map((button) => button.pressed);
      const dir =
        pressed[12] || (pad.axes[1] ?? 0) < -0.6
          ? 'up'
          : pressed[13] || (pad.axes[1] ?? 0) > 0.6
            ? 'down'
            : pressed[14] || (pad.axes[0] ?? 0) < -0.6
              ? 'left'
              : pressed[15] || (pad.axes[0] ?? 0) > 0.6
                ? 'right'
                : '';
      const now = performance.now();
      if (dir && (dir !== this.padDir || now - this.padRepeatAt > 320)) {
        this.moveFocus(dir === 'up' || dir === 'left' ? -1 : 1);
        this.padDir = dir;
        this.padRepeatAt = now;
      } else if (!dir) {
        this.padDir = '';
      }
      const a = Boolean(pressed[0]);
      const b = Boolean(pressed[1]);
      if (a && !this.padButtons[0]) {
        const active = document.activeElement as HTMLElement | null;
        if (active && active.matches('button, [data-action]') && this.el.contains(active)) active.click();
        else this.moveFocus(1);
      }
      if (b && !this.padButtons[1]) {
        if (this.sheet) this.closeSheet();
        else if (this.pauseOpen) this.resumeGame();
        else if (this.screen === 'select') this.showTitle();
      }
      this.padButtons = pressed;
    }, 120);
  }
}

/** Pick a result accent that stays readable as a filled title strip. */
function readableAccent(primary: string | undefined, glow: string | undefined): string {
  const fallback = glow ?? '#ffb21f';
  if (!primary) return fallback;
  const value = primary.trim();
  const match = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.exec(value);
  if (!match) return value;
  const raw = match[1];
  const hex = raw.length === 3 ? raw.split('').map((c) => c + c).join('') : raw;
  const r = parseInt(hex.slice(0, 2), 16) / 255;
  const g = parseInt(hex.slice(2, 4), 16) / 255;
  const b = parseInt(hex.slice(4, 6), 16) / 255;
  const luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  return luminance >= 0.22 ? value : fallback;
}
