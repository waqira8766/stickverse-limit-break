import {
  AdditiveBlending,
  BackSide,
  BufferAttribute,
  BufferGeometry,
  Color,
  DoubleSide,
  Group,
  Mesh,
  MeshBasicMaterial,
  PointLight,
  RingGeometry,
  SphereGeometry,
  TorusGeometry,
  Uint32BufferAttribute,
} from 'three';
import { clamp01 } from '../core/math';
import type { HairStyle, RigTrait } from './Rig';

/**
 * Presentation-only form dressing: the visible half of a `FormBlueprint`.
 *
 * A form is pure data (colours + `vfxTags`). This layer turns it into cheap
 * primitives parented to the rig, plus an emissive/vertex-tint state on the
 * body mesh. It never touches combat state, owns no timers (FighterView passes
 * render dt) and only allocates in the constructor, so switching forms or
 * toggling every frame is allocation free.
 *
 * Known tag families (unknown tags are ignored, see `describeFormTags`):
 *   aura        - additive body shell, ground ring and one point light
 *   lightning / <colour>Lightning / crackle - two alternating flare rings
 *   godKi       - aura family, brighter via the form's own colour
 *   wings       - two translucent fan planes ("wingedArmor" too)
 *   truthOrbs   - six orbiting gudoudama
 *   susanoo     - translucent spectral torso ("bijuCloak", "chakraArms" too)
 *   longHair    - scaled shadow sheet on the hairBack bone ("whiteHair" too)
 *   standAura   - spectral stand body, only for JoJo-style stand users
 */

export interface FormAppearance {
  id: string;
  aura: string;
  aura2?: string;
  hairColor?: string;
  eyeColor?: string;
  vfxTags?: readonly string[];
}

/** Narrow structural view of the rig, avoiding an import cycle with Rig.ts. */
export interface FormHost {
  readonly root: Group;
  /** Any bone-like node the layer can parent to. */
  getBone(name: string): { add(child: unknown): unknown } | null;
}

export type StandStyle = 'spectral' | 'giant';

const HAIR_TINT = 0.72;
const OUTFIT_TINT = 0.24;
const FADE_IN = 11;
const FADE_OUT = 7;
/** Out-of-form stand opacity: present but clearly intangible. */
const IDLE_STAND = 0.26;
const SPIKY_HAIR: ReadonlySet<HairStyle> = new Set<HairStyle>(['spiky', 'upright', 'flame', 'wild']);

const _black = new Color('#000000');
const _hair = new Color('#ffffff');
const _gold = new Color('#f6d365');
const _auraTags = new Set(['aura', 'standAura', 'godKi', 'haki', 'reiatsu', 'demonAura', 'extraBlades']);

function has(tags: readonly string[], name: string): boolean {
  return tags.includes(name);
}

interface Part {
  mesh: Mesh;
  material: MeshBasicMaterial;
}

function makePart(geometry: BufferGeometry, material: MeshBasicMaterial, name: string, renderOrder = 3): Part {
  const mesh = new Mesh(geometry, material);
  mesh.name = name;
  mesh.visible = false;
  mesh.frustumCulled = false;
  mesh.castShadow = false;
  mesh.receiveShadow = false;
  mesh.renderOrder = renderOrder;
  return { mesh, material };
}

function push(list: string[], value: string): void {
  if (!list.includes(value)) list.push(value);
}

/**
 * Testable mapping from form data to the primitive families it enables.
 * Unknown tags contribute nothing.
 */
export function describeFormTags(
  form: FormAppearance | null,
  options: { hasStand: boolean; hairType: HairStyle; traits: readonly RigTrait[] },
): string[] {
  if (!form) return [];
  const out: string[] = [];
  for (const tag of form.vfxTags ?? []) {
    if (_auraTags.has(tag)) push(out, 'aura');
    else if (tag === 'crackle' || tag.includes('ightning')) push(out, 'crackle');
    else if (tag === 'wings' || tag === 'wingedArmor') push(out, 'wings');
    else if (tag === 'truthOrbs') push(out, 'truthOrbs');
    else if (tag === 'susanoo' || tag === 'bijuCloak' || tag === 'chakraArms') push(out, 'susanoo');
    else if (tag === 'longHair' || tag === 'whiteHair') push(out, 'longHair');
    else if (tag === 'standAura' && options.hasStand) push(out, 'stand');
    // Hair types that already read long keep the shadow sheet even untagged.
    else if (SPIKY_HAIR.has(options.hairType)) push(out, 'longHair');
  }
  if (out.length > 0 && SPIKY_HAIR.has(options.hairType)) push(out, 'longHair');
  if (out.length > 0 && options.hasStand) push(out, 'stand');
  return out;
}

/** Merges indexed/non-indexed geometries into one indexed geometry (position + trivial uv). */
function mergeParts(geometries: readonly BufferGeometry[]): BufferGeometry {
  let vertexTotal = 0;
  let indexTotal = 0;
  for (const g of geometries) {
    vertexTotal += g.getAttribute('position').count;
    indexTotal += g.index ? g.index.count : g.getAttribute('position').count;
  }
  const positions = new Float32Array(vertexTotal * 3);
  const indices = new Uint32Array(indexTotal);
  let vOff = 0;
  let iOff = 0;
  for (const g of geometries) {
    const pos = g.getAttribute('position');
    positions.set(pos.array as Float32Array, vOff * 3);
    const count = pos.count;
    if (g.index) {
      const src = g.index.array;
      for (let i = 0; i < g.index.count; i++) indices[iOff + i] = src[i] + vOff;
      iOff += g.index.count;
    } else {
      for (let i = 0; i < count; i++) indices[iOff + i] = vOff + i;
      iOff += count;
    }
    vOff += count;
    g.dispose();
  }
  const merged = new BufferGeometry();
  merged.setAttribute('position', new BufferAttribute(positions, 3));
  merged.setAttribute('uv', new BufferAttribute(new Float32Array(vertexTotal * 2), 2));
  merged.setIndex(new Uint32BufferAttribute(indices, 1));
  merged.computeVertexNormals();
  return merged;
}

export class FormLayer {
  private readonly style: StandStyle;
  private readonly spikyHair: boolean;
  private readonly hasStand: boolean;
  private readonly group = new Group();

  private readonly auraRimMaterial: MeshBasicMaterial;
  private readonly auraCoreMaterial: MeshBasicMaterial;
  private readonly crackleMaterial: MeshBasicMaterial;
  private readonly longHairMaterial: MeshBasicMaterial;
  private readonly wingMaterial: MeshBasicMaterial;
  private readonly orbMaterial: MeshBasicMaterial;
  private readonly avatarMaterial: MeshBasicMaterial;
  private readonly standMaterial: MeshBasicMaterial;
  private readonly light = new PointLight('#ffffff', 0, 4.6, 2);

  private readonly auraParts: Part[] = [];
  private readonly crackleParts: Part[] = [];
  private readonly longHairParts: Part[] = [];
  private readonly wings: Part[] = [];
  private readonly orbs: Part[] = [];
  private readonly avatarParts: Part[] = [];
  private readonly standParts: Part[] = [];
  private orbGeometry: SphereGeometry | null = null;

  private readonly auraColor = new Color('#ffd34d');
  private readonly aura2Color = new Color('#ffd34d');
  private readonly standTint = new Color('#9b6bff');
  private readonly tinted: Color[] = [];

  private appearance: FormAppearance | null = null;
  private standX = 0;
  private standZ = 0;
  private standReach = 0;
  private walking = false;
  private pulse = 0;
  private punch = 0;
  private fade = 0;
  private time = 0;
  private shown = false;
  private tintDirty = false;

  constructor(host: FormHost, options: { stand?: StandStyle; hairType: HairStyle; traits: readonly RigTrait[] }) {
    this.style = options.stand ?? 'spectral';
    this.spikyHair = SPIKY_HAIR.has(options.hairType);
    this.hasStand = options.stand !== undefined;
    this.group.name = 'form-layer';
    this.group.visible = false;
    host.root.add(this.group);

    const additive = { transparent: true, opacity: 0, blending: AdditiveBlending, depthWrite: false, toneMapped: false } as const;
    this.auraRimMaterial = new MeshBasicMaterial({ ...additive, color: 0xffffff, side: BackSide });
    this.auraCoreMaterial = new MeshBasicMaterial({ ...additive, color: 0xffffff, side: DoubleSide });
    this.crackleMaterial = new MeshBasicMaterial({ ...additive, color: 0xffffff });
    this.longHairMaterial = new MeshBasicMaterial({ ...additive, color: 0xffffff, side: DoubleSide });
    this.orbMaterial = new MeshBasicMaterial({ ...additive, color: 0xffffff });
    this.standMaterial = new MeshBasicMaterial({ ...additive, color: 0xffffff });
    // Spectral avatars read as coloured mass, not light, so they stay alpha blended.
    this.wingMaterial = new MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0, depthWrite: false, side: DoubleSide, toneMapped: false });
    this.avatarMaterial = new MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0, depthWrite: false, side: DoubleSide, toneMapped: false });

    this.buildAura();
    this.buildCrackle();
    this.buildLongHair(host);
    this.buildWings();
    this.buildOrbs();
    this.buildAvatars();
    this.buildStand();
  }

  /* ----------------------------------------------------------------- form */

  /**
   * Colour/tag pass for a new form: stores the palette and marks the body
   * vertex tint dirty. `setBaseColors` is fed the tinted copy by the rig.
   */
  setForm(form: FormAppearance | null): void {
    this.appearance = form;
    if (!form) {
      if (this.tinted.length > 0) {
        this.tinted.length = 0;
        this.tintDirty = true;
      }
      return;
    }
    const tags = form.vfxTags ?? [];
    this.auraColor.set(form.aura);
    this.aura2Color.set(form.aura2 ?? form.aura);
    this.standTint.copy(this.auraColor).lerp(this.aura2Color, 0.35);
    if (has(tags, 'starPlatinum') || has(tags, 'goldenHearts')) this.standTint.lerp(_gold, 0.22);
    this.tinted.length = 0;
    this.tintDirty = true;
  }

  /**
   * Produces the form's vertex-colour list from the rig's base colours.
   * `hairMask[i]` marks vertices whose colour matched the base hair palette,
   * so only hair follows `hairColor`; everything else picks up a faint outfit
   * accent in the form's aura colour.
   */
  tintBody(baseColors: readonly Color[], hairMask: readonly boolean[], out: Color[]): void {
    out.length = 0;
    const form = this.appearance;
    for (let i = 0; i < baseColors.length; i++) {
      const base = baseColors[i];
      const c = this.tinted[i] ?? new Color();
      this.tinted[i] = c;
      if (form?.hairColor && hairMask[i]) c.copy(base).lerp(_hair.set(form.hairColor), HAIR_TINT);
      else if (form) c.copy(base).lerp(this.auraColor, OUTFIT_TINT);
      else c.copy(base);
      out.push(c);
    }
    this.tintDirty = false;
  }

  /** Stand tracking offset, sampled once per frame from the interpolated pose. */
  setPose(x: number, z: number, facing: 1 | -1, walkPhase: number, walking: boolean): void {
    this.standX = x + facing * 0.6;
    this.standZ = z - 0.34;
    this.standReach = 0.08 + (walking ? (1 - Math.cos(walkPhase)) * 0.05 : 0);
    this.walking = walking;
  }

  /** Counter-swing when the fighter commits to an attack. */
  punchNow(): void {
    this.punch = 1;
  }

  get form(): FormAppearance | null {
    return this.appearance;
  }

  get tags(): readonly string[] {
    return this.appearance?.vfxTags ?? EMPTY_TAGS;
  }

  get needsTint(): boolean {
    return this.tintDirty;
  }

  get presence(): number {
    return this.fade;
  }

  update(dt: number, auraTarget: number, energy: number, attackActive: boolean): void {
    this.time += dt;
    const target = clamp01(auraTarget);
    this.fade = this.fade < target ? Math.min(target, this.fade + dt * FADE_IN) : Math.max(target, this.fade - dt * FADE_OUT);
    this.pulse = attackActive ? Math.min(1, this.pulse + dt * 3.2) : Math.max(0, this.pulse - dt * 2.6);
    this.punch = Math.max(0, this.punch - dt * 3.4);

    const form = this.appearance;
    const on = form !== null && this.fade > 0.004;
    if (on !== this.shown) this.show(on);
    if (!form) {
      this.light.intensity = 0;
      return;
    }

    const tags = form.vfxTags ?? [];
    const presence = this.fade;
    const energy01 = clamp01(energy);
    const time = this.time;
    const breath = 0.5 + 0.5 * Math.sin(time * 3.4);
    const flicker = 0.86 + 0.14 * Math.sin(time * 47);
    const boost = 0.6 + energy01 * 0.4 + this.pulse * 0.28;

    let hasAura = false;
    let hasCrackle = false;
    let hasWings = false;
    let hasOrbs = false;
    let hasAvatar = false;
    let hasLongHair = false;
    for (const tag of tags) {
      if (_auraTags.has(tag)) hasAura = true;
      else if (tag === 'crackle' || tag.includes('ightning')) hasCrackle = true;
      else if (tag === 'wings' || tag === 'wingedArmor') hasWings = true;
      else if (tag === 'truthOrbs') hasOrbs = true;
      else if (tag === 'susanoo' || tag === 'bijuCloak' || tag === 'chakraArms') hasAvatar = true;
      else if (tag === 'longHair' || tag === 'whiteHair') hasLongHair = true;
      // Unknown tags are ignored by design.
    }
    if (this.spikyHair) hasLongHair = true;

    for (const p of this.auraParts) p.mesh.visible = hasAura;
    for (const p of this.crackleParts) p.mesh.visible = hasCrackle;
    for (const p of this.wings) p.mesh.visible = hasWings;
    for (const p of this.orbs) p.mesh.visible = hasOrbs;
    for (const p of this.avatarParts) p.mesh.visible = hasAvatar;
    for (const p of this.longHairParts) p.mesh.visible = hasLongHair;

    if (hasAura) {
      this.auraRimMaterial.color.copy(this.auraColor);
      this.auraRimMaterial.opacity = 0.15 * boost * presence * flicker;
      this.auraCoreMaterial.color.copy(this.aura2Color);
      this.auraCoreMaterial.opacity = 0.26 * boost * presence * breath;
    }
    if (hasCrackle) this.updateCrackle(presence, time, flicker);
    if (hasLongHair) this.updateLongHair(presence, time);
    if (hasWings) this.updateWings(presence, time);
    if (hasOrbs) this.updateOrbs(presence, time, breath);
    if (hasAvatar) this.updateAvatar(presence, time, breath, has(tags, 'susanoo'));
    this.updateStand(presence, time, has(tags, 'standAura'), this.pulse, this.punch);

    this.light.color.copy(this.auraColor);
    this.light.intensity = presence * (0.9 + energy01 * 1.1 + this.pulse * 0.5);
  }

  /* ---------------------------------------------------------------- parts */

  private buildAura(): void {
    const shell = new SphereGeometry(0.5, 12, 9);
    shell.scale(1, 2.08, 0.86);
    shell.translate(0, 1.02, 0);
    const rim = makePart(shell, this.auraRimMaterial, 'form-aura-rim', -1);
    const core = new SphereGeometry(0.46, 10, 7);
    core.scale(0.84, 1.96, 0.72);
    core.translate(0, 1.0, 0);
    const inner = makePart(core, this.auraCoreMaterial, 'form-aura-core');
    const ring = new RingGeometry(0.42, 0.64, 22);
    ring.rotateX(-Math.PI / 2);
    ring.translate(0, 0.035, 0);
    const groundRing = makePart(ring, this.auraCoreMaterial, 'form-aura-ring');
    this.auraParts.push(rim, inner, groundRing);
    for (const p of this.auraParts) this.group.add(p.mesh);
    this.group.add(this.light);
  }

  private buildCrackle(): void {
    const outer = new TorusGeometry(0.4, 0.012, 3, 18);
    outer.rotateX(Math.PI / 2 - 0.3);
    outer.translate(0, 1.06, 0);
    const inner = new TorusGeometry(0.3, 0.01, 3, 14);
    inner.rotateX(Math.PI / 2 + 0.32);
    inner.translate(0, 0.7, 0);
    this.crackleParts.push(makePart(outer, this.crackleMaterial, 'form-crackle-outer'), makePart(inner, this.crackleMaterial, 'form-crackle-inner'));
    for (const p of this.crackleParts) this.group.add(p.mesh);
  }

  private buildLongHair(host: FormHost): void {
    const sheet = new SphereGeometry(0.3, 8, 6);
    sheet.scale(0.78, 2.3, 0.34);
    sheet.translate(0, -0.44, -0.1);
    const back = makePart(sheet, this.longHairMaterial, 'form-long-hair', -2);
    const shadow = new SphereGeometry(0.24, 8, 6);
    shadow.scale(0.86, 1.6, 0.4);
    shadow.translate(0, -0.26, -0.16);
    const side = makePart(shadow, this.longHairMaterial, 'form-long-hair-shadow', -2);
    this.longHairParts.push(back, side);
    // Bone-local: head/hair sway from the animator carries the sheet for free.
    const anchor = host.getBone('hairBack');
    for (const p of this.longHairParts) {
      if (anchor) anchor.add(p.mesh);
      else this.group.add(p.mesh);
    }
  }

  private buildWings(): void {
    for (let i = 0; i < 2; i++) {
      const sx = i === 0 ? 1 : -1;
      const wing = new BufferGeometry();
      wing.setAttribute(
        'position',
        new BufferAttribute(
          new Float32Array([0, 0, 0, sx * 0.18, 0.54, -0.06, sx * 0.94, 0.78, -0.3, 0, 0.14, 0, sx * 0.94, 0.78, -0.3, sx * 0.66, 0.2, -0.18]),
          3,
        ),
      );
      wing.setAttribute('uv', new BufferAttribute(new Float32Array(12), 2));
      wing.setIndex([0, 1, 2, 3, 4, 5]);
      wing.computeVertexNormals();
      const w = makePart(wing, this.wingMaterial, `form-wing-${i}`, -1);
      w.mesh.position.set(sx * 0.07, 1.34, -0.16);
      this.wings.push(w);
      this.group.add(w.mesh);
    }
  }

  private buildOrbs(): void {
    // One geometry shared across the orbit; disposed once by the layer.
    this.orbGeometry = new SphereGeometry(0.055, 8, 6);
    for (let i = 0; i < 6; i++) {
      const orb = makePart(this.orbGeometry, this.orbMaterial, `form-truth-orb-${i}`);
      this.orbs.push(orb);
      this.group.add(orb.mesh);
    }
  }

  private buildAvatars(): void {
    const torso = new SphereGeometry(0.62, 10, 8);
    torso.scale(1, 1.45, 0.7);
    torso.translate(0, 1.3, 0);
    const skull = new SphereGeometry(0.22, 9, 7);
    skull.translate(0, 2.2, 0.04);
    // Chakra arms: the other half of the bijuCloak silhouette.
    const armGeo = new SphereGeometry(0.16, 7, 5);
    armGeo.scale(0.9, 2.4, 0.9);
    armGeo.translate(0.66, 1.02, 0.14);
    const shell = makePart(mergeParts([torso, skull, armGeo]), this.avatarMaterial, 'form-avatar-shell');
    this.avatarParts.push(shell);
    this.group.add(shell.mesh);
  }

  private buildStand(): void {
    // Body merged into one indexed geometry: torso, hips, shoulders, legs.
    const parts: BufferGeometry[] = [];
    const segment = (topR: number, bottomR: number, height: number, x: number, y: number, rz = 0) => {
      const g = new TorusGeometry(1, 1, 3, 7);
      g.scale(topR, height * 0.5, bottomR);
      if (rz) g.rotateZ(rz);
      g.translate(x, y, 0);
      parts.push(g);
    };
    segment(0.3, 0.23, 0.46, 0, 1.18);
    segment(0.2, 0.13, 0.42, 0, 0.7);
    segment(0.21, 0.15, 0.2, 0.15, 1.4, 0.6);
    segment(0.21, 0.15, 0.2, -0.15, 1.4, -0.6);
    segment(0.09, 0.065, 0.5, 0.17, 0.25);
    segment(0.09, 0.065, 0.5, -0.17, 0.25);
    const body = makePart(mergeParts(parts), this.standMaterial, 'form-stand-body');
    const head = new SphereGeometry(0.15, 9, 7);
    head.scale(0.9, 1.06, 0.9);
    head.translate(0, 1.62, 0.02);
    const headPart = makePart(head, this.standMaterial, 'form-stand-head');
    body.mesh.add(headPart.mesh);
    const arms = new SphereGeometry(0.1, 7, 5);
    arms.scale(1.5, 0.55, 0.8);
    arms.translate(0.06, 1.3, 0.08);
    const armPart = makePart(arms, this.standMaterial, 'form-stand-arms');
    body.mesh.add(armPart.mesh);
    const fistPart = makePart(new SphereGeometry(0.14, 8, 6), this.standMaterial, 'form-stand-fist');
    body.mesh.add(fistPart.mesh);
    if (this.style === 'giant') body.mesh.scale.setScalar(1.35);
    this.standParts.push(body, armPart, fistPart, headPart);
    this.group.add(body.mesh);
  }

  /* -------------------------------------------------------------- updates */

  private show(on: boolean): void {
    this.shown = on;
    this.group.visible = on;
    for (const list of [this.auraParts, this.crackleParts, this.longHairParts, this.wings, this.orbs, this.avatarParts, this.standParts]) {
      for (const p of list) p.mesh.visible = false;
    }
  }

  private updateLongHair(presence: number, time: number): void {
    this.longHairMaterial.color.copy(this.auraColor);
    this.longHairMaterial.opacity = 0.15 * presence;
    this.longHairParts[0].mesh.rotation.x = Math.sin(time * 2.2) * 0.07;
    this.longHairParts[1].mesh.rotation.x = Math.sin(time * 2.2 + 0.8) * 0.05;
  }

  private updateCrackle(presence: number, time: number, flicker: number): void {
    const bursts = Math.pow(0.5 + 0.5 * Math.sin(time * 9.1 + Math.sin(time * 3.3)), 5);
    this.crackleMaterial.color.copy(this.aura2Color);
    this.crackleMaterial.opacity = 0.3 * presence * (0.55 + 0.45 * bursts) * flicker;
    this.crackleParts[0].mesh.rotation.y = time * 2.1;
    this.crackleParts[0].mesh.rotation.z = Math.sin(time * 5) * 0.12;
    this.crackleParts[1].mesh.rotation.y = -time * 1.4;
  }

  private updateWings(presence: number, time: number): void {
    const flap = Math.sin(time * 2.6) * 0.2;
    this.wingMaterial.color.copy(this.auraColor).lerp(this.aura2Color, 0.4);
    this.wingMaterial.opacity = 0.34 * presence;
    this.wings[0].mesh.rotation.z = flap;
    this.wings[1].mesh.rotation.z = -flap;
  }

  private updateOrbs(presence: number, time: number, breath: number): void {
    this.orbMaterial.color.copy(this.aura2Color).lerp(_black, 0.5);
    this.orbMaterial.opacity = 0.6 * presence * (0.85 + 0.15 * breath);
    for (let i = 0; i < this.orbs.length; i++) {
      const angle = time * 0.9 + (i / this.orbs.length) * Math.PI * 2;
      const mesh = this.orbs[i].mesh;
      mesh.position.set(Math.cos(angle) * 0.42, 1.14 + Math.sin(time * 1.3 + i * 1.7) * 0.08, Math.sin(angle) * 0.42);
      mesh.rotation.y = time * 1.6 + i;
    }
  }

  private updateAvatar(presence: number, time: number, breath: number, heavy: boolean): void {
    // Susanoo is a dense armour giant; biju/chakra shells are lighter chakra.
    this.avatarMaterial.color.copy(this.auraColor).lerp(_black, heavy ? 0.48 : 0.26);
    this.avatarMaterial.opacity = (0.22 + 0.06 * breath + this.pulse * 0.12) * presence;
    const shell = this.avatarParts[0].mesh;
    shell.scale.setScalar(1 + this.pulse * 0.04);
    shell.rotation.y = Math.sin(time * 0.9) * 0.05;
  }

  /**
   * Spectral stand. Visible for stand users whenever a form is up (policy
   * documented on the class) and at a faint idle opacity outside forms so the
   * archetype keeps its silhouette. Glides toward the fighter's flank and
   * counter-punches on committed attacks.
   */
  private updateStand(presence: number, time: number, tagged: boolean, pulse: number, punch: number): void {
    if (!this.hasStand) return;
    const body = this.standParts[0].mesh;
    const aura = clamp01(presence);
    const idle = 1 - clamp01(presence);
    const amount = Math.max(aura, idle * IDLE_STAND);
    body.visible = amount > 0.004;
    if (!body.visible) {
      for (let i = 1; i < this.standParts.length; i++) this.standParts[i].mesh.visible = false;
      return;
    }
    for (const p of this.standParts) p.mesh.visible = true;
    this.standMaterial.color.copy(this.standTint);
    this.standMaterial.opacity = (tagged ? 0.4 : 0.32) * amount;
    this.standParts[3].mesh.visible = true;
    body.position.x += (this.standX - body.position.x) * 0.32;
    body.position.z += (this.standZ - body.position.z) * 0.32;
    body.position.y = this.walking ? Math.abs(Math.sin(time * 6.5)) * 0.02 : 0;
    body.rotation.y = Math.sin(time * 0.7) * 0.05;
    const swing = Math.max(punch, pulse * 0.35);
    this.standParts[1].mesh.rotation.x = -0.15 - swing * 1.15;
    const fist = this.standParts[2].mesh;
    fist.position.set(0.14 + this.standReach * 0.3, 1.34 + swing * 0.06, 0.2 + this.standReach + swing * 0.4);
    fist.scale.setScalar(0.9 + swing * 0.45);
  }

  /**
   * Each rig owns its form-layer geometry and materials, so disposal is a plain
   * per-instance sweep. Long-hair sheets hang off the hairBack bone and need to
   * be detached (and their geometry freed) explicitly; the orbit orbs share one
   * geometry, which the seen-set below dedupes.
   */
  dispose(): void {
    const seenGeo = new Set<BufferGeometry>();
    this.group.traverse((child) => {
      const mesh = child as Mesh;
      if (mesh.geometry && !seenGeo.has(mesh.geometry)) {
        seenGeo.add(mesh.geometry);
        mesh.geometry.dispose();
      }
    });
    for (const p of this.longHairParts) {
      if (p.mesh.geometry && !seenGeo.has(p.mesh.geometry)) {
        seenGeo.add(p.mesh.geometry);
        p.mesh.geometry.dispose();
      }
      p.mesh.removeFromParent();
    }
    this.orbGeometry = null;
    for (const m of [
      this.auraRimMaterial,
      this.auraCoreMaterial,
      this.crackleMaterial,
      this.longHairMaterial,
      this.wingMaterial,
      this.orbMaterial,
      this.avatarMaterial,
      this.standMaterial,
    ]) {
      m.dispose();
    }
    this.group.removeFromParent();
  }
}

const EMPTY_TAGS: readonly string[] = [];
