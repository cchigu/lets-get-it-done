# Let's get it done.

A minimal to-do app for Android (Flutter), built for a Samsung S23 Ultra. Light or dark follows the phone, and the accent color comes from the phone's Material You wallpaper colors.

## Milestones
1. **Core task list** – add / edit / complete / delete (swipe left, with undo); tasks with no date, a due day (+ optional time), or a date range; home screen grouped into Overdue · Today · Pending · Upcoming · Anytime · Done; saved on the phone ✅
2. **Reminders & alarms** – notification at a set time; alarm-style reminder that rings a tone you pick per task (full screen, even on the lock screen); survives reboot
3. **Recurring tasks** – repeat every N days / weeks / months or on chosen weekdays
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
Needs Flutter 3.47 or newer.

## Layout
```
lib/
  main.dart              app start, theme follows the phone
  theme.dart             colors (pure black dark mode for OLED)
  models/task.dart       the Task and how it's stored
  data/                  on-phone SQLite database + TaskStore
  logic/                 which section a task goes in, date labels
  screens/               home list, add/edit sheet
  widgets/               task row
```
