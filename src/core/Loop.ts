import { FIXED_DT } from './constants';

export interface LoopCallbacks {
  fixedTick(tick: number): void;
  render(alpha: number, renderDt: number, elapsed: number): void;
  onFps?(fps: number, fixedSteps: number): void;
}

/**
 * Fixed 60 Hz accumulator. Rendering can lag or exceed the ticks; simulation
 * stays on integer time. Pauses still render (for menus/cinematics) but do not
 * advance combat.
 */
export class FixedStepLoop {
  private raf = 0;
  private lastTime = 0;
  private accumulator = 0;
  private elapsed = 0;
  private simTick = 0;
  private running = false;
  private paused = false;
  private timeScale = 1;
  private fpsSmooth = 60;
  private fpsTimer = 0;
  private fpsFrames = 0;
  private lastFixedSteps = 0;
  private slowMotionTicks = 0;
  private slowMotionScale = 1;
  private visibilityHandler: (() => void) | null = null;

  constructor(private readonly callbacks: LoopCallbacks) {}

  start(): void {
    if (this.running) return;
    this.running = true;
    this.lastTime = performance.now();
    this.accumulator = 0;
    this.visibilityHandler = () => {
      if (document.hidden) {
        this.accumulator = 0;
        this.lastTime = performance.now();
      }
    };
    document.addEventListener('visibilitychange', this.visibilityHandler);
    this.raf = requestAnimationFrame(this.frame);
  }

  stop(): void {
    this.running = false;
    cancelAnimationFrame(this.raf);
    if (this.visibilityHandler) document.removeEventListener('visibilitychange', this.visibilityHandler);
    this.visibilityHandler = null;
  }

  reset(): void {
    this.accumulator = 0;
    this.simTick = 0;
    this.elapsed = 0;
    this.slowMotionTicks = 0;
    this.slowMotionScale = 1;
  }

  setPaused(paused: boolean): void {
    this.paused = paused;
    if (paused) this.accumulator = 0;
    this.lastTime = performance.now();
  }

  get isPaused(): boolean {
    return this.paused;
  }

  setTimeScale(scale: number): void {
    this.timeScale = Math.max(0, Math.min(2, scale));
  }

  setSlowMotion(scale: number, ticks: number): void {
    this.slowMotionScale = Math.max(0.05, Math.min(1, scale));
    this.slowMotionTicks = Math.max(this.slowMotionTicks, ticks);
  }

  get tick(): number {
    return this.simTick;
  }

  get isRunning(): boolean {
    return this.running;
  }

  private readonly frame = (now: number): void => {
    if (!this.running) return;
    this.raf = requestAnimationFrame(this.frame);
    const rawDt = Math.min(0.1, Math.max(0, (now - this.lastTime) / 1000));
    this.lastTime = now;
    this.elapsed += rawDt;
    this.fpsFrames++;
    this.fpsTimer += rawDt;
    if (this.fpsTimer >= 0.5) {
      const measured = this.fpsFrames / this.fpsTimer;
      this.fpsSmooth = this.fpsSmooth * 0.7 + measured * 0.3;
      this.fpsTimer = 0;
      this.fpsFrames = 0;
      this.callbacks.onFps?.(this.fpsSmooth, this.lastFixedSteps);
    }

    const stepScale = this.slowMotionTicks > 0 ? this.slowMotionScale : 1;
    if (this.slowMotionTicks > 0) this.slowMotionTicks--;

    if (!this.paused) {
      this.accumulator += rawDt * this.timeScale * stepScale;
      const maxSteps = 5;
      let steps = 0;
      while (this.accumulator >= FIXED_DT && steps < maxSteps) {
        this.accumulator -= FIXED_DT;
        this.simTick++;
        steps++;
        this.callbacks.fixedTick(this.simTick);
      }
      this.lastFixedSteps = steps;
      if (steps === maxSteps) this.accumulator = 0;
    }

    const alpha = Math.min(1, this.accumulator / FIXED_DT);
    this.callbacks.render(alpha, rawDt, this.elapsed);
  };
}
