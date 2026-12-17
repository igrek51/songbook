// Songbook v2 offline-first PWA service worker.
// Cache version & precache list are stamped at deploy time by scripts/sync_pwa_to_api.py.
const CACHE_NAME = 'songbook-pwa-__SW_VERSION__';
const PRECACHE_URLS = __SW_PRECACHE_URLS__;

const NETWORK_FIRST_SUFFIXES = [
  '/app/',
  'index.html',
  'flutter_bootstrap.js',
  'manifest.json',
  'FontManifest.json',
  'AssetManifest.json',
  'AssetManifest.bin.json',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) =>
      Promise.allSettled(
        PRECACHE_URLS.map((url) =>
          cache.add(new Request(url, { cache: 'reload' }))
        )
      )
    )
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(
        keys
          .filter((key) => key.startsWith('songbook-pwa-') && key !== CACHE_NAME)
          .map((key) => caches.delete(key))
      )
    ).then(() => self.clients.claim())
  );
});

function isNetworkFirst(pathname) {
  return NETWORK_FIRST_SUFFIXES.some((s) => pathname.endsWith(s));
}

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;

  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  if (!url.pathname.startsWith('/app/') && url.pathname !== '/app') return;

  if (req.mode === 'navigate' || isNetworkFirst(url.pathname)) {
    const isOAuthCallback =
      url.searchParams.has('code') || url.searchParams.has('state');
    event.respondWith(
      fetch(req)
        .then((resp) => {
          if (resp && resp.ok && !isOAuthCallback) {
            const copy = resp.clone();
            const cacheKey = req.mode === 'navigate' ? './index.html' : req;
            caches.open(CACHE_NAME).then((cache) => cache.put(cacheKey, copy));
          }
          return resp;
        })
        .catch(() =>
          caches.match(req, { ignoreSearch: true }).then((cached) =>
            cached || caches.match('./index.html')
          )
        )
    );
    return;
  }

  event.respondWith(
    caches.match(req).then((cached) => {
      if (cached) return cached;
      return fetch(req).then((resp) => {
        if (resp && resp.ok) {
          const copy = resp.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(req, copy));
        }
        return resp;
      });
    })
  );
});
