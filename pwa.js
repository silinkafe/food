// تسجيل عامل الخدمة وزر «تثبيت على الهاتف» للإدارة والتوصيل.
(function () {
  if ('serviceWorker' in navigator) {
    window.addEventListener('load', function () {
      navigator.serviceWorker.register('sw.js', { scope: './' }) /* نطاق هذه النسخة وحدها */.catch(function () {});
    });
  }
  var showInstall = /admin\.html|delivery\.html/.test(location.pathname);
  if (!showInstall) return;
  if (window.matchMedia('(display-mode: standalone)').matches) return; // مثبتة أصلاً
  var deferred = null;
  var btn = document.createElement('button');
  btn.type = 'button';
  btn.textContent = '📲 تثبيت على الهاتف';
  btn.style.cssText = 'position:fixed;bottom:18px;inset-inline-start:18px;z-index:9999;background:linear-gradient(180deg,#141414,#B50931);color:#fff;border:0;border-radius:999px;padding:12px 20px;font-family:inherit;font-weight:800;font-size:15px;box-shadow:0 6px 20px rgba(0,0,0,.25);cursor:pointer;display:none';
  document.addEventListener('DOMContentLoaded', function () { document.body.appendChild(btn); });
  window.addEventListener('beforeinstallprompt', function (e) {
    e.preventDefault();
    deferred = e;
    btn.style.display = 'block';
  });
  btn.addEventListener('click', function () {
    if (!deferred) return;
    deferred.prompt();
    deferred.userChoice.then(function () { deferred = null; btn.style.display = 'none'; });
  });
  window.addEventListener('appinstalled', function () { btn.style.display = 'none'; });
})();
