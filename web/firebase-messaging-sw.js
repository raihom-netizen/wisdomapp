// Service Worker para Web Push (FCM) — WISDOMAPP
importScripts('https://www.gstatic.com/firebasejs/9.0.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/9.0.0/firebase-messaging-compat.js');

// Marcador de versao (scripts/sync_app_version.ps1): sobe a cada release. Muda o conteudo do SW
// (o navegador reinstala) e fura o cache de 30 dias dos icones do push.
const BANNER_CACHE_V = "54";

const firebaseConfig = {
  apiKey: "AIzaSyDLm_BNjBptj5ribo0YGHQ9Nqd4l_Inl-4",
  authDomain: "wisdomapp-b9e98.firebaseapp.com",
  projectId: "wisdomapp-b9e98",
  storageBucket: "wisdomapp-b9e98.firebasestorage.app",
  messagingSenderId: "766524666378",
  appId: "1:766524666378:web:13900906f683df187f25f3"
};

firebase.initializeApp(firebaseConfig);

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  console.log('[firebase-messaging-sw.js] Notificação recebida em background:', payload);

  const notificationTitle = payload?.notification?.title || "WISDOMAPP";
  const data = payload?.data || {};
  // Padrão Controle Total: logo REDUZIDO do WisdomApp (128 px) no ícone e o
  // selo monocromático no badge; sem banner grande (vira hero gigante no
  // Windows). Imagem só quando o próprio aviso traz uma.
  const iconUrl = `/icons/wisdomapp-push-logo-128.png?v=${BANNER_CACHE_V}`;
  const badgeUrl = `/icons/wisdomapp-notification-badge.png?v=${BANNER_CACHE_V}`;
  const richImage =
    payload?.notification?.image ||
    payload?.fcmOptions?.image ||
    null;

  const notificationOptions = {
    body: payload?.notification?.body || "",
    icon: iconUrl,
    badge: badgeUrl,
    data: data,
    ...(richImage ? { image: richImage } : {}),
  };

  self.registration.showNotification(notificationTitle, notificationOptions);
});

self.addEventListener("notificationclick", function (event) {
  event.notification.close();
  const data = event.notification.data || {};
  let url = data.url ? String(data.url) : "/";
  // Raio ⚡ avisa: abre o chat do Raio direto na mensagem (`/#/raio?msg=<id>`),
  // mesmo se o aviso vier sem `url`.
  if (data.type === "raio" && data.mensagemId && url.indexOf("/raio") < 0) {
    url = "/#/raio?msg=" + encodeURIComponent(String(data.mensagemId));
  }
  event.waitUntil((async () => {
    const alvo = new URL(url, self.location.origin);
    // App já aberto numa aba: foca e leva até o alvo (com o hash `#/raio?msg=`
    // o app troca de rota sem recarregar). Senão, abre uma aba nova.
    if (alvo.origin === self.location.origin) {
      const abas = await clients.matchAll({ type: "window", includeUncontrolled: true });
      for (const aba of abas) {
        if (!aba.url.startsWith(self.location.origin)) continue;
        try {
          const focada = await aba.focus();
          if (alvo.href !== aba.url && "navigate" in focada) {
            await focada.navigate(alvo.href);
          }
          return;
        } catch (_) {
          // Aba não controlada por este SW (navigate recusa): abre outra.
        }
      }
    }
    await clients.openWindow(alvo.href);
  })());
});
