import { defineConfig } from 'astro/config';

export default defineConfig({
  output: 'static',
  site: 'https://insta360micpro.com',
  build: {
    assets: '_astro',
  },
  vite: {
    build: {
      target: 'es2022',
    },
  },
});
