package com.budget.tracker_app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

// "Spent today" widget with a + button. The app saves the numbers
// (lib/widgets/util/checkWidgetLaunch.dart) whenever its data changes. If the
// day has changed since then, the widget shows nothing spent yet today, and
// keeps the month total only if it is still the same month.
class TodaySpendingWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        val now = Date()
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now)
        val month = SimpleDateFormat("yyyy-MM", Locale.US).format(now)
        val savedDay = widgetData.getString("todaySpendingDay", null)
        val savedMonth = widgetData.getString("todaySpendingMonth", null)
        val monthText = if (savedMonth == month) widgetData.getString("todaySpendingMonthText", null) else null

        val amount: String
        val subtitle: String
        if (savedDay == null) {
            amount = "—"
            subtitle = "Open Kharcha once to start"
        } else if (savedDay == today) {
            amount = widgetData.getString("todaySpendingAmount", null) ?: "—"
            subtitle = widgetData.getString("todaySpendingSubtitle", null) ?: ""
        } else {
            amount = widgetData.getString("todaySpendingZero", null) ?: "0"
            subtitle = if (monthText != null) "Nothing yet today · " + monthText else "Nothing yet today"
        }

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.today_spending_widget_layout).apply {
                setTextViewText(R.id.today_amount, amount)
                setTextViewText(R.id.today_subtitle, subtitle)
                setTextViewText(R.id.today_label, widgetData.getString("todaySpendingLabel", null) ?: "Spent today")

                try {
                    setInt(R.id.widget_background, "setColorFilter", android.graphics.Color.parseColor(
                        widgetData.getString("widgetColorBackground", null) ?: "#FFFFFF"))
                } catch (e: Exception) {}
                try {
                    val alpha = Integer.parseInt(widgetData.getString("widgetAlpha", null) ?: "255")
                    setInt(R.id.widget_background, "setImageAlpha", alpha)
                } catch (e: Exception) {}
                try {
                    val text = android.graphics.Color.parseColor(widgetData.getString("widgetColorText", null) ?: "#000000")
                    setInt(R.id.today_label, "setTextColor", text)
                    setInt(R.id.today_amount, "setTextColor", text)
                    setInt(R.id.today_subtitle, "setTextColor", text)
                    setInt(R.id.plus_button, "setColorFilter", text)
                } catch (e: Exception) {}

                try {
                    setOnClickPendingIntent(R.id.plus_button, HomeWidgetLaunchIntent.getActivity(
                        context, MainActivity::class.java, Uri.parse("quickAddWidget")))
                    setOnClickPendingIntent(R.id.widget_container, HomeWidgetLaunchIntent.getActivity(
                        context, MainActivity::class.java, Uri.parse("todaySpendingWidget")))
                } catch (e: Exception) {}
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
