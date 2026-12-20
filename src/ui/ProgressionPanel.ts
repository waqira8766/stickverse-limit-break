import './progression.css';

import {
  canPurchaseUpgrade,
  canUnlockFighter,
  fighterUnlockCost,
  getAchievementStates,
  getFormStates,
  getMasteryProgress,
  getMasteryRank,
  getUnlockedFighters,
  getUpgradeStates,
  isFighterUnlocked,
  type FighterUnlockCheck,
  type FormState,
  type UpgradePurchaseCheck,
} from '../progression/Progression';
import { getUpgradeTreeForFighter, type UpgradeBlockReason } from '../progression/Upgrades';
import {
  createFighterProgress,
  MASTERY_MAX,
  type FighterProgress,
  type PlayerProfile,
  type UpgradeNode,
  type UpgradeNodeId,
} from '../progression/ProfileTypes';
import {
  ALL_FIGHTER_IDS,
  UNIVERSE_META,
  UNIVERSE_ROSTERS,
  type FighterId,
  type FighterSpec,
  type UniverseId,
} from '../fighters/roster/Shared';
import { icon, iconSprite, type IconName } from './Icons';
import { clamp01, esc, focusElement, focusables, prefersReducedMotion } from './dom';
import { emitUiSound } from './types';

/**
 * Self-contained progression screen (roster mastery, fighter forms, upgrade
 * tracks, challenges) that an orchestrator can mount without touching UI.ts.
 *
 * ADAPTER CONTRACT — read before wiring:
 * - The panel never mutates progression state itself. Every purchase/unlock
 *   goes through `callbacks`, so persistence stays owned by the host layer
 *   (Game + ProfileStore). After a callback returns `true` the panel re-reads
 *   its current profile reference, so the callback must mutate the SAME
 *   `PlayerProfile` instance that was passed to the constructor or the latest
 *   `refresh(profile)` call.
 * - `callbacks.onClose()` fires only for user-initiated dismissal (scrim,
 *   Esc, RETURN/DONE buttons). A programmatic `close()` is silent, so an
 *   orchestrator may call `close()` from inside `onClose` without recursion.
 * - All gating math reuses the existing progression exports
 *   (`canUnlockFighter`, `getFormStates`, `getUpgradeStates`,
 *   `canPurchaseUpgrade`, `getAchievementStates`, `getMasteryProgress`,
 *   `getMasteryRank`, unlock-cost tables) so menu rules cannot drift from
 *   gameplay rules. If the parallel UI-facing progression API renames or wraps
 *   these, only the import block below needs an adapter — the render layer is
 *   data-shaped, not function-shaped.
 * - The panel injects the shared icon sprite if no `.sv-sprite` is present in
 *   the document, so it works standalone or inside `.sv-ui`.
 */

export type ProgressionTab = 'roster' | 'forms' | 'upgrades' | 'challenges';

export interface ProgressionPanelCallbacks {
  /** Spend currency and unlock a roster fighter. Return false to decline. */
  unlockFighter(id: FighterId): boolean;
  /** Spend currency and unlock form `index` of a fighter. Return false to decline. */
  unlockForm(id: FighterId, index: number): boolean;
  /** Spend currency and buy the next rank of an upgrade track. Return false to decline. */
  purchaseUpgrade(id: FighterId, track: UpgradeNodeId): boolean;
  /** User requested dismissal (scrim, Esc, RETURN/DONE). */
  onClose(): void;
}

export interface ProgressionPanelOptions {
  /** Positioned container the overlay fills (usually the full-viewport UI root). */
  mount: HTMLElement;
  profile: PlayerProfile;
  specs: readonly FighterSpec[];
  callbacks: ProgressionPanelCallbacks;
}

interface TabDef {
  readonly id: ProgressionTab;
  readonly label: string;
  readonly icon: IconName;
}

const TABS: readonly TabDef[] = [
  { id: 'roster', label: 'ROSTER', icon: 'characterSelect' },
  { id: 'forms', label: 'FORMS', icon: 'transform' },
  { id: 'upgrades', label: 'UPGRADES', icon: 'arrowUp' },
  { id: 'challenges', label: 'CHALLENGES', icon: 'trophy' },
];

const UNIVERSE_ORDER: readonly UniverseId[] = ['dragonball', 'onepiece', 'naruto', 'jojo', 'bleach'];

function fmt(value: number): string {
  return Math.max(0, Math.floor(Number.isFinite(value) ? value : 0)).toLocaleString('en-US');
}

function isRosterId(raw: string): raw is FighterId {
  return (ALL_FIGHTER_IDS as readonly string[]).includes(raw);
}

function isTabId(raw: string | undefined): raw is ProgressionTab {
  return raw === 'roster' || raw === 'forms' || raw === 'upgrades' || raw === 'challenges';
}

const FIGHTER_BLOCK_LABEL: Record<NonNullable<FighterUnlockCheck['reason']>, string> = {
  'already-unlocked': 'ALREADY ON THE ROSTER',
  'unknown-fighter': 'UNREGISTERED FIGHTER',
  currency: 'NOT ENOUGH CREDITS',
};

/** Human text for a blocked fighter unlock, including the exact shortfall. */
function fighterBlockText(check: FighterUnlockCheck, currency: number): string {
  if (!check.reason) return '';
  if (check.reason === 'currency' && check.cost > currency) {
    return `NEED ${fmt(check.cost - currency)} MORE CR`;
  }
  return FIGHTER_BLOCK_LABEL[check.reason];
}

export class ProgressionPanel {
  readonly root: HTMLElement;

  private profile: PlayerProfile;
  private readonly specs: readonly FighterSpec[];
  private readonly specById = new Map<string, FighterSpec>();
  private readonly cb: ProgressionPanelCallbacks;

  private activeTab: ProgressionTab = 'roster';
  private selected: FighterId;
  private opener: HTMLElement | null = null;
  private flashTimer = 0;

  private readonly walletEl: HTMLElement;
  private readonly scrollEl: HTMLElement;
  private readonly liveEl: HTMLElement;
  private readonly views: ReadonlyMap<ProgressionTab, HTMLElement>;

  constructor(opts: ProgressionPanelOptions) {
    this.profile = opts.profile;
    this.specs = opts.specs;
    for (const spec of opts.specs) this.specById.set(spec.id, spec);

    // Defensive against partial callback objects during orchestrator bring-up.
    const provided = opts.callbacks ?? ({} as Partial<ProgressionPanelCallbacks>);
    this.cb = {
      unlockFighter: provided.unlockFighter ?? (() => false),
      unlockForm: provided.unlockForm ?? (() => false),
      purchaseUpgrade: provided.purchaseUpgrade ?? (() => false),
      onClose: provided.onClose ?? (() => {}),
    };

    const starting = ALL_FIGHTER_IDS.find((id) => isFighterUnlocked(this.profile, id));
    this.selected = starting ?? ALL_FIGHTER_IDS[0];

    this.root = document.createElement('div');
    this.root.className = 'sv-prog';
    this.root.setAttribute('role', 'dialog');
    this.root.setAttribute('aria-modal', 'true');
    this.root.setAttribute('aria-labelledby', 'sv-prog-title');
    this.root.hidden = true;
    this.root.innerHTML = this.template();
    this.ensureIconSprite();

    this.walletEl = this.q('[data-prog-wallet]');
    this.scrollEl = this.q('[data-prog-scroll]');
    this.liveEl = this.q('[data-prog-live]');
    this.views = new Map(
      TABS.map((tab) => [tab.id, this.q(`[data-prog-view="${tab.id}"]`)] as const),
    );

    this.root.addEventListener('click', this.onClick);
    this.root.addEventListener('keydown', this.onKeydown);
    opts.mount.appendChild(this.root);
  }

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  open(): void {
    if (!this.root.hidden) {
      this.renderAll();
      return;
    }
    this.opener = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    this.root.classList.toggle('sv-prog--reduced', prefersReducedMotion());
    this.root.hidden = false;
    this.renderAll();
    focusElement(this.q('[role="tab"][aria-selected="true"]'));
  }

  /** Silent hide. Does NOT fire `callbacks.onClose` (that is user-dismiss only). */
  close(): void {
    if (this.root.hidden) return;
    this.root.hidden = true;
    const opener = this.opener;
    this.opener = null;
    if (opener && opener.isConnected) focusElement(opener);
  }

  /** Swap in a fresh profile document and repaint what is visible. */
  refresh(profile: PlayerProfile): void {
    this.profile = profile;
    if (!this.root.hidden) this.renderAll();
  }

  destroy(): void {
    window.clearTimeout(this.flashTimer);
    this.root.removeEventListener('click', this.onClick);
    this.root.removeEventListener('keydown', this.onKeydown);
    this.root.remove();
  }

  // ---------------------------------------------------------------------------
  // Skeleton
  // ---------------------------------------------------------------------------

  private template(): string {
    return `
      <button type="button" class="sv-prog__scrim" data-prog="close" aria-label="Close progression" tabindex="-1"></button>
      <div class="sv-prog__panel">
        <header class="sv-prog__head">
          <button type="button" class="sv-prog-back" data-prog="close">${icon('back', { size: 18 })} <span>RETURN</span></button>
          <div class="sv-prog__title">
            <span class="sv-kicker">PROGRESSION / DOJO LEDGER</span>
            <h2 id="sv-prog-title">LIMIT BREAK</h2>
          </div>
          <div class="sv-prog__wallet" data-prog-wallet></div>
        </header>
        <nav class="sv-prog__tabs" role="tablist" aria-label="Progression sections">
          ${TABS.map(
            (tab, index) => `
            <button type="button" role="tab" id="sv-prog-tab-${tab.id}" data-prog="tab" data-tab="${tab.id}"
              aria-selected="${index === 0}" aria-controls="sv-prog-view-${tab.id}" tabindex="${index === 0 ? '0' : '-1'}">
              ${icon(tab.icon, { size: 17 })}<b>${tab.label}</b>
            </button>`,
          ).join('')}
        </nav>
        <div class="sv-prog__scroll" data-prog-scroll>
          ${TABS.map(
            (tab) => `
            <section class="sv-prog__view" id="sv-prog-view-${tab.id}" role="tabpanel"
              aria-labelledby="sv-prog-tab-${tab.id}" data-prog-view="${tab.id}" ${tab.id === 'roster' ? '' : 'hidden'}>
            </section>`,
          ).join('')}
        </div>
        <footer class="sv-prog__foot">
          <span class="sv-prog__hint"><kbd>ESC</kbd> CLOSE <i>·</i> <kbd>←</kbd><kbd>→</kbd> SECTIONS</span>
          <button type="button" class="sv-prog-btn sv-prog-btn--primary" data-prog="close">DONE ${icon('check', { size: 15 })}</button>
        </footer>
      </div>
      <div class="sv-sr" role="status" aria-live="polite" data-prog-live></div>
    `;
  }

  /**
   * The sprite is normally injected once by GameUI's template. Re-inject into
   * the panel root only when the document has none, so standalone mounts still
   * render icons. The sprite carries width/height 0 attributes, so it is safe
   * even if ui.css is absent.
   */
  private ensureIconSprite(): void {
    if (typeof document === 'undefined') return;
    if (document.querySelector('.sv-sprite')) return;
    const holder = document.createElement('div');
    holder.innerHTML = iconSprite();
    const sprite = holder.firstElementChild;
    if (sprite) this.root.prepend(sprite);
  }

  private q<T extends HTMLElement = HTMLElement>(selector: string): T {
    const el = this.root.querySelector<T>(selector);
    if (!el) throw new Error(`[ui] ProgressionPanel missing element: ${selector}`);
    return el;
  }

  // ---------------------------------------------------------------------------
  // Render
  // ---------------------------------------------------------------------------

  private renderAll(): void {
    this.renderWallet();
    this.renderTabs();
    this.renderActive();
  }

  private renderWallet(): void {
    const p = this.profile;
    const roster = getUnlockedFighters(p).length;
    this.walletEl.innerHTML = `
      <span class="sv-prog__coin"><i>CREDITS</i><b data-prog-currency>${fmt(p.currency)}</b></span>
      <span class="sv-prog__coin"><i>TOTAL XP</i><b>${fmt(p.totalXp)}</b></span>
      <span class="sv-prog__coin"><i>ROSTER</i><b>${roster}/${ALL_FIGHTER_IDS.length}</b></span>
    `;
  }

  private renderTabs(): void {
    for (const tab of this.root.querySelectorAll<HTMLButtonElement>('[role="tab"]')) {
      const active = tab.dataset.tab === this.activeTab;
      tab.setAttribute('aria-selected', String(active));
      tab.tabIndex = active ? 0 : -1;
    }
  }

  /** Repaints only the visible tab; other panels repaint lazily on switch. */
  private renderActive(resetScroll = true): void {
    for (const [id, view] of this.views) {
      const active = id === this.activeTab;
      view.hidden = !active;
      if (active) view.innerHTML = this.viewMarkup(id);
    }
    // In-place mutations (purchase/unlock) keep the reader's scroll position;
    // tab switches and opens start at the top.
    if (resetScroll) this.scrollEl.scrollTop = 0;
  }

  private viewMarkup(tab: ProgressionTab): string {
    switch (tab) {
      case 'roster':
        return this.rosterMarkup();
      case 'forms':
        return this.formsMarkup();
      case 'upgrades':
        return this.upgradesMarkup();
      case 'challenges':
        return this.challengesMarkup();
    }
  }

  private fighterOf(id: FighterId): FighterProgress {
    return this.profile.fighters[id] ?? createFighterProgress(id);
  }

  private specOf(id: FighterId): FighterSpec | undefined {
    return this.specById.get(id);
  }

  private orderedSpecs(): FighterSpec[] {
    return [...this.specs].sort((a, b) => {
      const ua = UNIVERSE_ORDER.indexOf(a.universe);
      const ub = UNIVERSE_ORDER.indexOf(b.universe);
      if (ua !== ub) return ua - ub;
      return ALL_FIGHTER_IDS.indexOf(a.id) - ALL_FIGHTER_IDS.indexOf(b.id);
    });
  }

  private bar(value: number, accent: string): string {
    return `<span class="sv-prog__bar"><i><b style="--v:${clamp01(value)};--u:${esc(accent)}"></b></i></span>`;
  }

  private pips(rank: number, max: number): string {
    let out = '<span class="sv-prog-pips" role="img" aria-label="rank">';
    for (let i = 0; i < max; i++) out += `<i${i < rank ? ' class="is-on"' : ''}></i>`;
    return `${out}</span>`;
  }

  private masteryChip(prog: FighterProgress): string {
    const mp = getMasteryProgress(prog);
    const rank = getMasteryRank(mp.mastery);
    const detail = mp.mastered
      ? 'MASTERED'
      : `${fmt(mp.xpIntoMastery)} / ${fmt(mp.xpToNext)} XP`;
    return `
      <span class="sv-prog-chip" style="--c:${esc(rank.color)}">LV ${mp.mastery}/${MASTERY_MAX} · ${esc(rank.label.toUpperCase())}</span>
      ${this.bar(mp.ratio, rank.color)}
      <small>${detail}</small>
    `;
  }

  // ---------------------------------------------------------------------------
  // ROSTER tab
  // ---------------------------------------------------------------------------

  private rosterMarkup(): string {
    return UNIVERSE_ORDER.map((uid) => {
      const meta = UNIVERSE_META[uid];
      const ids = UNIVERSE_ROSTERS[uid];
      const signed = ids.filter((id) => isFighterUnlocked(this.profile, id)).length;
      const rows = ids.map((id) => this.rosterRowMarkup(id)).join('');
      return `
        <header class="sv-prog-uni" style="--u:${esc(meta.color)}">
          <b>${esc(meta.name)}</b>
          <span>${signed}/${ids.length} SIGNED</span>
          <i class="sv-rule" aria-hidden="true"></i>
        </header>
        <div class="sv-prog-list" role="list">${rows}</div>
      `;
    }).join('');
  }

  private rosterRowMarkup(id: FighterId): string {
    const p = this.profile;
    const spec = this.specOf(id);
    const meta = UNIVERSE_META[spec?.universe ?? 'dragonball'];
    const unlocked = isFighterUnlocked(p, id);
    const prog = this.fighterOf(id);
    const selected = this.selected === id;
    const name = spec?.name ?? id.toUpperCase();
    const epithet = spec
      ? `${spec.epithet} · ${spec.archetype}`.toUpperCase()
      : 'ROSTER ENTRY';

    let actions: string;
    if (unlocked) {
      actions = `
        <small class="sv-prog-why">${prog.wins}W · ${prog.losses}L · ${prog.matches} MATCHES</small>
        <button type="button" class="sv-prog-btn" data-prog="select" data-id="${id}"
          aria-label="Manage ${esc(name)} forms and upgrades">MANAGE ${icon('chevronRight', { size: 13 })}</button>
      `;
    } else {
      const check = canUnlockFighter(p, id);
      const cost = fighterUnlockCost(id);
      const why = fighterBlockText(check, p.currency);
      actions = `
        ${why ? `<small class="sv-prog-why">${esc(why)}</small>` : ''}
        <button type="button" class="sv-prog-btn sv-prog-btn--primary" data-prog="unlock-fighter" data-id="${id}"
          ${check.ok ? '' : 'disabled'} aria-label="Unlock ${esc(name)} for ${fmt(cost)} credits">
          UNLOCK · ${fmt(cost)} CR
        </button>
      `;
    }

    return `
      <div class="sv-prog-row sv-prog-row--roster${unlocked ? ' is-unlocked' : ' is-locked'}${selected ? ' is-selected' : ''}"
        style="--u:${esc(meta.color)}" role="listitem">
        <span class="sv-prog-row__num" aria-hidden="true">${String(ALL_FIGHTER_IDS.indexOf(id) + 1).padStart(2, '0')}</span>
        <div class="sv-prog-row__main">
          <b>${esc(name)}</b>
          <em>${esc(epithet)}</em>
        </div>
        <div class="sv-prog-row__meta" aria-label="Mastery">${this.masteryChip(prog)}</div>
        <div class="sv-prog-row__actions">${actions}</div>
      </div>
    `;
  }

  // ---------------------------------------------------------------------------
  // Fighter strip + summary (shared by FORMS / UPGRADES)
  // ---------------------------------------------------------------------------

  private fighterStripMarkup(): string {
    const buttons = ALL_FIGHTER_IDS.map((id) => {
      const spec = this.specOf(id);
      const unlocked = isFighterUnlocked(this.profile, id);
      const active = this.selected === id;
      const name = spec?.shortName ?? id.toUpperCase();
      return `
        <button type="button" role="radio" aria-checked="${active}" data-prog="pick" data-id="${id}"
          class="sv-prog-strip__btn${active ? ' is-active' : ''}${unlocked ? '' : ' is-locked'}"
          ${active ? '' : 'tabindex="-1"'}>
          ${unlocked ? '' : '<i class="sv-prog-lockdot" aria-hidden="true"></i>'}<span>${esc(name)}</span>
        </button>
      `;
    }).join('');
    return `<div class="sv-prog-strip" role="radiogroup" aria-label="Fighter">${buttons}</div>`;
  }

  private focusHeaderMarkup(spec: FighterSpec | undefined): string {
    if (!spec) {
      return `<p class="sv-prog-empty">NO SPEC REGISTERED FOR ${esc(this.selected.toUpperCase())}. FORM DATA ARRIVES WITH THE ROSTER BUNDLE.</p>`;
    }
    const meta = UNIVERSE_META[spec.universe];
    const prog = this.fighterOf(spec.id);
    return `
      <div class="sv-prog-focus" style="--u:${esc(meta.color)}">
        <div class="sv-prog-focus__name">
          <b>${esc(spec.name)}</b>
          <em>${esc(spec.epithet.toUpperCase())}</em>
        </div>
        <div class="sv-prog-focus__mastery">${this.masteryChip(prog)}</div>
      </div>
    `;
  }

  // ---------------------------------------------------------------------------
  // FORMS tab
  // ---------------------------------------------------------------------------

  private formsMarkup(): string {
    const p = this.profile;
    const spec = this.specOf(this.selected);
    const strip = this.fighterStripMarkup();
    if (!spec) return `${strip}${this.focusHeaderMarkup(spec)}`;

    const states: FormState[] = spec.forms.length > 0 ? getFormStates(p, spec) : [];
    const rows = states.map((st) => this.formRowMarkup(spec, st)).join('');
    const body = rows || '<p class="sv-prog-empty">THIS FIGHTER HAS NO FORMS YET.</p>';

    return `
      ${strip}
      ${this.focusHeaderMarkup(spec)}
      <div class="sv-prog-list" role="list">${body}</div>
    `;
  }

  private formRowMarkup(spec: FighterSpec, st: FormState): string {
    const p = this.profile;
    const form = spec.forms[st.index];
    const effect = form
      ? `×${form.damageMultiplier} DMG · ×${form.speedMultiplier} SPD · ×${form.defenseMultiplier} DEF`
      : '';

    let actions: string;
    if (st.unlocked) {
      actions = `
        <span class="sv-prog-badge is-ok">${icon('check', { size: 13 })} UNLOCKED</span>
      `;
    } else {
      let why = '';
      const mastery = this.fighterOf(spec.id).mastery ?? 1;
      if (st.reason === 'fighter-locked') why = 'UNLOCK FIGHTER FIRST';
      else if (!st.masteryMet) why = `NEEDS MASTERY ${st.masteryRequired} · NOW ${mastery}`;
      else if (!st.affordable) why = `NEED ${fmt(st.cost - p.currency)} MORE CR`;
      actions = `
        ${why ? `<small class="sv-prog-why">${esc(why)}</small>` : ''}
        <button type="button" class="sv-prog-btn sv-prog-btn--primary" data-prog="unlock-form"
          data-id="${spec.id}" data-index="${st.index}" ${st.canUnlock ? '' : 'disabled'}
          aria-label="Unlock form ${esc(st.name)} for ${fmt(st.cost)} credits">
          UNLOCK · ${fmt(st.cost)} CR
        </button>
      `;
    }

    return `
      <div class="sv-prog-row sv-prog-row--form${st.unlocked ? ' is-unlocked' : ' is-locked'}"
        style="--u:${esc(UNIVERSE_META[spec.universe].color)};--aura:${esc(form?.aura ?? '#333')}" role="listitem">
        <span class="sv-prog-swatch" aria-hidden="true"></span>
        <div class="sv-prog-row__main">
          <b>${esc(st.name)}</b>
          <em>${esc(effect)}</em>
        </div>
        <div class="sv-prog-row__meta">
          <span class="sv-prog-gate${st.masteryMet ? ' is-met' : ''}">${icon('charge', { size: 13 })} MASTERY ${st.masteryRequired}</span>
        </div>
        <div class="sv-prog-row__actions">${actions}</div>
      </div>
    `;
  }

  // ---------------------------------------------------------------------------
  // UPGRADES tab
  // ---------------------------------------------------------------------------

  private upgradesMarkup(): string {
    const p = this.profile;
    const id = this.selected;
    const strip = this.fighterStripMarkup();
    const spec = this.specOf(id);
    const states = getUpgradeStates(p, id);
    const tree = getUpgradeTreeForFighter(id);

    const rows = states
      .map((st) => {
        const check: UpgradePurchaseCheck = canPurchaseUpgrade(p, id, st.node.id);
        let why = '';
        if (!st.maxed) why = this.upgradeBlockText(check.reason, check);
        const prereq = st.node.prerequisites
          .map((pr) => {
            const node = tree.find((candidate) => candidate.id === pr.nodeId);
            return `${node ? node.name : pr.nodeId} R${pr.rank}`;
          })
          .join(' · ');
        const prereqLine = prereq ? `<small class="sv-prog-why">REQUIRES ${esc(prereq)}</small>` : '';

        const action = st.maxed
          ? `<span class="sv-prog-badge is-ok">${icon('check', { size: 13 })} MAXED</span>`
          : `
            ${why ? `<small class="sv-prog-why">${esc(why)}</small>` : ''}
            <button type="button" class="sv-prog-btn sv-prog-btn--primary" data-prog="purchase"
              data-id="${id}" data-track="${st.node.id}" ${check.ok ? '' : 'disabled'}
              aria-label="Rank up ${esc(st.node.name)} to ${check.nextRank} for ${fmt(check.cost)} credits">
              RANK ${check.nextRank} · ${fmt(check.cost)} CR
            </button>
          `;

        return `
          <div class="sv-prog-row sv-prog-row--upgrade${st.maxed ? ' is-maxed' : ''}${st.rank > 0 ? ' is-unlocked' : ''}"
            style="--u:${esc(UNIVERSE_META[spec?.universe ?? 'dragonball'].color)}" role="listitem">
            <span class="sv-prog-row__num" aria-hidden="true">${String(states.indexOf(st) + 1).padStart(2, '0')}</span>
            <div class="sv-prog-row__main">
              <b>${esc(st.node.name)}</b>
              <em>${esc(st.node.description.toUpperCase())}</em>
              ${prereqLine}
            </div>
            <div class="sv-prog-row__meta">
              ${this.pips(st.rank, st.node.maxRank)}
              <small>${esc(this.upgradeEffectText(st.node))}</small>
            </div>
            <div class="sv-prog-row__actions">${action}</div>
          </div>
        `;
      })
      .join('');

    return `
      ${strip}
      ${this.focusHeaderMarkup(spec)}
      <div class="sv-prog-list" role="list">${rows}</div>
    `;
  }

  private upgradeBlockText(
    reason: UpgradeBlockReason | null,
    check: UpgradePurchaseCheck,
  ): string {
    switch (reason) {
      case 'fighter-locked':
        return 'UNLOCK FIGHTER FIRST';
      case 'max-rank':
        return 'TRACK MASTERED';
      case 'mastery':
        return `NEEDS MASTERY ${check.requiredMastery}`;
      case 'prerequisite':
        return 'PREREQUISITE RANK REQUIRED';
      case 'currency':
        return `NEED ${fmt(check.cost - this.profile.currency)} MORE CR`;
      case 'unknown-fighter':
      case 'unknown-node':
        return 'UNAVAILABLE';
      case null:
        return '';
    }
  }

  private upgradeEffectText(node: UpgradeNode): string {
    const pct = Math.round(node.perRank * 1000) / 10;
    switch (node.stat) {
      case 'energyCost':
        return `−${pct}% ENERGY COST / RANK`;
      case 'cooldown':
        return `−${pct}% COOLDOWN / RANK`;
      case 'damageTaken':
        return `−${pct}% DAMAGE TAKEN / RANK`;
      case 'mobility':
        return `+${pct}% SPEED / RANK`;
      case 'specialDamage':
        return `+${pct}% SPECIAL DMG / RANK`;
      case 'comboCapacity':
        return `+${Math.round(node.perRank)} COMBO HIT / RANK`;
    }
  }

  // ---------------------------------------------------------------------------
  // CHALLENGES tab
  // ---------------------------------------------------------------------------

  private challengesMarkup(): string {
    const trials = this.orderedSpecs()
      .map((spec) => this.trialRowMarkup(spec))
      .join('');
    const achievements = getAchievementStates(this.profile)
      .map((state) => this.achievementRowMarkup(state.achievement, state.progress, state.unlocked))
      .join('');

    return `
      <header class="sv-prog-subhead"><b>FIGHTER TRIALS</b><span>ONE SIGNATURE GOAL PER FIGHTER</span><i class="sv-rule" aria-hidden="true"></i></header>
      <div class="sv-prog-list" role="list">${trials || '<p class="sv-prog-empty">NO TRIALS REGISTERED.</p>'}</div>
      <header class="sv-prog-subhead"><b>GLOBAL LEDGER</b><span>CAREER ACHIEVEMENTS</span><i class="sv-rule" aria-hidden="true"></i></header>
      <div class="sv-prog-list" role="list">${achievements}</div>
    `;
  }

  private trialRowMarkup(spec: FighterSpec): string {
    const challenge = spec.challenge;
    const prog = this.fighterOf(spec.id);
    const ch = prog.challenge ?? { progress: 0, completed: false, completedAt: null };
    const threshold = Math.max(1, Math.floor(challenge.threshold));
    const progress = Math.min(ch.progress, threshold);
    const unlocked = isFighterUnlocked(this.profile, spec.id);
    const meta = UNIVERSE_META[spec.universe];

    return `
      <div class="sv-prog-row sv-prog-row--trial${ch.completed ? ' is-unlocked' : unlocked ? '' : ' is-locked'}"
        style="--u:${esc(meta.color)}" role="listitem">
        <span class="sv-prog-row__num" aria-hidden="true">${String(ALL_FIGHTER_IDS.indexOf(spec.id) + 1).padStart(2, '0')}</span>
        <div class="sv-prog-row__main">
          <b>${esc(challenge.name)}</b>
          <em>${esc(challenge.description.toUpperCase())}</em>
          <small class="sv-prog-why">${esc(spec.name.toUpperCase())}</small>
        </div>
        <div class="sv-prog-row__meta">
          ${this.bar(progress / threshold, meta.color)}
          <small>${fmt(progress)} / ${fmt(threshold)}</small>
        </div>
        <div class="sv-prog-row__actions">
          <small class="sv-prog-why">+${fmt(challenge.rewardCurrency)} CR · +${fmt(challenge.rewardXp)} XP</small>
          ${
            ch.completed
              ? `<span class="sv-prog-badge is-ok">${icon('trophy', { size: 13 })} CLEARED</span>`
              : `<span class="sv-prog-badge${unlocked ? '' : ' is-dim'}">${unlocked ? 'IN PROGRESS' : 'FIGHTER LOCKED'}</span>`
          }
        </div>
      </div>
    `;
  }

  private achievementRowMarkup(achievement: {
    readonly id: string;
    readonly name: string;
    readonly description: string;
    readonly target: number;
    readonly rewardCurrency: number;
    readonly rewardXp: number;
  }, progress: number, unlocked: boolean): string {
    const target = Math.max(1, achievement.target);
    const clamped = Math.min(progress, target);
    return `
      <div class="sv-prog-row sv-prog-row--trial${unlocked ? ' is-unlocked' : ''}" style="--u:var(--sv-sun)" role="listitem">
        <span class="sv-prog-row__num" aria-hidden="true">${icon('trophy', { size: 16 })}</span>
        <div class="sv-prog-row__main">
          <b>${esc(achievement.name)}</b>
          <em>${esc(achievement.description.toUpperCase())}</em>
        </div>
        <div class="sv-prog-row__meta">
          ${this.bar(clamped / target, 'var(--sv-sun)')}
          <small>${fmt(clamped)} / ${fmt(target)}</small>
        </div>
        <div class="sv-prog-row__actions">
          <small class="sv-prog-why">+${fmt(achievement.rewardCurrency)} CR · +${fmt(achievement.rewardXp)} XP</small>
          ${
            unlocked
              ? `<span class="sv-prog-badge is-ok">${icon('check', { size: 13 })} DONE</span>`
              : `<span class="sv-prog-badge is-dim">IN PROGRESS</span>`
          }
        </div>
      </div>
    `;
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  private readonly onClick = (event: MouseEvent): void => {
    const target = event.target instanceof Element ? event.target : null;
    const trigger = target?.closest<HTMLButtonElement>('[data-prog]');
    if (!trigger || trigger.disabled) return;
    const id = trigger.dataset.id;
    switch (trigger.dataset.prog) {
      case 'close':
        this.dismissUser();
        break;
      case 'tab':
        if (isTabId(trigger.dataset.tab)) this.setTab(trigger.dataset.tab);
        break;
      case 'pick':
        if (id && isRosterId(id)) this.selectFighter(id);
        break;
      case 'select':
        if (id && isRosterId(id)) {
          this.selectFighter(id);
          this.setTab('forms');
        }
        break;
      case 'unlock-fighter':
        if (id && isRosterId(id)) this.requestUnlockFighter(id);
        break;
      case 'unlock-form': {
        const index = Number(trigger.dataset.index);
        if (id && isRosterId(id) && Number.isInteger(index)) this.requestUnlockForm(id, index);
        break;
      }
      case 'purchase': {
        const track = trigger.dataset.track;
        if (id && isRosterId(id) && this.isTrackId(track)) this.requestPurchase(id, track);
        break;
      }
      default:
        break;
    }
  };

  private isTrackId(raw: string | undefined): raw is UpgradeNodeId {
    return (
      raw === 'energyEfficiency' ||
      raw === 'cooldown' ||
      raw === 'defense' ||
      raw === 'mobility' ||
      raw === 'comboCapacity' ||
      raw === 'specialPower'
    );
  }

  private setTab(tab: ProgressionTab): void {
    if (this.activeTab === tab) return;
    this.activeTab = tab;
    emitUiSound('tab');
    this.renderTabs();
    this.renderActive();
  }

  private selectFighter(id: FighterId): void {
    if (this.selected === id) return;
    this.selected = id;
    emitUiSound('focus');
    // Strip + focus header live inside the active panel; repaint it.
    this.renderActive();
  }

  private requestUnlockFighter(id: FighterId): void {
    const check = canUnlockFighter(this.profile, id);
    if (!check.ok) {
      this.fail(fighterBlockText(check, this.profile.currency) || 'UNLOCK BLOCKED');
      return;
    }
    if (!this.cb.unlockFighter(id)) {
      this.fail('UNLOCK DECLINED');
      return;
    }
    this.afterMutation(`${(this.specOf(id)?.name ?? id.toUpperCase()).toUpperCase()} JOINED THE ROSTER · −${fmt(check.cost)} CR`);
  }

  private requestUnlockForm(id: FighterId, index: number): void {
    const spec = this.specOf(id);
    if (!spec) {
      this.fail('SPEC NOT REGISTERED');
      return;
    }
    const states = getFormStates(this.profile, spec);
    const state = states[index];
    if (!state || state.unlocked || !state.canUnlock) {
      this.fail('FORM REQUIREMENTS NOT MET');
      return;
    }
    if (!this.cb.unlockForm(id, index)) {
      this.fail('UNLOCK DECLINED');
      return;
    }
    this.afterMutation(`${state.name.toUpperCase()} UNLOCKED · −${fmt(state.cost)} CR`);
  }

  private requestPurchase(id: FighterId, track: UpgradeNodeId): void {
    const check = canPurchaseUpgrade(this.profile, id, track);
    if (!check.ok) {
      this.fail(this.upgradeBlockText(check.reason, check) || 'PURCHASE BLOCKED');
      return;
    }
    if (!this.cb.purchaseUpgrade(id, track)) {
      this.fail('PURCHASE DECLINED');
      return;
    }
    const node = getUpgradeTreeForFighter(id).find((candidate) => candidate.id === track);
    this.afterMutation(`${(node?.name ?? track).toUpperCase()} RANK ${check.nextRank} · −${fmt(check.cost)} CR`);
  }

  private afterMutation(message: string): void {
    emitUiSound('select');
    this.announce(message);
    this.flashWallet();
    // Unlocks/ranks ripple across every tab; repaint wallet + visible tab now
    // (keeping scroll) and let the rest repaint lazily on switch.
    this.renderWallet();
    this.renderActive(false);
  }

  private fail(message: string): void {
    emitUiSound('error');
    this.announce(message);
    this.flashWallet();
  }

  private announce(message: string): void {
    this.liveEl.textContent = message;
  }

  private flashWallet(): void {
    this.walletEl.classList.remove('is-flash');
    void this.walletEl.offsetWidth;
    this.walletEl.classList.add('is-flash');
    window.clearTimeout(this.flashTimer);
    this.flashTimer = window.setTimeout(() => this.walletEl.classList.remove('is-flash'), 700);
  }

  private dismissUser(): void {
    this.close();
    this.cb.onClose();
  }

  // ---------------------------------------------------------------------------
  // Keyboard
  // ---------------------------------------------------------------------------

  private readonly onKeydown = (event: KeyboardEvent): void => {
    if (this.root.hidden) return;
    if (event.key === 'Escape') {
      event.stopPropagation();
      this.dismissUser();
      return;
    }
    if (event.key === 'Tab') {
      this.trapFocus(event);
      return;
    }
    // The fighter strip is a single tab stop; arrows move the selection so
    // keyboard and touch users get the same reach over all 25 fighters.
    const stripBtn = event.target instanceof Element ? event.target.closest('.sv-prog-strip__btn') : null;
    if (stripBtn && (event.key === 'ArrowRight' || event.key === 'ArrowLeft')) {
      event.preventDefault();
      const delta = event.key === 'ArrowRight' ? 1 : ALL_FIGHTER_IDS.length - 1;
      const nextIndex = (Math.max(0, ALL_FIGHTER_IDS.indexOf(this.selected)) + delta) % ALL_FIGHTER_IDS.length;
      this.selected = ALL_FIGHTER_IDS[nextIndex];
      emitUiSound('focus');
      this.renderActive(false);
      focusElement(this.root.querySelector<HTMLElement>('.sv-prog-strip__btn[aria-checked="true"]'));
      return;
    }
    const tabEl = event.target instanceof Element ? event.target.closest('[role="tab"]') : null;
    if (!tabEl) return;
    if (event.key === 'ArrowRight' || event.key === 'ArrowLeft') {
      event.preventDefault();
      const delta = event.key === 'ArrowRight' ? 1 : TABS.length - 1;
      const nextIndex = (TABS.findIndex((tab) => tab.id === this.activeTab) + delta) % TABS.length;
      this.setTab(TABS[nextIndex].id);
      focusElement(this.q(`[role="tab"][aria-selected="true"]`));
    } else if (event.key === 'Home' || event.key === 'End') {
      event.preventDefault();
      this.setTab(event.key === 'Home' ? TABS[0].id : TABS[TABS.length - 1].id);
      focusElement(this.q(`[role="tab"][aria-selected="true"]`));
    }
  };

  private trapFocus(event: KeyboardEvent): void {
    const items = focusables(this.root);
    if (items.length === 0) {
      event.preventDefault();
      return;
    }
    const first = items[0];
    const last = items[items.length - 1];
    const active = document.activeElement;
    const inside = active instanceof Node && this.root.contains(active);
    if (event.shiftKey && (active === first || !inside)) {
      event.preventDefault();
      focusElement(last);
    } else if (!event.shiftKey && (active === last || !inside)) {
      event.preventDefault();
      focusElement(first);
    }
  }
}
