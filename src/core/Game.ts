import {
  ACESFilmicToneMapping,
  Color,
  HalfFloatType,
  PCFShadowMap,
  Scene,
  SRGBColorSpace,
  Vector3,
  WebGLRenderer,
} from 'three';
import {
  BlendFunction,
  BloomEffect,
  EffectComposer,
  EffectPass,
  RenderPass,
  SMAAEffect,
} from 'postprocessing';
import { ARENA } from './constants';
import { EventBus } from './Events';
import { FixedStepLoop } from './Loop';
import {
  isMobileViewport,
  loadSettings,
  QUALITY_PRESETS,
  resolveQuality,
  saveSettings,
  type GameSettings,
  type QualityPreset,
  type QualityTier,
} from './Settings';
import { CelestialArena } from '../arenas/CelestialArena';
import { StageManager, CORE_STAGE_ID, isStageId, type StageId } from '../arenas/StageManager';
import { createRadialShadowTexture } from '../arenas/textures';
import { FightCamera } from '../camera/FightCamera';
import { FighterView } from '../fighters/FighterView';
import { FighterSim } from '../fighters/FighterSim';
import { Battle, type BattleOptions } from '../combat/Battle';
import type { FighterDefinition } from '../fighters/types';
import {
  ALL_FIGHTER_SPECS,
  getFighterSpec,
  loadFighterDefinition,
} from '../fighters/roster';
import type { FighterId, FighterSpec } from '../fighters/roster/Shared';
import { InputManager, CombinedSource, type InputSource } from '../input/InputFrame';
import { KeyboardSource, loadBindings, saveBindings, defaultBindings } from '../input/Keyboard';
import { GamepadSource } from '../input/Gamepad';
import { TouchSource, isTouchDevice } from '../input/Touch';
import { AISource, type AIDifficulty } from '../ai/AdaptiveAI';
import { PhysicsWorld } from '../physics';
import type { RagdollHandle } from '../physics/types';
import { VFXManager } from '../vfx/VFXManager';
import { AnimeScreenEffect } from '../vfx/AnimeScreenEffect';
import { AudioEngine } from '../audio/AudioEngine';
import { ProfileStore } from '../progression/ProfileStore';
import {
  getBattleStats,
  getUpgradeEffects,
  grantMatchRewards,
  isFighterUnlocked,
  unlockAllForDebug,
  registerFighterSpecs,
  unlockedFormCount,
} from '../progression/Progression';
import { canStartMatch } from '../progression/ProgressionApi';
import { FIGHTER_ARCHETYPES } from '../progression/Upgrades';
import type { PlayerProfile } from '../progression/ProfileTypes';
import type { MatchReward } from '../progression/ProfileTypes';
import type { CombatModifiers } from '../fighters/FighterSim';

export type GameMode = 'title' | 'select' | 'battle' | 'results';
export type MatchMode = 'cpu' | 'local';

export interface MatchConfig {
  p1: FighterId | string;
  p2: FighterId | string;
  mode: MatchMode;
  difficulty: AIDifficulty;
  stage?: string;
}

export interface GameSettingsUpdate {
  settings: GameSettings;
}

interface MatchStats {
  damageDealt: number;
  maxCombo: number;
  parries: number;
  ultimateLanded: boolean;
  formsUsed: Set<string>;
}

const EMPTY = { held: 0, pressed: 0, dirX: 0, dirY: 0 } as const;

export class Game {
  readonly renderer: WebGLRenderer;
  readonly scene = new Scene();
  readonly bus = new EventBus();
  readonly camera: FightCamera;
  readonly stages: StageManager;
  readonly effect: AnimeScreenEffect;
  vfx: VFXManager | null = null;
  readonly audio: AudioEngine;
  readonly inputManager = new InputManager();
  readonly touch: TouchSource;
  settings: GameSettings;
  qualityTier: QualityTier;
  quality: QualityPreset;
  profile: PlayerProfile;
  profileStore: ProfileStore;
  mode: GameMode = 'title';
  battle: Battle | null = null;
  views: [FighterView, FighterView] | null = null;
  physics: PhysicsWorld | null = null;
  loop: FixedStepLoop;
  p1Source: InputSource;
  p2Source: InputSource | null = null;
  aiSource: AISource | null = null;
  paused = false;
  loading = true;
  audioEnabled = true;
  fps = 60;
  lastReward: MatchReward | null = null;
  matchConfig: MatchConfig | null = null;
  hasEnteredArena = false;
  reduceMotion = false;
  private readonly keyboardP1: KeyboardSource;
  private readonly keyboardP2: KeyboardSource;
  private readonly gamepad1: GamepadSource;
  private readonly gamepad2: GamepadSource;
  private readonly keyboard2Group: CombinedSource;
  private readonly shadowTexture = createRadialShadowTexture();
  private composer!: EffectComposer;
  private bloom!: BloomEffect;
  private smaa!: SMAAEffect;
  private previewSims: [FighterSim, FighterSim] | null = null;
  private previewDefs: [FighterDefinition, FighterDefinition] | null = null;
  private previewIds: [string, string] = ['goku', 'naruto'];
  private showMode: 'roster' | 'duel' | 'none' = 'duel';
  private ragdolls: RagdollHandle[] = [];
  private matchStats: MatchStats = emptyStats();
  private rewardGranted = false;
  private disposed = false;
  private audioUnlocked = false;
  private refreshQualityQueued = false;
  private resultTimer = 0;
  private debugSeed = 0x51c7;
  private stage: StageId = CORE_STAGE_ID;
  private renderThrottleMs = 0;
  private lastRenderAt = -1;
  private renderPaused = false;
  private renderOnce = false;
  private liteMode = false;
  private noPost = false;
  private noVfx = false;
  private noFighters = false;
  private renderedFrames = 0;

  private constructor(
    readonly canvas: HTMLCanvasElement,
    settings: GameSettings,
    profileStore: ProfileStore,
    profile: PlayerProfile,
    qualityTier: QualityTier,
    physics: PhysicsWorld | null,
    audio: AudioEngine,
  ) {
    this.settings = settings;
    this.audioEnabled = settings.masterVolume > 0;
    const bootParams = new URLSearchParams(location.search);
    this.renderThrottleMs = Math.max(0, Number(bootParams.get('renderEvery') ?? '0') || 0);
    this.renderOnce = bootParams.get('renderOnce') === '1';
    this.liteMode = bootParams.get('lite') === '1';
    this.noPost = this.liteMode || bootParams.get('nopost') === '1';
    this.noVfx = this.liteMode || bootParams.get('novfx') === '1';
    this.noFighters = bootParams.get('nofighters') === '1';
    this.profileStore = profileStore;
    this.profile = profile;
    this.qualityTier = qualityTier;
    this.quality = QUALITY_PRESETS[qualityTier];
    this.physics = physics;
    this.audio = audio;
    this.renderer = new WebGLRenderer({
      canvas,
      antialias: false,
      alpha: false,
      stencil: false,
      powerPreference: 'high-performance',
      preserveDrawingBuffer: false,
    });
    this.renderer.outputColorSpace = SRGBColorSpace;
    this.renderer.toneMapping = ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.12;
    this.renderer.shadowMap.type = PCFShadowMap;
    this.renderer.setClearColor(new Color('#0b0a13'), 1);
    this.applyRendererQuality();

    this.stages = StageManager.create(this.scene, this.quality, this.selectedStage);
    this.camera = new FightCamera(this.bus);
    this.camera.setReduceMotion(settings.reduceMotion);
    this.effect = new AnimeScreenEffect(this.bus, this.camera.camera, {
      flash: settings.flashIntensity,
      invert: settings.reduceMotion ? 0.15 : 1,
      speedlines: settings.reduceMotion ? 0.2 : 1,
      grain: this.quality.grain ? 0.6 : 0,
      shake: settings.screenShake,
    });
    const bootParamsForVfx = new URLSearchParams(location.search);
    if (bootParamsForVfx.get('novfx') !== '1') {
      this.vfx = new VFXManager(this.scene, this.bus, this.quality);
      this.vfx.bindScreenEffect(this.effect);
    }
    this.composer = this.buildComposer();
    this.touch = new TouchSource();
    this.touch.setEnabled(this.shouldUseTouch());
    this.touch.setDeadzone(this.settings.touchDeadzone);
    this.keyboardP1 = new KeyboardSource(loadBindings(0), 'P1 Keyboard', () => this.togglePause());
    this.keyboardP2 = new KeyboardSource(loadBindings(1), 'P2 Keyboard', () => this.togglePause());
    this.gamepad1 = new GamepadSource(0);
    this.gamepad2 = new GamepadSource(1);
    this.keyboard2Group = new CombinedSource('P2', [this.keyboardP2, this.gamepad2]);
    this.p1Source = new CombinedSource('P1', [this.keyboardP1, this.gamepad1]);
    this.bindGlobalEvents();
    this.loop = new FixedStepLoop({
      fixedTick: () => this.fixedTick(),
      render: (alpha, dt, elapsed) => this.render(alpha, dt, elapsed),
      onFps: (fps) => {
        this.fps = fps;
      },
    });
    this.resize();
    this.applyTouchToSources();
  }

  static async create(canvas: HTMLCanvasElement): Promise<Game> {
    const settings = loadSettings();
    const params = new URLSearchParams(location.search);
    const q = params.get('quality');
    if (q && q in QUALITY_PRESETS) settings.quality = q as QualityTier;
    if (params.get('quality') === 'low') settings.screenShake = 0.6;
    const tier = resolveQuality(settings.quality);
    console.log('[game] profile open');
    const profileStore = await ProfileStore.open();
    registerFighterSpecs(ALL_FIGHTER_SPECS);
    const profile = profileStore.get();
    const quality = QUALITY_PRESETS[tier];
    const audio = new AudioEngine(settings);
    console.log('[game] constructing');
    const game = new Game(canvas, settings, profileStore, profile, tier, null, audio);
    console.log('[game] constructed');
    // Physics is cosmetic and must never gate boot. Load it in the background.
    const skipPhysics = new URLSearchParams(location.search).get('nophysics') === '1';
    if (!skipPhysics) void PhysicsWorld.create({ scene: game.scene, quality })
      .then((world) => {
        if (game.disposed) {
          world.dispose();
          return;
        }
        game.physics = world;
        world.addArenaColliders(ARENA.maxX, ARENA.maxZ);
        console.log('[game] physics ready', world.ready);
      })
      .catch((error) => {
        console.warn('[Game] physics unavailable', error);
      });
    game.vfx?.update(0, 0, null);
    console.log('[game] preview start');
    await game.bootPreview();
    console.log('[game] preview done');
    game.loop.start();
    game.loading = false;
    game.audio.setVolumes(settings.masterVolume, settings.sfxVolume, settings.musicVolume);
    return game;
  }

  private async bootPreview(): Promise<void> {
    const p1 = getFighterSpec(this.previewIds[0]) ?? ALL_FIGHTER_SPECS[0];
    const p2 = getFighterSpec(this.previewIds[1]) ?? ALL_FIGHTER_SPECS[1];
    try {
      const [a, b] = await Promise.all([loadFighterDefinition(p1.id), loadFighterDefinition(p2.id)]);
      this.previewDefs = [a, b];
      if (!this.noFighters) this.createViews(a, b);
      this.createPreviewSims(a, b);
      this.camera.setMode('menu');
    } catch (error) {
      console.error('[Game] preview boot failed', error);
    }
  }

  private buildComposer(): EffectComposer {
    const composer = new EffectComposer(this.renderer, { frameBufferType: HalfFloatType });
    composer.addPass(new RenderPass(this.scene, this.camera.camera));
    this.bloom = new BloomEffect({
      blendFunction: BlendFunction.ADD,
      intensity: 0.68,
      luminanceThreshold: 0.78,
      luminanceSmoothing: 0.18,
      mipmapBlur: true,
      radius: 0.62,
    });
    this.smaa = new SMAAEffect();
    const effects = this.quality.bloom ? [this.bloom, this.effect, this.smaa] : [this.effect];
    const pass = new EffectPass(this.camera.camera, ...effects);
    composer.addPass(pass);
    composer.setSize(window.innerWidth, window.innerHeight);
    return composer;
  }

  private bindGlobalEvents(): void {
    window.addEventListener('resize', this.handleResize);
    window.addEventListener('orientationchange', this.handleResize);
    document.addEventListener('fullscreenchange', this.handleFullscreen);
    window.addEventListener('keydown', this.unlockAudio, { once: true });
    window.addEventListener('pointerdown', this.unlockAudio, { once: true });
    window.addEventListener('stickverse-ui-sound', this.handleUiSound as EventListener);
    this.bus.on('hit', (event) => {
      if (event.attackerSide === 'left') {
        this.matchStats.damageDealt += event.damage;
        this.matchStats.maxCombo = Math.max(this.matchStats.maxCombo, event.combo);
      }
      if (event.damage > 48) this.maybeBreakArena(event.point.x, event.point.z, event.facing);
    });
    this.bus.on('parry', (event) => {
      if (event.defenderId === this.battle?.fighters[0].definition.id) this.matchStats.parries++;
    });
    this.bus.on('ultimateStart', (event) => {
      if (event.side === 'left') {
        this.matchStats.ultimateLanded = true;
        this.audio.setIntensity(1);
      }
    });
    this.bus.on('matchEnd', ({ winner }) => {
      this.finishMatch(winner);
    });
  }

  private unlockAudio = (): void => {
    if (this.audioUnlocked) return;
    this.audioUnlocked = true;
    void this.audio.init().then(() => {
      this.audio.setVolumes(this.settings.masterVolume, this.settings.sfxVolume, this.settings.musicVolume);
      this.audio.startMusic(this.mode === 'battle' ? 'battle' : 'menu');
      this.audio.attach(this.bus);
    });
  };

  private handleUiSound = (event: CustomEvent<{ id: string }>): void => {
    if (!this.audioUnlocked) return;
    const id = String(event.detail?.id ?? 'hover');
    this.audio.playSfx(id === 'select' ? 'ui_select' : id === 'error' ? 'denied' : 'ui_hover', { volume: 0.4 });
  };

  private handleResize = (): void => {
    this.resize();
  };

  private handleFullscreen = (): void => {
    this.uiCallbacks?.onFullscreen?.(Boolean(document.fullscreenElement));
  };

  private resize(): void {
    const width = Math.max(320, window.innerWidth);
    const height = Math.max(240, window.innerHeight);
    this.renderer.setSize(width, height, false);
    this.camera.setSize(width, height);
    this.composer.setSize(width, height);
    this.effect.setSize(width, height);
  }

  private applyRendererQuality(): void {
    const params = new URLSearchParams(location.search);
    const scale = Number(params.get('scale') ?? '1');
    const dpr = Math.min(window.devicePixelRatio || 1, this.quality.pixelRatio) * (Number.isFinite(scale) ? Math.max(0.35, Math.min(1, scale)) : 1);
    this.renderer.setPixelRatio(dpr);
    this.renderer.shadowMap.enabled = this.quality.shadowMap > 0;
  }

  get qualityName(): string {
    return this.qualityTier;
  }

  private shouldUseTouch(): boolean {
    if (this.settings.touchControls === 'on') return true;
    if (this.settings.touchControls === 'off') return false;
    return isTouchDevice();
  }

  private applyTouchToSources(): void {
    this.p1Source = new CombinedSource('P1', [this.keyboardP1, this.gamepad1, ...(this.shouldUseTouch() ? [this.touch] : [])]);
  }

  async setPreviewFighters(p1Id: string, p2Id: string): Promise<void> {
    if (this.previewIds[0] === p1Id && this.previewIds[1] === p2Id && this.views) return;
    this.previewIds = [p1Id, p2Id];
    const [a, b] = await Promise.all([loadFighterDefinition(p1Id), loadFighterDefinition(p2Id)]);
    this.previewDefs = [a, b];
    if (this.mode === 'battle') return;
    this.disposeMatchViews();
    this.createViews(a, b);
    this.createPreviewSims(a, b);
  }

  setPreviewFocus(slot: 0 | 1): void {
    const sim = this.previewSims?.[slot];
    if (!sim) return;
    this.camera.showcase(new Vector3(sim.x, 0, sim.z), sim.facing);
  }

  /** Change one showcase slot without reloading the whole select screen. */
  setPreviewFighter(slot: 0 | 1, id: string): void {
    if (this.previewIds[slot] === id) {
      this.setPreviewFocus(slot);
      return;
    }
    const next: [string, string] = [this.previewIds[0], this.previewIds[1]];
    next[slot] = id;
    this.previewIds = next;
    if (this.mode === 'battle' || this.mode === 'results') return;
    void this.setPreviewFighters(next[0], next[1]).then(() => this.setPreviewFocus(slot));
  }

  setShowcaseMode(mode: 'roster' | 'duel' | 'none'): void {
    this.showMode = mode;
    if (mode === 'none') {
      this.camera.setMode('menu');
      return;
    }
    if (mode === 'roster') {
      this.setPreviewFocus(0);
    } else {
      this.camera.setMode('menu');
    }
  }

  private createViews(a: FighterDefinition, b: FighterDefinition): void {
    const make = (definition: FighterDefinition, index: 0 | 1): FighterView => {
      const view = new FighterView(definition, {
        scene: this.scene,
        eventBus: this.bus,
        shadowTexture: this.shadowTexture,
        outlines: this.quality.outlines,
        castShadows: this.quality.shadowMap > 0,
        onKO: (v, sim) => this.spawnRagdoll(v, sim),
      });
      // A UI may set showcase mode to 'none' while the async match load is
      // still in flight; battle rigs must still be visible when created.
      view.setVisible(this.mode === 'battle' || this.showMode !== 'none');
      return view;
    };
    this.views = [make(a, 0), make(b, 1)];
    this.vfx?.attachFighters(this.views);
  }

  private createPreviewSims(a: FighterDefinition, b: FighterDefinition): void {
    const left = new FighterSim(a, 0);
    const right = new FighterSim(b, 1);
    left.resetForRound(-2.9, 1, false);
    right.resetForRound(2.9, -1, false);
    left.state = 'idle';
    right.state = 'idle';
    left.availableForms = 0;
    right.availableForms = 0;
    this.previewSims = [left, right];
    this.views?.[0].bind(left, null);
    this.views?.[1].bind(right, null);
    this.views?.[0].fixedUpdate(left, null);
    this.views?.[1].fixedUpdate(right, null);
  }

  private disposeMatchViews(): void {
    this.vfx?.attachFighters(null);
    this.views?.[0]?.dispose();
    this.views?.[1]?.dispose();
    this.views = null;
    this.previewSims = null;
  }

  async startMatch(config: MatchConfig): Promise<void> {
    if (this.loading) return;
    const gate = canStartMatch(this.profile, config.p1, config.p2, { mode: config.mode });
    if (!gate.ok) throw new Error(`Match blocked: ${gate.reasons.join(' · ')}`);
    this.matchConfig = config;
    if (config.stage) this.setStage(config.stage);
    this.mode = 'battle';
    this.paused = false;
    this.rewardGranted = false;
    this.lastReward = null;
    this.matchStats = emptyStats();
    this.loop.setPaused(false);
    this.disposeMatchViews();
    this.physics?.clear();
    console.log('[match] loading definitions');
    const [baseA, baseB] = await Promise.all([loadFighterDefinition(config.p1), loadFighterDefinition(config.p2)]);
    console.log('[match] definitions ready');
    const specA = getFighterSpec(config.p1) ?? baseA.rosterSpec;
    const specB = getFighterSpec(config.p2) ?? baseB.rosterSpec;
    const a = this.applyLoadout(baseA, 0);
    const b = this.applyLoadout(baseB, 1);
    this.battle = new Battle(this.bus, {
      seed: this.debugSeed + Date.now() % 100000,
      cpuDifficulty: config.difficulty,
      formLevels: [
        specA ? unlockedFormCount(this.profile, specA) : 0,
        specB ? unlockedFormCount(this.profile, specB) : 0,
      ],
      modifiers: [this.modifiersFor(0, specA), this.modifiersFor(1, specB, true)],
    });
    this.battle.startMatch(a, b);
    this.physics?.addArenaColliders(ARENA.maxX, ARENA.maxZ);
    if (!this.noFighters) {
      console.log('[match] creating views');
      this.createViews(a, b);
      console.log('[match] views ready');
      this.views![0].bind(this.battle.fighters[0], this.battle);
      this.views![1].bind(this.battle.fighters[1], this.battle);
    }
    this.aiSource = config.mode === 'cpu' ? new AISource(this.battle, 1, config.difficulty, this.debugSeed + 91) : null;
    this.p2Source = config.mode === 'cpu' ? this.aiSource : this.keyboard2Group;
    this.hasEnteredArena = true;
    this.camera.setMode('fight');
    this.audio.startMusic('battle');
    this.audio.setIntensity(0.6);
    this.showMode = 'none';
  }

  private applyLoadout(base: FighterDefinition, side: 0 | 1): FighterDefinition {
    if (side !== 0) {
      return { ...base, stats: { ...base.stats } };
    }
    const spec = getFighterSpec(base.id);
    const stats = spec ? getBattleStats(base.stats, this.profile, spec.id, spec.archetype) : base.stats;
    return { ...base, stats };
  }

  private modifiersFor(side: 0 | 1, spec: FighterSpec | undefined, cpu = false): Partial<CombatModifiers> {
    if (!spec || side !== 0 || cpu) return {};
    const effects = getUpgradeEffects(this.profile, spec.id, spec.archetype);
    return {
      energyCostMultiplier: effects.energyCostMultiplier,
      cooldownMultiplier: effects.cooldownMultiplier,
      defenseMultiplier: 1 / Math.max(0.7, effects.damageTakenMultiplier),
      mobilityMultiplier: effects.mobilityMultiplier,
      specialPowerMultiplier: effects.specialDamageMultiplier,
      meterGainMultiplier: 1,
      comboCapacity: effects.comboCapacityBonus,
    };
  }

  rematch(): void {
    if (!this.matchConfig) return;
    void this.startMatch(this.matchConfig);
  }

  get selectedStage(): StageId {
    return this.stage;
  }

  get arena(): CelestialArena | null {
    return this.stages.arena;
  }

  setStage(id: StageId | string): void {
    if (!isStageId(id)) return;
    this.stage = id;
    this.stages.setStage(id);
    this.uiCallbacks?.onStage?.(id, this.stages.descriptor.label);
  }

  exitToTitle(): void {
    if (this.mode !== 'battle' && this.mode !== 'results') return;
    this.mode = 'title';
    this.battle = null;
    this.aiSource = null;
    this.paused = false;
    this.loop.setPaused(false);
    this.physics?.clear();
    this.disposeMatchViews();
    this.showMode = 'duel';
    this.audio.startMusic('menu');
    void this.bootPreview();
  }

  togglePause(): void {
    if (this.mode !== 'battle') return;
    this.setPaused(!this.paused);
  }

  setPaused(paused: boolean): void {
    if (this.mode !== 'battle') return;
    this.paused = paused;
    this.loop.setPaused(paused);
    this.audio.setPaused(paused);
    this.uiCallbacks?.onPause?.(paused);
  }

  applySettings(settings: GameSettings): void {
    const oldQuality = this.qualityTier;
    this.settings = { ...settings };
    this.audioEnabled = settings.masterVolume > 0;
    saveSettings(this.settings);
    this.qualityTier = resolveQuality(settings.quality);
    this.quality = QUALITY_PRESETS[this.qualityTier];
    this.reduceMotion = settings.reduceMotion;
    this.audio.setVolumes(settings.masterVolume, settings.sfxVolume, settings.musicVolume);
    this.camera.setReduceMotion(settings.reduceMotion);
    this.effect.configure({
      flash: settings.flashIntensity,
      invert: settings.reduceMotion ? 0.15 : 1,
      speedlines: settings.reduceMotion ? 0.2 : 1,
    });
    if (oldQuality !== this.qualityTier) {
      this.applyRendererQuality();
      this.resize();
      this.composer.dispose();
      this.composer = this.buildComposer();
      this.resize();
      this.vfx?.setQuality(this.quality);
      this.effect.setQuality(this.quality);
    }
    this.touch.setEnabled(this.shouldUseTouch());
    this.touch.setDeadzone(this.settings.touchDeadzone);
    this.applyTouchToSources();
  }

  setTouchControls(enabled: boolean): void {
    this.settings = { ...this.settings, touchControls: enabled ? 'on' : 'off' };
    saveSettings(this.settings);
    this.touch.setEnabled(enabled);
    this.applyTouchToSources();
  }

  setAudioEnabled(enabled: boolean): void {
    this.audioEnabled = enabled;
    const v = enabled ? Math.max(0.8, this.settings.masterVolume) : 0;
    this.settings = { ...this.settings, masterVolume: enabled ? Math.max(0.8, this.settings.masterVolume) : 0 };
    saveSettings(this.settings);
    this.audio.setVolumes(v, this.settings.sfxVolume, this.settings.musicVolume);
  }

  requestFullscreen(on: boolean): void {
    type FsElement = HTMLElement & {
      webkitRequestFullscreen?: () => Promise<void> | void;
    };
    type FsDocument = Document & {
      webkitFullscreenElement?: Element | null;
      webkitExitFullscreen?: () => Promise<void> | void;
    };
    const doc = document as FsDocument;
    const root = document.documentElement as FsElement;
    try {
      if (on) {
        if (root.requestFullscreen) {
          void root.requestFullscreen().catch(() => undefined);
        } else {
          void Promise.resolve(root.webkitRequestFullscreen?.()).catch(() => undefined);
        }
      } else if (doc.fullscreenElement || doc.webkitFullscreenElement) {
        if (doc.exitFullscreen) void doc.exitFullscreen().catch(() => undefined);
        else void Promise.resolve(doc.webkitExitFullscreen?.()).catch(() => undefined);
      }
    } catch {
      // Fullscreen is optional; embeds and iOS Safari can block it.
    }
  }

  saveBindings(player: 0 | 1, bindings: ReturnType<typeof defaultBindings>): void {
    saveBindings(player, bindings);
    if (player === 0) this.keyboardP1.setBindings(bindings);
    else this.keyboardP2.setBindings(bindings);
  }

  debugUnlockAll(): void {
    this.profile.currency = Math.max(this.profile.currency, 99999);
    unlockAllForDebug(this.profile);
    for (const spec of ALL_FIGHTER_SPECS) {
      const progress = this.profile.fighters[spec.id];
      if (progress) progress.mastery = Math.max(100, progress.mastery);
    }
    this.profileStore.commit();
  }

  private fixedTick(): void {
    if (this.mode === 'battle' && this.battle) {
      const up = this.battle.phase === 'matchEnd' ? EMPTY : this.samplePlayer();
      const down = this.battle.phase === 'matchEnd' ? EMPTY : this.sampleOpponent();
      this.battle.update(up, down, this.matchConfig?.mode === 'cpu');
      this.syncViews(true);
      this.syncForms();
      this.physics?.step(1 / 60);
      if (this.battle.phase === 'matchEnd' && !this.rewardGranted) {
        this.finishMatch(this.battle.matchWinner);
      }
      void this.syncArenaHits();
    } else {
      this.tickPreview();
      this.syncViews(false);
      this.physics?.step(1 / 60);
    }
  }

  private samplePlayer() {
    return this.inputManager.makeFrame(this.p1Source);
  }

  private sampleOpponent() {
    if (this.aiSource) return this.inputManager.makeFrame(this.aiSource);
    return this.inputManager.makeFrame(this.p2Source ?? this.keyboard2Group);
  }

  private tickPreview(): void {
    if (!this.previewSims) return;
    const [a, b] = this.previewSims;
    if (this.showMode === 'roster') {
      a.observeInput(EMPTY);
      a.simulate(b);
    } else {
      a.observeInput(EMPTY);
      b.observeInput(EMPTY);
      a.simulate(b);
      b.simulate(a);
    }
  }

  private syncViews(withBattle: boolean): void {
    if (!this.views) return;
    if (withBattle && this.battle) {
      this.views[0].bind(this.battle.fighters[0], this.battle);
      this.views[1].bind(this.battle.fighters[1], this.battle);
      this.views[0].fixedUpdate(this.battle.fighters[0], this.battle);
      this.views[1].fixedUpdate(this.battle.fighters[1], this.battle);
    } else if (this.previewSims) {
      this.views[0].bind(this.previewSims[0], null);
      this.views[1].bind(this.previewSims[1], null);
      this.views[0].fixedUpdate(this.previewSims[0], null);
      this.views[1].fixedUpdate(this.previewSims[1], null);
    }
  }

  private syncForms(): void {
    if (!this.battle) return;
    for (let i = 0 as 0 | 1; i < 2; i = (i + 1) as 0 | 1) {
      const form = this.battle.fighters[i].form;
      if (form) this.matchStats.formsUsed.add(form.name);
    }
  }

  private async syncArenaHits(): Promise<void> {
    if (!this.battle) return;
    if (this.battle.phase !== 'fight') return;
  }

  private maybeBreakArena(x: number, z: number, facing: 1 | -1): void {
    if (!this.physics?.ready) return;
    const index = this.stages.nearestBreakable(x, z, 2.2);
    if (index < 0) return;
    const lantern = this.stages.breakLantern(index);
    if (!lantern) return;
    const impulse = new Vector3(facing * 0.8, 1.2, (Math.random() - 0.5) * 0.4);
    this.physics.spawnDebris(new Vector3(lantern.x, lantern.height * 0.6, lantern.z), impulse, ['#6d615f', '#918982', '#403a44']);
    this.stages.ringBell(0.8);
  }

  /**
   * Spawns the KO ragdoll. Returns true only when a physical ragdoll actually
   * took over the fighter's silhouette; the view keeps its rig visible
   * otherwise so a defeated fighter can never turn invisible (KO defect).
   */
  private spawnRagdoll(view: FighterView, sim: FighterSim): boolean {
    if (!this.physics?.ready) return false;
    const impulse = new Vector3(-sim.facing * 5, 3.4, 0);
    const ragdoll = this.physics.spawnRagdoll(view.rig, view.definition.style, impulse);
    if (!ragdoll) return false;
    this.ragdolls.push(ragdoll);
    return true;
  }

  private finishMatch(winner: 0 | 1 | null): void {
    if (this.rewardGranted) return;
    this.rewardGranted = true;
    this.mode = 'results';
    this.camera.setMode('result');
    this.audio.setIntensity(0.2);
    this.audio.startMusic('menu');
    const config = this.matchConfig;
    if (!config) return;
    const spec = getFighterSpec(config.p1);
    if (!spec) return;
    try {
      this.lastReward = grantMatchRewards(
        this.profile,
        {
          winner,
          fighterId: spec.id,
          opponentId: config.p2 as FighterId,
          ultimateLanded: this.matchStats.ultimateLanded,
          maxCombo: this.matchStats.maxCombo,
          parries: this.matchStats.parries,
          formsUsed: [...this.matchStats.formsUsed],
          damageDealt: this.matchStats.damageDealt,
          durationTicks: this.battle?.tick ?? 0,
        },
        this.profileStore,
      );
    } catch (error) {
      console.warn('[Game] reward grant failed', error);
    }
    this.uiCallbacks?.onResults?.(winner, this.lastReward);
  }

  private render(alpha: number, dt: number, elapsed: number): void {
    if (this.disposed || this.renderPaused) return;
    if (this.renderThrottleMs > 0) {
      const now = performance.now();
      if (this.lastRenderAt >= 0 && now - this.lastRenderAt < this.renderThrottleMs) return;
      this.lastRenderAt = now;
    }
    const battle = this.battle;
    const preview = this.mode !== 'battle' && this.mode !== 'results';
    const activeBattle = this.mode === 'battle' || this.mode === 'results' ? battle : null;
    const views = this.views;
    if (views) {
      views[0].render(alpha, dt, this.camera.camera.position);
      views[1].render(alpha, dt, this.camera.camera.position);
    }
    if (this.showMode === 'roster' && this.previewSims) {
      const focused = this.previewSims[0];
      this.camera.showcase(new Vector3(focused.x, 0, focused.z), focused.facing);
      this.camera.setMode('showcase');
    } else if (preview) {
      this.camera.setMode('menu');
    }
    this.camera.update(dt, activeBattle);
    this.stages.update(dt, elapsed);
    this.stages.followCamera(this.camera.camera.position);
    if (!this.noVfx) this.vfx?.update(dt, elapsed, activeBattle);
    this.physics?.update(dt);
    if (this.showMode === 'none' && this.mode === 'battle' && this.views) {
      // Already positioned by FighterView; nothing extra.
    }
    if (this.noPost) this.renderer.render(this.scene, this.camera.camera);
    else this.composer.render(dt);
    if (this.renderOnce) {
      this.renderedFrames++;
      if (this.renderedFrames >= 1) this.renderPaused = true;
    }
    this.uiCallbacks?.onFrame?.(this.fps, this.mode === 'battle' ? this.battle : null);
  }

  uiCallbacks: {
    onFullscreen?: (on: boolean) => void;
    onResults?: (winner: 0 | 1 | null, reward: MatchReward | null) => void;
    onFrame?: (fps: number, battle: Battle | null) => void;
    onPause?: (paused: boolean) => void;
    onStage?: (id: string, label: string) => void;
  } | null = null;

  attachUi(callbacks: NonNullable<Game['uiCallbacks']>): void {
    this.uiCallbacks = callbacks;
  }

  getFighterStatus(side: 0 | 1): {
    id: string;
    name: string;
    health: number;
    maxHealth: number;
    meter: number;
    form: string | null;
    formsAvailable: number;
    roundsWon: number;
  } | null {
    const fighter = this.battle?.fighters[side];
    if (!fighter) {
      const spec = getFighterSpec(this.previewIds[side]);
      return spec
        ? {
            id: spec.id,
            name: spec.name,
            health: spec.stats.maxHealth,
            maxHealth: spec.stats.maxHealth,
            meter: 0,
            form: null,
            formsAvailable: unlockedFormCount(this.profile, spec),
            roundsWon: 0,
          }
        : null;
    }
    return {
      id: fighter.definition.id,
      name: fighter.definition.name,
      health: fighter.health,
      maxHealth: fighter.maxHealth,
      meter: fighter.meter,
      form: fighter.form?.name ?? null,
      formsAvailable: fighter.availableForms,
      roundsWon: fighter.roundsWon,
    };
  }

  get rosterSpecs(): readonly FighterSpec[] {
    return ALL_FIGHTER_SPECS;
  }

  debugPauseRender(paused: boolean): void {
    this.renderPaused = paused;
    if (!paused) this.lastRenderAt = -1;
  }

  debugRenderFrame(): void {
    this.renderedFrames = 0;
    this.renderOnce = true;
    this.renderPaused = false;
    this.lastRenderAt = -1;
  }

  isUnlocked(id: string): boolean {
    return id === 'ryujin' || id === 'shiro' || isFighterUnlocked(this.profile, id as FighterId);
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.loop.stop();
    this.disposeMatchViews();
    this.physics?.dispose();
    this.vfx?.dispose();
    this.audio.dispose();
    this.camera.dispose();
    this.stages.dispose();
    this.composer.dispose();
    this.renderer.dispose();
    this.keyboardP1.dispose();
    this.keyboardP2.dispose();
    this.gamepad1.dispose();
    this.gamepad2.dispose();
    this.touch.dispose();
    this.profileStore.close();
    window.removeEventListener('resize', this.handleResize);
    window.removeEventListener('orientationchange', this.handleResize);
    document.removeEventListener('fullscreenchange', this.handleFullscreen);
    window.removeEventListener('stickverse-ui-sound', this.handleUiSound as EventListener);
    this.shadowTexture.dispose();
  }
}

function emptyStats(): MatchStats {
  return { damageDealt: 0, maxCombo: 0, parries: 0, ultimateLanded: false, formsUsed: new Set() };
}
