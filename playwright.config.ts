import { existsSync } from 'node:fs';
import process from 'node:process';
import { defineConfig } from '@playwright/test';

/**
 * Port policy: this repo is developed in parallel worktrees on one host, and
 * several of them run `vite --port 5173`. With `reuseExistingServer` Playwright
 * would silently test ANOTHER worktree's code, so specs here use a dedicated
 * port (overridable via STICKVERSE_E2E_PORT) and `--strictPort` so a collision
 * fails loudly instead of serving the wrong tree.
 */
const PORT = Number(process.env.STICKVERSE_E2E_PORT ?? 5199);
const BASE_URL = `http://127.0.0.1:${PORT}`;

/**
 * CI runners here have no GPU. Headless Chromium only exposes a WebGL2 context
 * through SwiftShader, which three r186 requires. Presentation-only: the
 * deterministic simulation never branches on renderer capabilities.
 */
const GPULESS_ARGS = [
  '--use-gl=angle',
  '--use-angle=swiftshader',
  '--enable-unsafe-swiftshader',
  '--disable-dev-shm-usage',
  '--no-sandbox',
];

// Honor an explicit PLAYWRIGHT_BROWSERS_PATH; fall back to the preinstalled
// browser cache when $HOME does not point at /root on this runner.
if (!process.env.PLAYWRIGHT_BROWSERS_PATH && existsSync('/root/.cache/ms-playwright')) {
  process.env.PLAYWRIGHT_BROWSERS_PATH = '/root/.cache/ms-playwright';
}

export default defineConfig({
  testDir: 'tests/e2e',
  outputDir: 'test-results',
  // Boot compiles WASM physics and warms SwiftShader on a busy 4-core runner;
  // 60s boot SLA + page setup must fit inside the per-test timeout.
  timeout: 120_000,
  expect: { timeout: 15_000 },
  forbidOnly: Boolean(process.env.CI),
  retries: process.env.CI ? 1 : 0,
  // One worker: every page runs a full WebGL2 software-rasterized match, and
  // this runner oversubscribes easily with parallel agent sessions.
  workers: 1,
  reporter: [['list']],
  use: {
    baseURL: BASE_URL,
    headless: true,
    viewport: { width: 1280, height: 720 },
    deviceScaleFactor: 1,
    // Reduced motion is an app-supported accessibility path (instant wipes,
    // shorter VS/results transitions) and makes UI timing assertions stable.
    reducedMotion: 'reduce',
    actionTimeout: 15_000,
    navigationTimeout: 60_000,
    launchOptions: { args: GPULESS_ARGS },
    screenshot: 'only-on-failure',
    trace: 'retain-on-failure',
  },
  webServer: {
    // Vite's optional esbuild binary is sandboxed in this environment; point
    // the dev server at the approved copy in /tmp/opencode.
    command: `ESBUILD_BINARY_PATH=/tmp/opencode/esbuild node node_modules/vite/bin/vite.js --host 127.0.0.1 --port ${PORT} --strictPort`,
    url: BASE_URL,
    reuseExistingServer: true,
    timeout: 180_000,
    stdout: 'ignore',
    stderr: 'pipe',
  },
});
