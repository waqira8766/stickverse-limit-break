import type { Battle } from '../combat/Battle';
import type { FighterSim } from '../fighters/FighterSim';
import { makeProjectile, makeZone, type ExternalHitSpec } from './types';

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
            side: fighter.index === 0 ? 'left' : 'right',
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
            side: fighter.index === 0 ? 'left' : 'right',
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
              x: opponent.x,
              y: 0.05,
              z: opponent.z,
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
            side: fighter.index === 0 ? 'left' : 'right',
          });
          battle.emitSfx('void_zone', 0.9);
        }
        break;

      case 'rift_step':
        if (t === 8) {
          const dir = opponent.x >= fighter.x ? 1 : -1;
          const target = opponent.x - dir * 1.6;
          battle.teleportFighter(fighter.index, target, dir);
          battle.emitVfx('rift_enter', fighter.x, 1.2, 0, {
            color: fighter.definition.style.energy,
            scale: 1.1,
            side: fighter.index === 0 ? 'left' : 'right',
          });
          battle.emitSfx('teleport', 0.8);
        }
        if (t === 11) {
          battle.emitVfx('rift_exit', fighter.x, 1.2, 0, {
            color: fighter.definition.style.energy,
            scale: 1.2,
            side: fighter.index === 0 ? 'left' : 'right',
          });
        }
        break;

      case 'afterimage_feint':
        if (t === 8) {
          const dir = opponent.x >= fighter.x ? 1 : -1;
          const behind = opponent.x + dir * 1.15;
          const facing: 1 | -1 = dir === 1 ? -1 : 1;
          battle.teleportFighter(fighter.index, behind, facing, true);
          battle.emitVfx('afterimage_burst', fighter.x, 1.1, 0, {
            color: fighter.definition.style.energy,
            scale: 1.2,
            side: fighter.index === 0 ? 'left' : 'right',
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
            side: fighter.index === 0 ? 'left' : 'right',
          });
          battle.emitSfx('jump_heavy', 0.7);
        }
        if (t === 37) {
          fighter.vy = -30;
          battle.emitVfx('dive_trail', fighter.x, fighter.y + 1.2, fighter.z, {
            color: fighter.definition.style.energy,
            scale: 1.2,
            side: fighter.index === 0 ? 'left' : 'right',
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
            side: fighter.index === 0 ? 'left' : 'right',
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
            side: fighter.index === 0 ? 'left' : 'right',
          });
          battle.emitSfx('rush_start', 0.8);
        }
        if (t === 13 || t === 18 || t === 23 || t === 28 || t === 35) {
          battle.emitVfx('flurry_swing', fighter.x + fighter.facing * 0.8, 1.4, 0, {
            color: fighter.definition.style.energy,
            scale: t === 35 ? 1.5 : 0.9,
            side: fighter.index === 0 ? 'left' : 'right',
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
            side: fighter.index === 0 ? 'left' : 'right',
          });
          battle.emitSfx('barrier', 0.7);
        }
        break;


      default: {
        const data = move.abilityData;
        if (!data) break;
        const firstHit = move.hits[0];
        const trigger = Math.max(1, (firstHit?.start ?? 20) - (ability === 'teleport' ? 4 : 0));
        const color = data.color ?? fighter.definition.style.energy;
        const accent = data.accent ?? fighter.definition.style.accent;
        const element = String(data.element ?? 'energy');
        if (ability === 'beam' || ability === 'projectile' || ability === 'bomb') {
          if (t === trigger) {
            const kind = ability === 'beam' ? 24 : ability === 'bomb' ? 6 : 11;
            battle.spawnProjectile(
              makeProjectile({
                owner: fighter.index,
                kind: 'generic',
                x: fighter.x + fighter.facing * 0.95,
                y: 1.38,
                z: fighter.z,
                vx: fighter.facing * (data.speed ?? kind),
                vy: 0,
                vz: 0,
                radius: data.radius ?? (ability === 'bomb' ? 0.62 : 0.36),
                damage: data.damage ?? Math.round((firstHit?.damage ?? 70) * 1.5),
                hitstun: ability === 'bomb' ? 34 : 28,
                blockstun: 16,
                hitstop: ability === 'bomb' ? 11 : 8,
                knockback: [ability === 'bomb' ? 10 : 6, ability === 'bomb' ? 7 : 2, 0],
                launch: ability === 'bomb',
                hitLevel: 'mid',
                life: data.projectileLife ?? (ability === 'bomb' ? 60 : 34),
                maxLife: data.projectileLife ?? (ability === 'bomb' ? 60 : 34),
                color,
                element,
                accent,
                pierce: ability === 'beam',
              }),
            );
            battle.emitVfx(`${element}_projectile_spawn`, fighter.x + fighter.facing, 1.38, fighter.z, {
              color,
              scale: ability === 'bomb' ? 1.7 : 1.2,
              side: fighter.index === 0 ? 'left' : 'right',
            });
            battle.emitSfx(ability === 'beam' ? 'beam_fire' : ability === 'bomb' ? 'void_release' : 'void_release', 0.8);
            battle.shake(ability === 'bomb' ? 0.5 : 0.25, 10);
          }
        } else if (ability === 'teleport') {
          if (t === trigger) {
            const dir = opponent.x >= fighter.x ? 1 : -1;
            battle.teleportFighter(fighter.index, opponent.x - dir * 1.6, dir);
            battle.emitVfx(`${element}_teleport`, fighter.x, 1.2, 0, {
              color,
              scale: 1.2,
              side: fighter.index === 0 ? 'left' : 'right',
            });
            battle.emitSfx('teleport', 0.8);
          }
        } else if (ability === 'zone') {
          if (t === trigger + 3) {
            battle.spawnZone(
              makeZone({
                owner: fighter.index,
                kind: 'collapse',
                x: opponent.x,
                y: 0.05,
                z: opponent.z,
                radius: data.zoneRadius ?? 1.55,
                age: 0,
                delay: data.zoneDelay ?? 28,
                life: 100,
                color,
                damage: data.damage ?? 64,
                hitstun: 26,
                launch: true,
              }),
            );
            battle.emitVfx(`${element}_zone_open`, opponent.x, 0.1, opponent.z, {
              color,
              scale: 1.4,
              side: fighter.index === 0 ? 'left' : 'right',
            });
            battle.emitSfx('void_zone', 0.8);
          }
        } else if (ability === 'rush' || ability === 'barrage' || ability === 'stand' || ability === 'clone') {
          for (const hit of move.hits) {
            if (t === hit.start) {
              battle.emitVfx(`${element}_${ability}_hit`, fighter.x + fighter.facing * 0.8, 1.35, 0, {
                color,
                scale: ability === 'barrage' ? 1 : 1.2,
                side: fighter.index === 0 ? 'left' : 'right',
              });
              battle.afterimage(fighter.index, ability === 'clone' ? 3 : 1);
              battle.emitSfx(ability === 'barrage' ? 'swing_light' : 'swing_heavy', 0.55);
            }
          }
          if (t === 8) battle.afterimage(fighter.index, 2);
        } else if (ability === 'slam' || ability === 'meteor') {
          if (t === 6) {
            fighter.vy = 15;
            fighter.y = Math.max(fighter.y, 0.05);
            battle.emitVfx(`${element}_launch`, fighter.x, 0.2, 0, { color, scale: 1.4, side: fighter.index === 0 ? 'left' : 'right' });
            battle.emitSfx('jump_heavy', 0.7);
          }
          if (t === trigger) {
            fighter.y = 0;
            fighter.vy = 0;
            const impactX = fighter.x + fighter.facing * 1.2;
            battle.emitVfx(`${element}_ground_impact`, impactX, 0.05, 0, {
              color,
              scale: ability === 'meteor' ? 2.2 : 1.7,
              side: fighter.index === 0 ? 'left' : 'right',
            });
            battle.emitSfx('slam', 1);
            battle.shake(ability === 'meteor' ? 1.1 : 0.8, 16);
          }
        } else if (ability === 'counter') {
          if (t === 2) {
            battle.emitVfx(`${element}_barrier`, fighter.x, 1.1, 0, { color, scale: 1.2, side: fighter.index === 0 ? 'left' : 'right' });
            battle.emitSfx('barrier', 0.6);
          }
        } else if (ability === 'buff') {
          if (t === 8) {
            fighter.gainMeter(6);
            battle.emitVfx(`${element}_buff`, fighter.x, 1.1, 0, { color, scale: 1.4, side: fighter.index === 0 ? 'left' : 'right' });
            battle.emitSfx('charge_start', 0.6);
          }
        } else if (ability === 'grab') {
          if (t === trigger) {
            battle.emitVfx(`${element}_grab`, fighter.x + fighter.facing * 0.7, 1.2, 0, { color, scale: 1.3, side: fighter.index === 0 ? 'left' : 'right' });
          }
        }
        break;
      }
    }
  }

  updateProjectiles(battle: Battle, ticks = 1): void {
    const [a, b] = battle.fighters;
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
      const target = projectile.owner === 0 ? b : a;
      if (target.state === 'ko' || target.state === 'cinematic' || target.invulnerable) continue;
      if (battle.projectileHits(projectile, target)) {
        const generic = projectile.kind === 'generic';
        const spec: ExternalHitSpec = generic
          ? {
              damage: projectile.damage,
              hitstun: projectile.hitstun,
              blockstun: projectile.blockstun,
              hitstop: projectile.hitstop,
              knockback: projectile.knockback,
              launch: projectile.launch,
              hitLevel: projectile.hitLevel,
              impact: projectile.launch ? 'energy' : 'energy',
              chip: 0.18,
              guardDamage: 16,
            }
          : projectile.kind === 'solar_lance'
            ? SOLAR_HIT
            : VOID_HIT;
        battle.applyExternalHit(projectile.owner, spec, projectile.x, projectile.y, projectile.z, projectile.radius, false);
        projectile.consumed = true;
        battle.emitVfx(generic ? 'energy_projectile_hit' : projectile.kind === 'solar_lance' ? 'solar_hit' : 'void_hit', projectile.x, projectile.y, projectile.z, {
          color: projectile.color,
          scale: 1.2,
        });
      }
    }
    battle.projectiles = battle.projectiles.filter((p) => !p.consumed);
  }

  updateZones(battle: Battle, ticks = 1): void {
    const [a, b] = battle.fighters;
    for (const zone of battle.zones) {
      if (zone.exploded) continue;
      zone.age += ticks;
      const target = zone.owner === 0 ? b : a;
      if (zone.age < zone.delay && target.state !== 'cinematic' && target.state !== 'ko') {
        const dx = zone.x - target.x;
        const dz = zone.z - target.z;
        const dist = Math.hypot(dx, dz);
        if (dist > 0.1 && dist < zone.radius * 1.6) {
          const pull = 0.025;
          target.x += (dx / dist) * pull;
          target.z += (dz / dist) * pull;
        }
      }
      if (zone.age >= zone.delay) {
        zone.exploded = true;
        const dx = target.x - zone.x;
        const dz = target.z - zone.z;
        const near = Math.hypot(dx, dz) <= zone.radius;
        battle.emitVfx('void_zone_burst', zone.x, 0.2, zone.z, {
          color: zone.color,
          scale: 1.9,
        });
        battle.emitSfx('void_burst', 1);
        battle.shake(0.8, 14);
        if (near && target.state !== 'ko') {
          battle.applyExternalHit(zone.owner, {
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
          }, target.x, 0.8, target.z, 0.9, false);
        }
      }
    }
    battle.zones = battle.zones.filter((z) => !z.exploded || z.age < z.delay + 4);
  }
}
