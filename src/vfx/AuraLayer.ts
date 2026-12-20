import {
  AdditiveBlending,
  Color,
  DoubleSide,
  Group,
  Mesh,
  PlaneGeometry,
  ShaderMaterial,
} from 'three';
import { AURA_FRAGMENT, AURA_VERTEX } from './shaders';

/**
 * Two crossed flame planes per fighter. A cylinder looked like a cardboard tube
 * at fighting-game distance; crossed planes read as a painted anime flame from
 * the side and still hold up when the showcase camera orbits.
 *
 * Intensity is driven by meter, charge, transformation and ultimate state in
 * VFXManager.
 *
 * Forms temporarily repaint the bound aura (`setForm`) with the blueprint's
 * aura/aura2 colours and an optional shader mode override. `clearForm` restores
 * exactly the colours/mode recorded by `bind`, so the base aura always comes
 * back when a form expires. Wing shells are two extra planes per fighter that
 * only exist while a wing-tagged form is active; everything is allocated once
 * here and pooled for both sides.
 */
export class AuraLayer {
  private readonly geometry: PlaneGeometry;
  private readonly groups: Group[] = [];
  private readonly materials: ShaderMaterial[] = [];
  private readonly baseColors: Color[] = [];
  private readonly baseModes: number[] = [];
  private readonly wingGroups: Group[] = [];
  private readonly wingMaterials: ShaderMaterial[] = [];

  constructor(root: Group) {
    this.geometry = new PlaneGeometry(1.55, 2.2);
    this.geometry.translate(0, 1.1, 0);

    for (let i = 0; i < 2; i++) {
      const group = new Group();
      group.name = `vfx-aura-${i}`;
      group.visible = false;
      for (let plane = 0; plane < 2; plane++) {
        const material = new ShaderMaterial({
          uniforms: {
            uTime: { value: 0 },
            uIntensity: { value: 0 },
            uMode: { value: 0 },
            uColor: { value: new Color('#ffd34d') },
          },
          vertexShader: AURA_VERTEX,
          fragmentShader: AURA_FRAGMENT,
          transparent: true,
          depthWrite: false,
          depthTest: true,
          blending: AdditiveBlending,
          side: DoubleSide,
          toneMapped: false,
        });
        material.name = `vfx-aura-${i}-${plane}`;
        const mesh = new Mesh(this.geometry, material);
        mesh.name = `vfx-aura-plane-${i}-${plane}`;
        mesh.frustumCulled = false;
        mesh.renderOrder = 1;
        if (plane === 1) mesh.rotation.y = Math.PI / 2;
        group.add(mesh);
        this.materials.push(material);
        this.baseColors.push(new Color('#ffd34d'));
        this.baseModes.push(0);
      }
      root.add(group);
      this.groups.push(group);

      // Wing shells for wing-tagged forms. The fragment shader paints one
      // feather fan on the +x half of the quad; the second mesh is mirrored
      // with scale.x = -1, so two planes give a symmetric wing pair.
      const wings = new Group();
      wings.name = `vfx-form-wings-${i}`;
      wings.visible = false;
      for (let w = 0; w < 2; w++) {
        const material = new ShaderMaterial({
          uniforms: {
            uTime: { value: 0 },
            uIntensity: { value: 0 },
            uMode: { value: 3 },
            uColor: { value: new Color('#ffd34d') },
          },
          vertexShader: AURA_VERTEX,
          fragmentShader: AURA_FRAGMENT,
          transparent: true,
          depthWrite: false,
          depthTest: true,
          blending: AdditiveBlending,
          side: DoubleSide,
          toneMapped: false,
        });
        material.name = `vfx-form-wing-${i}-${w}`;
        const mesh = new Mesh(this.geometry, material);
        mesh.name = `vfx-form-wing-mesh-${i}-${w}`;
        mesh.frustumCulled = false;
        mesh.renderOrder = 3;
        mesh.position.set(0, 0.45, 0);
        mesh.scale.set(1.05, 1, 1);
        if (w === 1) {
          mesh.scale.x = -1.05;
          mesh.rotation.y = 0.32;
        } else {
          mesh.rotation.y = -0.32;
        }
        wings.add(mesh);
        this.wingMaterials.push(material);
      }
      root.add(wings);
      this.wingGroups.push(wings);
    }
  }

  bind(index: number, color: Color, mode: number, styleScale: number): void {
    const group = this.groups[index];
    if (!group) return;
    group.scale.setScalar(styleScale);
    this.wingGroups[index]?.scale.setScalar(styleScale);
    for (let plane = 0; plane < 2; plane++) {
      const material = this.materials[index * 2 + plane];
      if (!material) continue;
      (material.uniforms.uColor.value as Color).copy(color);
      material.uniforms.uMode.value = mode;
      // Remember the fighter's own aura so clearForm() can restore it.
      this.baseColors[index * 2 + plane].copy(color);
      this.baseModes[index * 2 + plane] = mode;
    }
  }

  /** Repaint the bound aura with form colours. mode < 0 keeps the base mode. */
  setForm(index: number, color: Color, color2: Color | null, mode: number): void {
    for (let plane = 0; plane < 2; plane++) {
      const material = this.materials[index * 2 + plane];
      if (!material) continue;
      (material.uniforms.uColor.value as Color).copy(plane === 1 && color2 ? color2 : color);
      if (mode >= 0) material.uniforms.uMode.value = mode;
    }
  }

  /** Restore the aura recorded by bind() and drop any form extras. */
  clearForm(index: number): void {
    for (let plane = 0; plane < 2; plane++) {
      const material = this.materials[index * 2 + plane];
      if (!material) continue;
      (material.uniforms.uColor.value as Color).copy(this.baseColors[index * 2 + plane]);
      material.uniforms.uMode.value = this.baseModes[index * 2 + plane];
    }
    this.hideWings(index);
  }

  setWingColor(index: number, color: Color, color2: Color): void {
    for (let w = 0; w < 2; w++) {
      const material = this.wingMaterials[index * 2 + w];
      if (!material) continue;
      (material.uniforms.uColor.value as Color).copy(w === 1 ? color2 : color);
    }
  }

  updateWings(
    index: number,
    x: number,
    y: number,
    z: number,
    facing: number,
    intensity: number,
    time: number,
  ): void {
    const group = this.wingGroups[index];
    if (!group) return;
    const visible = intensity > 0.2;
    group.visible = visible;
    if (!visible) return;
    // Trail slightly behind the torso so the shells read as back wings.
    group.position.set(x - facing * 0.12, y - 0.02, z - 0.05);
    // Slow breathing sway; per-side phase keeps two fighters out of sync.
    group.rotation.y = Math.sin(time * 2.3 + index * 1.9) * 0.07;
    group.rotation.z = Math.sin(time * 3.0 + index * 1.3) * 0.05;
    const wingIntensity = Math.min(1.2, intensity * 0.8);
    for (let w = 0; w < 2; w++) {
      const material = this.wingMaterials[index * 2 + w];
      if (!material) continue;
      material.uniforms.uTime.value = time;
      material.uniforms.uIntensity.value = wingIntensity;
    }
  }

  hideWings(index: number): void {
    const group = this.wingGroups[index];
    if (group) group.visible = false;
  }

  update(index: number, x: number, y: number, z: number, intensity: number, time: number, dt: number): void {
    const group = this.groups[index];
    if (!group) return;
    const visible = intensity > 0.055;
    group.visible = visible;
    if (!visible) return;
    group.position.set(x, y - 0.02, z - 0.04);
    // Wrap so the slow spin cannot drift in float precision over long sessions.
    group.rotation.y = (group.rotation.y + dt * 0.08) % (Math.PI * 2);
    for (let plane = 0; plane < 2; plane++) {
      const material = this.materials[index * 2 + plane];
      if (!material) continue;
      material.uniforms.uTime.value = time;
      material.uniforms.uIntensity.value = Math.min(1.5, intensity);
    }
  }

  hide(index: number): void {
    const group = this.groups[index];
    if (group) group.visible = false;
  }

  dispose(): void {
    for (const group of this.groups) group.removeFromParent();
    for (const group of this.wingGroups) group.removeFromParent();
    for (const material of this.materials) material.dispose();
    for (const material of this.wingMaterials) material.dispose();
    this.geometry.dispose();
  }
}
