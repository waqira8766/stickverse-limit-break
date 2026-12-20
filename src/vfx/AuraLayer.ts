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
 */
export class AuraLayer {
  private readonly geometry: PlaneGeometry;
  private readonly groups: Group[] = [];
  private readonly materials: ShaderMaterial[] = [];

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
      }
      root.add(group);
      this.groups.push(group);
    }
  }

  bind(index: number, color: Color, mode: number, styleScale: number): void {
    const group = this.groups[index];
    if (!group) return;
    group.scale.setScalar(styleScale);
    for (let plane = 0; plane < 2; plane++) {
      const material = this.materials[index * 2 + plane];
      if (!material) continue;
      (material.uniforms.uColor.value as Color).copy(color);
      material.uniforms.uMode.value = mode;
    }
  }

  update(index: number, x: number, y: number, z: number, intensity: number, time: number, dt: number): void {
    const group = this.groups[index];
    if (!group) return;
    const visible = intensity > 0.055;
    group.visible = visible;
    if (!visible) return;
    group.position.set(x, y - 0.02, z - 0.04);
    group.rotation.y += dt * 0.08;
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
    for (const material of this.materials) material.dispose();
    this.geometry.dispose();
  }
}
