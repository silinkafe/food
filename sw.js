// عامل خدمة نسخة معجنات وحدها: يتيح التثبيت على الهاتف، ولا يخزّن بيانات الطلبات.
// النسختان (قهوة/معجنات) على نفس النطاق silinkafe.github.io، لذا الكاش هنا
// ببادئة خاصة ولا يحذف كاش النسخة الأخرى ولا يخدم صفحاتها أبداً.
const CACHE = 'silin-food-v5';
const CACHE_PREFIX = 'silin-food-';
const LEGACY_CACHES = ["silinkafe-food-v3"];
const SCOPE_PATH = new URL('./', self.location.href).pathname; // /food/ وحدها
const ASSETS = ['./', './index.html', './admin.html', './delivery.html', './cafe.css', './cafe.js', './config.js', './pwa.js', './qr.js'];
self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(ASSETS)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((keys) => Promise.all(
    keys.filter((k) => k !== CACHE && (k.startsWith(CACHE_PREFIX) || LEGACY_CACHES.includes(k)))
        .map((k) => caches.delete(k))
  )).then(() => self.clients.claim()));
});
self.addEventListener('fetch', (e) => {
  if (e.request.method !== 'GET') return;
  const url = new URL(e.request.url);
  if (url.origin !== self.location.origin) return; // قاعدة البيانات والخطوط من الشبكة دائماً
  if (!url.pathname.startsWith(SCOPE_PATH)) return; // صفحات النسخة الأخرى ليست من شأنه
  e.respondWith(
    fetch(e.request).then((res) => {
      const copy = res.clone();
      caches.open(CACHE).then((c) => c.put(e.request, copy));
      return res;
    }).catch(() => caches.open(CACHE).then((c) => c.match(e.request)))
  );
});
