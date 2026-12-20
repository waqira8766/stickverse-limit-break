import { BTN } from '../input/InputFrame';
import { clamp, clamp01 } from '../core/math';
import type { FighterState } from '../fighters/FighterSim';
import type { MoveDef } from '../combat/MoveTypes';

/**
 * Player-habit model.
 *
 * The CPU never reads the player's private inputs. It learns from observable
 * state transitions (blocking, jumping, attack starts/ends, wakeup actions) and
 * keeps exponentially weighted windows so adaptation is visible inside a
 * single round without becoming a perfect one-frame download of the player.
 *
 * Units:
 * - aggression / blockFrequency / whiffRate / stationaryRatio: 0..1 fractions
 * - jumpFrequency / attackFrequency / projectileFrequency: events per 100 ticks
 * - preferredRange: world units (fighter-center distance)
 * - parryTiming: average ticks the player guards before our attack becomes
 *   active; positive = early, negative = late
 * - reversalFrequency: 0..1, fraction of knockdown wakeups followed by an attack
 */

const ALPHA_AGGRESSION = 1 / 90;
const ALPHA_BLOCK = 1 / 120;
const ALPHA_CROUCH_BLOCK = 1 / 120;
const ALPHA_STATIONARY = 1 / 180;
const ALPHA_EVENT_RATE = 1 / 130;
const ALPHA_RANGE = 0.18;
const ALPHA_WHIFF = 0.16;
const ALPHA_PARRY_TIMING = 0.18;
const ALPHA_PARRY_RATE = 0.14;
const ALPHA_REVERSAL = 0.28;

export interface HabitObservation {
  tick: number;
  distance: number;
  selfHealth: number;
  selfState: FighterState;
  selfMoveId: string;
  selfMoveTick: number;
  selfMoveStartup: number;
  selfBlockstunTicks: number;
  selfParryCooldown: number;
  enemyX: number;
  enemyY: number;
  enemyVx: number;
  enemyVy: number;
  enemyFacing: 1 | -1;
  enemyHealth: number;
  enemyState: FighterState;
  enemyStateTicks: number;
  enemyMoveId: string;
  enemyMoveTick: number;
  enemyHeld: number;
  enemyParryCooldown: number;
  enemyCrouching: boolean;
  enemyGrounded: boolean;
  enemyAbility: string;
  enemyMoveKind: MoveDef['kind'] | '';
}

export interface FighterHabits {
  ticks: number;
  /** 0..1 how often the player advances or attacks. */
  aggression: number;
  /** 0..1 fraction of ticks spent guarding. */
  blockFrequency: number;
  /** Jumps per 100 ticks. */
  jumpFrequency: number;
  /** Preferred attack spacing in world units. */
  preferredRange: number;
  /** 0..1 share of melee/special attacks that whiffed. */
  whiffRate: number;
  /** Average guard lead in ticks (positive = guarded early). */
  parryTiming: number;
  /** 0..1 share of our attacks that were parried. */
  parryRate: number;
  /** Attack starts per 100 ticks. */
  attackFrequency: number;
  /** 0..1 share of block time spent in crouch guard. */
  crouchBlockRatio: number;
  /** 0..1 fraction of ticks standing still in neutral. */
  stationaryRatio: number;
  /** Projectile specials per 100 ticks. */
  projectileFrequency: number;
  /** 0..1 share of knockdown wakeups that became attacks. */
  reversalFrequency: number;
  /** 0..1 confidence based on observed ticks. */
  confidence: number;
}

interface EnemyAttackMemory {
  moveId: string;
  connected: boolean;
  projectile: boolean;
}

interface OurAttackMemory {
  moveId: string;
  startup: number;
  parried: boolean;
}

function isStruck(state: FighterState): boolean {
  return state === 'hitstun' || state === 'launched' || state === 'knockdown';
}

export class HabitTracker {
  private ticks = 0;
  private prev: HabitObservation | null = null;
  private enemyAttack: EnemyAttackMemory | null = null;
  private ourAttack: OurAttackMemory | null = null;
  private enemyKnockdownEndTick = -1;
  private pendingReversalCheckTick = -1;
  private reversalDetected = false;

  private aggression = 0.5;
  private block = 0.28;
  private crouchBlock = 0.45;
  private stationary = 0.3;
  private jumpRate = 0.004;
  private attackRate = 0.02;
  private projectileRate = 0.002;
  private range = 2.3;
  private whiff = 0.25;
  private parryTiming = 5;
  private parryRate = 0.08;
  private reversal = 0.08;

  observe(obs: HabitObservation): void {
    this.ticks++;
    const prev = this.prev;

    const advancing = obs.enemyVx * obs.enemyFacing > 0.5;
    const attacking = obs.enemyState === 'attack' || obs.enemyState === 'dash' || obs.enemyState === 'charge';
    const aggressiveNow = advancing || attacking ? 1 : 0;
    this.aggression += (aggressiveNow - this.aggression) * ALPHA_AGGRESSION;

    const blocking = obs.enemyState === 'block';
    this.block += ((blocking ? 1 : 0) - this.block) * ALPHA_BLOCK;
    if (blocking) {
      const crouching = obs.enemyCrouching || (obs.enemyHeld & BTN.Down) !== 0;
      this.crouchBlock += ((crouching ? 1 : 0) - this.crouchBlock) * ALPHA_CROUCH_BLOCK;
    }

    const stationary = (obs.enemyState === 'idle' || obs.enemyState === 'crouch') && Math.abs(obs.enemyVx) < 0.25;
    this.stationary += ((stationary ? 1 : 0) - this.stationary) * ALPHA_STATIONARY;

    const jumpStarted =
      Boolean(prev) &&
      prev!.enemyGrounded &&
      !obs.enemyGrounded &&
      obs.enemyState !== 'launched' &&
      obs.enemyState !== 'hitstun';
    this.jumpRate += ((jumpStarted ? 1 : 0) - this.jumpRate) * ALPHA_EVENT_RATE;

    const attackStarted =
      obs.enemyState === 'attack' &&
      (!prev || prev.enemyState !== 'attack' || prev.enemyMoveId !== obs.enemyMoveId);
    this.attackRate += ((attackStarted ? 1 : 0) - this.attackRate) * ALPHA_EVENT_RATE;

    const firedProjectile =
      attackStarted && (obs.enemyAbility === 'solar_lance' || obs.enemyAbility === 'void_pulse');
    this.projectileRate += ((firedProjectile ? 1 : 0) - this.projectileRate) * ALPHA_EVENT_RATE;

    if (attackStarted) {
      // A chain keeps the attacker in the attack state; close the previous
      // swing's whiff sample before opening the next one.
      if (this.enemyAttack && this.enemyAttack.moveId !== obs.enemyMoveId) {
        if (!this.enemyAttack.projectile) this.sampleWhiff(!this.enemyAttack.connected);
      }
      const projectile =
        obs.enemyAbility === 'solar_lance' || obs.enemyAbility === 'void_pulse';
      this.enemyAttack = { moveId: obs.enemyMoveId, connected: false, projectile };

      // Projectiles and ultimates say little about neutral spacing.
      const isNeutralAttack =
        obs.enemyMoveKind === 'normal' || (obs.enemyMoveKind === 'special' && obs.enemyAbility === '');
      if (isNeutralAttack) {
        this.range += (clamp(obs.distance, 0.5, 8) - this.range) * ALPHA_RANGE;
      }
    }

    if (this.enemyAttack && prev) {
      const healthDrop = obs.selfHealth < prev.selfHealth;
      const blockstunRise = obs.selfBlockstunTicks > prev.selfBlockstunTicks;
      const enteredStun = isStruck(obs.selfState) && !isStruck(prev.selfState);
      const weParried = obs.selfParryCooldown > prev.selfParryCooldown + 10;
      if (healthDrop || blockstunRise || enteredStun || weParried) {
        this.enemyAttack.connected = true;
      }
    }

    if (prev && prev.enemyState === 'attack' && obs.enemyState !== 'attack') {
      if (this.enemyAttack) {
        if (!this.enemyAttack.projectile) this.sampleWhiff(!this.enemyAttack.connected);
        this.enemyAttack = null;
      }
    }

    // --- Our attacks: guard timing and parry rate -------------------------
    const ourAttackStarted =
      obs.selfState === 'attack' &&
      (!prev || prev.selfState !== 'attack' || prev.selfMoveId !== obs.selfMoveId);
    const ourAttackEnded =
      this.ourAttack !== null &&
      (obs.selfState !== 'attack' || obs.selfMoveId !== this.ourAttack.moveId);

    if (ourAttackEnded && this.ourAttack) {
      this.parryRate += ((this.ourAttack.parried ? 1 : 0) - this.parryRate) * ALPHA_PARRY_RATE;
      this.ourAttack = null;
    }

    const enemyParried = prev !== null && obs.enemyParryCooldown > prev.enemyParryCooldown + 10;
    if (enemyParried && this.ourAttack) {
      this.ourAttack.parried = true;
      // A parry implies near-perfect defensive timing; nudge the habit toward
      // "tight" without discarding the observed guard-lead history.
      this.parryTiming += (1 - this.parryTiming) * (ALPHA_PARRY_TIMING * 0.5);
    }

    if (ourAttackStarted) {
      this.ourAttack = {
        moveId: obs.selfMoveId,
        startup: obs.selfMoveStartup,
        parried: false,
      };
    }

    if (this.ourAttack && prev && prev.enemyState !== 'block' && obs.enemyState === 'block') {
      const lead = this.ourAttack.startup - obs.selfMoveTick;
      this.parryTiming += (clamp(lead, -8, 20) - this.parryTiming) * ALPHA_PARRY_TIMING;
    }

    // --- Wakeup reversals -------------------------------------------------
    if (prev && prev.enemyState === 'knockdown' && obs.enemyState !== 'knockdown') {
      this.enemyKnockdownEndTick = this.ticks;
      this.pendingReversalCheckTick = this.ticks + 12;
      this.reversalDetected = false;
    }
    if (
      obs.enemyState === 'attack' &&
      this.enemyKnockdownEndTick >= 0 &&
      this.ticks - this.enemyKnockdownEndTick <= 12
    ) {
      this.reversalDetected = true;
    }
    if (this.pendingReversalCheckTick >= 0 && this.ticks >= this.pendingReversalCheckTick) {
      this.reversal += ((this.reversalDetected ? 1 : 0) - this.reversal) * ALPHA_REVERSAL;
      this.pendingReversalCheckTick = -1;
    }

    this.prev = obs;
  }

  private sampleWhiff(whiffed: boolean): void {
    this.whiff += ((whiffed ? 1 : 0) - this.whiff) * ALPHA_WHIFF;
  }

  /** Clear per-round transition memory while preserving learned rates. */
  beginRound(): void {
    this.prev = null;
    this.enemyAttack = null;
    this.ourAttack = null;
    this.enemyKnockdownEndTick = -1;
    this.pendingReversalCheckTick = -1;
    this.reversalDetected = false;
  }

  summary(): FighterHabits {
    return {
      ticks: this.ticks,
      aggression: clamp01(this.aggression),
      blockFrequency: clamp01(this.block),
      jumpFrequency: clamp(this.jumpRate * 100, 0, 20),
      preferredRange: clamp(this.range, 0.5, 8),
      whiffRate: clamp01(this.whiff),
      parryTiming: clamp(this.parryTiming, -8, 20),
      parryRate: clamp01(this.parryRate),
      attackFrequency: clamp(this.attackRate * 100, 0, 20),
      crouchBlockRatio: clamp01(this.crouchBlock),
      stationaryRatio: clamp01(this.stationary),
      projectileFrequency: clamp(this.projectileRate * 100, 0, 20),
      reversalFrequency: clamp01(this.reversal),
      confidence: clamp01(this.ticks / 240),
    };
  }

  reset(): void {
    this.ticks = 0;
    this.prev = null;
    this.enemyAttack = null;
    this.ourAttack = null;
    this.enemyKnockdownEndTick = -1;
    this.pendingReversalCheckTick = -1;
    this.reversalDetected = false;
    this.aggression = 0.5;
    this.block = 0.28;
    this.crouchBlock = 0.45;
    this.stationary = 0.3;
    this.jumpRate = 0.004;
    this.attackRate = 0.02;
    this.projectileRate = 0.002;
    this.range = 2.3;
    this.whiff = 0.25;
    this.parryTiming = 5;
    this.parryRate = 0.08;
    this.reversal = 0.08;
  }
}
