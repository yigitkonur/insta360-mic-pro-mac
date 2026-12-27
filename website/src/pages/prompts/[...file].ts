import type { APIRoute, GetStaticPaths } from 'astro';
import { PUBLISHED } from '../../steering/pinned';

export const getStaticPaths = (() =>
  Object.entries(PUBLISHED).map(([path, text]) => ({
    params: { file: path.replace('/prompts/', '') },
    props: { text },
  }))) satisfies GetStaticPaths;

export const GET: APIRoute<{ text: string }> = ({ props }) =>
  new Response(props.text, { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
