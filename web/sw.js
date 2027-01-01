// Keeps every file of the app on the phone, so it opens without internet.
// Change the version whenever any file changes; the new copy is used from the next opening.
const VERSION = 'classledger-1';
const FILES = ['./', 'app.css', 'app.js', 'core.js', 'store.js', 'manifest.webmanifest', 'icon-180.png', 'icon-192.png', 'icon-512.png'];

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(VERSION)
    .then((cache) => cache.addAll(FILES.map((file) => new Request(file, { cache: 'reload' }))))
    .then(() => self.skipWaiting()));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(caches.keys()
    .then((names) => Promise.all(names.filter((name) => name.startsWith('classledger-') && name !== VERSION).map((name) => caches.delete(name))))
    .then(() => self.clients.claim()));
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET' || !event.request.url.startsWith(self.registration.scope)) return;
  const wanted = event.request.mode === 'navigate' ? './' : event.request;
  event.respondWith(caches.open(VERSION).then((cache) => cache.match(wanted, { ignoreSearch: true })).then((saved) => saved ?? fetch(event.request)));
});
