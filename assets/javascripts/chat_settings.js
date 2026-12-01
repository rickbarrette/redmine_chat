// The plugin's settings page: uploads or removes the custom send and receive sounds (saved straight away, outside
// the settings form, which can't carry files) and plays them.
(function () {
  'use strict';

  function csrfToken() {
    var meta = document.querySelector('meta[name="csrf-token"]');
    return meta ? meta.content : '';
  }

  document.addEventListener('DOMContentLoaded', function () {
    var box = document.querySelector('.chat-sound-settings');
    if (!box) return;
    var labels = JSON.parse(box.getAttribute('data-labels') || '{}');

    box.querySelectorAll('.chat-sound-setting').forEach(function (row) {
      var name = row.getAttribute('data-name');
      var url = row.getAttribute('data-url');
      var play = row.querySelector('.chat-sound-play');
      var none = row.querySelector('.chat-sound-none');
      var file = row.querySelector('.chat-sound-file');
      var remove = row.querySelector('.chat-sound-remove');
      var status = row.querySelector('.chat-sound-status');

      function show(body) {
        var src = (body.urls || {})[name];
        play.setAttribute('data-src', src || '');
        play.hidden = !src;
        remove.hidden = !src;
        none.hidden = !!src;
        status.textContent = '';
        status.className = 'chat-sound-status';
      }

      function fail(errors) {
        status.textContent = errors.join(' ');
        status.className = 'chat-sound-status flash error';
      }

      function send(method, form) {
        status.textContent = labels.uploading;
        status.className = 'chat-sound-status';
        return fetch(url, {
          method: method,
          body: form,
          credentials: 'same-origin',
          headers: { 'X-CSRF-Token': csrfToken(), 'X-Requested-With': 'XMLHttpRequest', Accept: 'application/json' }
        }).then(function (r) {
          return r.json().catch(function () { return { errors: [labels.failed.replace('%{reason}', 'HTTP ' + r.status)] }; })
            .then(function (body) { if (r.ok) show(body); else fail(body.errors || ['HTTP ' + r.status]); });
        }).catch(function () { fail([labels.failed.replace('%{reason}', 'network')]); });
      }

      play.addEventListener('click', function () {
        var src = play.getAttribute('data-src');
        if (src) new Audio(src).play().catch(function () {});
      });
      file.addEventListener('change', function () {
        if (!file.files.length) return;
        var form = new FormData();
        form.append('sound', file.files[0]);
        send('POST', form).then(function () { file.value = ''; });
      });
      remove.addEventListener('click', function () {
        if (window.confirm(labels.confirmRemove)) send('DELETE', null);
      });
    });
  });
})();
