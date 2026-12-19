# Let's get it done.

A minimal to-do app for Android (Flutter), built for a Samsung S23 Ultra. Light or dark follows the phone, and the accent color comes from the phone's Material You wallpaper colors.

## Milestones
1. **Core task list** – add / edit / complete / delete (swipe left, with undo); tasks with no date, a due day (+ optional time), or a date range; home screen grouped into Overdue · Today · Pending · Upcoming · Anytime · Done; saved on the phone ✅
2. **Reminders & alarms** – any number of reminders per task (at due time, 10 min … 1 week before, or a custom date & time); tap a reminder to make it an **alarm** that rings your chosen tone until you respond, full screen over the lock screen, with Done / Snooze 10 min / Dismiss; **Can start early** shows a due task as Pending from a chosen day; finishing early cancels the rest; survives reboot ✅
3. **Recurring tasks** – repeat every N days / weeks / months / years, on chosen weekdays, or N days after you finish it; optional end date; checking one off logs it under Done and moves it to its next date (missed dates are skipped), with Undo; **Skip this one** in the edit sheet; square checkboxes ✅
4. **Range nudges + 6 AM digest** – pending range tasks send reminders; a 6:00 AM notification lists today's tasks
5. **Lists** – grocery, to-buy and other lists, with lists nested inside lists
6. **Home-screen widget** – pending and upcoming tasks at a glance
7. **Firebase cloud sync** – sign in, tasks sync across devices
8. **Polish** – app icon, splash screen, v1.0

## Run
```
flutter pub get
flutter run --release   # phone plugged in with USB debugging on
```
Needs Flutter 3.47 or newer (compiles against Android SDK 37; Gradle downloads it if missing).

The first time you save a task with a reminder, allow notifications. For alarms, Android may open a settings page: turn on **Full screen notifications** for the app so alarms can take over the lock screen. On Samsung, setting the app's battery use to **Unrestricted** keeps reminders on time.

## Layout
```
lib/
  main.dart              app start, theme follows the phone
  theme.dart             colors (pure black dark mode for OLED)
  models/task.dart       the Task and how it's stored
  models/reminder.dart   one reminder (relative or fixed time, alarm or not)
  models/recurrence.dart how a task repeats
  data/                  on-phone SQLite database + TaskStore
  logic/                 sections, date labels, when reminders fire, next repeat date
  services/              notifications + alarms, Kotlin bridge (tone picker)
  screens/               home list, add/edit sheet, repeat picker, full-screen alarm
  widgets/               task row
```
