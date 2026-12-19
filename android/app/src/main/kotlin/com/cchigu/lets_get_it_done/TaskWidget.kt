package com.cchigu.lets_get_it_done

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * The home-screen widget. The app works out what it shows (see
 * lib/logic/widget_data.dart) for the next few days and hands it over as
 * JSON; this only picks today's part and draws it.
 */
class TaskWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        render(context, manager, ids)
        scheduleRefresh(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle,
    ) = render(context, manager, intArrayOf(id))

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_REFRESH, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_LOCALE_CHANGED -> refreshAll(context)
        }
    }

    override fun onDisabled(context: Context) {
        context.getSystemService(AlarmManager::class.java)?.cancel(refreshIntent(context))
    }

    companion object {
        private const val PREFS = "task_widget"
        private const val KEY = "data"
        private const val ACTION_REFRESH = "com.cchigu.lets_get_it_done.WIDGET_REFRESH"
        const val ACTION_OPEN = "WIDGET_OPEN"
        const val ACTION_ADD = "WIDGET_ADD"

        /** New data from the app. */
        fun save(context: Context, json: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, json).apply()
            refreshAll(context)
        }

        private fun load(context: Context): JSONObject? = try {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)
                ?.let { JSONObject(it) }
        } catch (e: Exception) {
            null
        }

        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, TaskWidget::class.java))
            if (ids.isEmpty()) return
            render(context, manager, ids)
            scheduleRefresh(context)
        }

        /** Tick box tapped: take the task off right away, before the app confirms. */
        fun removeTask(context: Context, taskId: String) {
            val data = load(context) ?: return
            val days = data.optJSONArray("days") ?: return
            for (d in 0 until days.length()) {
                val day = days.getJSONObject(d)
                val rows = day.optJSONArray("rows") ?: continue
                val kept = JSONArray()
                var header: JSONObject? = null
                for (r in 0 until rows.length()) {
                    val row = rows.getJSONObject(r)
                    if (row.has("h")) header = row
                    if (row.optString("id") == taskId) {
                        header?.let { h ->
                            h.put("n", h.optInt("n") - 1)
                            val counted = h.optString("h") != "Upcoming" && h.optString("h") != "Anytime"
                            if (counted) day.put("count", maxOf(0, day.optInt("count") - 1))
                        }
                        continue
                    }
                    kept.put(row)
                }
                // Drop headers left with nothing under them.
                val cleaned = JSONArray()
                for (r in 0 until kept.length()) {
                    val row = kept.getJSONObject(r)
                    if (row.has("h") && row.optInt("n") <= 0) continue
                    cleaned.put(row)
                }
                day.put("rows", cleaned)
            }
            save(context, data.toString())
        }

        private fun today(data: JSONObject?): JSONObject? {
            val days = data?.optJSONArray("days") ?: return null
            val key = LocalDate.now().toString() // 2026-12-19
            for (d in 0 until days.length()) {
                val day = days.getJSONObject(d)
                if (day.optString("date") == key) return day
            }
            return null
        }

        private fun render(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val views = build(context)
            for (id in ids) manager.updateAppWidget(id, views)
        }

        private fun build(context: Context): RemoteViews {
            val pkg = context.packageName
            val views = RemoteViews(pkg, R.layout.task_widget)
            val day = today(load(context))
            val count = day?.optInt("count") ?: 0

            views.setTextViewText(
                R.id.widget_date, LocalDate.now().format(DateTimeFormatter.ofPattern("EEEE, MMM d")))
            views.setTextViewText(
                R.id.widget_count,
                when {
                    day == null -> "Open the app to refresh"
                    count == 0 -> "Nothing to do today"
                    else -> "$count to do"
                })
            views.setOnClickPendingIntent(R.id.widget_header, appIntent(context, null, 10))
            views.setOnClickPendingIntent(R.id.widget_add, appIntent(context, ACTION_ADD, 11))
            views.setEmptyView(R.id.widget_list, R.id.widget_empty)

            if (Build.VERSION.SDK_INT < 31) {
                views.setTextViewText(R.id.widget_empty, "Tasks show here on Android 12 or newer")
                return views
            }
            views.setTextViewText(
                R.id.widget_empty, if (day == null) "Open the app to load your tasks" else "All clear")

            val now = System.currentTimeMillis()
            val items = RemoteViews.RemoteCollectionItems.Builder()
                .setHasStableIds(true)
                .setViewTypeCount(2)
            val rows = day?.optJSONArray("rows") ?: JSONArray()
            for (r in 0 until rows.length()) {
                val row = rows.getJSONObject(r)
                if (row.has("h")) {
                    val v = RemoteViews(pkg, R.layout.task_widget_header)
                    v.setTextViewText(R.id.header_text, "${row.optString("h")}  ${row.optInt("n")}")
                    if (row.optBoolean("late")) {
                        v.setColorStateList(R.id.header_text, "setTextColor", R.color.widget_error)
                    }
                    items.addItem(-(r + 1).toLong(), v)
                    continue
                }
                val id = row.optString("id")
                val v = RemoteViews(pkg, R.layout.task_widget_row)
                v.setTextViewText(R.id.row_title, row.optString("title"))
                val sub = row.optString("sub")
                if (sub.isEmpty()) {
                    v.setViewVisibility(R.id.row_sub, View.GONE)
                } else {
                    v.setViewVisibility(R.id.row_sub, View.VISIBLE)
                    v.setTextViewText(R.id.row_sub, sub)
                    val lateAt = row.optLong("lateAt", Long.MAX_VALUE)
                    if (row.optBoolean("late") || now > lateAt) {
                        v.setColorStateList(R.id.row_sub, "setTextColor", R.color.widget_error)
                    }
                }
                v.setOnClickFillInIntent(
                    R.id.row_check,
                    Intent().putExtra(WidgetActionActivity.EXTRA_DO, "check")
                        .putExtra(WidgetActionActivity.EXTRA_TASK, id))
                v.setOnClickFillInIntent(
                    R.id.row_body,
                    Intent().putExtra(WidgetActionActivity.EXTRA_DO, "open")
                        .putExtra(WidgetActionActivity.EXTRA_TASK, id))
                items.addItem((id.hashCode().toLong() and 0x7fffffffL) + 1, v)
            }
            views.setRemoteAdapter(R.id.widget_list, items.build())
            views.setPendingIntentTemplate(
                R.id.widget_list,
                PendingIntent.getActivity(
                    context, 12, Intent(context, WidgetActionActivity::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE))
            return views
        }

        /** Opens the app; [action] says why (add a task), or null for just opening it. */
        private fun appIntent(context: Context, action: String?, code: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .setAction(action ?: Intent.ACTION_MAIN)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            return PendingIntent.getActivity(
                context, code, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        private fun refreshIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context, 13, Intent(context, TaskWidget::class.java).setAction(ACTION_REFRESH),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        /**
         * Redraws just after midnight (new day's tasks) or when a timed task
         * turns overdue, whichever comes first. Inexact: no special permission.
         */
        private fun scheduleRefresh(context: Context) {
            val now = System.currentTimeMillis()
            var next = LocalDate.now().plusDays(1).atStartOfDay(ZoneId.systemDefault())
                .plusMinutes(1).toInstant().toEpochMilli()
            val rows = today(load(context))?.optJSONArray("rows")
            if (rows != null) {
                for (r in 0 until rows.length()) {
                    val at = rows.getJSONObject(r).optLong("lateAt", 0)
                    if (at > now && at + 60_000 < next) next = at + 60_000
                }
            }
            context.getSystemService(AlarmManager::class.java)
                ?.set(AlarmManager.RTC, next, refreshIntent(context))
        }
    }
}
