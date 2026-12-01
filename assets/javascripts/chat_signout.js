// Signed out: this device stops getting chat notifications (a shared phone shouldn't keep notifying for whoever
// used it last). They come back on their own when someone who can chat signs in on it.
(function () {
  'use strict';
  if (!('serviceWorker' in navigator) || !window.PushManager) return;
  navigator.serviceWorker.getRegistrations().then(function (registrations) {
    registrations.forEach(function (registration) {
      registration.pushManager.getSubscription().then(function (subscription) {
        if (subscription) subscription.unsubscribe();
      }).catch(function () {});
    });
  }).catch(function () {});
})();
