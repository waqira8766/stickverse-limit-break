import { expect } from './helpers';
import { expectNoPageErrors, gotoBattle, requireUi, test } from './helpers';

test.describe('battle on a touch device (844×390 landscape)', () => {
  // 844×390 is the QA-checklist mobile-landscape target from AGENTS.md.
  test.use({ viewport: { width: 844, height: 390 }, hasTouch: true });

  test.beforeEach(async ({ page }) => {
    await gotoBattle(page);
    // GameUI/TouchControls mounting is explicitly in flight (orchestrator);
    // skip with reason until `.sv-ui` exists, then these assertions run as-is.
    await requireUi(page);
  });

  test('touch overlay appears during the match', async ({ page }) => {
    test.setTimeout(180_000);
    await expect(page.locator('.sv-ui')).toHaveAttribute('data-screen', 'battle');

    // Touch controls are revealed only once the VS overlay has closed; the
    // visibility class is the app's own contract (`.sv-touch.is-visible`).
    const touch = page.locator('.sv-touch');
    await expect(touch).toHaveClass(/is-visible/, { timeout: 30_000 });
    await expect(touch).toBeVisible();

    // Core cluster: stick + core actions must be present for playability.
    await expect(touch.locator('[data-stick]')).toBeVisible();
    await expect(touch.locator('.sv-touch__btn--core').first()).toBeVisible();
  });

  test('fullscreen control is available on the touch layout', async ({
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
