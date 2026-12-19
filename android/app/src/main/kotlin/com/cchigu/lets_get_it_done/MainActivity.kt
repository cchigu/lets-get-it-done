package com.cchigu.lets_get_it_done

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "lets_get_it_done/system"
    private val pickToneRequest = 4242
    private var pendingPick: MethodChannel.Result? = null
    private var widgetChannel: MethodChannel? = null

    /** What a widget tap that opened the app asked for, until Dart takes it. */
    private var widgetLaunch: Map<String, Any>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        showOverLockScreenIfAlarm(intent)
        widgetLaunch = widgetRequest(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        showOverLockScreenIfAlarm(intent)
        widgetRequest(intent)?.let { widgetChannel?.invokeMethod("open", it) }
    }

    private fun widgetRequest(intent: Intent?): Map<String, Any>? = when (intent?.action) {
        TaskWidget.ACTION_OPEN ->
            intent.getStringExtra(WidgetActionActivity.EXTRA_TASK)?.let { mapOf("taskId" to it) }
        TaskWidget.ACTION_ADD -> mapOf("add" to true)
        else -> null
    }

    /** Only an alarm may show the app over the lock screen; nothing else. */
    private fun showOverLockScreenIfAlarm(intent: Intent?) {
        val isAlarm = intent?.action == "SELECT_NOTIFICATION" &&
            intent.getStringExtra("payload")?.contains("\"alarm\":true") == true
        if (isAlarm) setOverLockScreen(true)
    }

    private fun setOverLockScreen(on: Boolean) {
        setShowWhenLocked(on)
        setTurnScreenOn(on)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lets_get_it_done/widget")
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "update" -> {
                            TaskWidget.save(this@MainActivity, call.arguments as String)
                            result.success(null)
                        }
                        "takeLaunch" -> {
                            result.success(widgetLaunch)
                            widgetLaunch = null
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "defaultTone" -> {
                        val uri = RingtoneManager.getActualDefaultRingtoneUri(this, RingtoneManager.TYPE_ALARM)
                            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                        result.success(toneInfo(uri))
                    }
                    "pickTone" -> {
                        pendingPick?.success(null)
                        pendingPick = result
                        val current = call.argument<String>("current")
                        val picker = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
                            putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
                            putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "Alarm tone")
                            putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, false)
                            putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                            putExtra(
                                RingtoneManager.EXTRA_RINGTONE_EXISTING_URI,
                                current?.let { Uri.parse(it) }
                                    ?: RingtoneManager.getActualDefaultRingtoneUri(
                                        this@MainActivity, RingtoneManager.TYPE_ALARM)
                            )
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(picker, pickToneRequest)
                    }
                    "closeAlarm" -> {
                        setOverLockScreen(false)
                        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                        if (keyguard.isKeyguardLocked) moveTaskToBack(true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun toneInfo(uri: Uri?): Map<String, String>? {
        if (uri == null) return null
        val title = try {
            RingtoneManager.getRingtone(this, uri)?.getTitle(this)
        } catch (e: Exception) {
            null
        }
        return mapOf("uri" to uri.toString(), "title" to (title ?: "Alarm"))
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickToneRequest) return
        val uri: Uri? = if (resultCode == RESULT_OK && data != null) {
            if (Build.VERSION.SDK_INT >= 33) {
                data.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                data.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
            }
        } else null
        pendingPick?.success(toneInfo(uri))
        pendingPick = null
    }
}
