package com.x10think.wave

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.RingtoneManager
import android.os.Build

/** Android CallStyle notifications for WAVE's one-to-one calls. */
object WaveCallNotifications {
    private const val INCOMING_CHANNEL = "wave_calls_incoming"
    private const val ONGOING_CHANNEL = "wave_calls_ongoing"

    fun hasPermission(context: Context): Boolean = Build.VERSION.SDK_INT < 33 ||
        context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    fun createChannels(context: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(NotificationChannel(
            INCOMING_CHANNEL, "WAVE incoming calls", NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Incoming one-to-one WAVE calls"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 450, 250, 450)
            setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE), null)
            setShowBadge(false)
        })
        manager.createNotificationChannel(NotificationChannel(
            ONGOING_CHANNEL, "WAVE ongoing calls", NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Ongoing one-to-one WAVE call controls"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setShowBadge(false)
        })
    }

    private fun notificationId(callId: String): Int = callId.hashCode().and(0x7fffffff).coerceAtLeast(1)
    fun callNotificationId(callId: String): Int = notificationId(callId)

    private fun pendingActivity(context: Context, callId: String, action: String, requestCode: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            putExtra("wave_call_id", callId)
            putExtra("wave_call_action", action)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        return PendingIntent.getActivity(context, requestCode, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun showIncoming(context: Context, callId: String, caller: String): Boolean {
        if (!hasPermission(context)) return false
        createChannels(context)
        val id = notificationId(callId)
        val open = pendingActivity(context, callId, "open", id + 1)
        val accept = pendingActivity(context, callId, "accept", id + 2)
        val decline = pendingActivity(context, callId, "decline", id + 3)
        val builder = Notification.Builder(context, INCOMING_CHANNEL)
            .setSmallIcon(R.drawable.wave_notification_call)
            .setColor(0xFF00686C.toInt())
            .setContentTitle("WAVE Calls · Incoming")
            .setContentText(caller)
            .setCategory(Notification.CATEGORY_CALL)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(open)
            .setOnlyAlertOnce(false)
        if (Build.VERSION.SDK_INT >= 31) {
            val person = Person.Builder().setName(caller).setImportant(true).build()
            builder.setStyle(Notification.CallStyle.forIncomingCall(person, decline, accept))
        } else {
            builder.addAction(Notification.Action.Builder(android.R.drawable.ic_menu_call, "Accept", accept).build())
            builder.addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel, "Decline", decline).build())
        }
        if (Build.VERSION.SDK_INT >= 34) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (manager.canUseFullScreenIntent()) builder.setFullScreenIntent(open, true)
        } else {
            builder.setFullScreenIntent(open, true)
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(id, builder.build())
        return true
    }

    fun buildOngoingNotification(context: Context, callId: String, caller: String, startedAtMillis: Long): Notification {
        createChannels(context)
        val id = notificationId(callId)
        val open = pendingActivity(context, callId, "open", id + 4)
        val hangUp = pendingActivity(context, callId, "end", id + 5)
        val mute = pendingActivity(context, callId, "toggleMute", id + 6)
        val speaker = pendingActivity(context, callId, "toggleSpeaker", id + 7)
        val builder = Notification.Builder(context, ONGOING_CHANNEL)
            .setSmallIcon(R.drawable.wave_notification_call)
            .setColor(0xFF00686C.toInt())
            .setContentTitle("WAVE Calls · $caller")
            .setContentText("One-to-one call")
            .setSubText("WAVE Calls")
            .setCategory(Notification.CATEGORY_CALL)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setWhen(startedAtMillis)
            .setUsesChronometer(true)
            .setContentIntent(open)
        if (Build.VERSION.SDK_INT >= 31) {
            val person = Person.Builder().setName(caller).setImportant(true).build()
            builder.setStyle(Notification.CallStyle.forOngoingCall(person, hangUp))
                .addAction(Notification.Action.Builder(android.R.drawable.ic_lock_silent_mode, "Mute", mute).build())
                .addAction(Notification.Action.Builder(android.R.drawable.ic_lock_silent_mode_off, "Speaker", speaker).build())
        } else {
            builder.addAction(Notification.Action.Builder(android.R.drawable.ic_lock_silent_mode, "Mute", mute).build())
            builder.addAction(Notification.Action.Builder(android.R.drawable.ic_lock_silent_mode_off, "Speaker", speaker).build())
            builder.addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel, "End Call", hangUp).build())
        }
        return builder.build()
    }

    fun showOngoing(context: Context, callId: String, caller: String, startedAtMillis: Long): Boolean {
        if (!hasPermission(context)) return false
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(notificationId(callId), buildOngoingNotification(context, callId, caller, startedAtMillis))
        return true
    }

    fun cancel(context: Context, callId: String) {
        if (callId.isBlank()) return
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(notificationId(callId))
    }
}
