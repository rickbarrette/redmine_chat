// Redmine Chat in the browser. Loaded on every page for people who can chat:
// - keeps the person's conversations and unread counts, live over ActionCable (or by asking every 15 s when the
//   live connection can't be made);
// - popups: a toast in the page someone is looking at, a system notification otherwise (push, see
//   chat_service_worker/push.js.erb);
// - the unread count on the Chat menu item, the tab title and the installed app's icon;
// - the chat itself, on the /chat page and in the bubble docked on every other page (desktop);
// - reminders: the Reminders bot's chat and its buttons, and "Remind me" on messages and issues.
(function () {
  'use strict';

  var config = window.RedmineChat;
  if (!config || window.RedmineChatClient) return;

  var L = config.labels || {};
  var U = config.urls || {};
  var ME = config.userId;
  var touch = window.matchMedia('(pointer: coarse)').matches;
  var ios = /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  var standalone = window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;

  // ---------------------------------------------------------------- helpers

  function path(template, id) { return template.replace(':id', encodeURIComponent(id)); }

  function fmt(text, vars) {
    return String(text || '').replace(/%\{(\w+)\}/g, function (_, key) { return vars[key] == null ? '' : vars[key]; });
  }

  function esc(text) {
    return String(text == null ? '' : text).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }

  function el(html) {
    var t = document.createElement('template');
    t.innerHTML = html.trim();
    return t.content.firstElementChild;
  }

  function csrfToken() {
    var meta = document.querySelector('meta[name="csrf-token"]');
    return meta ? meta.content : '';
  }

  function humanSize(bytes) {
    if (bytes >= 1048576) return (bytes / 1048576).toFixed(1).replace(/\.0$/, '') + ' MB';
    return Math.max(1, Math.round(bytes / 1024)) + ' KB';
  }

  var GET_TIMEOUT = 20000;

  function api(method, url, body) {
    var options = {
      method: method,
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrfToken(), 'X-Requested-With': 'XMLHttpRequest' }
    };
    if (body instanceof FormData) {
      options.body = body;
    } else if (body !== undefined) {
      options.headers['Content-Type'] = 'application/json';
      options.body = JSON.stringify(body);
    }
    // A request the server never answers (busy, or a dropped connection) gives up, so it can be tried again
    var timer = null;
    if (method === 'GET' && window.AbortController) {
      var abort = new AbortController();
      options.signal = abort.signal;
      timer = setTimeout(function () { abort.abort(); }, GET_TIMEOUT);
    }
    return fetch(url, options).then(function (response) {
      clearTimeout(timer);
      if (response.status === 204) return {};
      return response.json().catch(function () { return {}; }).then(function (data) {
        if (!response.ok) {
          var error = new Error((data.errors || []).join(', ') || ('HTTP ' + response.status));
          error.status = response.status;
          throw error;
        }
        return data;
      });
    });
  }

  function initials(name) {
    var words = String(name || '?').trim().split(/\s+/);
    return ((words[0] || '?').charAt(0) + (words.length > 1 ? words[words.length - 1].charAt(0) : '')).toUpperCase();
  }

  // A person's avatar, with a green dot while they have Redmine open
  function personAvatar(id, name, extraClass) {
    return avatar(id, name, (extraClass || '') + (id !== ME && state.present[id] ? ' chat-online' : ''));
  }

  function avatar(id, name, extraClass) {
    var hue = (Number(id) * 137) % 360;
    return '<span class="chat-avatar ' + (extraClass || '') + '" style="--chat-hue:' + hue + '" aria-hidden="true">' +
      esc(initials(name)) + '</span>';
  }

  function botAvatar(extraClass) {
    return '<span class="chat-avatar chat-avatar-bot ' + (extraClass || '') + '" aria-hidden="true">⏰</span>';
  }

  function sameDay(a, b) {
    return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
  }

  function timeOf(iso) {
    return new Date(iso).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  }

  function dayLabel(date) {
    var today = new Date();
    var yesterday = new Date(Date.now() - 86400000);
    if (sameDay(date, today)) return L.today;
    if (sameDay(date, yesterday)) return L.yesterday;
    return date.toLocaleDateString([], { weekday: 'long', month: 'short', day: 'numeric' });
  }

  // For chat lists: the time today, the weekday this week, the date before that
  function shortWhen(iso) {
    if (!iso) return '';
    var date = new Date(iso);
    if (sameDay(date, new Date())) return timeOf(iso);
    if (Date.now() - date < 6 * 86400000) return date.toLocaleDateString([], { weekday: 'short' });
    return date.toLocaleDateString([], { month: 'short', day: 'numeric' });
  }

  // Message text as HTML: escaped, with links, #123 issue links and line breaks
  var URL_RE = /\bhttps?:\/\/[^\s<>"']+[^\s<>"'.,;:!?)\]]/g;
  function renderText(text) {
    var html = '';
    var last = 0;
    String(text || '').replace(URL_RE, function (url, index) {
      html += issueLinks(esc(text.slice(last, index)));
      html += '<a href="' + esc(url) + '" target="_blank" rel="noopener noreferrer">' + esc(url) + '</a>';
      last = index + url.length;
      return url;
    });
    html += issueLinks(esc(String(text || '').slice(last)));
    return html.replace(/\n/g, '<br>');
  }

  function issueLinks(html) {
    return html.replace(/(^|[^\w&/])#(\d{1,9})\b/g, function (_, before, id) {
      return before + '<a class="chat-issue" data-issue-id="' + id + '" href="' + esc(path(U.issue, id)) + '">#' + id + '</a>';
    });
  }

  // Markdown the server already formatted (and sanitized) with Redmine's formatter: adds #123 issue links outside
  // links and code, and opens other links in a new tab
  function renderHtml(html) {
    var box = document.createElement('template');
    box.innerHTML = html;
    var walker = document.createTreeWalker(box.content, NodeFilter.SHOW_TEXT);
    var texts = [];
    while (walker.nextNode()) {
      var node = walker.currentNode;
      if (/#\d/.test(node.nodeValue) && !(node.parentNode.closest && node.parentNode.closest('a, code, pre'))) texts.push(node);
    }
    texts.forEach(function (node) {
      var span = document.createElement('span');
      span.innerHTML = issueLinks(esc(node.nodeValue));
      node.replaceWith.apply(node, Array.prototype.slice.call(span.childNodes));
    });
    box.content.querySelectorAll('.chat-mention[data-user-id="' + ME + '"]').forEach(function (span) {
      span.classList.add('chat-mention-me');
    });
    box.content.querySelectorAll('a[href]:not(.chat-issue)').forEach(function (a) {
      a.target = '_blank';
      a.rel = 'noopener noreferrer';
    });
    return box.innerHTML;
  }

  function previewOf(message) {
    if (!message) return '';
    if (message.deleted) return L.deleted;
    if (message.secret) return '🔒 ' + L.secretMessage;
    if (message.preview) return message.preview;
    if (message.body) return message.body;
    var list = message.attachments || [];
    if (list.length && list.every(function (a) { return /^audio\//.test(a.content_type || ''); })) return '🎤 ' + L.voiceMessage;
    var files = list.map(function (a) { return a.filename; });
    return files.length ? '📎 ' + files.join(', ') : '';
  }

  // ---------------------------------------------------------------- state

  var state = {
    loaded: false,
    listFailed: false,  // the chat list couldn't be loaded (yet): tried again by itself, or with Try again
    conversations: {},  // id -> conversation (with members, unread, last_message)
    threads: {},        // conversation id -> { messages: [], more: true, loaded: false }
    lastMessageId: 0,
    typing: {},         // conversation id -> { userId: { name, until } }
    issues: {},         // issue id -> issue, or null when it can't be seen
    online: false,
    present: {},        // user id -> true while they have Redmine open
    pushOn: false
  };
  var listeners = [];
  var views = [];

  function on(fn) { listeners.push(fn); }
  function emit(event, detail) { listeners.forEach(function (fn) { fn(event, detail); }); }

  function conversationList() {
    return Object.keys(state.conversations).map(function (id) { return state.conversations[id]; }).sort(function (a, b) {
      return String(b.last_message_at || '').localeCompare(String(a.last_message_at || ''));
    });
  }

  // Muted chats don't count, unless they @mentioned this person
  function unreadTotal() {
    return conversationList().reduce(function (sum, c) { return sum + (c.muted && !c.mentioned ? 0 : (c.unread || 0)); }, 0);
  }

  function mentionsMe(message) {
    return !!message && !message.secret && message.user_id !== ME && (message.mentions || []).indexOf(ME) >= 0;
  }

  function thread(id) {
    if (!state.threads[id]) state.threads[id] = { messages: [], more: true, loaded: false };
    return state.threads[id];
  }

  function loadConversations() {
    return api('GET', U.conversations).then(function (data) {
      state.conversations = {};
      data.conversations.forEach(function (c) { state.conversations[c.id] = c; });
      state.lastMessageId = Math.max(state.lastMessageId, data.latest_message_id || 0);
      state.present = {};
      (data.online || []).forEach(function (id) { state.present[id] = true; });
      state.loaded = true;
      state.listFailed = false;
      emit('conversations');
    });
  }

  function loadConversation(id) {
    return api('GET', path(U.conversation, id)).then(function (c) {
      state.conversations[c.id] = c;
      emit('conversation', c.id);
      return c;
    }).catch(function (error) {
      if (error.status === 404) {
        delete state.conversations[id];
        delete state.threads[id];
        emit('conversations');
      }
      throw error;
    });
  }

  function loadMessages(id, older) {
    var t = thread(id);
    var url = path(U.messages, id);
    if (older && t.messages.length) url += '?before=' + t.messages[0].id;
    return api('GET', url).then(function (data) {
      var known = {};
      t.messages.forEach(function (m) { known[m.id] = true; });
      var fresh = data.messages.filter(function (m) { return !known[m.id]; });
      t.messages = older ? fresh.concat(t.messages) : mergeMessages(t.messages, fresh);
      t.more = data.more;
      t.loaded = true;
      data.messages.forEach(function (m) { state.lastMessageId = Math.max(state.lastMessageId, m.id); });
      emit('messages', id);
    });
  }

  function mergeMessages(list, more) {
    return list.concat(more).sort(function (a, b) { return a.id - b.id; });
  }

  function lastMessageIn(id) {
    var t = state.threads[id];
    return t && t.messages.length ? t.messages[t.messages.length - 1] : null;
  }

  // Someone is looking at this conversation right now
  function viewing(id) {
    return document.visibilityState === 'visible' && document.hasFocus() &&
      views.some(function (view) { return view.showing(id); });
  }

  function addMessage(message) {
    state.lastMessageId = Math.max(state.lastMessageId, message.id);
    var conversation = state.conversations[message.conversation_id];
    if (!conversation) {
      // A chat someone just started with this person
      loadConversations();
      return;
    }
    var t = state.threads[message.conversation_id];
    if (t && t.loaded) {
      var index = t.messages.findIndex(function (m) { return m.id === message.id; });
      if (index >= 0) return;
      t.messages = mergeMessages(t.messages, [message]);
    }
    conversation.last_message = message;
    conversation.last_message_at = message.created_at;
    var typing = state.typing[message.conversation_id];
    var wasTyping = typing && typing[message.user_id];
    if (typing) delete typing[message.user_id];

    if (message.user_id !== ME && (message.kind === 'text' || message.kind === 'reminder')) {
      var mentioned = mentionsMe(message);
      var alerts = !conversation.muted || mentioned;
      if (alerts && (config.sound === 'retro' || config.sound === 'custom')) receiveSound(message);
      if (viewing(conversation.id)) {
        markRead(conversation.id, message.id);
      } else {
        conversation.unread = (conversation.unread || 0) + 1;
        if (mentioned) conversation.mentioned = true;
        popup(conversation, message);
      }
    }
    if (message.kind === 'system') loadConversation(conversation.id).catch(function () {});
    emit('message', message);
    // Their dots go as soon as their message arrives
    if (wasTyping) emit('typing', message.conversation_id);
  }

  function changeMessage(message) {
    var t = state.threads[message.conversation_id];
    if (t) {
      t.messages = t.messages.map(function (m) {
        if (m.id !== message.id) return m;
        // Keep a secret this person revealed open until its text is gone
        if (m.revealed && message.secret && !message.deleted && !message.expired) {
          return Object.assign({}, m, { seen_by: message.seen_by, reactions: message.reactions });
        }
        return message;
      });
    }
    var conversation = state.conversations[message.conversation_id];
    if (conversation && conversation.last_message && conversation.last_message.id === message.id) {
      conversation.last_message = message;
    }
    emit('message', message);
  }

  function onRead(data) {
    var conversation = state.conversations[data.conversation_id];
    if (!conversation) return;
    conversation.members.forEach(function (m) {
      if (m.id === data.user_id) m.last_read_message_id = Math.max(m.last_read_message_id, data.message_id);
    });
    if (data.user_id === ME) {
      var last = conversation.last_message;
      if (!last || data.message_id >= last.id) {
        conversation.unread = 0;
        conversation.mentioned = false;
      }
      closeNotifications(conversation.id);
    }
    emit('read', conversation.id);
  }

  function onTyping(data) {
    var typing = state.typing[data.conversation_id] = state.typing[data.conversation_id] || {};
    typing[data.user_id] = { name: data.name, until: Date.now() + 6000 };
    emit('typing', data.conversation_id);
    setTimeout(function () { emit('typing', data.conversation_id); }, 6100);
  }

  function typingNames(id) {
    var typing = state.typing[id] || {};
    var now = Date.now();
    return Object.keys(typing).filter(function (k) { return typing[k].until > now; }).map(function (k) { return typing[k].name; });
  }

  var readTimers = {};
  function markRead(id, messageId) {
    var conversation = state.conversations[id];
    if (!conversation) return;
    var me = conversation.members.find(function (m) { return m.id === ME; });
    if (me && messageId && me.last_read_message_id >= messageId && !conversation.unread) return;
    conversation.unread = 0;
    conversation.mentioned = false;
    if (me && messageId) me.last_read_message_id = Math.max(me.last_read_message_id, messageId);
    emit('read', id);
    clearTimeout(readTimers[id]);
    readTimers[id] = setTimeout(function () {
      api('POST', path(U.read, id), messageId ? { message_id: messageId } : {}).catch(function () {});
    }, 300);
    closeNotifications(id);
  }

  // ---------------------------------------------------------------- live connection

  var cable = null;
  var channel = null;
  var everConnected = false;
  var pollTimer = null;

  function connect() {
    if (!window.ActionCable) return startPolling();
    cable = window.ActionCable.createConsumer(config.cable);
    channel = cable.subscriptions.create({ channel: 'ChatChannel' }, {
      connected: function () {
        state.online = true;
        stopPolling();
        reportFocus(true);
        // Catch up on anything sent while disconnected
        if (everConnected) catchUp();
        everConnected = true;
        emit('online');
      },
      disconnected: function () {
        state.online = false;
        emit('online');
        startPolling();
      },
      rejected: function () {
        state.online = false;
        startPolling();
      },
      received: function (data) {
        if (data.type === 'message') addMessage(data.message);
        else if (data.type === 'message_changed') changeMessage(data.message);
        else if (data.type === 'read') onRead(data);
        else if (data.type === 'typing') onTyping(data);
        else if (data.type === 'presence') {
          if (data.online) state.present[data.user_id] = true; else delete state.present[data.user_id];
          emit('presence', data.user_id);
        }
        else if (data.type === 'conversation') loadConversation(data.conversation_id).catch(function () {});
      }
    });
    // No connection at all after a while (a proxy that drops WebSockets): ask for news instead
    setTimeout(function () { if (!state.online) startPolling(); }, 10000);
  }

  function startPolling() {
    if (pollTimer) return;
    pollTimer = setInterval(catchUp, 15000);
  }

  function stopPolling() {
    clearInterval(pollTimer);
    pollTimer = null;
  }

  function catchUp() {
    return api('GET', U.updates + '?after=' + state.lastMessageId).then(function (data) {
      data.messages.forEach(addMessage);
    }).catch(function () {});
  }

  // Looking at Redmine: the tab is in front and someone has used it lately. A desk computer left with Redmine in
  // front isn't "looking", so phones still get pushes. Said again every half minute while true, because the server
  // forgets a tab that goes quiet (a locked phone can't always say it went away).
  var IDLE_AFTER = 3 * 60 * 1000;
  var lastInput = Date.now();
  var lastFocus = null;

  function looking() {
    return document.visibilityState === 'visible' && document.hasFocus() && Date.now() - lastInput < IDLE_AFTER;
  }

  function reportFocus(force) {
    var focused = looking();
    if (!channel || (!force && focused === lastFocus)) return;
    lastFocus = focused;
    channel.perform('focus', { focused: focused });
  }

  function noteInput() {
    var wasIdle = Date.now() - lastInput >= IDLE_AFTER;
    lastInput = Date.now();
    if (wasIdle) reportFocus();
  }

  var typingSent = {};
  function sendTyping(id) {
    if (!channel || !state.online || Date.now() - (typingSent[id] || 0) < 3000) return;
    typingSent[id] = Date.now();
    channel.perform('typing', { conversation_id: id });
  }

  // ---------------------------------------------------------------- popups, badges, sound

  var toastBox = null;

  function popup(conversation, message) {
    if (conversation.muted && !mentionsMe(message)) return;
    var focused = document.visibilityState === 'visible' && document.hasFocus();
    if (focused) {
      toast(conversation, message);
      beep();
    } else if (!state.pushOn && window.Notification && Notification.permission === 'granted') {
      // No push on this device: notify from the open tab instead
      localNotification(conversation, message);
    }
  }

  // Open popups are kept in the tab's session storage so they follow you to the next page (Redmine's pages are
  // full page loads), and are dropped there if the chat was read in the meantime
  var TOAST_KEY = 'redmine-chat-toasts';

  function savedToasts() {
    try { return JSON.parse(sessionStorage.getItem(TOAST_KEY) || '[]'); } catch (e) { return []; }
  }

  function saveToasts() {
    if (!toastBox) return;
    var list = Array.prototype.map.call(toastBox.children, function (t) { return JSON.parse(t.dataset.toast); });
    try { sessionStorage.setItem(TOAST_KEY, JSON.stringify(list)); } catch (e) { /* private mode */ }
  }

  function removeToast(item) {
    item.remove();
    saveToasts();
  }

  function toast(conversation, message) {
    showToast({
      conversationId: conversation.id,
      title: conversation.kind === 'group' ? conversation.title : message.user_name,
      body: (conversation.kind !== 'group' ? '' : (mentionsMe(message) ? fmt(L.mentionedYou, { name: message.user_name }) : message.user_name) + ': ') + previewOf(message),
      userId: message.user_id,
      userName: message.user_name
    });
  }

  function showToast(data) {
    if (!toastBox) {
      toastBox = el('<div class="chat-toasts" aria-live="polite"></div>');
      document.body.appendChild(toastBox);
    }
    var item = el('<div class="chat-toast" role="status">' +
      (data.userId ? avatar(data.userId, data.userName) : botAvatar()) +
      '<button type="button" class="chat-toast-open"><strong>' + esc(data.title) + '</strong><span>' + esc(data.body) + '</span></button>' +
      '<button type="button" class="chat-toast-close" title="' + esc(L.close) + '" aria-label="' + esc(L.close) + '">×</button></div>');
    item.querySelector('.chat-toast-open').addEventListener('click', function () {
      removeToast(item);
      if (data.conversationId) openConversation(data.conversationId);
    });
    item.querySelector('.chat-toast-close').addEventListener('click', function () { removeToast(item); });
    // One toast per chat: a newer message replaces the older one
    toastBox.querySelectorAll('[data-conversation="' + data.conversationId + '"]').forEach(function (t) { t.remove(); });
    item.dataset.conversation = data.conversationId;
    item.dataset.toast = JSON.stringify(data);
    toastBox.appendChild(item);
    while (toastBox.children.length > 4) toastBox.firstElementChild.remove();
    // It stays until it's closed, opened, or the chat is read (here or on another device): see closeNotifications
    // A confirmation (brief) goes away on its own.
    if (data.brief) setTimeout(function () { removeToast(item); }, 8000);
    saveToasts();
  }

  // After the chat list loads on a new page: the popups from the last page whose chats are still unread
  function restoreToasts() {
    savedToasts().forEach(function (data) {
      var conversation = state.conversations[data.conversationId];
      if (conversation && conversation.unread && !conversation.muted && !views.some(function (v) { return v.showing(data.conversationId); })) showToast(data);
    });
    if (!toastBox) try { sessionStorage.removeItem(TOAST_KEY); } catch (e) { /* private mode */ }
  }

  // Sounds. "beep" plays with popups. "retro" (made in the browser) and "custom" (the administrator's uploaded
  // files) play a receive sound for every message that arrives while a Redmine tab is showing, and a send sound.
  var audio = null;
  function audioContext() {
    var Context = window.AudioContext || window.webkitAudioContext;
    if (!Context) return null;
    audio = audio || new Context();
    if (audio.state !== 'running' && audio.state !== 'closed') audio.resume().catch(function () {});
    return audio;
  }

  // Browsers only let a page start sound after the person clicks, taps or types on it, so the sound is unlocked on
  // the first one (and again whenever the browser suspends it). Safari only counts click, touchend and keydown
  // (not pointerdown), and only unlocks once a sound has actually started during that event, so a silent one
  // plays then. Otherwise a message arriving later plays nothing.
  var UNLOCK_EVENTS = ['click', 'touchend', 'keydown'];
  function unlockAudio() {
    if (config.sound === 'off') return;
    var unlock = function () {
      var ctx = audioContext();
      if (!ctx) return;
      try {
        var silent = ctx.createBufferSource();
        silent.buffer = ctx.createBuffer(1, 1, 22050);
        silent.connect(ctx.destination);
        silent.start(0);
      } catch (e) { /* sound is a nicety */ }
      if (config.sound === 'custom') ['send', 'receive'].forEach(function (name) { customSound(name).catch(function () {}); });
    };
    // Kept listening: Safari suspends the sound again after a while in the background, and the next click wakes it
    UNLOCK_EVENTS.forEach(function (name) { document.addEventListener(name, unlock, true); });
  }

  function tone(ctx, type, freq, start, length, volume, endFreq) {
    var osc = ctx.createOscillator();
    var gain = ctx.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(freq, start);
    if (endFreq) osc.frequency.exponentialRampToValueAtTime(endFreq, start + length);
    gain.gain.setValueAtTime(0.0001, start);
    gain.gain.exponentialRampToValueAtTime(volume, start + 0.012);
    gain.gain.exponentialRampToValueAtTime(0.0001, start + length);
    osc.connect(gain).connect(ctx.destination);
    osc.start(start);
    osc.stop(start + length + 0.02);
  }

  var SOUNDS = {
    beep: function (ctx, t) {
      tone(ctx, 'sine', 880, t, 0.1, 0.15);
      tone(ctx, 'sine', 1320, t + 0.08, 0.17, 0.15);
    },
    // A quick, bright, rising two-note "bloop-bling": glassy plucks, each with a little drip at the start
    receive: function (ctx, t) {
      pluck(ctx, 1047, t, 0.2, 0.22);          // C6
      pluck(ctx, 1568, t + 0.085, 0.38, 0.2);  // G6
    },
    // A soft, bubbly rising "bwoop": a rounded tone sweeping up through a filter that opens with it
    send: function (ctx, t) {
      var osc = ctx.createOscillator();
      var filter = ctx.createBiquadFilter();
      var gain = ctx.createGain();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(260, t);
      osc.frequency.exponentialRampToValueAtTime(980, t + 0.12);
      osc.frequency.exponentialRampToValueAtTime(1180, t + 0.19);
      filter.type = 'lowpass';
      filter.Q.value = 6;
      filter.frequency.setValueAtTime(500, t);
      filter.frequency.exponentialRampToValueAtTime(3000, t + 0.13);
      gain.gain.setValueAtTime(0.0001, t);
      gain.gain.exponentialRampToValueAtTime(0.3, t + 0.02);
      gain.gain.setValueAtTime(0.3, t + 0.11);
      gain.gain.exponentialRampToValueAtTime(0.0001, t + 0.23);
      osc.connect(filter).connect(gain).connect(ctx.destination);
      osc.start(t);
      osc.stop(t + 0.25);
    }
  };

  // One glassy pluck: a sine whose pitch drops a touch into place (the drip), brightened by a second sine at twice
  // the pitch that fades out faster than the note
  function pluck(ctx, freq, start, length, volume) {
    var carrier = ctx.createOscillator();
    var modulator = ctx.createOscillator();
    var depth = ctx.createGain();
    var gain = ctx.createGain();
    carrier.frequency.setValueAtTime(freq * 1.12, start);
    carrier.frequency.exponentialRampToValueAtTime(freq, start + 0.025);
    modulator.frequency.setValueAtTime(freq * 2, start);
    depth.gain.setValueAtTime(freq * 1.2, start);
    depth.gain.exponentialRampToValueAtTime(freq * 0.02, start + length * 0.5);
    modulator.connect(depth).connect(carrier.frequency);
    gain.gain.setValueAtTime(0.0001, start);
    gain.gain.exponentialRampToValueAtTime(volume, start + 0.004);
    gain.gain.exponentialRampToValueAtTime(0.0001, start + length);
    carrier.connect(gain).connect(ctx.destination);
    modulator.start(start);
    carrier.start(start);
    modulator.stop(start + length + 0.02);
    carrier.stop(start + length + 0.02);
  }

  function play(name) {
    try {
      var ctx = audioContext();
      if (ctx) SOUNDS[name](ctx, ctx.currentTime + 0.01);
    } catch (e) { /* sound is a nicety */ }
  }

  // The administrator's uploaded sounds (Custom), fetched and decoded once; the retro sound plays for one that
  // isn't set or can't be played
  var customSounds = {};
  function customSound(name) {
    var url = (config.soundUrls || {})[name];
    if (!url) return Promise.reject(new Error('not set'));
    if (!customSounds[name]) {
      customSounds[name] = fetch(url, { credentials: 'same-origin' }).then(function (r) {
        if (!r.ok) throw new Error('HTTP ' + r.status);
        return r.arrayBuffer();
      }).then(function (data) {
        var ctx = audioContext();
        return new Promise(function (resolve, reject) { ctx.decodeAudioData(data, resolve, reject); });
      });
      customSounds[name].catch(function () { delete customSounds[name]; });
    }
    return customSounds[name];
  }

  function playCustom(name) {
    var ctx = audioContext();
    if (!ctx) return;
    customSound(name).then(function (buffer) {
      var source = ctx.createBufferSource();
      source.buffer = buffer;
      source.connect(ctx.destination);
      source.start();
    }).catch(function () { play(name); });
  }

  function playStyle(mode, name) {
    var go = function () {
      if (mode === 'custom') playCustom(name);
      else if (mode === 'retro') play(name);
    };
    var ctx = name === 'receive' ? audioContext() : null;
    if (!ctx || ctx.state === 'running') return go();
    // The browser is holding sound until the next click (Safari after each page load): a message sound that can't
    // play now is skipped, rather than going off late when the person clicks
    var asked = Date.now();
    ctx.resume().then(function () { if (Date.now() - asked < 500) go(); }).catch(function () {});
  }

  // With a popup (beep), or for any message that arrives while Redmine is in front (retro)
  function beep() {
    if (config.sound === 'beep') play('beep');
  }

  // Plays while the Redmine tab is showing, even with another app in front (the way AIM did); a hidden tab leaves it
  // to the notification. With several Redmine tabs showing, the first one to claim the message plays it.
  function receiveSound(message) {
    if (document.visibilityState !== 'visible') return;
    if (navigator.locks && navigator.locks.request) {
      // Held for a moment, so a tab that gets the message a little later finds it taken too
      navigator.locks.request('redmine-chat-sound-' + message.id, { ifAvailable: true }, function (lock) {
        if (!lock) return null;
        playStyle(config.sound, 'receive');
        return new Promise(function (resolve) { setTimeout(resolve, 3000); });
      }).catch(function () {});
      return;
    }
    // No locks (plain http): a short random wait first, so two tabs don't both find the message unclaimed
    setTimeout(function () {
      try {
        var key = 'redmine-chat-sound-' + message.id;
        if (localStorage.getItem(key)) return;
        localStorage.setItem(key, '1');
        setTimeout(function () { localStorage.removeItem(key); }, 60000);
      } catch (e) { /* private mode: play it here */ }
      playStyle(config.sound, 'receive');
    }, Math.random() * 150);
  }

  function sendSound() {
    playStyle(config.sound, 'send');
  }

  function localNotification(conversation, message) {
    var title = conversation.kind === 'group' ? conversation.title : message.user_name;
    var body = (conversation.kind !== 'group' ? '' : message.user_name + ': ') + previewOf(message);
    var options = { body: body, tag: 'redmine-chat-' + conversation.id, renotify: true,
                    data: { url: path(U.conversationPage, conversation.id), conversationId: conversation.id } };
    registration().then(function (reg) {
      if (reg) return reg.showNotification(title, options);
      var n = new Notification(title, options);
      n.onclick = function () { window.focus(); openConversation(conversation.id); n.close(); };
    }).catch(function () {});
  }

  // redmine_pwa's service worker, which shows and closes chat's notifications; null without one (no redmine_pwa,
  // plain http). getRegistration, not ready: ready never settles when no worker is registered.
  function registration() {
    if (!('serviceWorker' in navigator)) return Promise.resolve(null);
    return navigator.serviceWorker.getRegistration().then(function (reg) { return reg || null; }).catch(function () { return null; });
  }

  function closeNotifications(id) {
    if (toastBox) {
      toastBox.querySelectorAll('[data-conversation="' + id + '"]').forEach(function (t) { t.remove(); });
      saveToasts();
    }
    registration().then(function (reg) {
      if (!reg || !reg.getNotifications) return;
      var tag = 'redmine-chat-' + id;
      return reg.getNotifications().then(function (list) {
        list.forEach(function (n) { if (n.tag === tag || n.tag.indexOf(tag + '-') === 0) n.close(); });
      });
    }).catch(function () {});
  }

  var baseTitle = document.title;
  function updateBadges() {
    var total = unreadTotal();
    document.title = (total ? '(' + total + ') ' : '') + baseTitle;
    document.querySelectorAll('a.chat-menu').forEach(function (link) {
      var badge = link.querySelector('.chat-count');
      if (!badge) {
        badge = el('<span class="chat-count"></span>');
        link.appendChild(badge);
      }
      badge.textContent = total > 99 ? '99+' : total;
      badge.hidden = !total;
    });
    if (standalone && navigator.setAppBadge) {
      (total ? navigator.setAppBadge(total) : navigator.clearAppBadge()).catch(function () {});
    }
    emit('badge', total);
  }

  // ---------------------------------------------------------------- push notifications

  // Push belongs to redmine_pwa (RedminePwa.push, pwa_push.js); chat's own script in its service worker shows the
  // chat ones. Without redmine_pwa there are no push notifications: the open tab notifies instead (popup()).
  function pwaPush() {
    return window.RedminePwa && window.RedminePwa.push;
  }

  // on, off, blocked, ios (needs installing first), or unsupported
  function pushStatus() {
    return pwaPush() ? pwaPush().status() : Promise.resolve('unsupported');
  }

  function pushChanged(status) {
    state.pushOn = status === 'on';
    emit('push');
    return status;
  }

  // Needs a tap (browsers only ask for permission then)
  function enablePush() {
    return pwaPush() ? pwaPush().enable().then(pushChanged) : pushStatus();
  }

  // redmine_pwa checks the device on every page; keep up with what it finds
  function checkPush() {
    if (pwaPush() && pwaPush().onChange) pwaPush().onChange(pushChanged);
    return pushStatus().then(pushChanged);
  }

  // The enable button (chat list, dock) and what it says
  function pushControl(container) {
    function render() {
      pushStatus().then(function (status) {
        var button = container.querySelector('.chat-enable-notifications');
        var note = container.querySelector('.chat-notifications-state');
        if (button) button.hidden = status !== 'off';
        if (note) {
          note.textContent = { blocked: L.notificationsBlocked, ios: L.notificationsIos }[status] || '';
          note.hidden = !note.textContent;
        }
      });
    }
    container.addEventListener('click', function (e) {
      if (!e.target.closest('.chat-enable-notifications')) return;
      e.preventDefault();
      enablePush().then(render);
    });
    on(function (event) { if (event === 'push') render(); });
    render();
  }

  // ---------------------------------------------------------------- files

  function shrink(file) {
    if (window.RedminePwa && window.RedminePwa.shrinkPhoto) return window.RedminePwa.shrinkPhoto(file);
    return Promise.resolve(file);
  }

  function upload(file) {
    var form = new FormData();
    form.append('file', file, file.name);
    return api('POST', U.uploads, form).then(function (data) { return data.token; });
  }

  // ---------------------------------------------------------------- issue subjects for #123 links

  var issueQueue = {};
  var issueTimer = null;

  function fillIssueLinks(root) {
    root.querySelectorAll('a.chat-issue:not([data-filled])').forEach(function (link) {
      var id = link.dataset.issueId;
      if (id in state.issues) return applyIssue(link, state.issues[id]);
      issueQueue[id] = true;
    });
    if (Object.keys(issueQueue).length && !issueTimer) {
      issueTimer = setTimeout(function () {
        var ids = Object.keys(issueQueue);
        issueQueue = {};
        issueTimer = null;
        api('GET', U.issues + '?ids=' + ids.join(',')).then(function (data) {
          ids.forEach(function (id) { state.issues[id] = null; });
          data.issues.forEach(function (issue) { state.issues[issue.id] = issue; });
          document.querySelectorAll('a.chat-issue:not([data-filled])').forEach(function (link) {
            if (link.dataset.issueId in state.issues) applyIssue(link, state.issues[link.dataset.issueId]);
          });
        }).catch(function () {});
      }, 50);
    }
  }

  function applyIssue(link, issue) {
    link.dataset.filled = '1';
    if (!issue) return;
    link.title = issue.tracker + ' #' + issue.id + ': ' + issue.subject + ' (' + issue.status + ')';
    if (issue.closed) link.classList.add('chat-issue-closed');
  }

  // ---------------------------------------------------------------- the chat view (page and dock)

  function ChatView(root, mode) {
    this.root = root;
    this.mode = mode;               // 'page' or 'dock'
    this.current = null;            // open conversation id
    this.screen = 'list';           // list, thread or people (new chat / add people)
    this.search = '';
    this.files = [];
    this.secret = false;
    this.sending = false;
    this.build();
    views.push(this);
    var self = this;
    on(function (event, detail) { self.update(event, detail); });
  }

  ChatView.prototype.build = function () {
    this.root.classList.add('chat-app', 'chat-mode-' + this.mode);
    this.root.innerHTML =
      '<section class="chat-side">' +
        '<header class="chat-side-head">' +
          '<h2>' + esc(L.chat) + '</h2>' +
          '<button type="button" class="chat-new">' + esc(L['new']) + '</button>' +
          (this.mode === 'dock' ? '<a class="chat-icon-button chat-full" href="' + esc(U.page) + '" title="' + esc(L.openPage) + '">↗</a>' +
            '<button type="button" class="chat-icon-button chat-dock-close" title="' + esc(L.close) + '" aria-label="' + esc(L.close) + '">×</button>' : '') +
        '</header>' +
        '<input type="search" class="chat-search" placeholder="' + esc(L.search) + '" aria-label="' + esc(L.search) + '">' +
        '<div class="chat-list" role="list"></div>' +
        '<div class="chat-search-results" hidden></div>' +
        '<footer class="chat-side-foot">' +
          '<button type="button" class="chat-enable-notifications" hidden>' + esc(L.notificationsEnable) + '</button>' +
          '<em class="chat-notifications-state" hidden></em>' +
        '</footer>' +
      '</section>' +
      '<section class="chat-main"><p class="chat-placeholder">' + esc(L.pickConversation) + '</p></section>';
    this.side = this.root.querySelector('.chat-side');
    this.main = this.root.querySelector('.chat-main');
    this.list = this.root.querySelector('.chat-list');
    pushControl(this.root.querySelector('.chat-side-foot'));

    var self = this;
    this.root.querySelector('.chat-new').addEventListener('click', function () { self.showPeople(null); });
    this.root.querySelector('.chat-search').addEventListener('input', function (e) {
      self.search = e.target.value.trim().toLowerCase();
      self.renderList();
      clearTimeout(self.searchTimer);
      self.searchTimer = setTimeout(function () { self.searchMessages(e.target.value.trim()); }, 300);
    });
    this.root.querySelector('.chat-search-results').addEventListener('click', function (e) {
      var hit = e.target.closest('[data-message]');
      if (hit) self.jumpTo(Number(hit.dataset.conversation), Number(hit.dataset.message));
    });
    this.list.addEventListener('click', function (e) {
      var item = e.target.closest('[data-id]');
      if (item) self.open(Number(item.dataset.id));
    });
    this.renderList();
  };

  // Message text search under the chat list (the server decrypts and matches recent messages)
  ChatView.prototype.searchMessages = function (q) {
    var box = this.root.querySelector('.chat-search-results');
    if (!box) return;
    if (q.length < 2) { box.hidden = true; box.innerHTML = ''; return; }
    box.hidden = false;
    box.innerHTML = '<h3>' + esc(L.searchMessages) + '</h3><p class="chat-empty">' + esc(L.searching) + '</p>';
    api('GET', U.search + '?q=' + encodeURIComponent(q)).then(function (data) {
      if (box.hidden) return;
      var hits = data.results.map(function (r) {
        var before = r.snippet.slice(0, r.match_at);
        var match = r.snippet.slice(r.match_at, r.match_at + r.match_length);
        var after = r.snippet.slice(r.match_at + r.match_length);
        return '<button type="button" class="chat-search-hit" data-conversation="' + r.conversation_id + '" data-message="' + r.id + '">' +
          '<span class="chat-item-top"><strong>' + esc(r.title) + '</strong><time>' + esc(shortWhen(r.created_at)) + '</time></span>' +
          '<span class="chat-search-snippet">' + esc(r.user_name) + ': ' + esc(before) + '<mark>' + esc(match) + '</mark>' + esc(after) + '</span></button>';
      }).join('');
      box.innerHTML = '<h3>' + esc(L.searchMessages) + '</h3>' + (hits || '<p class="chat-empty">' + esc(L.searchNone) + '</p>') +
        (data.complete ? '' : '<p class="chat-empty">' + esc(L.searchMore) + '</p>');
    }).catch(function () { box.hidden = true; });
  };

  // Opens a chat at a message: older pages load until it's there, then it's scrolled to and flashed
  ChatView.prototype.jumpTo = function (conversationId, messageId) {
    this.pendingJump = { id: messageId, pages: 0 };
    if (this.current === conversationId && this.screen === 'thread') this.renderMessages();
    else this.open(conversationId);
  };

  ChatView.prototype.followJump = function () {
    var jump = this.pendingJump;
    var t = thread(this.current);
    if (!jump || !t.loaded) return;
    this.jumpToNew = false;
    if (this.showMessage(jump.id)) { this.pendingJump = null; return; }
    if (!t.more || jump.pages >= 40) { this.pendingJump = null; return; }
    jump.pages += 1;
    this.loadOlder();
  };

  ChatView.prototype.showing = function (id) {
    if (this.mode === 'dock' && !dockOpen()) return false;
    return this.screen === 'thread' && this.current === id;
  };

  ChatView.prototype.setScreen = function (screen) {
    this.screen = screen;
    this.root.classList.toggle('chat-show-main', screen !== 'list');
  };

  ChatView.prototype.update = function (event, detail) {
    if (event === 'conversations' || event === 'conversation' || event === 'message' || event === 'read' || event === 'typing' || event === 'presence' || event === 'listFailed') {
      this.renderList();
    }
    if (this.screen !== 'thread' || !this.current) return;
    if (event === 'conversations' && !state.conversations[this.current]) return this.close();
    if (event === 'conversation' && detail === this.current) this.renderHeader();
    if ((event === 'message' && detail.conversation_id === this.current) || (event === 'messages' && detail === this.current)) {
      this.renderMessages();
    }
    if (event === 'read' && detail === this.current) this.renderSeen();
    if (event === 'typing' && detail === this.current) this.renderTyping();
    if (event === 'presence' || event === 'conversations') this.renderHeader();
    if (event === 'online') this.root.classList.toggle('chat-offline', !state.online && everConnected);
  };

  ChatView.prototype.renderList = function () {
    if (!state.loaded) {
      this.list.innerHTML = state.listFailed ?
        '<p class="chat-empty">' + esc(L.loadFailed) + ' <button type="button" class="chat-retry">' + esc(L.tryAgain) + '</button></p>' :
        '<p class="chat-empty">' + esc(L.loading) + '</p>';
      return;
    }
    var search = this.search;
    var items = conversationList().filter(function (c) {
      return !search || c.title.toLowerCase().indexOf(search) >= 0 ||
        c.members.some(function (m) { return m.name.toLowerCase().indexOf(search) >= 0; });
    });
    var current = this.screen === 'thread' ? this.current : null;
    this.list.innerHTML = items.length ? items.map(function (c) {
      var other = c.kind === 'direct' ? (c.members.find(function (m) { return m.id !== ME; }) || c.members[0]) : null;
      var icon = c.kind === 'reminders' ? botAvatar() : other ? personAvatar(other.id, other.name) :
        avatar(c.id, c.issue_id ? '#' : c.title, 'chat-avatar-group');
      return '<button type="button" role="listitem" class="chat-item' + (c.id === current ? ' chat-item-current' : '') +
        (c.unread ? ' chat-item-unread' : '') + '" data-id="' + c.id + '">' + icon +
        '<span class="chat-item-text"><span class="chat-item-top"><strong>' + esc(c.title) + '</strong>' +
        '<time>' + esc(shortWhen(c.last_message_at)) + '</time></span>' +
        '<span class="chat-item-bottom"><span class="chat-item-preview">' +
        (typingNames(c.id).length ? DOTS + '<span class="chat-visually-hidden">' + esc(typingNames(c.id).length === 1 ? fmt(L.typing, { name: typingNames(c.id)[0] }) : L.typingMany) + '</span>' :
          esc(c.last_message ? (c.kind === 'group' && c.last_message.kind === 'text' ? c.last_message.user_name + ': ' : '') + previewOf(c.last_message) : '')) +
        '</span>' + (c.muted ? '<span class="chat-muted" title="' + esc(L.unmute) + '">🔕</span>' : '') +
        (c.unread && c.mentioned ? '<span class="chat-mentioned" title="' + esc(fmt(L.mentionedYou, { name: '' }).trim()) + '">@</span>' : '') +
        (c.unread ? '<span class="chat-unread">' + c.unread + '</span>' : '') + '</span></span></button>';
    }).join('') : '<p class="chat-empty">' + esc(this.search ? '' : L.noConversations) + '</p>';
  };

  ChatView.prototype.open = function (id, fromHistory) {
    if (!state.conversations[id]) {
      var self = this;
      return loadConversation(id).then(function () { self.open(id, fromHistory); }).catch(function (error) {
        if (error.status !== 404) self.pending = id;
      });
    }
    this.pending = null;
    var changed = this.current !== id || this.screen !== 'thread';
    this.current = id;
    this.setScreen('thread');
    if (changed) {
      this.files = [];
      this.secret = false;
      this.replyTo = null;
      this.editing = null;
      // Where this person had read up to before opening it: the "New messages" line goes after that, and the
      // chat opens there instead of at the bottom
      var c = state.conversations[id];
      var me = c.members.find(function (m) { return m.id === ME; });
      this.unreadFrom = c.unread && me ? me.last_read_message_id : null;
      this.jumpToNew = this.unreadFrom !== null;
      this.renderThread();
    }
    if (this.mode === 'page' && !fromHistory) {
      var url = path(U.conversationPage, id);
      if (location.pathname !== url) history.pushState({ chat: id }, '', url);
    }
    if (this.mode === 'dock') saveDock();
    var self2 = this;
    loadMessages(id).then(function () { self2.readIfLooking(); }).catch(function () {});
    this.renderList();
    this.readIfLooking();
  };

  ChatView.prototype.close = function () {
    this.current = null;
    this.setScreen('list');
    this.main.innerHTML = '<p class="chat-placeholder">' + esc(L.pickConversation) + '</p>';
    if (this.mode === 'page' && location.pathname !== U.page) history.pushState({}, '', U.page);
    if (this.mode === 'dock') saveDock();
    this.renderList();
  };

  ChatView.prototype.readIfLooking = function () {
    if (this.screen !== 'thread' || !this.current || !viewing(this.current)) return;
    var last = lastMessageIn(this.current);
    var conversation = state.conversations[this.current];
    if (conversation && (conversation.unread || last)) markRead(this.current, last ? last.id : null);
  };

  ChatView.prototype.renderThread = function () {
    var self = this;
    var touchClass = touch ? ' chat-touch' : '';
    this.main.innerHTML =
      '<header class="chat-thread-head">' +
        '<button type="button" class="chat-icon-button chat-back" title="' + esc(L.back) + '" aria-label="' + esc(L.back) + '">←</button>' +
        '<div class="chat-thread-title"></div>' +
        '<div class="chat-menu-wrap"><button type="button" class="chat-icon-button chat-menu-button" aria-haspopup="true" aria-label="⋯">⋯</button>' +
        '<div class="chat-menu-list" hidden></div></div>' +
      '</header>' +
      '<div class="chat-members" hidden></div>' +
      '<div class="chat-messages" tabindex="0"></div>' +
      '<div class="chat-typing" aria-live="polite"></div>' +
      '<form class="chat-composer' + touchClass + '">' +
        '<div class="chat-mention-list" role="listbox" hidden></div>' +
        '<div class="chat-error" hidden></div>' +
        '<div class="chat-pending" hidden></div>' +
        '<div class="chat-replying" hidden></div>' +
        '<div class="chat-recording" hidden></div>' +
        '<div class="chat-compose-row">' +
          '<button type="button" class="chat-icon-button chat-attach" title="' + esc(L.attach) + '" aria-label="' + esc(L.attach) + '">📎</button>' +
          (touch ? '<button type="button" class="chat-icon-button chat-camera" title="' + esc(L.takePhoto) + '" aria-label="' + esc(L.takePhoto) + '">📷</button>' : '') +
          '<button type="button" class="chat-icon-button chat-secret" aria-pressed="false" title="' + esc(L.secretOn) + '" aria-label="' + esc(L.secretOn) + '">🔒</button>' +
          (canRecord() ? '<button type="button" class="chat-icon-button chat-mic" title="' + esc(L.recordVoice) + '" aria-label="' + esc(L.recordVoice) + '">🎤</button>' : '') +
          '<textarea rows="1" class="chat-input" placeholder="' + esc(L.messagePlaceholder) + '" aria-label="' + esc(L.messagePlaceholder) + '"></textarea>' +
          '<button type="submit" class="chat-send">' + esc(L.send) + '</button>' +
        '</div>' +
        '<input type="file" class="chat-file" multiple hidden>' +
        '<input type="file" class="chat-photo" accept="image/*" capture="environment" hidden>' +
      '</form>';

    this.messagesBox = this.main.querySelector('.chat-messages');
    this.input = this.main.querySelector('.chat-input');
    var form = this.main.querySelector('.chat-composer');

    this.main.querySelector('.chat-back').addEventListener('click', function () { self.close(); });
    this.main.querySelector('.chat-menu-button').addEventListener('click', function (e) {
      e.stopPropagation();
      var menu = self.main.querySelector('.chat-menu-list');
      menu.hidden = !menu.hidden;
    });
    this.main.addEventListener('click', function (e) {
      var menu = self.main.querySelector('.chat-menu-list');
      if (menu && !menu.hidden && !e.target.closest('.chat-menu-wrap')) menu.hidden = true;
      if (e.target.closest('.chat-members-toggle')) self.toggleMembers();
    });
    this.main.querySelector('.chat-menu-list').addEventListener('click', function (e) {
      var action = e.target.closest('[data-action]');
      if (action) self.menuAction(action.dataset.action);
    });
    this.messagesBox.addEventListener('scroll', function () {
      if (self.messagesBox.scrollTop < 40) self.loadOlder();
    });
    this.messagesBox.addEventListener('click', function (e) {
      var reveal = e.target.closest('.chat-reveal');
      if (reveal) return self.reveal(Number(reveal.dataset.id));
      var actions = e.target.closest('.chat-actions');
      if (actions) {
        var open = actions.getAttribute('aria-expanded');
        self.closeActions();
        if (!open) self.openActions(actions);
        return;
      }
      if (!e.target.closest('.chat-action-menu')) self.closeActions();
      var quote = e.target.closest('.chat-quote');
      if (quote) return self.showMessage(Number(quote.dataset.quote));
      var reaction = e.target.closest('.chat-reaction');
      if (reaction) return self.react(Number(reaction.dataset.id), reaction.dataset.emoji);
      var botButton = e.target.closest('.chat-bot-button');
      if (botButton) return self.botAction(botButton);
      if (e.target.closest('.chat-older')) self.loadOlder();
    });

    this.main.querySelector('.chat-attach').addEventListener('click', function () { self.main.querySelector('.chat-file').click(); });
    var mic = this.main.querySelector('.chat-mic');
    if (mic) mic.addEventListener('click', function () { self.startRecording(); });
    this.main.querySelector('.chat-recording').addEventListener('click', function (e) {
      if (e.target.closest('.chat-record-send')) self.stopRecording(true);
      else if (e.target.closest('.chat-record-cancel')) self.stopRecording(false);
    });
    var camera = this.main.querySelector('.chat-camera');
    if (camera) camera.addEventListener('click', function () { self.main.querySelector('.chat-photo').click(); });
    this.main.querySelectorAll('.chat-file, .chat-photo').forEach(function (input) {
      input.addEventListener('change', function () {
        Array.prototype.forEach.call(input.files, function (file) { self.files.push(file); });
        input.value = '';
        self.renderPending();
      });
    });
    this.main.querySelector('.chat-pending').addEventListener('click', function (e) {
      var remove = e.target.closest('[data-index]');
      if (!remove) return;
      self.files.splice(Number(remove.dataset.index), 1);
      self.renderPending();
    });
    this.main.querySelector('.chat-secret').addEventListener('click', function () {
      self.secret = !self.secret;
      self.renderSecret();
      self.input.focus();
    });
    this.input.addEventListener('input', function () {
      self.autosize();
      self.suggestMentions();
      if (self.input.value.trim()) sendTyping(self.current);
    });
    this.input.addEventListener('keydown', function (e) {
      if (self.mentionKey(e)) return;
      if (e.key === 'Escape' && (self.replyTo || self.editing)) { self.cancelContext(); return; }
      if (e.key === 'Enter' && !e.shiftKey && !touch && !e.isComposing) {
        e.preventDefault();
        self.send();
      }
    });
    this.main.querySelector('.chat-replying').addEventListener('click', function (e) {
      if (e.target.closest('.chat-reply-cancel')) self.cancelContext();
    });
    // mousedown, not click, so the message box keeps focus and its caret
    this.main.querySelector('.chat-mention-list').addEventListener('mousedown', function (e) {
      var choice = e.target.closest('[data-index]');
      if (!choice) return;
      e.preventDefault();
      self.pickMention(Number(choice.dataset.index));
    });
    this.input.addEventListener('blur', function () {
      setTimeout(function () { var l = self.main.querySelector('.chat-mention-list'); if (l) l.hidden = true; }, 150);
    });
    form.addEventListener('submit', function (e) {
      e.preventDefault();
      self.send();
    });
    // Paste a screenshot straight in
    this.input.addEventListener('paste', function (e) {
      var files = Array.prototype.filter.call((e.clipboardData && e.clipboardData.files) || [], function (f) { return f.size; });
      if (!files.length) return;
      e.preventDefault();
      files.forEach(function (f) { self.files.push(f); });
      self.renderPending();
    });

    // The Reminders chat takes plain words: no files, photos, secrets or voice
    var conversation = state.conversations[this.current];
    if (conversation && conversation.kind === 'reminders') {
      this.main.querySelectorAll('.chat-attach, .chat-camera, .chat-secret, .chat-mic').forEach(function (b) { b.hidden = true; });
      this.input.setAttribute('aria-label', L.reminderPlaceholder);
    }

    this.renderHeader();
    this.renderMessages(true);
    this.renderTyping();
    this.renderSecret();
    if (!touch) this.input.focus();
  };

  // ---- @mentions: typing @ offers the chat's other members; picking one puts @login in the message

  ChatView.prototype.mentionQuery = function () {
    var before = this.input.value.slice(0, this.input.selectionStart);
    var match = before.match(/(^|[^\w@.])@([\w.\-@]*)$/);
    return match ? { text: match[2], start: before.length - match[2].length - 1 } : null;
  };

  ChatView.prototype.suggestMentions = function () {
    var list = this.main.querySelector('.chat-mention-list');
    var c = state.conversations[this.current];
    var query = this.mentionQuery();
    if (!list || !c || !query) { if (list) list.hidden = true; return; }
    var q = query.text.toLowerCase();
    var pool = c.members;
    if (c.kind === 'reminders') {
      // Reminders can be for anyone who can chat, not just this chat's members
      var self = this;
      if (this.userQuery !== q) {
        this.userQuery = q;
        api('GET', U.users + '?q=' + encodeURIComponent(q)).then(function (data) {
          if (self.userQuery !== q) return;
          self.userPool = data.users;
          self.suggestMentions();
        }).catch(function () {});
      }
      pool = this.userPool || [];
    }
    this.mentionChoices = pool.filter(function (m) {
      return m.id !== ME && m.login && (m.login.toLowerCase().indexOf(q) === 0 ||
        m.name.toLowerCase().split(/\s+/).some(function (w) { return w.indexOf(q) === 0; }));
    }).slice(0, 8);
    if (!this.mentionChoices.length) { list.hidden = true; return; }
    this.mentionIndex = Math.min(this.mentionIndex || 0, this.mentionChoices.length - 1);
    var index = this.mentionIndex;
    list.innerHTML = this.mentionChoices.map(function (m, i) {
      return '<button type="button" role="option" class="chat-mention-choice' + (i === index ? ' chat-mention-active' : '') +
        '" data-index="' + i + '" aria-selected="' + (i === index) + '">' + personAvatar(m.id, m.name, 'chat-avatar-small') +
        '<span>' + esc(m.name) + '</span><small>@' + esc(m.login) + '</small></button>';
    }).join('');
    list.hidden = false;
  };

  ChatView.prototype.pickMention = function (i) {
    var member = (this.mentionChoices || [])[i];
    var query = this.mentionQuery();
    if (!member || !query) return;
    var value = this.input.value;
    var end = this.input.selectionStart;
    var insert = '@' + member.login + ' ';
    this.input.value = value.slice(0, query.start) + insert + value.slice(end);
    var caret = query.start + insert.length;
    this.input.setSelectionRange(caret, caret);
    this.main.querySelector('.chat-mention-list').hidden = true;
    this.mentionIndex = 0;
    this.input.focus();
    this.autosize();
  };

  // Arrow keys, Enter/Tab and Escape while the list is open; true when the key was used
  ChatView.prototype.mentionKey = function (e) {
    var list = this.main.querySelector('.chat-mention-list');
    if (!list || list.hidden || !this.mentionChoices || !this.mentionChoices.length) return false;
    var count = this.mentionChoices.length;
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      this.mentionIndex = (this.mentionIndex + (e.key === 'ArrowDown' ? 1 : count - 1)) % count;
      this.suggestMentions();
    } else if (e.key === 'Enter' || e.key === 'Tab') {
      this.pickMention(this.mentionIndex);
    } else if (e.key === 'Escape') {
      list.hidden = true;
    } else {
      return false;
    }
    e.preventDefault();
    return true;
  };

  ChatView.prototype.autosize = function () {
    this.input.style.height = 'auto';
    this.input.style.height = Math.min(this.input.scrollHeight, 160) + 'px';
  };

  ChatView.prototype.renderHeader = function () {
    var c = state.conversations[this.current];
    if (!c || !this.main.querySelector('.chat-thread-title')) return;
    var group = c.kind === 'group';
    var other = group ? null : c.members.find(function (m) { return m.id !== ME; });
    var others = c.members.filter(function (m) { return m.id !== ME; }).map(function (m) { return m.name; });
    var sub = group ? '<button type="button" class="chat-members-toggle" aria-expanded="false" title="' +
      esc(fmt(L.members, { count: c.members.length })) + '">' + esc(others.concat(L.you).join(', ')) + '</button>' :
      (other && state.present[other.id] ? '<span class="chat-online-text">' + esc(L.online) + '</span>' : '');
    var issue = c.issue_id ? (sub ? '<span class="chat-sep">\u00a0·</span>' : '') + '<a href="' + esc(path(U.issue, c.issue_id)) + '">' + esc(L.openIssue) + '</a>' : '';
    this.main.querySelector('.chat-thread-title').innerHTML = '<strong>' + esc(c.title) + '</strong>' +
      ((sub || issue) ? '<small>' + sub + issue + '</small>' : '');
    var panel = this.main.querySelector('.chat-members');
    panel.innerHTML = '<ul>' + c.members.map(function (m) {
      return '<li>' + personAvatar(m.id, m.name, 'chat-avatar-small') + '<span>' + esc(m.name) +
        (m.id === ME ? ' <em>(' + esc(L.you) + ')</em>' : '') + '</span></li>';
    }).join('') + '</ul>';
    if (!group) panel.hidden = true;
    var items = [];
    if (group) items.push(['people', L.showPeople], ['add', L.addPeople], ['rename', L.rename]);
    items.push(['mute', c.muted ? L.unmute : L.mute]);
    if (this.mode === 'dock') items.push(['page', L.openPage]);
    if (group) items.push(['leave', L.leave]);
    this.main.querySelector('.chat-menu-list').innerHTML = items.map(function (i) {
      return '<button type="button" data-action="' + i[0] + '">' + esc(i[1]) + '</button>';
    }).join('');
  };

  ChatView.prototype.toggleMembers = function (show) {
    var panel = this.main.querySelector('.chat-members');
    if (!panel) return;
    panel.hidden = show === undefined ? !panel.hidden : !show;
    var toggle = this.main.querySelector('.chat-members-toggle');
    if (toggle) toggle.setAttribute('aria-expanded', String(!panel.hidden));
  };

  ChatView.prototype.menuAction = function (action) {
    var self = this;
    var c = state.conversations[this.current];
    this.main.querySelector('.chat-menu-list').hidden = true;
    if (!c) return;
    if (action === 'people') return this.toggleMembers(true);
    if (action === 'add') return this.showPeople(c.id);
    if (action === 'page') { window.location.href = path(U.conversationPage, c.id); return; }
    if (action === 'rename') {
      var name = window.prompt(L.rename, c.name || '');
      if (name === null) return;
      return api('PATCH', path(U.conversation, c.id), { name: name }).then(function (data) {
        state.conversations[c.id] = data;
        emit('conversation', c.id);
      }).catch(function (e) { self.showError(e.message); });
    }
    if (action === 'mute') {
      return api('POST', path(U.mute, c.id), { muted: !c.muted }).then(function (data) {
        state.conversations[c.id] = data;
        emit('conversation', c.id);
        updateBadges();
      }).catch(function (e) { self.showError(e.message); });
    }
    if (action === 'leave' && window.confirm(L.leaveConfirm)) {
      return api('DELETE', path(U.membership, c.id)).then(function () {
        delete state.conversations[c.id];
        delete state.threads[c.id];
        self.close();
        emit('conversations');
      }).catch(function (e) { self.showError(e.message); });
    }
  };

  ChatView.prototype.atBottom = function () {
    var box = this.messagesBox;
    return box.scrollHeight - box.scrollTop - box.clientHeight < 60;
  };

  ChatView.prototype.renderMessages = function (forceBottom) {
    var box = this.messagesBox;
    if (!box) return;
    var t = thread(this.current);
    var c = state.conversations[this.current];
    var stick = forceBottom || this.atBottom();
    var fromBottom = box.scrollHeight - box.scrollTop;
    var html = t.more && t.loaded ? '<button type="button" class="chat-older">' + esc(L.loadOlder) + '</button>' : '';
    var previous = null;  // the message before, for grouping (null after a system or bot line)
    var lastDay = null;   // for the day lines, which those don't break
    var unreadFrom = this.unreadFrom;
    var divided = false;
    t.messages.forEach(function (m) {
      var date = new Date(m.created_at);
      if (!lastDay || !sameDay(lastDay, date)) {
        html += '<div class="chat-day"><span>' + esc(dayLabel(date)) + '</span></div>';
        previous = null;
      }
      lastDay = date;
      if (unreadFrom !== null && !divided && m.id > unreadFrom && m.user_id !== ME) {
        html += '<div class="chat-new-divider"><span>' + esc(L.newMessages) + '</span></div>';
        divided = true;
        previous = null;
      }
      if (m.kind === 'system') {
        html += '<div class="chat-system">' + esc(m.body) + ' <time>' + esc(timeOf(m.created_at)) + '</time></div>';
        previous = null;
        return;
      }
      if (m.kind === 'reminder' || m.kind === 'bot') {
        html += '<div class="chat-message chat-bot-message' + (m.kind === 'reminder' ? ' chat-bot-alert' : '') + '" data-id="' + m.id + '">' +
          botAvatar() + '<div class="chat-bubble-wrap"><div class="chat-bubble">' + messageBody(m) + botControls(m) +
          '<time title="' + esc(date.toLocaleString()) + '">' + esc(timeOf(m.created_at)) + '</time></div></div></div>';
        previous = null;
        return;
      }
      var grouped = previous && previous.user_id === m.user_id && date - new Date(previous.created_at) < 5 * 60000;
      var mine = m.user_id === ME;
      html += '<div class="chat-message' + (mine ? ' chat-mine' : '') + (grouped ? ' chat-grouped' : '') + '" data-id="' + m.id + '">' +
        (mine || grouped ? '' : avatar(m.user_id, m.user_name)) +
        '<div class="chat-bubble-wrap">' +
        (mine || grouped || (c && c.kind === 'direct') ? '' : '<div class="chat-author">' + esc(m.user_name) + '</div>') +
        '<div class="chat-bubble' + (m.secret ? ' chat-secret-bubble' : '') + '">' + quoteHtml(m) + messageBody(m) +
        '<time title="' + esc(date.toLocaleString()) + '">' + (m.edited ? '<span class="chat-edited">' + esc(L.edited) + '</span> ' : '') + esc(timeOf(m.created_at)) + '</time></div>' +
        reactionsHtml(m) +
        (!m.deleted ? '<button type="button" class="chat-actions" data-id="' + m.id + '" title="' + esc(L.actions) + '" aria-label="' + esc(L.actions) + '" aria-haspopup="true">⋯</button>' : '') +
        '</div></div>';
      previous = m;
    });
    html += '<div class="chat-seen"></div>';
    box.innerHTML = html;
    this.renderSeen();
    fillIssueLinks(box);
    box.querySelectorAll('img').forEach(function (img) {
      img.addEventListener('load', function () { if (stick) box.scrollTop = box.scrollHeight; });
      // A thumbnail is made the first time it's asked for; two people asking at once can miss it: try again
      img.addEventListener('error', function () {
        if (img.dataset.retried) return;
        img.dataset.retried = '1';
        setTimeout(function () { img.src = img.src.split('?')[0] + '?retry=1'; }, 1500);
      });
    });
    // Browsers record WebM without a length, so the player can't show one: seeking to the end once makes the
    // browser work it out
    box.querySelectorAll('.chat-audio audio').forEach(function (a) {
      a.addEventListener('loadedmetadata', function () {
        if (a.duration !== Infinity) return;
        a.addEventListener('timeupdate', function back() {
          a.removeEventListener('timeupdate', back);
          a.currentTime = 0;
        });
        a.currentTime = 1e101;
      });
    });
    var divider = this.jumpToNew && t.loaded && box.querySelector('.chat-new-divider');
    if (divider) {
      this.jumpToNew = false;
      stick = false;
      box.scrollTop = Math.max(0, divider.offsetTop - box.offsetTop - 12);
    } else if (stick) {
      box.scrollTop = box.scrollHeight;
    } else {
      box.scrollTop = box.scrollHeight - fromBottom;
    }
    if (t.loaded) this.jumpToNew = false;
    if (this.pendingJump) this.followJump();
    this.readIfLooking();
  };

  function messageBody(m) {
    if (m.deleted) return '<em class="chat-gone">' + esc(L.deleted) + '</em>';
    if (m.secret && m.expired) return '<em class="chat-gone">🔒 ' + esc(L.secretExpired) + '</em>';
    var html = '';
    if (m.secret && !m.revealed) {
      html = '<button type="button" class="chat-reveal" data-id="' + m.id + '">🔒 ' + esc(L.secretMessage) +
        (m.attachment_count ? ' · ' + esc(fmt(L.secretFiles, { count: m.attachment_count })) : '') +
        '<span>' + esc(L.reveal) + '</span></button>';
    } else {
      html = (m.body ? '<div class="chat-text' + (m.html ? ' chat-markdown' : '') + '">' + (m.html ? renderHtml(m.html) : renderText(m.body)) + '</div>' : '') + attachmentsHtml(m.attachments || []);
    }
    if (m.secret) {
      var meta = [];
      if (m.expires_at) meta.push(fmt(L.secretExpires, { time: new Date(m.expires_at).toLocaleString([], { weekday: 'short', hour: 'numeric', minute: '2-digit' }) }));
      if (m.seen_by && m.seen_by.length) meta.push(fmt(L.revealedBy, { names: m.seen_by.join(', ') }));
      if (meta.length) html += '<small class="chat-secret-meta">' + esc(meta.join(' · ')) + '</small>';
    }
    return html;
  }

  // The Reminders bot's buttons under its message: Snooze/Done/Stop on a reminder that went off, Cancel on one
  // waiting to, or what became of it; and the list of upcoming reminders
  function botControls(m) {
    var b = m.bot || {};
    var r = b.reminder;
    var html = '';
    function button(label, attrs, extraClass) {
      return '<button type="button" class="chat-bot-button' + (extraClass ? ' ' + extraClass : '') + '" ' + attrs + '>' + esc(label) + '</button>';
    }
    function act(reminder, what, snooze) {
      return 'data-reminder="' + reminder.id + '" data-do="' + what + '" data-message="' + m.id + '"' + (snooze ? ' data-snooze="' + snooze + '"' : '');
    }
    function status(text) { return '<span class="chat-bot-status">' + esc(text) + '</span>'; }
    function settled(reminder) {
      return { cancelled: L.reminderCancelled, done: L.reminderFinished, sent: L.reminderWentOff }[reminder.status] || '';
    }

    if (b.type === 'due' && r) {
      var open = r.manageable && (r.status === 'sent' || (r.recurring && r.status === 'pending'));
      if (b.state === 'done') html = status('✓ ' + L.reminderFinished);
      else if (b.state === 'snoozed') html = status(fmt(L.reminderSnoozed, { when: r.snooze_until_text || '' }));
      else if (b.state === 'stopped') html = status(L.reminderStopped);
      else if (open) {
        html = button(L.reminderSnooze10m, act(r, 'snooze', '10m')) + button(L.reminderSnooze1hShort, act(r, 'snooze', '1h')) +
          button(L.reminderSnoozeTomorrow, act(r, 'snooze', 'tomorrow')) + button('✓ ' + L.reminderDone, act(r, 'done'), 'chat-bot-primary') +
          (r.recurring ? button(L.reminderStop, act(r, 'stop')) : '');
      } else if (settled(r)) html = status(settled(r));
      if (b.about) html += button(L.reminderGoToMessage, 'data-jump-conversation="' + b.about.conversation_id + '" data-jump-message="' + b.about.message_id + '"', 'chat-bot-link');
    } else if (b.type === 'set' && r) {
      html = (r.status === 'pending' || r.status === 'sending') && r.manageable ? button(L.reminderCancel, act(r, 'cancel')) : status(settled(r));
    } else if (b.type === 'list' && (b.reminders || []).length) {
      html = '<ul class="chat-bot-list">' + b.reminders.map(function (x) {
        var who = x.user_id !== ME ? ' · ' + fmt(L.reminderFor, { name: x.user_name }) : '';
        return '<li><span><strong>' + esc(x.text) + '</strong><small>' + esc(x.when + who) + '</small></span>' +
          (x.status === 'pending' && x.manageable ? button(L.reminderCancel, act(x, 'cancel')) : '') + '</li>';
      }).join('') + '</ul>';
    }
    return html ? '<div class="chat-bot-controls">' + html + '</div>' : '';
  }

  function quoteHtml(m) {
    var q = m.reply_to;
    if (!q) return '';
    return '<button type="button" class="chat-quote" data-quote="' + q.id + '"><strong>' + esc(q.user_name) + '</strong>' +
      '<span>' + esc(q.preview) + '</span></button>';
  }

  // Reactions under a bubble: each emoji with how many, who (on hover), and mine marked; tap one to toggle it
  function reactionsHtml(m) {
    if (!m.reactions || !m.reactions.length) return '';
    return '<div class="chat-reactions">' + m.reactions.map(function (r) {
      var mine = r.user_ids.indexOf(ME) >= 0;
      return '<button type="button" class="chat-reaction' + (mine ? ' chat-reaction-mine' : '') + '" data-id="' + m.id +
        '" data-emoji="' + esc(r.emoji) + '" title="' + esc(r.names.join(', ')) + '" aria-pressed="' + mine + '">' +
        esc(r.emoji) + ' <span>' + r.user_ids.length + '</span></button>';
    }).join('') + '</div>';
  }

  // The ⋯ menu on a message: reactions, then what this person can do with it
  ChatView.prototype.messageActions = function (m) {
    var items = [];
    if (m.kind === 'text') items.push(['reply', L.replyTo]);
    if (m.kind === 'text' && !m.secret) items.push(['issue', L.sendToIssue]);
    if (m.kind === 'text' && !m.deleted) items.push(['remind', L.remindMe]);
    if (m.user_id === ME && m.kind === 'text' && !m.secret && Date.now() - new Date(m.created_at) < (config.editMinutes || 15) * 60000) {
      items.push(['edit', L.edit]);
    }
    if (m.user_id === ME && m.kind === 'text') items.push(['delete', L['delete']]);
    return items;
  };

  ChatView.prototype.openActions = function (button) {
    this.closeActions();
    var self = this;
    var m = thread(this.current).messages.find(function (x) { return x.id === Number(button.dataset.id); });
    if (!m) return;
    var menu = el('<div class="chat-action-menu" role="menu">' +
      '<div class="chat-action-emoji">' + (config.reactions || []).map(function (e) {
        return '<button type="button" role="menuitem" data-emoji="' + esc(e) + '" title="' + esc(L.react) + ' ' + esc(e) + '">' + esc(e) + '</button>';
      }).join('') + '</div>' +
      this.messageActions(m).map(function (i) {
        return '<button type="button" role="menuitem" class="chat-action-item" data-action="' + i[0] + '">' + esc(i[1]) + '</button>';
      }).join('') + '</div>');
    menu.dataset.id = m.id;
    button.parentNode.appendChild(menu);
    button.setAttribute('aria-expanded', 'true');
    // Opens upward when there isn't room under the message
    if (menu.getBoundingClientRect().bottom > this.messagesBox.getBoundingClientRect().bottom) menu.classList.add('chat-action-up');
    menu.addEventListener('click', function (e) {
      var emoji = e.target.closest('[data-emoji]');
      var action = e.target.closest('[data-action]');
      self.closeActions();
      if (emoji) self.react(m.id, emoji.dataset.emoji);
      else if (action) self.messageAction(action.dataset.action, m);
    });
    var first = menu.querySelector('button');
    if (first) first.focus();
  };

  ChatView.prototype.closeActions = function () {
    if (!this.messagesBox) return;
    this.messagesBox.querySelectorAll('.chat-action-menu').forEach(function (menu) { menu.remove(); });
    this.messagesBox.querySelectorAll('.chat-actions[aria-expanded]').forEach(function (b) { b.removeAttribute('aria-expanded'); });
  };

  ChatView.prototype.messageAction = function (action, m) {
    if (action === 'delete') return this.remove(m.id);
    if (action === 'reply') return this.setReply(m);
    if (action === 'edit') return this.setEditing(m);
    if (action === 'issue') return this.sendToIssue(m);
    if (action === 'remind') {
      var self = this;
      return reminderDialog(this.main, { chat_message_id: m.id }, function (reminder) {
        self.notice(esc(fmt(L.reminderSetOk, { when: reminder.when })));
      });
    }
  };

  // A bot button: snooze, done, stop or cancel (the server then refreshes the message everywhere), or go to the
  // message a reminder is about
  ChatView.prototype.botAction = function (button) {
    if (button.dataset.jumpConversation) {
      return this.jumpTo(Number(button.dataset.jumpConversation), Number(button.dataset.jumpMessage));
    }
    var self = this;
    var row = button.closest('.chat-bot-controls');
    row.querySelectorAll('button').forEach(function (b) { b.disabled = true; });
    api('POST', path(U.reminderAct, button.dataset.reminder), {
      'do': button.dataset['do'], snooze: button.dataset.snooze, message_id: Number(button.dataset.message)
    }).catch(function (e) {
      row.querySelectorAll('button').forEach(function (b) { b.disabled = false; });
      self.showError(e.message);
    });
  };

  // ---- Voice messages: tap 🎤 to record, ✓ sends it as an audio file, ✕ throws it away

  var VOICE_MAX_SECONDS = 120;

  function canRecord() {
    return !!(window.MediaRecorder && navigator.mediaDevices && navigator.mediaDevices.getUserMedia);
  }

  // Chrome and Firefox record WebM/Opus; Safari records MP4/AAC
  function voiceFormat() {
    var formats = [['audio/webm;codecs=opus', 'webm'], ['audio/webm', 'webm'], ['audio/mp4', 'm4a'], ['audio/ogg;codecs=opus', 'ogg']];
    for (var i = 0; i < formats.length; i++) {
      if (MediaRecorder.isTypeSupported && MediaRecorder.isTypeSupported(formats[i][0])) return { mime: formats[i][0], ext: formats[i][1] };
    }
    return { mime: '', ext: 'webm' };
  }

  ChatView.prototype.startRecording = function () {
    if (this.recorder) return;
    if (this.editing) this.setEditing(null);
    var self = this;
    var bar = this.main.querySelector('.chat-recording');
    navigator.mediaDevices.getUserMedia({ audio: true }).then(function (stream) {
      var format = voiceFormat();
      var recorder = new MediaRecorder(stream, format.mime ? { mimeType: format.mime } : undefined);
      var chunks = [];
      var started = Date.now();
      self.recorder = recorder;
      recorder.ondataavailable = function (e) { if (e.data && e.data.size) chunks.push(e.data); };
      recorder.onstop = function () {
        stream.getTracks().forEach(function (t) { t.stop(); });
        clearInterval(self.recordTimer);
        bar.hidden = true;
        self.recorder = null;
        if (!recorder.keep || !chunks.length) return;
        var type = (recorder.mimeType || format.mime || 'audio/webm').split(';')[0];
        var ext = type === 'audio/mp4' ? 'm4a' : (type.split('/')[1] || format.ext);
        var stamp = new Date().toISOString().slice(0, 19).replace(/[-:T]/g, '');
        self.files.push(new File(chunks, 'voice-' + stamp + '.' + ext, { type: type }));
        self.renderPending();
        self.send();
      };
      var tick = function () {
        var seconds = Math.floor((Date.now() - started) / 1000);
        bar.querySelector('.chat-record-time').textContent = Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0');
        if (seconds >= VOICE_MAX_SECONDS) self.stopRecording(true);
      };
      bar.innerHTML = '<span class="chat-record-dot" aria-hidden="true"></span><span>' + esc(L.recording) + '</span> ' +
        '<span class="chat-record-time">0:00</span>' +
        '<button type="button" class="chat-record-cancel" title="' + esc(L.cancel) + '" aria-label="' + esc(L.cancel) + '">×</button>' +
        '<button type="button" class="chat-record-send" title="' + esc(L.send) + '" aria-label="' + esc(L.send) + '">✓</button>';
      bar.hidden = false;
      recorder.start(1000);
      self.recordTimer = setInterval(tick, 250);
    }).catch(function () { self.showError(L.micBlocked); });
  };

  ChatView.prototype.stopRecording = function (keep) {
    if (!this.recorder) return;
    this.recorder.keep = keep;
    if (this.recorder.state !== 'inactive') this.recorder.stop();
  };

  // Send to issue: find an issue by number or subject, then the message becomes a note on it
  ChatView.prototype.sendToIssue = function (m) {
    var self = this;
    var dialog = el('<div class="chat-dialog" role="dialog" aria-label="' + esc(L.sendToIssue) + '">' +
      '<div class="chat-dialog-box"><header><strong>' + esc(L.sendToIssue) + '</strong>' +
      '<button type="button" class="chat-dialog-close" aria-label="' + esc(L.close) + '">×</button></header>' +
      '<input type="search" class="chat-issue-search" placeholder="' + esc(L.findIssue) + '" aria-label="' + esc(L.findIssue) + '">' +
      '<div class="chat-issue-results" role="listbox"></div><p class="chat-dialog-status" role="status"></p></div></div>');
    this.main.appendChild(dialog);
    var search = dialog.querySelector('.chat-issue-search');
    var results = dialog.querySelector('.chat-issue-results');
    var status = dialog.querySelector('.chat-dialog-status');
    var close = function () { dialog.remove(); self.input.focus(); };
    var timer = null;
    var find = function () {
      var q = search.value.trim();
      if (!q) { results.innerHTML = ''; return; }
      api('GET', U.issues + '?q=' + encodeURIComponent(q)).then(function (data) {
        if (search.value.trim() !== q) return;
        results.innerHTML = data.issues.length ? data.issues.map(function (i) {
          return '<button type="button" role="option" class="chat-issue-choice" data-id="' + i.id + '"' + (i.notes ? '' : ' disabled title="' + esc(L.noNotes) + '"') + '>' +
            '<strong>#' + i.id + '</strong> ' + esc(i.subject) + '<small>' + esc(i.project + ' · ' + i.status) + '</small></button>';
        }).join('') : '<p class="chat-empty">' + esc(L.noIssues) + '</p>';
      }).catch(function () {});
    };
    search.addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(find, 250); });
    dialog.addEventListener('keydown', function (e) { if (e.key === 'Escape') close(); });
    dialog.addEventListener('click', function (e) {
      if (e.target === dialog || e.target.closest('.chat-dialog-close')) return close();
      var choice = e.target.closest('.chat-issue-choice');
      if (!choice || choice.disabled) return;
      results.querySelectorAll('button').forEach(function (b) { b.disabled = true; });
      api('POST', path(U.messageIssue, m.id), { issue_id: Number(choice.dataset.id) }).then(function (data) {
        close();
        self.notice('<a href="' + esc(data.url) + '">' + esc(fmt(L.sentToIssue, { id: data.issue_id }) + ' ' + data.subject) + '</a>');
      }).catch(function (err) {
        status.textContent = err.message;
        results.querySelectorAll('button').forEach(function (b) { b.disabled = false; });
      });
    });
    search.focus();
  };

  // ---- Reminders: "Remind me" on a chat message (⋯ menu) or an issue page

  var REMINDER_QUICK = [['in 20 minutes', 'reminderIn20m'], ['in 1 hour', 'reminderIn1h'], ['in 3 hours', 'reminderIn3h'],
                        ['tomorrow', 'reminderTomorrow'], ['monday', 'reminderMonday']];

  // Quick picks, or "when" in plain words ("friday 2pm"). about: { chat_message_id } or { issue_id }. On an issue
  // it also lists this person's reminders for it, with Cancel.
  function reminderDialog(container, about, done, onClose) {
    var dialog = el('<div class="chat-dialog chat-reminder-dialog" role="dialog" aria-label="' + esc(L.remindMe) + '">' +
      '<div class="chat-dialog-box"><header><strong>⏰ ' + esc(L.remindMe) + '</strong>' +
      '<button type="button" class="chat-dialog-close" aria-label="' + esc(L.close) + '">×</button></header>' +
      '<div class="chat-reminder-quick">' + REMINDER_QUICK.map(function (q) {
        return '<button type="button" data-when="' + esc(q[0]) + '">' + esc(L[q[1]]) + '</button>';
      }).join('') + '</div>' +
      '<form class="chat-reminder-form">' +
        '<label>' + esc(L.reminderWhen) + '<input type="text" name="when" autocomplete="off" placeholder="' + esc(L.reminderWhenPlaceholder) + '"></label>' +
        (about.issue_id ? '<label>' + esc(L.reminderNote) + '<input type="text" name="note" maxlength="200" autocomplete="off"></label>' : '') +
        '<button type="submit">' + esc(L.reminderSetButton) + '</button>' +
      '</form>' +
      '<p class="chat-dialog-status" role="status"></p>' +
      (about.issue_id ? '<div class="chat-reminder-existing"></div>' : '') +
      '</div></div>');
    container.appendChild(dialog);
    var form = dialog.querySelector('form');
    var whenInput = form.querySelector('[name=when]');
    var note = form.querySelector('[name=note]');
    var status = dialog.querySelector('.chat-dialog-status');
    var existing = dialog.querySelector('.chat-reminder-existing');
    var close = function () { dialog.remove(); if (onClose) onClose(); };
    var busy = function (on) { dialog.querySelectorAll('button, input').forEach(function (b) { b.disabled = on; }); };

    function set(when) {
      if (!when) { whenInput.focus(); return; }
      busy(true);
      api('POST', U.reminders, Object.assign({ when: when, note: note ? note.value : '' }, about)).then(function (data) {
        close();
        if (done) done(data.reminder);
      }).catch(function (e) {
        busy(false);
        status.textContent = e.message;
      });
    }

    function listExisting() {
      if (!existing) return;
      api('GET', U.reminders + '?issue_id=' + encodeURIComponent(about.issue_id)).then(function (data) {
        var mine = data.reminders.filter(function (r) { return r.status === 'pending'; });
        existing.innerHTML = mine.length ? '<h4>' + esc(L.reminderYours) + '</h4><ul class="chat-bot-list">' + mine.map(function (r) {
          return '<li><span><strong>' + esc(r.text) + '</strong><small>' + esc(r.when) + '</small></span>' +
            (r.manageable ? '<button type="button" class="chat-bot-button" data-cancel="' + r.id + '">' + esc(L.reminderCancel) + '</button>' : '') + '</li>';
        }).join('') + '</ul>' : '';
      }).catch(function () {});
    }

    dialog.addEventListener('keydown', function (e) { if (e.key === 'Escape') close(); });
    dialog.addEventListener('click', function (e) {
      if (e.target === dialog || e.target.closest('.chat-dialog-close')) return close();
      var quick = e.target.closest('[data-when]');
      if (quick) return set(quick.dataset.when);
      var cancel = e.target.closest('[data-cancel]');
      if (cancel) {
        cancel.disabled = true;
        api('POST', path(U.reminderAct, cancel.dataset.cancel), { 'do': 'cancel' }).then(listExisting).catch(function (err) {
          status.textContent = err.message;
        });
      }
    });
    form.addEventListener('submit', function (e) {
      e.preventDefault();
      set(whenInput.value.trim());
    });
    listExisting();
    whenInput.focus();
  }

  // On an issue page, outside the chat views: a floating copy of the dialog, and a toast saying when
  function issueReminder(button) {
    var host = el('<div class="chat-app chat-overlay"></div>');
    document.body.appendChild(host);
    reminderDialog(host, { issue_id: Number(button.dataset.issueId) }, function (reminder) {
      showToast({ conversationId: 0, title: L.reminders, body: fmt(L.reminderSetOk, { when: reminder.when }) });
    }, function () { host.remove(); button.focus(); });
  }

  // ---- "Send to…" links (the :view_send_to_links hook): sends a page's link to people or group chats

  // A link's text in Markdown, without its special characters meaning anything
  function escapeMarkdown(text) { return String(text).replace(/[\\\[\]*_`<>~]/g, '\\$&'); }

  // Each person picked gets it in their direct chat; each group in its own
  function sendToDialog(button) {
    var url = new URL(button.dataset.url, window.location.href).href;
    var title = button.dataset.title;
    var permissions = button.dataset.permissions || '';
    var host = el('<div class="chat-app chat-overlay"></div>');
    var dialog = el('<div class="chat-dialog chat-send-to-dialog" role="dialog" aria-modal="true" aria-label="' + esc(L.sendTo) + '">' +
      '<form class="chat-dialog-box"><header><strong>' + esc(L.sendTo) + '</strong>' +
      '<button type="button" class="chat-dialog-close" aria-label="' + esc(L.close) + '">×</button></header>' +
      '<div class="chat-send-to-what">' + esc(title) + '</div>' +
      '<div class="chat-picked"></div>' +
      '<input type="search" class="chat-send-to-search" autocomplete="off" placeholder="' + esc(L.sendToSearch) + '" aria-label="' + esc(L.sendToSearch) + '">' +
      '<div class="chat-people-list" role="list"></div>' +
      '<textarea class="chat-send-to-note" rows="2" maxlength="2000" placeholder="' + esc(L.sendToNote) + '" aria-label="' + esc(L.sendToNote) + '"></textarea>' +
      '<p class="chat-dialog-status" role="status"></p>' +
      '<button type="submit" class="chat-send-to-send" disabled>' + esc(L.send) + '</button></form></div>');
    host.appendChild(dialog);
    document.body.appendChild(host);
    var search = dialog.querySelector('.chat-send-to-search');
    var list = dialog.querySelector('.chat-people-list');
    var chips = dialog.querySelector('.chat-picked');
    var note = dialog.querySelector('.chat-send-to-note');
    var status = dialog.querySelector('.chat-dialog-status');
    var submit = dialog.querySelector('[type=submit]');
    var picked = {};  // 'user:3' or 'chat:7' -> name
    var timer = null;
    var sending = false;

    function close() { clearTimeout(timer); host.remove(); button.focus(); }

    function renderPicked() {
      var keys = Object.keys(picked);
      chips.innerHTML = keys.map(function (key) {
        return '<span class="chat-chip">' + esc(picked[key]) + '<button type="button" data-unpick="' + key + '" aria-label="' + esc(L.remove) + '">×</button></span>';
      }).join('');
      list.querySelectorAll('[data-pick]').forEach(function (row) {
        row.classList.toggle('chat-person-picked', !!picked[row.dataset.pick]);
        row.setAttribute('aria-pressed', picked[row.dataset.pick] ? 'true' : 'false');
      });
      submit.disabled = sending || !keys.length;
    }

    function row(key, name, icon, hint) {
      return '<button type="button" class="chat-person" data-pick="' + key + '" data-name="' + esc(name) + '">' + icon +
        '<span>' + esc(name) + (hint ? '<small>' + esc(hint) + '</small>' : '') + '</span></button>';
    }

    function find() {
      var q = search.value.trim();
      Promise.all([
        api('GET', U.users + '?q=' + encodeURIComponent(q) + (permissions ? '&permissions=' + encodeURIComponent(permissions) : '')),
        state.loaded ? null : loadConversations().catch(function () {})
      ]).then(function (found) {
        if (search.value.trim() !== q) return;
        var groups = conversationList().filter(function (c) {
          return c.kind === 'group' && c.title.toLowerCase().indexOf(q.toLowerCase()) >= 0;
        }).slice(0, q ? 10 : 5);
        list.innerHTML = found[0].users.map(function (u) {
          return row('user:' + u.id, u.name, personAvatar(u.id, u.name), u.can_open === false ? L.sendToNoAccess : '');
        }).concat(groups.map(function (c) {
          return row('chat:' + c.id, c.title, avatar(c.id, c.title));
        })).join('') || '<p class="chat-empty">' + esc(L.sendToNobody) + '</p>';
        renderPicked();
      }).catch(function (e) { status.textContent = e.message; });
    }

    function sendOne(key, body) {
      var id = Number(key.split(':')[1]);
      var chat = key.indexOf('user:') === 0
        ? api('POST', U.conversations, { user_ids: [id] }).then(function (c) { state.conversations[c.id] = c; return c.id; })
        : Promise.resolve(id);
      return chat.then(function (chatId) {
        return api('POST', path(U.messages, chatId), { body: body });
      }).then(function (message) {
        addMessage(message);
        return message.conversation_id;
      });
    }

    search.addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(find, 200); });
    search.addEventListener('keydown', function (e) { if (e.key === 'Enter') e.preventDefault(); });
    dialog.addEventListener('keydown', function (e) { if (e.key === 'Escape') close(); });
    dialog.addEventListener('click', function (e) {
      if (sending) return;
      if (e.target === dialog || e.target.closest('.chat-dialog-close')) return close();
      var choice = e.target.closest('[data-pick]');
      var chip = e.target.closest('[data-unpick]');
      if (choice) {
        if (picked[choice.dataset.pick]) delete picked[choice.dataset.pick];
        else picked[choice.dataset.pick] = choice.dataset.name;
      } else if (chip) {
        delete picked[chip.dataset.unpick];
      } else return;
      renderPicked();
    });
    dialog.querySelector('form').addEventListener('submit', function (e) {
      e.preventDefault();
      var keys = Object.keys(picked);
      if (sending || !keys.length) return;
      sending = true;
      status.textContent = '';
      var body = '[' + escapeMarkdown(title) + '](' + url.replace(/\(/g, '%28').replace(/\)/g, '%29') + ')' +
        (note.value.trim() ? '\n' + note.value.trim() : '');
      var names = [];
      var lastChat = 0;
      renderPicked();
      // One at a time; whoever it reached is unpicked, so trying again after an error doesn't send it twice
      keys.reduce(function (chain, key) {
        return chain.then(function () { return sendOne(key, body); }).then(function (chatId) {
          lastChat = chatId;
          names.push(picked[key]);
          delete picked[key];
        });
      }, Promise.resolve()).then(function () {
        sendSound();
        close();
        showToast({ conversationId: lastChat, title: title, body: fmt(L.sendToSent, { names: names.join(', ') }),
                    userId: ME, userName: config.userName, brief: true });
      }).catch(function (error) {
        sending = false;
        renderPicked();
        status.textContent = fmt(L.sendFailed, { reason: error.message });
      });
    });
    find();
    if (!touch) search.focus();
  }

  // A short note above the message box that goes away on its own
  ChatView.prototype.notice = function (html) {
    var box = this.main.querySelector('.chat-error');
    if (!box) return;
    box.innerHTML = html;
    box.classList.add('chat-notice');
    box.hidden = false;
    clearTimeout(this.noticeTimer);
    this.noticeTimer = setTimeout(function () { box.hidden = true; box.classList.remove('chat-notice'); }, 8000);
  };

  // The message being answered, shown above the message box with ✕ to stop replying
  ChatView.prototype.setReply = function (m) {
    if (this.editing) this.setEditing(null);
    this.replyTo = m ? { id: m.id, user_name: m.user_name, preview: previewOf(m) } : null;
    var bar = this.main.querySelector('.chat-replying');
    if (!bar) return;
    bar.hidden = !this.replyTo;
    bar.innerHTML = this.replyTo ? '<span><strong>' + esc(fmt(L.replyingTo, { name: this.replyTo.user_name })) + '</strong> ' +
      esc(this.replyTo.preview) + '</span><button type="button" class="chat-reply-cancel" title="' + esc(L.close) + '" aria-label="' + esc(L.close) + '">×</button>' : '';
    if (this.replyTo) this.input.focus();
  };

  // Editing one of my messages: its words go back in the message box, and sending saves them
  ChatView.prototype.setEditing = function (m) {
    var wasEditing = !!this.editing;
    this.editing = m ? { id: m.id } : null;
    this.replyTo = null;
    var bar = this.main.querySelector('.chat-replying');
    if (!bar) return;
    bar.hidden = !m;
    bar.innerHTML = m ? '<span><strong>' + esc(L.editing) + '</strong> ' + esc(previewOf(m)) + '</span>' +
      '<button type="button" class="chat-reply-cancel" title="' + esc(L.close) + '" aria-label="' + esc(L.close) + '">×</button>' : '';
    if (m) {
      this.input.value = m.body || '';
      this.autosize();
      this.input.focus();
      this.input.setSelectionRange(this.input.value.length, this.input.value.length);
    } else if (wasEditing) {
      this.input.value = '';
      this.autosize();
    }
  };

  ChatView.prototype.cancelContext = function () {
    if (this.editing) this.setEditing(null);
    else this.setReply(null);
  };

  ChatView.prototype.saveEdit = function () {
    var self = this;
    var id = this.editing.id;
    var body = this.input.value.trim();
    if (!body) return;
    api('PATCH', path(U.message, id), { body: body }).then(function (message) {
      changeMessage(message);
      self.setEditing(null);
    }).catch(function (e) { self.showError(e.message); });
  };

  // Scrolls to a message and flashes it (a reply's quote), if it's loaded
  ChatView.prototype.showMessage = function (id) {
    var node = this.messagesBox.querySelector('.chat-message[data-id="' + id + '"]');
    if (!node) return false;
    node.scrollIntoView({ block: 'center', behavior: 'smooth' });
    node.classList.remove('chat-flash');
    void node.offsetWidth;
    node.classList.add('chat-flash');
    return true;
  };

  ChatView.prototype.react = function (messageId, emoji) {
    var self = this;
    api('POST', path(U.reactions, messageId), { emoji: emoji }).then(function (message) {
      changeMessage(message);
    }).catch(function (e) { self.showError(e.message); });
  };

  function attachmentsHtml(list) {
    if (!list.length) return '';
    return '<div class="chat-files">' + list.map(function (a) {
      if (/^audio\//.test(a.content_type || '') || /^voice-.*\.(webm|m4a|ogg)$/i.test(a.filename)) {
        return '<div class="chat-audio"><audio controls preload="metadata" src="' + esc(a.url) + '"></audio></div>';
      }
      if (a.thumbnail_url) {
        return '<a class="chat-photo-link" href="' + esc(a.url) + '" target="_blank" rel="noopener">' +
          '<img src="' + esc(a.thumbnail_url) + '" alt="' + esc(a.filename) + '" loading="lazy"></a>';
      }
      return '<a class="chat-file-link" href="' + esc(a.url) + '" target="_blank" rel="noopener">📎 ' +
        esc(a.filename) + ' <small>' + esc(humanSize(a.filesize)) + '</small></a>';
    }).join('') + '</div>';
  }

  // "Seen" under my last message: who has read up to it
  ChatView.prototype.renderSeen = function () {
    var box = this.messagesBox && this.messagesBox.querySelector('.chat-seen');
    var c = state.conversations[this.current];
    if (!box || !c) return;
    var mine = thread(this.current).messages.filter(function (m) { return m.user_id === ME && m.kind === 'text'; });
    var last = mine[mine.length - 1];
    var all = thread(this.current).messages;
    if (!last || all[all.length - 1] !== last) { box.textContent = ''; return; }
    var readers = c.members.filter(function (m) { return m.id !== ME && m.last_read_message_id >= last.id; });
    if (!readers.length) { box.textContent = ''; return; }
    box.textContent = c.kind === 'direct' ? L.seen : fmt(L.seenBy, { names: readers.map(function (m) { return m.name; }).join(', ') });
  };

  // Three bouncing dots in a bubble, like a phone, with who's typing beside it
  var DOTS = '<span class="chat-dots" aria-hidden="true"><i></i><i></i><i></i></span>';

  ChatView.prototype.renderTyping = function () {
    var box = this.main.querySelector('.chat-typing');
    if (!box) return;
    var names = typingNames(this.current);
    if (!names.length) {
      box.innerHTML = '';
      return;
    }
    var text = names.length === 1 ? fmt(L.typing, { name: names[0] }) : L.typingMany;
    box.innerHTML = '<span class="chat-typing-bubble">' + DOTS + '</span><span class="chat-typing-text">' + esc(text) + '</span>';
  };

  ChatView.prototype.renderSecret = function () {
    var button = this.main.querySelector('.chat-secret');
    if (!button) return;
    button.setAttribute('aria-pressed', this.secret ? 'true' : 'false');
    this.main.querySelector('.chat-composer').classList.toggle('chat-composer-secret', this.secret);
    var c = state.conversations[this.current];
    var plain = c && c.kind === 'reminders' ? L.reminderPlaceholder : L.messagePlaceholder;
    this.input.placeholder = this.secret ? fmt(L.secretPlaceholder, { hours: config.secretHours }) : plain;
  };

  ChatView.prototype.renderPending = function () {
    var box = this.main.querySelector('.chat-pending');
    box.hidden = !this.files.length;
    box.innerHTML = this.files.map(function (file, i) {
      return '<span class="chat-chip">' + esc(file.name || 'photo') + ' <small>' + esc(humanSize(file.size)) + '</small>' +
        '<button type="button" data-index="' + i + '" title="' + esc(L.remove) + '" aria-label="' + esc(L.remove) + '">×</button></span>';
    }).join('');
  };

  ChatView.prototype.showError = function (message) {
    var box = this.main.querySelector('.chat-error');
    if (!box) return window.alert(message);
    box.classList.remove('chat-notice');
    box.textContent = message || '';
    box.hidden = !message;
  };

  ChatView.prototype.loadOlder = function () {
    var t = thread(this.current);
    if (this.loadingOlder || !t.more || !t.loaded) return;
    var self = this;
    this.loadingOlder = true;
    loadMessages(this.current, true).finally(function () { self.loadingOlder = false; });
  };

  ChatView.prototype.send = function () {
    if (this.sending) return;
    if (this.editing) return this.saveEdit();
    var self = this;
    var id = this.current;
    var body = this.input.value.trim();
    var files = this.files.slice();
    if (!body && !files.length) return;
    this.sending = true;
    this.showError('');
    var button = this.main.querySelector('.chat-send');
    button.disabled = true;
    var status = function (text) { button.textContent = text || L.send; };

    status(files.length ? L.shrinking : L.send);
    Promise.all(files.map(shrink)).then(function (shrunk) {
      var big = shrunk.find(function (f) { return config.maxSize && f.size > config.maxSize; });
      if (big) throw new Error(fmt(L.tooBig, { name: big.name, max: humanSize(config.maxSize) }));
      var tokens = [];
      return shrunk.reduce(function (chain, file, i) {
        return chain.then(function () {
          status(fmt(L.uploading, { done: i + 1, total: shrunk.length }));
          return upload(file).then(function (token) { tokens.push(token); });
        });
      }, Promise.resolve()).then(function () { return tokens; });
    }).then(function (tokens) {
      return api('POST', path(U.messages, id), { body: body, secret: self.secret, tokens: tokens,
                                                 reply_to_id: self.replyTo ? self.replyTo.id : null });
    }).then(function (message) {
      if (self.current === id) {
        self.input.value = '';
        self.files = [];
        self.secret = false;
        self.setReply(null);
        self.renderPending();
        self.renderSecret();
        self.autosize();
      }
      sendSound();
      addMessage(message);
      var me = (state.conversations[id] || { members: [] }).members.find(function (m) { return m.id === ME; });
      if (me) me.last_read_message_id = Math.max(me.last_read_message_id, message.id);
    }).catch(function (error) {
      self.showError(fmt(L.sendFailed, { reason: error.message }));
    }).finally(function () {
      self.sending = false;
      button.disabled = false;
      status();
    });
  };

  ChatView.prototype.reveal = function (messageId) {
    var self = this;
    api('POST', path(U.reveal, messageId)).then(function (message) {
      var t = thread(message.conversation_id);
      t.messages = t.messages.map(function (m) { return m.id === message.id ? message : m; });
      emit('messages', message.conversation_id);
    }).catch(function (e) {
      if (e.status === 410) loadMessages(self.current);
      self.showError(e.message);
    });
  };

  ChatView.prototype.remove = function (messageId) {
    if (!window.confirm(L.deleteConfirm)) return;
    var self = this;
    api('DELETE', path(U.message, messageId)).catch(function (e) { self.showError(e.message); });
  };

  // Pick people: a new chat (conversationId null), or people to add to a group chat
  ChatView.prototype.showPeople = function (conversationId) {
    var self = this;
    var picked = {};
    var existing = {};
    if (conversationId) {
      state.conversations[conversationId].members.forEach(function (m) { existing[m.id] = true; });
    }
    this.setScreen('people');
    this.main.innerHTML =
      '<header class="chat-thread-head">' +
        '<button type="button" class="chat-icon-button chat-back" title="' + esc(L.back) + '" aria-label="' + esc(L.back) + '">←</button>' +
        '<div class="chat-thread-title"><strong>' + esc(conversationId ? L.addPeople : L['new']) + '</strong></div>' +
      '</header>' +
      '<div class="chat-people">' +
        '<div class="chat-picked"></div>' +
        '<input type="search" class="chat-people-search" placeholder="' + esc(L.people) + '" aria-label="' + esc(L.people) + '">' +
        '<div class="chat-people-list" role="list"></div>' +
        (conversationId ? '' : '<input type="text" class="chat-group-name" maxlength="100" placeholder="' + esc(L.groupName) + '" hidden>') +
        '<div class="chat-error" hidden></div>' +
        '<button type="button" class="chat-start" disabled>' + esc(conversationId ? L.addPeople : L.start) + '</button>' +
      '</div>';
    var search = this.main.querySelector('.chat-people-search');
    var list = this.main.querySelector('.chat-people-list');
    var start = this.main.querySelector('.chat-start');
    var nameInput = this.main.querySelector('.chat-group-name');
    var timer = null;

    function renderPicked() {
      var ids = Object.keys(picked);
      self.main.querySelector('.chat-picked').innerHTML = ids.map(function (id) {
        return '<span class="chat-chip">' + esc(picked[id]) + '<button type="button" data-unpick="' + id + '" aria-label="' + esc(L.remove) + '">×</button></span>';
      }).join('');
      start.disabled = !ids.length;
      if (nameInput) nameInput.hidden = ids.length < 2;
    }

    function find() {
      api('GET', U.users + '?q=' + encodeURIComponent(search.value.trim())).then(function (data) {
        list.innerHTML = data.users.filter(function (u) { return !existing[u.id]; }).map(function (u) {
          return '<button type="button" role="listitem" class="chat-person' + (picked[u.id] ? ' chat-person-picked' : '') +
            '" data-id="' + u.id + '" data-name="' + esc(u.name) + '">' + personAvatar(u.id, u.name) + '<span>' + esc(u.name) + '</span></button>';
        }).join('');
      }).catch(function () {});
    }

    this.main.querySelector('.chat-back').addEventListener('click', function () {
      if (conversationId) self.open(conversationId); else self.close();
    });
    search.addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(find, 200); });
    list.addEventListener('click', function (e) {
      var person = e.target.closest('[data-id]');
      if (!person) return;
      if (picked[person.dataset.id]) delete picked[person.dataset.id];
      else picked[person.dataset.id] = person.dataset.name;
      person.classList.toggle('chat-person-picked', !!picked[person.dataset.id]);
      renderPicked();
    });
    this.main.querySelector('.chat-picked').addEventListener('click', function (e) {
      var button = e.target.closest('[data-unpick]');
      if (!button) return;
      delete picked[button.dataset.unpick];
      renderPicked();
      find();
    });
    start.addEventListener('click', function () {
      var ids = Object.keys(picked).map(Number);
      start.disabled = true;
      var request = conversationId
        ? api('POST', path(U.members, conversationId), { user_ids: ids })
        : api('POST', U.conversations, { user_ids: ids, name: nameInput && !nameInput.hidden ? nameInput.value : '' });
      request.then(function (c) {
        state.conversations[c.id] = c;
        emit('conversation', c.id);
        self.current = null;
        self.open(c.id);
      }).catch(function (e) {
        var box = self.main.querySelector('.chat-error');
        box.textContent = e.message;
        box.hidden = false;
        start.disabled = false;
      });
    });
    find();
    search.focus();
  };

  // ---------------------------------------------------------------- the dock (desktop, every page but /chat)

  var dock = null;
  var DOCK_KEY = 'redmine-chat-dock';

  function dockOpen() { return !!(dock && dock.panel.hidden === false); }

  function saveDock() {
    if (!dock) return;
    try {
      sessionStorage.setItem(DOCK_KEY, JSON.stringify({ open: dockOpen(), conversation: dock.view.screen === 'thread' ? dock.view.current : null }));
    } catch (e) { /* private mode */ }
  }

  function buildDock() {
    var root = el('<div class="chat-dock">' +
      '<div class="chat-dock-panel" hidden></div>' +
      '<button type="button" class="chat-dock-bubble" aria-label="' + esc(L.chat) + '" title="' + esc(L.chat) + '">' +
        '<svg viewBox="0 0 24 24" width="26" height="26" aria-hidden="true"><path fill="currentColor" d="M4 4h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H9l-5 4v-4H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z"/></svg>' +
        '<span class="chat-count" hidden></span></button></div>');
    document.body.appendChild(root);
    var panel = root.querySelector('.chat-dock-panel');
    dock = { root: root, panel: panel, view: new ChatView(panel, 'dock') };
    root.querySelector('.chat-dock-bubble').addEventListener('click', function () { toggleDock(); });
    panel.querySelector('.chat-dock-close').addEventListener('click', function () { toggleDock(false); });
    on(function (event, total) {
      if (event !== 'badge') return;
      var badge = root.querySelector('.chat-dock-bubble .chat-count');
      badge.textContent = total > 99 ? '99+' : total;
      badge.hidden = !total;
    });
    var saved = {};
    try { saved = JSON.parse(sessionStorage.getItem(DOCK_KEY) || '{}'); } catch (e) { saved = {}; }
    if (saved.open) {
      toggleDock(true);
      if (saved.conversation) dock.view.open(saved.conversation);
    }
  }

  function toggleDock(open) {
    if (!dock) return;
    dock.panel.hidden = open === undefined ? !dock.panel.hidden : !open;
    dock.root.classList.toggle('chat-dock-open', !dock.panel.hidden);
    saveDock();
    if (!dock.panel.hidden) dock.view.readIfLooking();
  }

  // Opens a conversation wherever chat is showing: the page, the dock, or by going to the page
  function openConversation(id) {
    var page = views.find(function (v) { return v.mode === 'page'; });
    if (page) return page.open(id);
    if (dock) {
      toggleDock(true);
      return dock.view.open(id);
    }
    window.location.href = path(U.conversationPage, id);
  }

  // ---------------------------------------------------------------- phones

  // On phones Redmine's header is fixed and the page scrolls under it, which hid the chat's own header. The chat
  // page is pinned to the space under that header instead (CSS), sized here to what's visible, so it shrinks
  // when the keyboard opens and the page itself never scrolls.
  function fitPhone(page) {
    var phone = window.matchMedia('(max-width: 899px)');
    var viewport = window.visualViewport;
    function fit() {
      if (!phone.matches) {
        page.style.removeProperty('--chat-top');
        page.style.removeProperty('--chat-height');
        return;
      }
      var header = document.getElementById('header');
      var top = header ? Math.max(0, header.getBoundingClientRect().bottom) : 0;
      var bottom = viewport ? viewport.height + viewport.offsetTop : window.innerHeight;
      page.style.setProperty('--chat-top', top + 'px');
      page.style.setProperty('--chat-height', Math.max(200, bottom - top) + 'px');
      if (window.scrollY) window.scrollTo(0, 0);
    }
    fit();
    window.addEventListener('resize', fit);
    window.addEventListener('orientationchange', fit);
    if (viewport) {
      viewport.addEventListener('resize', fit);
      viewport.addEventListener('scroll', fit);
    }
    if (phone.addEventListener) phone.addEventListener('change', fit);
  }

  // ---------------------------------------------------------------- start

  // The chat list, tried again until it loads: a busy server or a phone between networks would otherwise leave
  // the chat page empty until reloaded. Waits a little longer each time (2 s, 4 s ... 30 s), and tries at once
  // when the page comes back to the front, the network returns, or someone presses Try again.
  var listTries = 0;
  var listTimer = null;
  var listLoading = false;

  function loadList() {
    if (listLoading) return;
    listLoading = true;
    clearTimeout(listTimer);
    var first = !state.loaded;
    loadConversations().then(function () {
      listLoading = false;
      listTries = 0;
      views.forEach(function (v) { if (v.pending && !v.current) v.open(v.pending, true); });
      if (first) restoreToasts();
    }).catch(function () {
      listLoading = false;
      if (state.loaded) return;
      state.listFailed = true;
      emit('listFailed');
      listTries += 1;
      listTimer = setTimeout(loadList, Math.min(30000, 1000 * Math.pow(2, listTries)));
    });
  }

  function loadListIfMissing() {
    if (!state.loaded) loadList();
  }

  function start() {
    var page = document.getElementById('chat-page');
    if (page) {
      var view = new ChatView(page, 'page');
      fitPhone(page);
      var first = Number(page.dataset.conversationId);
      if (first) view.open(first, true);
      window.addEventListener('popstate', function () {
        var match = location.pathname.match(/\/chat\/c\/(\d+)$/);
        if (match) view.open(Number(match[1]), true); else view.close();
      });
    } else if (window.matchMedia('(min-width: 900px)').matches) {
      buildDock();
    }

    document.querySelectorAll('.chat-sound-try').forEach(function (button) {
      button.addEventListener('click', function () {
        var choice = document.getElementById('pref_chat_sound');
        var mode = choice ? choice.value : config.sound;
        if (mode === 'beep') play('beep');
        if (mode === 'retro' || mode === 'custom') {
          playStyle(mode, 'send');
          setTimeout(function () { playStyle(mode, 'receive'); }, 900);
        }
      });
    });

    on(function (event) {
      if (event === 'conversations' || event === 'conversation' || event === 'message' || event === 'read') updateBadges();
    });
    loadList();
    unlockAudio();
    connect();
    checkPush();

    function focusChanged() {
      reportFocus();
      if (document.visibilityState === 'visible' && document.hasFocus()) {
        views.forEach(function (v) { v.readIfLooking(); });
      }
    }
    window.addEventListener('focus', focusChanged);
    window.addEventListener('online', loadListIfMissing);
    window.addEventListener('pageshow', loadListIfMissing);
    document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'visible') loadListIfMissing(); });
    document.addEventListener('click', function (e) { if (e.target.closest('.chat-retry')) loadList(); });
    window.addEventListener('blur', focusChanged);
    document.addEventListener('visibilitychange', focusChanged);
    ['pointerdown', 'keydown', 'wheel', 'touchstart'].forEach(function (name) {
      window.addEventListener(name, noteInput, { passive: true, capture: true });
    });
    setInterval(function () { reportFocus(looking()); }, 30000);

    document.addEventListener('click', function (e) {
      var remind = e.target.closest('.chat-remind-issue');
      if (remind) issueReminder(remind);
      var sendTo = e.target.closest('.chat-send-to');
      if (sendTo) {
        e.preventDefault();
        sendToDialog(sendTo);
      }
    });

    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.addEventListener('message', function (e) {
        if (e.data && e.data.type === 'redmine-chat-open' && e.data.conversationId) openConversation(e.data.conversationId);
      });
    }
  }

  window.RedmineChatClient = { state: state, open: openConversation, enablePush: enablePush };

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
})();
