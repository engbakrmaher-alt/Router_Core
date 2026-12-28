package com.bakr.router_control

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** Home-screen widget. Reads what the app saved in its preferences. */
class RouterWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        fun get(key: String, def: String = "") = prefs.getString("flutter.$key", def) ?: def
        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.router_widget)
            views.setTextViewText(R.id.rc_status, get("rc_status", "افتح التطبيق"))
            views.setTextViewText(R.id.rc_devices, get("rc_devices"))
            views.setTextViewText(R.id.rc_speed, get("rc_speed"))
            views.setTextViewText(R.id.rc_usage, get("rc_usage"))
            views.setTextViewText(R.id.rc_time, get("rc_time"))
            views.setOnClickPendingIntent(R.id.widget_root, open)
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
