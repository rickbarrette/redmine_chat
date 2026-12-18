# Redmine Chat

Direct messages and group chats inside Redmine, with push notifications on phones, popups on desktops, photos and files, issue links, and secret messages for sensitive information.

## Features

* **Direct and group chats.** Start a chat with one person, or pick several and optionally name the group. Any member can add people or rename a group. Anyone can leave a group, and the last one out removes it.
* **Live.** Messages, "Seen", and "… is typing" show up as they happen. If the live connection can't be made (a proxy that blocks WebSockets), the page checks for new messages every 15 seconds instead.
* **Push notifications** on Android, iPhone (Redmine installed on the home screen, iOS 16.4+) and desktop Chrome, Edge and Firefox, sent through [redmine_pwa](https://github.com/rickbarrette/redmine_pwa) (without it, open tabs still notify and missed messages are emailed). Turn them on per device with **Turn on notifications on this device** in the chat list or under **Notifications** in **My account**. Tapping a notification opens the chat. The installed app's icon shows the unread count.
* **Popups.** If Redmine is the page you're looking at, a new message shows as a popup in the corner, and clicking it opens the chat. It stays until it's closed, opened, or the chat is read anywhere, and it follows you to the next page. Otherwise it's a system notification. You don't get both.
* **Sounds**, chosen in My account: a beep with popups (the default), *retro* send and receive sounds (a whoosh-pop when you send, a chime for every message that arrives while Redmine is in front), *custom* sounds, or off. The built-in ones are made in the browser, so there are no sound files. For *custom*, an administrator uploads a send and a receive sound (MP3, WAV or OGG, up to 1 MB each) in the plugin's settings. They're kept in `files/redmine_chat/sounds/`, only people who can chat can download them, and a sound that isn't uploaded plays the retro one instead. Browsers only let a page play sound once you've clicked or typed on it, and Safari asks again on every page load; a message sound that can't play is skipped, not played late. To have Safari play them without a click, set **Safari › Settings for this website › Auto-Play** to *Allow All Auto-Play*.
* **Chat on every page.** On desktops a chat bubble sits in the corner of every page and opens a small chat panel. The full chat is at **Chat** in the top menu (`/chat`), which phones use. The menu, the bubble and the browser tab show the unread count.
* **Reactions.** The ⋯ next to a message offers 👍 ✅ 👀 ❤️ 😂 🙏. Reactions show under it with a count and who (on hover), and tapping one adds or takes away yours.
* **New messages line.** Opening a chat with unread messages starts at a "New messages" line above the first one, instead of the bottom.
* **Editing.** For 15 minutes after sending, Edit in a message's ⋯ menu puts its words back in the message box, and saving marks it "edited". Edits don't notify anyone again, and secret messages can't be edited.
* **Replies.** Reply from a message's ⋯ menu: the answer shows the original quoted above it (never a secret's text), and tapping the quote jumps to it.
* **Search messages.** Typing in the chat list's search box also searches message text (two characters or more): the server decrypts your chats' newest 5,000 messages to match, never secret ones, and tapping a result opens the chat at that message.
* **Quiet hours.** Each person can set quiet hours in My account (in their time zone, e.g. 18:00 to 07:00): no push notifications then, and missed-message emails wait until they end. Popups in an open Redmine page still show.
* **Online dots.** A green dot on someone's avatar (and "Online" in a direct chat) while they have Redmine open in any tab.
* **Voice messages.** Tap 🎤 to record (up to 2 minutes), ✓ to send or ✕ to throw it away. They're sent as audio files that play in the chat. The browser asks for the microphone the first time.
* **Send to issue.** A message's ⋯ menu can send it to an issue found by number or subject: its text becomes a note ("From chat, name at time:") and its files are attached. It needs permission to add notes to that issue, and secret messages can't be sent.
* **@mentions.** Type `@` in a chat to pick one of its members. The mention shows as their name, highlighted for them, and alerts them even in a chat they muted (an **@** shows in their chat list until they read it). Mentions in secret messages don't alert anyone.
* **Markdown**, the same as in issues: bold, italics, lists, quotes, code and tables. A new line is a line break. Pictures linked in a message show as links, so nobody's browser loads them on its own. Chat lists and notifications show the plain text.
* **Photos and files.** Attach files, take a photo on phones, or paste a screenshot. With redmine_pwa, photos are shrunk on the phone before they upload. Files use Redmine's attachment storage and size limit, and only the chat's members can open them.
* **Issue links.** `#1234` in a message links to the issue and shows its subject on hover, but only to people who can see that issue. **Discuss in chat** on an issue opens that issue's group chat. The first person starts it with the assignee, and anyone after that joins it.
* **Secret messages.** Tap 🔒 before sending. A secret message never shows in chat lists, notifications or email. Each person taps it to reveal it, the sender sees who has, and it deletes itself, text and files, after 24 hours (configurable). It can't be revealed while an admin is signed in as someone else (redmine_impersonate).
* **Encrypted in the database.** Message text is stored encrypted (AES-256-GCM) with a key that lives in the files folder, not in the database. A database backup or dump can't read chat.
* **Email for missed messages.** A chat still unread after 15 minutes (configurable) is emailed as one digest per chat. By default this only happens to people with no device that gets push notifications. Each person can choose *never* or *always* in My account. Secret messages only say that one was sent.
* **Reminders bot.** Everyone has a **Reminders** chat. Type a reminder in plain words, for example *remind me tomorrow at 8 to call the parts guy*, *in 20 minutes check the oven*, *remind @jsmith friday 2pm order tires* or *every weekday at 7:30 open the shop*. The bot says when it will go off, with a Cancel button. When a reminder is due it arrives in that chat like a message, with push, popup, unread count and email, and has buttons: snooze 10 minutes, 1 hour or until tomorrow, **Done**, and **Stop repeating** for repeating ones. On phones the notification itself has **Snooze 1 hour** and **Done**. Type **list** to see what's coming up. A reminder you set for yourself goes off even during your quiet hours. A reminder for someone else tells them it was set, says who it's from, and tells the setter when they mark it Done. **Remind me** also sits in a message's ⋯ menu and next to **Discuss in chat** on issues; the issue version lists your reminders for that issue. A time without am/pm is read as a shop day (7 to 11 is morning, 12 to 6 is afternoon). A day without a time uses the default reminder time (plugin settings, 8:00). Repeating reminders can be daily, on weekdays, on given days of the week, or on a day of the month. Only English is understood. Reminder text is encrypted like messages.
* **Mute** a chat to stop its notifications and leave it out of the unread count. **Delete** your own messages for everyone.
* Works with **redmine_dark_mode**.

## Requirements

* Redmine 7.0+
* HTTPS (browsers only allow push notifications and service workers over HTTPS)
* One Redmine server process (Redmine's Docker image runs one). See *Live updates*.
* Optional: [redmine_pwa](https://github.com/rickbarrette/redmine_pwa) 2026.12.3 or later, for push notifications, installing Redmine on phones, shrinking photos, and a Chat shortcut on the app icon.

## Installation

1. Clone into `plugins/redmine_chat`.
2. `bundle install`.
3. `bundle exec rake redmine:plugins:migrate RAILS_ENV=production`
4. Restart Redmine.
5. **Administration › Roles and permissions**: give **Use chat** to the roles that should chat. Admins always can. Give it to *Non member* to let everyone signed in chat.
6. **Back up `files/redmine_chat/`** with your other files. It holds the encryption key (`chat.key`), made the first time it's needed. Without it the chat history can't be read. (An older `vapid.json` there was handed to redmine_pwa; see below.)

Settings (Administration › Plugins › Redmine Chat plugin › Configure): how long secret messages last, how long before unread messages are emailed, and the custom send and receive sounds.

### Your own encryption key

To keep the key outside the files folder, set `REDMINE_CHAT_KEY` to 32 random bytes in Base64 (`openssl rand -base64 32`). To change keys, put the new one first and the old one after it, comma separated. New messages use the first key, and older ones are still read with the rest.

## How it works

* **Live updates** use Rails' ActionCable at `/chat/cable`, signed in with the same session as the page. It checks Redmine's session token, so signing out or a session timing out closes it within 5 minutes. It uses the in-process `async` adapter, so nothing else (Redis) has to run. If Redmine ever runs more than one server process, add a `config/cable.yml` for the `solid_cable` adapter so the processes share messages through the database.
* **Push notifications** are sent by redmine_pwa (`RedminePwa::Push.send_to`), with chat's own payload; redmine_pwa's service worker imports `/chat/service-worker-push.js` (public), which shows chat's notifications, keeps the app icon's unread count and opens the chat when one is tapped. Devices, server keys and subscription renewal belong to redmine_pwa.
* **Moved to redmine_pwa (2026.12.5).** Earlier versions kept their own push keys (`files/redmine_chat/vapid.json`) and devices. On the first page or push after upgrading, chat hands both to redmine_pwa (unless it already has keys of its own, in which case devices quietly subscribe again on their next visit), so nobody has to turn notifications on again. The old `chat_push_subscriptions` table is emptied and will be dropped in a later version.
* **Shared phones.** A device notifies whoever last signed in on it. Signing out stops the device's notifications. An admin signed in as someone else keeps their own device.
* **Who's looking.** Each open tab tells the server when it's in front and in use, and repeats it every 30 seconds. A tab that goes quiet for 75 seconds (a phone locked, or a page Android froze) or has had no input for 3 minutes no longer counts. Someone looking at Redmine gets a popup in the page, and their other devices get the push 30 seconds later if the message is still unread.
* **Reminders** are kept in the database and sent by a thread in the Redmine process every 15 seconds. It starts with the first page load or live connection after a boot, so a restart only delays them. From cron, `bundle exec rake redmine_chat:reminders RAILS_ENV=production` does the same.
* **Email** waits in Redmine's job queue (Rails' default `async` queue, which is in memory). A restart drops waiting emails. The next message schedules again.
* **Secret messages** are deleted as people use chat. To also delete them on a schedule, run `bundle exec rake redmine_chat:purge RAILS_ENV=production` from cron.
* **What isn't encrypted:** group names, who is in which chat and when, and attachment files and filenames. They use Redmine's normal attachment storage, and the files of secret messages are deleted when the message expires.
* **Admins can't read other people's chats** in the app. Only members see a chat.

## Staff guide

The Chat pages in `doc/` are shown in the wiki's staff guide when [redmine_qbo](https://github.com/rickbarrette/redmine_qbo) (2026.12.1 or later) is installed: they register through its `:qbo_docs` hook, with the settings figures they mention through `:qbo_doc_values`. Without redmine_qbo, nothing changes.

## Hook for other plugins: Send to…

Any plugin can put a **Send to…** link on its pages. Where the link should go, call:

```erb
<%= call_hook(:view_send_to_links, url: thing_path(thing), title: "Thing ##{thing.id}", permissions: [:view_things]) %>
```

* `url`: the page or document to link to. A path is fine; the message gets the full address.
* `title`: the link's text in the message.
* `permissions` (optional): global permissions, any of which opens the page. People with none of them are marked "May not be able to open it" in the dialog, but can still be picked. It's only a hint: your page still has to check who opens it.

The person picks people and group chats, can add a note, and the link is sent as a normal chat message (each person gets it in their direct chat). Nothing is drawn for people without **Use chat**, or when redmine_chat isn't installed. redmine_qbo uses it on estimates, invoices and drafts.

## Hooks used

* redmine_pwa `:pwa_service_worker_scripts`: chat's push notification script.
* redmine_pwa's `RedminePwa::Push` and `RedminePwa.push` (pwa_push.js): sending pushes, and the enable button.
* redmine_pwa `:pwa_manifest_shortcuts`: Chat on the app icon's long-press menu, third (`position: 2`, redmine_pwa 2026.12.7 or later; older versions put it last, where Android doesn't show it).
* redmine_qbo `:qbo_docs` and `:qbo_doc_values` (optional): the staff guide pages.
* redmine_pwa's `RedminePwa.shrinkPhoto(file)`: shrinks photos before they upload.

## Tests

```
bundle exec rake redmine:plugins:test NAME=redmine_chat
```
