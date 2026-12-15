package app.trrn.trrn

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * The home-screen widget: how the link is doing, and how much is waiting.
 *
 * Flutter owns those numbers. It pushes them over the "trrn/widget" channel
 * (see [MainActivity]) and they are kept in shared preferences so the widget
 * still shows the last known state after the phone restarts.
 */
class TrrnWidget : AppWidgetProvider() {

    companion object {
        private const val PREFS = "trrn_widget"
        private const val KEY_STATUS = "status"
        private const val KEY_UNREAD = "unread"
        private const val KEY_MISSED = "missed"

        /** Saves what Flutter sent and redraws every widget on the home screen. */
        fun update(context: Context, status: String, unread: Int, missed: Int) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_STATUS, status)
                .putInt(KEY_UNREAD, unread)
                .putInt(KEY_MISSED, missed)
                .apply()
            refresh(context)
        }

        private fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, TrrnWidget::class.java))
            if (ids.isEmpty()) return
            manager.updateAppWidget(ids, views(context))
        }

        private fun views(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val status = prefs.getString(KEY_STATUS, "") ?: ""
            val unread = prefs.getInt(KEY_UNREAD, 0)
            val missed = prefs.getInt(KEY_MISSED, 0)

            val views = RemoteViews(context.packageName, R.layout.trrn_widget)
            views.setTextViewText(
                R.id.widget_status,
                status.ifEmpty { "مش متوصل" }
            )
            val waiting = ArrayList<String>()
            if (unread > 0) waiting.add("$unread رسايل")
            if (missed > 0) waiting.add("$missed مكالمات فايتة")
            views.setTextViewText(
                R.id.widget_counts,
                if (waiting.isEmpty()) "مفيش جديد" else waiting.joinToString(" · ")
            )

            // Tapping anywhere on the widget opens Trrn.
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = PendingIntent.getActivity(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)
            return views
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        appWidgetManager.updateAppWidget(appWidgetIds, views(context))
    }
}
