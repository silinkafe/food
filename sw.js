// عامل خدمة بسيط: يتيح تثبيت الواجهات على الهاتف، ولا يخزّن بيانات الطلبات.
const CACHE = 'silinkafe-food-v3';
const ASSETS = ['./', './index.html', './admin.html', './delivery.html', './cafe.css', './cafe.js', './config.js', './pwa.js', './qr.js'];
self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(ASSETS)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', (e) => {
  if (e.request.method !== 'GET') return;
  const url = new URL(e.request.url);
  if (url.origin !== self.location.origin) return; // قاعدة البيانات والخطوط من الشبكة دائماً
  e.respondWith(
    fetch(e.request).then((res) => {
      const copy = res.clone();
      caches.open(CACHE).then((c) => c.put(e.request, copy));
      return res;
    }).catch(() => caches.match(e.request))
  );
});
