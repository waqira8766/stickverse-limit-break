import { ARENA, FIGHT, PHYSICS } from '../core/constants';
import { clamp, clamp01 } from '../core/math';
import { Rng } from '../core/Rng';
import type { Battle } from '../combat/Battle';
import type { HurtState, MoveDef } from '../combat/MoveTypes';
import { testAttack } from '../combat/geometry';
import type { FighterSim, FighterState } from '../fighters/FighterSim';
import type { InputSource, RawInput } from '../input/InputFrame';
import { BTN } from '../input/InputFrame';
import { getMoveBook, type MoveBook, type MoveFacts } from './MoveKnowledge';
import { HabitTracker, type FighterHabits, type HabitObservation } from './Tracking';
import { SteeringIntent } from './Spatial';

/**
 * Adaptive CPU controller.
 *
 * Design contract:
 * - Reads Battle/FighterSim public state only; never mutates combat state.
 * - Emits the same BTN bitmask as a human through RawInput. The caller feeds it
 *   through InputManager, which derives the one-tick `pressed` edges.
 * - All timing is integer simulation ticks. The only randomness is a seeded
 *   Rng owned by this instance; Math.random, Date and performance.now are never
 *   used here.
 * - Reaction delay is modelled with a ring buffer of observations. Decisions
 *   use an older enemy snapshot (plus current self state), so the CPU cannot
 *   react to a jump or a whiff on its first frame.
 */

export type AIDifficulty = 'rookie' | 'standard' | 'ace' | 'limit';

export interface AIProfile {
  readonly label: string;
  /** Ticks of delayed enemy observation. 60 ticks = 1 second. */
  readonly reactionTicks: number;
  /** Additional seeded +/- jitter applied to the reaction delay. */
  readonly reactionJitter: number;
  /** Probability of an execution/decision blunder per choice. */
  readonly mistakeRate: number;
  readonly parryChance: number;
  readonly blockChance: number;
  readonly antiAirChance: number;
  readonly whiffPunishChance: number;
  readonly comboChance: number;
  readonly specialChance: number;
  readonly projectileChance: number;
  readonly chargeChance: number;
  readonly transformChance: number;
  readonly ultimateChance: number;
  readonly aggression: number;
  readonly defensiveBias: number;
  /** How strongly learned habits bend the base profile (0..1). */
  readonly adaptation: number;
  /** Probability of a deliberate wakeup reversal / disciplined wakeup. */
  readonly wakeupDiscipline: number;
}

export const DIFFICULTY_PROFILES: Readonly<Record<AIDifficulty, AIProfile>> = {
  rookie: {
    label: 'Rookie',
    reactionTicks: 28,
    reactionJitter: 7,
    mistakeRate: 0.2,
    parryChance: 0.08,
    blockChance: 0.5,
    antiAirChance: 0.38,
    whiffPunishChance: 0.34,
    comboChance: 0.48,
    specialChance: 0.2,
    projectileChance: 0.3,
    chargeChance: 0.3,
    transformChance: 0.3,
    ultimateChance: 0.45,
    aggression: 0.42,
    defensiveBias: 0.35,
    adaptation: 0.5,
    wakeupDiscipline: 0.3,
  },
  standard: {
    label: 'Standard',
    reactionTicks: 19,
    reactionJitter: 5,
    mistakeRate: 0.1,
    parryChance: 0.26,
    blockChance: 0.68,
    antiAirChance: 0.62,
    whiffPunishChance: 0.58,
    comboChance: 0.72,
    specialChance: 0.38,
    projectileChance: 0.48,
    chargeChance: 0.55,
    transformChance: 0.65,
    ultimateChance: 0.75,
    aggression: 0.58,
    defensiveBias: 0.55,
    adaptation: 0.7,
    wakeupDiscipline: 0.62,
  },
  ace: {
    label: 'Ace',
    reactionTicks: 11,
    reactionJitter: 3,
    mistakeRate: 0.04,
    parryChance: 0.52,
    blockChance: 0.84,
    antiAirChance: 0.84,
    whiffPunishChance: 0.82,
    comboChance: 0.9,
    specialChance: 0.55,
    projectileChance: 0.62,
    chargeChance: 0.78,
    transformChance: 0.85,
    ultimateChance: 0.92,
    aggression: 0.72,
    defensiveBias: 0.75,
    adaptation: 0.85,
    wakeupDiscipline: 0.84,
  },
  limit: {
    label: 'Limit',
    reactionTicks: 7,
    reactionJitter: 2,
    mistakeRate: 0.012,
    parryChance: 0.74,
    blockChance: 0.94,
    antiAirChance: 0.96,
    whiffPunishChance: 0.95,
    comboChance: 0.98,
    specialChance: 0.7,
    projectileChance: 0.78,
    chargeChance: 0.92,
    transformChance: 0.97,
    ultimateChance: 0.99,
    aggression: 0.86,
    defensiveBias: 0.9,
    adaptation: 0.95,
    wakeupDiscipline: 0.95,
  },
};

const NEUTRAL = (): RawInput => ({ held: 0, latch: 0, dirX: 0, dirY: 0 });
const WAKEUP_TICKS = 44;
const ACTION_BITS =
  BTN.Up |
  BTN.Light |
  BTN.Heavy |
  BTN.Special1 |
  BTN.Special2 |
  BTN.Special3 |
  BTN.Special4 |
  BTN.Block |
  BTN.Dash |
  BTN.Charge |
  BTN.Ultimate |
  BTN.Transform;

// ---------------------------------------------------------------------------
// Read-only combat views
// ---------------------------------------------------------------------------

interface FighterView {
  readonly index: 0 | 1;
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly vx: number;
  readonly vy: number;
  readonly vz: number;
  readonly facing: 1 | -1;
  readonly state: FighterState;
  readonly health: number;
  readonly healthRatio: number;
  readonly meter: number;
  readonly guard: number;
  readonly grounded: boolean;
  readonly airborne: boolean;
  readonly crouching: boolean;
  readonly blocking: boolean;
  readonly fullyActionable: boolean;
  readonly transformed: boolean;
  readonly moveId: string;
  readonly moveTick: number;
  readonly moveStartup: number;
  readonly moveKind: MoveDef['kind'] | '';
  readonly moveAbility: string;
  readonly moveDuration: number;
  readonly stateTicks: number;
  readonly hitstunTicks: number;
  readonly blockstunTicks: number;
  readonly blockTicks: number;
  readonly parryCooldown: number;
  readonly invulnTicks: number;
  readonly invulnerable: boolean;
  readonly canParry: boolean;
  readonly canUltimate: boolean;
  readonly canTransform: boolean;
  readonly dashCooldown: number;
  readonly airJumpUsed: boolean;
  readonly airDashUsed: boolean;
  readonly comboHits: number;
  readonly held: number;
  readonly ultimateCooldown: number;
  readonly roundsWon: number;
  readonly runSpeed: number;
  readonly airSpeed: number;
  readonly cooldowns: ReadonlyMap<string, number>;
}

interface ProjectileView {
  readonly id: number;
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly vx: number;
  readonly radius: number;
  readonly life: number;
}

interface ZoneView {
  readonly id: number;
  readonly x: number;
  readonly y: number;
  readonly radius: number;
  readonly age: number;
  readonly delay: number;
}

interface Snapshot {
  readonly tick: number;
  readonly self: FighterView;
  readonly enemy: FighterView;
  readonly distance: number;
  readonly projectiles: readonly ProjectileView[];
  readonly zones: readonly ZoneView[];
}

function viewOf(fighter: FighterSim): FighterView {
  const book = getMoveBook(fighter.definition);
  const move = fighter.move;
  const moveFacts = move ? book.byId.get(move.id) : undefined;
  return {
    index: fighter.index,
    x: fighter.x,
    y: fighter.y,
    z: fighter.z,
    vx: fighter.vx,
    vy: fighter.vy,
    vz: fighter.vz,
    facing: fighter.facing,
    state: fighter.state,
    health: fighter.health,
    healthRatio: fighter.healthRatio,
    meter: fighter.meter,
    guard: fighter.guard,
    grounded: fighter.grounded,
    airborne: fighter.airborne,
    crouching: fighter.crouching,
    blocking: fighter.inBlockState,
    fullyActionable: fighter.fullyActionable,
    transformed: fighter.transformed,
    moveId: move?.id ?? '',
    moveTick: fighter.moveTick,
    moveStartup: moveFacts?.startup ?? 0,
    moveKind: move?.kind ?? '',
    moveAbility: move?.ability ?? '',
    moveDuration: move?.duration ?? 0,
    stateTicks: fighter.stateTicks,
    hitstunTicks: fighter.hitstunTicks,
    blockstunTicks: fighter.blockstunTicks,
    blockTicks: fighter.blockTicks,
    parryCooldown: fighter.parryCooldown,
    invulnTicks: fighter.invulnTicks,
    invulnerable: fighter.invulnerable,
    canParry: fighter.canParry,
    canUltimate: fighter.canUltimate,
    canTransform: fighter.canTransform,
    dashCooldown: fighter.dashCooldownTicks,
    airJumpUsed: fighter.airJumpUsed,
    airDashUsed: fighter.airDashUsed,
    comboHits: fighter.comboHits,
    held: fighter.held,
    ultimateCooldown: fighter.ultimateCooldown,
    roundsWon: fighter.roundsWon,
    runSpeed: fighter.stats.runSpeed,
    airSpeed: fighter.stats.airSpeed,
    cooldowns: fighter.cooldowns,
  };
}

// ---------------------------------------------------------------------------
// Plans
// ---------------------------------------------------------------------------

type PlanKind =
  | 'neutral'
  | 'spacing'
  | 'approach'
  | 'retreat'
  | 'bait'
  | 'block'
  | 'attack'
  | 'special'
  | 'dashIn'
  | 'dashOut'
  | 'jumpIn'
  | 'charge'
  | 'transform'
  | 'ultimate'
  | 'escape'
  | 'guardDrop';

interface Plan {
  kind: PlanKind;
  createdTick: number;
  /** Tick at which the initial press may fire. */
  pressAt: number;
  expiresTick: number;
  /** Movement intent relative to facing: +1 forward, -1 away, 0 hold. */
  relDir: -1 | 0 | 1;
  /** Buttons held for the duration (Block, Charge, crouch Down, forward drift). */
  hold: number;
  initialPress: number;
  initialFired: boolean;
  moveId: string;
  comboStartHits: number;
  continueCombo: boolean;
  connected: boolean;
  blocked: boolean;
  guard: 'stand' | 'crouch';
  parryAttempt: boolean;
  lastChainedFrom: string;
  jumpAttackFired: boolean;
  dashAttackFired: boolean;
  note: string;
}

interface DefenseRoll {
  block: boolean;
  parry: boolean;
  mistake: boolean;
}

type ThreatKind = 'none' | 'melee' | 'projectile' | 'zone';

interface Threat {
  readonly kind: ThreatKind;
  readonly eta: number;
  readonly guard: 'stand' | 'crouch';
  readonly key: string;
  readonly damage: number;
  readonly launch: boolean;
}

const NO_THREAT: Threat = { kind: 'none', eta: Number.POSITIVE_INFINITY, guard: 'stand', key: '', damage: 0, launch: false };

function makePlan(kind: PlanKind, now: number, overrides: Partial<Plan> = {}): Plan {
  return {
    kind,
    createdTick: now,
    pressAt: now,
    expiresTick: now + 12,
    relDir: 0,
    hold: 0,
    initialPress: 0,
    initialFired: false,
    moveId: '',
    comboStartHits: 0,
    continueCombo: false,
    connected: false,
    blocked: false,
    guard: 'stand',
    parryAttempt: false,
    lastChainedFrom: '',
    jumpAttackFired: false,
    dashAttackFired: false,
    note: '',
    ...overrides,
  };
}

function isLockedState(state: FighterState): boolean {
  return (
    state === 'hitstun' ||
    state === 'launched' ||
    state === 'transform' ||
    state === 'cinematic' ||
    state === 'ko' ||
    state === 'intro' ||
    state === 'win'
  );
}

// ---------------------------------------------------------------------------
// AdaptiveAI
// ---------------------------------------------------------------------------

export class AdaptiveAI {
  readonly side: 0 | 1;
  readonly difficulty: AIDifficulty;
  readonly profile: AIProfile;

  private readonly rng: Rng;
  private readonly tracker = new HabitTracker();
  private readonly spatial = new SteeringIntent();
  private history: Snapshot[] = [];
  private plan: Plan | null = null;
  private lastRaw: RawInput = NEUTRAL();
  private deferredPress = 0;
  private lastWorldTick = -1;
  private lastRound = -1;
  private lastSelf: FighterSim | null = null;
  private habitCache: FighterHabits;
  private reactionOffset = 0;
  private nextReactionRoll = 0;
  private nextThinkTick = 0;
  private ultimateReadyTick = -1;
  private ultimateWaitTarget = 40;
  private lastTransformAttempt = -999;
  private lastSpecialTick = -999;
  private ultimateImminent = false;
  private blockedStreak = 0;
  private defendedThreatKey = '';
  private defenseRoll: DefenseRoll = { block: true, parry: false, mistake: false };
  private enemyAttackSerial = 0;
  private lastEnemyAttackMove = '';
  private lastEnemyWasAttacking = false;
  private wakeupHandled = false;
  private wakeupPressed = false;
  private wakeupPressAt = 0;
  private wakeupPressMask = 0;
  private wakeupReversal = false;
  private wasKnockdown = false;
  private roundTimerTicks = FIGHT.roundSeconds * 60;

  constructor(
    side: 0 | 1,
    difficulty: AIDifficulty = 'standard',
    rngOrSeed: Rng | number | string = `ai:${side}:${difficulty}`,
    overrides: Partial<AIProfile> = {},
  ) {
    this.side = side;
    this.difficulty = difficulty;
    this.profile = { ...DIFFICULTY_PROFILES[difficulty], ...overrides };
    this.rng = rngOrSeed instanceof Rng ? rngOrSeed : new Rng(rngOrSeed);
    this.habitCache = this.tracker.summary();
  }

  /** Learned player habits. Always a fresh copy; safe for HUD/debug readback. */
  get habits(): FighterHabits {
    return this.tracker.summary();
  }

  /** Clear plan, observations and learned habits (new match). */
  reset(): void {
    this.plan = null;
    this.history = [];
    this.lastRaw = NEUTRAL();
    this.deferredPress = 0;
    this.lastWorldTick = -1;
    this.lastRound = -1;
    this.lastSelf = null;
    this.reactionOffset = 0;
    this.nextReactionRoll = 0;
    this.nextThinkTick = 0;
    this.ultimateReadyTick = -1;
    this.ultimateWaitTarget = 40;
    this.lastTransformAttempt = -999;
    this.lastSpecialTick = -999;
    this.ultimateImminent = false;
    this.blockedStreak = 0;
    this.defendedThreatKey = '';
    this.defenseRoll = { block: true, parry: false, mistake: false };
    this.enemyAttackSerial = 0;
    this.lastEnemyAttackMove = '';
    this.lastEnemyWasAttacking = false;
    this.wakeupHandled = false;
    this.wakeupPressed = false;
    this.wakeupPressAt = 0;
    this.wakeupPressMask = 0;
    this.wakeupReversal = false;
    this.wasKnockdown = false;
    this.roundTimerTicks = FIGHT.roundSeconds * 60;
    this.spatial.reset(0);
    this.tracker.reset();
    this.habitCache = this.tracker.summary();
  }

  /**
   * Advance one simulation tick and return the raw input for this side.
   * Call exactly once per fixed 60 Hz tick (before Battle.update is typical).
   */
  tick(battle: Battle): RawInput {
    const now = battle.tick;
    if (battle.fighters.length === 2 && this.lastSelf && battle.fighters[this.side] !== this.lastSelf) {
      this.reset();
    }
    if (now < this.lastWorldTick) this.reset();
    if (now === this.lastWorldTick) return { ...this.lastRaw };
    this.lastWorldTick = now;

    if (!battle.fightersReady) return this.commitNeutral();

    const selfSim = battle.fighters[this.side];
    const enemySim = battle.fighters[this.side === 0 ? 1 : 0];

    if (
      battle.phase !== 'fight' ||
      battle.cinematic !== null ||
      selfSim.state === 'ko' ||
      selfSim.state === 'win' ||
      selfSim.state === 'intro'
    ) {
      this.plan = null;
      this.history = [];
      this.wakeupHandled = false;
      this.wasKnockdown = false;
      return this.commitNeutral();
    }

    if (this.lastRound !== battle.round || this.lastSelf !== selfSim) {
      this.beginRound(battle, selfSim);
    }

    this.refreshReactionDelay(now);

    const self = viewOf(selfSim);
    const currentEnemy = viewOf(enemySim);
    this.ultimateImminent = this.isUltimateImminent(battle, self, currentEnemy);
    this.pushSnapshot(now, self, currentEnemy, battle);
    this.tracker.observe(this.habitObservation(self, currentEnemy));
    this.habitCache = this.tracker.summary();
    this.roundTimerTicks = battle.roundTimerTicks;

    const delayed = this.delayedSnapshot();
    return this.think(battle, selfSim, enemySim, self, currentEnemy, delayed, now);
  }

  private beginRound(battle: Battle, self: FighterSim): void {
    this.lastRound = battle.round;
    this.lastSelf = self;
    this.plan = null;
    this.history = [];
    this.spatial.reset(self.x);
    this.tracker.beginRound();
    this.nextThinkTick = battle.tick;
    this.ultimateReadyTick = -1;
    this.ultimateWaitTarget = 40;
    this.lastTransformAttempt = -999;
    this.lastSpecialTick = -999;
    this.ultimateImminent = false;
    this.blockedStreak = 0;
    this.defendedThreatKey = '';
    this.defenseRoll = { block: true, parry: false, mistake: false };
    this.enemyAttackSerial = 0;
    this.lastEnemyAttackMove = '';
    this.lastEnemyWasAttacking = false;
    this.wakeupHandled = false;
    this.wakeupPressed = false;
    this.wakeupPressAt = 0;
    this.wakeupPressMask = 0;
    this.wakeupReversal = false;
    this.wasKnockdown = false;
    this.roundTimerTicks = battle.roundTimerTicks;
    this.deferredPress = 0;
    this.lastRaw = NEUTRAL();
  }

  private refreshReactionDelay(now: number): void {
    if (now < this.nextReactionRoll) return;
    const jitter = Math.max(0, Math.floor(this.profile.reactionJitter));
    this.reactionOffset = jitter > 0 ? this.rng.int(-jitter, jitter + 1) : 0;
    this.nextReactionRoll = now + 90 + this.rng.int(0, 90);
  }

  private pushSnapshot(
    tick: number,
    self: FighterView,
    enemy: FighterView,
    battle: Battle,
  ): void {
    const projectiles: ProjectileView[] = [];
    for (const p of battle.projectiles) {
      if (p.owner === self.index) continue;
      projectiles.push({ id: p.id, x: p.x, y: p.y, z: p.z, vx: p.vx, radius: p.radius, life: p.life });
    }
    const zones: ZoneView[] = [];
    for (const z of battle.zones) {
      if (z.owner === self.index) continue;
      zones.push({ id: z.id, x: z.x, y: z.y, radius: z.radius, age: z.age, delay: z.delay });
    }
    const snapshot: Snapshot = {
      tick,
      self,
      enemy,
      distance: Math.abs(enemy.x - self.x),
      projectiles,
      zones,
    };
    this.history.push(snapshot);
    const maxHistory = Math.max(48, this.profile.reactionTicks + this.profile.reactionJitter + 10);
    if (this.history.length > maxHistory) this.history.shift();
  }

  private delayedSnapshot(): Snapshot {
    const last = this.history[this.history.length - 1];
    const delay = clamp(this.profile.reactionTicks + this.reactionOffset, 0, this.history.length - 1);
    return this.history[this.history.length - 1 - delay] ?? last;
  }

  private habitObservation(self: FighterView, enemy: FighterView): HabitObservation {
    return {
      tick: this.lastWorldTick,
      distance: Math.abs(enemy.x - self.x),
      selfHealth: self.health,
      selfState: self.state,
      selfMoveId: self.moveId,
      selfMoveTick: self.moveTick,
      selfMoveStartup: self.moveStartup,
      selfBlockstunTicks: self.blockstunTicks,
      selfParryCooldown: self.parryCooldown,
      enemyX: enemy.x,
      enemyY: enemy.y,
      enemyVx: enemy.vx,
      enemyVy: enemy.vy,
      enemyFacing: enemy.facing,
      enemyHealth: enemy.health,
      enemyState: enemy.state,
      enemyStateTicks: enemy.stateTicks,
      enemyMoveId: enemy.moveId,
      enemyMoveTick: enemy.moveTick,
      enemyHeld: enemy.held,
      enemyParryCooldown: enemy.parryCooldown,
      enemyCrouching: enemy.crouching,
      enemyGrounded: enemy.grounded,
      enemyAbility: enemy.moveAbility,
      enemyMoveKind: enemy.moveKind,
    };
  }

  // -------------------------------------------------------------------------
  // Decision flow
  // -------------------------------------------------------------------------

  private think(
    battle: Battle,
    selfSim: FighterSim,
    enemySim: FighterSim,
    self: FighterView,
    currentEnemy: FighterView,
    delayed: Snapshot,
    now: number,
  ): RawInput {
    const book = getMoveBook(selfSim.definition);
    const enemyBook = getMoveBook(enemySim.definition);
    this.activeBook = book;

    // Track each new enemy swing so defence rolls are not re-rolled every
    // tick of the same attack.
    const enemyAttacking = delayed.enemy.state === 'attack';
    if (enemyAttacking && (!this.lastEnemyWasAttacking || delayed.enemy.moveId !== this.lastEnemyAttackMove)) {
      this.enemyAttackSerial++;
    }
    this.lastEnemyWasAttacking = enemyAttacking;
    this.lastEnemyAttackMove = delayed.enemy.moveId;

    if (isLockedState(self.state)) {
      this.plan = null;
      return this.commitNeutral();
    }

    if (self.state === 'knockdown') {
      this.plan = null;
      this.wasKnockdown = true;
      if (!this.wakeupHandled) this.wakeupPressed = false;
      return this.wakeupInput(self, currentEnemy, now);
    }

    if (this.wasKnockdown) {
      this.wasKnockdown = false;
      this.wakeupHandled = false;
      this.wakeupPressed = false;
      // Guard the first few actionable ticks after a wakeup; a held button is
      // not enough because FighterSim only enters block on a fresh press.
      if (!this.plan && self.state === 'idle' && Math.abs(currentEnemy.x - self.x) < 3.2) {
        this.plan = this.blockPlan(self, now, this.guardAgainstHabits(), 10, false);
      }
    }

    if (self.state === 'attack' && (!this.plan || (this.plan.kind !== 'attack' && this.plan.kind !== 'special'))) {
      this.plan = null;
      return this.commitNeutral();
    }
    if (self.state === 'dash' && !this.plan) return this.commitNeutral();
    if (self.state === 'block' && this.plan && this.plan.kind !== 'block' && this.plan.kind !== 'guardDrop') {
      this.plan = null;
      return this.commitNeutral();
    }

    if (this.plan) this.updatePlanState(self, delayed);

    if (this.plan && !this.isPlanComplete(this.plan, self, now)) {
      const threat = this.assessThreat(self, delayed, enemyBook, now);
      if (threat.kind !== 'none' && this.canInterruptPlan(this.plan, self, now, threat)) {
        const defense = this.chooseDefense(self, delayed, threat, now);
        if (defense) this.plan = defense;
      }
      const raw = this.synthesize(self, delayed, now, book);
      this.updatePlanState(self, delayed);
      return raw;
    }

    if (this.plan) this.finishPlan(now);
    if (now < this.nextThinkTick) return this.commitNeutral();

    const chosen = this.choosePlan(battle, self, currentEnemy, delayed, book, enemyBook, now);
    this.plan = chosen;
    if (!chosen) return this.commitNeutral();
    const raw = this.synthesize(self, delayed, now, book);
    this.updatePlanState(self, delayed);
    return raw;
  }

  private choosePlan(
    battle: Battle,
    self: FighterView,
    currentEnemy: FighterView,
    delayed: Snapshot,
    book: MoveBook,
    enemyBook: MoveBook,
    now: number,
  ): Plan | null {
    const enemy = delayed.enemy;
    const distance = Math.abs(enemy.x - self.x);
    const threat = this.assessThreat(self, delayed, enemyBook, now);

    if (threat.kind !== 'none' && threat.eta <= 14) {
      const defense = this.chooseDefense(self, delayed, threat, now);
      if (defense) return defense;
      return makePlan('neutral', now, { expiresTick: now + 4, note: 'read' });
    }

    if (self.meter < FIGHT.ultimateCost || self.ultimateCooldown > 0) this.ultimateReadyTick = -1;

    // A dropped guard cannot start normals. Spend a couple of ticks releasing
    // the button so the next decision can act.
    if (self.blocking) {
      return makePlan('guardDrop', now, { expiresTick: now + 2, note: 'release guard' });
    }

    if (self.state === 'attack' || self.state === 'dash') return null;

    const preservingUltimate =
      this.ultimateImminent && self.meter >= FIGHT.ultimateCost;

    const ultimate = this.maybeUltimate(battle, self, currentEnemy, now);
    if (ultimate) return ultimate;

    const transform = this.maybeTransform(self, currentEnemy, delayed, distance, preservingUltimate, enemyBook, now);
    if (transform) return transform;

    // Wakeup meaty / combo continuation around a knocked-down or stunned foe.
    if (currentEnemy.state === 'knockdown' && enemy.state === 'knockdown') {
      const meaty = this.meatyOrRespectReversal(self, currentEnemy, book, now);
      if (meaty) return meaty;
    }
    if (
      (currentEnemy.state === 'hitstun' || currentEnemy.state === 'launched') &&
      !currentEnemy.invulnerable &&
      distance <= book.heavy.reach + 0.4
    ) {
      const follow =
        this.laneSafe(book.fastestPunish, self, enemy) && this.canConnect(book.fastestPunish, self, enemy, 1)
          ? book.fastestPunish
          : book.heavy;
      if (
        this.laneSafe(follow, self, enemy) &&
        this.canConnect(follow, self, enemy, 1) &&
        this.rng.chance(0.55 + this.profile.aggression * 0.4)
      ) {
        return this.attackPlan(self, follow, now, 1, 'combo', book);
      }
    }

    const punish = this.findPunish(self, enemy, distance, book, enemyBook, now);
    if (punish && this.rng.chance(this.punishChance())) return punish;

    if (enemy.airborne && enemy.y > 0.12 && enemy.y < 2.5 && self.grounded) {
      const antiAirChance = this.antiAirChance();
      if (
        distance <= book.antiAir.reach + 0.45 &&
        this.laneSafe(book.antiAir, self, enemy) &&
        this.canConnect(book.antiAir, self, enemy, 0) &&
        this.rng.chance(antiAirChance)
      ) {
        return this.attackPlan(self, book.antiAir, now, 0, 'anti-air', book);
      }
      // Stay under the jump arc; ace/limit react to the landing point.
      if (distance > book.antiAir.reach && distance < 5.5) {
        return makePlan('spacing', now, {
          expiresTick: now + 10,
          relDir: 1,
          note: 'track jump',
        });
      }
    }

    // Neutral guard: a human does not press a button every few frames. Hold
    // guard for a beat when the opponent is close and not already in a
    // punishable state; this is where most blocks/parries come from.
    if (
      self.grounded &&
      distance < 2.6 &&
      enemy.state !== 'hitstun' &&
      enemy.state !== 'launched' &&
      enemy.state !== 'knockdown' &&
      !enemy.invulnerable
    ) {
      const pressure = Math.max(0, this.habitCache.aggression - 0.45) * 0.4 * this.profile.adaptation;
      const stanceChance = clamp01(this.profile.defensiveBias * 0.3 + pressure - this.profile.aggression * 0.04);
      if (this.rng.chance(stanceChance)) {
        return this.blockPlan(
          self,
          now,
          threat.kind === 'melee' ? threat.guard : this.guardAgainstHabits(),
          this.rng.int(12, 24),
          false,
        );
      }
    }

    const projectile = this.maybeProjectile(self, enemy, distance, book, preservingUltimate, now);
    if (projectile) return projectile;

    const special = this.maybeSpecial(self, enemy, delayed, distance, book, preservingUltimate, now);
    if (special) return special;

    const charge = this.maybeCharge(self, enemy, distance, enemyBook, preservingUltimate, now);
    if (charge) return charge;

    if (self.airborne) {
      const airAttack = this.chooseAirAttack(self, enemy, distance, book);
      if (airAttack) return this.attackPlan(self, airAttack, now, 0, 'air', book);
      return makePlan('spacing', now, { expiresTick: now + 10, relDir: 1, note: 'air drift' });
    }

    const melee = this.maybeMelee(self, enemy, distance, book, now);
    if (melee) return melee;

    const jumpIn = this.maybeJumpIn(self, enemy, distance, now);
    if (jumpIn) return jumpIn;

    const dashIn = this.maybeDashIn(self, enemy, distance, now);
    if (dashIn) return dashIn;

    return this.spacingPlan(self, enemy, distance, book, now);
  }

  // -------------------------------------------------------------------------
  // Threat assessment / defence
  // -------------------------------------------------------------------------

  private assessThreat(self: FighterView, delayed: Snapshot, enemyBook: MoveBook, now: number): Threat {
    const enemy = delayed.enemy;
    const distance = Math.abs(enemy.x - self.x);
    // The snapshot is a perception-delayed observation; eta must be counted
    // from the real elapsed time, otherwise every block is late by the full
    // reaction delay and quick attacks become unblockable to the CPU.
    const perceivedLag = Math.max(0, now - delayed.tick);
    let best: Threat = NO_THREAT;

    if (enemy.state === 'attack' && enemy.moveId) {
      const facts = enemyBook.byId.get(enemy.moveId);
      if (facts) {
        const closing = enemy.vx * (self.x >= enemy.x ? 1 : -1);
        for (const window of facts.windows) {
          const rawEta = window.start - enemy.moveTick;
          if (rawEta < -4 || rawEta > 32) continue;
          const eta = Math.max(0, rawEta - perceivedLag);
          const projectedDistance = distance - Math.max(0, closing) * (eta / 60);
          if (projectedDistance > window.reach + 0.45) continue;
          if (self.y > 1.8 && window.maxY < 1.4) continue;
          const guard: 'stand' | 'crouch' = window.hitLevel === 'low' ? 'crouch' : 'stand';
          if (eta < best.eta) {
            best = {
              kind: 'melee',
              eta,
              guard,
              key: `melee:${enemy.moveId}:${this.enemyAttackSerial}`,
              damage: window.damage,
              launch: window.launch,
            };
          }
        }
      }
    }

    for (const p of delayed.projectiles) {
      if (Math.abs(p.vx) < 0.1) continue;
      const t = (self.x - p.x) / p.vx;
      if (t < -2 || t > 50) continue;
      if (Math.abs(p.y - (self.y + 1.1)) > 1.8) continue;
      const eta = Math.max(0, t - perceivedLag);
      if (eta < best.eta) {
        best = {
          kind: 'projectile',
          eta,
          guard: 'stand',
          key: `projectile:${p.id}`,
          damage: 90,
          launch: false,
        };
      }
    }

    for (const z of delayed.zones) {
      if (z.age >= z.delay) continue;
      if (Math.abs(self.x - z.x) > z.radius * 1.15) continue;
      const eta = Math.max(0, z.delay - z.age - perceivedLag);
      if (eta < best.eta) {
        best = {
          kind: 'zone',
          eta,
          guard: 'stand',
          key: `zone:${z.id}`,
          damage: 72,
          launch: true,
        };
      }
    }

    return best;
  }

  private chooseDefense(self: FighterView, delayed: Snapshot, threat: Threat, now: number): Plan | null {
    if (!self.grounded) return null;

    if (this.defendedThreatKey !== threat.key) {
      this.defendedThreatKey = threat.key;
      this.defenseRoll = {
        block: this.rng.chance(this.blockChance()),
        parry: self.parryCooldown <= 0 && this.rng.chance(this.parryChance()),
        mistake: this.rng.chance(this.profile.mistakeRate),
      };
    }

    const roll = this.defenseRoll;
    let guard = threat.guard;
    if (roll.mistake) guard = guard === 'crouch' ? 'stand' : 'crouch';

    if (threat.kind === 'zone') {
      if (threat.eta <= 18) {
        // Ground explosion: leave the circle or jump over it. A cornered AI
        // jumps through the opponent rather than eating the burst.
        const awayScreen: -1 | 1 = delayed.enemy.x >= self.x ? -1 : 1;
        const awayRelative = (awayScreen * self.facing) as -1 | 1;
        const jumpDir = this.retreatAllowed(self, awayScreen)
          ? awayRelative
          : (awayRelative === 1 ? -1 : 1);
        return makePlan('escape', now, {
          expiresTick: now + 45,
          pressAt: now,
          relDir: jumpDir,
          initialPress: BTN.Up,
          note: 'zone escape',
        });
      }
      return null;
    }

    // A read with an invulnerable/counter special is a deliberate ace/limit
    // option, not a reaction to the hit itself.
    if (threat.kind === 'melee' && threat.eta >= 5 && threat.eta <= 24) {
      if (this.rng.chance(this.profile.specialChance * 0.55)) {
        const counter = this.readySpecial(self, this.counterSpecial(), now);
        if (counter) return this.specialPlan(self, counter, now, 'counter read');
        const teleport = this.readySpecial(self, this.teleportSpecial(), now);
        if (teleport) return this.specialPlan(self, teleport, now, 'phase read');
      }
    }

    if (threat.kind === 'projectile' && threat.eta > 5 && threat.eta < 34) {
      if (this.rng.chance(this.profile.specialChance * 0.6)) {
        const teleport = this.readySpecial(self, this.teleportSpecial(), now);
        if (teleport) return this.specialPlan(self, teleport, now, 'projectile phase');
      }
    }

    if (roll.parry && threat.eta <= 4) {
      return this.blockPlan(self, now, guard, Math.max(10, threat.eta + 12), true);
    }
    if (threat.eta > 9) return null;

    if (!roll.block && !roll.parry) {
      if (threat.eta > 4 && this.rng.chance(0.5)) {
        const out = this.backdashPlan(self, now);
        if (out) return out;
      }
      if (threat.eta <= 2) return this.blockPlan(self, now, guard, 12, false);
      return makePlan('neutral', now, { expiresTick: now + 2, note: 'late guard' });
    }

    return this.blockPlan(self, now, guard, Math.max(10, threat.eta + 12 + this.rng.int(0, 8)), false);
  }

  private blockPlan(self: FighterView, now: number, guard: 'stand' | 'crouch', duration: number, parry: boolean): Plan {
    const hold = BTN.Block | (guard === 'crouch' ? BTN.Down : 0);
    const initialPress = self.blocking ? 0 : hold;
    return makePlan('block', now, {
      expiresTick: now + duration,
      hold,
      initialPress,
      guard,
      parryAttempt: parry,
      note: parry ? 'parry timing' : 'block',
    });
  }

  private canInterruptPlan(plan: Plan, self: FighterView, now: number, threat: Threat): boolean {
    if (plan.kind === 'block') return plan.guard !== threat.guard;
    if (plan.kind === 'attack' && now < plan.pressAt && self.state !== 'attack') return true;
    if (plan.kind === 'attack' || plan.kind === 'special') return false;
    if (plan.kind === 'jumpIn' || plan.kind === 'dashIn' || plan.kind === 'dashOut' || plan.kind === 'escape') {
      return false;
    }
    if (plan.kind === 'transform' || plan.kind === 'ultimate') return false;
    return self.fullyActionable;
  }

  // -------------------------------------------------------------------------
  // Offence choices
  // -------------------------------------------------------------------------

  /**
   * True when an ultimate window is actually open right now. While this holds,
   * meter is reserved (specials stand down); outside of it a full meter must
   * NOT starve specials — against a healthy, defensive opponent the window can
   * stay shut for an entire round.
   */
  private isUltimateImminent(battle: Battle, self: FighterView, enemy: FighterView): boolean {
    if (!self.canUltimate || enemy.invulnerable || battle.cinematic !== null) return false;
    const vulnerableState =
      enemy.state === 'hitstun' ||
      enemy.state === 'launched' ||
      enemy.state === 'knockdown' ||
      enemy.state === 'block';
    const clutching =
      battle.roundTimerTicks < 20 * 60 ||
      self.roundsWon < enemy.roundsWon ||
      self.healthRatio + 0.08 < enemy.healthRatio;
    return enemy.healthRatio <= 0.58 || vulnerableState || clutching;
  }

  private maybeUltimate(battle: Battle, self: FighterView, enemy: FighterView, now: number): Plan | null {
    if (!this.isUltimateImminent(battle, self, enemy)) return null;
    if (this.ultimateReadyTick < 0) {
      this.ultimateReadyTick = now;
      this.ultimateWaitTarget = 24 + this.rng.int(0, 40);
    }
    const waited = now - this.ultimateReadyTick;
    if (waited < this.ultimateWaitTarget) return null;
    if (!this.rng.chance(this.profile.ultimateChance)) return null;
    this.ultimateReadyTick = -1;
    return makePlan('ultimate', now, {
      expiresTick: now + 4,
      initialPress: BTN.Ultimate,
      note: 'limit break',
    });
  }

  private maybeCharge(
    self: FighterView,
    enemy: FighterView,
    distance: number,
    enemyBook: MoveBook,
    preservingUltimate: boolean,
    now: number,
  ): Plan | null {
    if (preservingUltimate || !self.fullyActionable || !self.grounded) return null;
    if (self.meter >= 88) return null;
    // Charge from a distance, or against an opponent who is not a threat:
    // an idle/crouching/downed foe gives the startup window for free.
    const passiveEnemy = enemy.state === 'idle' || enemy.state === 'crouch' || enemy.state === 'knockdown';
    if (distance < 3.4 && !(passiveEnemy && (this.habitCache.stationaryRatio > 0.55 || enemy.state === 'knockdown'))) return null;
    if (enemy.state === 'attack' || enemy.state === 'dash' || enemy.state === 'charge') return null;
    // Don't charge into an opponent who is already walking us down, and respect
    // a ready projectile.
    if (enemy.vx * enemy.facing > 2 && distance < 6) return null;
    if (enemyBook.projectile && this.enemySpecialReady(enemy, enemyBook.projectile)) return null;
    if (!this.rng.chance(this.profile.chargeChance)) return null;
    return makePlan('charge', now, {
      expiresTick: now + this.rng.int(24, 52),
      hold: BTN.Charge,
      initialPress: BTN.Charge,
      note: 'safe charge',
    });
  }

  private maybeTransform(
    self: FighterView,
    enemy: FighterView,
    delayed: Snapshot,
    distance: number,
    preservingUltimate: boolean,
    enemyBook: MoveBook,
    now: number,
  ): Plan | null {
    if (!self.canTransform || preservingUltimate) return null;
    if (self.meter < 50 || (self.meter >= 95 && self.ultimateCooldown <= 0)) return null;
    if (now - this.lastTransformAttempt < 150) return null;
    if (this.rng.chance(this.profile.mistakeRate * 0.5)) return null;

    const enemyDanger = enemy.state === 'attack' || enemy.state === 'dash' || enemy.state === 'charge';
    const punishRisk = enemyBook.projectile !== null && this.enemySpecialReady(enemy, enemyBook.projectile);
    const safe =
      (!enemyDanger && !punishRisk && distance > 3.2 && delayed.enemy.state !== 'attack') ||
      enemy.state === 'knockdown' ||
      enemy.state === 'hitstun' ||
      enemy.state === 'launched';
    const advantageous = self.healthRatio >= enemy.healthRatio - 0.12 || self.meter >= 70;
    if (!safe || !advantageous) return null;
    if (!this.rng.chance(this.profile.transformChance)) return null;
    this.lastTransformAttempt = now;
    return makePlan('transform', now, {
      expiresTick: now + 10,
      initialPress: BTN.Transform,
      note: 'transform',
    });
  }

  private meatyOrRespectReversal(self: FighterView, enemy: FighterView, book: MoveBook, now: number): Plan | null {
    const distance = Math.abs(enemy.x - self.x);
    const ticks = enemy.stateTicks;
    const respectsReversal = this.habitCache.reversalFrequency > 0.18;
    if (respectsReversal && distance < book.maxNormalReach + 0.9 && ticks >= 28) {
      return this.blockPlan(self, now, this.guardAgainstHabits(), 24, false);
    }
    if (distance <= (book.lightChain[0]?.reach ?? 1.2) + 0.55 && ticks >= 30 && ticks <= 52) {
      const delay = this.rng.int(2, 7);
      const meaty = book.lightChain[0] ?? book.fastestPunish;
      if (this.laneSafe(meaty, self, enemy) && this.canConnect(meaty, self, enemy, delay)) return this.attackPlan(self, meaty, now, delay, 'meaty', book);
    }
    if (distance > 3.4) {
      if (this.rng.chance(this.profile.chargeChance)) {
        return makePlan('charge', now, {
          expiresTick: now + this.rng.int(24, 50),
          hold: BTN.Charge,
          initialPress: BTN.Charge,
          note: 'safe charge',
        });
      }
    }
    return null;
  }

  private findPunish(
    self: FighterView,
    enemy: FighterView,
    distance: number,
    book: MoveBook,
    enemyBook: MoveBook,
    now: number,
  ): Plan | null {
    const enemyFacts = enemy.moveId ? enemyBook.byId.get(enemy.moveId) : undefined;
    if (enemy.state === 'attack' && enemyFacts) {
      const lastEnd = enemyFacts.duration - enemyFacts.recovery;
      if (enemy.moveTick <= lastEnd) return null;
      const remaining = enemyFacts.duration - enemy.moveTick;
      if (remaining <= 1) return null;

      const rush = this.readySpecial(self, book.rush, now);
      if (rush && distance <= rush.reach + 0.6 && remaining >= rush.startup + 1) {
        if (this.rng.chance(this.profile.whiffPunishChance)) return this.specialPlan(self, rush, now, 'rush punish');
      }

      const heavy = book.heavy;
      const punishWith = heavy.launch && this.laneSafe(heavy, self, enemy) ? heavy : book.fastestPunish;
      if (
        distance <= punishWith.reach + 0.35 &&
        remaining >= punishWith.startup + 2 &&
        this.laneSafe(punishWith, self, enemy) &&
        this.canConnect(punishWith, self, enemy, 0)
      ) {
        return this.attackPlan(self, punishWith, now, 0, 'whiff punish', book);
      }
      if (
        distance <= book.fastestPunish.reach + 0.35 &&
        remaining >= book.fastestPunish.startup + 1 &&
        this.laneSafe(book.fastestPunish, self, enemy) &&
        this.zSafe(book.fastestPunish) &&
        this.canConnect(book.fastestPunish, self, enemy, 0)
      ) {
        return this.attackPlan(self, book.fastestPunish, now, 0, 'whiff punish', book);
      }
      if (distance > 2.2 && distance <= 8.5 && remaining >= 18) {
        const dash = this.maybeDashIn(self, enemy, distance, now);
        if (dash) return dash;
      }
      const projectile = this.readySpecial(self, book.projectile, now);
      if (projectile && distance > 3.0 && remaining >= projectile.startup + 4) {
        return this.specialPlan(self, projectile, now, 'recovery shot');
      }
    }

    if (enemy.state === 'charge') {
      const rush = this.readySpecial(self, book.rush, now);
      if (rush && this.rng.chance(this.profile.whiffPunishChance)) return this.specialPlan(self, rush, now, 'charge punish');
      if (
        distance <= book.fastestPunish.reach + 0.3 &&
        this.laneSafe(book.fastestPunish, self, enemy) &&
        this.canConnect(book.fastestPunish, self, enemy, 0)
      ) {
        return this.attackPlan(self, book.fastestPunish, now, 0, 'charge punish', book);
      }
    }
    return null;
  }

  private maybeProjectile(
    self: FighterView,
    enemy: FighterView,
    distance: number,
    book: MoveBook,
    preservingUltimate: boolean,
    now: number,
  ): Plan | null {
    if (preservingUltimate) return null;
    const projectile = this.readySpecial(self, book.projectile, now);
    if (!projectile || !self.grounded) return null;

    // Lane scrub: a projectile hit or block zeroes the victim's vz without
    // any pushbox grind, so while the lane is offset a zoning shot is always
    // worth firing — it stops the slow walk that ends up splitting the plane.
    // Project the lane gap to impact time (fire startup + flight): a shot
    // that arrives after the walk left its tolerance whiffs and scrubs
    // nothing.
    const shotTicks = projectile.startup + 12 + distance / 12;
    const gapAtImpact = Math.abs(
      enemy.z + enemy.vz * (shotTicks / 60) - (self.z + self.vz * (shotTicks / 60)),
    );
    if (
      this.laneDanger(self, enemy) &&
      gapAtImpact < 0.6 &&
      distance <= 9.5 &&
      this.rng.chance(0.9)
    ) {
      this.lastSpecialTick = now;
      return this.specialPlan(self, projectile, now, 'lane scrub shot');
    }

    // Point-blank shots waste the startup while a normal would do; hold them
    // for true spacing.
    if (distance < 1.6) return null;
    if (now - this.lastSpecialTick < 30) return null;

    const passive =
      this.habitCache.stationaryRatio > 0.4 ||
      this.habitCache.blockFrequency > 0.45 ||
      this.habitCache.projectileFrequency > 0.35;
    const retreating = enemy.vx * enemy.facing < -0.4;
    const whiffed = this.habitCache.whiffRate > 0.34 && enemy.state !== 'attack';
    const passed = distance > 4.0 && enemy.state !== 'attack' && Math.abs(enemy.vx) < 2.4;
    const punishable = enemy.state === 'block' || enemy.state === 'crouch' || enemy.state === 'idle' || enemy.state === 'run';

    if (punishable && (passive || retreating || whiffed || passed)) {
      const chance = this.profile.projectileChance * (0.65 + this.habitCache.stationaryRatio);
      if (this.rng.chance(clamp01(chance))) {
        this.lastSpecialTick = now;
        return this.specialPlan(self, projectile, now, 'projectile');
      }
    }
    return null;
  }

  private maybeSpecial(
    self: FighterView,
    enemy: FighterView,
    delayed: Snapshot,
    distance: number,
    book: MoveBook,
    preservingUltimate: boolean,
    now: number,
  ): Plan | null {
    if (preservingUltimate) return null;
    // In the lane danger band the drift is already running and only a landed
    // or blocked special re-rolls (z-zero: zeroes) the victim's vz, so drop
    // the per-decision gating and let the specials' own cooldowns pace them.
    const scrubbing = this.laneDanger(self, enemy);
    if (!scrubbing) {
      if (now - this.lastSpecialTick < 35) return null;
      if (!this.rng.chance(this.profile.specialChance)) return null;
    }

    // Teleport: answer projectiles and long whiffs, or escape a corner.
    const teleport = this.readySpecial(self, book.teleport, now);
    if (teleport) {
      const incoming = delayed.projectiles.some((p) => {
        const t = (self.x - p.x) / (p.vx || 1);
        return t > 2 && t < 36;
      });
      const cornered = this.isCornered(self, delayed.enemy);
      const whiffRecovery = enemy.state === 'attack' && enemy.moveTick > enemy.moveDuration - 20;
      if (incoming || cornered || whiffRecovery) {
        this.lastSpecialTick = now;
        return this.specialPlan(self, teleport, now, incoming ? 'phase projectile' : 'teleport');
      }
    }

    const rush = this.readySpecial(self, book.rush, now);
    if (rush && distance <= 8.4) {
      // Rush at any range the hitboxes can actually cover: the lunge closes
      // the gap and a connected rush is separated again by its own knockback.
      // A blocked lunge instead grinds against the pushbox and ratchets the
      // lane apart, so blockers are answered with projectiles (a blocked
      // projectile zeroes vz with no body contact), never with rushes.
      const laneOffset = Math.abs(enemy.z - self.z);
      const goodState =
        enemy.state === 'idle' ||
        enemy.state === 'crouch' ||
        enemy.state === 'run' ||
        (enemy.state === 'attack' && enemy.moveTick > enemy.moveDuration - 26);
      const rushChance = laneOffset > 0.15 ? 0.9 : 0.7;
      if (
        goodState &&
        this.laneSafe(rush, self, enemy) &&
        this.canConnect(rush, self, enemy, 0) &&
        this.rng.chance(rushChance)
      ) {
        this.lastSpecialTick = now;
        return this.specialPlan(self, rush, now, laneOffset > 0.15 ? 'rush scrub' : 'rush');
      }
    }

    const zone = this.readySpecial(self, book.zone, now);
    if (zone && distance >= 2.5 && distance <= 7.5) {
      const staticTarget = enemy.state === 'block' || enemy.state === 'idle' || enemy.state === 'crouch';
      // Zones spawn at the victim's own position: the one attack that connects
      // at ANY lane offset. Past the melee tolerance they are the only way to
      // keep the round resolving (damage flows, vz stays scrubbed), so fire
      // them on cooldown instead of standing in a dead lane.
      const laneDead = Math.abs(enemy.z - self.z) >= 0.8;
      if (laneDead || scrubbing || (staticTarget && this.habitCache.stationaryRatio > 0.35)) {
        this.lastSpecialTick = now;
        return this.specialPlan(self, zone, now, laneDead ? 'zone siege' : scrubbing ? 'zone scrub' : 'zone');
      }
    }

    const dive = this.readySpecial(self, book.dive, now);
    if (dive && distance >= 1.5 && distance <= 6.5) {
      // Slam/meteor specials rise several units before falling: with the
      // jump arc modelled in canConnect they only connect against airborne
      // targets, which is exactly their anti-air role.
      const jumpTarget = enemy.airborne && enemy.y > 1.2 && enemy.y < 4.6;
      if (jumpTarget && this.canConnect(dive, self, enemy, 0) && this.rng.chance(0.5)) {
        this.lastSpecialTick = now;
        return this.specialPlan(self, dive, now, 'dive');
      }
    }

    const counter = this.readySpecial(self, book.counter, now);
    if (counter && distance <= 2.5 && this.habitCache.aggression > 0.55) {
      if (this.rng.chance(0.45)) {
        this.lastSpecialTick = now;
        return this.specialPlan(self, counter, now, 'counter read');
      }
    }

    return null;
  }

  private chooseAirAttack(
    self: FighterView,
    enemy: FighterView,
    distance: number,
    book: MoveBook,
  ): MoveFacts | null {
    const preferOverhead = enemy.crouching || enemy.blocking || this.habitCache.crouchBlockRatio > 0.55;
    const heavy = book.airHeavy;
    const light = book.airLight;
    if (
      distance <= heavy.reach + 0.5 &&
      this.laneSafe(heavy, self, enemy) &&
      (preferOverhead || this.rng.chance(0.45)) &&
      this.canConnect(heavy, self, enemy, 0)
    ) {
      return heavy;
    }
    if (distance <= light.reach + 0.4 && this.laneSafe(light, self, enemy) && this.canConnect(light, self, enemy, 0)) return light;
    return null;
  }

  private maybeMelee(
    self: FighterView,
    enemy: FighterView,
    distance: number,
    book: MoveBook,
    now: number,
  ): Plan | null {
    const crouchGuard = enemy.crouching || (enemy.blocking && this.habitCache.crouchBlockRatio > 0.55);
    const standingGuard = enemy.blocking && !crouchGuard;
    const mixup = this.habitCache.blockFrequency > 0.45 || this.blockedStreak >= 1;

    // Frame-data-aware attack selection: only commit when the authored hitbox
    // would actually overlap the observed hurtboxes at the active frame AND
    // the move will not push the opponent out of the shared lane.
    const tryAttack = (facts: MoveFacts, note: string, pressure: boolean): Plan | null => {
      const bait = pressure ? this.parryBaitDelay() : 0;
      if (!this.laneSafe(facts, self, enemy) || !this.canConnect(facts, self, enemy, bait)) return null;
      return this.attackPlan(self, facts, now, bait, note, book);
    };
    // Same, minus the lane-strictness — used to scrub an offset lane, but
    // still never grinding the pushbox.
    const tryAttackUnfiltered = (facts: MoveFacts, note: string): Plan | null => {
      if (!this.grindSafe(facts, self, enemy) || !this.canConnect(facts, self, enemy, 0)) return null;
      return this.attackPlan(self, facts, now, 0, note, book);
    };

    if (this.blockedStreak >= 2) {
      const guardBreak = book.bestGuardBreak;
      if (guardBreak.kind === 'special' && this.specialReady(self, guardBreak, now) && distance <= guardBreak.reach + 0.4) {
        if (this.canConnect(guardBreak, self, enemy, 0)) return this.specialPlan(self, guardBreak, now, 'guard break');
      }
      const heavy = tryAttack(book.heavy, 'guard damage', false);
      if (heavy) return heavy;
    }

    if (standingGuard) {
      const low = tryAttack(book.low, 'low vs stand', false);
      if (low) return low;
      const heavy = tryAttack(book.heavy, 'guard damage', false);
      if (heavy) return heavy;
    }

    const airOverhead = (): Plan | null => {
      if (!book.overhead.airAttack) return null;
      if (!self.grounded || distance < 2.2 || distance > 5.8) return null;
      return makePlan('jumpIn', now, {
        expiresTick: now + 60,
        relDir: 1,
        initialPress: BTN.Up,
        note: 'overhead jump',
      });
    };

    if (crouchGuard) {
      const overhead = tryAttack(book.overhead, 'overhead vs crouch', false);
      if (overhead) return overhead;
      const jumpOverhead = airOverhead();
      if (jumpOverhead) return jumpOverhead;
      const heavy = tryAttack(book.heavy, 'guard damage', false);
      if (heavy) return heavy;
    }

    if (enemy.crouching && this.rng.chance(0.55)) {
      const overhead = tryAttack(book.overhead, 'crouch read', false);
      if (overhead) return overhead;
      const jumpOverhead = airOverhead();
      if (jumpOverhead) return jumpOverhead;
    }

    const attackChance = clamp01(0.52 + this.profile.aggression * 0.42 + (mixup ? 0.08 : 0) + (this.blockedStreak > 0 ? -0.12 : 0));
    if (!this.rng.chance(attackChance)) return null;

    // Among the moves the current spacing can start, prefer the smallest
    // projected lane push: every drifting hit re-rolls the victim's vz, so
    // corrective and lane-neutral options keep the shared hit plane stable
    // while still applying pressure. Lunge attacks also grind the pushbox
    // while the lane is offset, so they carry a small extra cost.
    const light = book.lightChain[0] ?? book.fastestPunish;
    const candidates: Array<[MoveFacts, string]> = [
      [light, mixup ? 'pressure' : 'poke'],
      [book.forwardHeavy, 'lunge launcher'],
      [book.heavy, 'heavy launcher'],
      [book.safePoke, 'poke'],
    ];
    const gap = enemy.z - self.z;
    const scrubbing = this.laneDanger(self, enemy);
    let best: Plan | null = null;
    let bestLane = Number.POSITIVE_INFINITY;
    for (const [facts, note] of candidates) {
      if (best && facts.id === best.moveId) continue;
      const bait = mixup ? this.parryBaitDelay() : 0;
      if (!this.canConnect(facts, self, enemy, bait)) continue;
      if (!this.laneSafe(facts, self, enemy) && !(scrubbing && !facts.move.lunge)) continue;
      const laneCost = Math.abs(gap + facts.knockbackZSigned * 0.75) + (facts.move.lunge ? 0.08 : 0);
      if (laneCost >= bestLane) continue;
      const plan = this.attackPlan(self, facts, now, bait, note, book);
      if (plan) {
        best = plan;
        bestLane = laneCost;
      }
    }
    if (best) return best;

    // Danger band fallback: landing ANY connectable attack re-rolls the
    // victim's vz (a blocked hit zeroes it), which beats passivity — a
    // refused attack never stops the drift, it only delays the scrub.
    if (scrubbing) {
      const fallback = tryAttackUnfiltered(light, 'lane pressure') ?? tryAttackUnfiltered(book.heavy, 'lane pressure') ?? tryAttackUnfiltered(book.safePoke, 'lane pressure');
      if (fallback) return fallback;
    }
    return null;
  }

  private maybeJumpIn(self: FighterView, enemy: FighterView, distance: number, now: number): Plan | null {
    if (!self.grounded || self.state === 'block') return null;
    if (distance < 2.4 || distance > 6.4) return null;
    if (enemy.state === 'attack' || enemy.state === 'dash') return null;
    // A jump-in drifts across the opponent's x and ratchets the lane apart on
    // any offset; keep aerial mixups for aligned lanes.
    if (Math.abs(enemy.z - self.z) > 0.15 && distance < 5.5) return null;
    const chance = this.profile.aggression * 0.34 + (this.habitCache.blockFrequency > 0.4 ? 0.1 : 0);
    if (!this.rng.chance(chance)) return null;
    return makePlan('jumpIn', now, {
      expiresTick: now + 68,
      relDir: 1,
      initialPress: BTN.Up,
      note: 'jump in',
    });
  }

  private maybeDashIn(self: FighterView, enemy: FighterView, distance: number, now: number): Plan | null {
    if (!self.grounded || self.state === 'block' || self.dashCooldown > 0) return null;
    if (distance < 2.3 || distance > 8.5) return null;
    if (enemy.state === 'attack' && enemy.moveTick < enemy.moveDuration - 12) return null;
    // A dash covers ~3 units: below that it crosses into the pushbox and the
    // overlap gets resolved along Z, ratcheting the lane apart.
    if (Math.abs(enemy.z - self.z) > 0.15 && distance < 4.4) return null;
    if (!this.rng.chance(0.35 + this.profile.aggression * 0.4)) return null;
    return makePlan('dashIn', now, {
      expiresTick: now + 26,
      relDir: 1,
      initialPress: BTN.Dash,
      note: 'dash in',
    });
  }

  private spacingPlan(
    self: FighterView,
    enemy: FighterView,
    distance: number,
    book: MoveBook,
    now: number,
  ): Plan {
    const ideal = this.idealRange(book);
    const cornered = this.isCornered(self, enemy);
    const retreatDir: -1 | 1 = enemy.x >= self.x ? -1 : 1;

    if (distance < ideal - 0.35) {
      if (this.retreatAllowed(self, retreatDir) && !cornered) {
        return makePlan('retreat', now, {
          expiresTick: now + this.rng.int(5, 10),
          relDir: retreatDir,
          note: 'retreat',
        });
      }
      // Backed into a corner: block or jump over the opponent instead of
      // walking into the wall.
      if (this.rng.chance(0.45)) {
        return makePlan('jumpIn', now, {
          expiresTick: now + 55,
          relDir: 1,
          initialPress: BTN.Up,
          note: 'corner escape',
        });
      }
      return this.blockPlan(self, now, this.guardAgainstHabits(), 14, false);
    }

    if (distance > ideal + 0.25) {
      const baiting = this.habitCache.whiffRate > 0.36 && distance > this.habitCache.preferredRange - 0.2;
      if (baiting && this.rng.chance(0.25)) {
        return makePlan('bait', now, {
          expiresTick: now + this.rng.int(5, 10),
          relDir: retreatDir,
          note: 'bait whiff',
        });
      }
      return makePlan('approach', now, {
        expiresTick: now + this.rng.int(5, 11),
        relDir: 1,
        note: 'approach',
      });
    }

    return makePlan('spacing', now, {
      expiresTick: now + this.rng.int(4, 9),
      relDir: 0,
      note: 'spacing',
    });
  }

  /**
   * Lane-only safety: a move whose knockback cannot push the victim out of
   * the shared 2.5D hit plane. FighterSim does not damp Z knockback velocity,
   * so a landed hit with non-zero vz makes the victim drift forever and, once
   * the lane gap exceeds the hurtbox sum, every attack in the match whiffs.
   */
  private zSafe(facts: MoveFacts): boolean {
    return facts.knockbackZ < 0.05;
  }

  /**
   * Lane-aware gate for attacks.
   *
   * A lane-drifting move (roster normals carry a seeded +/-0.18 z knockback)
   * makes the victim drift forever — FighterSim never damps vz — and a lane
   * gap beyond ~0.7 world units whiffs every attack in the match. But refusing
   * to attack also stops the scrubbing, because *every* landed hit re-rolls
   * vz and z-zero specials set it to 0. The gate therefore keeps the walk
   * bounded instead of trying to freeze it:
   * - lane-neutral moves (|kbz| < 0.05) are always fine;
   * - a victim pinned at the arena clamp absorbs the drift;
   * - corrective drift (closing an existing gap) is always welcome;
   * - near-aligned lanes tolerate any drift: exchange frequency scrubs vz and
   *   the induced walk stays inside the connect tolerance;
   * - beyond that only corrective or lane-neutral attacks may fire, which
   *   freezes the walk at a range where specials still connect.
   */
  private laneSafe(facts: MoveFacts, self: FighterView, enemy: FighterView): boolean {
    // No attack may grind the pushbox while the lane is offset: the grind
    // ratchets the lane apart far faster than knockback drift ever could.
    if (!this.grindSafe(facts, self, enemy)) return false;
    const kbz = facts.knockbackZSigned;
    const gap = enemy.z - self.z;
    const absGap = Math.abs(gap);
    if (this.zSafe(facts)) return true;
    if (kbz > 0 ? enemy.z >= ARENA.maxZ - 0.02 : enemy.z <= ARENA.minZ + 0.02) return true;
    // Corrective: the induced drift closes the gap and reconnects melee.
    if (kbz * gap < -0.015) return true;
    if (absGap > 0.15) {
      // Offset lane: never sustain or grow the walk. Every landed hit re-rolls
      // vz and blocked hits zero it, so only re-rolls that SLOW the current
      // drift may fire (the attack ranking below picks them); a frozen drift
      // may restart only inside the projectile scrub tolerance, which keeps
      // the lane forever scrubbable.
      if (Math.abs(enemy.vz) <= 0.02) return absGap + Math.abs(kbz) * 1.2 < 0.6;
      return Math.abs(kbz) < Math.abs(enemy.vz) - 0.005;
    }
    // Near-aligned: a fresh drift is fine while one second of it stays inside
    // the scrub tolerance (roster normals carry up to 0.18 z knockback, so
    // this gate only trims the most violent pushes at the edge).
    return absGap + Math.abs(kbz) * 1.2 < 0.6;
  }

  /** Lane offset in the band where drift must be actively scrubbed. */
  private laneDanger(self: FighterView, enemy: FighterView): boolean {
    const gap = Math.abs(enemy.z - self.z);
    return gap > 0.15 && gap < 0.8;
  }

  /**
   * Pushbox grind gate.
   *
   * Battle.separateFighters resolves 2D overlap (distance < 1.12) along the
   * (x,z) normal. With a lane offset the shove is mostly Z, and a drifting
   * hit landed point-blank grinds through the attacker's whole recovery (the
   * attacker cannot act) — a dozen ticks of that ratchets the lane apart
   * permanently. So while the lane is offset, the active frames must be
   * reachable from OUTSIDE the push radius, counting lunge travel.
   */
  private grindSafe(facts: MoveFacts, self: FighterView, enemy: FighterView): boolean {
    const zgap = Math.abs(enemy.z - self.z);
    if (zgap <= 0.01) return true;
    let travel = 0;
    if (facts.move.lunge) {
      for (const h of facts.move.hits) travel = Math.max(travel, this.lungeTravelAt(facts.move, h.end));
    }
    const distance = Math.abs(enemy.x - self.x);
    return distance - travel >= 1.2;
  }

  /**
   * Exact hitbox prediction using the combat geometry. Uses the delayed enemy
   * observation plus observed velocities, so it is no more information than a
   * human reading spacing and movement. Returns true if any active frame of the
   * move would touch the opponent's predicted hurtboxes.
   */
  private canConnect(facts: MoveFacts, self: FighterView, enemy: FighterView, extraDelay = 0): boolean {
    const move = facts.move;
    if (move.hits.length === 0) return false;
    const gravity = PHYSICS.gravity;
    for (const hit of move.hits) {
      const samples = [hit.start, Math.floor((hit.start + hit.end) / 2), hit.end];
      for (const tick of samples) {
        const eta = Math.max(0, tick + extraDelay);
        const t = eta / 60;
        const lunge = this.lungeTravelAt(move, tick);
        const selfVx = clamp(self.vx, -self.runSpeed, self.runSpeed);
        let selfX = self.x + selfVx * t + self.facing * lunge;
        let selfY = self.grounded ? self.y : self.y + self.vy * t + 0.5 * gravity * t * t;
        // Jumping specials (slam/meteor) rise from the lunge start; without
        // modelling the arc every dive looks like it hits a standing foe when
        // the real strike lands several units above their head.
        if (move.lunge && move.lunge.vertical !== undefined && tick >= move.lunge.tick) {
          const dt = (tick - move.lunge.tick) / 60;
          selfY = Math.max(0, self.y + move.lunge.vertical * dt + 0.5 * gravity * dt * dt);
        }
        const enemyX = enemy.x + enemy.vx * t;
        const enemyY = enemy.grounded ? 0 : Math.max(0, enemy.y + enemy.vy * t + 0.5 * gravity * t * t);

        // Battle.separateFighters keeps a ~0.56 pushbox gap. Without modelling
        // it, a running jab would predict itself crossing through the opponent
        // and be scored as a whiff at point-blank range.
        if (Math.abs(selfY - enemyY) < 2.2) {
          if (self.facing === 1 && selfX > enemyX - 0.56) selfX = enemyX - 0.56;
          if (self.facing === -1 && selfX < enemyX + 0.56) selfX = enemyX + 0.56;
        }

        const hurt: HurtState = {
          x: enemyX,
          y: enemyY,
          z: enemy.z,
          crouching: enemy.crouching,
          airborne: enemy.airborne,
          knockdown: enemy.state === 'knockdown',
        };
        const attacker = { x: selfX, y: Math.max(0, selfY), z: self.z, facing: self.facing };
        if (testAttack(hit, attacker, hurt)) return true;
      }
    }
    return false;
  }

  private lungeTravelAt(move: MoveDef, tick: number): number {
    if (!move.lunge) return 0;
    const elapsed = Math.min(Math.max(tick - move.lunge.tick, 0), move.lunge.ticks);
    return (move.lunge.speed * elapsed) / 60;
  }

  private idealRange(book: MoveBook): number {
    let ideal = book.idealRange;
    const h = this.habitCache;
    const adapt = this.profile.adaptation;
    if (h.whiffRate > 0.42) ideal = clamp(Math.max(ideal, h.preferredRange - 0.05), 1.1, 2.3);
    if (h.jumpFrequency > 0.35) ideal = clamp(Math.min(ideal, book.antiAir.reach - 0.35), 1.1, 1.8);
    if (h.blockFrequency > 0.45) ideal = Math.max(1.0, ideal - 0.15);
    if (h.aggression > 0.65) ideal += 0.1 * adapt;
    if (h.stationaryRatio > 0.55) ideal = Math.min(ideal, 1.8);
    return clamp(ideal, 1.0, 2.4);
  }

  private guardAgainstHabits(): 'stand' | 'crouch' {
    return this.habitCache.crouchBlockRatio > 0.55 ? 'crouch' : 'stand';
  }

  // -------------------------------------------------------------------------
  // Input synthesis
  // -------------------------------------------------------------------------

  private synthesize(self: FighterView, delayed: Snapshot, now: number, book: MoveBook): RawInput {
    const plan = this.plan;
    if (!plan) return this.commitNeutral();

    let hold = plan.hold;
    let press = 0;
    let screenDir: -1 | 0 | 1 = 0;

    switch (plan.kind) {
      case 'block':
        hold = BTN.Block | (plan.guard === 'crouch' ? BTN.Down : 0);
        break;
      case 'charge':
        hold = BTN.Charge;
        break;
      case 'guardDrop':
      case 'neutral':
      case 'transform':
      case 'ultimate':
        hold = plan.hold;
        break;
      case 'attack':
      case 'special':
        press |= this.comboPress(self, delayed.enemy, plan, book);
        break;
      case 'jumpIn':
        screenDir = self.facing;
        if (!plan.jumpAttackFired && self.airborne && self.y > 0.45) {
          const distance = Math.abs(delayed.enemy.x - self.x);
          const air = this.chooseAirAttack(self, delayed.enemy, distance, book);
          if (air && self.state !== 'attack') {
            press |= air.buttonMask;
            plan.jumpAttackFired = true;
          }
        }
        break;
      case 'dashIn':
        screenDir = self.facing;
        if (!plan.dashAttackFired && now >= plan.pressAt + 12 && self.state !== 'dash') {
          const distance = Math.abs(delayed.enemy.x - self.x);
          const light = book.lightChain[0] ?? book.safePoke;
          if (
            distance <= light.reach + 0.55 &&
            this.laneSafe(light, self, delayed.enemy) &&
            this.canConnect(light, self, delayed.enemy, 0)
          ) {
            press |= light.buttonMask;
            plan.dashAttackFired = true;
          }
        }
        break;
      case 'dashOut':
        screenDir = self.facing === 1 ? -1 : 1;
        break;
      case 'escape':
        screenDir = (plan.relDir * self.facing) as -1 | 0 | 1;
        break;
      case 'approach':
      case 'spacing':
      case 'retreat':
      case 'bait':
        screenDir = this.movementDir(self, delayed, plan, book);
        break;
      default:
        break;
    }

    if (plan.kind === 'attack' && now < plan.pressAt && self.state !== 'attack') {
      screenDir = 0;
    }

    if (screenDir !== 0) {
      hold |= screenDir > 0 ? BTN.Right : BTN.Left;
    }

    if (!plan.initialFired && now >= plan.pressAt) {
      press |= plan.initialPress;
      plan.initialFired = true;
    }
    // Direction/Down requirements are part of the press mask; hold them for
    // the press tick so requiresForward/requiresDown select the right normal.
    hold |= press & (BTN.Left | BTN.Right | BTN.Down | BTN.Up);
    hold |= press & ACTION_BITS;
    return this.commitRaw(hold, press, screenDir);
  }

  private comboPress(self: FighterView, enemy: FighterView, plan: Plan, book: MoveBook): number {
    if (!plan.continueCombo || plan.blocked || !plan.connected) return 0;
    if (self.state !== 'attack' || !self.moveId) return 0;
    if (self.moveId === plan.lastChainedFrom) return 0;

    const facts = book.byId.get(self.moveId);
    if (!facts || !facts.chainWindow || facts.chain.length === 0) return 0;
    const [start, end] = facts.chainWindow;
    if (self.moveTick < start - 1 || self.moveTick > end - 1) return 0;

    // A light press that is buffered when a string is interrupted will start a
    // fresh light-chain opener. If that opener carries Z knockback, one leaked
    // press permanently drifts the 2.5D hit plane, so only allow light presses
    // when the character's light starter is z-safe. Ryujin's sun_jab is
    // reserved and the AI uses heavy chain branches instead.
    const lightStarter = book.lightChain[0];
    const unsafeLightStarter = (lightStarter?.knockbackZ ?? 0) >= 0.05;

    const candidates: MoveFacts[] = [];
    for (const id of facts.chain) {
      const candidate = book.byId.get(id);
      if (!candidate) continue;
      if (candidate.button !== 'light' && candidate.button !== 'heavy') continue;
      if (candidate.requiresDown || candidate.requiresForward) continue;
      if (unsafeLightStarter && candidate.button === 'light') continue;
      if (!this.laneSafe(candidate, self, enemy)) continue;
      candidates.push(candidate);
    }
    if (candidates.length === 0) return 0;

    const preferHeavy = self.comboHits - plan.comboStartHits >= 2 || self.healthRatio < 0.3 || this.rng.chance(0.25);
    const target =
      (preferHeavy ? candidates.find((m) => m.button === 'heavy') : candidates.find((m) => m.button === 'light')) ??
      candidates[0];
    if (!this.canConnect(target, self, enemy, 1)) return 0;
    plan.lastChainedFrom = self.moveId;
    return target.buttonMask;
  }

  /** Current move book for wakeup/read decisions within this tick. */
  private activeBook: MoveBook | null = null;

  private movementDir(self: FighterView, delayed: Snapshot, plan: Plan, book: MoveBook): -1 | 0 | 1 {
    const enemy = delayed.enemy;
    const forward: 1 | -1 = enemy.x >= self.x ? 1 : -1;
    const ideal = this.idealRange(book);
    let target = enemy.x - forward * ideal;

    // Battle.separateFighters resolves pushbox overlap (2D distance < 1.12)
    // along the (x,z) normal: with a small lane offset the shove is almost
    // pure Z, and Z never recovers. Widen the requested x-gap so the 2D
    // distance never drops under the push radius, absorbing one tick of
    // steering overshoot.
    const zgap = Math.abs(enemy.z - self.z);
    const pushGap = zgap >= 1.1 ? 0 : Math.sqrt(Math.max(0, 1.12 * 1.12 - zgap * zgap));
    const minGap = pushGap + 0.18;
    if (Math.abs(enemy.x - self.x) < minGap) target = self.x - forward * minGap;

    if (plan.kind === 'retreat') target = self.x - forward * 2.1;
    if (plan.kind === 'bait') target = self.x - forward * 1.1;
    if (plan.kind === 'approach') target = enemy.x - forward * Math.max(ideal, minGap);

    // Keep the target inside the arena; the steering layer also applies a
    // wall-flee force and clamps the vehicle.
    target = clamp(target, ARENA.minX + 0.7, ARENA.maxX - 0.7);
    const speed = self.airborne ? self.airSpeed : self.runSpeed;
    const result = this.spatial.steer(self.x, target, speed);
    if (Math.abs(target - self.x) < 0.08) return 0;
    return result.dir;
  }

  // -------------------------------------------------------------------------
  // Plan helpers
  // -------------------------------------------------------------------------

  private updatePlanState(self: FighterView, delayed: Snapshot): void {
    const plan = this.plan;
    if (!plan) return;
    if (plan.kind !== 'attack' && plan.kind !== 'special') return;
    if (self.state === 'attack') {
      if (self.comboHits > plan.comboStartHits) plan.connected = true;
      if (delayed.enemy.state === 'block' || delayed.enemy.blockstunTicks > 0) plan.blocked = true;
    }
  }

  private isPlanComplete(plan: Plan, self: FighterView, now: number): boolean {
    if (now >= plan.expiresTick) return true;
    switch (plan.kind) {
      case 'attack':
      case 'special':
        return now > plan.pressAt + 2 && self.state !== 'attack';
      case 'dashIn':
        return now > plan.createdTick + 15 && self.state !== 'dash';
      case 'jumpIn':
        return (self.grounded && now > plan.createdTick + 8) || now >= plan.expiresTick;
      case 'charge':
        return self.state !== 'charge' && now > plan.createdTick + 3;
      case 'transform':
        return self.state !== 'transform' && now > plan.createdTick + 80;
      case 'ultimate':
        return now > plan.createdTick + 3;
      case 'escape':
        return (self.grounded && now > plan.createdTick + 8) || now >= plan.expiresTick;
      case 'neutral':
        return now >= plan.expiresTick;
      case 'block':
        return now >= plan.expiresTick;
      default:
        return now >= plan.expiresTick;
    }
  }

  private finishPlan(now: number): void {
    const plan = this.plan;
    this.plan = null;
    if (!plan) return;
    if (plan.kind === 'attack' || plan.kind === 'special') {
      if (plan.connected) {
        this.blockedStreak = 0;
        this.nextThinkTick = now + this.rng.int(0, 4);
      } else if (plan.blocked) {
        this.blockedStreak++;
        this.nextThinkTick = now + this.rng.int(8, 18);
      } else {
        this.blockedStreak = 0;
        this.nextThinkTick = now + this.rng.int(2, 8);
      }
      return;
    }
    this.nextThinkTick = now + 1;
  }

  private isStartableNormal(facts: MoveFacts, self: FighterView, book: MoveBook): boolean {
    if (facts.kind !== 'normal') return true;
    if (facts.airAttack) {
      return self.airborne && (facts.id === book.airLight.id || facts.id === book.airHeavy.id);
    }
    if (self.airborne) return false;
    if (facts.button === 'light') return facts.id === book.lightChain[0]?.id;
    if (facts.button === 'heavy') {
      return facts.id === book.heavy.id || facts.id === book.forwardHeavy.id || facts.id === book.downHeavy.id;
    }
    return false;
  }

  private attackPlan(
    self: FighterView,
    facts: MoveFacts,
    now: number,
    delay: number,
    note: string,
    book: MoveBook,
  ): Plan | null {
    if (!this.isStartableNormal(facts, self, book)) {
      // A fresh Light press always starts lightChain[0]; a fresh Heavy press
      // can only reach the neutral/forward/down heavies. Never spend a plan on
      // a mid-chain normal that the button cannot actually start.
      return null;
    }
    let press = facts.buttonMask;
    if (facts.requiresForward) press |= self.facing === 1 ? BTN.Right : BTN.Left;
    if (facts.requiresDown) press |= BTN.Down;

    const delayTicks = Math.max(0, Math.round(delay));
    const comboRoll = this.rng.chance(clamp01(this.profile.comboChance + (this.habitCache.blockFrequency > 0.5 ? -0.15 : 0)));

    return makePlan('attack', now, {
      pressAt: now + delayTicks,
      expiresTick: now + delayTicks + facts.duration + 8,
      initialPress: press,
      moveId: facts.id,
      comboStartHits: self.comboHits,
      continueCombo: comboRoll,
      note,
    });
  }

  private parryBaitDelay(): number {
    if (this.habitCache.parryRate < 0.24) return 0;
    const lead = this.habitCache.parryTiming;
    if (lead <= 2) return 0;
    return clamp(Math.round(lead - 3), 1, 10);
  }

  private specialPlan(self: FighterView, facts: MoveFacts, now: number, note: string): Plan {
    return makePlan('special', now, {
      expiresTick: now + facts.duration + 8,
      initialPress: facts.buttonMask,
      moveId: facts.id,
      comboStartHits: self.comboHits,
      note,
    });
  }

  private backdashPlan(self: FighterView, now: number): Plan | null {
    if (self.dashCooldown > 0 || !self.grounded) return null;
    const dir: -1 | 1 = self.facing === 1 ? -1 : 1;
    if (!this.retreatAllowed(self, dir)) return null;
    return makePlan('dashOut', now, {
      expiresTick: now + 18,
      relDir: dir,
      initialPress: BTN.Dash,
      note: 'backdash',
    });
  }

  private readySpecial(self: FighterView, facts: MoveFacts | null, now: number): MoveFacts | null {
    if (!facts) return null;
    if (!self.grounded && !facts.airOk) return null;
    if (self.meter < facts.cost) return null;
    if ((self.cooldowns.get(facts.id) ?? 0) > 0) return null;
    if (now - this.lastSpecialTick < 8) return null;
    // While an ultimate window is open the meter is reserved for it.
    if (this.ultimateImminent) return null;
    return facts;
  }

  private specialReady(self: FighterView, facts: MoveFacts, now: number): boolean {
    return this.readySpecial(self, facts, now) !== null;
  }

  private counterSpecial(): MoveFacts | null {
    return this.activeBook?.counter ?? null;
  }

  private teleportSpecial(): MoveFacts | null {
    return this.activeBook?.teleport ?? null;
  }

  private enemySpecialReady(enemy: FighterView, facts: MoveFacts): boolean {
    return (enemy.cooldowns.get(facts.id) ?? 0) <= 0 && enemy.meter >= facts.cost;
  }

  private retreatAllowed(self: FighterView, dir: -1 | 1): boolean {
    const target = self.x + dir * 1.4;
    return target > ARENA.minX + 0.9 && target < ARENA.maxX - 0.9;
  }

  private isCornered(self: FighterView, enemy: FighterView): boolean {
    const left = self.x - ARENA.minX < 1.5;
    const right = ARENA.maxX - self.x < 1.5;
    return (left && enemy.x > self.x) || (right && enemy.x < self.x);
  }

  private wakeupInput(self: FighterView, enemy: FighterView, now: number): RawInput {
    const book = this.activeBook;
    if (!this.wakeupHandled) {
      this.wakeupHandled = true;
      const reversalChance = this.profile.wakeupDiscipline * 0.45;
      const teleport = book ? book.teleport : null;
      const counter = book ? book.counter : null;
      const special = teleport ?? counter;
      if (special && this.rng.chance(reversalChance) && enemy.x - self.x !== 0) {
        if (this.specialReady(self, special, now)) {
          this.wakeupReversal = true;
          this.wakeupPressMask = special.buttonMask;
          this.wakeupPressAt = WAKEUP_TICKS - 4;
        }
      }
      if (!this.wakeupReversal) {
        const guard = this.guardAgainstHabits();
        this.wakeupPressMask = BTN.Block | (guard === 'crouch' ? BTN.Down : 0);
        this.wakeupPressAt = WAKEUP_TICKS - 4 + this.rng.int(-2, 3);
        this.wakeupPressAt = clamp(this.wakeupPressAt, WAKEUP_TICKS - 7, WAKEUP_TICKS - 1);
      }
    }

    if (self.stateTicks >= this.wakeupPressAt) {
      const mask = this.wakeupPressMask;
      if (!this.wakeupPressed) {
        this.wakeupPressed = true;
        return this.commitRaw(mask, mask, 0);
      }
      return this.commitRaw(mask, 0, 0);
    }
    return this.commitNeutral();
  }

  // -------------------------------------------------------------------------
  // Chance helpers
  // -------------------------------------------------------------------------

  private blockChance(): number {
    const h = this.habitCache;
    return clamp01(
      this.profile.blockChance +
        (h.aggression - 0.5) * 0.28 * this.profile.adaptation -
        (h.blockFrequency > 0.55 ? 0.05 : 0),
    );
  }

  private parryChance(): number {
    const h = this.habitCache;
    return clamp01(
      this.profile.parryChance +
        (h.aggression - 0.5) * 0.2 * this.profile.adaptation +
        (h.attackFrequency > 5 ? 0.05 : 0),
    );
  }

  private antiAirChance(): number {
    const h = this.habitCache;
    return clamp01(this.profile.antiAirChance + (h.jumpFrequency - 0.35) * 0.55 * this.profile.adaptation);
  }

  private punishChance(): number {
    const h = this.habitCache;
    return clamp01(this.profile.whiffPunishChance + (h.whiffRate - 0.25) * 0.3 * this.profile.adaptation);
  }

  // -------------------------------------------------------------------------
  // Raw input emission
  // -------------------------------------------------------------------------

  private commitNeutral(): RawInput {
    this.deferredPress = 0;
    this.lastRaw = NEUTRAL();
    return this.lastRaw;
  }

  private commitRaw(held: number, pressed: number, screenDir: -1 | 0 | 1): RawInput {
    let hold = held;
    let press = pressed | this.deferredPress;
    this.deferredPress = 0;

    // A human cannot generate a fresh press without releasing first. If a
    // requested action button is still down from the previous tick, release it
    // this tick and fire the press next tick.
    const conflicts = press & ACTION_BITS & this.lastRaw.held;
    if (conflicts) {
      press &= ~conflicts;
      this.deferredPress |= conflicts;
      hold &= ~conflicts;
    }

    const dirXFromHold = (hold & BTN.Right) !== 0 ? 1 : (hold & BTN.Left) !== 0 ? -1 : 0;
    const dirX = clamp(screenDir !== 0 ? screenDir : dirXFromHold, -1, 1);
    const dirY = (hold & BTN.Down) !== 0 ? 1 : (hold & BTN.Up) !== 0 ? -1 : 0;
    const raw: RawInput = { held: hold, latch: press, dirX, dirY };
    this.lastRaw = raw;
    return raw;
  }
}

/**
 * InputSource adapter.
 *
 * Usage (fixed-step loop):
 *   const ai = new AISource(battle, 1, 'ace', seed);
 *   const frame = input.makeFrame(ai); // calls ai.sample() once per tick
 *   battle.update(p1, frame);
 *
 * Do not call sample() more than once per simulation tick; the AI owns a
 * one-tick plan and a reaction-delay history.
 */
export class AISource implements InputSource {
  readonly kind = 'ai' as const;
  readonly label: string;
  readonly battle: Battle;
  readonly side: 0 | 1;
  readonly difficulty: AIDifficulty;
  readonly ai: AdaptiveAI;

  constructor(battle: Battle, side: 0 | 1, difficulty: AIDifficulty, seed?: number | string) {
    this.battle = battle;
    this.side = side;
    this.difficulty = difficulty;
    this.ai = new AdaptiveAI(side, difficulty, seed ?? `ai:${side}:${difficulty}`);
    this.label = `CPU ${this.ai.profile.label}`;
  }

  sample(): RawInput {
    return this.ai.tick(this.battle);
  }

  connected(): boolean {
    return true;
  }

  dispose(): void {
    this.ai.reset();
  }
}

export { getMoveBook };
