/* 离线缓存：仅缓存应用外壳，素材按需走网络缓存 */
const CACHE = 'tb-ios-v1';
const SHELL = [
  'index.html', 'css/style.css', 'js/sfx.js', 'js/assets.js', 'js/gallery.js', 'js/game.js', 'js/main.js',
  'manifest.webmanifest', 'assets/icon-180.png'
];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).catch(() => {}));
  self.skipWaiting();
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(keys =>
    Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))
  ));
  self.clients.claim();
});

self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET') return;
  // 素材图片走 cache-first
  if (url.pathname.includes('/Assets/Extracted/')) {
    e.respondWith(
      caches.match(e.request).then(hit => hit || fetch(e.request).then(res => {
        const copy = res.clone();
        caches.open(CACHE).then(c => c.put(e.request, copy));
        return res;
      }).catch(() => hit))
    );
    return;
  }
  e.respondWith(caches.match(e.request).then(hit => hit || fetch(e.request)));
});