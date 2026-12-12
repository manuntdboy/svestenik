// Известия в браузъра (компютър, iPhone от началния екран) през Firebase.
// Настройките (публични) са в kairos_push_config.js – слагат се при изграждане.
(function () {
  var V = '10.12.2';
  function load(src) {
    return new Promise(function (res, rej) {
      var s = document.createElement('script');
      s.src = src; s.onload = res; s.onerror = rej;
      document.head.appendChild(s);
    });
  }
  var ready = null;
  function init() {
    if (ready) return ready;
    ready = (async function () {
      await load('https://www.gstatic.com/firebasejs/' + V + '/firebase-app-compat.js');
      await load('https://www.gstatic.com/firebasejs/' + V + '/firebase-messaging-compat.js');
      var app = firebase.apps.length ? firebase.app() : firebase.initializeApp(window.KAIROS_PUSH.config);
      // Отделен обхват – да не се бие с работника на самия сайт.
      var reg = await navigator.serviceWorker.register('firebase-messaging-sw.js',
        { scope: 'firebase-cloud-messaging-push-scope' });
      var m = firebase.messaging(app);
      // Докато сайтът е отворен – показваме известието сами и казваме на Кайрос да се обнови.
      m.onMessage(function (p) {
        var n = (p && p.notification) || {};
        try { reg.showNotification(n.title || 'Кайрос', { body: n.body || '', icon: 'icons/Icon-192.png' }); } catch (e) {}
        window.dispatchEvent(new Event('kairos-push'));
      });
      return { m: m, reg: reg };
    })();
    return ready;
  }
  function isIos() {
    return /iPad|iPhone|iPod/.test(navigator.userAgent) ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  }
  function standalone() {
    return window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  }
  // not-configured | ios-install | unsupported | denied | granted | default
  function status() {
    if (!window.KAIROS_PUSH) return 'not-configured';
    if (!('serviceWorker' in navigator) || !('PushManager' in window) || !('Notification' in window)) {
      return isIos() && !standalone() ? 'ios-install' : 'unsupported';
    }
    return Notification.permission;
  }
  // ask=true – пита човека (само след натискане на бутон).
  async function token(ask) {
    var st = status();
    if (st === 'default' && ask) {
      var p = await Notification.requestPermission();
      if (p !== 'granted') return '';
    } else if (st !== 'granted') {
      return '';
    }
    var x = await init();
    return (await x.m.getToken({ vapidKey: window.KAIROS_PUSH.vapid, serviceWorkerRegistration: x.reg })) || '';
  }
  window.kairosPush = { status: status, token: token };
})();
