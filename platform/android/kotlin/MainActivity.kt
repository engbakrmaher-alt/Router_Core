package com.bakr.router_control

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FragmentActivity: needed by the fingerprint / face unlock plugin.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rc/widget").setMethodCallHandler { call, result ->
            if (call.method == "update") {
                val mgr = AppWidgetManager.getInstance(this)
                val ids = mgr.getAppWidgetIds(ComponentName(this, RouterWidgetProvider::class.java))
                val i = Intent(this, RouterWidgetProvider::class.java)
                    .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                sendBroadcast(i)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }
}
