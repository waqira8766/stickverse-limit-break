import { ARENA, FIGHT, PHYSICS } from '../core/constants';
import { approach, clamp } from '../core/math';
import type { InputFrame } from '../input/InputFrame';
import { BTN } from '../input/InputFrame';
import { MOVE_TICKS } from '../combat/MoveTypes';
import type { MoveDef } from '../combat/MoveTypes';
import type { FighterDefinition } from './types';
import type { FormBlueprint } from './roster/Shared';

export type FighterState =
  | 'idle'
  | 'run'
  | 'crouch'
  | 'air'
  | 'dash'
  | 'block'
  | 'attack'
  | 'hitstun'
  | 'launched'
  | 'knockdown'
  | 'charge'
  | 'transform'
  | 'cinematic'
  | 'ko'
  | 'intro'
  | 'win';

export type FighterEventType =
  | 'jump'
  | 'doubleJump'
  | 'dash'
  | 'airDash'
  | 'land'
  | 'attackStart'
  | 'chain'
  | 'transformStart'
  | 'transformEnd'
  | 'formEnd'
  | 'chargeStart'
  | 'chargeTick'
  | 'blockStart'
  | 'guardBreak'
  | 'invalid'
  | 'ko'
  | 'knockdown'
  | 'wakeup';

export interface FighterEvent {
  type: FighterEventType;
  x: number;
  y: number;
  z: number;
  facing: 1 | -1;
  moveId?: string;
}

export interface CombatModifiers {
  energyCostMultiplier: number;
  cooldownMultiplier: number;
  defenseMultiplier: number;
  mobilityMultiplier: number;
  specialPowerMultiplier: number;
  meterGainMultiplier: number;
  comboCapacity: number;
}

export const DEFAULT_MODIFIERS: CombatModifiers = {
  energyCostMultiplier: 1,
  cooldownMultiplier: 1,
  defenseMultiplier: 1,
  mobilityMultiplier: 1,
  specialPowerMultiplier: 1,
  meterGainMultiplier: 1,
  comboCapacity: 0,
};

export interface KnockbackData {
  x: number;
  y: number;
  z: number;
  launch: boolean;
  hitstun: number;
  knockdown?: boolean;
}

const LOCKED = new Set<FighterState>(['hitstun', 'launched', 'knockdown', 'transform', 'cinematic', 'ko', 'intro', 'win']);
const ON_GROUND = new Set<FighterState>(['idle', 'run', 'crouch', 'block', 'charge', 'attack', 'transform', 'intro', 'win']);
/** Uniform transform wind-up shared by every fighter so form timing stays deterministic across the roster. */
const TRANSFORM_TICKS = 64;

export class FighterSim {
  readonly definition: FighterDefinition;
  readonly index: 0 | 1;
  readonly stats: FighterDefinition['stats'];

  x = 0;
  y = 0;
  z = 0;
  prevX = 0;
  prevY = 0;
  prevZ = 0;
  vx = 0;
  vy = 0;
  vz = 0;
  facing: 1 | -1 = 1;

  health: number;
  meter = 0;
  guard: number = FIGHT.guardMax;
  roundsWon = 0;

  state: FighterState = 'idle';
  stateTicks = 0;
  stateAge = 0;
  move: MoveDef | null = null;
  moveTick = 0;
  usedHits = new Set<string>();
  counterUsed = false;

  cooldowns = new Map<string, number>();
  ultimateCooldown = 0;
  transformed = false;
  transformTicks = 0;
  transformStacks = 0;
  formIndex = 0;
  availableForms = 0;
  pendingFormIndex = 0;
  private formMoveOverrides = new Map<string, MoveDef>();
  modifiers: CombatModifiers = { ...DEFAULT_MODIFIERS };
  parryCooldown = 0;
  blockTicks = 0;
  guardRegenDelay = 0;

  airJumpUsed = false;
  airDashUsed = false;
  dashTicks = 0;
  dashCooldownTicks = 0;

  hitstunTicks = 0;
  blockstunTicks = 0;
  invulnTicks = 0;
  recoveryTicks = 0;

  comboHits = 0;
  comboDamage = 0;
  comboTimer = 0;
  maxComboThisRound = 0;

  bufferedPress = 0;
  bufferTimer = 0;
  held = 0;
  axisX = 0;
  axisY = 0;
  lastInput: InputFrame | null = null;
  events: FighterEvent[] = [];
  chargeSoundTick = 0;
  /** Set for the frame the fighter leaves the ground; presentation uses it for squash. */
  justLanded = false;
  koAtTick = -1;

  constructor(definition: FighterDefinition, index: 0 | 1) {
    this.definition = definition;
    this.index = index;
    this.stats = definition.stats;
    this.health = definition.stats.maxHealth;
    this.placeAt(index === 0 ? -ARENA.startGap : ARENA.startGap, index === 0 ? 1 : -1);
    for (const id of definition.moves.keys()) this.cooldowns.set(id, 0);
  }

  get maxHealth(): number {
    return this.stats.maxHealth;
  }

  get healthRatio(): number {
    return clamp(this.health / this.maxHealth, 0, 1);
  }

  get meterRatio(): number {
    return clamp(this.meter / FIGHT.maxMeter, 0, 1);
  }

  get grounded(): boolean {
    return this.y <= 0.001;
  }

  get actionable(): boolean {
    return !LOCKED.has(this.state) && this.state !== 'dash';
  }

  get fullyActionable(): boolean {
    return ['idle', 'run', 'crouch', 'air', 'charge'].includes(this.state);
  }

  get crouching(): boolean {
    return this.state === 'crouch' || (this.state === 'block' && (this.held & BTN.Down) !== 0);
  }

  get airborne(): boolean {
    return this.y > 0.02 || this.state === 'air' || this.state === 'launched';
  }

  get inBlockState(): boolean {
    return this.state === 'block';
  }

  get canParry(): boolean {
    return this.state === 'block' && this.blockTicks <= FIGHT.parryWindowTicks && this.parryCooldown <= 0 && this.grounded;
  }

  get invulnerable(): boolean {
    if (this.invulnTicks > 0) return true;
    if (!this.move) return false;
    if (!this.move.invuln) return false;
    return this.moveTick >= this.move.invuln[0] && this.moveTick <= this.move.invuln[1];
  }

  get counterActive(): boolean {
    if (!this.move?.counterWindow || this.counterUsed) return false;
    return this.moveTick >= this.move.counterWindow[0] && this.moveTick <= this.move.counterWindow[1];
  }

  get canUltimate(): boolean {
    return this.meter >= FIGHT.ultimateCost && this.ultimateCooldown <= 0 && this.state !== 'ko' && this.state !== 'cinematic';
  }

  get canTransform(): boolean {
    if (this.availableForms <= 0 || !this.fullyActionable || !this.grounded) return false;
    if (this.meter < FIGHT.transformCost) return false;
    return true;
  }

  get form(): FormBlueprint | null {
    if (!this.transformed || this.formIndex <= 0) return null;
    return this.definition.forms?.[this.formIndex - 1] ?? null;
  }

  get speedMultiplier(): number {
    return this.form?.speedMultiplier ?? 1;
  }

  get damageMultiplier(): number {
    return this.stats.damageMultiplier * (this.form?.damageMultiplier ?? 1);
  }

  get defenseMultiplier(): number {
    return (this.form?.defenseMultiplier ?? 1) * this.modifiers.defenseMultiplier;
  }

  setModifiers(modifiers: Partial<CombatModifiers>): void {
    this.modifiers = { ...DEFAULT_MODIFIERS, ...modifiers };
  }

  setAvailableForms(count: number): void {
    this.availableForms = Math.max(0, Math.min(this.definition.forms?.length ?? 0, Math.floor(count)));
  }

  formSpecial(index: number): MoveDef | null {
    const baseId = this.definition.specials[index];
    if (!baseId) return null;
    const base = this.definition.moves.get(baseId);
    if (!base) return null;
    const form = this.form;
    if (!form || form.upgradeSpecialIndex !== index || !form.upgradedSpecialName) return base;
    const key = `${this.formIndex}:${baseId}`;
    let copy = this.formMoveOverrides.get(key);
    if (!copy) {
      const mul = form.upgradedSpecialDamageMultiplier ?? 1.2;
      copy = {
        ...base,
        name: form.upgradedSpecialName,
        hits: base.hits.map((h) => ({ ...h, damage: Math.round(h.damage * mul) })),
        abilityData: base.abilityData
          ? { ...base.abilityData, color: form.aura, accent: form.aura2 ?? base.abilityData.accent }
          : base.abilityData,
      };
      this.formMoveOverrides.set(key, copy);
    }
    return copy;
  }

  /**
   * Held-direction intent relative to the camera, mirroring InputFrame semantics
   * (dirX > 0 is screen-right). Chain variants care about screen direction, not
   * fighter-local facing — see `moveDirectionSatisfied`.
   */
  private get heldDirX(): number {
    if ((this.held & BTN.Left) !== 0 && (this.held & BTN.Right) === 0) return -1;
    if ((this.held & BTN.Right) !== 0 && (this.held & BTN.Left) === 0) return 1;
    return this.axisX;
  }

  private get heldDirY(): number {
    if ((this.held & BTN.Down) !== 0 && (this.held & BTN.Up) === 0) return 1;
    if ((this.held & BTN.Up) !== 0 && (this.held & BTN.Down) === 0) return -1;
    return this.axisY;
  }

  /**
   * True when `move` is the opponent-side forward variant: the fighter is on the
   * left of the opponent and holding right, or on the right holding left. A
   * fighter teleported behind the opponent therefore cancels "forward", exactly
   * like a fresh FORWARD + HEAVY press would.
   */
  get facingForwardHeld(): boolean {
    return this.heldDirX * this.facing > MOVE_TICKS.directionTolerance;
  }

  /** True when the down variant is armed (crouch-held sweep). */
  get facingDownHeld(): boolean {
    return this.heldDirY > MOVE_TICKS.directionTolerance;
  }

  /** True when every `requires*` flag on `move` is satisfied by the held direction. */
  moveDirectionSatisfied(move: MoveDef): boolean {
    if (move.requiresForward && !this.facingForwardHeld) return false;
    if (move.requiresDown && !this.facingDownHeld) return false;
    return true;
  }

  placeAt(x: number, facing: 1 | -1): void {
    this.x = clamp(x, ARENA.minX, ARENA.maxX);
    this.prevX = this.x;
    this.y = 0;
    this.z = 0;
    this.prevY = 0;
    this.prevZ = 0;
    this.vx = 0;
    this.vy = 0;
    this.vz = 0;
    this.facing = facing;
    this.airJumpUsed = false;
    this.airDashUsed = false;
    this.dashTicks = 0;
  }

  resetForRound(x: number, facing: 1 | -1, keepMeter: boolean): void {
    this.health = this.maxHealth;
    this.guard = FIGHT.guardMax;
    this.meter = keepMeter ? Math.max(this.meter, 20) : 0;
    this.placeAt(x, facing);
    this.state = 'intro';
    this.stateTicks = 0;
    this.stateAge = 0;
    this.move = null;
    this.moveTick = 0;
    this.usedHits.clear();
    this.counterUsed = false;
    this.bufferedPress = 0;
    this.bufferTimer = 0;
    this.transformed = false;
    this.transformTicks = 0;
    this.formIndex = 0;
    this.availableForms = 0;
    this.pendingFormIndex = 0;
    this.formMoveOverrides.clear();
    this.transformStacks = 0;
    this.parryCooldown = 0;
    this.blockTicks = 0;
    this.guardRegenDelay = 0;
    this.hitstunTicks = 0;
    this.blockstunTicks = 0;
    this.invulnTicks = 0;
    this.comboHits = 0;
    this.comboDamage = 0;
    this.comboTimer = 0;
    this.maxComboThisRound = 0;
    this.justLanded = false;
    this.koAtTick = -1;
    for (const key of this.cooldowns.keys()) this.cooldowns.set(key, 0);
    this.ultimateCooldown = 0;
    this.events.length = 0;
  }

  observeInput(frame: InputFrame): void {
    this.lastInput = frame;
    this.held = frame.held;
    this.axisX = frame.dirX;
    this.axisY = frame.dirY;
    if (frame.pressed) {
      this.bufferedPress |= frame.pressed;
      this.bufferTimer = FIGHT.inputBufferTicks;
    }
  }

  /** Called while the world is in hitstop, so inputs aren't lost in the freeze. */
  cacheInputOnly(frame: InputFrame): void {
    this.lastInput = frame;
    this.held = frame.held;
    this.axisX = frame.dirX;
    this.axisY = frame.dirY;
    if (frame.pressed) {
      this.bufferedPress |= frame.pressed;
      this.bufferTimer = FIGHT.inputBufferTicks;
    }
  }

  consume(mask: number): void {
    this.bufferedPress &= ~mask;
  }

  private hasBuffered(mask: number): boolean {
    return (this.bufferedPress & mask) !== 0;
  }

  gainMeter(amount: number): void {
    this.meter = clamp(this.meter + amount * this.stats.meterGainMultiplier * this.modifiers.meterGainMultiplier, 0, FIGHT.maxMeter);
  }

  simulate(opponent: FighterSim): void {
    this.prevX = this.x;
    this.prevY = this.y;
    this.prevZ = this.z;
    this.stateAge++;
    this.stateTicks++;
    this.justLanded = false;

    this.tickTimers();
    this.updateFacing(opponent);

    if (this.bufferTimer > 0) {
      this.bufferTimer--;
      if (this.bufferTimer <= 0) this.bufferedPress = 0;
    }

    if (this.state === 'ko' || this.state === 'cinematic') {
      this.integrate();
      return;
    }

    if (this.state === 'intro') {
      this.integrate();
      return;
    }

    if (this.state === 'transform') {
      if (this.stateTicks >= TRANSFORM_TICKS) this.completeTransform();
      this.integrate();
      return;
    }

    if (this.state === 'hitstun') {
      this.hitstunTicks--;
      if (this.hitstunTicks <= 0) {
        this.state = this.grounded ? 'idle' : 'air';
        this.stateTicks = 0;
      }
      this.integrate();
      return;
    }

    if (this.state === 'launched') {
      this.hitstunTicks--;
      this.integrate();
      if (this.grounded && this.vy <= 0) this.landFromLauncher();
      return;
    }

    if (this.state === 'knockdown') {
      if (this.stateTicks >= 44) {
        this.state = 'idle';
        this.stateTicks = 0;
        this.vz = 0;
        this.z = clamp(this.z, -1.1, 1.1);
        this.invulnTicks = Math.max(this.invulnTicks, 8);
        this.pushEvent('wakeup');
      }
      this.integrate();
      return;
    }

    if (this.state === 'win') {
      this.integrate();
      return;
    }

    if (this.state === 'attack') {
      this.simulateAttack(opponent);
      this.integrate();
      return;
    }

    if (this.state === 'dash') {
      this.dashTicks--;
      if (this.dashTicks <= 0) {
        this.state = this.grounded ? 'idle' : 'air';
        this.stateTicks = 0;
        this.vx *= 0.35;
      }
      this.integrate();
      return;
    }

    if (this.state === 'block') {
      this.simulateBlock(opponent);
      this.integrate();
      return;
    }

    this.simulateFree(opponent);
    this.integrate();
  }

  private tickTimers(): void {
    for (const [id, value] of this.cooldowns) {
      if (value > 0) this.cooldowns.set(id, Math.max(0, value - 1));
    }
    if (this.ultimateCooldown > 0) this.ultimateCooldown--;
    if (this.parryCooldown > 0) this.parryCooldown--;
    if (this.invulnTicks > 0) this.invulnTicks--;
    if (this.blockstunTicks > 0) this.blockstunTicks--;
    if (this.recoveryTicks > 0) this.recoveryTicks--;
    if (this.comboTimer > 0) {
      this.comboTimer--;
      if (this.comboTimer === 0) {
        this.comboHits = 0;
        this.comboDamage = 0;
      }
    }
    if (this.transformed) {
      this.transformTicks--;
      if (this.transformTicks <= 0) {
        this.transformed = false;
        this.formIndex = 0;
        // Drop the per-form special cache on expiry. Keys are form-scoped so this is
        // not a correctness fix, but it bounds the map to one form's lifetime.
        this.formMoveOverrides.clear();
        this.transformTicks = 0;
        this.pushEvent('formEnd');
      }
    }
    if (this.guard < FIGHT.guardMax) {
      if (this.guardRegenDelay > 0) this.guardRegenDelay--;
      else this.guard = Math.min(FIGHT.guardMax, this.guard + FIGHT.guardRegenPerTick);
    }
    if (!this.grounded) {
      // Slow meter trickle for extended aerial play is intentionally absent.
    }
    if (this.state !== 'attack' && this.move) {
      this.move = null;
      this.usedHits.clear();
    }
  }

  private updateFacing(opponent: FighterSim): void {
    if (['attack', 'hitstun', 'launched', 'knockdown', 'dash', 'cinematic', 'ko'].includes(this.state)) return;
    if (Math.abs(opponent.x - this.x) < 0.001) return;
    this.facing = opponent.x >= this.x ? 1 : -1;
  }

  private simulateFree(opponent: FighterSim): void {
    if (this.tryGroundActions(opponent)) return;
    if (this.state === 'charge' && !(this.held & BTN.Charge)) {
      this.state = 'idle';
      this.stateTicks = 0;
    }
    if (this.grounded && (this.held & BTN.Block)) {
      this.enterBlock();
      return;
    }
    if (this.grounded && (this.held & BTN.Charge)) {
      if (this.state !== 'charge') {
        this.state = 'charge';
        this.stateTicks = 0;
        this.vx = 0;
        this.pushEvent('chargeStart');
      }
      this.vx = approach(this.vx, 0, 0.6);
      return;
    }
    if (this.state === 'charge') {
      this.vx = approach(this.vx, 0, 0.6);
      return;
    }

    const down = (this.held & BTN.Down) !== 0;
    const moving = Math.abs(this.axisX) > 0.18;
    if (this.grounded) {
      if (down) {
        this.state = 'crouch';
        const speed = this.axisX * PHYSICS.crouchSpeed;
        this.vx = approach(this.vx, speed, 25 / 60);
      } else if (moving) {
        this.state = 'run';
        this.vx = approach(this.vx, this.axisX * this.stats.runSpeed * this.speedMultiplier * this.modifiers.mobilityMultiplier, 0.62);
      } else {
        this.state = 'idle';
        this.vx = approach(this.vx, 0, 0.9);
      }
    } else {
      this.state = 'air';
      if (moving) this.vx = approach(this.vx, this.axisX * this.stats.airSpeed * this.speedMultiplier * this.modifiers.mobilityMultiplier, 0.42);
    }
  }

  private tryGroundActions(opponent: FighterSim): boolean {
    const pressed = this.bufferedPress;
    if (!pressed) return false;

    if (pressed & BTN.Transform && this.canTransform) {
      this.startTransform();
      return true;
    }

    if (pressed & BTN.Dash && this.dashCooldownTicks <= 0) {
      if (this.grounded || !this.airDashUsed) {
        this.startDash();
        return true;
      }
    }

    if (pressed & BTN.Up) {
      if (this.grounded) {
        this.startJump(false);
        return true;
      }
      if (!this.airJumpUsed) {
        this.startJump(true);
        return true;
      }
    }

    if (pressed & (BTN.Special1 | BTN.Special2 | BTN.Special3 | BTN.Special4)) {
      if (this.trySpecial()) return true;
    }

    if (pressed & BTN.Light) {
      this.startNormal('light');
      return true;
    }
    if (pressed & BTN.Heavy) {
      this.startNormal('heavy');
      return true;
    }

    return false;
  }

  private simulateBlock(opponent: FighterSim): void {
    this.blockTicks++;
    this.vx = approach(this.vx, 0, 1.2);
    if (!(this.held & BTN.Block)) {
      this.state = 'idle';
      this.blockTicks = 0;
      return;
    }
    if (this.blockstunTicks > 0) {
      this.blockstunTicks--;
      return;
    }
    // Blocking can be cancelled by a special, but not by a normal (guard drop required).
    if (this.hasBuffered(BTN.Special1 | BTN.Special2 | BTN.Special3 | BTN.Special4)) {
      if (this.trySpecial()) return;
    }
    if (this.hasBuffered(BTN.Dash) && this.dashCooldownTicks <= 0 && this.grounded) {
      this.startDash();
    }
  }

  private enterBlock(): void {
    const wasBlocking = this.state === 'block';
    this.state = 'block';
    if (!wasBlocking) {
      this.blockTicks = 0;
      this.parryCooldown = 0;
      this.pushEvent('blockStart');
    }
    this.vx = 0;
    this.consume(BTN.Block);
  }

  private simulateAttack(opponent: FighterSim): void {
    if (!this.move) {
      this.state = this.grounded ? 'idle' : 'air';
      return;
    }
    const move = this.move;
    if (this.hasBuffered(BTN.Light | BTN.Heavy) && this.canChainNow(move)) {
      const button = this.hasBuffered(BTN.Light) ? 'light' : 'heavy';
      const nextId = this.pickChain(move, button);
      if (nextId) {
        const next = this.definition.moves.get(nextId);
        if (next) {
          this.startMove(next, 'chain');
          return;
        }
      }
      // The cancel was requested but the held direction selects no variant (for
      // example a light tap during n3, which only authors the forward heavy). Without
      // this the press stays buffered and retries every remaining chain tick.
      this.consume(BTN.Light | BTN.Heavy);
    }
    if (this.hasBuffered(BTN.Special1 | BTN.Special2 | BTN.Special3 | BTN.Special4) && this.canChainNow(move)) {
      if (this.trySpecial()) return;
    }
    if (this.hasBuffered(BTN.Dash) && this.dashCooldownTicks <= 0 && this.canChainNow(move)) {
      this.startDash();
      return;
    }

    if (move.lunge) {
      const start = move.lunge.tick;
      const end = move.lunge.tick + move.lunge.ticks;
      if (this.moveTick >= start && this.moveTick < end) {
        this.vx = this.facing * move.lunge.speed;
        if (move.lunge.vertical !== undefined && this.moveTick === start) this.vy = move.lunge.vertical;
      }
    }

    this.moveTick++;
    if (this.moveTick >= move.duration) {
      this.finishMove();
    }
  }

  private canChainNow(move: MoveDef): boolean {
    if (!move.chainWindow) return false;
    return this.moveTick >= move.chainWindow[0] && this.moveTick <= move.chainWindow[1];
  }

  /**
   * Chain candidates for `move` under `button`, in authored order.
   *
   * Frame data authors neutral cancels and directional variants on the same
   * window (n1 lists n2 *and* n3, n2 lists neutral n3 *and* forward n4). Direction
   * is a preference, never a lock-out:
   *  - a candidate whose `requires*` flags are satisfied is offered first;
   *  - a neutral candidate is offered if no variant ahead of it resolved (e.g. n4
   *    is refused because the chain press happened while still crouching);
   *  - a candidate whose direction is *not* satisfied is skipped (networked/analog
   *    drift can never fire a variant nobody asked for);
   *  - air-only follow-ups are unreachable from the ground.
   *
   * This keeps n0→n1→n2 and heavy cancels reachable while the player walks forward,
   * and makes n3→n4 the reward for committing FORWARD + HEAVY in n3's window.
   */
  chainOptions(move: MoveDef, button: 'light' | 'heavy'): readonly MoveDef[] {
    if (!move.chain) return [];
    const variants: MoveDef[] = [];
    const neutrals: MoveDef[] = [];
    for (const id of move.chain) {
      const candidate = this.definition.moves.get(id);
      if (!candidate) continue;
      if (candidate.button !== button) continue;
      if (candidate.airAttack && this.grounded) continue;
      if (variants.some((entry) => entry.id === candidate.id) || neutrals.some((entry) => entry.id === candidate.id)) continue;
      const directional = candidate.requiresForward === true || candidate.requiresDown === true;
      if (directional) {
        // A denied variant (forward not held) never fires; the neutral stays as fallback.
        if (this.moveDirectionSatisfied(candidate)) variants.push(candidate);
      } else {
        neutrals.push(candidate);
      }
    }
    return variants.length > 0 ? [...variants, ...neutrals] : neutrals;
  }

  private pickChain(move: MoveDef, button: 'light' | 'heavy'): string | null {
    return this.chainOptions(move, button)[0]?.id ?? null;
  }

  private finishMove(): void {
    this.move = null;
    this.moveTick = 0;
    this.usedHits.clear();
    this.state = this.grounded ? 'idle' : 'air';
    this.stateTicks = 0;
  }

  private startNormal(button: 'light' | 'heavy'): void {
    const set = this.definition.normalSet;
    let id: string;
    if (!this.grounded) {
      id = button === 'light' ? set.airLight : set.airHeavy;
    } else if (button === 'heavy') {
      if ((this.held & BTN.Down) !== 0) id = set.downHeavy;
      else if ((this.held & BTN.Right) !== 0 || (this.held & BTN.Left) !== 0) id = set.forwardHeavy;
      else id = set.heavy;
    } else {
      id = set.lightChain[0];
    }
    const move = this.definition.moves.get(id);
    if (!move) return;
    this.startMove(move, 'starter');
    this.consume(button === 'light' ? BTN.Light : BTN.Heavy);
  }

  private trySpecial(): boolean {
    const buttons = [BTN.Special1, BTN.Special2, BTN.Special3, BTN.Special4] as const;
    for (let i = 0; i < buttons.length; i++) {
      const bit = buttons[i];
      if (!this.hasBuffered(bit)) continue;
      const id = this.definition.specials[i];
      const move = this.formSpecial(i);
      if (!move) continue;
      if (!this.grounded && !move.airOk) {
        this.pushEvent('invalid');
        continue;
      }
      if ((this.cooldowns.get(move.id) ?? 0) > 0) {
        this.pushEvent('invalid');
        continue;
      }
      const cost = Math.max(0, Math.round(move.cost * this.modifiers.energyCostMultiplier));
      if (this.meter < cost) {
        this.pushEvent('invalid');
        continue;
      }
      this.consume(bit);
      this.startMove({ ...move, cost }, 'special');
      return true;
    }
    return false;
  }

  startMove(move: MoveDef, reason: 'starter' | 'chain' | 'special' | 'ability'): void {
    this.move = move;
    this.moveTick = 0;
    this.usedHits.clear();
    this.counterUsed = false;
    this.state = 'attack';
    this.stateTicks = 0;
    this.vx = this.facing * Math.min(this.vx, this.stats.runSpeed);
    if (move.kind === 'special') {
      this.meter = Math.max(0, this.meter - move.cost);
      this.cooldowns.set(move.id, Math.max(30, Math.round(move.cooldown * this.modifiers.cooldownMultiplier)));
      this.gainMeter(0);
    }
    this.bufferedPress = 0;
    this.bufferTimer = 0;
    this.pushEvent(reason === 'chain' ? 'chain' : 'attackStart', move.id);
  }

  private startDash(): void {
    const direction = (this.held & BTN.Left) !== 0 ? -1 : (this.held & BTN.Right) !== 0 ? 1 : this.axisX < -0.2 ? -1 : this.axisX > 0.2 ? 1 : this.facing;
    this.state = 'dash';
    this.stateTicks = 0;
    this.dashTicks = this.grounded ? PHYSICS.dashTicks : PHYSICS.airDashTicks;
    this.dashCooldownTicks = PHYSICS.dashCooldownTicks;
    this.vx = direction * PHYSICS.dashSpeed * (0.85 + this.speedMultiplier * 0.15);
    if (!this.grounded) {
      this.airDashUsed = true;
      this.vy = Math.min(this.vy, 3.2);
      this.pushEvent('airDash');
    } else {
      this.pushEvent('dash');
    }
    this.consume(BTN.Dash);
  }

  private startJump(doubleJump: boolean): void {
    this.y = Math.max(this.y, 0.02);
    this.vy = (doubleJump ? PHYSICS.doubleJumpVelocity : this.stats.jumpVelocity) * (this.form?.jumpMultiplier ?? 1);
    this.state = 'air';
    this.stateTicks = 0;
    if (doubleJump) {
      this.airJumpUsed = true;
      this.pushEvent('doubleJump');
    } else {
      this.airJumpUsed = false;
      this.airDashUsed = false;
      this.pushEvent('jump');
    }
    this.consume(BTN.Up);
  }

  private startTransform(): void {
    if (!this.canTransform) return;
    const next = this.transformed
      ? (this.formIndex % this.availableForms) + 1
      : 1;
    this.meter = Math.max(0, this.meter - FIGHT.transformCost);
    this.pendingFormIndex = next;
    this.state = 'transform';
    this.stateTicks = 0;
    this.vx = 0;
    this.vy = 0;
    this.invulnTicks = 26;
    this.bufferedPress = 0;
    this.bufferTimer = 0;
    // The move-list/hud reads the transform event's moveId as the active form id
    // so the banner and the replacement special agree on which form is live.
    this.pushEvent('transformStart', this.definition.forms?.[next - 1]?.name ?? undefined);
  }

  /**
   * Applies the queued form after the wind-up. Used by the transform state and by
   * recovery paths that interrupt it (KO), so `transformed` never lags the state.
   * Clamps the queued index so an unlock change mid-wind-up cannot point past the
   * available forms (which would leave `form` null while `transformed` is true).
   */
  private completeTransform(): void {
    const maxForm = this.availableForms > 0 ? this.availableForms : 1;
    const queued = clamp(this.pendingFormIndex || 1, 1, maxForm);
    this.state = this.grounded ? 'idle' : 'air';
    this.stateTicks = 0;
    this.transformed = true;
    this.formIndex = queued;
    this.transformTicks = this.form?.duration ?? FIGHT.transformDuration;
    this.transformStacks++;
    this.invulnTicks = Math.max(this.invulnTicks, 4);
    this.pushEvent('transformEnd');
  }

  private integrate(): void {
    this.x += this.vx / 60;
    this.y += this.vy / 60;
    this.z += this.vz / 60;
    // The z lane is depth, not a second runway. Knockback may nudge it, but
    // without damping every normal leaves a permanent lane offset and both
    // fighters stop connecting (the AI mitigation was only a band-aid).
    this.vz = approach(this.vz, 0, this.grounded ? 1.1 : 0.12);

    if (this.y > 0 || this.vy > 0) {
      this.vy += PHYSICS.gravity / 60;
    }

    if (this.y <= 0) {
      const wasAir = this.y < -0.0001 || this.state === 'air' || this.state === 'launched';
      this.y = 0;
      if (this.vy < 0) this.vy = 0;
      if (wasAir) {
        this.justLanded = true;
        if (this.state === 'launched') {
          this.landFromLauncher();
        } else if (this.state !== 'ko') {
          if (this.state === 'attack') {
            const airAttack = this.move?.airAttack;
            if (airAttack) this.finishMove();
          }
          if (this.state === 'air' || this.state === 'dash') {
            this.state = 'idle';
            this.stateTicks = 0;
            this.recoveryTicks = 4;
          }
          this.pushEvent('land');
          this.airJumpUsed = false;
          this.airDashUsed = false;
        }
      }
    } else {
      this.state = this.state === 'attack' || this.state === 'hitstun' || this.state === 'launched' || this.state === 'ko' ? this.state : 'air';
    }

    if (this.dashCooldownTicks > 0) this.dashCooldownTicks--;

    if (this.state === 'charge' && this.grounded) {
      this.meter = clamp(this.meter + FIGHT.chargePerTick, 0, FIGHT.maxMeter);
      this.vx = approach(this.vx, 0, 1.5);
      if (this.stateAge % 8 === 0) this.pushEvent('chargeTick');
      if (!(this.held & BTN.Charge)) {
        this.state = 'idle';
        this.stateTicks = 0;
      }
    }

    this.x = clamp(this.x, ARENA.minX, ARENA.maxX);
    this.z = clamp(this.z, ARENA.minZ, ARENA.maxZ);
  }

  private landFromLauncher(): void {
    if (this.state === 'ko') return;
    if (this.health <= 0) {
      this.enterKO();
      return;
    }
    this.state = 'knockdown';
    this.stateTicks = 0;
    this.vy = 0;
    this.vx *= 0.25;
    this.vz = 0;
    this.z = clamp(this.z, -1.2, 1.2);
    this.pushEvent('knockdown');
  }

  /** Battle calls this when a melee/projectile hit resolves. */
  receiveDamage(amount: number): void {
    if (this.state === 'ko') return;
    this.health = Math.max(0, this.health - amount);
    this.gainMeter(FIGHT.meterOnTakeHit);
    this.guardRegenDelay = 90;
    if (this.health <= 0) this.enterKO();
  }

  enterKO(): void {
    if (this.state === 'ko') return;
    // A KO during the wind-up would otherwise leave `pendingFormIndex` queued and
    // `transformed` false, so the form would silently vanish on restart. Apply the
    // queued form first so the death state matches what the player committed to.
    if (this.state === 'transform') this.completeTransform();
    this.health = 0;
    this.state = 'ko';
    this.stateTicks = 0;
    this.move = null;
    this.pushEvent('ko');
  }

  setHitstun(hitstun: number, knockback: { x: number; y: number; z: number }, launch: boolean): void {
    if (this.state === 'ko') return;
    this.hitstunTicks = Math.max(1, hitstun);
    this.vx = knockback.x;
    this.vy = knockback.y;
    this.vz = knockback.z;
    this.state = launch ? 'launched' : 'hitstun';
    this.stateTicks = 0;
    if (launch) this.y = Math.max(this.y, 0.03);
    this.blockTicks = 0;
    this.bufferedPress = 0;
    this.bufferTimer = 0;
    this.move = null;
    this.moveTick = 0;
  }

  applyBlockPush(push: { x: number; z: number }, blockstun: number): void {
    this.blockstunTicks = Math.max(this.blockstunTicks, blockstun);
    this.vx = push.x * 0.5;
    this.vz = push.z * 0.5;
    this.guardRegenDelay = 60;
  }

  breakGuard(): void {
    this.resolveInterruptedTransform();
    this.guard = 30;
    this.hitstunTicks = 58;
    this.state = 'hitstun';
    this.stateTicks = 0;
    this.vx = -this.facing * 5;
    this.vy = 2;
    this.pushEvent('guardBreak');
  }

  triggerCounter(): void {
    this.counterUsed = true;
    this.invulnTicks = Math.max(this.invulnTicks, 18);
    this.gainMeter(10);
  }

  parrySuccess(): void {
    this.parryCooldown = FIGHT.parryCooldownTicks;
    this.invulnTicks = 12;
    this.gainMeter(FIGHT.meterOnParry);
    this.guard = Math.min(FIGHT.guardMax, this.guard + 8);
  }

  parryStunned(ticks = 28): void {
    this.resolveInterruptedTransform();
    this.hitstunTicks = ticks;
    this.state = 'hitstun';
    this.stateTicks = 0;
    this.move = null;
    this.vx = -this.facing * 2.5;
    this.vy = 1.5;
    this.bufferedPress = 0;
  }

  /**
   * Leaves the wind-up window for a fighter whose state is being overwritten by
   * stun. The queued form is dropped and the 50-meter cost is refunded so a
   * guard-break or parry during transform cannot silently burn the meter.
   */
  private resolveInterruptedTransform(): void {
    if (this.state !== 'transform') return;
    this.meter = clamp(this.meter + FIGHT.transformCost, 0, FIGHT.maxMeter);
    this.pendingFormIndex = 0;
    this.state = 'idle';
    this.stateTicks = 0;
  }

  beginCinematic(): void {
    this.meter = Math.max(0, this.meter - FIGHT.ultimateCost);
    this.ultimateCooldown = FIGHT.ultimateCooldown;
    this.state = 'cinematic';
    this.stateTicks = 0;
    this.move = null;
    this.vx = 0;
    this.vy = 0;
    this.bufferedPress = 0;
  }

  endCinematic(): void {
    if (this.state !== 'cinematic') return;
    this.state = this.grounded ? 'idle' : 'air';
    this.stateTicks = 0;
    this.invulnTicks = Math.max(this.invulnTicks, 18);
  }

  startIntro(): void {
    this.state = 'intro';
    this.stateTicks = 0;
    this.move = null;
    this.vx = 0;
    this.vy = 0;
    this.bufferedPress = 0;
    this.bufferTimer = 0;
  }

  enterWin(): void {
    this.state = 'win';
    this.stateTicks = 0;
    this.vx = 0;
    this.vy = 0;
    this.move = null;
    this.bufferedPress = 0;
  }

  addCombo(damage: number): void {
    this.comboHits++;
    this.comboDamage += damage;
    this.comboTimer = 90;
    if (this.comboHits > this.maxComboThisRound) this.maxComboThisRound = this.comboHits;
  }

  get cooldownInfo(): Array<{ id: string; remaining: number; total: number; ready: boolean }> {
    return this.definition.specials.map((id) => {
      const move = this.definition.moves.get(id)!;
      const remaining = this.cooldowns.get(id) ?? 0;
      return { id, remaining, total: move.cooldown, ready: remaining <= 0 && this.meter >= move.cost };
    });
  }

  get moveHitActive(): boolean {
    if (!this.move) return false;
    return this.move.hits.some((h) => this.moveTick >= h.start && this.moveTick <= h.end && !this.usedHits.has(h.id));
  }

  private pushEvent(type: FighterEventType, moveId?: string): void {
    this.events.push({ type, x: this.x, y: this.y, z: this.z, facing: this.facing, moveId });
  }

  drainEvents(): FighterEvent[] {
    const out = this.events;
    this.events = [];
    return out;
  }

  /** Strict state snapshot for tests and the debug API. */
  snapshot(): Record<string, number | string | boolean> {
    return {
      index: this.index,
      state: this.state,
      health: this.health,
      meter: this.meter,
      guard: this.guard,
      x: this.x,
      y: this.y,
      vx: this.vx,
      vy: this.vy,
      facing: this.facing,
      move: this.move?.id ?? '',
      moveTick: this.moveTick,
      comboHits: this.comboHits,
      transformed: this.transformed,
      roundsWon: this.roundsWon,
    };
  }
}
