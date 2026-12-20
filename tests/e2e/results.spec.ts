import { expect } from './helpers';
import { expectNoPageErrors, forceMatchWin, gotoBattle, requireUi, test } from './helpers';

test.describe('results / rematch', () => {
  // ShowResults is driven by the GameUI matchEnd binding, which is part of the
  // GameUI/HUD mounting the orchestrator is wiring now; skip with reason until
  // `.sv-ui` exists, then these assertions run as-is.
  test.beforeEach(async ({ page }) => {
    await gotoBattle(page);
    await requireUi(page);
  });

  test('forceWin reaches the results screen declaring the winner', async ({ page }) => {
    test.setTimeout(240_000);
    await forceMatchWin(page, 0);

    const ui = page.locator('.sv-ui');
    await expect(ui).toHaveAttribute('data-screen', 'results', { timeout: 30_000 });
    const results = page.locator('[data-screen-el="results"]');
    await expect(results).toHaveClass(/is-active/);
    await expect(results).toBeVisible();

    await expect(page.locator('[data-result-title]')).toContainText(/WINS/i);
    // Winner is side 0 → the results header credits player one.
    await expect(page.locator('[data-result-eyebrow]')).toContainText(/PLAYER ONE/i);
    await expect(page.locator('[data-result-score]')).toHaveText(/2\s*—\s*\d/);
  });

  test('rematch from results returns to a live battle with HUD', async ({
    page,
    pageErrors,
    consoleErrors,
  }) => {
    test.setTimeout(240_000);
    await forceMatchWin(page, 0);
    await expect(page.locator('.sv-ui')).toHaveAttribute('data-screen', 'results', {
      timeout: 30_000,
    });

    await page.locator('[data-action="results-rematch"]').click();

    const ui = page.locator('.sv-ui');
    await expect(ui).toHaveAttribute('data-screen', 'battle');
    await expect(page.locator('.sv-hud')).toHaveClass(/is-visible/, { timeout: 30_000 });
    await expect
      .poll(
        async () => {
          const state = await page.evaluate(() => window.STICKVERSE?.snapshot() ?? null);
          return state ? `${state.phase}:${state.round}` : 'none';
        },
        { timeout: 45_000, message: 'rematch must restart a live round 1 fight' },
      )
      .toBe('fight:1');

    expectNoPageErrors(pageErrors, consoleErrors);
  });
});
