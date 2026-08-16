import { defineConfig } from 'vitest/config';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

// __dirname does not exist in an ESM config, so it is derived from the module
// URL. Using it directly is what triggered Vite's CommonJS loader warning.
const root = dirname(fileURLToPath(import.meta.url));

export default defineConfig({
  test: {
    environment: 'node',
    include: ['src/**/*.test.ts', 'src/**/*.test.tsx'],
  },
  resolve: {
    alias: { '@': resolve(root, 'src') },
  },
});
