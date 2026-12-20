import type { Battle } from '../combat/Battle';
import type { FighterSim } from '../fighters/FighterSim';
import type { FighterDefinition } from '../fighters/types';
import { FIGHT } from '../core/constants';
import { clamp01, esc, prefersReducedMotion, q, qa } from './dom';
import { fighterSigil, icon, specialIcon, type IconName } from './Icons';
import { cooldownSeconds } from './data';

type SideKey = 'p1' | 'p2';

interface SpecialRefs {
  root: HTMLElement;
  ring: SVGCircleElement;
  icon: HTMLElement;
  cost: HTMLElement;
  state: HTMLElement;
  costValue: number;
  total: number;
  lastOffset: number;
  lastState: string;
  lastName: string;
}

interface SideRefs {
  root: HTMLElement;
  sigil: HTMLElement;
  tag: HTMLElement;
  name: HTMLElement;
  pips: HTMLElement;
  hp: HTMLElement;
  hpFill: HTMLElement;
  hpTrail: HTMLElement;
  hpGlint: HTMLElement;
  ki: HTMLElement;
  kiFill: HTMLElement;
  kiNum: HTMLElement;
  ult: HTMLElement;
  ultFill: HTMLElement;
  ultIcon: HTMLElement;
  ultState: HTMLElement;
  actions: HTMLElement;
  stateStamp: HTMLElement;
  specials: SpecialRefs[];
  combo: HTMLElement;
  comboHits: HTMLElement;
  comboDamage: HTMLElement;
  damage: HTMLElement;
  hpShown: number;
  hpTrailValue: number;
  hpTarget: number;
  hurtPause: number;
  lastHpInt: number;
  lastMeterInt: number;
  lastUltState: string;
  lastPips: number;
  lastComboHits: number;
  boundId: string;
}

interface AnnounceOptions {
  text: string;
  sub?: string;
  tone?: 'neutral' | 'hero' | 'void' | 'danger';
  ticks?: number;
}

const r2 = (value: number): number => Math.round(value * 100) / 100;

/**
 * The in-battle broadcast layer. All animation is transform/opacity based and
 * the smoothing loop stops as soon as bars and cooldowns settle.
 */
export class BattleHud {
  readonly root: HTMLElement;
  private readonly timerValue: HTMLElement;
  private readonly timerRound: HTMLElement;
  private readonly timerPhase: HTMLElement;
  private readonly fps: HTMLElement;
  private readonly announceBox: HTMLElement;
  private readonly announceText: HTMLElement;
  private readonly announceSub: HTMLElement;
  private readonly callout: HTMLElement;
  private readonly calloutIcon: HTMLElement;
  private readonly calloutText: HTMLElement;
  private readonly calloutSub: HTMLElement;
  private readonly edge: HTMLElement;
  private readonly sides: [SideRefs, SideRefs];

  private battle: Battle | null = null;
  private battleUnsubs: Array<() => void> = [];
  private raf = 0;
  private lastFrame = 0;
  private paused = false;
  private announceTimer = 0;
  private calloutTimer = 0;
  private edgeTimer = 0;
  private lastRound = 0;
  private shown = false;

  constructor() {
    this.root = document.createElement('div');
    this.root.className = 'sv-hud';
    this.root.setAttribute('aria-label', 'Match heads-up display');
    this.root.innerHTML = `
      <div class="sv-hud__top">
        ${this.sideMarkup('p1')}
        <div class="sv-hud__timer" role="timer" aria-label="Round timer">
          <span class="sv-hud__timer-label">TIME</span>
          <span class="sv-hud__timer-value" data-timer>99</span>
          <span class="sv-hud__timer-round" data-round>ROUND 1</span>
          <span class="sv-hud__timer-phase" data-phase>GET READY</span>
        </div>
        ${this.sideMarkup('p2')}
        <div class="sv-hud__fps" data-fps hidden>60 FPS</div>
      </div>
      <div class="sv-combo sv-combo--p1" data-combo="p1" aria-hidden="true">
        <strong data-combo-hits>0</strong><span>HIT COMBO</span><em data-combo-damage>0 DMG</em>
      </div>
      <div class="sv-combo sv-combo--p2" data-combo="p2" aria-hidden="true">
        <strong data-combo-hits>0</strong><span>HIT COMBO</span><em data-combo-damage>0 DMG</em>
      </div>
      <div class="sv-hud__announce" data-tone="neutral" role="status" aria-live="polite">
        <span class="sv-hud__announce-band" aria-hidden="true"></span>
        <span class="sv-hud__announce-text" data-ann-text></span>
        <span class="sv-hud__announce-sub" data-ann-sub></span>
      </div>
      <div class="sv-hud__callout" aria-hidden="true">
        <span class="sv-hud__callout-icon" data-callout-icon></span>
        <strong data-callout-text></strong>
        <span data-callout-sub></span>
      </div>
      <div class="sv-hud__edge" data-edge aria-hidden="true"></div>
      <div class="sv-hud__damage" data-damage="p1" aria-hidden="true"><span data-dmg-value></span><em>DMG</em></div>
      <div class="sv-hud__damage" data-damage="p2" aria-hidden="true"><span data-dmg-value></span><em>DMG</em></div>
      <div class="sv-hud__hint" aria-hidden="true">ESC — PAUSE <span></span> HOLD SHIFT — GUARD</div>
    `;

    this.timerValue = q(this.root, '[data-timer]');
    this.timerRound = q(this.root, '[data-round]');
    this.timerPhase = q(this.root, '[data-phase]');
    this.fps = q(this.root, '[data-fps]');
    this.announceBox = q(this.root, '.sv-hud__announce');
    this.announceText = q(this.root, '[data-ann-text]');
    this.announceSub = q(this.root, '[data-ann-sub]');
    this.callout = q(this.root, '.sv-hud__callout');
    this.calloutIcon = q(this.root, '[data-callout-icon]');
    this.calloutText = q(this.root, '[data-callout-text]');
    this.calloutSub = q(this.root, '[data-callout-sub]');
    this.edge = q(this.root, '[data-edge]');

    this.sides = [this.sideRefs('p1'), this.sideRefs('p2')];
    for (const side of this.sides) {
      side.combo = q(this.root, `[data-combo="${side.root.dataset.side}"]`);
      side.comboHits = q(side.combo, '[data-combo-hits]');
      side.comboDamage = q(side.combo, '[data-combo-damage]');
      side.damage = q(this.root, `[data-damage="${side.root.dataset.side}"]`);
      this.buildSpecialSlots(side);
    }
  }

  show(): void {
    this.shown = true;
    this.root.classList.add('is-visible');
    this.root.removeAttribute('aria-hidden');
  }

  hide(): void {
    this.shown = false;
    this.root.classList.remove('is-visible');
    this.root.setAttribute('aria-hidden', 'true');
    this.stopLoop();
  }

  setFpsVisible(on: boolean): void {
    this.fps.hidden = !on;
  }

  setPaused(paused: boolean): void {
    this.paused = paused;
    this.root.classList.toggle('is-paused', paused);
    if (paused) this.stopLoop();
    else if (this.shown) this.startLoop();
  }

  setBattle(battle: Battle | null): void {
    if (this.battle === battle) return;
    this.clearBattle();
    this.battle = battle;
    if (!battle) {
      this.root.classList.remove('is-bound');
      return;
    }
    this.root.classList.add('is-bound');
    this.lastRound = 0;
    const bus = battle.eventBus;
    this.battleUnsubs.push(
      bus.on('announce', (entry) => {
        this.announce({
          text: entry.text,
          sub: entry.sub,
          tone: entry.tone,
          ticks: entry.ticks,
        });
      }),
      bus.on('hit', (hit) => {
        if (hit.damage <= 0) return;
        const target: SideKey = hit.attackerSide === 'left' ? 'p2' : 'p1';
        this.damageCallout(target, hit.damage, hit.critical);
      }),
      bus.on('parry', () => {
        this.showCallout('parry', 'PARRY', 'TURN STOLEN', 'parry');
      }),
    );
    if (battle.phase === 'intro') {
      this.announce({ text: `ROUND ${battle.round}`, sub: 'LIMIT BREAK PROTOCOL', tone: 'neutral', ticks: 90 });
    } else if (battle.phase === 'fight') {
      this.announce({ text: 'FIGHT!', sub: '', tone: 'danger', ticks: 54 });
    }
  }

  update(battle: Battle | null, options: { fps?: number; paused?: boolean } = {}): void {
    if (battle !== this.battle) this.setBattle(battle);
    if (!battle) return;
    this.paused = Boolean(options.paused);
    if (!this.shown) return;
    if (!battle.fightersReady) return;

    if (battle.round !== this.lastRound) {
      this.lastRound = battle.round;
      for (const side of this.sides) {
        side.hpShown = side.hpTarget = side.hpTrailValue = battle.fighters[side.root.dataset.side === 'p1' ? 0 : 1].healthRatio;
        side.hurtPause = 0;
      }
    }

    for (let i = 0; i < 2; i++) {
      const side = this.sides[i];
      const fighter = battle.fighters[i];
      const rebind = side.boundId !== fighter.definition.id;
      this.configureSide(side, i as 0 | 1, fighter.definition);
      if (rebind) {
        side.hpShown = side.hpTarget = side.hpTrailValue = fighter.healthRatio;
      }
      this.syncSide(side, fighter);
    }

    const seconds = battle.roundTimeSeconds;
    const secondsText = String(seconds).padStart(2, '0');
    if (this.timerValue.textContent !== secondsText) {
      this.timerValue.textContent = secondsText;
      this.timerValue.parentElement?.classList.toggle('is-low', seconds <= 10);
    }
    const roundText = `ROUND ${battle.round}`;
    if (this.timerRound.textContent !== roundText) this.timerRound.textContent = roundText;
    const phaseText =
      battle.phase === 'intro'
        ? 'GET READY'
        : battle.phase === 'fight'
          ? battle.cinematic
            ? 'LIMIT BREAK'
            : 'FIGHT'
          : battle.phase === 'roundEnd'
            ? 'ROUND END'
            : 'MATCH END';
    if (this.timerPhase.textContent !== phaseText) this.timerPhase.textContent = phaseText;

    if (options.fps !== undefined && this.fps.textContent !== `${Math.round(options.fps)} FPS`) {
      this.fps.textContent = `${Math.round(options.fps)} FPS`;
    }
    this.startLoop();
  }

  destroy(): void {
    this.clearBattle();
    this.stopLoop();
    window.clearTimeout(this.announceTimer);
    window.clearTimeout(this.calloutTimer);
    window.clearTimeout(this.edgeTimer);
    this.root.remove();
  }

  private sideMarkup(side: SideKey): string {
    const p = side === 'p1' ? 1 : 2;
    return `
      <section class="sv-hud-side sv-hud-side--${side}" data-side="${side}" aria-label="Player ${p} status">
        <div class="sv-hud-side__plate">
          <div class="sv-hud-side__portrait" data-sigil></div>
          <div class="sv-hud-side__head">
            <span class="sv-hud-side__tag" data-tag>P${p} · SOLAR FANG</span>
            <span class="sv-hud-side__name" data-name>RYUJIN</span>
            <div class="sv-hud-side__pips" data-pips aria-label="Rounds won"></div>
          </div>
          <span class="sv-hud-side__state" data-state></span>
        </div>
        <div class="sv-hp" role="progressbar" aria-label="Health" aria-valuemin="0" aria-valuemax="100" aria-valuenow="100" data-hp>
          <div class="sv-hp__trail" data-trail></div>
          <div class="sv-hp__fill" data-fill></div>
          <div class="sv-hp__notches" aria-hidden="true"></div>
          <div class="sv-hp__glint" data-glint aria-hidden="true"></div>
        </div>
        <div class="sv-ki" role="progressbar" aria-label="KI meter" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0" data-ki>
          <span class="sv-ki__label">KI</span>
          <div class="sv-ki__bar"><i data-ki-fill></i><span class="sv-ki__cuts" aria-hidden="true"></span></div>
          <span class="sv-ki__num" data-ki-num>0</span>
        </div>
        <div class="sv-limit" role="progressbar" aria-label="Limit gauge" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0" data-ult>
          <span class="sv-limit__label">LIMIT</span>
          <div class="sv-limit__bar"><i data-ult-fill></i><span class="sv-limit__cuts" aria-hidden="true"></span></div>
          <span class="sv-limit__icon" data-ult-icon>${icon('ultimate', { size: 18 })}</span>
          <span class="sv-limit__state" data-ult-state>0 / 100</span>
        </div>
        <div class="sv-hud-side__actions" data-specials aria-label="Special move cooldowns"></div>
      </section>
    `;
  }

  private sideRefs(side: SideKey): SideRefs {
    const root = q<HTMLElement>(this.root, `.sv-hud-side[data-side="${side}"]`);
    const pips = q(root, '[data-pips]');
    pips.innerHTML = Array.from({ length: FIGHT.roundsToWin }, () => '<i></i>').join('');
    return {
      root,
      sigil: q(root, '[data-sigil]'),
      tag: q(root, '[data-tag]'),
      name: q(root, '[data-name]'),
      pips,
      hp: q(root, '[data-hp]'),
      hpFill: q(root, '[data-fill]'),
      hpTrail: q(root, '[data-trail]'),
      hpGlint: q(root, '[data-glint]'),
      ki: q(root, '[data-ki]'),
      kiFill: q(root, '[data-ki-fill]'),
      kiNum: q(root, '[data-ki-num]'),
      ult: q(root, '[data-ult]'),
      ultFill: q(root, '[data-ult-fill]'),
      ultIcon: q(root, '[data-ult-icon]'),
      ultState: q(root, '[data-ult-state]'),
      actions: q(root, '[data-specials]'),
      stateStamp: q(root, '[data-state]'),
      specials: [],
      combo: null as unknown as HTMLElement,
      comboHits: null as unknown as HTMLElement,
      comboDamage: null as unknown as HTMLElement,
      damage: null as unknown as HTMLElement,
      hpShown: 1,
      hpTrailValue: 1,
      hpTarget: 1,
      hurtPause: 0,
      lastHpInt: 100,
      lastMeterInt: 0,
      lastUltState: '',
      lastPips: -1,
      lastComboHits: -1,
      boundId: '',
    };
  }

  private buildSpecialSlots(side: SideRefs): void {
    side.actions.innerHTML = Array.from({ length: 4 }, (_, index) => {
      return `
        <div class="sv-special" data-index="${index}" role="img">
          <span class="sv-special__key">${['I', 'II', 'III', 'IV'][index]}</span>
          <span class="sv-special__icon">
            <span data-special-icon>${icon('ultimate', { size: 22 })}</span>
            <svg class="sv-special__ring" viewBox="0 0 44 44" aria-hidden="true">
              <circle class="sv-special__ring-track" cx="22" cy="22" r="19.5"/>
              <circle class="sv-special__ring-fill" data-ring cx="22" cy="22" r="19.5" pathLength="100" stroke-dasharray="100" stroke-dashoffset="100"/>
            </svg>
          </span>
          <span class="sv-special__cost" data-cost>0</span>
          <span class="sv-special__state" data-special-state>KI</span>
        </div>
      `;
    }).join('');
    side.specials = qa<HTMLElement>(side.actions, '.sv-special').map((root) => ({
      root,
      ring: q<SVGCircleElement>(root, '[data-ring]'),
      icon: q(root, '[data-special-icon]'),
      cost: q(root, '[data-cost]'),
      state: q(root, '[data-special-state]'),
      costValue: 0,
      total: 1,
      lastOffset: -1,
      lastState: '',
      lastName: '',
    }));
  }

  private configureSide(side: SideRefs, index: 0 | 1, def: FighterDefinition): void {
    if (side.boundId === def.id) return;
    side.boundId = def.id;
    const player = index + 1;
    side.root.style.setProperty('--fighter', def.theme.primary);
    side.root.style.setProperty('--fighter-soft', def.theme.secondary);
    side.root.style.setProperty('--fighter-glow', def.theme.glow);
    side.tag.textContent = `P${player} · ${def.title}`;
    side.name.textContent = def.name;
    side.sigil.innerHTML = icon(fighterSigil(def.id), { size: 44, className: 'sv-hud-side__sigil-svg' });
    const specials = def.specials
      .map((id) => def.moves.get(id))
      .filter((move): move is NonNullable<typeof move> => Boolean(move));
    for (let i = 0; i < side.specials.length; i++) {
      const ref = side.specials[i];
      const move = specials[i];
      if (!move) {
        ref.root.hidden = true;
        continue;
      }
      ref.root.hidden = false;
      ref.costValue = move.cost;
      ref.total = Math.max(1, move.cooldown);
      ref.cost.textContent = String(move.cost);
      ref.icon.innerHTML = icon(specialIcon(move.id), { size: 22 });
      ref.root.setAttribute('aria-label', `${move.name}. ${move.cost} KI.`);
      ref.lastName = move.name;
      ref.lastOffset = -1;
      ref.lastState = '';
    }
  }

  private syncSide(side: SideRefs, fighter: FighterSim): void {
    const target = fighter.healthRatio;
    if (target > side.hpTarget + 0.0001) {
      side.hpShown = target;
      side.hpTrailValue = target;
      side.hurtPause = 0;
    } else if (target < side.hpTarget - 0.0001) {
      side.hurtPause = 0.12;
      this.flashHurt(side);
    }
    side.hpTarget = target;

    const hpInt = Math.round(target * 100);
    if (hpInt !== side.lastHpInt) {
      side.hp.setAttribute('aria-valuenow', String(hpInt));
      side.lastHpInt = hpInt;
    }

    const meter = clamp01(fighter.meter / FIGHT.maxMeter);
    side.kiFill.style.transform = `scaleX(${r2(meter)})`;
    side.ultFill.style.transform = `scaleX(${r2(meter)})`;
    const meterInt = Math.round(fighter.meter);
    if (meterInt !== side.lastMeterInt) {
      side.kiNum.textContent = String(meterInt).padStart(2, '0');
      side.lastMeterInt = meterInt;
      side.ki.classList.toggle('is-full', meterInt >= FIGHT.maxMeter);
      side.ki.setAttribute('aria-valuenow', String(meterInt));
      side.ki.setAttribute('aria-label', `KI meter ${meterInt} of ${FIGHT.maxMeter}`);
      side.ult.setAttribute('aria-valuenow', String(meterInt));
    }
    const ultState =
      fighter.ultimateCooldown > 0
        ? `COOL ${Math.ceil(fighter.ultimateCooldown / 60)}s`
        : meterInt >= FIGHT.ultimateCost
          ? 'READY'
          : `${meterInt} / 100`;
    if (ultState !== side.lastUltState) {
      side.ultState.textContent = ultState;
      side.ult.classList.toggle('is-ready', ultState === 'READY');
      side.lastUltState = ultState;
    }

    const pips = fighter.roundsWon;
    if (pips !== side.lastPips) {
      side.lastPips = pips;
      qa<HTMLElement>(side.pips, 'i').forEach((pip, i) => pip.classList.toggle('is-win', i < pips));
      side.pips.setAttribute('aria-label', `${pips} of ${FIGHT.roundsToWin} rounds won`);
    }

    side.stateStamp.textContent = fighter.form?.name ?? (fighter.transformed ? 'LIMIT BREAK' : '');
    side.root.classList.toggle('is-transformed', fighter.transformed);
    side.root.classList.toggle('is-low', target <= 0.25);
    side.root.classList.toggle('is-ko', fighter.state === 'ko');

    const comboVisible = fighter.comboHits >= 2 && fighter.comboTimer > 0;
    side.combo.classList.toggle('is-live', comboVisible);
    side.combo.setAttribute('aria-hidden', comboVisible ? 'false' : 'true');
    if (comboVisible && fighter.comboHits !== side.lastComboHits) {
      side.lastComboHits = fighter.comboHits;
      side.comboHits.textContent = String(fighter.comboHits).padStart(2, '0');
      side.comboDamage.textContent = `${Math.round(fighter.comboDamage)} DMG`;
      side.combo.classList.remove('is-pop');
      void side.combo.offsetWidth;
      side.combo.classList.add('is-pop');
    } else if (!comboVisible) {
      side.lastComboHits = -1;
    }

    // Cooldowns are advanced by the smoothing loop so the SVG rings stay smooth.
    const info = fighter.cooldownInfo;
    for (let i = 0; i < side.specials.length; i++) {
      const ref = side.specials[i];
      const entry = info[i];
      if (!entry) continue;
      const ready = entry.remaining <= 0 && fighter.meter >= ref.costValue;
      const state = entry.remaining > 0 ? `${Math.ceil(entry.remaining / 60)}s` : ready ? 'RDY' : 'KI';
      if (state !== ref.lastState) {
        ref.lastState = state;
        ref.state.textContent = state;
        ref.root.classList.toggle('is-ready', ready);
        ref.root.classList.toggle('is-cooling', entry.remaining > 0);
        ref.root.classList.toggle('is-dry', entry.remaining <= 0 && !ready);
        if (ref.lastName) {
          ref.root.setAttribute(
            'aria-label',
            `${ref.lastName}. ${ref.costValue} KI. ${entry.remaining > 0 ? `${cooldownSeconds(entry.remaining)} cooldown` : ready ? 'Ready' : 'Not enough KI'}`,
          );
        }
      }
    }
  }

  /** Mutating class for a short damage flash; cheap and self-clearing. */
  private flashHurt(side: SideRefs): void {
    side.hp.classList.remove('is-hit');
    side.hpFill.classList.remove('is-hit');
    void side.hp.offsetWidth;
    side.hp.classList.add('is-hit');
    side.hpFill.classList.add('is-hit');
    window.setTimeout(() => {
      side.hp.classList.remove('is-hit');
      side.hpFill.classList.remove('is-hit');
    }, 220);
  }

  private damageCallout(side: SideKey, amount: number, critical: boolean): void {
    const target = this.sides[side === 'p1' ? 0 : 1];
    const value = q(target.damage, '[data-dmg-value]');
    value.textContent = String(Math.round(amount));
    target.damage.classList.toggle('is-critical', critical);
    target.damage.classList.remove('is-live');
    void target.damage.offsetWidth;
    target.damage.classList.add('is-live');
    window.clearTimeout(this.edgeTimer);
    this.edge.dataset.tone = side === 'p1' ? 'p1' : 'p2';
    this.edge.classList.remove('is-live');
    void this.edge.offsetWidth;
    this.edge.classList.add('is-live');
    this.edgeTimer = window.setTimeout(() => {
      this.edge.classList.remove('is-live');
      target.damage.classList.remove('is-live');
    }, 420);
  }

  private showCallout(kind: 'parry', text: string, sub: string, iconName: IconName): void {
    this.calloutIcon.innerHTML = icon(iconName, { size: 22 });
    this.calloutText.textContent = text;
    this.calloutSub.textContent = sub;
    this.callout.dataset.kind = kind;
    this.callout.classList.remove('is-live');
    void this.callout.offsetWidth;
    this.callout.classList.add('is-live');
    window.clearTimeout(this.calloutTimer);
    this.calloutTimer = window.setTimeout(() => this.callout.classList.remove('is-live'), 1000);
  }

  announce(options: AnnounceOptions): void {
    const { text, sub = '', tone = 'neutral', ticks = 90 } = options;
    window.clearTimeout(this.announceTimer);
    this.announceBox.dataset.tone = tone;
    this.announceText.setAttribute('aria-label', text);
    if (prefersReducedMotion()) {
      this.announceText.textContent = text;
    } else {
      this.announceText.innerHTML = Array.from(text)
        .map((char, index) => {
          const content = char === ' ' ? '&nbsp;' : esc(char);
          return `<span aria-hidden="true" style="--i:${index}">${content}</span>`;
        })
        .join('');
    }
    this.announceSub.textContent = sub;
    this.announceBox.classList.remove('is-live');
    void this.announceBox.offsetWidth;
    this.announceBox.classList.add('is-live');
    const duration = Math.min(3200, Math.max(950, Math.round((ticks / 60) * 1000)));
    this.announceTimer = window.setTimeout(() => this.announceBox.classList.remove('is-live'), duration);
  }

  private startLoop(): void {
    if (this.paused || this.raf || !this.shown) return;
    this.lastFrame = 0;
    this.raf = requestAnimationFrame(this.frame);
  }

  private stopLoop(): void {
    if (this.raf) cancelAnimationFrame(this.raf);
    this.raf = 0;
  }

  private readonly frame = (time: number): void => {
    this.raf = 0;
    if (!this.shown || !this.battle) return;
    const dt = this.lastFrame ? Math.min(0.05, Math.max(0, (time - this.lastFrame) / 1000)) : 1 / 60;
    this.lastFrame = time;
    let moving = false;
    let cooling = false;

    for (let i = 0; i < 2; i++) {
      const side = this.sides[i];
      const target = side.hpTarget;
      if (Math.abs(target - side.hpShown) > 0.0006) {
        // Bars ease quickly. The white trail follows on a slower spring so the
        // lost chunk stays readable for a beat.
        side.hpShown += (target - side.hpShown) * (1 - Math.exp(-dt * 13));
        moving = true;
      } else {
        side.hpShown = target;
      }
      if (side.hurtPause > 0) {
        side.hurtPause = Math.max(0, side.hurtPause - dt);
        moving = true;
      } else if (Math.abs(side.hpShown - side.hpTrailValue) > 0.0012) {
        side.hpTrailValue += (side.hpShown - side.hpTrailValue) * (1 - Math.exp(-dt * 3.8));
        moving = true;
      } else {
        side.hpTrailValue = side.hpShown;
      }

      const fill = r2(side.hpShown);
      const trail = r2(Math.max(side.hpShown, side.hpTrailValue));
      side.hpFill.style.transform = `scaleX(${fill})`;
      side.hpTrail.style.transform = `scaleX(${trail})`;

      const fighter = this.battle.fighters[i];
      if (fighter) {
        const info = fighter.cooldownInfo;
        for (let s = 0; s < side.specials.length; s++) {
          const ref = side.specials[s];
          const entry = info[s];
          if (!entry) continue;
          const progress = entry.remaining <= 0 ? 1 : 1 - entry.remaining / Math.max(1, entry.total);
          const offset = Math.round((1 - progress) * 1000) / 10;
          if (offset !== ref.lastOffset) {
            ref.lastOffset = offset;
            ref.ring.style.strokeDashoffset = String(offset);
          }
          if (entry.remaining > 0) cooling = true;
        }
      }
    }

    if (moving || cooling) {
      this.raf = requestAnimationFrame(this.frame);
    }
  };

  private clearBattle(): void {
    for (const unsub of this.battleUnsubs) unsub();
    this.battleUnsubs = [];
    this.battle = null;
    this.stopLoop();
    window.clearTimeout(this.announceTimer);
    this.announceBox.classList.remove('is-live');
    this.callout.classList.remove('is-live');
    this.edge.classList.remove('is-live');
    for (const side of this.sides) {
      side.combo.classList.remove('is-live');
      side.damage.classList.remove('is-live');
    }
  }
}
