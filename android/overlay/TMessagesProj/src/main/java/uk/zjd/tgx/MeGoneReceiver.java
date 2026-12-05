/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Our messenger was removed: Talk gets its own launcher icon back (LauncherIcon hides it while the messenger is there).
 * Android delivers PACKAGE_FULLY_REMOVED to manifest receivers; Talk is not on screen then, so switching aliases is safe.
 */
public final class MeGoneReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent i) {
        if (i.getData() == null || !MeLink.ME.equals(i.getData().getSchemeSpecificPart())) {
            return;
        }
        try {
            LauncherIcon.applyNow(c);
        } catch (Throwable ignored) {
        }
    }
}
