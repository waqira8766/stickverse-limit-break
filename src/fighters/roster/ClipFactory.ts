import { makeClip } from '../../animation/Clips';
import type { CompiledClip } from '../../animation/Pose';
import type { PartialPose, PoseKey } from '../../animation/types';
import type { AttackWindow, MoveDef } from '../../combat/MoveTypes';
import type { FighterSpec, MotionTag, SpecialKind } from './Shared';
import {
  airDownFrame,
  airUpFrame,
  awakenFrame,
  blockFrame,
  buildStrikePoses,
  chargePose,
  crouchPose,
  dashFrame,
  divePose,
  finisherPoses,
  guardPose,
  hashString,
  hitHeavyPose,
  hitLightPose,
  idleFrame,
  introFrame,
  landFrame,
  launchedFrame,
  leapPose,
  mergePose,
  mirrorPose,
  motionForSpecial,
  pulsePose,
  resonancePose,
  runFrame,
  spectralPose,
  stanceFor,
  vanishPose,
  walkFrame,
  winFrame,
  type MotionProfile,
  type PoseFrame,
  type StrikePoses,
} from './PoseLibrary';

/**
 * Compiles every clip a roster fighter needs.
 *
 * Timing policy:
 * - Normal/special contact keys sit exactly on the first active tick of the
 *   first hit window. Multi-hit specials key each hit and alternate arms.
 * - Every strike has a windup at least two ticks before contact and a
 *   follow-through/recovery key after the final active frame.
 * - Common locomotion is sampled from the fighter-specific pose library, so
 *   even shared clip ids have different silhouettes, bounce, cloth lag and
 *   duration per fighter.
 */

const COMMON_CLIP_IDS = [
  'idle',
  'walk',
  'run',
  'crouch',
  'block',
  'dash',
  'charge',
  'airUp',
  'airDown',
  'hitLight',
  'hitHeavy',
  'launched',
  'land',
  'intro',
  'win',
  'awaken',
] as const;

export const ROSTER_COMMON_CLIP_IDS: readonly string[] = COMMON_CLIP_IDS;

interface Beat {
  tick: number;
  pose: PartialPose;
  ease?: PoseKey['ease'];
  rootY?: number;
}

function clampTick(tick: number, duration: number): number {
  return Math.max(0, Math.min(duration, Math.round(tick)));
}

/** Build a clip from authored beats, deduplicating same-tick keys. */
export function authoredClip(id: string, duration: number, beats: readonly Beat[], loop = false): CompiledClip {
  const length = Math.max(1, Math.round(duration));
  const sorted = [...beats].sort((a, b) => a.tick - b.tick);
  const map = new Map<number, PoseKey>();
  for (const beat of sorted) {
    const tick = clampTick(beat.tick, length);
    map.set(tick, {
      tick,
      pose: beat.pose,
      ease: beat.ease ?? 'smooth',
      rootY: beat.rootY ?? 0,
    });
  }
  if (!map.has(0)) {
    const first = map.get(Math.min(...map.keys()));
    map.set(0, {
      tick: 0,
      pose: first?.pose ?? {},
      ease: 'smooth',
      rootY: first?.rootY ?? 0,
    });
  }
  if (!map.has(length)) {
    const lastTick = Math.max(...map.keys());
    const last = map.get(lastTick)!;
    map.set(length, {
      tick: length,
      pose: last.pose,
      ease: 'smooth',
      rootY: last.rootY,
    });
  }
  return makeClip(id, length, [...map.values()].sort((a, b) => a.tick - b.tick), loop);
}

function frameBeat(tick: number, frame: PoseFrame, ease: PoseKey['ease'] = 'smooth'): Beat {
  return { tick, pose: frame.pose, ease, rootY: frame.rootY };
}

/* -------------------------------------------------------------------------- */
/* Common states                                                              */
/* -------------------------------------------------------------------------- */

function commonLength(profile: MotionProfile, state: string, base: number, spread: number): number {
  return base + (hashString(`${profile.id}:${state}:length`) % (spread + 1));
}

export function buildRosterCommonClips(profile: MotionProfile): Map<string, CompiledClip> {
  const clips = new Map<string, CompiledClip>();
  const idleLength = profile.idleTicks;
  const idleKeys: Beat[] = [];
  for (let i = 0; i <= 4; i++) idleKeys.push(frameBeat((idleLength * i) / 4, idleFrame(profile, i / 4)));
  clips.set('idle', authoredClip('idle', idleLength, idleKeys, true));

  const walkLength = commonLength(profile, 'walk', 36, 6);
  const walkKeys: Beat[] = [];
  for (let i = 0; i <= 4; i++) walkKeys.push(frameBeat((walkLength * i) / 4, walkFrame(profile, i / 4)));
  clips.set('walk', authoredClip('walk', walkLength, walkKeys, true));

  const runLength = commonLength(profile, 'run', 22, 4);
  const runKeys: Beat[] = [];
  for (let i = 0; i <= 4; i++) runKeys.push(frameBeat((runLength * i) / 4, runFrame(profile, i / 4)));
  clips.set('run', authoredClip('run', runLength, runKeys, true));

  const crouchBase = -0.28 + profile.stanceDrop * 0.6 - (profile.bulk - 1) * 0.03;
  clips.set(
    'crouch',
    authoredClip('crouch', 60, [
      { tick: 0, pose: crouchPose(profile, 0), rootY: crouchBase, ease: 'smooth' },
      { tick: 20, pose: crouchPose(profile, 0.33), rootY: crouchBase + 0.015, ease: 'smooth' },
      { tick: 40, pose: crouchPose(profile, 0.66), rootY: crouchBase + 0.006, ease: 'smooth' },
      { tick: 60, pose: crouchPose(profile, 1), rootY: crouchBase, ease: 'smooth' },
    ], true),
  );

  const blockKeys: Beat[] = [];
  for (let i = 0; i <= 3; i++) {
    const frame = blockFrame(profile, i / 3);
    blockKeys.push(frameBeat((36 * i) / 3, { ...frame, rootY: frame.rootY + profile.stanceDrop * 0.4 }, 'smooth'));
  }
  clips.set('block', authoredClip('block', 36, blockKeys, true));

  clips.set(
    'dash',
    authoredClip('dash', 12, [
      frameBeat(0, dashFrame(profile, 0), 'out'),
      frameBeat(4, dashFrame(profile, 0.33), 'smooth'),
      frameBeat(8, dashFrame(profile, 0.66), 'smooth'),
      frameBeat(12, dashFrame(profile, 1), 'smooth'),
    ], true),
  );

  const chargeBase = -0.14 + profile.stanceDrop * 0.8;
  clips.set(
    'charge',
    authoredClip('charge', 60, [
      { tick: 0, pose: chargePose(profile, 0), rootY: chargeBase, ease: 'smooth' },
      { tick: 15, pose: chargePose(profile, 0.28), rootY: chargeBase - 0.08, ease: 'smooth' },
      { tick: 30, pose: chargePose(profile, 0.55), rootY: chargeBase - 0.05, ease: 'smooth' },
      { tick: 45, pose: chargePose(profile, 0.8), rootY: chargeBase - 0.09, ease: 'smooth' },
      { tick: 60, pose: chargePose(profile, 0), rootY: chargeBase, ease: 'smooth' },
    ], true),
  );

  clips.set(
    'airUp',
    authoredClip('airUp', 30, [
      frameBeat(0, airUpFrame(profile, 0)),
      frameBeat(10, airUpFrame(profile, 0.33), 'smooth'),
      frameBeat(20, airUpFrame(profile, 0.66), 'smooth'),
      frameBeat(30, airUpFrame(profile, 1), 'smooth'),
    ], true),
  );

  clips.set(
    'airDown',
    authoredClip('airDown', 30, [
      frameBeat(0, airDownFrame(profile, 0)),
      frameBeat(10, airDownFrame(profile, 0.33), 'smooth'),
      frameBeat(20, airDownFrame(profile, 0.66), 'smooth'),
      frameBeat(30, airDownFrame(profile, 1), 'smooth'),
    ], true),
  );

  const hitLightLength = commonLength(profile, 'hitLight', 17, 3);
  clips.set(
    'hitLight',
    authoredClip('hitLight', hitLightLength, [
      { tick: 0, pose: hitLightPose(profile, 1, 'impact'), rootY: -0.015, ease: 'out' },
      { tick: Math.round(hitLightLength * 0.35), pose: hitLightPose(profile, 0.4, 'settle'), rootY: -0.005, ease: 'smooth' },
      { tick: hitLightLength, pose: hitLightPose(profile, 0, 'end'), rootY: 0, ease: 'smooth' },
    ]),
  );

  const hitHeavyLength = commonLength(profile, 'hitHeavy', 27, 5);
  clips.set(
    'hitHeavy',
    authoredClip('hitHeavy', hitHeavyLength, [
      { tick: 0, pose: hitHeavyPose(profile, 1, 'impact'), rootY: -0.04, ease: 'out' },
      { tick: Math.round(hitHeavyLength * 0.33), pose: hitHeavyPose(profile, 0.55, 'settle'), rootY: -0.015, ease: 'smooth' },
      { tick: hitHeavyLength, pose: hitHeavyPose(profile, 0, 'end'), rootY: 0, ease: 'smooth' },
    ]),
  );

  clips.set(
    'launched',
    authoredClip('launched', 40, [
      frameBeat(0, launchedFrame(profile, 0), 'out'),
      frameBeat(14, launchedFrame(profile, 0.35), 'smooth'),
      frameBeat(27, launchedFrame(profile, 0.68), 'smooth'),
      frameBeat(40, launchedFrame(profile, 1), 'smooth'),
    ], true),
  );

  clips.set(
    'land',
    authoredClip('land', 12, [
      frameBeat(0, landFrame(profile, 0), 'out'),
      frameBeat(5, landFrame(profile, 0.5), 'smooth'),
      frameBeat(12, landFrame(profile, 1), 'smooth'),
    ]),
  );

  const introLength = commonLength(profile, 'intro', 100, 12);
  clips.set(
    'intro',
    authoredClip('intro', introLength, [
      frameBeat(0, introFrame(profile, 0)),
      frameBeat(introLength * 0.3, introFrame(profile, 0.3), 'out'),
      frameBeat(introLength * 0.62, introFrame(profile, 0.62), 'smooth'),
      frameBeat(introLength * 0.82, introFrame(profile, 0.82), 'smooth'),
      frameBeat(introLength, introFrame(profile, 1), 'smooth'),
    ]),
  );

  clips.set(
    'win',
    authoredClip('win', 120, [
      frameBeat(0, winFrame(profile, 0)),
      frameBeat(30, winFrame(profile, 0.25), 'out'),
      frameBeat(60, winFrame(profile, 0.5), 'smooth'),
      frameBeat(90, winFrame(profile, 0.75), 'smooth'),
      frameBeat(120, winFrame(profile, 1), 'smooth'),
    ], true),
  );

  clips.set(
    'awaken',
    authoredClip('awaken', 64, [
      frameBeat(0, awakenFrame(profile, 0), 'out'),
      frameBeat(18, awakenFrame(profile, 0.28), 'smooth'),
      frameBeat(32, awakenFrame(profile, 0.5), 'out'),
      frameBeat(46, awakenFrame(profile, 0.72), 'smooth'),
      frameBeat(58, awakenFrame(profile, 0.9), 'smooth'),
      frameBeat(64, awakenFrame(profile, 1), 'smooth'),
    ]),
  );

  return clips;
}

/* -------------------------------------------------------------------------- */
/* Move clips                                                                 */
/* -------------------------------------------------------------------------- */

function anticipationTicks(firstStart: number): number {
  return Math.max(2, Math.min(firstStart - 1, Math.round(2 + firstStart * 0.42)));
}

/**
 * Single/multi-hit move clip. Each hit gets a contact key exactly on its start
 * tick and a short hold on the active window. Odd hits mirror the pose, which
 * makes rushes and barrages read as alternating limbs without extra assets.
 */
export function buildMoveClip(id: string, move: MoveDef, poses: StrikePoses, seed: string, air = false): CompiledClip {
  const duration = Math.max(1, move.duration);
  const hits = move.hits.length > 0 ? move.hits : [emptyHit(duration)];
  const first = hits[0];
  const last = hits[hits.length - 1];
  const beats: Beat[] = [{ tick: 0, pose: poses.stance, ease: 'smooth', rootY: 0 }];
  const windTick = Math.max(1, first.start - anticipationTicks(first.start));
  beats.push({ tick: windTick, pose: poses.windup, ease: 'out', rootY: poses.windupRoot });

  hits.forEach((hit, index) => {
    const contact = index % 2 === 1 ? mirrorPose(poses.contact) : poses.contact;
    const root = poses.contactRoot + jitterRoot(seed, `contact:${index}`, 0.012);
    beats.push({ tick: hit.start, pose: contact, ease: 'snap', rootY: root });
    const hold = Math.min(duration - 1, Math.max(hit.start, hit.end));
    if (hold > hit.start) beats.push({ tick: hold, pose: contact, ease: 'smooth', rootY: root });
  });

  const followTick = Math.min(duration - 1, Math.max(last.end + 3, Math.round(last.end + (duration - last.end) * 0.38)));
  if (followTick > last.end) {
    beats.push({
      tick: followTick,
      pose: poses.follow,
      ease: 'out',
      rootY: poses.followRoot + (air ? 0.01 : 0),
    });
  }
  beats.push({ tick: duration, pose: poses.end, ease: 'smooth', rootY: poses.endRoot });
  return authoredClip(id, duration, beats);
}

function emptyHit(duration: number): AttackWindow {
  return {
    id: 'empty',
    start: Math.max(1, Math.min(2, duration - 1)),
    end: Math.max(1, Math.min(3, duration - 1)),
    offset: [0.4, 1.2, 0],
    radius: 0.2,
    damage: 1,
    hitLevel: 'mid',
    hitstun: 1,
    blockstun: 1,
    hitstop: 1,
    knockback: [0, 0, 0],
    launch: false,
    impact: 'fist',
  };
}

function jitterRoot(seed: string, salt: string, amount: number): number {
  const h = hashString(`${seed}:${salt}`);
  return ((h % 2001) / 1000 - 1) * amount;
}

function specialExtraBeats(
  kind: SpecialKind,
  move: MoveDef,
  profile: MotionProfile,
  poses: StrikePoses,
  seed: string,
): Beat[] {
  const first = move.hits[0];
  const duration = move.duration;
  const beats: Beat[] = [];
  if (!first) return beats;
  const impact = first.start;

  switch (kind) {
    case 'slam': {
      if (impact > 14) {
        beats.push({ tick: 5, pose: crouchPose(profile, 0.2), ease: 'out', rootY: -0.16 });
        beats.push({ tick: Math.round(impact * 0.42), pose: leapPose(profile, seed), ease: 'out', rootY: 0.38 });
        beats.push({ tick: Math.round(impact * 0.72), pose: divePose(profile, seed), ease: 'in', rootY: 0.5 });
      }
      break;
    }
    case 'meteor': {
      if (impact > 14) {
        beats.push({ tick: 4, pose: leapPose(profile, seed), ease: 'out', rootY: 0.32 });
        beats.push({ tick: Math.round(impact * 0.5), pose: leapPose(profile, `${seed}:hang`), ease: 'smooth', rootY: 0.55 });
        beats.push({ tick: Math.max(6, impact - 6), pose: divePose(profile, seed), ease: 'in', rootY: 0.22 });
      }
      break;
    }
    case 'teleport': {
      beats.push({ tick: 3, pose: vanishPose(profile, seed), ease: 'snap', rootY: -0.06 });
      const hold = Math.max(5, impact - 5);
      beats.push({ tick: hold, pose: vanishPose(profile, `${seed}:hold`), ease: 'smooth', rootY: -0.03 });
      break;
    }
    case 'counter': {
      beats.push({ tick: 2, pose: guardPose(profile), ease: 'snap', rootY: -0.12 });
      beats.push({ tick: Math.max(4, impact - 4), pose: guardPose(profile), ease: 'smooth', rootY: -0.1 });
      break;
    }
    case 'buff': {
      beats.push({ tick: Math.max(4, Math.round(impact * 0.4)), pose: chargePose(profile, 0.75), ease: 'out', rootY: -0.2 });
      beats.push({ tick: Math.max(6, impact - 4), pose: resonancePose(profile, 0.5, seed), ease: 'smooth', rootY: -0.08 });
      break;
    }
    case 'stand': {
      beats.push({ tick: Math.max(4, Math.round(impact * 0.35)), pose: spectralPose(profile, seed), ease: 'out', rootY: -0.04 });
      break;
    }
    case 'beam':
    case 'bomb': {
      beats.push({ tick: Math.max(8, Math.round(impact * 0.55)), pose: chargePose(profile, 0.8), ease: 'out', rootY: -0.14 });
      break;
    }
    case 'clone': {
      beats.push({ tick: Math.max(7, Math.round(impact * 0.45)), pose: vanishPose(profile, seed), ease: 'out', rootY: -0.05 });
      break;
    }
    default:
      break;
  }
  if (kind === 'rush' || kind === 'barrage' || kind === 'stand') {
    beats.push({ tick: Math.max(6, impact - 6), pose: crouchPose(profile, 0.25), ease: 'out', rootY: -0.08 });
  }
  if (duration <= impact + 2) beats.length = 0;
  return beats;
}

export function buildSpecialClip(
  id: string,
  move: MoveDef,
  kind: SpecialKind,
  profile: MotionProfile,
  seed: string,
): CompiledClip {
  const motion: MotionTag = motionForSpecial(kind);
  const poses = buildStrikePoses(profile, motion, seed, {
    heavy: kind === 'slam' || kind === 'meteor' || kind === 'bomb' || kind === 'rush' || kind === 'stand',
  });
  const finisher = finisherPoses(profile, seed);
  const hits = move.hits.length > 0 ? move.hits : [emptyHit(move.duration)];
  const first = hits[0];
  const last = hits[hits.length - 1];
  const beats: Beat[] = [{ tick: 0, pose: poses.stance, ease: 'smooth', rootY: 0 }];

  const extras = specialExtraBeats(kind, move, profile, poses, seed);
  const firstExtra = extras.length > 0 ? Math.min(...extras.map((beat) => beat.tick)) : Number.POSITIVE_INFINITY;
  const windTick = Math.max(1, Math.min(firstExtra - 1, first.start - anticipationTicks(first.start)));
  beats.push({ tick: windTick, pose: poses.windup, ease: 'out', rootY: poses.windupRoot });
  beats.push(...extras);

  const finisherKinds = kind === 'rush' || kind === 'barrage' || kind === 'stand' || kind === 'grab';
  hits.forEach((hit, index) => {
    const isFinisher = finisherKinds && hits.length > 1 && index === hits.length - 1;
    const basePose = isFinisher ? finisher.contact : index % 2 === 1 ? mirrorPose(poses.contact) : poses.contact;
    const root = isFinisher ? finisher.contactRoot : poses.contactRoot + jitterRoot(seed, `special-contact:${index}`, 0.015);
    beats.push({ tick: hit.start, pose: basePose, ease: 'snap', rootY: root });
    const holdTick = Math.min(move.duration - 1, Math.max(hit.start + 1, hit.end));
    if (holdTick > hit.start && holdTick < move.duration) {
      beats.push({ tick: holdTick, pose: basePose, ease: 'smooth', rootY: root });
    }
  });

  const followPose = finisherKinds && hits.length > 1 ? finisher.follow : poses.follow;
  const followRoot = finisherKinds && hits.length > 1 ? finisher.followRoot : poses.followRoot;
  const followTick = Math.min(move.duration - 1, Math.max(last.end + 3, Math.round(last.end + (move.duration - last.end) * 0.4)));
  if (followTick > last.end) {
    beats.push({ tick: followTick, pose: followPose, ease: 'out', rootY: followRoot });
  }
  beats.push({ tick: move.duration, pose: poses.end, ease: 'smooth', rootY: poses.endRoot });
  return authoredClip(id, move.duration, beats);
}

/* -------------------------------------------------------------------------- */
/* Ultimate clips                                                             */
/* -------------------------------------------------------------------------- */

function ultimateSeed(spec: FighterSpec): string {
  return `${spec.id}:ultimate:${spec.ultimate.kind}:${spec.ultimate.element}`;
}

function buildUltCharge(spec: FighterSpec, profile: MotionProfile): CompiledClip {
  const length = 92 + (hashString(`${spec.id}:ult-charge`) % 21);
  const seed = ultimateSeed(spec);
  const standFlourish = profile.archetype === 'stand' || spec.ultimate.kind === 'stand';
  const beats: Beat[] = [
    { tick: 0, pose: stanceFor(profile, 0, 'ult-charge'), ease: 'smooth', rootY: 0 },
    { tick: Math.round(length * 0.16), pose: chargePose(profile, 0.2), ease: 'out', rootY: -0.1 },
    { tick: Math.round(length * 0.38), pose: chargePose(profile, 0.55), ease: 'smooth', rootY: -0.22 },
    { tick: Math.round(length * 0.58), pose: chargePose(profile, 0.9), ease: 'smooth', rootY: -0.18 },
  ];
  if (standFlourish) {
    beats.push({ tick: Math.round(length * 0.78), pose: spectralPose(profile, seed), ease: 'out', rootY: 0.02 });
  } else {
    beats.push({ tick: Math.round(length * 0.78), pose: resonancePose(profile, 0.5, seed), ease: 'out', rootY: 0.03 });
  }
  beats.push({ tick: length, pose: chargePose(profile, 1), ease: 'smooth', rootY: -0.02 });
  return authoredClip(`${spec.id}_ult_charge`, length, beats);
}

function buildUltBarrage(spec: FighterSpec, profile: MotionProfile): CompiledClip {
  const length = 128 + (hashString(`${spec.id}:ult-barrage`) % 31);
  const seed = ultimateSeed(spec);
  const poses = buildStrikePoses(profile, profile.weapon ? 'greatSlash' : 'barrage', `${seed}:barrage`, { heavy: true });
  const finisher = finisherPoses(profile, `${seed}:barrage-finisher`);
  const beats: Beat[] = [{ tick: 0, pose: guardPose(profile), ease: 'snap', rootY: -0.05 }];
  const contacts = 7 + (hashString(`${spec.id}:ult-hits`) % 3);
  const spacing = Math.max(9, Math.floor((length - 32) / contacts));
  for (let i = 0; i < contacts; i++) {
    const tick = 6 + i * spacing;
    const pose = i % 2 === 1 ? mirrorPose(poses.contact) : poses.contact;
    beats.push({ tick, pose, ease: 'snap', rootY: poses.contactRoot + (i % 2 === 0 ? 0.01 : -0.01) });
  }
  const finisherTick = Math.min(length - 8, 6 + contacts * spacing + 4);
  beats.push({ tick: finisherTick, pose: finisher.contact, ease: 'snap', rootY: finisher.contactRoot });
  const followTick = Math.min(length - 2, Math.max(finisherTick + 4, length - 24));
  beats.push({ tick: followTick, pose: finisher.follow, ease: 'out', rootY: finisher.followRoot });
  beats.push({ tick: length, pose: poses.end, ease: 'smooth', rootY: 0 });
  return authoredClip(`${spec.id}_ult_barrage`, length, beats);
}

function ultimateContactPose(spec: FighterSpec, profile: MotionProfile, seed: string): { pose: PartialPose; root: number; follow: PartialPose } {
  if (spec.ultimate.kind === 'meteor') {
    return { pose: divePose(profile, `${seed}:dive`), root: -0.12, follow: pulsePose(profile, `${seed}:pulse`) };
  }
  if (spec.ultimate.kind === 'rush' || spec.ultimate.kind === 'barrage' || spec.ultimate.kind === 'stand') {
    const finisher = finisherPoses(profile, `${seed}:finish`);
    return { pose: finisher.contact, root: finisher.contactRoot, follow: finisher.follow };
  }
  const cast = buildStrikePoses(profile, 'cast', `${seed}:cast`, { heavy: true });
  return { pose: cast.contact, root: cast.contactRoot, follow: cast.follow };
}

function buildUltFinish(spec: FighterSpec, profile: MotionProfile, ultimateMove: MoveDef): CompiledClip {
  const duration = Math.max(1, ultimateMove.duration);
  const hit = ultimateMove.hits[0] ?? emptyHit(duration);
  const contactTick = Math.max(1, Math.min(duration - 1, hit.start));
  const seed = ultimateSeed(spec);
  const contact = ultimateContactPose(spec, profile, seed);
  const chargeA = chargePose(profile, 0.35);
  const chargeB = chargePose(profile, 0.92);
  const stance = stanceFor(profile, 0, 'ult-finish');
  const beats: Beat[] = [
    { tick: 0, pose: stance, ease: 'smooth', rootY: 0 },
    { tick: Math.round(duration * 0.08), pose: chargeA, ease: 'out', rootY: -0.08 },
    { tick: Math.round(duration * 0.2), pose: chargeB, ease: 'smooth', rootY: -0.24 },
    { tick: Math.round(duration * 0.32), pose: mergePose(chargeB, { head: [-18, 0, 0], hairBack: [48, 0, profile.hairFlow * 4] }), ease: 'smooth', rootY: -0.14 },
    { tick: contactTick, pose: contact.pose, ease: 'snap', rootY: contact.root },
    { tick: Math.min(duration - 1, contactTick + 5), pose: contact.pose, ease: 'smooth', rootY: contact.root },
    { tick: Math.min(duration - 1, contactTick + Math.round(duration * 0.08)), pose: contact.follow, ease: 'out', rootY: contact.root - 0.02 },
    { tick: Math.min(duration - 1, contactTick + Math.round(duration * 0.22)), pose: guardPose(profile), ease: 'smooth', rootY: -0.05 },
    { tick: duration, pose: stance, ease: 'smooth', rootY: 0 },
  ];
  return authoredClip(`${spec.id}_ult_finish`, duration, beats);
}

export function buildRosterUltimateClips(spec: FighterSpec, profile: MotionProfile, ultimateMove: MoveDef): Map<string, CompiledClip> {
  return new Map<string, CompiledClip>([
    [`${spec.id}_ult_charge`, buildUltCharge(spec, profile)],
    [`${spec.id}_ult_barrage`, buildUltBarrage(spec, profile)],
    [`${spec.id}_ult_finish`, buildUltFinish(spec, profile, ultimateMove)],
  ]);
}

/* -------------------------------------------------------------------------- */
/* Public entry                                                               */
/* -------------------------------------------------------------------------- */

export interface RosterClipSet {
  clips: Map<string, CompiledClip>;
  common: readonly string[];
  actions: readonly string[];
}

export function buildRosterClips(spec: FighterSpec, moves: Map<string, MoveDef>, profile: MotionProfile): Map<string, CompiledClip> {
  const clips = buildRosterCommonClips(profile);

  for (let i = 0; i < 8; i++) {
    const move = moves.get(`${spec.id}_n${i}`);
    if (!move) continue;
    const motion = spec.normals[i].motion;
    const heavy = i === 3 || i === 4 || i === 5 || i === 7;
    const air = i === 6 || i === 7;
    const seed = `n${i}:${motion}`;
    const poses = buildStrikePoses(profile, motion, seed, { heavy, air });
    const clipId = `${spec.id}_anim_n${i}`;
    clips.set(clipId, buildMoveClip(clipId, move, poses, seed, air));
  }

  for (let i = 0; i < 4; i++) {
    const move = moves.get(`${spec.id}_s${i}`);
    if (!move) continue;
    const kind = spec.specials[i].kind;
    const clipId = `${spec.id}_anim_s${i}`;
    clips.set(clipId, buildSpecialClip(clipId, move, kind, profile, `s${i}:${kind}:${spec.specials[i].element}`));
  }

  const ultimate = moves.get(`${spec.id}_ult`);
  if (ultimate) {
    for (const [id, clip] of buildRosterUltimateClips(spec, profile, ultimate)) clips.set(id, clip);
  }

  return clips;
}
