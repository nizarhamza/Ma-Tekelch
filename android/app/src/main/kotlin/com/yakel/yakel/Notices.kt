package com.yakel.yakel

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Shows what friends did. The app and [NewsJob] both do, but nothing twice. */
object Notices {
    @Volatile
    var appVisible = false

    private const val MESSAGES = "messages"
    private const val GAMES = "games"
    private const val FRIENDS = "friends"

    // Android copies nothing from here to a new phone, which has its own friends.
    private fun file(context: Context) = File(context.noBackupFilesDir, "watch.json")
    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    /** Address, key and texts, or null when nobody wants to hear of news. */
    @Synchronized
    fun settings(context: Context): JSONObject? = runCatching {
        file(context).takeIf { it.exists() }?.readText()?.let { JSONObject(it) }
    }.getOrNull()

    private fun save(context: Context, settings: JSONObject) {
        val fresh = File(context.noBackupFilesDir, "watch.new")
        fresh.writeText(settings.toString())
        fresh.renameTo(file(context))
    }

    /** Looks for news from now on, or with null no longer. */
    @Synchronized
    fun watch(context: Context, texts: JSONObject?) {
        if (texts == null) {
            file(context).delete()
            NewsJob.stop(context)
            manager(context).cancelAll()
            return
        }
        texts.put("seen", settings(context)?.optLong("seen") ?: 0)
        save(context, texts)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Calling this again only changes the names.
            for ((id, name) in listOf(MESSAGES to "messages", GAMES to "games")) {
                manager(context).createNotificationChannel(
                    NotificationChannel(id, texts.getString(name), NotificationManager.IMPORTANCE_HIGH)
                )
            }
        }
        NewsJob.start(context)
    }

    /** Everything up to [seq] was seen in the app. */
    @Synchronized
    fun seen(context: Context, seq: Long) {
        val settings = settings(context) ?: return
        if (seq <= settings.optLong("seen")) return
        save(context, settings.put("seen", seq))
    }

    fun clear(context: Context, chat: String) = manager(context).cancel(chat, 0)

    @Synchronized
    fun show(context: Context, news: JSONArray) {
        val settings = settings(context) ?: return
        val seen = settings.optLong("seen")
        var last = seen
        for (i in 0 until news.length()) {
            val item = news.getJSONObject(i)
            val seq = item.getLong("seq")
            if (seq <= seen) continue
            last = maxOf(last, seq)
            // One that cannot be shown must not hold up the others.
            runCatching { show(context, settings, item) }
        }
        seen(context, last)
    }

    private fun show(context: Context, settings: JSONObject, item: JSONObject) {
        val kind = item.getString("kind")
        val name = item.getString("name")
        val chat = item.getString("chat")
        val group = item.getString("group")
        val body = item.getString("body")
        val text = if (kind == "text") body else settings.getString(kind).replace("{name}", name)
        val title = when {
            group.isNotEmpty() -> group
            chat.isNotEmpty() -> name
            else -> "Ma Tekelch"
        }
        val line = if (kind == "text" && group.isNotEmpty()) "$name: $text" else text
        // The code comes from another person, so it is not trusted.
        val link = when {
            kind == "game" && Regex("[A-HJ-NP-Z2-9]{5}").matches(body) -> "matekelch://join/$body"
            chat.isNotEmpty() -> "matekelch://chat/$chat"
            else -> "matekelch://friends"
        }
        val tag = chat.ifEmpty { "$FRIENDS $name" }
        val open = PendingIntent.getActivity(
            context, 0,
            Intent(Intent.ACTION_VIEW, Uri.parse(link), context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val manager = manager(context)
        // The messages of a chat that are still there stay readable.
        val earlier = manager.activeNotifications.firstOrNull { it.tag == tag }
            ?.notification?.extras?.getCharSequenceArray(Notification.EXTRA_TEXT_LINES).orEmpty()
        val style = Notification.InboxStyle()
        for (old in (earlier.toList() + line).takeLast(6)) style.addLine(old)
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, if (kind == "game") GAMES else MESSAGES)
        } else {
            Notification.Builder(context)
                .setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
        }
        val notice = builder
            .setSmallIcon(R.drawable.ic_notice)
            .setColor(0xFFC98F2E.toInt())
            .setContentTitle(title)
            .setContentText(line)
            .setStyle(style)
            .setCategory(Notification.CATEGORY_MESSAGE)
            // The lock screen may hide it, as the player has chosen.
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(open)
            .setAutoCancel(true)
        // Nobody is left in the room after a while.
        if (kind == "game" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notice.setTimeoutAfter(30 * 60 * 1000L)
        }
        manager.notify(tag, 0, notice.build())
    }
}
