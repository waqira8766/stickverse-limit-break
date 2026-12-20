import { expect } from './helpers';
import { gotoTitle, requireUi, test } from './helpers';

test.describe('roster', () => {
  test.beforeEach(async ({ page }) => {
    await gotoTitle(page);
    // GameUI mounting is explicitly in flight (orchestrator); skip with reason
    // until `.sv-ui` exists, then these assertions run as-is.
    await requireUi(page);

    // Title → match format → fighter select.
    await page.locator('[data-action="versus"]').first().click();
    await expect(page.locator('.sv-ui')).toHaveAttribute('data-screen', 'mode');
    await page.locator('[data-action="mode-continue"]').click();
    await expect(page.locator('.sv-ui')).toHaveAttribute('data-screen', 'select');
  });

  test('renders 25 roster cards', async ({ page }) => {
    // The 25-fighter roster wiring is explicitly in flight; until then the
    // select screen only renders the two handcrafted fighters and this fails
    // as a known blocker rather than being silenced.
    await expect(page.locator('.sv-roster-card')).toHaveCount(25);

    // Every card must map back to a real roster spec.
    const cardIds = await page.locator('.sv-roster-card').evaluateAll((cards) =>
      cards.map((card) => card.getAttribute('data-id')),
    );
    const rosterIds = await page.evaluate(() => window.STICKVERSE?.roster.map((f) => f.id) ?? []);
    expect(new Set(cardIds)).toEqual(new Set(rosterIds));
  });

  test('exposes the five universe groups/filters on the select screen', async ({ page }) => {
    // Selector is intentionally attribute-based (`[data-universe]`): the
    // universe filter/group markup is being wired now, and any flavor of it
    // (filter bar, group headers, sectioned roster) carries the universe id.
    const universes = await page.evaluate(() => {
      const values = new Set<string>();
      for (const el of document.querySelectorAll('[data-screen-el="select"] [data-universe]')) {
        const value = el.getAttribute('data-universe');
        if (value) values.add(value);
      }
      return [...values].sort();
    });
    // The select screen also exposes an ALL filter alongside the five universes.
    expect(universes).toEqual(['all', 'bleach', 'dragonball', 'jojo', 'naruto', 'onepiece']);
  });

  test('selecting two fighters and starting reaches battle with a visible HUD', async ({ page }) => {
    test.setTimeout(240_000);
    // Pick the first roster card for P1...
    const p1Card = page.locator('.sv-roster-card').first();
    await p1Card.click();
    await expect(p1Card).toHaveAttribute('aria-checked', 'true');

    // ...and a rival choice that differs from P1.
    const p1Id = await p1Card.getAttribute('data-id');
    const rivalIds = await page
      .locator('.sv-rival-choice')
      .evaluateAll((choices) => choices.map((choice) => choice.getAttribute('data-id')));
    const rivalId = rivalIds.find((id) => id && id !== p1Id);
    expect(rivalId, 'a second, different fighter must be selectable as the rival').toBeTruthy();
    const rivalChoice = page.locator(`.sv-rival-choice[data-id="${rivalId}"]`);
    await rivalChoice.click();
    await expect(rivalChoice).toHaveAttribute('aria-checked', 'true');

    await page.locator('[data-action="select-start"]').click();

    // VS overlay auto-dismisses (instant under reduced motion); the HUD must
    // be visible and bound once the battle screen takes over.
    const ui = page.locator('.sv-ui');
    await expect(ui).toHaveAttribute('data-screen', 'battle');
    await expect(page.locator('[data-screen-el="battle"]')).toHaveClass(/is-active/);
    await expect(page.locator('.sv-hud')).toHaveClass(/is-visible/, { timeout: 30_000 });
    await expect(page.locator('.sv-hud')).toBeVisible();

    // The match itself must be live.
    await expect
      .poll(() => page.evaluate(() => window.STICKVERSE?.snapshot().phase), { timeout: 45_000 })
      .toBe('fight');
  });
});
