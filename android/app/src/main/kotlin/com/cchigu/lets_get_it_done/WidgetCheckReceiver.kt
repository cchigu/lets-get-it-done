package com.cchigu.lets_get_it_done

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Checks a task off from the widget without opening the app: starts the
 * app's Dart code in the background (widgetCheckOff in
 * lib/services/home_widget.dart), which saves it, moves a repeating task on,
 * updates reminders and sends the widget its new rows.
 */
class WidgetCheckReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val taskId = intent.getStringExtra(WidgetActionActivity.EXTRA_TASK) ?: return
        val app = context.applicationContext
        val pending = goAsync()
        val handler = Handler(Looper.getMainLooper())
        val engine = try {
            FlutterEngine(app)
        } catch (e: Exception) {
            pending.finish()
            return
        }
        var done = false
        fun finish() {
            if (done) return
            done = true
            engine.destroy()
            pending.finish()
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "lets_get_it_done/widget")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        TaskWidget.save(app, call.arguments as String)
                        result.success(null)
                    }
                    "finished" -> {
                        result.success(null)
                        handler.post { finish() }
                    }
                    else -> result.success(null)
                }
            }
        val entrypoint = DartExecutor.DartEntrypoint(
            FlutterInjector.instance().flutterLoader().findAppBundlePath(),
            "package:lets_get_it_done/services/home_widget.dart",
            "widgetCheckOff",
        )
        engine.dartExecutor.executeDartEntrypoint(entrypoint, listOf(taskId))
        handler.postDelayed({ finish() }, 25_000) // never hang on
    }
}
