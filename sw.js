// Nyumba Dashboard service worker: lets the app install and open without a connection.
// The page itself is fetched fresh when online, so updates show straight away.
// Database and sign-in calls to Neon are never cached.
const CACHE = "nyumba-v6";
const SHELL = ["./", "./index.html", "./app.html", "./neon-js-0.10.3.min.js", "./manifest.webmanifest", "./icons/icon-192.png", "./icons/icon-512.png"];

self.addEventListener("install", e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener("fetch", e => {
  const req = e.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);
  if (url.hostname.endsWith("neon.tech") || url.hostname.endsWith("supabase.co")) return;
  // Pages (the front page and the app): fresh when online, the saved copy when offline.
  // Offline, the front page sends an installed app straight on to app.html.
  if (req.mode === "navigate" || (url.origin === location.origin && /\.html$/.test(url.pathname))) {
    const page = /app\.html$/.test(url.pathname) ? "./app.html" : "./index.html";
    e.respondWith(fetch(req).then(res => { if (res.ok) { const copy = res.clone(); caches.open(CACHE).then(c => c.put(page, copy)); } return res; })
      .catch(() => caches.match(page).then(hit => hit || caches.match("./app.html"))));
    return;
  }
  // Icons, the Neon library and fonts: use the saved copy, fetch it once if missing.
  e.respondWith(caches.match(req).then(hit => hit || fetch(req).then(res => {
    if (res.ok || res.type === "opaque") { const copy = res.clone(); caches.open(CACHE).then(c => c.put(req, copy)); }
    return res;
  })));
});

// Tapping a reminder opens the app (or brings it to the front).
self.addEventListener("notificationclick", e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(list => {
    for (const c of list) if ("focus" in c) return c.focus();
    return self.clients.openWindow("./");
  }));
});
