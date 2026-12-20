import {
  ACESFilmicToneMapping,
  DirectionalLight,
  HemisphereLight,
  PerspectiveCamera,
  Scene,
  SRGBColorSpace,
  Vector3,
  WebGLRenderer,
} from 'three';
import { FighterRig } from './src/fighters/Rig';
import { BASE_POSE, poseToQuaternions } from './src/animation/Pose';
import { RYUJIN } from './src/fighters/Ryujin';
import { SHIRO } from './src/fighters/Shiro';
import { DRAGONBALL_ROSTER } from './src/fighters/roster/universes/dragonball';
import { ONEPIECE_ROSTER } from './src/fighters/roster/universes/onepiece';
import { NARUTO_ROSTER } from './src/fighters/roster/universes/naruto';
import { JOJO_ROSTER } from './src/fighters/roster/universes/jojo';
import { BLEACH_ROSTER } from './src/fighters/roster/universes/bleach';

const specs = [...DRAGONBALL_ROSTER, ...ONEPIECE_ROSTER, ...NARUTO_ROSTER, ...JOJO_ROSTER, ...BLEACH_ROSTER];
const synthetic = [
  {
    ...RYUJIN.style,
    id: 'synthOrb',
    hairType: 'ponytail',
    outfit: 'pirate',
    weapon: 'staff',
    traits: ['orbs', 'halo', 'vest'],
    scale: 1.02,
    bulk: 1.06,
  },
  {
    ...RYUJIN.style,
    id: 'synthGear',
    hairType: 'upright',
    outfit: 'captain',
    weapon: 'gunbai',
    traits: ['mask', 'glasses', 'chain', 'shoulderArmor', 'captainHaori', 'schoolJacket', 'scarf', 'tail'],
    scale: 1.04,
    bulk: 1.12,
  },
  {
    ...RYUJIN.style,
    id: 'synthHat',
    hairType: 'long',
    outfit: 'school',
    weapon: 'threeSwords',
    traits: ['strawHat', 'headband', 'cape', 'akatsuki', 'schoolJacket', 'tail'],
    scale: 0.98,
    bulk: 0.96,
  },
];
const styles = [...specs.map((s) => s.style), RYUJIN.style, SHIRO.style, ...synthetic];

const params = new URLSearchParams(location.search);
const only = params.get('only');
const mode = params.get('mode') ?? 'sheet';
const yaw = Number(params.get('yaw') ?? (mode === 'sheet' ? '0' : '-0.35'));

const W = 1500;
const H = 1250;
const canvas = document.getElementById('sheet') as HTMLCanvasElement;
canvas.width = W;
canvas.height = H;
const renderer = new WebGLRenderer({ canvas, antialias: true, preserveDrawingBuffer: true });
renderer.outputColorSpace = SRGBColorSpace;
renderer.toneMapping = ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.1;
renderer.setPixelRatio(1);
renderer.setSize(W, H, false);
renderer.autoClear = false;

const scene = new Scene();
const camera = new PerspectiveCamera(35, 1, 0.05, 60);
camera.position.set(0, 1.25, 4.6);
camera.lookAt(0, 1.03, 0);

scene.add(new HemisphereLight('#cfd7ff', '#2a2030', 2.4));
const key = new DirectionalLight('#fff0d8', 3.2);
key.position.set(2.5, 4, 5);
scene.add(key);
const rim = new DirectionalLight('#8fb4ff', 2.2);
rim.position.set(-3, 2.5, -4);
scene.add(rim);
const fill = new DirectionalLight('#ff9d6b', 1.1);
fill.position.set(-3, 1, 3);
scene.add(fill);

const rigs = styles.map((style) => {
  const rig = new FighterRig(style);
  rig.root.visible = false;
  scene.add(rig.root);
  return rig;
});

const basePose = poseToQuaternions(BASE_POSE);
for (const rig of rigs) {
  for (const [name, bone] of rig.bones) bone.quaternion.copy(basePose[name]);
  rig.skeletonRoot.updateMatrixWorld(true);
}

const labels = document.getElementById('labels')!;
if (mode === 'sheet') {
  for (const style of styles) {
    const label = document.createElement('div');
    label.textContent = `${style.id}\n${style.hairType}/${style.outfit}/${style.weapon ?? 'none'}`;
    labels.appendChild(label);
  }
}

const tmp = new Vector3();
function frameRig(rig: FighterRig): void {
  rig.root.visible = true;
  rig.root.rotation.y = yaw;
  rig.update(1 / 60, 0.5, false, 1000);
  rig.root.updateMatrixWorld(true);
  if (mode === 'head') {
    const head = rig.bones.get('head')!.getWorldPosition(tmp);
    camera.fov = 30;
    camera.position.set(head.x, head.y + 0.02, head.z + 1.05);
    camera.lookAt(head.x, head.y + 0.005, head.z);
  } else if (mode === 'body') {
    camera.fov = 30;
    camera.position.set(0, 1.15, 2.75);
    camera.lookAt(0, 1.02, 0);
  } else if (mode === 'weapon') {
    const hand = rig.bones.get('handR')!.getWorldPosition(tmp);
    camera.fov = 32;
    camera.position.set(hand.x + 0.15, hand.y + 0.15, hand.z + 1.45);
    camera.lookAt(hand.x, hand.y + 0.05, hand.z);
  } else {
    camera.fov = 35;
    camera.position.set(0, 1.25, 4.6);
    camera.lookAt(0, 1.03, 0);
  }
  camera.updateProjectionMatrix();
}

function renderOne(rig: FighterRig): void {
  renderer.setViewport(0, 0, W, H);
  renderer.setScissor(0, 0, W, H);
  renderer.setScissorTest(true);
  renderer.setClearColor('#171522', 1);
  renderer.clear(true, true, true);
  frameRig(rig);
  renderer.render(scene, camera);
  renderer.setScissorTest(false);
}

if (only) {
  const rig = rigs[styles.findIndex((s) => s.id === only)];
  renderOne(rig);
} else {
  const cellW = 250;
  const cellH = 250;
  const cols = 6;
  for (let i = 0; i < rigs.length; i++) {
    const col = i % cols;
    const row = Math.floor(i / cols);
    const x = col * cellW;
    const y = H - (row + 1) * cellH;
    renderer.setViewport(x, y, cellW, cellH);
    renderer.setScissor(x, y, cellW, cellH);
    renderer.setScissorTest(true);
    renderer.setClearColor('#171522', 1);
    renderer.clear(true, true, true);
    frameRig(rigs[i]);
    renderer.render(scene, camera);
    rigs[i].root.visible = false;
  }
  renderer.setScissorTest(false);
}

(window as unknown as { __ready: boolean }).__ready = true;
