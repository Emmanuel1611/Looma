package com.looma.looma

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Home-screen widget: partner name, distance/place, battery and last-seen
 * time. The text is written by Looma's background service (see
 * lib/services/home_widget_updater.dart); this class only draws it.
 */
class LoomaWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.looma_widget).apply {
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
                setTextViewText(R.id.widget_title, widgetData.getString("title", "Looma"))
                setTextViewText(
                    R.id.widget_line1,
                    widgetData.getString("line1", "Open Looma to start sharing"),
                )
                setTextViewText(R.id.widget_line2, widgetData.getString("line2", ""))
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
