// 自己的檔案：先抓最新版，離線才用快取。Firebase 套件版本固定：直接用快取。
const CACHE = 'chores-v2';
const SHELL = ['./', 'style.css', 'app.js', 'store.js', 'logic.js', 'config.js', 'manifest.webmanifest', 'icons/dog-180.png', 'icons/dog-192.png', 'icons/dog-512.png', 'icons/dog-maskable-512.png'];
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => clients.claim())));
const put = async (req, res) => { if (res.ok) await (await caches.open(CACHE)).put(req, res.clone()); return res; };
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET') return;
  if (u.origin === location.origin) e.respondWith(fetch(e.request).then(r => put(e.request, r)).catch(async () =>
    await caches.match(e.request, { ignoreSearch: true }) || (e.request.mode === 'navigate' ? caches.match('./') : Response.error())));
  else if (u.href.startsWith('https://www.gstatic.com/firebasejs/')) e.respondWith(caches.match(e.request).then(r => r || fetch(e.request).then(x => put(e.request, x))));
});
