import { ARENA, FIGHT } from '../core/constants';
import { clamp } from '../core/math';
import type { EventBus } from '../core/Events';
import { Rng } from '../core/Rng';
import type { InputFrame } from '../input/InputFrame';
import { BTN } from '../input/InputFrame';
import { isBlocked, scaledDamage, testAttack } from './geometry';
import type { AttackWindow, HurtState, MoveDef } from './MoveTypes';
import { FighterSim, type FighterEvent } from '../fighters/FighterSim';
import type { FighterDefinition } from '../fighters/types';
import { AbilitySystem } from '../abilities/AbilitySystem';
import { CinematicDirector } from '../abilities/Cinematics';
import type { ExternalHitSpec, Projectile, SpaceZone } from '../abilities/types';
import { sphereCapsuleHit } from '../core/math';
import { hurtboxesFor } from './geometry';

export type BattlePhase = 'intro' | 'fight' | 'roundEnd' | 'matchEnd';

interface NormalizedHit {
  damage: number;
  hitstun: number;
  blockstun: number;
  hitstop: number;
  knockback: readonly [number, number, number];
  launch: boolean;
  hitLevel: AttackWindow['hitLevel'];
  impact: string;
  guardDamage: number;
  chip: number;
}

interface PendingHit {
  attackerIndex: 0 | 1;
  hit: NormalizedHit;
  point: { x: number; y: number; z: number };
  source: 'melee' | 'projectile' | 'zone' | 'cinematic';
  final?: boolean;
}

export interface BattleOptions {
  seed?: number | string;
  training?: boolean;
  cpuDifficulty?: 'rookie' | 'standard' | 'ace' | 'limit';
  formLevels?: [number, number];
  modifiers?: [Partial<import('../fighters/FighterSim').CombatModifiers>, Partial<import('../fighters/FighterSim').CombatModifiers>];
}

export class Battle {
  readonly eventBus: EventBus;
  readonly rng: Rng;
  readonly abilitySystem = new AbilitySystem();
  fighters: [FighterSim, FighterSim] = [] as unknown as [FighterSim, FighterSim];
  phase: BattlePhase = 'intro';
  round = 1;
  phaseTicks = 0;
  tick = 0;
  roundTimerTicks = FIGHT.roundSeconds * 60;
  hitstopTicks = 0;
  projectiles: Projectile[] = [];
  zones: SpaceZone[] = [];
  cinematic: CinematicDirector | null = null;
  winner: 0 | 1 | null = null;
  matchWinner: 0 | 1 | null = null;
  lastInputs: [InputFrame | null, InputFrame | null] = [null, null];
  options: BattleOptions;
  private shakeCounter = 0;

  constructor(eventBus: EventBus, options: BattleOptions = {}) {
    this.eventBus = eventBus;
    this.options = options;
    this.rng = new Rng(options.seed ?? 0x571c_ab1e);
  }

  startMatch(a: FighterDefinition, b: FighterDefinition, options: BattleOptions = {}): void {
    this.options = { ...this.options, ...options };
    this.fighters = [new FighterSim(a, 0), new FighterSim(b, 1)];
    this.fighters[0].resetForRound(-ARENA.startGap, 1, false);
    this.fighters[1].resetForRound(ARENA.startGap, -1, false);
    this.applyLoadout(0);
    this.applyLoadout(1);
    this.round = 1;
    this.phase = 'intro';
    this.phaseTicks = 0;
    this.tick = 0;
    this.roundTimerTicks = FIGHT.roundSeconds * 60;
    this.hitstopTicks = 0;
    this.projectiles = [];
    this.zones = [];
    this.cinematic = null;
    this.winner = null;
    this.matchWinner = null;
    this.eventBus.emit('roundStart', { round: 1 });
    this.eventBus.emit('announce', { text: 'ROUND 1', sub: 'LIMIT BREAK PROTOCOL', tone: 'neutral', ticks: 75 });
  }

  rematch(): void {
    if (!this.fighters[0]) return;
    this.startMatch(this.fighters[0].definition, this.fighters[1].definition, this.options);
  }

  get fightersReady(): boolean {
    return this.fighters.length === 2;
  }

  get roundTimeSeconds(): number {
    return Math.ceil(this.roundTimerTicks / 60);
  }

  get isFighting(): boolean {
    return this.phase === 'fight' && !this.cinematic;
  }

  get screenShakeScale(): number {
    return this.shakeCounter > 0 ? this.shakeCounter : 0;
  }

  /**
   * Advance one fixed 60 Hz tick.
   *
   * @param _isCpu Kept for API compatibility with older call sites; simulation must
   *   never branch on who produced an input (determinism rule in AGENTS.md), so the
   *   flag is intentionally unused and named `_` to make that explicit.
   */
  update(p1: InputFrame, p2: InputFrame, _isCpu = false): void {
    if (!this.fightersReady) return;
    this.tick++;
    this.lastInputs = [p1, p2];

    if (this.phase === 'intro') {
      this.phaseTicks++;
      this.fighters[0].observeInput(EMPTY);
      this.fighters[1].observeInput(EMPTY);
      this.fighters[0].simulate(this.fighters[1]);
      this.fighters[1].simulate(this.fighters[0]);
      this.drainFighterEvents();
      if (this.phaseTicks >= FIGHT.introTicks) this.beginFight();
      return;
    }

    if (this.cinematic) {
      this.cinematic.update(this);
      this.drainFighterEvents();
      return;
    }

    if (this.phase === 'roundEnd') {
      this.phaseTicks++;
      this.fighters[0].observeInput(EMPTY);
      this.fighters[1].observeInput(EMPTY);
      this.fighters[0].simulate(this.fighters[1]);
      this.fighters[1].simulate(this.fighters[0]);
      this.drainFighterEvents();
      if (this.phaseTicks >= FIGHT.roundEndTicks) this.nextRoundOrMatch();
      return;
    }

    if (this.phase === 'matchEnd') return;

    // Fight phase.
    this.fighters[0].observeInput(p1);
    this.fighters[1].observeInput(p2);

    if (this.hitstopTicks > 0) {
      this.fighters[0].cacheInputOnly(p1);
      this.fighters[1].cacheInputOnly(p2);
      this.hitstopTicks--;
      return;
    }

    for (let i = 0 as 0 | 1; i < 2; i = (i + 1) as 0 | 1) {
      const fighter = this.fighters[i];
      if (fighter.canUltimate && (fighter.bufferedPress & BTN.Ultimate) !== 0) {
        this.startUltimate(i);
        this.drainFighterEvents();
        return;
      }
    }

    this.fighters[0].simulate(this.fighters[1]);
    this.fighters[1].simulate(this.fighters[0]);

    this.abilitySystem.update(this, this.fighters[0], this.fighters[1]);
    this.abilitySystem.update(this, this.fighters[1], this.fighters[0]);
    this.drainFighterEvents();

    this.resolveMeleeHits();
    this.abilitySystem.updateProjectiles(this, 1);
    this.abilitySystem.updateZones(this, 1);
    this.separateFighters();

    if (this.roundTimerTicks > 0) this.roundTimerTicks--;
    this.checkRoundEnd();
    if (this.shakeCounter > 0) this.shakeCounter--;
  }

  private beginFight(): void {
    this.phase = 'fight';
    this.phaseTicks = 0;
    this.roundTimerTicks = FIGHT.roundSeconds * 60;
    this.fighters[0].state = 'idle';
    this.fighters[1].state = 'idle';
    this.fighters[0].stateTicks = 0;
    this.fighters[1].stateTicks = 0;
    this.eventBus.emit('roundStart', { round: this.round });
    this.eventBus.emit('announce', { text: 'FIGHT!', sub: '', tone: 'danger', ticks: 54 });
    this.eventBus.emit('sfx', { id: 'fight_call' });
  }

  private drainFighterEvents(): void {
    for (let i = 0 as 0 | 1; i < 2; i = (i + 1) as 0 | 1) {
      const fighter = this.fighters[i];
      const side = i === 0 ? 'left' : 'right';
      const events = fighter.drainEvents();
      for (const event of events) {
        this.eventBus.emit('fighterEvent', { side, type: event.type, moveId: event.moveId });
        this.handleFighterEvent(i, event);
      }
    }
  }

  private handleFighterEvent(index: 0 | 1, event: FighterEvent): void {
    const fighter = this.fighters[index];
    const color = fighter.definition.style.energy;
    const side = index === 0 ? 'left' : 'right';
    switch (event.type) {
      case 'jump':
        this.emitVfx('jump_puff', event.x, 0.04, event.z, { color, scale: 0.8, side });
        this.emitSfx('jump', 0.5);
        break;
      case 'doubleJump':
        this.emitVfx('jump_ring', event.x, event.y + 0.4, event.z, { color, scale: 0.9, side });
        this.afterimage(index, 2);
        this.emitSfx('jump_double', 0.6);
        break;
      case 'dash':
        this.emitVfx('dash_burst', event.x, 0.15, event.z, { color, scale: 0.8, side, dirX: event.facing });
        this.afterimage(index, 2);
        this.emitSfx('dash', 0.6);
        break;
      case 'airDash':
        this.emitVfx('air_dash', event.x, event.y + 0.8, event.z, { color, scale: 0.7, side, dirX: event.facing });
        this.afterimage(index, 2);
        this.emitSfx('dash_air', 0.55);
        break;
      case 'land':
        this.emitVfx('land_dust', event.x, 0.03, event.z, { color: '#c9bfa8', scale: 0.7, side });
        this.emitSfx('land', 0.4);
        break;
      case 'attackStart':
        this.emitSfx(event.moveId?.includes('hammer') ? 'swing_heavy' : 'swing', 0.45);
        break;
      case 'chain':
        this.emitSfx('swing', 0.45);
        break;
      case 'transformStart':
        this.eventBus.emit('transform', { side, fighterId: fighter.definition.id });
        this.eventBus.emit('announce', { text: fighter.definition.transformName, sub: fighter.definition.transformTag, tone: fighter.definition.id === 'ryujin' ? 'hero' : 'void', ticks: 90 });
        this.emitVfx('transform_burst', event.x, 1.0, event.z, { color, scale: 1.6, side });
        this.eventBus.emit('shake', { strength: 0.8, ticks: 25 });
        this.eventBus.emit('flash', { color, opacity: 0.55, ticks: 8 });
        this.eventBus.emit('speedlines', { strength: 0.7, ticks: 24 });
        this.emitSfx('transform', 1);
        break;
      case 'transformEnd':
        this.emitVfx('transform_ring', event.x, 1.0, event.z, { color, scale: 1.8, side });
        break;
      case 'chargeStart':
        this.emitSfx('charge_start', 0.5);
        break;
      case 'chargeTick':
        this.emitVfx('charge_wisp', event.x + (this.rng.next() - 0.5) * 0.7, 0.15 + this.rng.next() * 1.5, event.z, {
          color,
          scale: 0.4,
          side,
        });
        break;
      case 'blockStart':
        this.emitSfx('guard_up', 0.35);
        break;
      case 'guardBreak':
        this.eventBus.emit('announce', { text: 'GUARD BREAK', sub: '', tone: 'danger', ticks: 50 });
        this.eventBus.emit('shake', { strength: 0.8, ticks: 18 });
        this.emitSfx('guard_break', 1);
        this.emitVfx('guard_break', event.x, 1.1, event.z, { color: '#ffd86b', scale: 1.2, side });
        break;
      case 'invalid':
        this.emitSfx('denied', 0.25);
        break;
      case 'ko':
        this.emitVfx('ko_burst', event.x, 1.1, event.z, { color, scale: 1.6, side });
        this.eventBus.emit('shake', { strength: 1.2, ticks: 30 });
        this.eventBus.emit('slowmo', { scale: 0.25, ticks: 40 });
        break;
      case 'knockdown':
        this.emitVfx('ground_dust', event.x, 0.04, event.z, { color: '#d8cdb6', scale: 1, side });
        this.emitSfx('body_fall', 0.8);
        break;
      case 'wakeup':
        this.emitVfx('wakeup', event.x, 0.1, event.z, { color, scale: 0.7, side });
        break;
      default:
        break;
    }
  }

  private resolveMeleeHits(): void {
    const pending: PendingHit[] = [];
    for (let i = 0 as 0 | 1; i < 2; i = (i + 1) as 0 | 1) {
      const attacker = this.fighters[i];
      const defender = this.fighters[i === 0 ? 1 : 0];
      if (attacker.state !== 'attack' || !attacker.move) continue;
      if (defender.state === 'ko' || defender.state === 'cinematic') continue;
      for (const hit of attacker.move.hits) {
        if (attacker.usedHits.has(hit.id)) continue;
        if (attacker.moveTick < hit.start || attacker.moveTick > hit.end) continue;
        if (defender.invulnerable) continue;
        const point = testAttack(hit, attacker, this.hurtState(defender));
        if (!point) continue;
        attacker.usedHits.add(hit.id);
        if (defender.counterActive) {
          this.resolveCounter(i, defender, attacker);
          continue;
        }
        pending.push({
          attackerIndex: i,
          hit: this.normalizeMelee(hit, attacker.move),
          point: { x: point.pointX, y: point.pointY, z: point.pointZ },
          source: 'melee',
        });
      }
    }
    for (const hit of pending) this.resolveHit(hit);
    if (pending.length > 0) this.checkRoundEnd();
  }

  private normalizeMelee(hit: AttackWindow, move: MoveDef): NormalizedHit {
    return {
      damage: hit.damage,
      hitstun: hit.hitstun,
      blockstun: hit.blockstun,
      hitstop: hit.hitstop,
      knockback: hit.knockback,
      launch: hit.launch,
      hitLevel: hit.hitLevel,
      impact: hit.impact,
      guardDamage: hit.guardDamage ?? 8,
      chip: move.kind === 'special' ? FIGHT.chipRatio : 0,
    };
  }

  private hurtState(f: FighterSim): HurtState {
    return {
      x: f.x,
      y: f.y,
      z: f.z,
      crouching: f.crouching,
      airborne: !f.grounded,
      knockdown: f.state === 'knockdown',
    };
  }

  private resolveCounter(attackerIndex: 0 | 1, defender: FighterSim, attacker: FighterSim): void {
    defender.triggerCounter();
    attacker.parryStunned(38);
    attacker.health = Math.max(0, attacker.health - 52);
    const color = defender.definition.style.energy;
    this.eventBus.emit('parry', {
      attackerId: attacker.definition.id,
      defenderId: defender.definition.id,
      damage: 52,
      rawDamage: 0,
      point: { x: defender.x, y: 1.2, z: 0 },
      guard: false,
      parry: true,
      critical: true,
      combo: 0,
      impact: 'void',
      attackerSide: attackerIndex === 0 ? 'left' : 'right',
      facing: defender.facing,
    });
    this.emitVfx('counter_reflect', defender.x, 1.2, 0, { color, scale: 1.6, side: defender.index === 0 ? 'left' : 'right' });
    this.eventBus.emit('announce', { text: 'REPULSION', sub: 'SPACE REFLECTED', tone: 'void', ticks: 50 });
    this.addHitstop(12);
    this.shake(0.9, 20);
    this.emitSfx('counter', 1);
    if (attacker.health <= 0) attacker.enterKO();
    this.checkRoundEnd();
  }

  /** Shared damage pipeline for melee, projectiles, zones and cinematics. */
  private resolveHit(pending: PendingHit): void {
    const attacker = this.fighters[pending.attackerIndex];
    const defenderIndex = pending.attackerIndex === 0 ? 1 : 0;
    const defender = this.fighters[defenderIndex];
    if (defender.state === 'ko' || defender.state === 'cinematic') return;
    const hit = pending.hit;
    const side = pending.attackerIndex === 0 ? 'left' : 'right';

    // Parry interrupts before guard.
    if (defender.canParry && !defender.invulnerable && hit.hitLevel !== 'unblockable') {
      defender.parrySuccess();
      attacker.parryStunned(30);
      this.eventBus.emit('parry', {
        attackerId: attacker.definition.id,
        defenderId: defender.definition.id,
        damage: 0,
        rawDamage: hit.damage,
        point: pending.point,
        guard: false,
        parry: true,
        critical: true,
        combo: attacker.comboHits,
        impact: 'parry',
        attackerSide: side,
        facing: attacker.facing,
      });
      this.emitVfx('parry_flash', pending.point.x, pending.point.y, pending.point.z, {
        color: defender.definition.style.energy,
        scale: 1.3,
        side: defender.index === 0 ? 'left' : 'right',
      });
      this.eventBus.emit('announce', { text: 'PERFECT PARRY', sub: 'TURN STOLEN', tone: defender.definition.id === 'shiro' ? 'void' : 'hero', ticks: 55 });
      this.eventBus.emit('impactFrame', { strength: 0.55, invert: true });
      this.eventBus.emit('shake', { strength: 0.5, ticks: 12 });
      this.addHitstop(14);
      this.emitSfx('parry', 1);
      return;
    }

    const blockable = isBlocked(hit.hitLevel, defender.crouching);
    const blocking = defender.state === 'block' && blockable && defender.grounded;
    const attackerMove = attacker.move;
    const transformedMul = attacker.damageMultiplier * (attacker.move?.kind === 'special' || attacker.move?.kind === 'ultimate' ? attacker.modifiers.specialPowerMultiplier : 1);
    const counterHit = defender.state === 'attack' || defender.state === 'charge' || defender.state === 'dash';
    const criticalMul = counterHit ? 1.08 : 1;
    const damage = scaledDamage(
      hit.damage * criticalMul,
      attacker.comboHits,
      FIGHT.comboScaling,
      transformedMul,
    );
    const finalDamage = Math.max(1, Math.round(damage / defender.defenseMultiplier));

    if (blocking) {
      const chip = Math.max(0, Math.round((hit.damage * hit.chip) / defender.defenseMultiplier));
      if (chip > 0) defender.receiveDamage(chip);
      defender.guard = Math.max(0, defender.guard - (hit.guardDamage ?? 8) * (defender.transformed ? 0.8 : 1));
      defender.applyBlockPush({ x: attacker.facing * 1.2, z: 0 }, hit.blockstun);
      defender.gainMeter(FIGHT.meterOnBlock);
      attacker.gainMeter(FIGHT.meterOnBlock * 0.6);
      if (defender.guard <= 0) {
        defender.breakGuard();
        this.eventBus.emit('shake', { strength: 0.8, ticks: 18 });
      }
      this.eventBus.emit('block', {
        attackerId: attacker.definition.id,
        defenderId: defender.definition.id,
        damage: chip,
        rawDamage: damage,
        point: pending.point,
        guard: true,
        parry: false,
        critical: false,
        combo: attacker.comboHits,
        impact: hit.impact,
        attackerSide: side,
        facing: attacker.facing,
      });
      this.emitVfx('block_spark', pending.point.x, pending.point.y, pending.point.z, {
        color: defender.definition.style.energy,
        scale: 0.8,
        side: defender.index === 0 ? 'left' : 'right',
      });
      this.addHitstop(Math.max(2, Math.round(hit.hitstop * 0.55)));
      this.emitSfx('block', 0.7);
      this.checkRoundEnd();
      return;
    }

    const kb: [number, number, number] = [
      hit.knockback[0] * attacker.facing,
      hit.knockback[1],
      hit.knockback[2],
    ];
    defender.receiveDamage(finalDamage);
    defender.setHitstun(hit.hitstun + (counterHit ? 4 : 0), { x: kb[0], y: kb[1], z: kb[2] }, hit.launch);
    attacker.addCombo(damage);
    attacker.comboTimer = hit.hitstun + 24;
    attacker.gainMeter(FIGHT.meterOnHit + Math.min(8, damage * 0.015));
    defender.gainMeter(FIGHT.meterOnTakeHit * 0.5);

    this.eventBus.emit('hit', {
      attackerId: attacker.definition.id,
      defenderId: defender.definition.id,
      damage,
      rawDamage: hit.damage,
      point: pending.point,
      guard: false,
      parry: false,
      critical: counterHit,
      combo: attacker.comboHits,
      impact: hit.impact,
      attackerSide: side,
      facing: attacker.facing,
    });
    this.eventBus.emit('combo', { side, hits: attacker.comboHits, damage: attacker.comboDamage });
    this.emitVfx(counterHit ? 'counter_hit' : 'hit_spark', pending.point.x, pending.point.y, pending.point.z, {
      color: counterHit ? '#fff3c4' : attacker.definition.style.energy,
      scale: clamp(damage / 42, 0.7, 1.6),
      side,
      dirX: attacker.facing,
      intensity: clamp(damage / 70, 0.4, 1.4),
    });
    this.emitSfx(hit.impact === 'heavy' || hit.impact === 'slam' ? 'hit_heavy' : hit.impact === 'energy' ? 'hit_energy' : 'hit_light', 0.85);
    const stopping = hit.hitstop + (counterHit ? 3 : 0);
    this.addHitstop(stopping);
    this.shake(clamp(damage / 90, 0.15, 1.3), Math.round(stopping * 2.5));
    if (damage > 55 || hit.impact === 'heavy' || hit.impact === 'slam') {
      this.eventBus.emit('impactFrame', { strength: clamp(damage / 100, 0.2, 0.8), invert: false });
      this.eventBus.emit('speedlines', { strength: clamp(damage / 100, 0.2, 0.8), ticks: 8 });
    }
    if (attackerMove?.kind === 'special' || hit.impact === 'energy' || hit.impact === 'void') {
      this.eventBus.emit('flash', { color: attacker.definition.style.energy, opacity: 0.18, ticks: 3 });
    }

    if (attacker.comboHits >= 4) {
      this.eventBus.emit('toast', { text: `${attacker.comboHits} HIT` });
    }
    this.checkRoundEnd();
  }

  private checkRoundEnd(): void {
    if (this.phase !== 'fight' || this.cinematic) return;
    const [a, b] = this.fighters;
    if (a.health <= 0 && b.health <= 0) {
      this.endRound(null, 'double-ko');
    } else if (a.health <= 0) {
      this.endRound(1, 'ko');
    } else if (b.health <= 0) {
      this.endRound(0, 'ko');
    } else if (this.roundTimerTicks <= 0) {
      if (a.healthRatio === b.healthRatio) this.endRound(null, 'timeout');
      else this.endRound(a.healthRatio > b.healthRatio ? 0 : 1, 'timeout');
    }
  }

  private endRound(winner: 0 | 1 | null, reason: 'ko' | 'timeout' | 'double-ko'): void {
    if (this.phase !== 'fight') return;
    this.phase = 'roundEnd';
    this.phaseTicks = 0;
    this.winner = winner;
    if (winner !== null) {
      this.fighters[winner].roundsWon++;
      if (reason === 'ko') {
        this.fighters[winner].enterWin();
      }
    }
    this.projectiles = [];
    this.zones = [];
    // A KO can land while a fighter is mid-wind-up. Settle the queued form now so
    // the death pose and the round-end HUD agree; FighterSim.enterKO applies it.
    if (this.fighters[0].state === 'ko') this.fighters[0].enterKO();
    if (this.fighters[1].state === 'ko') this.fighters[1].enterKO();
    this.eventBus.emit('roundEnd', { winner, reason, round: this.round });
    this.eventBus.emit('slowmo', { scale: 0.2, ticks: 50 });
    this.eventBus.emit('shake', { strength: reason === 'ko' ? 1.25 : 0.5, ticks: 30 });
    this.eventBus.emit('letterbox', { amount: 0.65, ticks: 80 });
    if (reason === 'ko') {
      this.eventBus.emit('announce', { text: 'K.O.', sub: winner === null ? 'DOUBLE DOWN' : `${this.fighters[winner].definition.name} STANDS`, tone: 'danger', ticks: 120 });
      this.emitSfx('ko_call', 1.2);
    } else if (reason === 'double-ko') {
      this.eventBus.emit('announce', { text: 'DOUBLE K.O.', sub: 'NEITHER FIST YIELDS', tone: 'danger', ticks: 120 });
    } else {
      this.eventBus.emit('announce', { text: 'TIME', sub: winner === null ? 'DRAW' : `${this.fighters[winner].definition.name} LEADS`, tone: 'neutral', ticks: 120 });
    }
    if (winner !== null && winner !== undefined) {
      this.fighters[winner].enterWin();
      const loser = winner === 0 ? 1 : 0;
      if (this.fighters[loser].state !== 'ko') this.fighters[loser].state = 'idle';
    }
  }

  private nextRoundOrMatch(): void {
    const [a, b] = this.fighters;
    const decided = a.roundsWon >= FIGHT.roundsToWin || b.roundsWon >= FIGHT.roundsToWin;
    const exhausted = this.round >= FIGHT.maxRounds;
    if (decided || exhausted) {
      this.phase = 'matchEnd';
      this.matchWinner = a.roundsWon > b.roundsWon ? 0 : b.roundsWon > a.roundsWon ? 1 : null;
      if (this.matchWinner !== null) this.fighters[this.matchWinner].enterWin();
      this.eventBus.emit('matchEnd', { winner: this.matchWinner });
      this.eventBus.emit('letterbox', { amount: 0.4, ticks: 60 });
      this.eventBus.emit('announce', {
        text: this.matchWinner === null ? 'DRAW' : `${this.fighters[this.matchWinner].definition.name} WINS`,
        sub: this.matchWinner === null ? 'THE SKY HOLDS ITS BREATH' : 'LIMIT BREAK COMPLETE',
        tone: 'hero',
        ticks: 180,
      });
      return;
    }
    this.round++;
    this.phase = 'intro';
    this.phaseTicks = 0;
    this.roundTimerTicks = FIGHT.roundSeconds * 60;
    this.hitstopTicks = 0;
    this.projectiles = [];
    this.zones = [];
    this.cinematic = null;
    a.resetForRound(-ARENA.startGap, 1, true);
    b.resetForRound(ARENA.startGap, -1, true);
    this.applyLoadout(0);
    this.applyLoadout(1);
    this.eventBus.emit('announce', { text: `ROUND ${this.round}`, sub: 'FIGHT BACK', tone: 'neutral', ticks: 75 });
    this.eventBus.emit('roundStart', { round: this.round });
  }

  /**
   * Re-applies unlock gating and loadout modifiers after a reset. Form availability
   * is challenge data, not combat state, so it must never differ between `startMatch`
   * and `nextRoundOrMatch` (a missing re-apply would silently lock forms mid-match).
   */
  private applyLoadout(index: 0 | 1): void {
    const fighter = this.fighters[index];
    fighter.setAvailableForms(this.options.formLevels?.[index] ?? (fighter.definition.forms?.length ?? 0));
    fighter.setModifiers(this.options.modifiers?.[index] ?? {});
  }

  private separateFighters(): void {
    const [a, b] = this.fighters;
    if (a.state === 'ko' || b.state === 'ko') return;
    if (Math.abs(a.y - b.y) > 2.2) return;
    // 2.5D pushbox: resolve overlap on the screen axis only. Resolving along
    // depth made every close exchange ratchet both fighters into separate z
    // lanes, after which all melee whiffed. Depth stays cosmetic knockback.
    const minGap = 0.56 * 2;
    const dx = b.x - a.x;
    const gap = Math.abs(dx);
    if (gap >= minGap) return;
    const dir = gap < 0.0001 ? (a.facing >= 0 ? 1 : -1) : Math.sign(dx);
    const overlap = minGap - gap;
    a.x = clamp(a.x - dir * overlap * 0.5, ARENA.minX, ARENA.maxX);
    b.x = clamp(b.x + dir * overlap * 0.5, ARENA.minX, ARENA.maxX);
  }

  private startUltimate(index: 0 | 1): void {
    const fighter = this.fighters[index];
    if (!fighter.canUltimate) return;
    fighter.consume(BTN.Ultimate);
    this.cinematic = new CinematicDirector(index, fighter.definition);
    this.cinematic.begin(this);
    this.projectiles = [];
    this.zones = [];
  }

  finishCinematic(attackerIndex: 0 | 1, defenderIndex: 0 | 1): void {
    const attacker = this.fighters[attackerIndex];
    const defender = this.fighters[defenderIndex];
    this.cinematic = null;
    attacker.endCinematic();
    attacker.state = 'idle';
    attacker.stateTicks = 0;
    attacker.y = 0;
    defender.state = defender.health <= 0 ? 'ko' : 'launched';
    defender.hitstunTicks = 70;
    defender.vy = Math.max(defender.vy, 5.5);
    defender.vx = attacker.facing * 6;
    defender.stateTicks = 0;
    this.eventBus.emit('letterbox', { amount: 0, ticks: 40 });
    if (defender.health <= 0) {
      defender.enterKO();
      this.endRound(attackerIndex, 'ko');
    } else {
      this.phase = 'fight';
      this.phaseTicks = 0;
      this.roundTimerTicks = Math.max(this.roundTimerTicks, 30);
    }
  }

  /** Called by AbilitySystem for projectiles and zones. */
  applyExternalHit(
    attackerIndex: 0 | 1,
    spec: ExternalHitSpec,
    x: number,
    y: number,
    z: number,
    radius: number,
    cinematic = false,
  ): void {
    const defender = this.fighters[attackerIndex === 0 ? 1 : 0];
    if (defender.state === 'ko' || defender.state === 'cinematic') return;
    const inRange = this.sphereTouchesFighter(x, y, z, radius, defender);
    if (!inRange && !cinematic) return;
    const point = { x, y, z };
    this.resolveHit({
      attackerIndex,
      hit: {
        damage: spec.damage,
        hitstun: spec.hitstun,
        blockstun: spec.blockstun,
        hitstop: spec.hitstop,
        knockback: spec.knockback,
        launch: spec.launch,
        hitLevel: spec.hitLevel,
        impact: spec.impact,
        guardDamage: spec.guardDamage ?? 10,
        chip: spec.chip ?? 0.12,
      },
      point,
      source: 'projectile',
    });
  }

  projectileHits(projectile: Projectile, target: FighterSim): boolean {
    return this.sphereTouchesFighter(projectile.x, projectile.y, projectile.z, projectile.radius, target);
  }

  private sphereTouchesFighter(x: number, y: number, z: number, radius: number, fighter: FighterSim): boolean {
    for (const box of hurtboxesFor(this.hurtState(fighter))) {
      if (sphereCapsuleHit(x, y, z, radius, box.x, box.y, box.z, box.halfHeight, box.radius)) return true;
    }
    return false;
  }

  spawnProjectile(projectile: Projectile): void {
    this.projectiles.push(projectile);
    this.eventBus.emit('vfx', {
      kind: projectile.kind === 'solar_lance' ? 'projectile_spawn' : 'void_projectile_spawn',
      x: projectile.x,
      y: projectile.y,
      z: projectile.z,
      color: projectile.color,
      scale: 1,
      side: projectile.owner === 0 ? 'left' : 'right',
    });
  }

  spawnZone(zone: SpaceZone): void {
    this.zones.push(zone);
  }

  teleportFighter(index: 0 | 1, x: number, facing: 1 | -1, behind = false): void {
    const fighter = this.fighters[index];
    const oldX = fighter.x;
    fighter.x = clamp(x, ARENA.minX, ARENA.maxX);
    fighter.prevX = oldX;
    fighter.facing = facing;
    fighter.vx = 0;
    this.emitVfx(behind ? 'behind_teleport' : 'teleport_streak', fighter.x, 1.1, 0, {
      color: fighter.definition.style.energy,
      scale: 1,
      side: index === 0 ? 'left' : 'right',
    });
  }

  afterimage(index: 0 | 1, count: number): void {
    const fighter = this.fighters[index];
    this.eventBus.emit('vfx', {
      kind: 'afterimage',
      x: fighter.x,
      y: fighter.y,
      z: fighter.z,
      color: fighter.definition.style.energy,
      scale: count,
      side: index === 0 ? 'left' : 'right',
    });
  }

  emitVfx(kind: string, x: number, y: number, z: number, opts: Partial<{ color: string; scale: number; side: 'left' | 'right'; dirX: number; dirY: number; dirZ: number; intensity: number }> = {}): void {
    this.eventBus.emit('vfx', {
      kind,
      x,
      y,
      z,
      color: opts.color,
      scale: opts.scale,
      side: opts.side,
      dirX: opts.dirX,
      dirY: opts.dirY,
      dirZ: opts.dirZ,
      intensity: opts.intensity,
    });
  }

  emitSfx(id: string, volume = 0.7, pitch = 1): void {
    this.eventBus.emit('sfx', { id, volume, pitch });
  }

  shake(strength: number, ticks: number): void {
    this.eventBus.emit('shake', { strength, ticks });
    this.shakeCounter = Math.max(this.shakeCounter, strength);
  }

  addHitstop(ticks: number): void {
    this.hitstopTicks = Math.max(this.hitstopTicks, Math.round(ticks));
    this.eventBus.emit('hitstop', { ticks });
  }

  get debug(): { tick: number; phase: BattlePhase; round: number } {
    return { tick: this.tick, phase: this.phase, round: this.round };
  }

  setMeter(index: 0 | 1, value: number): void {
    this.fighters[index].meter = clamp(value, 0, 100);
  }

  forceUltimate(index: 0 | 1): void {
    if (this.cinematic || this.phase !== 'fight') return;
    this.fighters[index].meter = 100;
    this.fighters[index].ultimateCooldown = 0;
    this.startUltimate(index);
  }

  forceWin(index: 0 | 1): void {
    const loser = index === 0 ? 1 : 0;
    this.fighters[loser].health = 0;
    this.fighters[loser].enterKO();
    this.endRound(index, 'ko');
  }
}

const EMPTY: InputFrame = { held: 0, pressed: 0, dirX: 0, dirY: 0 };
