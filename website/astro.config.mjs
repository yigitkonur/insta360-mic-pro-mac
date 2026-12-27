import { defineConfig } from 'astro/config';
import sitemap from '@astrojs/sitemap';

export default defineConfig({
  output: 'static',
  site: 'https://insta360micpro.com',
  integrations: [sitemap()],
  build: {
    assets: '_astro',
  },
  vite: {
    build: {
      target: 'es2022',
    },
  },
});
