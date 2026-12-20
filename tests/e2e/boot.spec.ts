import { expect } from './helpers';
import { expectNoPageErrors, gotoTitle, snapshot, test } from './helpers';

const UNIVERSES = ['bleach', 'dragonball', 'jojo', 'naruto', 'onepiece'] as const;

test.describe('boot', () => {
  // Runs against the bare foundation: canvas + WebGL2 + debug API + fixed-step
  // sim. Deliberately does not depend on the GameUI DOM overlay.
  test('boots a WebGL2 canvas, clears the boot screen and runs the fixed-step sim', async ({
    page,
    pageErrors,
    consoleErrors,
  }) => {
    // Boot + first software-rendered frame can stretch on a saturated runner;
    // keep the per-step budgets but give the whole test room to breathe.
    test.setTimeout(240_000);

    // Boot SLA (AGENTS QA contract): the game debug API must exist within 60s.
    await page.goto('/?quality=low&scale=0.5&lite=1', { waitUntil: 'domcontentloaded' });
    await expect
      .poll(() => page.evaluate(() => Boolean(window.STICKVERSE)), {
        timeout: 60_000,
        message: 'window.STICKVERSE debug API must exist within 60s of boot',
      })
      .toBe(true);

    const canvas = page.locator('#game-canvas');
    await expect(canvas).toBeAttached();
    const hasWebGL2 = await page.evaluate(() => {
      const canvas = document.querySelector<HTMLCanvasElement>('#game-canvas');
      // three r186 requires WebGL2; querying an existing context is a no-op.
      return Boolean(canvas?.getContext('webgl2'));
    });
    expect(hasWebGL2, '#game-canvas must expose a WebGL2 context').toBe(true);

    // index.html boot overlay is removed by main.ts ~700ms after boot completes.
    await expect(page.locator('#boot-screen')).toHaveCount(0, { timeout: 60_000 });

    // The deterministic simulation must be ticking. Ticks are driven by rAF
    // frames (≤5 catch-up steps each), so on a loaded runner the first ticks
    // only land once rendering starts producing frames.
    await expect
      .poll(async () => (await snapshot(page)).tick, {
        timeout: 90_000,
        message: 'simulation tick should advance after boot',
      })
      .toBeGreaterThan(0);

    expectNoPageErrors(pageErrors, consoleErrors);
  });

  test('boots to the title preview without auto-starting a match', async ({ page }) => {
    await gotoTitle(page);

    const state = await snapshot(page);
    expect(state.mode, 'preview=1 must not auto-start a match').not.toBe('battle');
    expect(state.phase).toBe('preview');
  });

  test('roster data exposes 25 fighters across the five universes', async ({ page }) => {
    await gotoTitle(page);

    const roster = await page.evaluate(() => window.STICKVERSE?.roster ?? []);
    expect(roster, 'STICKVERSE.roster should mirror ALL_FIGHTER_SPECS').toHaveLength(25);
    expect(new Set(roster.map((fighter) => fighter.universe))).toEqual(new Set(UNIVERSES));
  });
});
