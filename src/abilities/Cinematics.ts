import type { Battle } from '../combat/Battle';
import type { FighterSim } from '../fighters/FighterSim';
import type { FighterDefinition } from '../fighters/types';
import { clamp, easeInOutCubic, easeOutCubic, smoothstep } from '../core/math';

export interface CinematicCameraKey {
  tick: number;
  x: number;
  y: number;
  z: number;
  lookX: number;
  lookY: number;
  lookZ: number;
  fov: number;
  cut?: boolean;
  shake?: number;
  ease?: 'smooth' | 'in' | 'out' | 'cut';
}

export interface CinematicBeat {
  tick: number;
  attackerX?: number;
  attackerY?: number;
  defenderX?: number;
  defenderY?: number;
  facing?: 1 | -1;
  attackerClip?: string;
  defenderClip?: string;
  flash?: { color: string; opacity: number; ticks: number };
  letterbox?: number;
  speedlines?: number;
  shake?: number;
  vfx?: { kind: string; x: number; y: number; z: number; color?: string; scale?: number };
}

export interface CinematicHit {
  tick: number;
  damage: number;
  flinch: string;
  vfx: string;
  scale: number;
  shake: number;
  final?: boolean;
}

export interface UltimateScript {
  id: string;
  clips?: { charge: string; barrage: string; finish: string };
  title: string;
  subtitle: string;
  color: string;
  accent: string;
  duration: number;
  finalDamageTick: number;
  camera: CinematicCameraKey[];
  beats: CinematicBeat[];
  hits: CinematicHit[];
}

const ryuCamera: CinematicCameraKey[] = [
  { tick: 0, x: -1.5, y: 3.4, z: 11, lookX: 0, lookY: 1.2, lookZ: 0, fov: 40, ease: 'smooth' },
  { tick: 55, x: -5.8, y: 1.3, z: 4.6, lookX: -3.1, lookY: 1.2, lookZ: 0, fov: 26, cut: true, shake: 0.2 },
  { tick: 95, x: -5.2, y: 3.2, z: 3.4, lookX: -2.8, lookY: 1.4, lookZ: 0, fov: 30, ease: 'smooth' },
  { tick: 125, x: 0.2, y: 1.0, z: 3.0, lookX: 0.3, lookY: 1.35, lookZ: 0, fov: 22, cut: true, shake: 0.35 },
  { tick: 165, x: 3.4, y: 3.8, z: 2.6, lookX: 1.2, lookY: 1.4, lookZ: 0, fov: 24, cut: true, shake: 0.45 },
  { tick: 205, x: 0, y: 7.8, z: 4.8, lookX: 0.3, lookY: 0.8, lookZ: 0, fov: 34, cut: true, shake: 0.3 },
  { tick: 245, x: 4.5, y: 1.3, z: 2.8, lookX: 1.2, lookY: 1.4, lookZ: 0, fov: 20, cut: true, shake: 0.55 },
  { tick: 280, x: -0.4, y: 1.1, z: 2.2, lookX: -0.8, lookY: 1.5, lookZ: 0, fov: 18, cut: true, shake: 0.3 },
  { tick: 310, x: -4.6, y: 1.2, z: 4.2, lookX: -2.9, lookY: 1.3, lookZ: 0, fov: 22, cut: true, shake: 0.4 },
  { tick: 335, x: -3.8, y: 1.4, z: 2.5, lookX: -2.2, lookY: 1.35, lookZ: 0, fov: 17, cut: true, shake: 1.2, ease: 'cut' },
  { tick: 365, x: 5.8, y: 5.6, z: 8.6, lookX: 0, lookY: 1.0, lookZ: 0, fov: 46, cut: true, shake: 0.9 },
  { tick: 430, x: 1.5, y: 3.0, z: 12.5, lookX: 0.2, lookY: 1.1, lookZ: 0, fov: 38, ease: 'smooth', shake: 0.2 },
  { tick: 500, x: 0, y: 2.8, z: 11, lookX: 0, lookY: 1.0, lookZ: 0, fov: 38, ease: 'smooth' },
  { tick: 540, x: 0, y: 3.1, z: 10, lookX: 0, lookY: 1.05, lookZ: 0, fov: 38, ease: 'smooth' },
];

const shiroCamera: CinematicCameraKey[] = [
  { tick: 0, x: 1.4, y: 3.2, z: 11.5, lookX: 0, lookY: 1.2, lookZ: 0, fov: 40, ease: 'smooth' },
  { tick: 45, x: 5.2, y: 1.1, z: 4.4, lookX: 2.6, lookY: 1.2, lookZ: 0, fov: 24, cut: true, shake: 0.1 },
  { tick: 85, x: 4.0, y: 5.4, z: 2.4, lookX: 1.6, lookY: 1.3, lookZ: 0, fov: 32, cut: true },
  { tick: 115, x: 0, y: 2.0, z: 8.2, lookX: 0, lookY: 1.2, lookZ: 0, fov: 44, cut: true },
  { tick: 150, x: 2.6, y: 1.0, z: 2.4, lookX: 0.8, lookY: 1.4, lookZ: 0, fov: 19, cut: true, shake: 0.5 },
  { tick: 190, x: -3.4, y: 3.6, z: 3.6, lookX: 0.2, lookY: 1.4, lookZ: 0, fov: 25, cut: true, shake: 0.5 },
  { tick: 225, x: 0, y: 8.4, z: 3.4, lookX: 0, lookY: 0.3, lookZ: 0, fov: 30, cut: true, shake: 0.35 },
  { tick: 265, x: 4.4, y: 1.4, z: 3.0, lookX: 0.4, lookY: 1.4, lookZ: 0, fov: 18, cut: true, shake: 0.7 },
  { tick: 300, x: 1.4, y: 1.1, z: 2.1, lookX: 0.2, lookY: 1.5, lookZ: 0, fov: 16, cut: true, shake: 0.35 },
  { tick: 345, x: -4.8, y: 2.4, z: 4.6, lookX: 0.0, lookY: 1.4, lookZ: 0, fov: 24, cut: true, shake: 0.5 },
  { tick: 375, x: 0.2, y: 3.0, z: 2.0, lookX: 0.0, lookY: 1.4, lookZ: 0, fov: 14, cut: true, shake: 0.8, ease: 'cut' },
  { tick: 405, x: 6.4, y: 6.8, z: 10.5, lookX: 0, lookY: 1.2, lookZ: 0, fov: 50, cut: true, shake: 1.3 },
  { tick: 470, x: 0.6, y: 3.3, z: 13.5, lookX: 0, lookY: 1.1, lookZ: 0, fov: 39, ease: 'smooth', shake: 0.2 },
  { tick: 540, x: 0, y: 2.9, z: 11.2, lookX: 0, lookY: 1.0, lookZ: 0, fov: 38, ease: 'smooth' },
  { tick: 600, x: 0, y: 3.1, z: 10, lookX: 0, lookY: 1.05, lookZ: 0, fov: 38, ease: 'smooth' },
];

export const ULTIMATE_SCRIPTS: Record<'ryujin' | 'shiro', UltimateScript> = {
  ryujin: {
    id: 'solar_apotheosis',
    clips: { charge: 'ult_charge', barrage: 'ult_barrage', finish: 'ult_finish' },
    title: 'SOLAR APOTHEOSIS',
    subtitle: 'A FIST THAT OUTSHINES HEAVEN',
    color: '#ffb21f',
    accent: '#ff5a1a',
    duration: 540,
    finalDamageTick: 335,
    camera: ryuCamera,
    beats: [
      { tick: 0, attackerX: -3.2, defenderX: 2.6, facing: 1, attackerClip: 'ult_charge', defenderClip: 'idle', letterbox: 1, flash: { color: '#ffd34d', opacity: 0.45, ticks: 8 } },
      { tick: 10, vfx: { kind: 'ultimate_aura_start', x: -3.2, y: 1.0, z: 0, color: '#ffd34d', scale: 2.0 } },
      { tick: 54, vfx: { kind: 'ultimate_ground_burst', x: -3.2, y: 0.1, z: 0, color: '#ffb21f', scale: 2.4 }, shake: 0.5 },
      { tick: 82, vfx: { kind: 'ultimate_flare', x: -2.6, y: 1.4, z: 0, color: '#fff3c4', scale: 2.2 }, flash: { color: '#fff3c4', opacity: 0.8, ticks: 5 } },
      { tick: 100, attackerX: -0.8, defenderX: 2.4, attackerClip: 'ult_barrage', shake: 0.2, vfx: { kind: 'ultimate_rush', x: -0.8, y: 1.2, z: 0, color: '#ffd34d', scale: 1.4 } },
      { tick: 125, vfx: { kind: 'ultimate_hit', x: 2.2, y: 1.5, z: 0, color: '#ffe36a', scale: 1.1 }, shake: 0.4 },
      { tick: 145, vfx: { kind: 'ultimate_hit', x: 2.3, y: 1.2, z: 0, color: '#ffe36a', scale: 1.0 }, shake: 0.4 },
      { tick: 165, vfx: { kind: 'ultimate_hit', x: 2.2, y: 1.6, z: 0, color: '#fff3c4', scale: 1.1 }, shake: 0.45 },
      { tick: 185, vfx: { kind: 'ultimate_hit', x: 2.3, y: 1.0, z: 0, color: '#ffe36a', scale: 1.0 }, shake: 0.45 },
      { tick: 205, attackerX: 4.6, defenderX: 2.2, vfx: { kind: 'ultimate_teleport', x: 4.6, y: 1.2, z: 0, color: '#ffd34d', scale: 1.2 } },
      { tick: 225, vfx: { kind: 'ultimate_hit', x: 2.2, y: 1.5, z: 0, color: '#fff3c4', scale: 1.3 }, shake: 0.55 },
      { tick: 245, vfx: { kind: 'ultimate_hit', x: 2.0, y: 1.9, z: 0, color: '#ffe36a', scale: 1.2 }, shake: 0.6 },
      { tick: 280, attackerX: -3.0, defenderX: 1.2, attackerClip: 'ult_finish', shake: 0.2, vfx: { kind: 'ultimate_charge_final', x: -3.0, y: 1.4, z: 0, color: '#ffb21f', scale: 2.2 } },
      { tick: 320, vfx: { kind: 'ultimate_beam_charge', x: -1.0, y: 1.4, z: 0, color: '#fff3c4', scale: 3.2 }, shake: 0.6 },
      { tick: 360, vfx: { kind: 'ultimate_sun_beam', x: 0.2, y: 1.4, z: 0, color: '#ffd34d', scale: 3.6 }, flash: { color: '#ffffff', opacity: 0.95, ticks: 6 }, shake: 1.4 },
      { tick: 395, vfx: { kind: 'ultimate_afterglow', x: 0, y: 1.2, z: 0, color: '#ffb21f', scale: 2.4 } },
      { tick: 450, attackerX: -1.4, defenderX: 2.6, attackerClip: 'win', defenderClip: 'launched' },
    ],
    hits: [
      { tick: 125, damage: 16, flinch: 'hitLight', vfx: 'ultimate_hit', scale: 1, shake: 0.4 },
      { tick: 145, damage: 16, flinch: 'hitLight', vfx: 'ultimate_hit', scale: 1, shake: 0.4 },
      { tick: 165, damage: 18, flinch: 'hitLight', vfx: 'ultimate_hit', scale: 1, shake: 0.45 },
      { tick: 185, damage: 18, flinch: 'hitLight', vfx: 'ultimate_hit', scale: 1, shake: 0.45 },
      { tick: 225, damage: 22, flinch: 'hitHeavy', vfx: 'ultimate_hit', scale: 1.2, shake: 0.55 },
      { tick: 245, damage: 24, flinch: 'hitHeavy', vfx: 'ultimate_hit', scale: 1.2, shake: 0.6 },
      { tick: 335, damage: 250, flinch: 'launched', vfx: 'ultimate_finish', scale: 2.4, shake: 1.4, final: true },
    ],
  },
  shiro: {
    id: 'event_horizon',
    clips: { charge: 'ult_charge', barrage: 'ult_barrage', finish: 'ult_finish' },
    title: 'EVENT HORIZON',
    subtitle: 'A DOMAIN WITH NO MORNING',
    color: '#a99cff',
    accent: '#5142d8',
    duration: 600,
    finalDamageTick: 375,
    camera: shiroCamera,
    beats: [
      { tick: 0, attackerX: 3.2, defenderX: -2.6, facing: -1, attackerClip: 'ult_charge', defenderClip: 'idle', letterbox: 1, flash: { color: '#a99cff', opacity: 0.35, ticks: 8 } },
      { tick: 12, vfx: { kind: 'domain_open', x: 0, y: 0.1, z: 0, color: '#6e5cff', scale: 3 }, shake: 0.25 },
      { tick: 45, vfx: { kind: 'domain_ring', x: 0, y: 0.05, z: 0, color: '#a99cff', scale: 4 }, flash: { color: '#141125', opacity: 0.8, ticks: 10 } },
      { tick: 80, vfx: { kind: 'void_threads', x: 0, y: 1.2, z: 0, color: '#8271ff', scale: 2.2 } },
      { tick: 100, attackerX: 0.2, defenderX: -1.6, attackerClip: 'ult_barrage', vfx: { kind: 'void_pull', x: -1.6, y: 1.2, z: 0, color: '#a99cff', scale: 1.6 } },
      { tick: 135, vfx: { kind: 'void_slash', x: -1.4, y: 1.5, z: 0, color: '#d9d7ff', scale: 1.4 }, shake: 0.4 },
      { tick: 155, vfx: { kind: 'void_slash', x: -1.5, y: 1.1, z: 0, color: '#d9d7ff', scale: 1.4 }, shake: 0.4 },
      { tick: 175, vfx: { kind: 'void_slash', x: -1.3, y: 1.7, z: 0, color: '#ffffff', scale: 1.6 }, shake: 0.45 },
      { tick: 195, vfx: { kind: 'void_slash', x: -1.5, y: 1.3, z: 0, color: '#d9d7ff', scale: 1.4 }, shake: 0.45 },
      { tick: 215, attackerX: -2.8, defenderX: 0.2, vfx: { kind: 'void_teleport', x: -2.8, y: 1.2, z: 0, color: '#8271ff', scale: 1.3 } },
      { tick: 240, vfx: { kind: 'void_slash', x: 0.2, y: 1.5, z: 0, color: '#fff3ff', scale: 1.7 }, shake: 0.55 },
      { tick: 265, vfx: { kind: 'void_slash', x: 0.1, y: 1.0, z: 0, color: '#ffffff', scale: 1.8 }, shake: 0.6 },
      { tick: 300, attackerX: 2.8, defenderX: -0.4, attackerClip: 'ult_finish', vfx: { kind: 'black_hole_form', x: 0.6, y: 1.6, z: 0, color: '#05030c', scale: 2.6 }, shake: 0.3 },
      { tick: 340, vfx: { kind: 'black_hole_spin', x: 0.6, y: 1.5, z: 0, color: '#a99cff', scale: 3.2 }, shake: 0.55 },
      { tick: 380, vfx: { kind: 'black_hole_collapse', x: 0.6, y: 1.5, z: 0, color: '#ffffff', scale: 4.2 }, flash: { color: '#ffffff', opacity: 0.95, ticks: 6 }, shake: 1.5 },
      { tick: 430, vfx: { kind: 'void_afterglow', x: 0, y: 1.2, z: 0, color: '#8271ff', scale: 2.4 } },
      { tick: 500, attackerX: -0.8, defenderX: 2.6, attackerClip: 'win', defenderClip: 'launched' },
    ],
    hits: [
      { tick: 135, damage: 14, flinch: 'hitLight', vfx: 'void_hit', scale: 1, shake: 0.35 },
      { tick: 155, damage: 14, flinch: 'hitLight', vfx: 'void_hit', scale: 1, shake: 0.4 },
      { tick: 175, damage: 16, flinch: 'hitLight', vfx: 'void_hit', scale: 1, shake: 0.4 },
      { tick: 195, damage: 16, flinch: 'hitLight', vfx: 'void_hit', scale: 1, shake: 0.45 },
      { tick: 240, damage: 20, flinch: 'hitHeavy', vfx: 'void_hit', scale: 1.2, shake: 0.5 },
      { tick: 265, damage: 22, flinch: 'hitHeavy', vfx: 'void_hit', scale: 1.2, shake: 0.55 },
      { tick: 375, damage: 270, flinch: 'launched', vfx: 'void_finish', scale: 2.6, shake: 1.5, final: true },
    ],
  },
};


const ELEMENT_COLORS: Record<string, string> = {
  fire: '#ff6a2a',
  lightning: '#7dd9ff',
  energy: '#ffd34d',
  void: '#8f7bff',
  water: '#57c8ff',
  wind: '#b6f5d8',
  ice: '#aeeaff',
  haki: '#ff4f74',
  stand: '#f0c96a',
  spirit: '#d9f2ff',
  gravity: '#b78cff',
  blade: '#d6e7ff',
  clone: '#ffb45e',
  ash: '#ff8d5c',
  sound: '#d4a6ff',
};

function hashString(text: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return h >>> 0;
}

function chooseCamera(kind: string): CinematicCameraKey[] {
  if (kind === 'domain') return shiroCamera;
  if (kind === 'meteor') return ryuCamera;
  if (kind === 'stand') return shiroCamera;
  return ryuCamera;
}

function buildGeneratedScript(definition: FighterDefinition): UltimateScript {
  const spec = definition.rosterSpec;
  const ultimate = spec?.ultimate;
  const id = definition.id;
  const kind = ultimate?.kind ?? 'rush';
  const element = ultimate?.element ?? 'energy';
  const color = element === 'void' ? '#9d8dff' : ELEMENT_COLORS[element] ?? definition.style.energy;
  const accent = definition.style.accent;
  const duration = ultimate?.duration ?? 540;
  const total = Math.round(definition.stats.maxHealth * (ultimate?.damageMultiplier ?? 0.36));
  // Split the damage budget evenly across the barrage (one shared rounding
  // step) so the finisher keeps its authored share. Rounding each flinch down
  // and folding the remainder into the final hit made slow pacing rounds swing
  // the finish damage by ~2x between fighters.
  const earlyTicks = [125, 155, 185, 215, 245];
  const earlyCombined = Math.round(total * 0.3);
  const final = total - earlyCombined;
  const finalTick = Math.round(duration * 0.64);
  const baseCamera = chooseCamera(kind);
  const seed = hashString(id);
  const mirror = (seed & 1) === 1 ? -1 : 1;
  const camera = baseCamera.map((key, i) => ({
    ...key,
    x: key.x * mirror,
    lookX: key.lookX * mirror,
    fov: Math.max(15, key.fov - (seed % 3)),
    tick: Math.round((key.tick / 540) * duration),
    shake: i % 3 === 0 ? (key.shake ?? 0) + 0.15 : key.shake,
  }));
  // Keep a final camera key at the exact duration.
  camera[camera.length - 1] = {
    ...camera[camera.length - 1],
    tick: duration,
  };
  const chargeClip = `${id}_ult_charge`;
  const barrageClip = `${id}_ult_barrage`;
  const finishClip = `${id}_ult_finish`;
  const attackerX = -3.1 * mirror;
  const defenderX = 2.6 * mirror;
  const beatScale = duration / 540;
  const beats: CinematicBeat[] = [
    {
      tick: 0,
      attackerX,
      defenderX,
      facing: mirror === 1 ? 1 : -1,
      attackerClip: chargeClip,
      defenderClip: 'idle',
      letterbox: 1,
      flash: { color, opacity: 0.4, ticks: 8 },
    },
    { tick: 10, vfx: { kind: 'ultimate_aura_start', x: attackerX, y: 1, z: 0, color, scale: 2 }, shake: 0.15 },
    {
      tick: Math.round(54 * beatScale),
      vfx: { kind: 'ultimate_ground_burst', x: attackerX, y: 0.08, z: 0, color, scale: 2.2 },
      shake: 0.5,
    },
    {
      tick: Math.round(88 * beatScale),
      attackerX: -0.9 * mirror,
      defenderX: 2.3 * mirror,
      attackerClip: barrageClip,
      facing: mirror === 1 ? 1 : -1,
      vfx: { kind: 'ultimate_rush', x: -0.9 * mirror, y: 1.2, z: 0, color, scale: 1.5 },
      flash: { color, opacity: 0.4, ticks: 5 },
    },
    {
      tick: Math.round(130 * beatScale),
      vfx: { kind: 'ultimate_hit', x: 2.2 * mirror, y: 1.4, z: 0, color, scale: 1.1 },
      shake: 0.4,
    },
    {
      tick: Math.round(170 * beatScale),
      vfx: { kind: 'ultimate_hit', x: 2.1 * mirror, y: 1.1, z: 0, color, scale: 1.1 },
      shake: 0.4,
    },
    {
      tick: Math.round(210 * beatScale),
      attackerX: 4.5 * mirror,
      defenderX: 2.2 * mirror,
      vfx: { kind: 'ultimate_teleport', x: 4.5 * mirror, y: 1.2, z: 0, color, scale: 1.2 },
    },
    {
      tick: Math.round(245 * beatScale),
      vfx: { kind: 'ultimate_hit', x: 2 * mirror, y: 1.6, z: 0, color, scale: 1.25 },
      shake: 0.55,
    },
    {
      tick: Math.round(300 * beatScale),
      attackerX: -2.8 * mirror,
      defenderX: 1.1 * mirror,
      facing: mirror === 1 ? 1 : -1,
      attackerClip: finishClip,
      vfx: { kind: kind === 'domain' ? 'domain_open' : 'ultimate_charge_final', x: -2.8 * mirror, y: 1.4, z: 0, color, scale: 2 },
      shake: 0.2,
    },
    {
      tick: Math.round(330 * beatScale),
      vfx: { kind: 'ultimate_energy_gather', x: -1 * mirror, y: 1.5, z: 0, color, scale: 2.4 },
      shake: 0.4,
    },
    {
      tick: finalTick,
      vfx: { kind: kind === 'domain' ? 'black_hole_collapse' : 'ultimate_finish', x: 0.2 * mirror, y: 1.4, z: 0, color, scale: 3 },
      flash: { color: '#ffffff', opacity: 0.9, ticks: 6 },
      shake: 1.2,
    },
    {
      tick: Math.round(430 * beatScale),
      attackerX: -1.2 * mirror,
      defenderX: 2.6 * mirror,
      attackerClip: 'win',
      defenderClip: 'launched',
    },
  ];
  const hitTicks = earlyTicks.map((t) => Math.round(t * beatScale));
  const hits: CinematicHit[] = [
    ...hitTicks.map((tick, index) => {
      // Spread the shared early budget with running remainders so the five
      // flinches always sum to `earlyCombined`.
      const before = Math.round((earlyCombined * index) / hitTicks.length);
      const after = Math.round((earlyCombined * (index + 1)) / hitTicks.length);
      return {
        tick,
        damage: Math.max(1, after - before),
        flinch: index >= 3 ? 'hitHeavy' : 'hitLight',
        vfx: 'ultimate_hit',
        scale: index >= 3 ? 1.2 : 1,
        shake: index >= 3 ? 0.5 : 0.4,
      };
    }),
    { tick: finalTick, damage: final, flinch: 'launched', vfx: 'ultimate_finish', scale: 2.4, shake: 1.3, final: true },
  ];
  return {
    id: `${id}_ultimate`,
    clips: { charge: chargeClip, barrage: barrageClip, finish: finishClip },
    title: definition.ultimateName || ultimate?.name || 'LIMIT BREAK',
    subtitle: spec ? `${spec.universe.toUpperCase()} // ${spec.archetype.toUpperCase()}` : 'LIMIT BREAK',
    color,
    accent,
    duration,
    finalDamageTick: finalTick,
    camera,
    beats,
    hits,
  };
}

const generatedScriptCache = new Map<string, UltimateScript>();

export function getUltimateScript(definition: FighterDefinition): UltimateScript {
  if (definition.id === 'ryujin') return ULTIMATE_SCRIPTS.ryujin;
  if (definition.id === 'shiro') return ULTIMATE_SCRIPTS.shiro;
  const cached = generatedScriptCache.get(definition.id);
  if (cached) return cached;
  const script = buildGeneratedScript(definition);
  generatedScriptCache.set(definition.id, script);
  return script;
}

export class CinematicDirector {
  readonly script: UltimateScript;
  readonly attacker: 0 | 1;
  readonly defender: 0 | 1;
  readonly attackerId: string;
  tick = 0;
  active = true;
  attackerClip = 'ult_charge';
  defenderClip = 'idle';
  flinchVersion = 0;
  clipVersion = 0;
  cameraKey: CinematicCameraKey;
  private beatIndex = 0;
  private hitIndex = 0;
  private pendingEnd = false;

  constructor(attackerIndex: 0 | 1, definition: FighterDefinition) {
    this.attacker = attackerIndex;
    this.defender = attackerIndex === 0 ? 1 : 0;
    this.attackerId = definition.id;
    this.script = getUltimateScript(definition);
    this.cameraKey = this.script.camera[0];
    this.attackerClip = this.script.clips?.charge ?? 'ult_charge';
  }

  begin(battle: Battle): void {
    const attacker = battle.fighters[this.attacker];
    const defender = battle.fighters[this.defender];
    attacker.beginCinematic();
    defender.state = 'cinematic';
    defender.stateTicks = 0;
    defender.move = null;
    defender.vx = 0;
    defender.vy = 0;
    defender.bufferedPress = 0;
    attacker.facing = defender.x >= attacker.x ? 1 : -1;
    defender.facing = attacker.facing === 1 ? -1 : 1;
    battle.eventBus.emit('ultimateStart', {
      side: this.attacker === 0 ? 'left' : 'right',
      fighterId: this.attackerId,
      name: this.script.title,
    });
    battle.eventBus.emit('announce', { text: this.script.title, sub: this.script.subtitle, tone: this.attackerId === 'ryujin' ? 'hero' : 'void', ticks: 120 });
    battle.eventBus.emit('letterbox', { amount: 1, ticks: 40 });
    battle.eventBus.emit('slowmo', { scale: 0.55, ticks: 12 });
    battle.eventBus.emit('vfx', { kind: 'cinematic_enter', x: 0, y: 1.5, z: 0, color: this.script.color, scale: 1.4, side: this.attacker === 0 ? 'left' : 'right' });
    battle.emitSfx('ultimate_start', 1);
  }

  update(battle: Battle): void {
    if (!this.active) return;
    const attacker = battle.fighters[this.attacker];
    const defender = battle.fighters[this.defender];
    this.tick++;

    while (this.beatIndex < this.script.beats.length && this.script.beats[this.beatIndex].tick <= this.tick) {
      this.applyBeat(battle, this.script.beats[this.beatIndex], attacker, defender);
      this.beatIndex++;
    }
    while (this.hitIndex < this.script.hits.length && this.script.hits[this.hitIndex].tick <= this.tick) {
      this.applyHit(battle, this.script.hits[this.hitIndex], attacker, defender);
      this.hitIndex++;
    }
    // A pacing round can land an early flinch that drops the defender before
    // the finisher. Hold the KO until the final hit so the ultimate always
    // resolves its scripted finish instead of falling back to a plain KO.
    if (defender.health <= 0 && this.hitIndex < this.script.hits.length && defender.state !== 'ko') {
      defender.health = 1;
    }
    this.updateCamera();

    if (this.tick >= this.script.duration && !this.pendingEnd) {
      this.pendingEnd = true;
      this.finish(battle);
    }
  }

  private applyBeat(battle: Battle, beat: CinematicBeat, attacker: FighterSim, defender: FighterSim): void {
    if (beat.attackerX !== undefined) attacker.x = beat.attackerX;
    if (beat.attackerY !== undefined) attacker.y = beat.attackerY;
    if (beat.defenderX !== undefined) defender.x = beat.defenderX;
    if (beat.defenderY !== undefined) defender.y = beat.defenderY;
    if (beat.facing !== undefined) {
      attacker.facing = beat.facing;
      defender.facing = beat.facing === 1 ? -1 : 1;
    }
    attacker.prevX = attacker.x;
    defender.prevX = defender.x;
    if (beat.attackerClip) {
      this.attackerClip = beat.attackerClip;
      this.clipVersion++;
    }
    if (beat.defenderClip) {
      this.defenderClip = beat.defenderClip;
      this.flinchVersion++;
    }
    if (beat.flash) battle.eventBus.emit('flash', { color: beat.flash.color, opacity: beat.flash.opacity, ticks: beat.flash.ticks });
    if (beat.letterbox !== undefined) battle.eventBus.emit('letterbox', { amount: beat.letterbox, ticks: 30 });
    if (beat.speedlines !== undefined) battle.eventBus.emit('speedlines', { strength: beat.speedlines, ticks: 20 });
    if (beat.shake) battle.shake(beat.shake, 16);
    if (beat.vfx) {
      battle.eventBus.emit('vfx', {
        kind: beat.vfx.kind,
        x: beat.vfx.x,
        y: beat.vfx.y,
        z: beat.vfx.z,
        color: beat.vfx.color ?? this.script.color,
        scale: beat.vfx.scale ?? 1,
        side: this.attacker === 0 ? 'left' : 'right',
      });
    }
  }

  private applyHit(battle: Battle, hit: CinematicHit, attacker: FighterSim, defender: FighterSim): void {
    defender.health = Math.max(0, defender.health - hit.damage);
    // Attackers transition to their cinematic idles every frame, so refresh the
    // combo window here; otherwise the streak would drop between beats.
    attacker.addCombo(hit.damage);
    attacker.comboTimer = 90;
    this.defenderClip = hit.flinch;
    this.flinchVersion++;
    if (!hit.final) {
      this.attackerClip = this.script.clips?.barrage ?? 'ult_barrage';
      this.clipVersion++;
    }
    battle.eventBus.emit('hit', {
      attackerId: attacker.definition.id,
      defenderId: defender.definition.id,
      damage: hit.damage,
      rawDamage: hit.damage,
      point: { x: defender.x, y: 1.35 + (this.tick % 3) * 0.08, z: 0 },
      guard: false,
      parry: false,
      critical: true,
      combo: attacker.comboHits,
      impact: hit.final ? 'ultimate' : 'energy',
      attackerSide: this.attacker === 0 ? 'left' : 'right',
      facing: attacker.facing,
    });
    battle.eventBus.emit('vfx', {
      kind: hit.vfx,
      x: defender.x,
      y: 1.35,
      z: 0,
      color: this.script.color,
      scale: hit.scale,
      side: this.attacker === 0 ? 'left' : 'right',
    });
    battle.eventBus.emit('combo', { side: this.attacker === 0 ? 'left' : 'right', hits: attacker.comboHits, damage: attacker.comboDamage });
    battle.shake(hit.shake, hit.final ? 26 : 11);
    battle.eventBus.emit('impactFrame', { strength: hit.final ? 0.9 : 0.3, invert: Boolean(hit.final) });
    battle.eventBus.emit('speedlines', { strength: hit.final ? 1 : 0.4, ticks: hit.final ? 24 : 8 });
    battle.emitSfx(hit.final ? 'ultimate_finish' : 'cinematic_hit', hit.final ? 1.2 : 0.7);
    if (defender.health <= 0 && !hit.final) {
      defender.health = 1;
    }
    if (hit.final) {
      defender.y = Math.max(defender.y, 0.2);
      defender.vy = 8;
      defender.hitstunTicks = 90;
    }
  }

  updateCamera(): void {
    const keys = this.script.camera;
    let a = keys[0];
    let b = keys[keys.length - 1];
    for (let i = 0; i < keys.length - 1; i++) {
      if (this.tick >= keys[i].tick && this.tick <= keys[i + 1].tick) {
        a = keys[i];
        b = keys[i + 1];
        break;
      }
    }
    if (this.tick <= keys[0].tick) {
      a = keys[0];
      b = keys[0];
    }
    if (this.tick >= keys[keys.length - 1].tick) {
      a = keys[keys.length - 1];
      b = a;
    }
    const span = b.tick - a.tick;
    const raw = span <= 0 ? 1 : (this.tick - a.tick) / span;
    const w = b.cut ? 0 : a.ease === 'out' ? easeOutCubic(raw) : a.ease === 'in' ? easeInOutCubic(raw) : smoothstep(raw);
    this.cameraKey = {
      tick: this.tick,
      x: a.x + (b.x - a.x) * w,
      y: a.y + (b.y - a.y) * w,
      z: a.z + (b.z - a.z) * w,
      lookX: a.lookX + (b.lookX - a.lookX) * w,
      lookY: a.lookY + (b.lookY - a.lookY) * w,
      lookZ: a.lookZ + (b.lookZ - a.lookZ) * w,
      fov: a.fov + (b.fov - a.fov) * w,
      shake: (a.shake ?? 0) * (1 - w) + (b.shake ?? 0) * w,
    };
  }

  private finish(battle: Battle): void {
    this.active = false;
    battle.eventBus.emit('letterbox', { amount: 0, ticks: 30 });
    battle.eventBus.emit('ultimateEnd', { side: this.attacker === 0 ? 'left' : 'right' });
    battle.finishCinematic(this.attacker, this.defender);
  }
}
