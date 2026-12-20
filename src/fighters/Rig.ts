import {
  AdditiveBlending,
  BackSide,
  Bone,
  BoxGeometry,
  BufferAttribute,
  BufferGeometry,
  CanvasTexture,
  CircleGeometry,
  Color,
  ConeGeometry,
  CylinderGeometry,
  Float32BufferAttribute,
  Group,
  Matrix4,
  Mesh,
  MeshBasicMaterial,
  MeshStandardMaterial,
  MeshToonMaterial,
  PlaneGeometry,
  Quaternion,
  RingGeometry,
  Skeleton,
  SkinnedMesh,
  SphereGeometry,
  SRGBColorSpace,
  TorusGeometry,
  Uint16BufferAttribute,
  Vector3,
  type Material,
} from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import { applyInk, type InkBinding } from '@xymeow/three-anime-style';
import { BONE_NAMES, type BoneName } from '../animation/types';
import { FormLayer, type StandStyle } from './FormLayer';
import type { FormBlueprint, UniverseId } from './roster/Shared';

export interface RigOptions {
  /** Forms drive hair-colour silhouette additions and the form layer. */
  forms?: readonly FormBlueprint[];
  universe?: UniverseId;
}

/**
 * JoJo-style stand users get a persistent spectral stand. Picking by universe
 * keeps Rig.ts free of roster data imports.
 */
const UNIVERSE_STANDS: Partial<Record<UniverseId, StandStyle>> = {
  jojo: 'spectral',
};

export type HairStyle = 'spiky' | 'swept' | 'upright' | 'long' | 'pompadour' | 'wild' | 'bald' | 'short' | 'ponytail' | 'flame';
export type OutfitStyle = 'gi' | 'coat' | 'armor' | 'vest' | 'shihakusho' | 'captain' | 'suit' | 'school' | 'akatsuki' | 'pirate';
export type WeaponKind = 'none' | 'katana' | 'nodachi' | 'threeSwords' | 'gunbai' | 'staff';
export type RigTrait =
  | 'strawHat'
  | 'cap'
  | 'spottedHat'
  | 'headband'
  | 'mask'
  | 'spiralMask'
  | 'beard'
  | 'tail'
  | 'chain'
  | 'cape'
  | 'scarf'
  | 'shoulderArmor'
  | 'akatsuki'
  | 'captainHaori'
  | 'schoolJacket'
  | 'vest'
  | 'orbs'
  | 'glasses'
  | 'halo';

export interface RigStyle {
  id: string;
  skin: string;
  skinShadow: string;
  hair: string;
  hairShadow: string;
  primary: string;
  secondary: string;
  accent: string;
  trim: string;
  boots: string;
  eye: string;
  aura: string;
  energy: string;
  hairType: HairStyle;
  outfit: OutfitStyle;
  scale: number;
  bulk?: number;
  weapon?: WeaponKind;
  weaponMetal?: string;
  traits?: RigTrait[];
  aura2?: string;
}

interface BoneSpec {
  name: BoneName;
  parent: BoneName | null;
  pos: [number, number, number];
}

const BONE_SPECS: BoneSpec[] = [
  { name: 'hips', parent: null, pos: [0, 0.94, 0] },
  { name: 'spine', parent: 'hips', pos: [0, 0.15, 0] },
  { name: 'chest', parent: 'spine', pos: [0, 0.18, 0] },
  { name: 'neck', parent: 'chest', pos: [0, 0.265, 0] },
  { name: 'head', parent: 'neck', pos: [0, 0.095, 0] },
  { name: 'shoulderL', parent: 'chest', pos: [0.205, 0.22, 0] },
  { name: 'upperArmL', parent: 'shoulderL', pos: [0.07, 0, 0] },
  { name: 'lowerArmL', parent: 'upperArmL', pos: [0, -0.315, 0] },
  { name: 'handL', parent: 'lowerArmL', pos: [0, -0.3, 0] },
  { name: 'shoulderR', parent: 'chest', pos: [-0.205, 0.22, 0] },
  { name: 'upperArmR', parent: 'shoulderR', pos: [-0.07, 0, 0] },
  { name: 'lowerArmR', parent: 'upperArmR', pos: [0, -0.315, 0] },
  { name: 'handR', parent: 'lowerArmR', pos: [0, -0.3, 0] },
  { name: 'thighL', parent: 'hips', pos: [0.115, -0.05, 0] },
  { name: 'shinL', parent: 'thighL', pos: [0, -0.43, 0] },
  { name: 'footL', parent: 'shinL', pos: [0, -0.415, 0] },
  { name: 'thighR', parent: 'hips', pos: [-0.115, -0.05, 0] },
  { name: 'shinR', parent: 'thighR', pos: [0, -0.43, 0] },
  { name: 'footR', parent: 'shinR', pos: [0, -0.415, 0] },
  { name: 'hairBack', parent: 'head', pos: [0, 0.12, -0.07] },
  { name: 'hairL', parent: 'head', pos: [0.11, 0.1, -0.02] },
  { name: 'hairR', parent: 'head', pos: [-0.11, 0.1, -0.02] },
  { name: 'bandTail', parent: 'head', pos: [0, 0.06, -0.115] },
  { name: 'sash', parent: 'hips', pos: [0, 0, -0.11] },
  { name: 'coatL', parent: 'hips', pos: [0.12, -0.02, -0.075] },
  { name: 'coatR', parent: 'hips', pos: [-0.12, -0.02, -0.075] },
  { name: 'tail1', parent: 'hips', pos: [0, -0.02, -0.1] },
  { name: 'tail2', parent: 'tail1', pos: [0, -0.34, 0] },
];

interface GeoPart {
  geometry: BufferGeometry;
  bone: BoneName;
  size: number;
  key: string;
}

const colorCache = new Map<string, Color>();
function color(hex: string): Color {
  let c = colorCache.get(hex);
  if (!c) {
    c = new Color(hex);
    colorCache.set(hex, c);
  }
  return c;
}

function stripToCore(geometry: BufferGeometry, tint: Color): BufferGeometry {
  if (!geometry.attributes.normal) geometry.computeVertexNormals();
  if (!geometry.attributes.uv) {
    const count = geometry.attributes.position.count;
    geometry.setAttribute('uv', new BufferAttribute(new Float32Array(count * 2), 2));
  }
  for (const name of Object.keys(geometry.attributes)) {
    if (!['position', 'normal', 'uv'].includes(name)) geometry.deleteAttribute(name);
  }
  geometry.clearGroups();
  const count = geometry.attributes.position.count;
  const colors = new Float32Array(count * 3);
  for (let i = 0; i < count; i++) {
    colors[i * 3] = tint.r;
    colors[i * 3 + 1] = tint.g;
    colors[i * 3 + 2] = tint.b;
  }
  geometry.setAttribute('color', new Float32BufferAttribute(colors, 3));
  return geometry;
}

function triangleGeometry(
  a: [number, number, number],
  b: [number, number, number],
  c: [number, number, number],
): BufferGeometry {
  const geometry = new BufferGeometry();
  geometry.setAttribute('position', new Float32BufferAttribute([...a, ...b, ...c], 3));
  geometry.setIndex([0, 1, 2]);
  geometry.computeVertexNormals();
  return geometry;
}

interface FaceLook {
  mask: boolean;
  spiralMask: boolean;
  beard: boolean;
  hat: boolean;
  headband: boolean;
}

/**
 * Face decals are driven by wearable traits, never by fighter id. The model
 * faces +Z, so the canvas is read as a straight-on portrait; the plane itself
 * is placed just outside the head/hair shell.
 */
function createFaceTexture(style: RigStyle, look: FaceLook): CanvasTexture {
  const canvas = document.createElement('canvas');
  canvas.width = 512;
  canvas.height = 256;
  const ctx = canvas.getContext('2d');
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  texture.anisotropy = 4;
  if (!ctx) return texture;
  paintFace(ctx, style, look);
  texture.needsUpdate = true;
  return texture;
}

/** Draws the base portrait. Split out so a form can repaint the same canvas. */
function paintFace(ctx: CanvasRenderingContext2D, style: RigStyle, look: FaceLook): void {
  ctx.clearRect(0, 0, 512, 256);
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';

  const eye = (cx: number, cy: number, s: number) => {
    // Pale sclera keeps dark eye colours legible against dark skin tones.
    ctx.save();
    ctx.shadowColor = style.eye;
    ctx.shadowBlur = 16;
    ctx.fillStyle = '#f4efe5';
    ctx.beginPath();
    ctx.moveTo(cx - 44 * s, cy + 2 * s);
    ctx.quadraticCurveTo(cx - 22 * s, cy - 30 * s, cx + 18 * s, cy - 17 * s);
    ctx.quadraticCurveTo(cx + 46 * s, cy - 5 * s, cx + 38 * s, cy + 10 * s);
    ctx.quadraticCurveTo(cx + 2 * s, cy + 27 * s, cx - 44 * s, cy + 2 * s);
    ctx.closePath();
    ctx.fill();
    ctx.restore();

    ctx.save();
    ctx.shadowColor = style.eye;
    ctx.shadowBlur = 22;
    ctx.fillStyle = style.eye;
    ctx.beginPath();
    ctx.ellipse(cx - 2 * s, cy + 1 * s, 15 * s, 18 * s, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();

    ctx.fillStyle = '#14101a';
    ctx.beginPath();
    ctx.ellipse(cx - 2 * s, cy + 2 * s, 5.5 * s, 11 * s, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = 'rgba(255, 255, 255, 0.9)';
    ctx.beginPath();
    ctx.arc(cx + 3 * s, cy - 6 * s, 4 * s, 0, Math.PI * 2);
    ctx.fill();

    ctx.strokeStyle = style.hairShadow;
    ctx.lineWidth = 7 * s;
    ctx.beginPath();
    ctx.moveTo(cx - 46 * s, cy + 3 * s);
    ctx.quadraticCurveTo(cx - 18 * s, cy - 26 * s, cx + 18 * s, cy - 14 * s);
    ctx.stroke();
  };

  if (look.spiralMask) {
    // A single offset eye peering through the mask's aperture.
    ctx.save();
    ctx.strokeStyle = style.hairShadow;
    ctx.shadowColor = style.accent;
    ctx.shadowBlur = 10;
    ctx.lineWidth = 6;
    ctx.beginPath();
    ctx.arc(258, 122, 84, 0.45, 4.1);
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(258, 122, 52, 4.35, 7.65);
    ctx.stroke();
    ctx.restore();

    ctx.fillStyle = '#07060c';
    ctx.beginPath();
    ctx.arc(340, 112, 42, 0, Math.PI * 2);
    ctx.fill();
    eye(340, 114, 0.72);
  } else {
    eye(162, 118, 1);
    eye(350, 118, 1);

    ctx.strokeStyle = style.hairShadow;
    ctx.lineWidth = 9;
    ctx.beginPath();
    ctx.moveTo(104, 86);
    ctx.quadraticCurveTo(154, 68, 206, 86);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(306, 86);
    ctx.quadraticCurveTo(358, 68, 408, 84);
    ctx.stroke();
  }

  if (look.mask) {
    ctx.fillStyle = style.secondary;
    ctx.beginPath();
    ctx.moveTo(46, 166);
    ctx.quadraticCurveTo(256, 140, 466, 166);
    ctx.quadraticCurveTo(482, 238, 256, 252);
    ctx.quadraticCurveTo(30, 238, 46, 166);
    ctx.fill();
    ctx.strokeStyle = style.secondary;
    ctx.lineWidth = 5;
    ctx.beginPath();
    ctx.moveTo(52, 168);
    ctx.quadraticCurveTo(256, 144, 460, 168);
    ctx.stroke();
    ctx.strokeStyle = style.hairShadow;
    ctx.lineWidth = 2.5;
    ctx.beginPath();
    ctx.moveTo(64, 218);
    ctx.quadraticCurveTo(256, 246, 448, 216);
    ctx.stroke();
  } else if (look.beard) {
    // Moustache reads above the merged beard geometry.
    ctx.strokeStyle = style.hair;
    ctx.lineWidth = 12;
    ctx.beginPath();
    ctx.moveTo(204, 188);
    ctx.quadraticCurveTo(232, 202, 252, 194);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(308, 188);
    ctx.quadraticCurveTo(280, 202, 260, 194);
    ctx.stroke();
  } else {
    ctx.strokeStyle = '#2a1a1b';
    ctx.lineWidth = 4;
    ctx.beginPath();
    ctx.moveTo(226, 208);
    ctx.quadraticCurveTo(256, 216, 290, 207);
    ctx.stroke();
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.24)';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(230, 203);
    ctx.quadraticCurveTo(256, 211, 286, 203);
    ctx.stroke();
  }
}

type PartAdder = (bone: BoneName, geo: BufferGeometry, colorHex: string) => void;
type AddJoint = (boneName: BoneName, radius: number, colorHex: string, sx?: number, sy?: number, sz?: number) => void;
type AddSegment = (boneName: BoneName, length: number, topR: number, bottomR: number, colorHex: string, radialSegments?: number) => void;

interface BuildContext {
  style: RigStyle;
  traits: Set<RigTrait>;
  skin: string;
  bulk: number;
  /** Torso width multiplier derived from bulk. */
  bw: number;
  /** Limb radius multiplier derived from bulk. */
  lw: number;
  addPart: PartAdder;
  addJoint: AddJoint;
  addSegment: AddSegment;
}

function boxPart(
  ctx: BuildContext,
  bone: BoneName,
  w: number,
  h: number,
  d: number,
  x: number,
  y: number,
  z: number,
  hex: string,
  rx = 0,
  ry = 0,
  rz = 0,
): void {
  const geo = new BoxGeometry(w, h, d);
  if (rx) geo.rotateX(rx);
  if (ry) geo.rotateY(ry);
  if (rz) geo.rotateZ(rz);
  geo.translate(x, y, z);
  ctx.addPart(bone, geo, hex);
}

function cylinderPart(
  ctx: BuildContext,
  bone: BoneName,
  topR: number,
  bottomR: number,
  height: number,
  x: number,
  y: number,
  z: number,
  hex: string,
  rx = 0,
  ry = 0,
  rz = 0,
  radialSegments = 8,
  openEnded = false,
): void {
  const geo = new CylinderGeometry(topR, bottomR, height, radialSegments, 1, openEnded);
  if (rx) geo.rotateX(rx);
  if (ry) geo.rotateY(ry);
  if (rz) geo.rotateZ(rz);
  geo.translate(x, y, z);
  ctx.addPart(bone, geo, hex);
}

function spherePart(
  ctx: BuildContext,
  bone: BoneName,
  radius: number,
  x: number,
  y: number,
  z: number,
  hex: string,
  sx = 1,
  sy = 1,
  sz = 1,
): void {
  const geo = new SphereGeometry(radius, 9, 6);
  geo.scale(sx, sy, sz);
  geo.translate(x, y, z);
  ctx.addPart(bone, geo, hex);
}

function torusPart(
  ctx: BuildContext,
  bone: BoneName,
  radius: number,
  tube: number,
  x: number,
  y: number,
  z: number,
  hex: string,
  rx = 0,
  ry = 0,
  rz = 0,
  radialSegments = 4,
  tubularSegments = 12,
): void {
  const geo = new TorusGeometry(radius, tube, radialSegments, tubularSegments);
  if (rx) geo.rotateX(rx);
  if (ry) geo.rotateY(ry);
  if (rz) geo.rotateZ(rz);
  geo.translate(x, y, z);
  ctx.addPart(bone, geo, hex);
}

function conePart(
  ctx: BuildContext,
  bone: BoneName,
  radius: number,
  height: number,
  x: number,
  y: number,
  z: number,
  hex: string,
  rx = 0,
  rz = 0,
  segments = 6,
): void {
  const geo = new ConeGeometry(radius, height, segments, 1);
  geo.translate(0, height / 2, 0);
  if (rx) geo.rotateX(rx);
  if (rz) geo.rotateZ(rz);
  geo.translate(x, y, z);
  ctx.addPart(bone, geo, hex);
}

/** A domed skullcap that bridges the head to every hair silhouette. */
function hairCap(ctx: BuildContext, hex: string, radius = 0.18, y = 0.09, z = 0): void {
  const geo = new SphereGeometry(radius, 10, 6, 0, Math.PI * 2, 0, Math.PI * 0.4);
  geo.scale(1, 0.96, 1);
  geo.translate(0, y, z);
  ctx.addPart('head', geo, hex);
}

/**
 * Adds the few extra long strands a transformed silhouette needs (Super Saiyan
 * length on spiky/upright/flame hair) without changing the untransformed build.
 * Only called when a form supplies a hair colour.
 */
function makeHairRefinement(ctx: BuildContext): void {
  const hair = ctx.style.hair;
  const shadow = ctx.style.hairShadow;
  switch (ctx.style.hairType) {
    case 'spiky': {
      conePart(ctx, 'hairBack', 0.075, 0.74, 0, 0.06, -0.06, hair, -1.02, 0.06);
      conePart(ctx, 'hairBack', 0.06, 0.64, 0.07, 0.04, -0.07, shadow, -1.12, 0.22);
      conePart(ctx, 'hairBack', 0.06, 0.62, -0.07, 0.04, -0.07, shadow, -1.12, -0.22);
      conePart(ctx, 'hairL', 0.05, 0.5, 0.01, -0.02, 0, hair, -0.75, -0.3);
      conePart(ctx, 'hairR', 0.05, 0.5, -0.01, -0.02, 0, hair, -0.75, 0.3);
      break;
    }
    case 'upright': {
      conePart(ctx, 'hairBack', 0.085, 0.82, 0, 0.05, -0.04, hair, -0.32, 0.02);
      conePart(ctx, 'hairBack', 0.06, 0.6, 0.07, -0.02, -0.05, shadow, -0.62, -0.16);
      conePart(ctx, 'hairBack', 0.06, 0.6, -0.07, -0.02, -0.05, shadow, -0.62, 0.16);
      break;
    }
    case 'flame': {
      conePart(ctx, 'hairBack', 0.095, 0.8, 0, -0.04, -0.03, hair, -1.05, 0.03);
      conePart(ctx, 'hairBack', 0.07, 0.62, 0.06, -0.06, -0.05, shadow, -1.18, -0.2);
      conePart(ctx, 'hairBack', 0.07, 0.62, -0.06, -0.06, -0.05, shadow, -1.18, 0.2);
      break;
    }
    default:
      // Other hair types already read their length; the long-hair shell in the
      // form layer supplies the extra silhouette.
      break;
  }
}

function makeHair(ctx: BuildContext): void {
  const { style } = ctx;
  const hair = style.hair;
  const shadow = style.hairShadow;
  const bulk = ctx.bulk;

  switch (style.hairType) {
    case 'spiky': {
      hairCap(ctx, hair);
      const spikes: Array<[BoneName, number, number, number, number, number, number, number]> = [
        ['hairBack', 0, 0.18, -0.03, -0.1, 0, 0.085, 0.46],
        ['hairBack', 0, 0.22, -0.09, -0.55, 0, 0.075, 0.36],
        ['hairBack', 0.06, 0.19, -0.1, -0.62, 0.16, 0.06, 0.32],
        ['hairBack', -0.06, 0.19, -0.1, -0.62, -0.16, 0.06, 0.32],
        ['hairL', 0.1, 0.17, 0.01, 0.1, -0.62, 0.065, 0.34],
        ['hairL', 0.13, 0.13, -0.03, -0.3, -0.9, 0.05, 0.27],
        ['hairR', -0.1, 0.17, 0.01, 0.1, 0.62, 0.065, 0.34],
        ['hairR', -0.13, 0.13, -0.03, -0.3, 0.9, 0.05, 0.27],
        ['head', 0.04, 0.18, 0.07, 0.3, -0.28, 0.07, 0.33],
        ['head', -0.04, 0.18, 0.07, 0.3, 0.28, 0.07, 0.33],
        ['head', 0, 0.15, 0.11, 0.55, 0, 0.055, 0.22],
      ];
      for (const [bone, x, y, z, rx, rz, radius, height] of spikes) {
        if (ctx.traits.has('spiralMask') && bone === 'head') continue;
        conePart(ctx, bone, radius, height, x, y, z, hair, rx, rz);
        conePart(ctx, bone, radius * 0.52, height * 0.52, x, y, z, shadow, rx, rz, 5);
      }
      // Short fringe tufts break the cap hairline without covering the eyes.
      if (!ctx.traits.has('spiralMask')) {
        conePart(ctx, 'head', 0.032, 0.085, 0.09, 0.17, 0.095, hair, -0.4, 2.2, 5);
        conePart(ctx, 'head', 0.026, 0.07, 0.02, 0.175, 0.1, hair, -0.4, 2.5, 5);
        conePart(ctx, 'head', 0.032, 0.085, -0.09, 0.17, 0.095, hair, -0.4, -2.2, 5);
      }
      break;
    }
    case 'swept': {
      hairCap(ctx, hair, 0.18, 0.11, -0.005);
      // A side-parted fringe sweeps across the brow instead of forming a band.
      conePart(ctx, 'head', 0.082, 0.31, 0.07, 0.19, 0.065, hair, -0.18, 1.5);
      conePart(ctx, 'head', 0.06, 0.27, 0.02, 0.195, 0.06, hair, -0.32, 1.28);
      conePart(ctx, 'head', 0.048, 0.2, -0.02, 0.18, 0.08, shadow, -0.26, 1.08);
      conePart(ctx, 'head', 0.052, 0.19, 0.12, 0.17, 0.05, hair, -0.35, 0.58);
      boxPart(ctx, 'head', 0.022, 0.16, 0.04, 0.045, 0.205, 0.08, shadow, 0, 0, 0.28);
      conePart(ctx, 'hairBack', 0.092, 0.36, 0.01, 0.06, 0, hair, -0.72, 0.2);
      conePart(ctx, 'hairBack', 0.072, 0.31, 0.075, 0.04, -0.02, hair, -0.86, 0.4);
      conePart(ctx, 'hairBack', 0.072, 0.31, -0.07, 0.04, -0.02, shadow, -0.86, -0.4);
      conePart(ctx, 'hairL', 0.055, 0.24, 0, 0.01, 0, hair, 2.55, 0.15);
      conePart(ctx, 'hairR', 0.055, 0.24, 0, 0.01, 0, hair, 2.55, -0.15);
      boxPart(ctx, 'head', 0.032, 0.1, 0.026, 0.145, 0.02, 0.055, hair, 0, 0, -0.1);
      boxPart(ctx, 'head', 0.032, 0.1, 0.026, -0.145, 0.02, 0.055, hair, 0, 0, 0.1);
      break;
    }
    case 'upright': {
      hairCap(ctx, hair, 0.18, 0.1, -0.01);
      const upright: Array<[number, number, number, number, number, number]> = [
        [0, 0.14, 0.01, -0.1, 0, 0.095],
        [0.075, 0.13, -0.01, -0.18, -0.18, 0.08],
        [-0.075, 0.13, -0.01, -0.18, 0.18, 0.08],
        [0.045, 0.12, -0.06, -0.55, -0.1, 0.07],
        [-0.05, 0.12, -0.06, -0.55, 0.1, 0.07],
      ];
      for (let i = 0; i < upright.length; i++) {
        const [x, y, z, rx, rz, radius] = upright[i];
        const height = i < 3 ? 0.58 : 0.48;
        conePart(ctx, 'head', radius, height, x, y, z, hair, rx, rz, 6);
        conePart(ctx, 'head', radius * 0.5, height * 0.55, x, y, z, shadow, rx, rz, 5);
      }
      break;
    }
    case 'long': {
      hairCap(ctx, hair, 0.185, 0.1, -0.01);
      // Back sheet reaches the waist; side locks frame the neck.
      const back = new CylinderGeometry(0.16 * ctx.lw, 0.105, 0.82, 7);
      back.scale(1, 1, 0.52);
      back.translate(0, -0.36, -0.15);
      ctx.addPart('hairBack', back, hair);
      const backShadow = new CylinderGeometry(0.13, 0.08, 0.76, 6);
      backShadow.scale(1, 1, 0.5);
      backShadow.translate(0, -0.36, -0.135);
      ctx.addPart('hairBack', backShadow, shadow);
      const lockL = new CylinderGeometry(0.055, 0.03, 0.62, 5);
      lockL.scale(1, 1, 0.65);
      lockL.translate(0, -0.3, -0.01);
      ctx.addPart('hairL', lockL, hair);
      const lockR = new CylinderGeometry(0.055, 0.03, 0.62, 5);
      lockR.scale(1, 1, 0.65);
      lockR.translate(0, -0.3, -0.01);
      ctx.addPart('hairR', lockR, hair);
      conePart(ctx, 'head', 0.045, 0.2, 0.1, 0.14, 0.075, hair, -0.12, 2.5);
      conePart(ctx, 'head', 0.045, 0.2, -0.1, 0.14, 0.075, shadow, -0.12, -2.5);
      if (bulk > 1.03) {
        conePart(ctx, 'hairBack', 0.06, 0.28, 0.07, -0.5, 0.0, hair, -1.2, 0.25);
        conePart(ctx, 'hairBack', 0.055, 0.24, -0.08, -0.55, 0.0, hair, -1.25, -0.2);
        conePart(ctx, 'hairL', 0.04, 0.22, 0.01, -0.42, 0.0, hair, -1.35, -0.2);
      }
      break;
    }
    case 'pompadour': {
      hairCap(ctx, hair, 0.175, 0.1, -0.01);
      // Tall rounded pompadour with a forward roll and a visible side part.
      spherePart(ctx, 'head', 0.14, 0, 0.225, 0.0, hair, 0.98, 1.02, 0.9);
      spherePart(ctx, 'head', 0.12, 0.005, 0.235, 0.085, hair, 1.1, 0.58, 0.8);
      spherePart(ctx, 'head', 0.095, 0, 0.19, 0.075, shadow, 1.08, 0.45, 0.8);
      conePart(ctx, 'head', 0.075, 0.22, 0.115, 0.2, 0.03, hair, -0.2, 0.95);
      conePart(ctx, 'head', 0.075, 0.22, -0.115, 0.2, 0.03, hair, -0.2, -0.95);
      boxPart(ctx, 'head', 0.018, 0.2, 0.035, 0.035, 0.245, 0.09, shadow, 0, 0, 0.22);
      boxPart(ctx, 'head', 0.05, 0.14, 0.035, 0.15, 0.015, 0.04, hair, 0, 0, -0.08);
      boxPart(ctx, 'head', 0.05, 0.14, 0.035, -0.15, 0.015, 0.04, hair, 0, 0, 0.08);
      break;
    }
    case 'wild': {
      hairCap(ctx, hair, 0.185, 0.1, -0.01);
      const stretch = 1 + Math.max(0, bulk - 1) * 0.8;
      const directions: Array<[BoneName, number, number, number, number, number, number, number]> = [
        ['hairBack', 0, 0.08, 0, -0.9, 0, 0.12, 0.55],
        ['hairBack', 0.075, 0.06, -0.02, -0.7, 0.35, 0.1, 0.5],
        ['hairBack', -0.07, 0.06, -0.02, -0.72, -0.35, 0.1, 0.5],
        ['hairBack', 0, 0.0, 0.02, -1.35, 0, 0.11, 0.42],
        ['hairL', 0.01, 0.03, 0, -0.2, -1.0, 0.095, 0.46],
        ['hairR', -0.01, 0.03, 0, -0.2, 1.0, 0.095, 0.46],
        ['head', 0.06, 0.16, 0.03, -0.15, 0.45, 0.09, 0.45],
        ['head', -0.06, 0.16, 0.03, -0.15, -0.45, 0.09, 0.45],
        ['head', 0, 0.17, 0.06, 0.05, 0.05, 0.085, 0.42],
      ];
      for (const [bone, x, y, z, rx, rz, radius, height] of directions) {
        conePart(ctx, bone, radius, height * stretch, x, y, z, hair, rx, rz, 6);
        if (radius > 0.095) {
          conePart(ctx, bone, radius * 0.48, height * stretch * 0.5, x, y, z, shadow, rx, rz, 5);
        }
      }
      const mane = new CylinderGeometry(0.13, 0.075, 0.5, 6);
      mane.scale(1, 1, 0.6);
      mane.translate(0, -0.42, -0.12);
      ctx.addPart('hairBack', mane, hair);
      boxPart(ctx, 'head', 0.05, 0.16, 0.035, 0.16, 0.01, 0.02, shadow, 0, 0, -0.12);
      boxPart(ctx, 'head', 0.05, 0.16, 0.035, -0.16, 0.01, 0.02, shadow, 0, 0, 0.12);
      break;
    }
    case 'bald': {
      // Bald silhouettes rely on the head, beard and outfits; no hair shell.
      break;
    }
    case 'short': {
      hairCap(ctx, hair, 0.172, 0.098, -0.012);
      const nape = new SphereGeometry(0.125, 8, 6);
      nape.scale(1, 0.62, 0.72);
      nape.translate(0, 0.035, -0.085);
      ctx.addPart('head', nape, hair);
      conePart(ctx, 'head', 0.045, 0.13, 0.055, 0.15, 0.085, hair, -0.45, 0.25, 5);
      conePart(ctx, 'head', 0.04, 0.11, -0.06, 0.155, 0.075, hair, -0.5, -0.2, 5);
      conePart(ctx, 'head', 0.032, 0.08, 0, 0.158, 0.1, shadow, -0.5, 0, 5);
      boxPart(ctx, 'head', 0.04, 0.12, 0.03, 0.15, 0.0, 0.045, hair, 0, 0, -0.08);
      boxPart(ctx, 'head', 0.04, 0.12, 0.03, -0.15, 0.0, 0.045, hair, 0, 0, 0.08);
      break;
    }
    case 'ponytail': {
      hairCap(ctx, hair, 0.178, 0.1, -0.005);
      const knot = new SphereGeometry(0.125, 9, 7);
      knot.scale(1, 0.78, 1.08);
      knot.translate(0, 0.085, -0.055);
      ctx.addPart('head', knot, hair);
      torusPart(ctx, 'head', 0.05, 0.013, 0, 0.07, -0.155, shadow, Math.PI / 2, 0, 0, 4, 9);
      const tail = new CylinderGeometry(0.062, 0.026, 0.55, 6);
      tail.rotateX(0.36);
      tail.translate(0, -0.2, -0.17);
      ctx.addPart('hairBack', tail, hair);
      const tailShadow = new CylinderGeometry(0.04, 0.018, 0.45, 5);
      tailShadow.rotateX(0.36);
      tailShadow.translate(0.018, -0.21, -0.155);
      ctx.addPart('hairBack', tailShadow, shadow);
      conePart(ctx, 'hairBack', 0.032, 0.14, 0, -0.5, -0.27, hair, 2.7, 0, 5);
      boxPart(ctx, 'head', 0.04, 0.13, 0.025, 0.15, 0.0, 0.045, hair, 0, 0, -0.06);
      boxPart(ctx, 'head', 0.04, 0.13, 0.025, -0.15, 0.0, 0.045, hair, 0, 0, 0.06);
      break;
    }
    case 'flame':
    default: {
      hairCap(ctx, hair, 0.185, 0.1, -0.01);
      conePart(ctx, 'head', 0.105, 0.58, 0, 0.145, 0.005, hair, -0.16, 0.03, 7);
      conePart(ctx, 'head', 0.082, 0.46, 0.065, 0.15, 0.025, hair, -0.3, 0.28, 6);
      conePart(ctx, 'head', 0.082, 0.46, -0.065, 0.15, 0.025, hair, -0.3, -0.28, 6);
      conePart(ctx, 'hairBack', 0.1, 0.52, 0, 0.04, 0, hair, -0.45, 0.05, 7);
      conePart(ctx, 'hairL', 0.07, 0.37, 0.01, 0.02, 0, hair, -0.4, -0.78, 6);
      conePart(ctx, 'hairR', 0.07, 0.37, -0.01, 0.02, 0, hair, -0.4, 0.78, 6);
      conePart(ctx, 'head', 0.055, 0.38, 0.06, 0.16, 0.035, shadow, -0.32, 0.18, 5);
      conePart(ctx, 'head', 0.055, 0.38, -0.06, 0.16, 0.035, shadow, -0.32, -0.18, 5);
      // Widow's peak sits between the brows, behind the face decal.
      const peak = new ConeGeometry(0.042, 0.1, 5, 1);
      peak.rotateZ(Math.PI);
      peak.translate(0, 0.135, 0.105);
      ctx.addPart('head', peak, shadow);
      break;
    }
  }
}

function armPalette(style: RigStyle): { shoulder: string; upper: string; lower: string } {
  switch (style.outfit) {
    case 'coat':
    case 'suit':
    case 'school':
    case 'captain':
    case 'pirate':
    case 'akatsuki':
      return { shoulder: style.primary, upper: style.primary, lower: style.primary };
    case 'armor':
      return { shoulder: style.secondary, upper: style.secondary, lower: style.skin };
    case 'shihakusho':
      return { shoulder: style.primary, upper: style.primary, lower: style.skin };
    case 'gi':
    case 'vest':
    default:
      return { shoulder: style.primary, upper: style.skin, lower: style.skin };
  }
}

function shinColor(style: RigStyle): string {
  switch (style.outfit) {
    case 'coat':
    case 'suit':
    case 'school':
    case 'captain':
    case 'pirate':
    case 'akatsuki':
    case 'shihakusho':
    case 'armor':
      return style.primary;
    case 'vest':
      return (style.bulk ?? 1) > 1.05 ? style.primary : style.skin;
    case 'gi':
    default:
      return style.skin;
  }
}

function buildCommonBody(ctx: BuildContext): void {
  const { style, skin, bw, lw, bulk } = ctx;
  const torsoColor = style.outfit === 'armor' ? style.secondary : style.primary;
  const beltColor = style.outfit === 'shihakusho' || style.outfit === 'captain' ? style.trim : style.accent;

  // Pelvis, waist and tapered torso.
  ctx.addJoint('hips', 0.155, style.primary, 1.05 * bw, 0.68, 0.9 * bw);
  const belt = new TorusGeometry(0.145 * bw, 0.028, 5, 12);
  belt.rotateX(Math.PI / 2);
  belt.translate(0, 0.005, 0);
  ctx.addPart('hips', belt, beltColor);
  ctx.addSegment('spine', 0.2, 0.155 * bw, 0.135 * bw, torsoColor, 10);
  ctx.addSegment('chest', 0.305, 0.205 * bw, 0.158 * bw, torsoColor, 10);
  ctx.addSegment('neck', 0.1, 0.05, 0.047, skin, 8);
  ctx.addJoint('head', 0.16, skin, 0.93 * (1 + (bulk - 1) * 0.15), 1.06, 0.9);

  // Arms.
  const arms = armPalette(style);
  const upperJointColor = arms.upper === skin ? skin : arms.upper;
  const lowerJointColor = arms.lower === skin ? skin : arms.lower;
  for (const side of ['L', 'R'] as const) {
    const sx = side === 'L' ? 1 : -1;
    ctx.addJoint(`shoulder${side}`, 0.085 * lw, arms.shoulder, 1.15, 0.8, 1);
    ctx.addJoint(`upperArm${side}`, 0.062 * lw, upperJointColor);
    ctx.addSegment(`upperArm${side}`, 0.315, 0.06 * lw, 0.047 * lw, arms.upper, 8);
    ctx.addJoint(`lowerArm${side}`, 0.052 * lw, lowerJointColor);
    ctx.addSegment(`lowerArm${side}`, 0.3, 0.052 * lw, 0.038 * lw, arms.lower, 8);
    const wrap = new CylinderGeometry(0.056 * lw, 0.052 * lw, 0.09, 8);
    wrap.translate(0, -0.255, 0);
    ctx.addPart(`lowerArm${side}`, wrap, style.trim);
    ctx.addJoint(`hand${side}`, 0.065 * lw, skin, 1.05, 1.1, 1);
    ctx.addJoint(`hand${side}`, 0.055 * lw, style.trim, 1, 0.6, 1);
    for (let f = 0; f < 3; f++) {
      const knuckle = new SphereGeometry(0.018, 6, 5);
      knuckle.translate(sx * 0.012 * (f - 1), -0.055, 0.045 + f * 0.008);
      ctx.addPart(`hand${side}`, knuckle, style.skinShadow);
    }

    if (style.outfit === 'gi') {
      cylinderPart(ctx, `upperArm${side}`, 0.077 * lw, 0.07 * lw, 0.14, 0, -0.055, 0, style.primary, 0, 0, 0, 8);
      cylinderPart(ctx, `upperArm${side}`, 0.079 * lw, 0.079 * lw, 0.025, 0, -0.125, 0, style.secondary, 0, 0, 0, 8);
      const wristBand = new CylinderGeometry(0.062 * lw, 0.062 * lw, 0.05, 8);
      wristBand.translate(0, -0.24, 0);
      ctx.addPart(`lowerArm${side}`, wristBand, style.secondary);
    } else if (style.outfit === 'shihakusho' || style.outfit === 'captain') {
      // Wide kimono sleeve over the upper arm, bare wrapped forearm.
      cylinderPart(ctx, `upperArm${side}`, 0.072 * lw, 0.108 * lw, 0.29, 0, -0.135, 0, style.primary, 0, 0, 0, 8);
      cylinderPart(ctx, `upperArm${side}`, 0.11 * lw, 0.11 * lw, 0.018, 0, -0.275, 0, style.trim, 0, 0, 0, 8);
      const foreWrap = new CylinderGeometry(0.055 * lw, 0.052 * lw, 0.2, 8);
      foreWrap.translate(0, -0.12, 0);
      ctx.addPart(`lowerArm${side}`, foreWrap, style.trim);
    } else if (style.outfit === 'armor') {
      const bracer = new CylinderGeometry(0.06 * lw, 0.056 * lw, 0.13, 8);
      bracer.translate(0, -0.13, 0);
      ctx.addPart(`lowerArm${side}`, bracer, style.trim);
      spherePart(ctx, `lowerArm${side}`, 0.02, 0, -0.195, 0.04, style.accent);
    } else if (style.outfit === 'suit' || style.outfit === 'coat' || style.outfit === 'school' || style.outfit === 'pirate' || style.outfit === 'akatsuki') {
      spherePart(ctx, `lowerArm${side}`, 0.012, sx * 0.02, -0.2, 0.045, style.accent, 1, 1, 0.6);
    }
  }

  // Legs.
  const shinHex = shinColor(style);
  for (const side of ['L', 'R'] as const) {
    ctx.addJoint(`thigh${side}`, 0.085 * lw, style.primary, 1, 0.92, 1);
    ctx.addSegment(`thigh${side}`, 0.43, 0.08 * lw, 0.062 * lw, style.primary, 9);
    ctx.addJoint(`shin${side}`, 0.068 * lw, shinHex);
    ctx.addSegment(`shin${side}`, 0.415, 0.064 * lw, 0.045 * lw, shinHex, 9);
    const boot = new CylinderGeometry(0.062 * lw, 0.058 * lw, 0.18, 8);
    boot.translate(0, -0.335, 0);
    ctx.addPart(`shin${side}`, boot, style.boots);
    const sole = new BoxGeometry(0.105, 0.085, 0.26);
    sole.translate(0, -0.002, 0.065);
    ctx.addPart(`foot${side}`, sole, style.boots);
    const toe = new SphereGeometry(0.062, 8, 6);
    toe.scale(0.9, 0.62, 1.3);
    toe.translate(0, 0, 0.17);
    ctx.addPart(`foot${side}`, toe, style.boots);

    if (style.outfit === 'gi' || style.outfit === 'vest') {
      const shinWrap = new BoxGeometry(0.018, 0.18, 0.075);
      shinWrap.translate(0.053, -0.305, 0.02);
      ctx.addPart(`shin${side}`, shinWrap, style.accent);
    } else if (style.outfit === 'armor') {
      boxPart(ctx, `shin${side}`, 0.105 * lw, 0.2, 0.035, 0, -0.23, 0.055, style.trim, 0, 0, 0);
      spherePart(ctx, `shin${side}`, 0.03, 0, 0.0, 0.065, style.accent, 1, 0.7, 0.6);
    } else if (style.outfit === 'shihakusho') {
      const hakama = new CylinderGeometry(0.072 * lw, 0.09 * lw, 0.23, 8);
      hakama.translate(0, -0.115, 0);
      ctx.addPart(`shin${side}`, hakama, style.primary);
      cylinderPart(ctx, `shin${side}`, 0.092 * lw, 0.092 * lw, 0.015, 0, -0.23, 0, style.trim, 0, 0, 0, 8);
    } else {
      cylinderPart(ctx, `shin${side}`, 0.066 * lw, 0.064 * lw, 0.03, 0, -0.31, 0, style.trim, 0, 0, 0, 8);
      if (style.outfit === 'captain') {
        const tabi = new CylinderGeometry(0.058 * lw, 0.055 * lw, 0.11, 8);
        tabi.translate(0, -0.28, 0);
        ctx.addPart(`shin${side}`, tabi, style.trim);
      }
    }
  }
}

/** Fills the open upper-chest area between the shoulders for layered outfits. */
function addUpperChestFill(ctx: BuildContext, hex: string): void {
  const fill = new CylinderGeometry(0.155 * ctx.bw, 0.172 * ctx.bw, 0.2, 10);
  fill.scale(1, 1, 0.74);
  fill.translate(0, 0.16, 0);
  ctx.addPart('chest', fill, hex);
}

function buildOutfitTorso(ctx: BuildContext): void {
  const { style, traits } = ctx;

  switch (style.outfit) {
    case 'gi': {
      const lapelL = new BoxGeometry(0.045, 0.25, 0.018);
      lapelL.rotateZ(-0.34);
      lapelL.translate(0.07, 0.17, 0.137);
      ctx.addPart('chest', lapelL, style.secondary);
      const lapelR = new BoxGeometry(0.045, 0.25, 0.018);
      lapelR.rotateZ(0.34);
      lapelR.translate(-0.07, 0.17, 0.137);
      ctx.addPart('chest', lapelR, style.secondary);
      const skinV = triangleGeometry([0, 0.29, 0.148], [-0.1, 0.11, 0.15], [0.1, 0.11, 0.15]);
      ctx.addPart('chest', skinV, ctx.skin);
      const backMark = new CircleGeometry(0.06, 16);
      backMark.translate(0, 0.2, 0.148);
      ctx.addPart('chest', backMark, style.accent);
      const beltKnot = new BoxGeometry(0.09, 0.05, 0.03);
      beltKnot.translate(0, 0, 0.15);
      ctx.addPart('hips', beltKnot, style.secondary);
      const sash = new BoxGeometry(0.06, 0.38, 0.014);
      sash.translate(0, -0.19, 0);
      ctx.addPart('sash', sash, style.secondary);
      const sashTip = new BoxGeometry(0.068, 0.05, 0.015);
      sashTip.translate(0, -0.37, 0);
      ctx.addPart('sash', sashTip, style.accent);
      // Short gi skirts read as a jacket hem without hiding the legs.
      for (const side of ['L', 'R'] as const) {
        const sx = side === 'L' ? 1 : -1;
        boxPart(ctx, `coat${side}`, 0.14, 0.32, 0.028, sx * 0.01, -0.16, -0.005, style.primary, 0, 0, sx * 0.04);
        boxPart(ctx, `coat${side}`, 0.025, 0.3, 0.014, sx * 0.08, -0.155, 0.0, style.trim, 0, 0, sx * 0.04);
      }
      break;
    }
    case 'coat': {
      addUpperChestFill(ctx, style.primary);
      const collar = new CylinderGeometry(0.12 * ctx.bw, 0.16 * ctx.bw, 0.13, 10);
      collar.translate(0, 0.3, -0.015);
      ctx.addPart('chest', collar, style.secondary);
      const shirtV = triangleGeometry([0, 0.3, 0.15], [-0.095, 0.1, 0.148], [0.095, 0.1, 0.148]);
      ctx.addPart('chest', shirtV, style.secondary);
      const trimL = new BoxGeometry(0.032, 0.28, 0.018);
      trimL.rotateZ(-0.16);
      trimL.translate(0.11, 0.18, 0.14);
      ctx.addPart('chest', trimL, style.trim);
      const trimR = new BoxGeometry(0.032, 0.28, 0.018);
      trimR.rotateZ(0.16);
      trimR.translate(-0.11, 0.18, 0.14);
      ctx.addPart('chest', trimR, style.trim);
      const sigil = new RingGeometry(0.042, 0.055, 18);
      sigil.translate(0, 0.21, 0.152);
      ctx.addPart('chest', sigil, style.accent);
      boxPart(ctx, 'chest', 0.34 * ctx.bw, 0.32, 0.03, 0, 0.14, -0.156, style.primary);
      boxPart(ctx, 'chest', 0.02, 0.3, 0.012, 0, 0.14, -0.174, style.secondary);
      for (const side of ['L', 'R'] as const) {
        const sx = side === 'L' ? 1 : -1;
        boxPart(ctx, `coat${side}`, 0.19, 0.62, 0.035, sx * 0.01, -0.31, -0.01, style.primary, 0.02, 0, sx * 0.05);
        boxPart(ctx, `coat${side}`, 0.026, 0.6, 0.02, sx * 0.095, -0.3, 0.0, style.trim, 0.02, 0, sx * 0.05);
      }
      boxPart(ctx, 'hips', 0.1, 0.055, 0.035, 0, 0, 0.15, style.accent);
      break;
    }
    case 'armor': {
      addUpperChestFill(ctx, style.secondary);
      // Breastplate dome, waist plates and a raised centre ridge.
      const plate = new CylinderGeometry(0.228 * ctx.bw, 0.205 * ctx.bw, 0.23, 10);
      plate.scale(1, 1, 0.86);
      plate.translate(0, 0.18, 0.004);
      ctx.addPart('chest', plate, style.primary);
      cylinderPart(ctx, 'chest', 0.232 * ctx.bw, 0.232 * ctx.bw, 0.025, 0, 0.292, 0.004, style.trim, 0, 0, 0, 10);
      cylinderPart(ctx, 'chest', 0.208 * ctx.bw, 0.208 * ctx.bw, 0.02, 0, 0.068, 0.004, style.trim, 0, 0, 0, 10);
      boxPart(ctx, 'chest', 0.055, 0.21, 0.035, 0, 0.18, 0.186, style.trim, 0, 0, 0);
      boxPart(ctx, 'chest', 0.05, 0.018, 0.02, 0, 0.08, 0.192, style.accent, 0, 0, 0);
      for (const side of ['L', 'R'] as const) {
        const sx = side === 'L' ? 1 : -1;
        boxPart(ctx, 'chest', 0.13, 0.05, 0.08, sx * 0.11, 0.262, 0.125, style.accent, 0, 0, sx * 0.22);
        boxPart(ctx, 'chest', 0.16, 0.075, 0.04, sx * 0.09, 0.02, 0.147, style.primary, 0, 0, 0);
        boxPart(ctx, 'chest', 0.16, 0.015, 0.045, sx * 0.09, -0.02, 0.148, style.trim, 0, 0, 0);
        // Hip armour lappets.
        boxPart(ctx, 'hips', 0.17, 0.16, 0.04, sx * 0.12, -0.085, 0.105, style.primary, 0.12, sx * 0.35, 0);
        boxPart(ctx, 'hips', 0.18, 0.018, 0.045, sx * 0.12, -0.165, 0.107, style.trim, 0.12, sx * 0.35, 0);
      }
      boxPart(ctx, 'hips', 0.19, 0.15, 0.04, 0, -0.08, 0.145, style.primary, 0.08, 0, 0);
      boxPart(ctx, 'hips', 0.2, 0.018, 0.045, 0, -0.155, 0.148, style.trim, 0.08, 0, 0);
      break;
    }
    case 'vest': {
      const inner = traits.has('mask') ? style.secondary : ctx.skin;
      addUpperChestFill(ctx, inner);
      const vestV = triangleGeometry([0, 0.3, 0.15], [-0.11, 0.08, 0.148], [0.11, 0.08, 0.148]);
      ctx.addPart('chest', vestV, inner);
      for (const side of ['L', 'R'] as const) {
        const sx = side === 'L' ? 1 : -1;
        boxPart(ctx, 'chest', 0.095, 0.3, 0.032, sx * 0.125, 0.15, 0.145, style.primary, 0, 0, sx * 0.04);
        boxPart(ctx, 'chest', 0.024, 0.28, 0.015, sx * 0.078, 0.15, 0.158, style.trim, 0, 0, sx * 0.04);
        boxPart(ctx, 'chest', 0.075, 0.075, 0.035, sx * 0.115, 0.045, 0.158, style.secondary, 0, 0, 0);
        boxPart(ctx, 'chest', 0.08, 0.012, 0.04, sx * 0.115, 0.01, 0.158, style.accent, 0, 0, 0);
        boxPart(ctx, 'chest', 0.08, 0.085, 0.23, sx * 0.14, 0.25, 0, style.primary, 0, 0, sx * 0.12);
      }
      boxPart(ctx, 'chest', 0.33, 0.275, 0.032, 0, 0.15, -0.147, style.primary, 0, 0, 0);
      const collar = new CylinderGeometry(0.125 * ctx.bw, 0.15 * ctx.bw, 0.09, 10);
      collar.translate(0, 0.295, -0.015);
      ctx.addPart('chest', collar, style.trim);
      break;
    }
    case 'shihakusho': {
      addUpperChestFill(ctx, style.primary);
      boxPart(ctx, 'chest', 0.05, 0.3, 0.019, 0.055, 0.15, 0.142, style.trim, 0, 0, -0.45);
      boxPart(ctx, 'chest', 0.05, 0.3, 0.019, -0.055, 0.15, 0.142, style.trim, 0, 0, 0.45);
      boxPart(ctx, 'chest', 0.024, 0.28, 0.012, 0, 0.15, 0.151, style.trim, 0, 0, 0);
      boxPart(ctx, 'hips', 0.11, 0.06, 0.035, 0, 0, 0.15, style.trim, 0, 0, 0);
      for (const side of ['L', 'R'] as const) {
        const sx = side === 'L' ? 1 : -1;
        boxPart(ctx, `coat${side}`, 0.17, 0.5, 0.03, sx * 0.01, -0.25, -0.01, style.primary, 0, 0, sx * 0.05);
        boxPart(ctx, `coat${side}`, 0.026, 0.48, 0.016, sx * 0.085, -0.245, 0.0, style.trim, 0, 0, sx * 0.05);
      }
      const sashTail = new BoxGeometry(0.055, 0.26, 0.014);
      sashTail.translate(0, -0.13, 0);
      ctx.addPart('sash', sashTail, style.trim);
      break;
    }
    case 'captain': {
      addUpperChestFill(ctx, style.primary);
      boxPart(ctx, 'chest', 0.05, 0.3, 0.019, 0.055, 0.15, 0.144, style.trim, 0, 0, -0.45);
      boxPart(ctx, 'chest', 0.05, 0.3, 0.019, -0.055, 0.15, 0.144, style.trim, 0, 0, 0.45);
      boxPart(ctx, 'chest', 0.022, 0.28, 0.012, 0, 0.15, 0.153, style.trim, 0, 0, 0);
      // White haori over the black shihakusho, open at the centre.
      boxPart(ctx, 'chest', 0.11, 0.35, 0.032, 0.1, 0.13, 0.15, style.secondary, 0, 0, 0.04);
      boxPart(ctx, 'chest', 0.11, 0.35, 0.032, -0.1, 0.13, 0.15, style.secondary, 0, 0, -0.04);
      boxPart(ctx, 'chest', 0.34, 0.35, 0.035, 0, 0.13, -0.15, style.secondary, 0, 0, 0);
      boxPart(ctx, 'chest', 0.035, 0.34, 0.02, 0.155, 0.13, 0.145, style.trim, 0, 0, 0.04);
      boxPart(ctx, 'chest', 0.035, 0.34, 0.02, -0.155, 0.13, 0.145, style.trim, 0, 0, -0.04);
      const collar = new CylinderGeometry(0.13 * ctx.bw, 0.155 * ctx.bw, 0.1, 10);
      collar.translate(0, 0.295, -0.01);
      ctx.addPart('chest', collar, style.secondary);
      boxPart(ctx, 'hips', 0.11, 0.06, 0.035, 0, 0, 0.15, style.trim, 0, 0, 0);
      if (!traits.has('captainHaori')) {
        for (const side of ['L', 'R'] as const) {
          const sx = side === 'L' ? 1 : -1;
          boxPart(ctx, `coat${side}`, 0.2, 0.6, 0.03, sx * 0.01, -0.3, -0.01, style.secondary, 0, 0, sx * 0.04);
        }
      }
      break;
    }
    case 'suit': {
      addUpperChestFill(ctx, style.primary);
      const shirtV = triangleGeometry([0, 0.3, 0.152], [-0.09, 0.08, 0.15], [0.09, 0.08, 0.15]);
      ctx.addPart('chest', shirtV, style.trim);
      boxPart(ctx, 'chest', 0.052, 0.25, 0.021, 0.068, 0.17, 0.152, style.secondary, 0, 0, -0.3);
      boxPart(ctx, 'chest', 0.052, 0.25, 0.021, -0.068, 0.17, 0.152, style.secondary, 0, 0, 0.3);
      boxPart(ctx, 'chest', 0.06, 0.055, 0.02, 0, 0.095, 0.157, style.accent, 0, 0, 0);
      const tie = triangleGeometry([0, 0.17, 0.158], [-0.022, 0.04, 0.158], [0.022, 0.04, 0.158]);
      ctx.addPart('chest', tie, style.accent);
      for (let i = 0; i < 2; i++) {
        spherePart(ctx, 'chest', 0.012, 0, 0.02 - i * 0.08, 0.158, style.accent, 1, 1, 0.55);
      }
      const collar = new CylinderGeometry(0.115 * ctx.bw, 0.14 * ctx.bw, 0.09, 10);
      collar.translate(0, 0.3, -0.012);
      ctx.addPart('chest', collar, style.secondary);
      for (const side of ['L', 'R'] as const) {
        const sx = side === 'L' ? 1 : -1;
        boxPart(ctx, `coat${side}`, 0.17, 0.46, 0.032, sx * 0.01, -0.23, -0.008, style.primary, 0, 0, sx * 0.05);
        boxPart(ctx, `coat${side}`, 0.025, 0.44, 0.018, sx * 0.085, -0.225, 0.0, style.secondary, 0, 0, sx * 0.05);
      }
      boxPart(ctx, 'chest', 0.055, 0.06, 0.016, 0.11, 0.21, 0.15, style.accent, 0, 0, -0.2);
      boxPart(ctx, 'chest', 0.3 * ctx.bw, 0.3, 0.028, 0, 0.14, -0.154, style.primary);
      boxPart(ctx, 'chest', 0.014, 0.28, 0.012, 0, 0.14, -0.17, style.secondary);
      break;
    }
    case 'school': {
      addUpperChestFill(ctx, style.primary);
      const shirtV = triangleGeometry([0, 0.3, 0.152], [-0.1, 0.06, 0.15], [0.1, 0.06, 0.15]);
      ctx.addPart('chest', shirtV, style.trim);
      boxPart(ctx, 'chest', 0.05, 0.28, 0.021, 0.08, 0.14, 0.152, style.secondary, 0, 0, -0.18);
      boxPart(ctx, 'chest', 0.05, 0.28, 0.021, -0.08, 0.14, 0.152, style.secondary, 0, 0, 0.18);
      const tie = triangleGeometry([0, 0.18, 0.158], [-0.02, 0.05, 0.158], [0.02, 0.05, 0.158]);
      ctx.addPart('chest', tie, style.accent);
      const collar = new CylinderGeometry(0.12 * ctx.bw, 0.145 * ctx.bw, 0.09, 10);
      collar.translate(0, 0.3, -0.012);
      ctx.addPart('chest', collar, style.secondary);
      for (const side of ['L', 'R'] as const) {
        const sx = side === 'L' ? 1 : -1;
        boxPart(ctx, `coat${side}`, 0.17, 0.42, 0.032, sx * 0.01, -0.21, -0.008, style.primary, 0, 0, sx * 0.05);
        boxPart(ctx, `coat${side}`, 0.024, 0.4, 0.018, sx * 0.085, -0.205, 0.0, style.trim, 0, 0, sx * 0.05);
      }
      boxPart(ctx, 'chest', 0.3 * ctx.bw, 0.3, 0.028, 0, 0.14, -0.154, style.primary);
      boxPart(ctx, 'chest', 0.014, 0.28, 0.012, 0, 0.14, -0.17, style.trim);
      break;
    }
    case 'akatsuki': {
      addUpperChestFill(ctx, style.primary);
      const highCollar = new CylinderGeometry(0.11 * ctx.bw, 0.145 * ctx.bw, 0.15, 10);
      highCollar.translate(0, 0.31, -0.01);
      ctx.addPart('chest', highCollar, style.primary);
      cylinderPart(ctx, 'chest', 0.148 * ctx.bw, 0.16 * ctx.bw, 0.018, 0, 0.385, -0.01, style.accent, 0, 0, 0, 10);
      boxPart(ctx, 'chest', 0.03, 0.3, 0.018, 0.09, 0.13, 0.148, style.secondary, 0, 0, -0.08);
      boxPart(ctx, 'chest', 0.03, 0.3, 0.018, -0.09, 0.13, 0.148, style.secondary, 0, 0, 0.08);
      for (const side of ['L', 'R'] as const) {
        const sx = side === 'L' ? 1 : -1;
        boxPart(ctx, `coat${side}`, 0.21, 0.72, 0.03, sx * 0.01, -0.36, -0.012, style.primary, 0.02, 0, sx * 0.05);
        boxPart(ctx, `coat${side}`, 0.028, 0.7, 0.018, sx * 0.1, -0.355, 0.0, style.accent, 0.02, 0, sx * 0.05);
      }
      boxPart(ctx, 'hips', 0.13, 0.06, 0.035, 0, 0, 0.15, style.accent, 0, 0, 0);
      break;
    }
    case 'pirate':
    default: {
      addUpperChestFill(ctx, style.primary);
      const shirtV = triangleGeometry([0, 0.3, 0.152], [-0.1, 0.07, 0.15], [0.1, 0.07, 0.15]);
      ctx.addPart('chest', shirtV, style.secondary);
      boxPart(ctx, 'chest', 0.052, 0.26, 0.022, 0.07, 0.16, 0.152, style.trim, 0, 0, -0.32);
      boxPart(ctx, 'chest', 0.052, 0.26, 0.022, -0.07, 0.16, 0.152, style.trim, 0, 0, 0.32);
      boxPart(ctx, 'chest', 0.4, 0.06, 0.03, 0, 0.14, 0.15, style.accent, 0, 0, 0.55);
      const collar = new CylinderGeometry(0.12 * ctx.bw, 0.15 * ctx.bw, 0.1, 10);
      collar.translate(0, 0.3, -0.012);
      ctx.addPart('chest', collar, style.secondary);
      for (const side of ['L', 'R'] as const) {
        const sx = side === 'L' ? 1 : -1;
        boxPart(ctx, `coat${side}`, 0.2, 0.68, 0.032, sx * 0.01, -0.34, -0.01, style.primary, 0, 0, sx * 0.05);
        boxPart(ctx, `coat${side}`, 0.028, 0.66, 0.018, sx * 0.095, -0.335, 0.0, style.trim, 0, 0, sx * 0.05);
      }
      boxPart(ctx, 'hips', 0.14, 0.09, 0.04, 0, -0.005, 0.15, style.accent, 0, 0, 0);
      spherePart(ctx, 'hips', 0.025, 0, -0.005, 0.175, style.trim, 1, 1, 0.5);
      boxPart(ctx, 'chest', 0.36 * ctx.bw, 0.32, 0.03, 0, 0.14, -0.156, style.primary);
      boxPart(ctx, 'chest', 0.02, 0.3, 0.014, 0, 0.14, -0.174, style.trim);
      break;
    }
  }
}

function buildTraitGear(ctx: BuildContext): void {
  const { style, traits } = ctx;
  const hasBand = style.outfit === 'gi' || traits.has('headband');

  if (hasBand) {
    cylinderPart(ctx, 'head', 0.162, 0.165, 0.05, 0, 0.148, 0, style.accent, 0, 0, 0, 12, true);
    for (let i = 0; i < 2; i++) {
      boxPart(ctx, 'bandTail', 0.04, 0.26, 0.012, 0, -0.105, 0.01 + i * 0.022, i === 0 ? style.accent : style.secondary);
    }
    if (traits.has('headband')) {
      boxPart(ctx, 'head', 0.1, 0.04, 0.02, 0, 0.152, 0.159, style.trim);
      boxPart(ctx, 'head', 0.028, 0.028, 0.012, 0, 0.152, 0.171, style.hairShadow, 0, 0, Math.PI / 4);
    }
  }

  if (traits.has('strawHat')) {
    const brim = new CylinderGeometry(0.35, 0.35, 0.018, 16);
    brim.rotateX(-0.05);
    brim.translate(0, 0.188, 0);
    ctx.addPart('head', brim, style.accent);
    const crown = new CylinderGeometry(0.13, 0.17, 0.14, 12);
    crown.rotateX(-0.03);
    crown.translate(0, 0.255, 0);
    ctx.addPart('head', crown, style.accent);
    cylinderPart(ctx, 'head', 0.174, 0.176, 0.04, 0, 0.208, 0, style.primary, 0, 0, 0, 12);
  }

  if (traits.has('cap')) {
    cylinderPart(ctx, 'head', 0.162, 0.17, 0.11, 0, 0.195, 0, style.primary, 0, 0, 0, 12);
    spherePart(ctx, 'head', 0.17, 0, 0.25, 0, style.primary, 1, 0.45, 1);
    boxPart(ctx, 'head', 0.3, 0.025, 0.17, 0, 0.148, 0.11, style.primary, -0.12, 0, 0);
    boxPart(ctx, 'head', 0.27, 0.012, 0.15, 0, 0.138, 0.105, style.secondary, -0.12, 0, 0);
    cylinderPart(ctx, 'head', 0.171, 0.173, 0.025, 0, 0.157, 0, style.accent, 0, 0, 0, 12);
    spherePart(ctx, 'head', 0.02, 0, 0.272, 0, style.accent);
    boxPart(ctx, 'head', 0.09, 0.038, 0.014, 0, 0.192, 0.168, style.accent);
  }

  if (traits.has('spottedHat')) {
    const dome = new SphereGeometry(0.19, 12, 7, 0, Math.PI * 2, 0, Math.PI / 2);
    dome.scale(1.05, 0.76, 1.05);
    dome.translate(0, 0.145, 0);
    ctx.addPart('head', dome, style.secondary);
    cylinderPart(ctx, 'head', 0.245, 0.245, 0.018, 0, 0.145, 0, style.secondary, 0, 0, 0, 14);
    cylinderPart(ctx, 'head', 0.2, 0.21, 0.026, 0, 0.158, 0, style.accent, 0, 0, 0, 14);
    const spots: Array<[number, number, number]> = [
      [0.09, 0.19, 0.12],
      [-0.1, 0.19, 0.1],
      [0.02, 0.245, 0.04],
      [0.13, 0.178, -0.045],
      [-0.08, 0.21, -0.09],
      [-0.145, 0.172, 0.03],
    ];
    for (const [x, y, z] of spots) {
      spherePart(ctx, 'head', 0.03, x, y, z, style.primary, 1, 0.45, 1);
    }
  }

  if (traits.has('mask')) {
    const shell = new CylinderGeometry(0.151, 0.145, 0.145, 12, 1, true, -Math.PI / 2, Math.PI);
    shell.translate(0, 0.025, 0);
    ctx.addPart('head', shell, style.secondary);
    spherePart(ctx, 'head', 0.028, 0, 0.072, 0.152, style.secondary, 0.9, 0.8, 0.9);
    torusPart(ctx, 'head', 0.15, 0.006, 0, 0.098, 0, style.hairShadow, Math.PI / 2, 0, 0, 4, 14);
    boxPart(ctx, 'head', 0.006, 0.13, 0.005, 0, 0.03, 0.154, style.hairShadow);
  }

  if (traits.has('spiralMask')) {
    // Obito's plate reads orange rather than pure accent red.
    const plateHex = `#${new Color(style.accent).lerp(new Color('#ff8a2a'), 0.55).getHexString()}`;
    const plate = new SphereGeometry(0.16, 12, 8);
    plate.scale(1.0, 1.0, 0.52);
    plate.translate(0, 0.035, 0.09);
    ctx.addPart('head', plate, plateHex);
    torusPart(ctx, 'head', 0.152, 0.009, 0, 0.035, 0.171, style.hairShadow, 0, 0, 0, 4, 16);
    torusPart(ctx, 'head', 0.05, 0.007, 0.05, 0.105, 0.183, style.hairShadow, 0, 0, 0, 4, 12);
    const hole = new CircleGeometry(0.045, 12);
    hole.translate(0.05, 0.105, 0.184);
    ctx.addPart('head', hole, '#08080e');
  }

  if (traits.has('beard')) {
    const main = new ConeGeometry(0.1, 0.4, 7, 1);
    main.rotateZ(Math.PI);
    main.translate(0, -0.155, 0.095);
    ctx.addPart('head', main, style.hair);
    const inner = new ConeGeometry(0.06, 0.31, 6, 1);
    inner.rotateZ(Math.PI);
    inner.translate(0, -0.16, 0.108);
    ctx.addPart('head', inner, style.hairShadow);
    boxPart(ctx, 'head', 0.075, 0.025, 0.025, 0.04, 0.067, 0.148, style.hair, 0, 0, -0.45);
    boxPart(ctx, 'head', 0.075, 0.025, 0.025, -0.04, 0.067, 0.148, style.hair, 0, 0, 0.45);
    conePart(ctx, 'head', 0.028, 0.14, 0.08, 0.005, 0.075, style.hair, 0, Math.PI, 5);
    conePart(ctx, 'head', 0.028, 0.14, -0.08, 0.005, 0.075, style.hair, 0, Math.PI, 5);
  }

  if (traits.has('glasses')) {
    const frame = style.hairShadow;
    for (const sx of [-1, 1] as const) {
      boxPart(ctx, 'head', 0.095, 0.005, 0.007, sx * 0.062, 0.136, 0.17, frame);
      boxPart(ctx, 'head', 0.095, 0.005, 0.007, sx * 0.062, 0.084, 0.17, frame);
      boxPart(ctx, 'head', 0.005, 0.052, 0.007, sx * 0.0145, 0.11, 0.17, frame);
      boxPart(ctx, 'head', 0.005, 0.052, 0.007, sx * 0.1095, 0.11, 0.17, frame);
      boxPart(ctx, 'head', 0.006, 0.006, 0.075, sx * 0.112, 0.11, 0.128, frame);
    }
    boxPart(ctx, 'head', 0.024, 0.005, 0.007, 0, 0.11, 0.17, frame);
  }

  if (traits.has('chain')) {
    for (let i = 0; i < 6; i++) {
      const x = -0.14 + i * 0.056;
      const y = 0.225 - Math.abs(i - 2.5) * 0.012;
      torusPart(ctx, 'chest', 0.015, 0.0045, x, y, 0.158, style.trim, 0, i % 2 ? Math.PI / 2 : 0, 0, 4, 8);
    }
    torusPart(ctx, 'chest', 0.09, 0.014, 0, 0.285, 0, style.trim, Math.PI / 2, 0, 0, 4, 14);
    spherePart(ctx, 'chest', 0.018, 0, 0.14, 0.16, style.accent, 1, 1, 0.6);
  }

  if (traits.has('shoulderArmor')) {
    for (const side of ['L', 'R'] as const) {
      const sx = side === 'L' ? 1 : -1;
      const plate = new SphereGeometry(0.14, 10, 7);
      plate.scale(1.25 * ctx.lw, 0.68, 1.15 * ctx.lw);
      plate.translate(sx * 0.01, 0.045, 0);
      ctx.addPart(`shoulder${side}`, plate, style.primary);
      const rim = new TorusGeometry(0.13, 0.012, 4, 10);
      rim.scale(1.25, 1.15, 1);
      rim.rotateX(Math.PI / 2);
      rim.translate(sx * 0.01, 0.0, 0);
      ctx.addPart(`shoulder${side}`, rim, style.trim);
      boxPart(ctx, `shoulder${side}`, 0.18, 0.025, 0.11, sx * 0.01, 0.062, 0.03, style.accent, 0, 0, sx * 0.06);
      if (ctx.bulk > 1.07) {
        conePart(ctx, `shoulder${side}`, 0.032, 0.13, sx * 0.085, 0.11, 0, style.trim, -0.2, sx * 0.35, 5);
      }
    }
  }

  if (traits.has('cape')) {
    boxPart(ctx, 'chest', 0.44, 0.12, 0.075, 0, 0.27, -0.11, style.primary, -0.15, 0, 0);
    spherePart(ctx, 'chest', 0.11, 0.19, 0.25, -0.1, style.primary, 1.2, 0.7, 1.1);
    spherePart(ctx, 'chest', 0.11, -0.19, 0.25, -0.1, style.primary, 1.2, 0.7, 1.1);
    spherePart(ctx, 'chest', 0.026, 0, 0.28, 0.145, style.accent);
    boxPart(ctx, 'chest', 0.34, 0.36, 0.03, 0, 0.12, -0.185, style.primary);
    boxPart(ctx, 'chest', 0.035, 0.34, 0.014, 0.16, 0.12, -0.2, style.trim);
    boxPart(ctx, 'chest', 0.035, 0.34, 0.014, -0.16, 0.12, -0.2, style.trim);
    boxPart(ctx, 'sash', 0.34, 0.38, 0.03, 0, 0.13, -0.07, style.primary, -0.02, 0, 0);
    boxPart(ctx, 'sash', 0.3, 0.8, 0.03, 0, -0.4, -0.07, style.primary, -0.04, 0, 0);
    boxPart(ctx, 'sash', 0.045, 0.78, 0.014, 0.14, -0.39, -0.085, style.trim, -0.04, 0, 0);
    boxPart(ctx, 'sash', 0.045, 0.78, 0.014, -0.14, -0.39, -0.085, style.trim, -0.04, 0, 0);
    for (const side of ['L', 'R'] as const) {
      const sx = side === 'L' ? 1 : -1;
      boxPart(ctx, `coat${side}`, 0.22, 0.68, 0.028, sx * 0.02, -0.34, -0.09, style.primary, 0, 0, sx * 0.03);
      boxPart(ctx, `coat${side}`, 0.04, 0.66, 0.012, sx * 0.11, -0.33, -0.1, style.trim, 0, 0, sx * 0.03);
    }
  }

  if (traits.has('scarf')) {
    torusPart(ctx, 'neck', 0.085, 0.032, 0, 0.03, 0, style.trim, Math.PI / 2, 0, 0, 6, 14);
    spherePart(ctx, 'neck', 0.05, 0, 0.03, 0.06, style.trim, 1.2, 0.8, 0.9);
    boxPart(ctx, 'chest', 0.085, 0.54, 0.025, 0.105, 0, -0.195, style.trim, 0.08, 0, 0.04);
    boxPart(ctx, 'chest', 0.085, 0.5, 0.025, -0.105, -0.02, -0.205, style.trim, 0.06, 0, -0.04);
    boxPart(ctx, 'chest', 0.095, 0.08, 0.03, 0.1, -0.285, -0.2, style.accent, 0.08, 0, 0.04);
    boxPart(ctx, 'chest', 0.095, 0.08, 0.03, -0.1, -0.28, -0.21, style.accent, 0.06, 0, -0.04);
  }

  if (traits.has('akatsuki')) {
    const cloud = (bone: BoneName, x: number, y: number, z: number, scale: number, back: boolean) => {
      const zz = z + (back ? -0.006 : 0.006);
      spherePart(ctx, bone, 0.062 * scale, x, y, zz, style.trim, 1.1, 0.72, 0.26);
      spherePart(ctx, bone, 0.05 * scale, x, y, z, style.accent, 1.1, 0.72, 0.3);
    };
    cloud('chest', 0.09, 0.15, 0.157, 1, false);
    cloud('chest', -0.1, 0.06, 0.157, 0.82, false);
    cloud('chest', 0, 0.13, -0.157, 1.2, true);
    cloud('upperArmL', 0, -0.11, 0.06, 0.65, false);
    cloud('upperArmR', 0, -0.11, 0.06, 0.65, false);
  }

  if (traits.has('captainHaori')) {
    torusPart(ctx, 'chest', 0.18, 0.028, 0, 0.27, 0, style.secondary, Math.PI / 2, 0, 0, 5, 14);
    spherePart(ctx, 'shoulderL', 0.105, 0.02, 0.035, 0, style.secondary, 1.2, 0.55, 1.1);
    spherePart(ctx, 'shoulderR', 0.105, -0.02, 0.035, 0, style.secondary, 1.2, 0.55, 1.1);
    boxPart(ctx, 'chest', 0.045, 0.34, 0.02, 0.115, 0.12, 0.145, style.secondary, 0, 0, -0.08);
    boxPart(ctx, 'chest', 0.045, 0.34, 0.02, -0.115, 0.12, 0.145, style.secondary, 0, 0, 0.08);
    for (const side of ['L', 'R'] as const) {
      const sx = side === 'L' ? 1 : -1;
      boxPart(ctx, `coat${side}`, 0.235, 0.92, 0.03, sx * 0.005, -0.46, -0.01, style.secondary, 0.02, 0, sx * 0.035);
      boxPart(ctx, `coat${side}`, 0.045, 0.9, 0.014, sx * 0.095, -0.45, 0.0, style.primary, 0.02, 0, sx * 0.035);
      boxPart(ctx, `coat${side}`, 0.045, 0.9, 0.014, sx * 0.005, -0.45, 0.006, style.trim, 0.02, 0, sx * 0.035);
    }
    const emblem = new BoxGeometry(0.075, 0.075, 0.012);
    emblem.rotateZ(Math.PI / 4);
    emblem.translate(0, 0.15, -0.172);
    ctx.addPart('chest', emblem, style.accent);
  }

  if (traits.has('schoolJacket')) {
    for (let i = 0; i < 3; i++) {
      spherePart(ctx, 'chest', 0.012, 0, 0.18 - i * 0.08, 0.162, style.accent, 1, 1, 0.55);
    }
    boxPart(ctx, 'chest', 0.035, 0.34, 0.014, 0.085, 0.13, 0.152, style.secondary, 0, 0, 0.04);
    boxPart(ctx, 'chest', 0.035, 0.34, 0.014, -0.085, 0.13, 0.152, style.secondary, 0, 0, -0.04);
    boxPart(ctx, 'chest', 0.07, 0.035, 0.02, 0.07, 0.268, 0.147, style.secondary, 0, 0, -0.3);
    boxPart(ctx, 'chest', 0.07, 0.035, 0.02, -0.07, 0.268, 0.147, style.secondary, 0, 0, 0.3);
    spherePart(ctx, 'chest', 0.025, 0.125, 0.2, 0.158, style.accent, 1, 1, 0.5);
  }

  if (traits.has('vest')) {
    const layered =
      style.outfit === 'coat' ||
      style.outfit === 'suit' ||
      style.outfit === 'school' ||
      style.outfit === 'captain' ||
      style.outfit === 'pirate' ||
      style.outfit === 'akatsuki' ||
      style.outfit === 'armor';
    if (!layered && style.outfit !== 'vest') {
      boxPart(ctx, 'chest', 0.09, 0.3, 0.03, 0.12, 0.15, 0.145, style.primary, 0, 0, 0.04);
      boxPart(ctx, 'chest', 0.09, 0.3, 0.03, -0.12, 0.15, 0.145, style.primary, 0, 0, -0.04);
      boxPart(ctx, 'chest', 0.3, 0.28, 0.03, 0, 0.15, -0.145, style.primary);
    }
    boxPart(ctx, 'chest', 0.08, 0.075, 0.03, 0.11, 0.04, 0.16, style.secondary);
    boxPart(ctx, 'chest', 0.08, 0.075, 0.03, -0.11, 0.04, 0.16, style.secondary);
    boxPart(ctx, 'chest', 0.05, 0.29, 0.02, 0.075, 0.17, 0.152, style.trim, 0, 0, 0.02);
    boxPart(ctx, 'chest', 0.05, 0.29, 0.02, -0.075, 0.17, 0.152, style.trim, 0, 0, -0.02);
  }

  if (traits.has('tail')) {
    const t1 = new CylinderGeometry(0.058 * ctx.lw, 0.044 * ctx.lw, 0.33, 7);
    t1.translate(0, -0.165, 0);
    ctx.addPart('tail1', t1, style.skin);
    const t2 = new CylinderGeometry(0.044 * ctx.lw, 0.025 * ctx.lw, 0.33, 7);
    t2.translate(0, -0.165, 0);
    ctx.addPart('tail2', t2, style.skin);
    const tip = new SphereGeometry(0.032 * ctx.lw, 7, 5);
    tip.scale(1, 1.35, 1);
    tip.translate(0, -0.34, 0);
    ctx.addPart('tail2', tip, style.skinShadow);
    torusPart(ctx, 'tail2', 0.046 * ctx.lw, 0.008, 0, -0.325, 0, style.skinShadow, Math.PI / 2, 0, 0, 4, 8);
    if (ctx.bulk > 1.1) {
      conePart(ctx, 'tail2', 0.035, 0.11, 0, -0.33, 0, style.hairShadow, 0, Math.PI, 5);
    }
  }
}

function buildWeapon(ctx: BuildContext): void {
  const { style } = ctx;
  const kind = style.weapon ?? 'none';
  if (kind === 'none') return;
  const metal = style.weaponMetal ?? '#d8dee6';
  const hiltHex = style.secondary;
  const guardHex = style.accent;
  const edgeHex = style.trim;

  interface SwordOptions {
    blade: number;
    width: number;
    thickness: number;
    hilt: number;
    guard: number;
    tiltX: number;
    yaw: number;
    ox: number;
    oy: number;
    oz: number;
  }

  const sword = (bone: BoneName, o: SwordOptions) => {
    const geos: Array<{ geo: BufferGeometry; hex: string }> = [];
    const hiltGeo = new CylinderGeometry(0.016, 0.019, o.hilt, 7);
    hiltGeo.rotateX(Math.PI / 2);
    geos.push({ geo: hiltGeo, hex: hiltHex });
    const guardZ = o.hilt / 2;
    const guard = new CylinderGeometry(o.guard, o.guard, 0.012, 10);
    guard.rotateX(Math.PI / 2);
    guard.translate(0, 0, guardZ);
    geos.push({ geo: guard, hex: guardHex });
    const bladeStart = guardZ + 0.01;
    const blade = new BoxGeometry(o.width, o.thickness, o.blade);
    blade.translate(0, 0, bladeStart + o.blade / 2);
    geos.push({ geo: blade, hex: metal });
    const tipLen = o.width * 2.2;
    const tip = new ConeGeometry(o.width * 0.72, tipLen, 4);
    tip.rotateX(Math.PI / 2);
    tip.translate(0, 0, bladeStart + o.blade + tipLen / 2);
    geos.push({ geo: tip, hex: metal });
    const edge = new BoxGeometry(0.007, o.thickness + 0.004, o.blade * 0.9);
    edge.translate(o.width * 0.36, 0, bladeStart + o.blade * 0.47);
    geos.push({ geo: edge, hex: edgeHex });
    const pommel = new SphereGeometry(0.022, 6, 5);
    pommel.translate(0, 0, -o.hilt / 2 - 0.012);
    geos.push({ geo: pommel, hex: guardHex });
    const wrap = new CylinderGeometry(0.021, 0.021, 0.05, 7);
    wrap.rotateX(Math.PI / 2);
    wrap.translate(0, 0, -o.hilt * 0.16);
    geos.push({ geo: wrap, hex: edgeHex });
    for (const { geo, hex } of geos) {
      if (o.tiltX) geo.rotateX(o.tiltX);
      if (o.yaw) geo.rotateY(o.yaw);
      geo.translate(o.ox, o.oy, o.oz);
      ctx.addPart(bone, geo, hex);
    }
  };

  if (kind === 'katana' || kind === 'nodachi' || kind === 'threeSwords') {
    const nodachi = kind === 'nodachi';
    const base: Omit<SwordOptions, 'tiltX' | 'yaw' | 'ox' | 'oy' | 'oz'> = nodachi
      ? { blade: 1.45, width: 0.062, thickness: 0.02, hilt: 0.3, guard: 0.068 }
      : { blade: 0.8, width: 0.036, thickness: 0.014, hilt: 0.2, guard: 0.052 };
    if (kind === 'threeSwords') {
      sword('handR', { ...base, tiltX: -0.55, yaw: -0.65, ox: 0, oy: 0, oz: 0 });
      sword('handL', { ...base, tiltX: -0.35, yaw: 0.62, ox: 0, oy: 0, oz: 0 });
      sword('head', { ...base, blade: 0.76, tiltX: 0.12, yaw: 0.5, ox: 0, oy: 0.04, oz: 0.14 });
    } else {
      sword('handR', {
        ...base,
        tiltX: nodachi ? -0.35 : -0.55,
        yaw: nodachi ? -0.5 : -0.55,
        ox: 0,
        oy: 0,
        oz: 0,
      });
    }
    // Hip scabbard, angled back so it stays clear of the legs.
    const sayaLength = nodachi ? 1.24 : 0.88;
    const sayaTilt = nodachi ? 0.5 : 0.34;
    const sayaY = nodachi ? -0.36 : -0.28;
    const sayaX = nodachi ? 0.18 : 0.155;
    const saya = new CylinderGeometry(0.03, 0.024, sayaLength, 6);
    saya.rotateX(sayaTilt);
    saya.translate(sayaX, sayaY, -0.02);
    ctx.addPart('hips', saya, style.primary);
    const sayaCap = new CylinderGeometry(0.032, 0.03, 0.06, 6);
    const capY = sayaY - (sayaLength / 2) * Math.cos(sayaTilt);
    const capZ = -0.02 - (sayaLength / 2) * Math.sin(sayaTilt);
    sayaCap.rotateX(sayaTilt);
    sayaCap.translate(sayaX, capY, capZ);
    ctx.addPart('hips', sayaCap, style.accent);
    const mouth = new CylinderGeometry(0.034, 0.034, 0.04, 6);
    const mouthY = sayaY + (sayaLength / 2) * Math.cos(sayaTilt);
    const mouthZ = -0.02 + (sayaLength / 2) * Math.sin(sayaTilt);
    mouth.rotateX(sayaTilt);
    mouth.translate(sayaX, mouthY, mouthZ);
    ctx.addPart('hips', mouth, style.trim);
    const band = new CylinderGeometry(0.031, 0.031, 0.03, 6);
    band.rotateX(sayaTilt);
    band.translate(sayaX, sayaY - 0.12, -0.02 - 0.12 * Math.sin(sayaTilt));
    ctx.addPart('hips', band, style.trim);
  } else if (kind === 'gunbai') {
    const gunbaiYaw = -0.65;
    const handle = new CylinderGeometry(0.022, 0.026, 0.56, 7);
    handle.rotateX(Math.PI / 2);
    handle.translate(0, 0, 0.24);
    handle.rotateY(gunbaiYaw);
    ctx.addPart('handR', handle, metal);
    const wrap = new CylinderGeometry(0.027, 0.027, 0.09, 7);
    wrap.rotateX(Math.PI / 2);
    wrap.translate(0, 0, 0.0);
    wrap.rotateY(gunbaiYaw);
    ctx.addPart('handR', wrap, edgeHex);
    const fan = new SphereGeometry(0.3, 12, 8);
    fan.scale(1.18, 1.34, 0.16);
    fan.translate(0, 0.045, 0.62);
    fan.rotateY(gunbaiYaw);
    ctx.addPart('handR', fan, metal);
    const rim = new TorusGeometry(0.3, 0.012, 4, 18);
    rim.scale(1.18, 1.34, 1);
    rim.translate(0, 0.045, 0.632);
    rim.rotateY(gunbaiYaw);
    ctx.addPart('handR', rim, guardHex);
    const boss = new SphereGeometry(0.05, 8, 6);
    boss.scale(1, 1, 0.5);
    boss.translate(0, 0.045, 0.652);
    boss.rotateY(gunbaiYaw);
    ctx.addPart('handR', boss, guardHex);
    const bossInner = new SphereGeometry(0.024, 8, 6);
    bossInner.scale(1, 1, 0.5);
    bossInner.translate(0, 0.045, 0.67);
    bossInner.rotateY(gunbaiYaw);
    ctx.addPart('handR', bossInner, edgeHex);
  } else if (kind === 'staff') {
    const shaft = new CylinderGeometry(0.024, 0.03, 1.7, 7);
    shaft.translate(0, 0.2, 0);
    ctx.addPart('handR', shaft, metal);
    const capTop = new TorusGeometry(0.09, 0.022, 5, 10, Math.PI);
    capTop.translate(0, 1.05, 0);
    ctx.addPart('handR', capTop, guardHex);
    const capBottom = new CylinderGeometry(0.036, 0.032, 0.08, 7);
    capBottom.translate(0, -0.65, 0);
    ctx.addPart('handR', capBottom, guardHex);
    for (const y of [0.62, -0.08, -0.4]) {
      const ring = new CylinderGeometry(0.032, 0.032, 0.035, 7);
      ring.translate(0, y, 0);
      ctx.addPart('handR', ring, edgeHex);
    }
    spherePart(ctx, 'handR', 0.035, 0, 1.05, 0, guardHex);
  }
}

interface OrbitOrb {
  mesh: Mesh;
  rim: Mesh;
  angle: number;
  radius: number;
  height: number;
  speed: number;
}

export class FighterRig {
  readonly root = new Group();
  readonly skeletonRoot = new Group();
  readonly bones = new Map<BoneName, Bone>();
  readonly boneList: Bone[] = [];
  readonly accessories = new Group();
  readonly orbs: Mesh[] = [];
  body!: SkinnedMesh;
  outline!: SkinnedMesh;
  material!: MeshStandardMaterial | MeshToonMaterial;
  outlineMaterial!: MeshBasicMaterial;
  ink!: InkBinding;
  face!: Mesh;
  skeleton!: Skeleton;
  energyCore: Mesh | null = null;
  private readonly faceTexture: CanvasTexture;
  private readonly extraMaterials: Material[] = [];
  private readonly style: RigStyle;
  private readonly orbitOrbs: OrbitOrb[] = [];
  private traitHalo: Mesh | null = null;
  private damageFlash = 0;
  private readonly formLayer: FormLayer;
  private readonly faceLook: FaceLook;
  private readonly formHairIds = new Set<string>();
  private readonly baseColors: Color[] = [];
  private readonly tintedColors: Color[] = [];
  private readonly baseColorAttr: Float32Array;
  private readonly baseColorKeys: string[] = [];
  private readonly hairMask: boolean[] = [];
  private tintActive = false;
  private formEye: string | null = null;
  private readonly formColor = new Color('#ffffff');

  constructor(style: RigStyle, options?: RigOptions) {
    const forms = options?.forms ?? [];
    this.style = style;
    this.root.name = `${style.id}-rig-root`;
    this.skeletonRoot.name = 'skeleton-root';
    this.root.add(this.skeletonRoot);

    for (const spec of BONE_SPECS) {
      const bone = new Bone();
      bone.name = spec.name;
      bone.position.set(...spec.pos);
      this.bones.set(spec.name, bone);
      if (spec.parent) this.bones.get(spec.parent)!.add(bone);
      else this.skeletonRoot.add(bone);
    }
    this.boneList = BONE_NAMES.map((name) => this.bones.get(name)!);
    this.skeletonRoot.updateMatrixWorld(true);
    const bindWorld = new Map<BoneName, Matrix4>();
    for (const [name, bone] of this.bones) bindWorld.set(name, bone.matrixWorld.clone());

    const parts: GeoPart[] = [];
    const boneIndices = new Map<BoneName, number>(BONE_NAMES.map((name, i) => [name, i]));

    const addPart: PartAdder = (boneName, geometry, colorHex) => {
      const geo = stripToCore(geometry, color(colorHex));
      geo.applyMatrix4(bindWorld.get(boneName)!);
      parts.push({ geometry: geo, bone: boneName, size: geo.attributes.position.count, key: colorHex });
    };

    const addSegment: AddSegment = (boneName, length, topR, bottomR, colorHex, radialSegments = 9) => {
      const geo = new CylinderGeometry(topR, bottomR, length, radialSegments, 1, false);
      geo.translate(0, -length / 2, 0);
      addPart(boneName, geo, colorHex);
    };

    const addJoint: AddJoint = (boneName, radius, colorHex, sx = 1, sy = 1, sz = 1) => {
      const geo = new SphereGeometry(radius, 10, 8);
      geo.scale(sx, sy, sz);
      addPart(boneName, geo, colorHex);
    };

    const traits = new Set<RigTrait>(style.traits ?? []);
    const bulk = style.bulk ?? 1;
    const ctx: BuildContext = {
      style,
      traits,
      skin: style.skin,
      bulk,
      bw: 1 + (bulk - 1) * 0.35,
      lw: 1 + (bulk - 1) * 0.5,
      addPart,
      addJoint,
      addSegment,
    };

    buildCommonBody(ctx);
    makeHair(ctx);
    buildOutfitTorso(ctx);
    buildTraitGear(ctx);
    buildWeapon(ctx);
    for (const form of forms) if (form.hairColor) this.ensureFormHair(ctx, form);

    // Merge to a single skinned mesh.
    const merged = mergeGeometries(parts.map((p) => p.geometry), false);
    if (!merged) throw new Error('Failed to merge fighter geometry');
    const vertexCount = merged.attributes.position.count;
    const skinIndices = new Uint16Array(vertexCount * 4);
    const skinWeights = new Float32Array(vertexCount * 4);
    let vertexOffset = 0;
    for (const part of parts) {
      const boneIndex = boneIndices.get(part.bone)!;
      for (let v = 0; v < part.size; v++) {
        const idx = vertexOffset + v;
        skinIndices[idx * 4] = boneIndex;
        skinWeights[idx * 4] = 1;
        this.baseColorKeys[idx] = part.key;
      }
      vertexOffset += part.size;
      part.geometry.dispose();
    }
    merged.setAttribute('skinIndex', new Uint16BufferAttribute(skinIndices, 4));
    merged.setAttribute('skinWeight', new Float32BufferAttribute(skinWeights, 4));
    merged.computeBoundingSphere();
    merged.computeBoundingBox();

    this.skeleton = new Skeleton(this.boneList);
    this.skeleton.calculateInverses();

    this.material = new MeshStandardMaterial({
      vertexColors: true,
      roughness: 0.62,
      metalness: 0.02,
    });
    this.material.name = `${style.id}-body`;
    const body = new SkinnedMesh(merged, this.material);
    this.body = body;
    body.name = `${style.id}-body-mesh`;
    body.castShadow = true;
    body.receiveShadow = true;
    body.frustumCulled = false;
    this.skeletonRoot.add(body);
    body.bind(this.skeleton, new Matrix4());
    this.ink = applyInk(body, {
      thresholds: [0.35, 0.72],
      shadow: '#3b3158',
      mid: '#a49fbd',
      light: '#fff3dc',
    });
    this.material = body.material as unknown as MeshToonMaterial;

    // Skinned ink hull.
    const outlineGeo = merged.clone();
    const pos = outlineGeo.attributes.position;
    const normal = outlineGeo.attributes.normal;
    const inkWidth = 0.015;
    for (let i = 0; i < pos.count; i++) {
      const nx = normal.getX(i);
      const ny = normal.getY(i);
      const nz = normal.getZ(i);
      pos.setXYZ(i, pos.getX(i) + nx * inkWidth, pos.getY(i) + ny * inkWidth, pos.getZ(i) + nz * inkWidth);
    }
    pos.needsUpdate = true;
    this.outlineMaterial = new MeshBasicMaterial({ color: 0x080810, side: BackSide });
    this.outlineMaterial.name = `${style.id}-ink-outline`;
    const outline = new SkinnedMesh(outlineGeo, this.outlineMaterial);
    outline.name = `${style.id}-outline-mesh`;
    outline.frustumCulled = false;
    outline.renderOrder = -1;
    outline.bind(this.skeleton, new Matrix4());
    this.skeletonRoot.add(outline);
    this.outline = outline;

    // Face decal: trait-driven, sitting outside the head and any mask plate.
    const look: FaceLook = {
      mask: traits.has('mask'),
      spiralMask: traits.has('spiralMask'),
      beard: traits.has('beard'),
      hat: traits.has('strawHat') || traits.has('cap') || traits.has('spottedHat'),
      headband: traits.has('headband') || style.outfit === 'gi',
    };
    this.faceTexture = createFaceTexture(style, look);
    const faceMaterial = new MeshBasicMaterial({
      map: this.faceTexture,
      transparent: true,
      depthWrite: false,
      toneMapped: false,
    });
    faceMaterial.name = `${style.id}-face`;
    let faceZ = 0.152;
    if (look.mask) faceZ = 0.172;
    if (look.spiralMask) faceZ = 0.2;
    this.face = new Mesh(new PlaneGeometry(0.3, 0.15), faceMaterial);
    this.face.position.set(0, 0.102, faceZ);
    this.face.name = 'face-decal';
    this.face.renderOrder = 2;
    this.bones.get('head')!.add(this.face);
    this.extraMaterials.push(faceMaterial);

    // Legacy signature effects stay bound to their original owners.
    if (style.id === 'ryujin') {
      const core = new Mesh(
        new SphereGeometry(0.038, 10, 8),
        new MeshBasicMaterial({ color: style.energy, transparent: true, opacity: 0.9, toneMapped: false }),
      );
      core.position.set(0, 0.2, 0.158);
      core.name = 'energy-core';
      this.bones.get('chest')!.add(core);
      this.energyCore = core;
    } else if (style.id === 'shiro') {
      for (const side of ['L', 'R'] as const) {
        const ring = new Mesh(
          new TorusGeometry(0.085, 0.006, 4, 20),
          new MeshBasicMaterial({
            color: style.energy,
            transparent: true,
            opacity: 0.55,
            toneMapped: false,
            blending: AdditiveBlending,
            depthWrite: false,
          }),
        );
        ring.name = `void-ring-${side}`;
        ring.rotation.x = 0.9;
        ring.rotation.y = 0.4;
        this.bones.get(`hand${side}`)!.add(ring);
        this.orbs.push(ring);
      }
      const halo = new Mesh(
        new TorusGeometry(0.24, 0.004, 4, 32),
        new MeshBasicMaterial({
          color: style.accent,
          transparent: true,
          opacity: 0.18,
          depthWrite: false,
          toneMapped: false,
        }),
      );
      halo.name = 'void-halo';
      halo.rotation.x = Math.PI / 2;
      halo.position.y = 0.34;
      this.bones.get('head')!.add(halo);
      this.orbs.push(halo);
    }

    // Trait orbs: dark spheres with an additive rim, orbited in update().
    if (traits.has('orbs')) {
      const coreMaterial = new MeshStandardMaterial({
        color: '#0b0b12',
        roughness: 0.42,
        metalness: 0.3,
        emissive: new Color(style.aura),
        emissiveIntensity: 0.18,
      });
      coreMaterial.name = `${style.id}-orb-core`;
      const rimMaterial = new MeshBasicMaterial({
        color: style.aura,
        transparent: true,
        opacity: 0.2,
        blending: AdditiveBlending,
        depthWrite: false,
        side: BackSide,
        toneMapped: false,
      });
      rimMaterial.name = `${style.id}-orb-rim`;
      for (let i = 0; i < 5; i++) {
        const core = new Mesh(new SphereGeometry(0.045, 8, 6), coreMaterial);
        core.name = `orbit-orb-${i}`;
        const rim = new Mesh(new SphereGeometry(0.058, 8, 6), rimMaterial);
        rim.name = `orbit-orb-rim-${i}`;
        core.add(rim);
        const angle = (i / 5) * Math.PI * 2;
        const radius = 0.52 + (i % 2) * 0.08;
        const height = 1.16 + (i % 3) * 0.14;
        core.position.set(Math.cos(angle) * radius, height, Math.sin(angle) * radius);
        this.root.add(core);
        this.orbitOrbs.push({ mesh: core, rim, angle, radius, height, speed: 0.7 + i * 0.08 });
      }
    }

    if (traits.has('halo')) {
      const halo = new Mesh(
        new TorusGeometry(0.2, 0.008, 4, 28),
        new MeshBasicMaterial({
          color: style.accent,
          transparent: true,
          opacity: 0.5,
          blending: AdditiveBlending,
          depthWrite: false,
          toneMapped: false,
        }),
      );
      halo.name = 'trait-halo';
      halo.rotation.x = Math.PI / 2;
      halo.position.y = 0.33;
      this.bones.get('head')!.add(halo);
      this.traitHalo = halo;
    }

    this.root.scale.set(style.scale * bulk, style.scale, style.scale * bulk);
    this.accessories.name = 'accessories';
    this.root.add(this.accessories);
    this.root.traverse((child) => {
      if ((child as Mesh).isMesh) child.castShadow = false;
    });
    body.castShadow = true;

    // Form dressing: base vertex colours and a hair vertex mask are captured
    // once so every form can retint in place without re-merging geometry.
    this.baseColorAttr = (merged.getAttribute('color') as BufferAttribute).array as Float32Array;
    const hairKeys = new Set<string>([style.hair, style.hairShadow]);
    for (const id of this.formHairIds) hairKeys.add(id);
    this.hairMask.length = this.baseColorKeys.length;
    for (let i = 0; i < this.baseColorKeys.length; i++) this.hairMask[i] = hairKeys.has(this.baseColorKeys[i]);
    this.formLayer = new FormLayer(this, {
      stand: options?.universe ? UNIVERSE_STANDS[options.universe] : undefined,
      hairType: style.hairType,
      traits: style.traits ?? [],
    });
    this.faceLook = look;

    this.setDamageFlash(0);
    this.setEnergy(0);
  }

  /** Adds long-strand silhouette parts once per distinct form hair colour. */
  private ensureFormHair(ctx: BuildContext, form: FormBlueprint): void {
    if (!form.hairColor || this.formHairIds.has(form.hairColor)) return;
    this.formHairIds.add(form.hairColor);
    makeHairRefinement(ctx);
  }

  setDamageFlash(amount: number): void {
    this.damageFlash = Math.max(0, Math.min(1, amount));
    if (!this.material) return;
    const mat = this.material;
    mat.emissive.setRGB(this.damageFlash * 0.95, this.damageFlash * 0.32, this.damageFlash * 0.22);
    mat.emissiveIntensity = this.damageFlash > 0 ? 1 : 0;
  }

  get flashing(): number {
    return this.damageFlash;
  }

  setEnergy(energy: number): void {
    const e = Math.max(0, Math.min(1, energy));
    if (this.energyCore) {
      const mat = this.energyCore.material as MeshBasicMaterial;
      mat.opacity = 0.4 + e * 0.6;
      this.energyCore.scale.setScalar(0.8 + e * 0.6);
    }
    for (const orb of this.orbs) {
      const mat = orb.material as MeshBasicMaterial;
      mat.opacity = 0.12 + e * 0.55;
    }
    for (const orb of this.orbitOrbs) {
      const mat = orb.rim.material as MeshBasicMaterial;
      mat.opacity = 0.16 + e * 0.3;
    }
    if (this.traitHalo) {
      const mat = this.traitHalo.material as MeshBasicMaterial;
      mat.opacity = 0.3 + e * 0.3;
      this.traitHalo.scale.setScalar(0.9 + e * 0.15);
    }
  }

  setTransformGlow(active: boolean, amount: number): void {
    if (!this.material || !active) return;
    this.material.emissive.copy(color(this.style.energy)).multiplyScalar(0.22 * amount);
    this.material.emissiveIntensity = 0.7 + amount * 0.5;
  }

  /* ------------------------------------------------------------- forms */

  /**
   * Applies a form's palette: body vertex tint (hair / outfit accent), face eye
   * colour, aura colour and the tag-driven form layer. Pass null to restore the
   * base appearance. Cheap and idempotent per form id.
   */
  applyForm(form: FormBlueprint | null): void {
    this.formLayer.setForm(form ? toFormAppearance(form) : null);
    this.refreshFormTint();
    this.formColor.set(form?.aura ?? '#ffffff');
    const eye = form?.eyeColor ?? null;
    if (eye !== this.formEye) {
      this.formEye = eye;
      this.redrawFace();
    }
  }

  /** Read-only style data (stand policy, form tag mapping in FighterView). */
  get styleRef(): RigStyle {
    return this.style;
  }

  /** Active form palette name (debug / HUD), or null when untransformed. */
  get activeFormId(): string | null {
    return this.formLayer.form?.id ?? null;
  }

  /** Render-side form layer, for FighterView's per-frame updates. */
  get formLayerRef(): FormLayer {
    return this.formLayer;
  }

  /**
   * Writes the form tint into the body vertex colours. Both the body and its
   * ink hull share the merged colour attribute layout, so one buffer pass tints
   * both; passing no form restores the captured base colours.
   */
  private refreshFormTint(): void {
    const layer = this.formLayer;
    const colorAttr = this.body.geometry.getAttribute('color') as BufferAttribute;
    if (layer.form === null) {
      if (!this.tintActive) return;
      (colorAttr.array as Float32Array).set(this.baseColorAttr);
      colorAttr.needsUpdate = true;
      this.tintActive = false;
      return;
    }
    layer.tintBody(this.baseColors, this.hairMask, this.tintedColors);
    const arr = colorAttr.array as Float32Array;
    for (let i = 0; i < this.baseColors.length; i++) {
      const c = this.tintedColors[i];
      const o = i * 3;
      arr[o] = c.r;
      arr[o + 1] = c.g;
      arr[o + 2] = c.b;
    }
    colorAttr.needsUpdate = true;
    this.tintActive = true;
  }

  private redrawFace(): void {
    const ctxTex = this.faceTexture;
    const eye = this.formEye;
    const canvas = ctxTex.image as HTMLCanvasElement;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    paintFace(ctx, this.style, this.faceLook);
    if (eye) {
      // Form eye colour: a fresh glow pass over each iris with the form tint.
      ctx.globalCompositeOperation = 'screen';
      for (const cx of this.faceLook.spiralMask ? [340] : [162, 350]) {
        ctx.fillStyle = eye;
        ctx.beginPath();
        ctx.ellipse(cx - 2, 119, 16, 19, 0, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.globalCompositeOperation = 'source-over';
    }
    ctxTex.needsUpdate = true;
  }

  setAim(headYaw: number, headPitch: number): void {
    const head = this.bones.get('head');
    if (!head) return;
    head.rotation.y += headYaw;
    head.rotation.x += headPitch;
  }

  getBone(name: BoneName): Bone {
    return this.bones.get(name)!;
  }

  getBonePosition(name: BoneName, out = new Vector3()): Vector3 {
    const bone = this.bones.get(name);
    if (!bone) return out.set(0, 0, 0);
    return bone.getWorldPosition(out);
  }

  update(dt: number, energy: number, transformed: boolean, time: number): void {
    this.setEnergy(energy);
    const form = this.formLayer.form;
    if (this.damageFlash <= 0) {
      if (transformed && form) {
        // Form emissive: the aura colour bleeds through the body. Cached so the
        // end of a form restores whatever emissive the rig had before.
        if (emissiveBase === null) emissiveBase = this.material.emissive.clone();
        this.material.emissive.copy(this.formColor).multiplyScalar(0.16);
        this.material.emissiveIntensity = 0.65;
      } else {
        this.material.emissive.setRGB(0, 0, 0);
        this.material.emissiveIntensity = 0;
      }
    }
    if (this.energyCore) this.energyCore.rotation.z += dt * 2.4;
    for (let i = 0; i < this.orbs.length; i++) {
      const orb = this.orbs[i];
      // The void halo is a headpiece, not a hand ring; keep it above the head.
      if (orb.name === 'void-halo') continue;
      orb.rotation.z += dt * (0.6 + i * 0.25);
      orb.rotation.x += dt * 0.3;
      orb.position.y = Math.sin(time * 0.003 + i * 1.7) * 0.005;
    }
    const jumpY = this.skeletonRoot.position.y;
    for (const orb of this.orbitOrbs) {
      const angle = orb.angle + time * 0.0012 * orb.speed;
      orb.mesh.position.set(
        Math.cos(angle) * orb.radius,
        jumpY + orb.height + Math.sin(time * 0.0016 + orb.angle) * 0.05,
        Math.sin(angle) * orb.radius,
      );
      orb.mesh.rotation.y += dt * 0.7;
      orb.mesh.rotation.x += dt * 0.22;
    }
    if (this.traitHalo) {
      const mat = this.traitHalo.material as MeshBasicMaterial;
      mat.opacity = 0.34 + Math.sin(time * 0.004) * 0.1;
    }
    if (this.damageFlash > 0) {
      this.damageFlash = Math.max(0, this.damageFlash - dt * 5);
      this.setDamageFlash(this.damageFlash);
    }
    if (transformed) {
      const pulse = 0.5 + Math.sin(time * 0.006) * 0.2;
      this.setTransformGlow(true, pulse);
    }
  }

  dispose(): void {
    const seenGeo = new Set<BufferGeometry>();
    const seenMat = new Set<Material>();
    this.root.traverse((child) => {
      const mesh = child as Mesh;
      if (mesh.geometry && !seenGeo.has(mesh.geometry)) {
        seenGeo.add(mesh.geometry);
        mesh.geometry.dispose();
      }
      const material = mesh.material as Material | Material[];
      const list = Array.isArray(material) ? material : [material];
      for (const m of list) {
        if (m && !seenMat.has(m)) {
          seenMat.add(m);
          m.dispose();
        }
      }
    });
    this.faceTexture.dispose();
    for (const m of this.extraMaterials) if (!seenMat.has(m)) m.dispose();
    // Long-hair sheets hang off bones, outside the merged body traversal.
    this.formLayer.dispose();
    this.ink?.dispose();
  }
}

export const QUAT_IDENTITY = new Quaternion();

/** Adapts roster form data to the presentation-only shape and adds stable ids. */
/** Pre-form emissive, captured on the first transformed frame. */
let emissiveBase: Color | null = null;
const formAppearances = new WeakMap<FormBlueprint, ReturnType<typeof makeFormAppearance>>();
function makeFormAppearance(form: FormBlueprint) {
  return {
    id: form.name,
    aura: form.aura,
    aura2: form.aura2,
    hairColor: form.hairColor,
    eyeColor: form.eyeColor,
    vfxTags: form.vfxTags ?? [],
  };
}
function toFormAppearance(form: FormBlueprint) {
  const key = form;
  let cached = formAppearances.get(key);
  if (!cached) {
    cached = makeFormAppearance(form);
    formAppearances.set(key, cached);
  }
  return cached;
}
