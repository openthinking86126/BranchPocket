package dev.branchpocket.android.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import dev.branchpocket.android.MainActivity
import dev.branchpocket.android.R
import dev.branchpocket.android.data.WidgetSnapshot
import dev.branchpocket.android.data.WidgetSnapshotItem

class AttentionWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snapshot = WidgetSnapshot.load(context)
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId, snapshot)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == AppWidgetManager.ACTION_APPWIDGET_UPDATE) {
            val appWidgetManager = AppWidgetManager.getInstance(context)
            val thisWidget = ComponentName(context, AttentionWidgetProvider::class.java)
            val appWidgetIds = appWidgetManager.getAppWidgetIds(thisWidget)
            val snapshot = WidgetSnapshot.load(context)
            for (id in appWidgetIds) {
                updateAppWidget(context, appWidgetManager, id, snapshot)
            }
        }
    }

    companion object {
        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            snapshot: WidgetSnapshot?,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_attention)

            // Click root -> branchpocket://attention
            val rootIntent = Intent(context, MainActivity::class.java).apply {
                data = Uri.parse("branchpocket://attention")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val rootPendingIntent = PendingIntent.getActivity(
                context,
                100,
                rootIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, rootPendingIntent)

            if (snapshot == null || !snapshot.paired) {
                views.setTextViewText(R.id.widget_title, "需要处理")
                views.setTextViewText(R.id.widget_device, "未连接")
                views.setTextViewText(R.id.widget_subtitle, "请先在 App 中连接 Mac")
                views.setViewVisibility(R.id.widget_row_1, View.GONE)
                views.setViewVisibility(R.id.widget_row_2, View.GONE)
                views.setViewVisibility(R.id.widget_row_3, View.GONE)
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            views.setTextViewText(R.id.widget_title, "需要处理")
            views.setTextViewText(R.id.widget_device, snapshot.macName)

            val attentionList = snapshot.attention
            if (attentionList.isEmpty()) {
                views.setTextViewText(R.id.widget_subtitle, "所有仓库已提交并推送")
            } else {
                views.setTextViewText(R.id.widget_subtitle, "${attentionList.size} 个仓库待处理")
            }

            val rowIds = listOf(
                Triple(R.id.widget_row_1, R.id.widget_row_1_name, R.id.widget_row_1_detail),
                Triple(R.id.widget_row_2, R.id.widget_row_2_name, R.id.widget_row_2_detail),
                Triple(R.id.widget_row_3, R.id.widget_row_3_name, R.id.widget_row_3_detail),
            )

            for (i in 0 until 3) {
                val (layoutId, nameId, detailId) = rowIds[i]
                if (i < attentionList.size) {
                    val item = attentionList[i]
                    views.setViewVisibility(layoutId, View.VISIBLE)
                    views.setTextViewText(nameId, item.name)

                    val detail = buildString {
                        if (item.changes > 0) append("${item.changes} 处改动 ")
                        if (item.ahead > 0) append("↑${item.ahead} ")
                        if (item.behind > 0) append("↓${item.behind} ")
                        item.branch?.let { append(it) }
                    }.trim()
                    views.setTextViewText(detailId, detail)

                    val itemIntent = Intent(context, MainActivity::class.java).apply {
                        data = Uri.parse("branchpocket://repository/${item.id}")
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    }
                    val itemPendingIntent = PendingIntent.getActivity(
                        context,
                        200 + i,
                        itemIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    )
                    views.setOnClickPendingIntent(layoutId, itemPendingIntent)
                } else {
                    views.setViewVisibility(layoutId, View.GONE)
                }
            }

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
