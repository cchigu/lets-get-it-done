# Let's get it done.

A minimal to-do app for Android (Flutter), built for a Samsung S23 Ultra. Light or dark follows the phone, and the accent color comes from the phone's Material You wallpaper colors.

## Milestones
1. **Core task list** – add / edit / complete / delete (swipe left, with undo); tasks with no date, a due day (+ optional time), or a date range; home screen grouped into Overdue · Today · Pending · Upcoming · Anytime · Done; saved on the phone ✅
2. **Reminders & alarms** – any number of reminders per task: quick picks, or **Custom** – X days + Y hours + Z min before, N days before at a time of day (e.g. the day before at 8 PM), or an exact date; tap a reminder to change it or make it an **alarm** that rings your chosen tone until you respond, full screen over the lock screen, with Done / Snooze 10 min / Dismiss; **Can start early** shows a due task as Pending from a chosen day; finishing early cancels the rest; survives reboot ✅
3. **Recurring tasks** – repeat every N days / weeks / months / years, on chosen weekdays, or N days after you finish it; optional end date; checking one off logs it under Done and moves it to its next date (missed dates are skipped), with Undo; **Skip this one** in the edit sheet; square checkboxes ✅
4. **Morning summary + pending nudges** – a 6:00 AM notification listing today's tasks (with times), overdue and pending ones; pending tasks (ranges, or started early) get a daily nudge (per-task switch, on by default); **Settings** (gear icon) for both times and test buttons for a reminder and an alarm ✅
5. **Calendar & history** – Tasks / Calendar tabs; month view (swipe between months) with dots for due, overdue and completed days, future dates of repeating tasks included; tap a day for what's due, pending and done, + adds a task on that day; **Clear** now keeps finished tasks in the history; **Export to CSV** (calendar toolbar or Settings) shares every task and completion to Drive, email, etc. ✅
6. **Lists** – Lists tab with Groceries and To buy to start; lists inside lists (any depth, with icons); quick-add box (type, Enter, next); checked items drop to a Checked group with Clear; items are full tasks (dates, reminders, repeats) and dated ones also show on the Tasks tab (tagged with the list) and calendar; move any task into or out of a list from its edit sheet; CSV export includes the list; every list **remembers what's been on it** – tap a suggestion under the add box to add it again (most-used first, filters as you type, hold to stop suggesting); **Clear** saves the whole list to **Past lists** (clock icon) – open one, tick what you need and add it back in one tap ✅
7. **Home-screen widget** – today's date and what's left to do, then Overdue · Today · Pending · Upcoming · Anytime (resizable, scrolls); tick a box to check a task off without opening the app (repeating tasks move on); tap a task to edit it, + to add one; Material You colors, light or dark with the phone; rolls over at midnight and turns timed tasks red when they're late, even if the app isn't opened (Android 12+) ✅
8. **Firebase cloud sync** – Settings › Sync & backup › **Sign in with Google**; tasks, lists, remembered items and past lists are backed up to Firestore and sync live between phones; works offline and catches up when back online (the newest change wins, deletions sync too); signing in on a phone that already has tasks merges them with the cloud; signing out keeps everything on the phone; reminders for tasks added on another phone are scheduled here too. Each account can only reach its own data (Firestore rules) ✅
9. **Polish** – app icon: the burning notepad (from `art/icon_source.jpg`, cut out to `art/icon_cutout.png`), on its own with no background shape; splash screen with the notepad on navy (Android 12+ and older); version 1.0.0 shown in Settings › About ✅

## Run
```
flutter pub get
flutter run --release   # phone plugged in with USB debugging on
```
Firebase project: `lets-get-it-done-app` (config in `lib/firebase_options.dart`, `android/app/google-services.json`; Firestore rules in `firestore.rules`, deploy with `firebase deploy --only firestore:rules`). Google sign-in needs the build's signing key (SHA-1) registered in the Firebase project; release builds use the debug key, which is registered.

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
  models/task_list.dart  a list (can sit inside another list)
  models/list_memory.dart remembered items, past lists, suggestions
  data/                  on-phone SQLite database, TaskStore, ListStore, settings, sync engine
  logic/                 sections, labels, reminder times, repeats, summary + nudges, calendar
  services/              notifications + alarms, CSV export, home-screen widget, sign-in + Firestore, Kotlin bridge (tone picker)
  screens/               tabs, home list, lists, past lists, calendar, add/edit sheet, reminder + repeat pickers, alarm, settings
  widgets/               task row
android/app/src/main/kotlin/…/TaskWidget.kt   the widget (draws what lib/logic/widget_data.dart sends)
```
