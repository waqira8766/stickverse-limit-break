import type { Battle } from '../combat/Battle';
import type { FighterSim } from '../fighters/FighterSim';
import type { AbilityData } from '../combat/MoveTypes';
import { ARENA } from '../core/constants';
import { clamp } from '../core/math';
import { makeProjectile, makeZone, type ExternalHitSpec, type Projectile, type SpaceZone } from './types';

const SOLAR_HIT: ExternalHitSpec = {
  damage: 92,
  hitstun: 32,
  blockstun: 20,
  hitstop: 10,
  knockback: [8.5, 3.5, 0],
  launch: false,
  hitLevel: 'mid',
  impact: 'energy',
  chip: 0.22,
  guardDamage: 24,
};

const VOID_HIT: ExternalHitSpec = {
  damage: 58,
  hitstun: 24,
  blockstun: 14,
  hitstop: 7,
  knockback: [5, 3, 0],
  launch: false,
  hitLevel: 'mid',
  impact: 'void',
  chip: 0.18,
  guardDamage: 15,
};

/**
 * How far ahead of the opponent's centre a teleport lands. Chosen so the
 * arrival point sits just inside the special's own contact reach (~0.9) and
 * outside the push-out radius, so the follow-up swing connects without the
 * separation pass dragging the attacker back through the target.
 */
const TELEPORT_LANDING_GAP = 1.15;

/** Minimum distance a teleport leaves between the two bodies (push-out is 0.56). */
const TELEPORT_MIN_GAP = 0.75;

/** Generic projectiles must live long enough to leave the attacker's body. */
const MIN_PROJECTILE_LIFE = 24;

const finiteNumber = (value: number | undefined): value is number => typeof value === 'number' && Number.isFinite(value);

/** Beam-class projectiles are the ones a non-default `speed`/`radius` should not blunt. */
const isBeamLike = (data: AbilityData): boolean => data.kind === 'beam' || (data.element ?? '') === 'blade';

/**
 * Generic branch tuning. Roster specs occasionally carry authoring values
 * meant for a different field (e.g. a huge "radius" on a time-stop effect).
 * These bounds keep the shared layer from spawning oversized hit volumes while
 * still honouring deliberate per-fighter tuning.
 */
function projectileRadius(data: AbilityData): number {
  const fallback = data.kind === 'bomb' ? 0.62 : isBeamLike(data) ? 0.36 : 0.4;
  const beamClamp = isBeamLike(data) ? 1.0 : 1.6;
  return clamp(finiteNumber(data.radius) && data.radius > 0 ? data.radius : fallback, 0.2, beamClamp);
}

function projectileSpeed(data: AbilityData): number {
  const fallback = data.kind === 'bomb' ? 9 : data.kind === 'projectile' ? 14 : 24;
  const speed = finiteNumber(data.speed) && data.speed > 0 ? data.speed : fallback;
  return clamp(speed, 4, 40);
}

function projectileLife(data: AbilityData): number {
  const authored = finiteNumber(data.projectileLife) && data.projectileLife > 0 ? data.projectileLife : data.kind === 'bomb' ? 72 : 34;
  return Math.max(MIN_PROJECTILE_LIFE, Math.round(authored));
}

function zoneRadius(data: AbilityData): number {
  const authored = finiteNumber(data.zoneRadius) && data.zoneRadius > 0 ? data.zoneRadius : 1.6;
  return clamp(authored, 0.8, 3.4);
}

function zoneDelay(data: AbilityData): number {
  const authored = finiteNumber(data.zoneDelay) && data.zoneDelay > 0 ? data.zoneDelay : 28;
  return clamp(Math.round(authored), 6, 90);
}

/** Projectile damage keeps enough per-hit punch to read as a heavy special. */
function projectileDamage(fighter: FighterSim, data: AbilityData): number {
  const move = fighter.move;
  const firstHit = move?.hits[0];
  const fallback = Math.round((firstHit?.damage ?? 60) * 1.5);
  const authored = finiteNumber(data.damage) && data.damage > 0 ? data.damage : fallback;
  const minimum = data.kind === 'bomb' ? 60 : 40;
  return clamp(Math.round(authored), minimum, 320);
}

/** Zone bursts carry most of the special's damage; the staging swipe is retired. */
function zoneDamage(fighter: FighterSim, data: AbilityData): number {
  const move = fighter.move;
  const firstHit = move?.hits[0];
  const authored = finiteNumber(data.damage) && data.damage > 0 ? data.damage : (firstHit?.damage ?? 60);
  return clamp(Math.round(authored * 0.8), 24, 260);
}

function targetOf(battle: Battle, owner: 0 | 1): FighterSim {
  return battle.fighters[owner === 0 ? 1 : 0];
}

function sideOf(index: 0 | 1): 'left' | 'right' {
  return index === 0 ? 'left' : 'right';
}

/**
 * Scripted special-move side effects. Every action keys off integer move ticks,
 * so replays and the AI produce identical projectiles / teleports.
 */
export class AbilitySystem {
  update(battle: Battle, fighter: FighterSim, opponent: FighterSim): void {
    if (fighter.state !== 'attack' || !fighter.move) return;
    const ability = fighter.move.ability;
    if (!ability) return;
    const move = fighter.move;
    const t = fighter.moveTick;

    switch (ability) {
      case 'solar_lance':
        if (t === 22) {
          battle.spawnProjectile(
            makeProjectile({
              owner: fighter.index,
              kind: 'solar_lance',
              x: fighter.x + fighter.facing * 0.95,
              y: 1.4,
              z: fighter.z,
              vx: fighter.facing * 24,
              vy: 0,
              vz: 0,
              radius: 0.34,
              damage: SOLAR_HIT.damage,
              hitstun: SOLAR_HIT.hitstun,
              blockstun: SOLAR_HIT.blockstun,
              hitstop: SOLAR_HIT.hitstop,
              knockback: SOLAR_HIT.knockback,
              launch: false,
              hitLevel: 'mid',
              life: 28,
              maxLife: 28,
              color: fighter.definition.style.energy,
              pierce: true,
            }),
          );
          battle.emitVfx('solar_fire', fighter.x + fighter.facing * 1.05, 1.4, fighter.z, {
            dirX: fighter.facing,
            color: fighter.definition.style.energy,
            scale: 1.4,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('beam_fire', 0.9);
          battle.shake(0.35, 10);
        }
        break;

      case 'void_pulse':
        if (t === 23) {
          battle.spawnProjectile(
            makeProjectile({
              owner: fighter.index,
              kind: 'void_pulse',
              x: fighter.x + fighter.facing * 0.9,
              y: 1.35,
              z: fighter.z,
              vx: fighter.facing * 7.5,
              vy: 0,
              vz: 0,
              radius: 0.46,
              damage: VOID_HIT.damage,
              hitstun: VOID_HIT.hitstun,
              blockstun: VOID_HIT.blockstun,
              hitstop: VOID_HIT.hitstop,
              knockback: VOID_HIT.knockback,
              launch: false,
              hitLevel: 'mid',
              life: 75,
              maxLife: 75,
              color: fighter.definition.style.energy,
              pierce: false,
            }),
          );
          battle.emitVfx('void_orb_spawn', fighter.x + fighter.facing * 1.0, 1.35, fighter.z, {
            color: fighter.definition.style.energy,
            scale: 1.1,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('void_release', 0.8);
        }
        break;

      case 'collapsed_space':
        if (t === 27) {
          battle.spawnZone(
            makeZone({
              owner: fighter.index,
              kind: 'collapse',
              x: clamp(opponent.x, ARENA.minX, ARENA.maxX),
              y: 0.05,
              z: clamp(opponent.z, ARENA.minZ, ARENA.maxZ),
              radius: 1.65,
              age: 0,
              delay: 34,
              life: 110,
              color: fighter.definition.style.energy,
            }),
          );
          battle.emitVfx('void_zone_open', opponent.x, 0.1, opponent.z, {
            color: fighter.definition.style.energy,
            scale: 1.5,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('void_zone', 0.9);
        }
        break;

      case 'rift_step':
        if (t === 8) {
          this.teleportRelative(battle, fighter, opponent, false);
          battle.emitVfx('rift_enter', fighter.x, 1.2, 0, {
            color: fighter.definition.style.energy,
            scale: 1.1,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('teleport', 0.8);
        }
        if (t === 11) {
          battle.emitVfx('rift_exit', fighter.x, 1.2, 0, {
            color: fighter.definition.style.energy,
            scale: 1.2,
            side: sideOf(fighter.index),
          });
        }
        break;

      case 'afterimage_feint':
        if (t === 8) {
          this.teleportRelative(battle, fighter, opponent, true);
          battle.emitVfx('afterimage_burst', fighter.x, 1.1, 0, {
            color: fighter.definition.style.energy,
            scale: 1.2,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('teleport', 0.75);
        }
        break;

      case 'heavensfall':
        if (t === 9) {
          fighter.vy = 15.5;
          fighter.y = Math.max(fighter.y, 0.05);
          battle.emitVfx('launch_pillar', fighter.x, 0.2, fighter.z, {
            color: fighter.definition.style.energy,
            scale: 1.3,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('jump_heavy', 0.7);
        }
        if (t === 37) {
          fighter.vy = -30;
          battle.emitVfx('dive_trail', fighter.x, fighter.y + 1.2, fighter.z, {
            color: fighter.definition.style.energy,
            scale: 1.2,
            side: sideOf(fighter.index),
            dirX: 0,
            dirY: -1,
          });
        }
        if (t === 45) {
          fighter.y = 0;
          fighter.vy = 0;
          battle.emitVfx('ground_impact', fighter.x + fighter.facing * 1.4, 0.05, fighter.z, {
            color: fighter.definition.style.energy,
            scale: 2.1,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('slam', 1);
          battle.shake(1.1, 18);
        }
        break;

      case 'dragon_rush':
        if (t === 8) {
          battle.emitVfx('rush_aura', fighter.x, 1.1, 0, {
            color: fighter.definition.style.energy,
            scale: 1,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('rush_start', 0.8);
        }
        if (t === 13 || t === 18 || t === 23 || t === 28 || t === 35) {
          battle.emitVfx('flurry_swing', fighter.x + fighter.facing * 0.8, 1.4, 0, {
            color: fighter.definition.style.energy,
            scale: t === 35 ? 1.5 : 0.9,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('swing_heavy', 0.6);
          battle.afterimage(fighter.index, 1);
        }
        break;

      case 'repulsion_field':
        if (t === 4) {
          battle.emitVfx('barrier_form', fighter.x, 1.1, 0, {
            color: fighter.definition.style.energy,
            scale: 1.3,
            side: sideOf(fighter.index),
          });
          battle.emitSfx('barrier', 0.7);
        }
        break;

      default: {
        const data = move.abilityData;
        if (!data) break;
        const firstHit = move.hits[0];
        // Melee-lead specials spawn their payload on the first contact frame;
        // pure set-up specials (zone, buff, clone, stand) use the authored
        // `zoneDelay` countdown instead so the effect lands after the pose.
        const lead = firstHit?.start ?? 20;
        const trigger = ability === 'teleport' ? Math.max(1, lead - 4) : Math.max(1, lead);
        const color = data.color ?? fighter.definition.style.energy;
        const accent = data.accent ?? fighter.definition.style.accent;
        const element = String(data.element ?? 'energy');

        if (ability === 'beam' || ability === 'projectile' || ability === 'bomb') {
          // Retire the muzzle window once this special's shot is in flight. The
          // shot spawns already overlapping the target at touch range, so
          // keeping both would bill one exchange twice (16% muzzle + full shot
          // on the same tick). The check must also look ahead on the spawn tick
          // itself: Battle resolves melee before AbilitySystem spawns, so the
          // payload is not live yet when this frame's muzzle test would run.
          const shotLive = this.livePayload(battle, fighter.index) || t === trigger;
          if (firstHit && t >= firstHit.start && t <= firstHit.end && shotLive) {
            fighter.usedHits.add(firstHit.id);
          }
          if (t === trigger) {
            const life = projectileLife(data);
            battle.spawnProjectile(
              makeProjectile({
                owner: fighter.index,
                kind: 'generic',
                x: fighter.x + fighter.facing * 0.95,
                y: 1.38,
                z: fighter.z,
                vx: fighter.facing * projectileSpeed(data),
                vy: 0,
                vz: 0,
                radius: projectileRadius(data),
                damage: projectileDamage(fighter, data),
                hitstun: ability === 'bomb' ? 34 : 26,
                blockstun: ability === 'bomb' ? 20 : 14,
                hitstop: ability === 'bomb' ? 11 : 8,
                knockback: [ability === 'bomb' ? 10 : 6, ability === 'bomb' ? 7 : 2, 0],
                launch: ability === 'bomb',
                hitLevel: 'mid',
                life,
                maxLife: life,
                color,
                element,
                accent,
                pierce: ability === 'beam',
              }),
            );
            battle.emitVfx(`${element}_projectile_spawn`, fighter.x + fighter.facing, 1.38, fighter.z, {
              color,
              scale: ability === 'bomb' ? 1.7 : 1.2,
              side: sideOf(fighter.index),
            });
            battle.emitSfx(ability === 'beam' ? 'beam_fire' : 'void_release', 0.8);
            battle.shake(ability === 'bomb' ? 0.5 : 0.25, 10);
          }
        } else if (ability === 'teleport') {
          if (t === trigger) {
            this.teleportRelative(battle, fighter, opponent, true);
            battle.emitVfx(`${element}_teleport`, fighter.x, 1.2, 0, {
              color,
              scale: 1.2,
              side: sideOf(fighter.index),
            });
            battle.emitSfx('teleport', 0.8);
          }
        } else if (ability === 'zone') {
          const delay = zoneDelay(data);
          const spawnTick = Math.max(trigger, delay);
          // A zone special is a setup: its payoff is the delayed burst, not the
          // staging swipe. The swipe window is retired so the same cast cannot
          // bill both the swipe and the burst. Retiring it also matters for
          // timing — a landed swipe's hitstop freezes the attacker's own tick
          // counter, which would otherwise delay the burst past its window.
          if (firstHit && t >= firstHit.start) fighter.usedHits.add(firstHit.id);
          if (t === spawnTick) {
            battle.spawnZone(
              makeZone({
                owner: fighter.index,
                kind: 'collapse',
                x: clamp(opponent.x, ARENA.minX, ARENA.maxX),
                y: 0.05,
                z: clamp(opponent.z, ARENA.minZ, ARENA.maxZ),
                radius: zoneRadius(data),
                age: 0,
                delay: 6,
                life: 0,
                color,
                damage: zoneDamage(fighter, data),
                hitstun: 26,
                launch: true,
              }),
            );
            battle.emitVfx(`${element}_zone_open`, opponent.x, 0.1, opponent.z, {
              color,
              scale: 1.4,
              side: sideOf(fighter.index),
            });
            battle.emitSfx('void_zone', 0.8);
          }
        } else if (ability === 'clone') {
          if (t === trigger) {
            // The clone is a decoy projectile: it owns no hit volume, it only
            // reads as a second body streaking past the opponent.
            const life = projectileLife(data);
            battle.spawnProjectile(
              makeProjectile({
                owner: fighter.index,
                kind: 'generic',
                x: fighter.x - fighter.facing * 0.4,
                y: 1.3,
                z: fighter.z,
                vx: fighter.facing * projectileSpeed(data),
                vy: 0,
                vz: 0,
                radius: projectileRadius(data),
                damage: 0,
                hitstun: 0,
                blockstun: 0,
                hitstop: 0,
                knockback: [0, 0, 0],
                launch: false,
                hitLevel: 'mid',
                life,
                maxLife: life,
                color,
                element,
                accent,
                pierce: true,
              }),
            );
            battle.emitVfx(`${element}_clone`, fighter.x, 1.1, 0, {
              color,
              scale: 1.3,
              side: sideOf(fighter.index),
            });
            battle.emitSfx('teleport', 0.5);
          }
          // The clone's own strike is delivered by the clone zone, fired on the
          // same tick the decoy would arrive.
          const cloneStrike = Math.max(trigger, zoneDelay(data));
          if (t === cloneStrike) {
            battle.spawnZone(
              makeZone({
                owner: fighter.index,
                kind: 'collapse',
                x: clamp(fighter.x + fighter.facing * 2.4, ARENA.minX, ARENA.maxX),
                y: 0.05,
                z: fighter.z,
                radius: zoneRadius(data),
                age: 0,
                delay: 4,
                life: 0,
                color,
                damage: zoneDamage(fighter, data),
                hitstun: 24,
                launch: false,
              }),
            );
            battle.emitVfx(`${element}_clone_strike`, fighter.x + fighter.facing * 2.4, 1.1, 0, {
              color,
              scale: 1.2,
              side: sideOf(fighter.index),
            });
          }
        } else if (ability === 'buff') {
          if (t === Math.max(2, zoneDelay(data))) {
            this.applyBuff(battle, fighter, data);
            battle.emitVfx(`${element}_buff`, fighter.x, 1.1, 0, { color, scale: 1.4, side: sideOf(fighter.index) });
            battle.emitSfx('charge_start', 0.6);
            battle.shake(0.2, 8);
          }
        } else if (ability === 'rush' || ability === 'barrage' || ability === 'stand') {
          const isBarrage = ability === 'barrage';
          for (const hit of move.hits) {
            if (t === hit.start) {
              battle.emitVfx(`${element}_${ability}_hit`, fighter.x + fighter.facing * 0.8, 1.35, 0, {
                color,
                scale: isBarrage ? 1 : 1.2,
                side: sideOf(fighter.index),
              });
              battle.afterimage(fighter.index, ability === 'stand' ? 3 : 1);
              battle.emitSfx(isBarrage ? 'swing_light' : 'swing_heavy', 0.55);
            }
          }
          // A spectral stand looms over the attacker for the first half of the
          // flurry; it reads as the second body delivering the hits.
          if (ability === 'stand' && t === 4) {
            const life = projectileLife(data);
            battle.spawnProjectile(
              makeProjectile({
                owner: fighter.index,
                kind: 'generic',
                x: fighter.x,
                y: 1.6,
                z: fighter.z,
                vx: 0,
                vy: 0,
                vz: 0,
                radius: zoneRadius(data),
                damage: 0,
                hitstun: 0,
                blockstun: 0,
                hitstop: 0,
                knockback: [0, 0, 0],
                launch: false,
                hitLevel: 'mid',
                life,
                maxLife: life,
                color,
                element,
                accent,
                pierce: true,
              }),
            );
          }
          if (t === 8) battle.afterimage(fighter.index, 2);
        } else if (ability === 'slam' || ability === 'meteor') {
          if (t === 6) {
            fighter.vy = 15;
            fighter.y = Math.max(fighter.y, 0.05);
            battle.emitVfx(`${element}_launch`, fighter.x, 0.2, 0, { color, scale: 1.4, side: sideOf(fighter.index) });
            battle.emitSfx('jump_heavy', 0.7);
          }
          // Land exactly on the first contact frame so art and hitbox agree; the
          // authored lunge no longer races the landing.
          if (t === lead) {
            fighter.y = 0;
            fighter.vy = 0;
            const impactX = fighter.x + fighter.facing * 1.2;
            battle.emitVfx(`${element}_ground_impact`, impactX, 0.05, 0, {
              color,
              scale: ability === 'meteor' ? 2.2 : 1.7,
              side: sideOf(fighter.index),
            });
            battle.emitSfx('slam', 1);
            battle.shake(ability === 'meteor' ? 1.1 : 0.8, 16);
          }
          // Meteor splits into falling shards around the landing point. They
          // are short-lived and hit before the landing window opens, so the
          // special never tags the opponent twice for one committed dive.
          if (ability === 'meteor' && t === Math.max(6, lead - 10)) {
            this.spawnMeteorShards(battle, fighter, data, color, opponent);
          }
        } else if (ability === 'counter') {
          if (t === 2) {
            battle.emitVfx(`${element}_barrier`, fighter.x, 1.1, 0, { color, scale: 1.2, side: sideOf(fighter.index) });
            battle.emitSfx('barrier', 0.6);
          }
        } else if (ability === 'grab') {
          // The "grab" special is a two-stage command throw: a short reach, then
          // a slam. The throw half is suppressed unless the grab connected (it
          // is a separate hit window, so it would otherwise whiff free).
          const grabHit = move.hits[0];
          const throwHit = move.hits[1];
          if (grabHit && throwHit && t === grabHit.end + 1) {
            const connected = fighter.usedHits.has(grabHit.id) || this.opponentInHitstun(battle, fighter);
            if (!connected) fighter.usedHits.add(throwHit.id);
          }
          if (t === trigger) {
            battle.emitVfx(`${element}_grab`, fighter.x + fighter.facing * 0.7, 1.2, 0, { color, scale: 1.3, side: sideOf(fighter.index) });
          }
          if (throwHit && t === throwHit.start && !fighter.usedHits.has(throwHit.id)) {
            battle.emitVfx(`${element}_grab_throw`, fighter.x + fighter.facing * 0.9, 0.9, 0, {
              color,
              scale: 1.8,
              side: sideOf(fighter.index),
            });
            battle.emitSfx('body_fall', 0.9);
            battle.shake(0.7, 14);
          }
        }
        break;
      }
    }
  }

  /**
   * Land the attacker at the opponent's far side (or the near side when
   * `crossUp` is false) and face the target. Positions are clamped to the arena
   * and, if the wall leaves no room behind the opponent, the attacker lands on
   * whichever side has space instead of inside the wall.
   */
  private teleportRelative(battle: Battle, fighter: FighterSim, opponent: FighterSim, crossUp: boolean): void {
    const dir = opponent.x >= fighter.x ? 1 : -1;
    const behindX = opponent.x + dir * TELEPORT_LANDING_GAP;
    const frontX = opponent.x - dir * TELEPORT_LANDING_GAP;
    const wantX = crossUp ? behindX : frontX;
    let targetX = clamp(wantX, ARENA.minX, ARENA.maxX);
    // Hitting the wall shoves the landing point on top of the target; fall back
    // to the open side so the arrival is never inside the opponent's body.
    const clampedAway = Math.abs(targetX - wantX) > 0.01;
    if (clampedAway && Math.abs(targetX - opponent.x) < TELEPORT_MIN_GAP) {
      const alternate = clamp(crossUp ? frontX : behindX, ARENA.minX, ARENA.maxX);
      if (Math.abs(alternate - opponent.x) > Math.abs(targetX - opponent.x)) targetX = alternate;
    }
    // Last resort: step off the opponent's centre along whichever side has room.
    if (Math.abs(targetX - opponent.x) < TELEPORT_MIN_GAP) {
      const preferRight = targetX >= opponent.x;
      const right = clamp(opponent.x + TELEPORT_MIN_GAP, ARENA.minX, ARENA.maxX);
      const left = clamp(opponent.x - TELEPORT_MIN_GAP, ARENA.minX, ARENA.maxX);
      const rightRoom = Math.abs(right - opponent.x);
      const leftRoom = Math.abs(left - opponent.x);
      targetX = (preferRight ? rightRoom >= leftRoom : leftRoom > rightRoom) ? right : left;
    }
    const facing: 1 | -1 = targetX >= opponent.x ? -1 : 1;
    battle.teleportFighter(fighter.index, targetX, facing, crossUp);
  }

  /** Positive buffs are intentionally small: they must not out-scale a special's damage budget. */
  private applyBuff(battle: Battle, fighter: FighterSim, data: AbilityData): void {
    const firstHit = fighter.move?.hits[0];
    // Guard recovery plus a small meter refund, scaled by the authored damage.
    const guardGain = clamp(Math.round((firstHit?.damage ?? 30) * 0.6), 10, 40);
    fighter.guard = Math.min(100, fighter.guard + guardGain);
    fighter.invulnTicks = Math.max(fighter.invulnTicks, 10);
    fighter.gainMeter(6);
    battle.eventBus.emit('toast', { text: `${data.element ?? 'energy'} RESONANCE`.toUpperCase() });
  }

  private opponentInHitstun(battle: Battle, fighter: FighterSim): boolean {
    const opponent = targetOf(battle, fighter.index);
    return opponent.state === 'hitstun' || opponent.state === 'launched' || opponent.state === 'knockdown';
  }

  /** True while a damaging projectile owned by `owner` is still airborne. */
  private livePayload(battle: Battle, owner: 0 | 1): boolean {
    return battle.projectiles.some((p) => p.owner === owner && !p.consumed && p.damage > 0);
  }

  private spawnMeteorShards(battle: Battle, fighter: FighterSim, data: AbilityData, color: string, opponent: FighterSim): void {
    const radius = isBeamLike(data) ? 0.4 : clamp(finiteNumber(data.radius) ? data.radius * 0.35 : 0.5, 0.3, 0.7);
    const baseX = clamp((fighter.x + opponent.x) / 2, ARENA.minX, ARENA.maxX);
    const spread = [-1.2, -0.4, 0.4, 1.2];
    for (let i = 0; i < spread.length; i++) {
      const x = clamp(baseX + spread[i], ARENA.minX, ARENA.maxX);
      battle.spawnProjectile(
        makeProjectile({
          owner: fighter.index,
          kind: 'generic',
          x,
          y: 5.2,
          z: 0,
          vx: 0,
          vy: -22,
          vz: 0,
          radius,
          damage: Math.max(6, Math.round((data.damage ?? 120) * 0.08)),
          hitstun: 14,
          blockstun: 8,
          hitstop: 4,
          knockback: [1.5, 2, 0],
          launch: false,
          hitLevel: 'overhead',
          life: 20,
          maxLife: 20,
          color,
          element: data.element,
          accent: data.accent,
          pierce: false,
        }),
      );
    }
    battle.emitVfx('meteor_shards', baseX, 4, 0, { color, scale: 1.6, side: sideOf(fighter.index) });
  }

  updateProjectiles(battle: Battle, ticks = 1): void {
    for (const projectile of battle.projectiles) {
      if (projectile.consumed) continue;
      projectile.life -= ticks;
      for (let i = 0; i < ticks; i++) {
        projectile.x += projectile.vx / 60;
        projectile.y += projectile.vy / 60;
        projectile.z += projectile.vz / 60;
        projectile.trail.push({ x: projectile.x, y: projectile.y, z: projectile.z });
        if (projectile.trail.length > 10) projectile.trail.shift();
      }
      if (projectile.life <= 0) {
        projectile.consumed = true;
        continue;
      }
      projectile.x = clamp(projectile.x, ARENA.minX - 1.5, ARENA.maxX + 1.5);
      if (projectile.y < -0.25) {
        projectile.consumed = true;
        continue;
      }
      // Projectile clash.
      for (const other of battle.projectiles) {
        if (other.id <= projectile.id || other.consumed || other.owner === projectile.owner) continue;
        const dx = other.x - projectile.x;
        const dy = other.y - projectile.y;
        const dz = other.z - projectile.z;
        if (Math.hypot(dx, dy, dz) < other.radius + projectile.radius) {
          projectile.consumed = true;
          other.consumed = true;
          battle.emitVfx('projectile_clash', (other.x + projectile.x) / 2, (other.y + projectile.y) / 2, 0, {
            color: '#ffffff',
            scale: 1.4,
          });
          battle.emitSfx('clash', 0.8);
          battle.addHitstop(3);
        }
      }
      if (projectile.consumed) continue;
      // Decoy bodies (clone afterimages, spectral stand) carry no hit volume.
      if (projectile.damage <= 0) continue;
      const target = targetOf(battle, projectile.owner);
      if (target.state === 'ko' || target.state === 'cinematic' || target.invulnerable) continue;
      if (battle.projectileHits(projectile, target)) {
        const spec = this.specFor(projectile);
        battle.applyExternalHit(projectile.owner, spec, projectile.x, projectile.y, projectile.z, projectile.radius, false);
        projectile.consumed = true;
        battle.emitVfx(projectile.kind === 'generic' ? 'energy_projectile_hit' : projectile.kind === 'solar_lance' ? 'solar_hit' : 'void_hit', projectile.x, projectile.y, projectile.z, {
          color: projectile.color,
          scale: 1.2,
        });
      }
    }
    battle.projectiles = battle.projectiles.filter((p) => !p.consumed);
  }

  private specFor(projectile: Projectile): ExternalHitSpec {
    if (projectile.kind === 'solar_lance') return SOLAR_HIT;
    if (projectile.kind === 'void_pulse') return VOID_HIT;
    return {
      damage: projectile.damage,
      hitstun: projectile.hitstun,
      blockstun: projectile.blockstun,
      hitstop: projectile.hitstop,
      knockback: projectile.knockback,
      launch: projectile.launch,
      hitLevel: projectile.hitLevel,
      impact: projectile.launch ? 'heavy' : 'energy',
      chip: 0.18,
      guardDamage: 16,
    };
  }

  updateZones(battle: Battle, ticks = 1): void {
    for (const zone of battle.zones) {
      if (zone.exploded) {
        // Keep the burst art alive even while hitstop freezes the world.
        zone.burstTicks = (zone.burstTicks ?? 4) - 1;
        continue;
      }
      zone.age += ticks;
      const target = targetOf(battle, zone.owner);
      const targetAlive = target.state !== 'cinematic' && target.state !== 'ko';
      if (zone.age < zone.delay && targetAlive) {
        const dx = zone.x - target.x;
        const dz = zone.z - target.z;
        const dist = Math.hypot(dx, dz);
        if (dist > 0.1 && dist < zone.radius * 1.6) {
          const pull = 0.025;
          target.x = clamp(target.x + (dx / dist) * pull, ARENA.minX, ARENA.maxX);
          target.z = clamp(target.z + (dz / dist) * pull, ARENA.minZ, ARENA.maxZ);
        }
      }
      if (zone.age >= zone.delay) {
        zone.exploded = true;
        zone.burstTicks = 4;
        const near = this.zoneTouchesTarget(zone, target);
        battle.emitVfx('void_zone_burst', zone.x, 0.2, zone.z, {
          color: zone.color,
          scale: clamp(zone.radius * 0.85, 0.9, 2.4),
        });
        battle.emitSfx('void_burst', 1);
        battle.shake(clamp(zone.radius * 0.35, 0.3, 0.9), 12);
        if (near && targetAlive && !target.invulnerable) {
          battle.applyExternalHit(
            zone.owner,
            {
              damage: zone.damage ?? 72,
              hitstun: zone.hitstun ?? 30,
              blockstun: 16,
              hitstop: 9,
              knockback: [1.5, zone.launch ? 10 : 3, 0],
              launch: zone.launch ?? true,
              hitLevel: 'mid',
              impact: 'void',
              chip: 0.15,
              guardDamage: 18,
            },
            zone.x,
            0.8,
            zone.z,
            zone.radius * 0.5,
            false,
          );
        }
      }
    }
    // Bursts linger a few ticks for presentation, then the zone is released.
    battle.zones = battle.zones.filter((z) => !z.exploded || (z.burstTicks ?? 0) > 0);
  }

  /**
   * Ground bursts are judged by horizontal overlap, not by a sphere centred at
   * foot height: a tall body must still get clipped when the burst ring reaches
   * it. Damage still flows through `applyExternalHit`, which re-checks contact.
   */
  private zoneTouchesTarget(zone: SpaceZone, target: FighterSim): boolean {
    if (Math.abs(target.y) > 2.4) return false;
    const dx = target.x - zone.x;
    const dz = target.z - zone.z;
    return Math.hypot(dx, dz) <= zone.radius + 0.4;
  }
}
