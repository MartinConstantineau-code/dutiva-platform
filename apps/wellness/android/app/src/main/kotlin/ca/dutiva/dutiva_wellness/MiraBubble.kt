package ca.dutiva.dutiva_wellness

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.content.ContextCompat
import androidx.core.content.LocusIdCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat

/**
 * Mira as an Android conversation bubble: a floating icon over other apps
 * that opens her conversation in a small window (Android 11+, when the
 * member allows bubbles). The member asks for it from Mira's menu; the
 * app never floats her on its own.
 *
 * The conversation is the app's own: the bubble's window
 * ([MiraBubbleActivity]) shows the same Flutter engine, vault and app
 * lock as the app (see [WellnessEngine]). Every word on it comes from
 * the Dart side, in the member's language (the shared catalogue); nothing
 * about the member's record is put in the notification.
 */
object MiraBubble {
    private const val CHANNEL = "mira"
    private const val SHORTCUT = "mira"
    private const val NOTIFICATION = 1701

    /** What the device offers: "unsupported" (before Android 11), "off" (the member turned bubbles off), or "ready". */
    fun state(context: Context): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return "unsupported"
        val nm = context.getSystemService(NotificationManager::class.java)
        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            nm.bubblePreference != NotificationManager.BUBBLE_PREFERENCE_NONE
        } else {
            @Suppress("DEPRECATION")
            nm.areBubblesAllowed()
        }
        return if (allowed && Settings.Global.getInt(context.contentResolver, "notification_bubbles", 1) == 1) "ready" else "off"
    }

    /** Whether posting needs the notification permission first (Android 13+). */
    fun needsPermission(context: Context): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED

    /**
     * Posts Mira's conversation with its bubble, expanded at once (the
     * member just asked for it). [name] is "Mira"; [you] the member's side
     * of the conversation ("You"); [line] her quiet line; [channelName] the
     * channel's name in Settings, all in the member's language; [avatar]
     * her face as PNG bytes, or null for the app's icon.
     */
    fun float(
        context: Context,
        name: String,
        you: String,
        line: String,
        channelName: String,
        avatar: ByteArray?,
    ): Boolean {
        if (state(context) != "ready" || needsPermission(context)) return false
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, channelName, NotificationManager.IMPORTANCE_HIGH).apply {
                // Quiet: the member opened it; nothing should ring.
                setSound(null, null)
                enableVibration(false)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) setAllowBubbles(true)
            },
        )
        val icon = avatar
            ?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
            ?.let { IconCompat.createWithAdaptiveBitmap(it) }
            ?: IconCompat.createWithResource(context, R.mipmap.ic_launcher)
        val mira = Person.Builder().setName(name).setIcon(icon).setKey(SHORTCUT).setBot(true).setImportant(true).build()
        val open = Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW)
        // A conversation needs a long-lived sharing shortcut for the
        // system to treat it as one (and to bubble it).
        ShortcutManagerCompat.pushDynamicShortcut(
            context,
            ShortcutInfoCompat.Builder(context, SHORTCUT)
                .setShortLabel(name)
                .setLongLived(true)
                .setIcon(icon)
                .setPerson(mira)
                .setLocusId(LocusIdCompat(SHORTCUT))
                .setCategories(setOf("android.shortcut.conversation"))
                .setIntent(open)
                .build(),
        )
        val bubbleIntent = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MiraBubbleActivity::class.java),
            PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val bubble = NotificationCompat.BubbleMetadata.Builder(bubbleIntent, icon)
            .setDesiredHeight(640)
            .setAutoExpandBubble(true)
            .setSuppressNotification(true)
            .build()
        val me = Person.Builder().setName(you).setKey("member").build()
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(name)
            .setContentText(line)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setShortcutId(SHORTCUT)
            .setLocusId(LocusIdCompat(SHORTCUT))
            .addPerson(mira)
            .setStyle(
                NotificationCompat.MessagingStyle(me)
                    .addMessage(line, System.currentTimeMillis(), mira),
            )
            .setBubbleMetadata(bubble)
            .setContentIntent(PendingIntent.getActivity(context, 1, open, PendingIntent.FLAG_IMMUTABLE))
            .setSilent(true)
            .build()
        return try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION, notification)
            true
        } catch (_: SecurityException) {
            false
        }
    }

    /** Takes the bubble away. */
    fun close(context: Context) {
        NotificationManagerCompat.from(context).cancel(NOTIFICATION)
    }

    /** The system page where the member turns bubbles on for this app. */
    fun settingsIntent(context: Context): Intent =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Intent(Settings.ACTION_APP_NOTIFICATION_BUBBLE_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        } else {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        }
}
