const REPO = 'yigitkonur/insta360-mic-pro-mac';
const SITE_ORIGIN = 'https://insta360micpro.com';
const LATEST_META_URL = `https://github.com/${REPO}/releases/latest/download/release-meta.json`;
const LATEST_APPCAST_URL = `https://github.com/${REPO}/releases/latest/download/appcast.xml`;
const GITHUB_API_LATEST = `https://api.github.com/repos/${REPO}/releases/latest`;
const RELEASES_LATEST_URL = `https://github.com/${REPO}/releases/latest`;
const ALLOWED_DMG_PREFIX = `https://github.com/${REPO}/releases/download/`;

const FALLBACK_RELEASE: LatestReleaseMeta = {
  version: '1.3.1',
  tag: 'v1.3.1',
  dmgUrl: `${ALLOWED_DMG_PREFIX}v1.3.1/Mic-Pro-Powerpack-v1.3.1.dmg`,
  dmgFilename: 'Mic-Pro-Powerpack-v1.3.1.dmg',
  dmgSizeBytes: 5543804,
  dmgSizeLabel: '5.5 MB',
  releaseNotesUrl: `https://github.com/${REPO}/releases/tag/v1.3.1`,
  appcastUrl: `${SITE_ORIGIN}/appcast.xml`,
  publishedAt: '',
  source: 'fallback',
};

interface LatestReleaseMeta {
  version: string;
  tag: string;
  dmgUrl: string;
  dmgFilename: string;
  dmgSizeBytes: number;
  dmgSizeLabel: string;
  releaseNotesUrl: string;
  appcastUrl: string;
  publishedAt: string;
  source?: string;
}

interface AssetBinding {
  fetch(input: Request | string): Promise<Response>;
}

interface WorkerEnv {
  ASSETS: AssetBinding;
}

interface WorkerCtx {
  waitUntil(promise: Promise<unknown>): void;
}

interface CfCache {
  match(request: Request): Promise<Response | undefined>;
  put(request: Request, response: Response): Promise<void>;
}

function getDefaultCache(): CfCache | null {
  const storage = (globalThis as unknown as { caches?: { default?: CfCache } }).caches;
  return storage?.default ?? null;
}

function formatSizeMb(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return FALLBACK_RELEASE.dmgSizeLabel;
  return `${(bytes / 1_000_000).toFixed(1)} MB`;
}

function isTrustedDmgUrl(url: unknown): url is string {
  return typeof url === 'string' && url.startsWith(ALLOWED_DMG_PREFIX) && url.endsWith('.dmg');
}

async function fetchLatestReleaseMeta(ctx: WorkerCtx): Promise<LatestReleaseMeta> {
  const cache = getDefaultCache();
  const cacheKey = new Request(`${SITE_ORIGIN}/__cache/latest-release-v4.json`, { method: 'GET' });

  if (cache) {
    const cached = await cache.match(cacheKey);
    if (cached) {
      try {
        const parsed = (await cached.json()) as LatestReleaseMeta;
        if (parsed && isTrustedDmgUrl(parsed.dmgUrl) && parsed.version) {
          return parsed;
        }
      } catch {
        // Ignore corrupt cache entry and refresh below.
      }
    }
  }

  let resolved: LatestReleaseMeta | null = null;

  // Primary: direct release-meta.json uploaded by CI/CD (bypasses GitHub REST API 60/hr IP cap).
  try {
    const metaRes = await fetch(LATEST_META_URL, {
      redirect: 'follow',
      headers: {
        'User-Agent': 'MicProPowerpack-Website/1.1',
        Accept: 'application/json',
      },
    });
    if (metaRes.ok) {
      const raw = (await metaRes.json()) as Partial<LatestReleaseMeta>;
      if (raw && typeof raw.version === 'string' && isTrustedDmgUrl(raw.dmgUrl)) {
        const sizeBytes = typeof raw.dmgSizeBytes === 'number' ? raw.dmgSizeBytes : 0;
        const tag = typeof raw.tag === 'string' && raw.tag ? raw.tag : `v${raw.version}`;
        resolved = {
          version: raw.version,
          tag,
          dmgUrl: raw.dmgUrl,
          dmgFilename:
            typeof raw.dmgFilename === 'string' && raw.dmgFilename
              ? raw.dmgFilename
              : `Mic-Pro-Powerpack-${tag}.dmg`,
          dmgSizeBytes: sizeBytes,
          dmgSizeLabel:
            typeof raw.dmgSizeLabel === 'string' && raw.dmgSizeLabel
              ? raw.dmgSizeLabel
              : formatSizeMb(sizeBytes),
          releaseNotesUrl:
            typeof raw.releaseNotesUrl === 'string' &&
            raw.releaseNotesUrl.startsWith(`https://github.com/${REPO}/releases/`)
              ? raw.releaseNotesUrl
              : `https://github.com/${REPO}/releases/tag/${tag}`,
          appcastUrl: `${SITE_ORIGIN}/appcast.xml`,
          publishedAt: typeof raw.publishedAt === 'string' ? raw.publishedAt : '',
          source: 'release-meta',
        };
      }
    }
  } catch {
    // Fall through to GitHub REST API.
  }

  // Secondary fallback: GitHub Releases API (covers older releases without release-meta.json).
  if (!resolved) {
    try {
      const apiRes = await fetch(GITHUB_API_LATEST, {
        headers: {
          'User-Agent': 'MicProPowerpack-Website/1.1',
          Accept: 'application/vnd.github+json',
        },
      });
      if (apiRes.ok) {
        const gh = (await apiRes.json()) as {
          tag_name?: string;
          html_url?: string;
          published_at?: string;
          assets?: Array<{ name?: string; size?: number; browser_download_url?: string }>;
        };
        const dmg = gh.assets?.find(
          (a) => typeof a.name === 'string' && a.name.endsWith('.dmg') && isTrustedDmgUrl(a.browser_download_url),
        );
        if (dmg && isTrustedDmgUrl(dmg.browser_download_url)) {
          const tag = gh.tag_name || FALLBACK_RELEASE.tag;
          const version = tag.replace(/^v/i, '');
          const bytes = typeof dmg.size === 'number' ? dmg.size : 0;
          resolved = {
            version,
            tag,
            dmgUrl: dmg.browser_download_url,
            dmgFilename: dmg.name || `Mic-Pro-Powerpack-${tag}.dmg`,
            dmgSizeBytes: bytes,
            dmgSizeLabel: formatSizeMb(bytes),
            releaseNotesUrl:
              typeof gh.html_url === 'string' && gh.html_url.startsWith(`https://github.com/${REPO}/releases/`)
                ? gh.html_url
                : `https://github.com/${REPO}/releases/tag/${tag}`,
            appcastUrl: `${SITE_ORIGIN}/appcast.xml`,
            publishedAt: typeof gh.published_at === 'string' ? gh.published_at : '',
            source: 'github-api',
          };
        }
      }
    } catch {
      // Fall through to static resilience fallback.
    }
  }

  const finalMeta = resolved ?? FALLBACK_RELEASE;

  if (cache && resolved) {
    const toStore = new Response(JSON.stringify(finalMeta), {
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'public, max-age=60',
      },
    });
    ctx.waitUntil(cache.put(cacheKey, toStore));
  }

  return finalMeta;
}

async function fetchValidAppcastXml(url: string): Promise<string | null> {
  try {
    const res = await fetch(url, {
      redirect: 'follow',
      headers: {
        'User-Agent': 'MicProPowerpack-SparkleProxy/1.3',
        Accept: 'application/xml, text/xml;q=0.9, */*;q=0.1',
      },
    });
    if (!res.ok) return null;
    const xml = await res.text();
    if (!xml.includes('<rss') || !xml.includes('sparkle:edSignature=')) return null;
    return xml;
  } catch {
    return null;
  }
}

async function fetchAppcastViaGitHubApi(): Promise<string | null> {
  try {
    const apiRes = await fetch(GITHUB_API_LATEST, {
      headers: {
        'User-Agent': 'MicProPowerpack-SparkleProxy/1.3',
        Accept: 'application/vnd.github+json',
      },
    });
    if (!apiRes.ok) return null;
    const gh = (await apiRes.json()) as {
      assets?: Array<{ name?: string; browser_download_url?: string }>;
    };
    const asset = gh.assets?.find(
      (a) =>
        a.name === 'appcast.xml' &&
        typeof a.browser_download_url === 'string' &&
        a.browser_download_url.startsWith(ALLOWED_DMG_PREFIX),
    );
    if (!asset?.browser_download_url) return null;
    return fetchValidAppcastXml(asset.browser_download_url);
  } catch {
    return null;
  }
}

async function handleAppcast(request: Request, ctx: WorkerCtx): Promise<Response> {
  const cache = getDefaultCache();
  const cacheKey = new Request(`${SITE_ORIGIN}/__cache/appcast-v4.xml`, { method: 'GET' });
  const lastGoodKey = new Request(`${SITE_ORIGIN}/__cache/appcast-lastgood-v4.xml`, { method: 'GET' });

  if (cache) {
    const cached = await cache.match(cacheKey);
    if (cached) {
      if (request.method === 'HEAD') {
        return new Response(null, { status: cached.status, headers: cached.headers });
      }
      return cached;
    }
  }

  let xml = await fetchValidAppcastXml(LATEST_APPCAST_URL);
  if (!xml) {
    await new Promise((resolve) => setTimeout(resolve, 350));
    xml = await fetchValidAppcastXml(LATEST_APPCAST_URL);
  }
  if (!xml) {
    xml = await fetchAppcastViaGitHubApi();
  }

  if (!xml) {
    if (cache) {
      const stale = await cache.match(lastGoodKey);
      if (stale) {
        const staleHeaders = new Headers(stale.headers);
        staleHeaders.set('Cache-Control', 'public, max-age=30');
        if (request.method === 'HEAD') {
          return new Response(null, { status: 200, headers: staleHeaders });
        }
        return new Response(await stale.text(), { status: 200, headers: staleHeaders });
      }
    }
    return new Response('Upstream Sparkle appcast is temporarily unavailable.', {
      status: 502,
      headers: { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' },
    });
  }

  const headers = new Headers({
    'Content-Type': 'application/xml; charset=utf-8',
    'Cache-Control': 'public, max-age=60, stale-while-revalidate=600',
    'X-Content-Type-Options': 'nosniff',
  });

  const response = new Response(xml, { status: 200, headers });
  if (cache) {
    ctx.waitUntil(cache.put(cacheKey, response.clone()));
    const lastGoodHeaders = new Headers(headers);
    lastGoodHeaders.set('Cache-Control', 'public, max-age=86400');
    ctx.waitUntil(cache.put(lastGoodKey, new Response(xml, { status: 200, headers: lastGoodHeaders })));
  }
  if (request.method === 'HEAD') {
    return new Response(null, { status: 200, headers });
  }
  return response;
}

export default {
  async fetch(request: Request, env: WorkerEnv, ctx: WorkerCtx): Promise<Response> {
    const url = new URL(request.url);
    const pathname = url.pathname.replace(/\/+$/, '') || '/';

    if (pathname === '/download') {
      const meta = await fetchLatestReleaseMeta(ctx);
      return new Response(null, {
        status: 302,
        headers: {
          Location: meta.dmgUrl,
          'Cache-Control': 'public, max-age=60',
        },
      });
    }

    if (pathname === '/releases') {
      return new Response(null, {
        status: 302,
        headers: {
          Location: RELEASES_LATEST_URL,
          'Cache-Control': 'public, max-age=300',
        },
      });
    }

    if (pathname === '/appcast.xml') {
      return handleAppcast(request, ctx);
    }

    if (pathname === '/api/latest-release') {
      const meta = await fetchLatestReleaseMeta(ctx);
      const headers = new Headers({
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'public, max-age=60, stale-while-revalidate=600',
        'X-Content-Type-Options': 'nosniff',
      });
      if (request.method === 'HEAD') {
        return new Response(null, { status: 200, headers });
      }
      return new Response(JSON.stringify(meta), { status: 200, headers });
    }

    return env.ASSETS.fetch(request);
  },
};
