package com.nounupdate.noun_update_student_app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

class StudyReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            StudyReminders.restore(context)
            return
        }
        val key = intent.data?.lastPathSegment ?: return
        val item = StudyReminders.take(context, key) ?: return
        StudyReminders.show(context, key, item.getString("title"), "Open NOUN Update to see your study reminders.")
    }
}

internal object StudyReminders {
    private const val CHANNEL = "nu_study_reminders"
    private const val KEY = "upcoming"
    fun openAction(context: Context) = "${context.packageName}.OPEN_STUDY_REMINDER"

    private fun storage(context: Context) = context.getSharedPreferences("nu_device_notifications", Context.MODE_PRIVATE)
    private fun alarm(context: Context) = context.getSystemService(AlarmManager::class.java)
    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    private fun rows(context: Context): List<JSONObject> {
        val saved = runCatching { JSONArray(storage(context).getString(KEY, "[]")) }.getOrElse { JSONArray() }
        return (0 until saved.length()).mapNotNull { saved.optJSONObject(it) }
    }

    private fun save(context: Context, rows: List<JSONObject>) {
        storage(context).edit().putString(KEY, JSONArray(rows).toString()).apply()
    }

    private fun pending(context: Context, id: String) = PendingIntent.getBroadcast(
        context, 0, Intent(context, StudyReminderReceiver::class.java).apply {
            data = Uri.Builder().scheme("nounstudy").authority("reminder").appendPath(id).build()
        }, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    fun permitted(context: Context): Boolean = manager(context).areNotificationsEnabled()

    fun setEnabled(context: Context, enabled: Boolean) {
        storage(context).edit().putBoolean("enabled", enabled).apply()
        if (!enabled) manager(context).cancelAll()
    }

    fun replace(context: Context, input: List<Map<String, Any?>>) {
        val now = System.currentTimeMillis()
        val upcoming = input.mapNotNull { item ->
            val id = (item["id"] as? String)?.takeIf { it.matches(Regex("[0-9]{1,20}")) } ?: return@mapNotNull null
            val title = (item["title"] as? String)?.trim()?.take(100)?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            val due = (item["due"] as? Number)?.toLong()?.takeIf { it > now } ?: return@mapNotNull null
            JSONObject().put("id", id).put("title", title).put("due", due)
        }.sortedBy { it.getLong("due") }.take(40)
        val previous = rows(context)
        if (JSONArray(previous).toString() == JSONArray(upcoming).toString()) return
        for (item in previous) alarm(context).cancel(pending(context, item.getString("id")))
        save(context, upcoming)
        restore(context)
    }

    fun restore(context: Context) {
        val now = System.currentTimeMillis()
        val upcoming = rows(context).filter { it.getLong("due") > now }
        save(context, upcoming)
        for (item in upcoming) {
            alarm(context).setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP, item.getLong("due"), pending(context, item.getString("id"))
            )
        }
    }

    fun take(context: Context, id: String): JSONObject? {
        val current = rows(context)
        val item = current.firstOrNull { it.getString("id") == id } ?: return null
        if (item.getLong("due") > System.currentTimeMillis() + 500) return null
        save(context, current.filter { it.getString("id") != id })
        return item
    }

    @Suppress("DEPRECATION")
    fun show(context: Context, id: String, title: String, description: String): Boolean {
        if (!permitted(context) || !storage(context).getBoolean("enabled", true)) return false
        val notifications = manager(context)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(NotificationChannel(
                CHANNEL, "Study reminders", NotificationManager.IMPORTANCE_DEFAULT
            ).apply { this.description = "NOUN Update reminders and test alerts." })
            Notification.Builder(context, CHANNEL)
        } else Notification.Builder(context)
        val open = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java).apply {
                action = openAction(context)
                flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notification = builder.setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(title).setContentText(description)
            .setStyle(Notification.BigTextStyle().bigText(description))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true).setContentIntent(open).build()
        return runCatching { notifications.notify(id, 1, notification) }.isSuccess
    }
}
