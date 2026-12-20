import './style.css';
import '../assets/fonts/fonts.css';
import { Game, type MatchConfig } from './core/Game';
import type { AIDifficulty } from './ai/AdaptiveAI';

const canvas = document.getElementById('game-canvas') as HTMLCanvasElement;
const bootStatus = document.getElementById('boot-status');
const boot = document.getElementById('boot-screen');

function status(text: string): void {
  if (bootStatus) bootStatus.textContent = text;
}

async function bootGame(): Promise<void> {
  status('FORGING THE ARENA');
  console.log('[boot] create start');
  const game = await Game.create(canvas);
  if (new URLSearchParams(location.search).get('unlock') === '1') game.debugUnlockAll();
  console.log('[boot] game ready');
  const params = new URLSearchParams(location.search);
  const p1 = params.get('p1') ?? 'goku';
  const p2 = params.get('p2') ?? 'vegeta';
  const autoStart = params.get('preview') !== '1';
  if (autoStart) {
    status('CALLING THE FIGHTERS');
    const config: MatchConfig = {
      p1,
      p2,
      mode: params.get('mode') === 'local' ? 'local' : 'cpu',
      difficulty: (params.get('difficulty') as AIDifficulty) ?? 'standard',
    };
    await game.startMatch(config);
    console.log('[boot] match started');
  }
  game.attachUi({
    onFrame: () => undefined,
  });
  boot?.classList.add('done');
  window.setTimeout(() => boot?.remove(), 700);

  const debug = {
    game,
    version: '0.2.0-foundation',
    startMatch: (config: MatchConfig) => game.startMatch(config),
    snapshot: () => ({
      mode: game.mode,
      phase: game.battle?.phase ?? 'preview',
      round: game.battle?.round ?? 0,
      tick: game.battle?.tick ?? 0,
      fighters: game.battle
        ? game.battle.fighters.map((fighter) => fighter.snapshot())
        : [],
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
  console.log('[boot] debug ready');
}

bootGame().catch((error) => {
  console.error(error);
  status('THE ARENA FAILED TO OPEN — CHECK CONSOLE');
  if (bootStatus) bootStatus.style.color = '#ff7a5a';
});
