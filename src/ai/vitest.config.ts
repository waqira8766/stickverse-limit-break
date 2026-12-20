import { defineConfig } from 'vitest/config';

export default defineConfig({
  root: new URL('../..', import.meta.url).pathname,
  test: {
    environment: 'node',
    include: ['src/ai/AI.test.ts', 'src/ai/_smoke.test.ts', 'src/ai/_audit.test.ts'],
  },
});
