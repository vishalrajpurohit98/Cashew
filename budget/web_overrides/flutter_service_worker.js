// Replaces the old offline cache. It has no fetch handler, so every request
// goes to the network and a normal reload shows the newest version.
// When it finds copies saved by an earlier version, it deletes them and
// reloads open tabs once (only then, so it can't loop).
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    if (keys.length === 0) return;
    await Promise.all(keys.map((key) => caches.delete(key)));
    await self.clients.claim();
    const tabs = await self.clients.matchAll({ type: 'window' });
    tabs.forEach((tab) => tab.navigate(tab.url));
  })());
});
