package com.bakr.router_control

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

class RouterWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.router_widget).apply {
                setTextViewText(R.id.rc_status, widgetData.getString("rc_status", "افتح التطبيق"))
                setTextViewText(R.id.rc_devices, widgetData.getString("rc_devices", ""))
                setTextViewText(R.id.rc_speed, widgetData.getString("rc_speed", ""))
                setTextViewText(R.id.rc_usage, widgetData.getString("rc_usage", ""))
                setTextViewText(R.id.rc_time, widgetData.getString("rc_time", ""))
                val open = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, open)
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
