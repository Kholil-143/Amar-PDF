// Amar PDF — simple offline cache (web/PWA use; the Android app loads locally anyway)
var CACHE = 'amarpdf-v1';
self.addEventListener('install', function(e){
  e.waitUntil(caches.open(CACHE).then(function(c){
    return c.addAll(['../index.html', 'icon-192.png', 'icon-512.png', 'manifest.webmanifest',
      '../lib/pdf-lib.min.js', '../lib/pdf.min.js', '../lib/pdf.worker.min.js']);
  }).then(function(){ return self.skipWaiting(); }).catch(function(){}));
});
self.addEventListener('activate', function(e){
  e.waitUntil(caches.keys().then(function(keys){
    return Promise.all(keys.map(function(k){ if(k !== CACHE) return caches.delete(k); }));
  }).then(function(){ return self.clients.claim(); }).catch(function(){}));
});
self.addEventListener('fetch', function(e){
  if(e.request.method !== 'GET') return;
  e.respondWith(caches.match(e.request).then(function(hit){
    return hit || fetch(e.request).then(function(res){
      var copy = res.clone();
      caches.open(CACHE).then(function(c){ c.put(e.request, copy); }).catch(function(){});
      return res;
    }).catch(function(){ return caches.match('../index.html'); });
  }));
});
