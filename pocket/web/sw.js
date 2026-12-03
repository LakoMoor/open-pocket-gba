const cacheName="open-pocket-gba-studio-3";
const assets=["./","./index.html","./studio.js","./manifest.webmanifest","./icon192.png","./icon512.png"];
self.addEventListener("install",event=>event.waitUntil(caches.open(cacheName).then(cache=>cache.addAll(assets))));
self.addEventListener("activate",event=>event.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith("open-pocket-gba-studio-") && k!==cacheName).map(k=>caches.delete(k))))));
self.addEventListener("fetch",event=>{
  if(event.request.method==="GET" && event.request.url.startsWith(self.registration.scope))
    event.respondWith(fetch(event.request).catch(()=>caches.match(event.request)));
});
