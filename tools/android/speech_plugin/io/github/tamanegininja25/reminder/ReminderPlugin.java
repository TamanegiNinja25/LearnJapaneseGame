// 日本語の世界 — daily study reminder (MIT).
//
// A Godot Android plugin (v2). GDScript reaches it as the engine singleton "NihongoReminder"
// (see game/scripts/core/reminder.gd). tools/setup_android_build.py copies it into the Gradle
// build template and registers it, the receiver and the permissions in the manifest.
package io.github.tamanegininja25.reminder;

import android.app.Activity;
import android.app.NotificationManager;
import android.content.Context;
import android.os.Build;

import androidx.annotation.NonNull;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

public class ReminderPlugin extends GodotPlugin {
    public ReminderPlugin(Godot godot) {
        super(godot);
    }

    @NonNull
    @Override
    public String getPluginName() {
        return "NihongoReminder";
    }

    private Context context() {
        Activity activity = getActivity();
        return activity == null ? null : activity.getApplicationContext();
    }

    /** Save the reminder settings and (re)arm or cancel the daily alarm. */
    @UsedByGodot
    public void configure(boolean on, int hour, int minute, String title, String text, String channel) {
        Context ctx = context();
        if (ctx == null) {
            return;
        }
        Reminders.prefs(ctx).edit()
                .putBoolean("on", on).putInt("hour", hour).putInt("minute", minute)
                .putString("title", title).putString("text", text).putString("channel", channel)
                .apply();
        Reminders.schedule(ctx);
    }

    /** The player studied today: skip today's reminder and clear one already shown. */
    @UsedByGodot
    public void markStudied() {
        Context ctx = context();
        if (ctx == null) {
            return;
        }
        Reminders.prefs(ctx).edit().putString("studied", Reminders.today()).apply();
        NotificationManager nm = (NotificationManager) ctx.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm != null) {
            nm.cancel(Reminders.NOTIFICATION_ID);
        }
    }

    @UsedByGodot
    public boolean canNotify() {
        Context ctx = context();
        return ctx != null && Reminders.canNotify(ctx);
    }

    /** Ask for the notification permission (Android 13+); earlier versions need none. */
    @UsedByGodot
    public void requestPermission() {
        Activity activity = getActivity();
        if (activity != null && Build.VERSION.SDK_INT >= 33) {
            activity.requestPermissions(new String[] {Reminders.NOTIFY_PERMISSION}, 4711);
        }
    }
}
