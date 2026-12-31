const CACHE = "batise-v21";
const FILES = ["./", "./index.html", "./supabase.js", "./manifest.webmanifest", "./icon.jpg", "./setup.sql"];
self.addEventListener("install", (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(FILES.map((f) => new Request(f, { cache: "reload" })))));
  self.skipWaiting();
});
self.addEventListener("activate", (e) => {
  e.waitUntil(caches.keys()
    .then((keys) => Promise.all(keys.filter((k) => k.startsWith("batise-") && k !== CACHE).map((k) => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener("fetch", (e) => {
  if (e.request.method !== "GET") return;
  if (new URL(e.request.url).origin !== location.origin) return;
  const network = fetch(e.request).then(async (res) => {
    if (res.ok) await (await caches.open(CACHE)).put(e.request, res.clone());
    return res;
  });
  // A weak connection must not block the app: use the saved copy after 3 seconds
  const slow = new Promise((resolve) => setTimeout(resolve, 3000))
    .then(() => caches.match(e.request, { ignoreSearch: true }))
    .then((hit) => hit || network);
  e.respondWith(Promise.race([network, slow]).catch(async () =>
    (await caches.match(e.request, { ignoreSearch: true })) || Response.error()));
  e.waitUntil(network.catch(() => {}));
});
