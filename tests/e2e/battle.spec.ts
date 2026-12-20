import { expect } from './helpers';
import { expectNoPageErrors, gotoBattle, requireUi, snapshot, test, waitForPhase } from './helpers';

test.describe('battle (simulation layer)', () => {
  // These run against the bare foundation through the window.STICKVERSE debug
  // API: no DOM UI required, no determinism rules violated.
  test('fixed-step sim runs, pause freezes ticks and resume continues them', async ({
    page,
    pageErrors,
    consoleErrors,
  }) => {
    await gotoBattle(page);
    await waitForPhase(page, 'fight', { timeout: 30_000 });

    const before = (await snapshot(page)).tick;
    expect(before, 'fight-phase ticks must advance').toBeGreaterThan(0);

    await page.evaluate(() => window.STICKVERSE?.pause(true));
    // Stability check: the tick must be identical across a real gap of time.
    await expect
      .poll(
        async () => {
          const a = (await snapshot(page)).tick;
          await page.waitForTimeout(250);
          const b = (await snapshot(page)).tick;
          return a === b && b > 0 ? 'frozen' : 'moving';
        },
        { timeout: 15_000, message: 'paused simulation must stop advancing ticks' },
      )
      .toBe('frozen');

    await page.evaluate(() => window.STICKVERSE?.pause(false));
    await expect
      .poll(async () => (await snapshot(page)).tick, {
        timeout: 15_000,
        message: 'resumed simulation must continue advancing ticks',
      })
      .toBeGreaterThan(before);

    expectNoPageErrors(pageErrors, consoleErrors);
  });

  test('meter writes reach the fighters and forceWin ends the match', async ({ page }) => {
    // Two forced rounds ≈ 12s of sim time plus rematch, before any CPU contention.
    test.setTimeout(240_000);
    await gotoBattle(page);
    await waitForPhase(page, 'fight', { timeout: 30_000 });

    await page.evaluate(() => window.STICKVERSE?.setMeter(0, 77));
    await expect
      .poll(async () => (await snapshot(page)).fighters[0].meter, {
        timeout: 15_000,
        message: 'setMeter should clamp/apply on fighter 0',
      })
      .toBe(77);

    await forceMatchWin(page, 0);
    const state = await snapshot(page);
    expect(state.phase).toBe('matchEnd');
    expect(state.fighters[0].roundsWon ?? 0).toBeGreaterThanOrEqual(2);

    // rematch() restarts from round 1 via startMatch(matchConfig).
    await page.evaluate(() => window.STICKVERSE?.rematch());
    await expect
      .poll(
        async () => {
          const next = await snapshot(page);
          return next.phase === 'fight' && next.round === 1 && next.tick > 0;
        },
        { timeout: 45_000, message: 'rematch must restart a live round 1' },
      )
      .toBe(true);
  });
});

test.describe('battle (HUD + pause overlay)', () => {
  test.beforeEach(async ({ page }) => {
    await gotoBattle(page);
    // GameUI/HUD mounting is explicitly in flight (orchestrator); skip with
    // reason until `.sv-ui` exists, then these assertions run as-is.
    await requireUi(page);
  });

  test('HUD becomes visible and bars mirror simulation state', async ({ page }) => {
    await expect(page.locator('.sv-hud')).toHaveClass(/is-visible/, { timeout: 30_000 });

    // KI bar mirrors setMeter through the HUD update loop.
    await page.evaluate(() => window.STICKVERSE?.setMeter(0, 100));
    await expect
      .poll(
        () => page.getAttribute('[data-side="p1"] [data-ki]', 'aria-valuenow'),
        { timeout: 15_000, message: 'P1 KI progressbar should track the simulated meter' },
      )
      .toBe('100');

    // forceWin empties P2 health; the P2 health bar must follow.
    await forceMatchWin(page, 0);
    await expect
      .poll(
        () => page.getAttribute('[data-side="p2"] [data-hp]', 'aria-valuenow'),
        { timeout: 15_000, message: 'P2 health bar should drop to zero on KO' },
      )
      .toBe('0');
  });

  test('pause button opens the pause overlay and resume returns to the fight', async ({ page }) => {
    test.setTimeout(180_000);
    await waitForPhase(page, 'fight', { timeout: 45_000 });

    const pauseButton = page.locator('[data-pause-btn]');
    await expect(pauseButton).toBeVisible({ timeout: 30_000 });
    await pauseButton.click();

    const pauseOverlay = page.locator('[data-pause]');
    await expect(pauseOverlay).toBeVisible();
    await expect(page.locator('.sv-ui')).toHaveAttribute('data-paused', 'true');

    await page.locator('[data-action="pause-resume"]').click();
    await expect(pauseOverlay).toBeHidden();
    await expect(page.locator('.sv-ui')).toHaveAttribute('data-paused', 'false');
  });

  test('fullscreen button exists and toggling it does not error', async ({
    page,
    pageErrors,
    consoleErrors,
  }) => {
    const fullscreen = page.locator('[data-fs-btn]');
    await expect(fullscreen).toBeAttached();
    await expect(fullscreen).toHaveAttribute('aria-label', 'Enter fullscreen');
    // Headless fullscreen engagement is environment-dependent; assert the
    // control works without throwing, not the fullscreen state itself.
    await fullscreen.click();
    expectNoPageErrors(pageErrors, consoleErrors);
  });
});
