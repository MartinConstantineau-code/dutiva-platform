package com.example.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import com.example.MainActivity
import com.example.R

class SafeToSpendWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val snapshot = SafeToSpendWidgetStore.read(context)
        appWidgetIds.forEach { widgetId ->
            val views = buildRemoteViews(context, snapshot)
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    companion object {
        const val EXTRA_OPEN_VOICE_DUMP = "com.example.kindbudget.EXTRA_OPEN_VOICE_DUMP"
        const val EXTRA_OPEN_QUICK_LOG = "com.example.kindbudget.EXTRA_OPEN_QUICK_LOG"
        const val EXTRA_OPEN_SMART_DROP = "com.example.kindbudget.EXTRA_OPEN_SMART_DROP"
        private const val REQ_OPEN_APP = 3101
        private const val REQ_OPEN_VOICE_DUMP = 3102
        private const val REQ_OPEN_QUICK_LOG = 3103
        private const val REQ_OPEN_SMART_DROP = 3104

        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, SafeToSpendWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isEmpty()) return
            val snapshot = SafeToSpendWidgetStore.read(context)
            ids.forEach { widgetId ->
                manager.updateAppWidget(widgetId, buildRemoteViews(context, snapshot))
            }
        }

        private fun buildRemoteViews(
            context: Context,
            snapshot: SafeToSpendWidgetSnapshot
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_safe_to_spend)
            views.setTextViewText(R.id.widget_safe_amount, snapshot.safeToSpendFormatted)
            views.setTextViewText(R.id.widget_subtitle, snapshot.subtitle)

            views.setOnClickPendingIntent(
                R.id.widget_root,
                createActionPendingIntent(context, REQ_OPEN_APP, extraKey = null)
            )
            views.setOnClickPendingIntent(
                R.id.widget_voice_dump_btn,
                createActionPendingIntent(context, REQ_OPEN_VOICE_DUMP, extraKey = EXTRA_OPEN_VOICE_DUMP)
            )
            views.setOnClickPendingIntent(
                R.id.widget_quick_log_btn,
                createActionPendingIntent(context, REQ_OPEN_QUICK_LOG, extraKey = EXTRA_OPEN_QUICK_LOG)
            )
            views.setOnClickPendingIntent(
                R.id.widget_smart_drop_btn,
                createActionPendingIntent(context, REQ_OPEN_SMART_DROP, extraKey = EXTRA_OPEN_SMART_DROP)
            )

            return views
        }

        private fun createActionPendingIntent(
            context: Context,
            requestCode: Int,
            extraKey: String?
        ): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                if (extraKey != null) {
                    putExtra(extraKey, true)
                }
            }
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
    }
}
