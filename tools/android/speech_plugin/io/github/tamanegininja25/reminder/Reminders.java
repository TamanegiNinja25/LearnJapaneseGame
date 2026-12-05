// 日本語の世界 — daily study reminder (MIT).
//
// One local notification a day at the player's chosen hour, skipped on days they have already
// studied. Settings live in SharedPreferences so the alarm receiver and the boot receiver work
// without the game running. Nothing is sent over the network.
package io.github.tamanegininja25.reminder;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;

import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Date;
import java.util.Locale;

final class Reminders {
    static final String PREFS = "nihongo_reminder";
    static final String CHANNEL = "daily";
    static final int NOTIFICATION_ID = 1;
    static final String NOTIFY_PERMISSION = "android.permission.POST_NOTIFICATIONS";

    private Reminders() {
    }

    static SharedPreferences prefs(Context ctx) {
        return ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    static String today() {
        return new SimpleDateFormat("yyyyMMdd", Locale.US).format(new Date());
    }

    /** (Re)arm the daily alarm from the saved settings, or cancel it when reminders are off. */
    static void schedule(Context ctx) {
        SharedPreferences p = prefs(ctx);
        AlarmManager am = (AlarmManager) ctx.getSystemService(Context.ALARM_SERVICE);
        if (am == null) {
            return;
        }
        PendingIntent alarm = alarmIntent(ctx);
        am.cancel(alarm);
        if (!p.getBoolean("on", false)) {
            return;
        }
        Calendar at = Calendar.getInstance();
        at.set(Calendar.HOUR_OF_DAY, p.getInt("hour", 20));
        at.set(Calendar.MINUTE, p.getInt("minute", 0));
        at.set(Calendar.SECOND, 0);
        at.set(Calendar.MILLISECOND, 0);
        if (at.getTimeInMillis() <= System.currentTimeMillis()) {
            at.add(Calendar.DAY_OF_YEAR, 1);
        }
        // Inexact: the system may shift it a little to save battery, and it needs no
        // exact-alarm permission.
        am.setInexactRepeating(AlarmManager.RTC_WAKEUP, at.getTimeInMillis(), AlarmManager.INTERVAL_DAY, alarm);
    }

    static PendingIntent alarmIntent(Context ctx) {
        Intent intent = new Intent(ctx, ReminderReceiver.class);
        return PendingIntent.getBroadcast(ctx, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    static boolean canNotify(Context ctx) {
        if (Build.VERSION.SDK_INT >= 33 && ctx.checkSelfPermission(NOTIFY_PERMISSION) != PackageManager.PERMISSION_GRANTED) {
            return false;
        }
        NotificationManager nm = (NotificationManager) ctx.getSystemService(Context.NOTIFICATION_SERVICE);
        return nm != null && (Build.VERSION.SDK_INT < 24 || nm.areNotificationsEnabled());
    }

    /** Show today's reminder unless the player has already studied today. */
    static void post(Context ctx) {
        SharedPreferences p = prefs(ctx);
        if (!p.getBoolean("on", false) || today().equals(p.getString("studied", "")) || !canNotify(ctx)) {
            return;
        }
        NotificationManager nm = (NotificationManager) ctx.getSystemService(Context.NOTIFICATION_SERVICE);
        String text = p.getString("text", "");
        Notification.Builder b;
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(new NotificationChannel(CHANNEL, p.getString("channel", "Daily reminder"),
                    NotificationManager.IMPORTANCE_DEFAULT));
            b = new Notification.Builder(ctx, CHANNEL);
        } else {
            b = new Notification.Builder(ctx);
        }
        b.setSmallIcon(ctx.getApplicationInfo().icon)
                .setContentTitle(p.getString("title", ""))
                .setContentText(text)
                .setStyle(new Notification.BigTextStyle().bigText(text))
                .setAutoCancel(true);
        Intent launch = ctx.getPackageManager().getLaunchIntentForPackage(ctx.getPackageName());
        if (launch != null) {
            b.setContentIntent(PendingIntent.getActivity(ctx, 1, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        }
        nm.notify(NOTIFICATION_ID, b.build());
    }
}
