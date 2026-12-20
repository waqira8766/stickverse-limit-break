/** Fixed simulation constants. Combat never reads wall-clock time. */

export const FIXED_HZ = 60;
export const FIXED_DT = 1 / FIXED_HZ;

export const ARENA = {
  minX: -12.5,
  maxX: 12.5,
  minZ: -2.6,
  maxZ: 2.6,
  floorY: 0,
  startGap: 4.4,
} as const;

export const FIGHT = {
  maxHealth: 1000,
  maxMeter: 100,
  roundSeconds: 99,
  roundsToWin: 2,
  maxRounds: 3,
  introTicks: 100,
  roundEndTicks: 240,
  maxComboHits: 40,
  inputBufferTicks: 9,
  blockHeightWindow: 10,
  parryWindowTicks: 8,
  parryCooldownTicks: 36,
  guardMax: 100,
  guardRegenPerTick: 0.22,
  chipRatio: 0.12,
  meterOnHit: 5,
  meterOnBlock: 2.2,
  meterOnTakeHit: 3,
  meterOnParry: 16,
  chargePerTick: 0.34,
  transformCost: 50,
  transformDuration: 720,
  ultimateCost: 100,
  ultimateCooldown: 1500,
  comboScaling: [1, 0.94, 0.88, 0.82, 0.77, 0.72, 0.68, 0.64, 0.6, 0.56, 0.52, 0.49, 0.46, 0.43, 0.4, 0.38, 0.36, 0.34, 0.32, 0.3],
} as const;

export const PHYSICS = {
  gravity: -34,
  jumpVelocity: 11.2,
  doubleJumpVelocity: 9.8,
  airJumpWindow: 0.92,
  groundSpeed: 6.6,
  airSpeed: 5.6,
  backSpeed: 5.2,
  crouchSpeed: 2.4,
  dashSpeed: 15.5,
  dashTicks: 12,
  backDashSpeed: 12.5,
  dashCooldownTicks: 16,
  airDashTicks: 10,
  frictionGround: 0.78,
  pushRadius: 0.52,
  pushStrength: 4.2,
} as const;

export const CAMERA = {
  fov: 38,
  minDistance: 7.4,
  maxDistance: 12.5,
  height: 3.15,
  lookHeight: 1.05,
  sideBias: 0.12,
} as const;
