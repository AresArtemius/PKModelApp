package com.artemkukhar.modelapp

import android.app.NotificationManager
import android.media.AudioManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "modelapp/intro")
            .setMethodCallHandler { call, result ->
                if (call.method != "prepareSound") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val audio = getSystemService(AudioManager::class.java)
                val notifications = getSystemService(NotificationManager::class.java)
                result.success(
                    audio?.ringerMode == AudioManager.RINGER_MODE_NORMAL &&
                        notifications?.currentInterruptionFilter == NotificationManager.INTERRUPTION_FILTER_ALL
                )
            }
    }
}
