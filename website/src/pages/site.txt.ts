import type { APIRoute } from 'astro';
import { renderSite } from '../steering/texts';

export const GET: APIRoute = () =>
  new Response(renderSite(), { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
