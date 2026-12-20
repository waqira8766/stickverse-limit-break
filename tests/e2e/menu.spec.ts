import { expect } from './helpers';
import { gotoTitle, requireUi, test } from './helpers';

test.describe('menu', () => {
  test.beforeEach(async ({ page }) => {
    await gotoTitle(page);
    // GameUI mounting is explicitly in flight (orchestrator); skip with reason
    // until `.sv-ui` exists, then these assertions run as-is.
    await requireUi(page);
  });

  test('title screen is the first screen inside a single UI root', async ({ page }) => {
    const ui = page.locator('.sv-ui');
    await expect(ui).toHaveCount(1);

    const title = page.locator('[data-screen-el="title"]');
    await expect(title).toHaveClass(/is-active/);
    await expect(title).toBeVisible();
    await expect(ui).toHaveAttribute('data-screen', 'title');

    // Exactly one screen is active at a time.
    const activeScreens = await page.locator('[data-screen-el].is-active').count();
    expect(activeScreens, 'only the active screen may be displayed').toBe(1);
  });

  test('VERSUS opens the match-format screen', async ({ page }) => {
    await page.locator('[data-action="versus"]').first().click();

    const ui = page.locator('.sv-ui');
    await expect(ui).toHaveAttribute('data-screen', 'mode');
    await expect(page.locator('[data-screen-el="mode"]')).toHaveClass(/is-active/);
    await expect(page.locator('.sv-mode-choice[data-mode="cpu"]')).toBeVisible();
    await expect(page.locator('.sv-mode-choice[data-mode="local"]')).toBeVisible();

    // CHOOSE FIGHTERS continues into fighter select.
    await page.locator('[data-action="mode-continue"]').click();
    await expect(ui).toHaveAttribute('data-screen', 'select');
    await expect(page.locator('[data-screen-el="select"]')).toHaveClass(/is-active/);
  });
});
