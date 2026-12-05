# Reminders

Everyone has a **Reminders** chat. Type a reminder in plain words and it's sent back to you in that chat when it's due, with a notification like any message.

## Setting a reminder

Some examples:

* *remind me tomorrow at 8 to call the parts guy*
* *in 20 minutes check the oven*
* *remind @jsmith friday 2pm order tires*
* *every weekday at 7:30 open the shop*

The bot says when it will go off, with a **Cancel** button. Type **list** to see what's coming up.

* A time without am/pm is read as a work day: 7 to 11 is morning, 12 to 6 is afternoon.
* A day without a time goes off at {{qbo_value(chat.reminder_time)}}.
* Repeating reminders can be daily, on weekdays, on given days of the week, or on a day of the month.
* Only English is understood.

**Remind me** in a message's ⋯ menu, or next to **Discuss in chat** on an issue, sets a reminder about that message or issue.

## When it goes off

The reminder has buttons to snooze it (10 minutes, 1 hour or until tomorrow), **Done**, and **Stop repeating** for repeating ones. On a phone, the notification itself has **Snooze 1 hour** and **Done**.

A reminder you set for yourself goes off even during your quiet hours.

## Reminding someone else

*remind @name …* tells them the reminder was set and who it's from. You're told when they mark it **Done**.
