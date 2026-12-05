// 日本語の世界 — daily study reminder (MIT).
//
// Receives the daily alarm (posts the reminder) and BOOT_COMPLETED (alarms do not survive a
// restart, so they are armed again from the saved settings).
package io.github.tamanegininja25.reminder;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public class ReminderReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context ctx, Intent intent) {
        if (Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
            Reminders.schedule(ctx);
        } else {
            Reminders.post(ctx);
        }
    }
}
