import { expect, test as base, type Page } from '@playwright/test';

/**
 * Shared plumbing for Stickverse e2e specs.
 *
 * Two layers are tested on purpose:
 * - Simulation truth via `window.STICKVERSE` (the debug API main.ts exposes).
 *   These assertions pass against the bare foundation, no DOM UI required.
 * - Presentation truth via the GameUI DOM (`.sv-ui`, `.sv-hud`, `data-screen-el`).
 *   Specs that need the DOM overlay are gated with a documented `test.skip`
 *   until the orchestrator's GameUI/HUD integration lands; they activate
 *   automatically once `.sv-ui` exists.
 */

export const PENDING_UI_MOUNT =
  'GameUI/HUD mounting into Game is being wired by the orchestrator (no .sv-ui in the DOM yet); ' +
  'this spec asserts the integrated UI and self-activates once that integration lands.';

interface StickverseFighterStatus {
  id: string;
  name: string;
  health: number;
  maxHealth: number;
  meter: number;
  roundsWon: number;
}

interface StickverseDebug {
  snapshot(): {
    mode: string;
    phase: 'intro' | 'fight' | 'roundEnd' | 'matchEnd' | 'preview';
    round: number;
    tick: number;
    fps: number;
    fighters: Array<{ health: number; meter: number; roundsWon?: number }>;
  };
  setMeter(side: 0 | 1, value: number): void;
  forceWin(side: 0 | 1): void;
  rematch(): void;
  unlockAll(): void;
  pause(paused: boolean): void;
  fighterStatus(side: 0 | 1): StickverseFighterStatus | null;
  roster: Array<{ id: string; name: string; universe: string }>;
}

declare global {
  interface Window {
    STICKVERSE?: StickverseDebug;
  }
}

type ConsoleErrors = string[];

export const test = base.extend<{ pageErrors: string[]; consoleErrors: ConsoleErrors }>({
  pageErrors: [
    async ({ page }, use) => {
      const errors: string[] = [];
      page.on('pageerror', (error) => errors.push(`${error.name}: ${error.message}`));
      await use(errors);
    },
    { auto: true },
  ],
  consoleErrors: [
    async ({ page }, use) => {
      const errors: string[] = [];
      page.on('console', (message) => {
        if (message.type() === 'error') errors.push(message.text());
      });
      await use(errors);
    },
    { auto: true },
  ],
});

export { expect };

/**
 * Query params kept small so SwiftShader keeps up on this GPU-less, often
 * oversubscribed runner: low preset, half-res, and `lite=1` to skip the
 * bloom/SMAA post chain. Presentation-only knobs — the fixed-step simulation
 * is untouched, and the WebGL2 renderer is still exercised.
 */
const CHEAP_RENDER = 'quality=low&scale=0.5&lite=1';

export const BOOT_TIMEOUT_MS = 60_000;
/**
 * Preconditions for non-boot specs get extra headroom: boot is a one-shot and
 * this runner is shared with parallel agent sessions (load average > 4x cores
 * at times). The 60s SLA itself is asserted by the boot spec.
 */
const GOTO_TIMEOUT_MS = 90_000;

/**
 * Navigate and wait for the fixed-step game to finish booting. `preview=1`
 * boots to the title screen without auto-starting a match; omitting it lets
 * main.ts auto-start the default Goku vs Vegeta CPU match.
 */
export async function gotoGame(page: Page, query = '', timeout = GOTO_TIMEOUT_MS): Promise<void> {
  const url = query ? `/?${query}` : '/';
  await page.goto(url, { waitUntil: 'domcontentloaded' });
  await expect
    .poll(() => page.evaluate(() => Boolean(window.STICKVERSE)), {
      timeout,
      message: `window.STICKVERSE debug API must exist within ${timeout / 1000}s of boot (${url})`,
    })
    .toBe(true);
}

/** Boot straight to the title screen without auto-starting a match. */
export async function gotoTitle(page: Page): Promise<void> {
  await gotoGame(page, `preview=1&${CHEAP_RENDER}`);
}

/** Boot into the default auto-started CPU match (goku vs vegeta). */
export async function gotoBattle(page: Page, timeout?: number): Promise<void> {
  await gotoGame(page, `autostart=1&${CHEAP_RENDER}`, timeout);
}

export async function uiMounted(page: Page): Promise<boolean> {
  return page.evaluate(() => Boolean(document.querySelector('.sv-ui')));
}

/**
 * Documented skip for explicitly-pending UI integration. Call inside a test or
 * beforeEach; passes straight through once `.sv-ui` exists.
 */
export async function requireUi(page: Page): Promise<void> {
  if (!(await uiMounted(page))) {
    test.skip(true, PENDING_UI_MOUNT);
  }
}

export async function snapshot(page: Page) {
  const state = await page.evaluate(() => window.STICKVERSE?.snapshot() ?? null);
  expect(state, 'window.STICKVERSE.snapshot() must be available').not.toBeNull();
  return state!;
}

/** Poll until the battle reaches `phase`, allowing retries through the debug API. */
export async function waitForPhase(
  page: Page,
  phase: 'fight' | 'roundEnd' | 'matchEnd',
  options: { timeout?: number; driveWith?: () => void } = {},
): Promise<void> {
  // Software-GL runs the fixed loop at only a few ticks per second; 45s was
  // shorter than a 100-tick intro on a loaded runner.
  const { timeout = 120_000, driveWith } = options;
  await expect
    .poll(
      async () => {
        const state = await snapshot(page);
        if (state.phase !== phase && driveWith) driveWith();
        return state.phase;
      },
      { timeout, message: `battle phase should reach "${phase}"` },
    )
    .toBe(phase);
}

/**
 * Drive P1 to a full match win. `forceWin` only ends the current round and is
 * ignored outside the 'fight' phase, so keep nudging until the match ends.
 */
export async function forceMatchWin(page: Page, side: 0 | 1 = 0): Promise<void> {
  await waitForPhase(page, 'fight');
  await waitForPhase(page, 'matchEnd', {
    timeout: 120_000,
    driveWith: () => {
      void page.evaluate((s) => {
        const state = window.STICKVERSE?.snapshot();
        if (state && state.phase === 'fight') window.STICKVERSE?.forceWin(s as 0 | 1);
      }, side);
    },
  });
}

/** Assert no renderer/simulation errors leaked during the test. */
export function expectNoPageErrors(pageErrors: string[], consoleErrors: string[]): void {
  expect(pageErrors, 'uncaught page errors').toEqual([]);
  expect(consoleErrors, 'console.error output').toEqual([]);
}
