import type { APIRoute } from 'astro';
import { renderLlms } from '../steering/texts';

export const GET: APIRoute = () =>
  new Response(renderLlms(), { headers: { 'Content-Type': 'text/markdown; charset=utf-8' } });
