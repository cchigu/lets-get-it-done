package com.cchigu.lets_get_it_done

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle

/**
 * Receives taps on the widget's task rows and closes at once (it has no
 * screen). The tick box checks the task off in the background; the rest of
 * the row opens the task in the app.
 */
class WidgetActionActivity : Activity() {
    companion object {
        const val EXTRA_DO = "do"
        const val EXTRA_TASK = "taskId"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val taskId = intent.getStringExtra(EXTRA_TASK)
        if (taskId != null) {
            if (intent.getStringExtra(EXTRA_DO) == "check") {
                TaskWidget.removeTask(this, taskId)
                sendBroadcast(
                    Intent(this, WidgetCheckReceiver::class.java).putExtra(EXTRA_TASK, taskId))
            } else {
                startActivity(
                    Intent(this, MainActivity::class.java)
                        .setAction(TaskWidget.ACTION_OPEN)
                        .putExtra(EXTRA_TASK, taskId)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP))
            }
        }
        finish()
        if (Build.VERSION.SDK_INT >= 34) {
            overrideActivityTransition(OVERRIDE_TRANSITION_CLOSE, 0, 0)
        } else {
            @Suppress("DEPRECATION")
            overridePendingTransition(0, 0)
        }
    }
}
