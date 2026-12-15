import { defineConfig } from 'astro/config';

export default defineConfig({
  output: 'static',
  site: 'https://micpro-powerpack.yigit35.workers.dev',
  build: {
    assets: '_astro',
  },
  vite: {
    build: {
      target: 'es2022',
    },
  },
});
