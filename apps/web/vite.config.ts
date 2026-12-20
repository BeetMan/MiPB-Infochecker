import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

const workspaceRoot = fileURLToPath(new URL('../..', import.meta.url));

export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    host: '127.0.0.1',
    fs: { allow: [workspaceRoot] },
  },
  preview: { port: 4173, host: '127.0.0.1' },
  optimizeDeps: { exclude: ['@mipb/protocol'] },
  build: { target: 'es2022', sourcemap: true },
});
