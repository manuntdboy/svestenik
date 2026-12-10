// Работникът за известия в браузъра. Показва известието, когато Кайрос е
// затворен; натискането отваря сайта.
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js');
importScripts('kairos_push_config.js');
firebase.initializeApp(self.KAIROS_PUSH.config);
firebase.messaging();
self.addEventListener('notificationclick', function (e) {
  e.notification.close();
  var url = new URL('./', self.registration.scope.replace(/firebase-cloud-messaging-push-scope\/?$/, '')).href;
  e.waitUntil(clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (list) {
    for (var c of list) { if (c.url.indexOf(url) === 0 && 'focus' in c) return c.focus(); }
    return clients.openWindow(url);
  }));
});
