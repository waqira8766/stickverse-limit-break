import './style.css';
import '../assets/fonts/fonts.css';
import { Game, type MatchConfig as GameMatchConfig } from './core/Game';
import { GameUI, type GameUIHost, type MatchConfig as UiMatchConfig } from './ui/UI';
import type { AIDifficulty } from './ai/AdaptiveAI';
import { ALL_FIGHTER_SPECS, loadFighterDefinition } from './fighters/roster';
import { registerUiFighters } from './ui/data';
import { fighterUnlockCost } from './progression/Progression';
import {
  canStartMatch,
  purchaseUpgradeAndPersist,
  unlockFighterAndPersist,
  unlockFormAndPersist,
} from './progression/ProgressionApi';

const canvas = document.getElementById('game-canvas') as HTMLCanvasElement;
const uiRoot = document.getElementById('ui-root') as HTMLElement;
const bootStatus = document.getElementById('boot-status');
const boot = document.getElementById('boot-screen');

function status(text: string): void {
  if (bootStatus) bootStatus.textContent = text;
}

function finishBoot(): void {
  boot?.classList.add('done');
  window.setTimeout(() => boot?.remove(), 700);
}

async function bootGame(): Promise<void> {
  status('FORGING THE ARENA');
  const game = await Game.create(canvas);
  const params = new URLSearchParams(location.search);
  if (params.get('unlock') === '1') game.debugUnlockAll();

  // The roster definitions are data-only; rigs stay lazy per match (D18).
  const definitions = await Promise.all(ALL_FIGHTER_SPECS.map((spec) => loadFighterDefinition(spec.id)));
  registerUiFighters(definitions);

  let ui: GameUI | null = null;

  const host: GameUIHost = {
    startMatch(config: UiMatchConfig): void {
      const gate = canStartMatch(game.profile, config.p1, config.p2, { mode: config.mode });
      if (!gate.ok) throw new Error(gate.reasons.join(' · '));
      const match: GameMatchConfig = {
        p1: config.p1,
        p2: config.p2,
        mode: config.mode,
        difficulty: config.difficulty,
        stage: config.stage,
      };
      void game.startMatch(match).catch((error: unknown) => {
        console.error('[ui] startMatch failed', error);
      });
    },
    rematch(): void {
      game.rematch();
    },
    exitToTitle(): void {
      game.exitToTitle();
    },
    previewFighter(slot, id): void {
      game.setPreviewFighter(slot, id);
    },
    setShowcaseMode(mode): void {
      game.setShowcaseMode(mode);
    },
    setPaused(paused): void {
      game.setPaused(paused);
    },
    applySettings(settings): void {
      game.applySettings(settings);
    },
    requestFullscreen(on): void {
      game.requestFullscreen(on);
    },
    setTouchControls(enabled): void {
      game.setTouchControls(enabled);
    },
    touchSource: game.touch,
    audioEnabled: () => game.audioEnabled,
    setAudioEnabled(on): void {
      game.setAudioEnabled(on);
    },
    isFighterUnlocked: (id) => game.isUnlocked(id),
    unlockFighter: (id) => unlockFighterAndPersist(game.profile, game.profileStore, id as never).ok,
    fighterUnlockCost: (id) => fighterUnlockCost(id as never),
    getProfile: () => game.profile,
    getSpecs: () => ALL_FIGHTER_SPECS,
    setStage: (id) => game.setStage(id),
    getStage: () => game.selectedStage,
    unlockForm: (id, index) => {
      const spec = ALL_FIGHTER_SPECS.find((entry) => entry.id === id);
      return spec ? unlockFormAndPersist(game.profile, game.profileStore, spec, index).ok : false;
    },
    purchaseUpgrade: (id, track) => purchaseUpgradeAndPersist(game.profile, game.profileStore, id as never, track).ok,
  };

  ui = new GameUI(uiRoot, host, game.settings);

  game.attachUi({
    onFrame: (fps, battle) => {
      ui?.update(battle, { fps, paused: game.paused });
    },
    onResults: (winner, reward) => {
      ui?.showResults(winner, reward);
    },
    onPause: (paused) => {
      ui?.showPause(paused);
    },
    onFullscreen: (on) => {
      ui?.setFullscreen(on);
    },
  });

  const p1 = params.get('p1');
  const p2 = params.get('p2');
  if (p1 && p2) ui.setSelection(p1, p2);
  ui.showTitle();
  finishBoot();

  console.log('[boot] UI ready');
  const debug = {
    game,
    ui,
    version: '0.3.0-foundation',
    startMatch: (config: GameMatchConfig) => game.startMatch(config),
    snapshot: () => ({
      mode: game.mode,
      phase: game.battle?.phase ?? 'preview',
      round: game.battle?.round ?? 0,
      tick: game.battle?.tick ?? 0,
      fighters: game.battle ? game.battle.fighters.map((fighter) => fighter.snapshot()) : [],
      fps: game.fps,
      quality: game.qualityName,
      drawCalls: game.renderer.info.render.calls,
      triangles: game.renderer.info.render.triangles,
      reward: game.lastReward,
    }),
    setMeter: (side: 0 | 1, value: number) => game.battle?.setMeter(side, value),
    forceUltimate: (side: 0 | 1) => game.battle?.forceUltimate(side),
    forceWin: (side: 0 | 1) => game.battle?.forceWin(side),
    rematch: () => game.rematch(),
    unlockAll: () => game.debugUnlockAll(),
    pause: (paused: boolean) => game.loop.setPaused(paused),
    renderFrame: () => game.debugRenderFrame(),
    pauseRender: (paused: boolean) => game.debugPauseRender(paused),
    fighterStatus: (side: 0 | 1) => game.getFighterStatus(side),
    roster: game.rosterSpecs.map((spec) => ({ id: spec.id, name: spec.name, universe: spec.universe })),
  };
  (window as unknown as { STICKVERSE: typeof debug }).STICKVERSE = debug;

  const autostart = params.get('autostart') === '1';
  if (autostart) {
    await game.startMatch({
      p1: p1 ?? 'goku',
      p2: p2 ?? 'vegeta',
      mode: params.get('mode') === 'local' ? 'local' : 'cpu',
      difficulty: (params.get('difficulty') as AIDifficulty) ?? 'standard',
    });
    ui.showBattle();
  }
}

bootGame().catch((error) => {
  console.error(error);
  status('THE ARENA FAILED TO OPEN — CHECK CONSOLE');
  if (bootStatus) bootStatus.style.color = '#ff7a5a';
});
