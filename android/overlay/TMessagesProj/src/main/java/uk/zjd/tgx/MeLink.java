/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.drawable.Drawable;
import android.os.SystemClock;
import android.util.Log;
import android.view.View;

import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.Iterator;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.ui.ActionBar.ActionBar;

/**
 * Talk next to our messenger (Cloud Messenger / Vice Me, package uk.zjd.cloudmessenger; owner 04.12.2026: «one app for
 * the person, two programs inside»). The contract is the messenger's messenger-core/TALK-IN-ME.md:
 * <ul>
 * <li>the «T» button of the messenger opens MeLaunchActivity (action uk.zjd.cloudtalk.OPEN_FROM_ME, singleTop, no task
 * affinity) without FLAG_ACTIVITY_NEW_TASK: Android puts it into the messenger's task — one card in Recents, back from
 * its root returns to the chat list of the messenger. (A taskAffinity on LaunchActivity does not work: since Android 12
 * the affinity carries the uid, run on API 34 04.12.2026.) LaunchActivity stays as in Telegram;</li>
 * <li>one Telegram screen at a time ({@link #created}): two LaunchActivity in two tasks would share Telegram's static
 * {@code LaunchActivity.instance};</li>
 * <li>top left of the chat list — the messenger's icon (Vice Me or Cloud Messenger, the line of the installed one):
 * back to it;</li>
 * <li>the number of unread chats goes to the messenger only (MeProvider + a broadcast without data);</li>
 * <li>Talk keeps its launcher icon (Android 10+ would show a synthetic «app info» icon instead of a hidden one); next to
 * the messenger it opens Telegram inside the messenger's task ({@link #redirect});</li>
 * <li>a notification opens the chat on top of the messenger: back goes to its chat list.</li>
 * </ul>
 * The messenger is trusted only with its package AND its release certificate (OurApps); without it nothing changes.
 */
public final class MeLink {
    public static final String ME = "uk.zjd.cloudmessenger";
    public static final String ACTION_OPEN = "uk.zjd.cloudtalk.OPEN_FROM_ME";
    public static final String ACTION_UNREAD = "uk.zjd.cloudtalk.UNREAD_CHANGED";
    private static final String ME_CHATS = "uk.zjd.messenger.ui.MessengerActivity";
    private static final String PREFS = "tgx_me";
    private static final Object TAG = new Object();

    private static volatile Boolean installed;
    private static volatile long checkedAt;

    private MeLink() {
    }

    /** Our messenger is installed (its package with its release certificate); checked at most every 20 s. */
    public static boolean meInstalled(Context c) {
        final long now = SystemClock.elapsedRealtime();
        Boolean b = installed;
        if (b == null || now - checkedAt > 20_000) {
            b = OurApps.verify(c, ME);
            installed = b;
            checkedAt = now;
        }
        return b;
    }

    // ---------- one Telegram screen at a time ----------

    private static final ArrayList<WeakReference<Activity>> screens = new ArrayList<>();

    /**
     * LaunchActivity (ours: own icon, notification, «share») or MeLaunchActivity (in the messenger's task) is being
     * created: the other one in another task closes. Opened from the messenger — our own card goes; ours opened — the
     * messenger's task shows its chats again. In the same task (Telegram's own recreate) nothing changes.
     */
    public static void created(Activity a) {
        try {
            for (Iterator<WeakReference<Activity>> it = screens.iterator(); it.hasNext(); ) {
                final Activity o = it.next().get();
                if (o == null || o == a || o.isFinishing() || o.isDestroyed()) {
                    it.remove();
                    continue;
                }
                if (o.getTaskId() == a.getTaskId()) {
                    continue;
                }
                it.remove();
                if (o instanceof MeLaunchActivity) {
                    o.finish();
                } else {
                    o.finishAndRemoveTask();
                }
            }
            screens.add(new WeakReference<>(a));
        } catch (Throwable e) {
            Log.w("tgx", "one screen: " + e);
        }
    }

    /** The messenger's entry that opens Telegram inside its task (its TalkEntryActivity, Vice Me 1.14.0+). */
    public static final String ME_OPEN_TALK = "uk.zjd.cloudmessenger.OPEN_TALK";

    /**
     * LaunchActivity started by our own launcher icon while the messenger is installed: the messenger opens Telegram
     * inside its own task ([its chat list, MeLaunchActivity] — one card, back goes to its chats). Only the messenger can
     * do it: Android starts another app's activity from ours in a new task (startActivities forces NEW_TASK after an
     * activity of another uid, emulator API 34). true — this LaunchActivity closes at once (with its task). An older
     * messenger without the entry, notifications, «share» and links: as before.
     */
    public static boolean redirect(Activity a) {
        try {
            if (a == null || a instanceof MeLaunchActivity || !a.isTaskRoot()) {
                return false;
            }
            final Intent i = a.getIntent();
            if (i == null || !Intent.ACTION_MAIN.equals(i.getAction()) || !i.hasCategory(Intent.CATEGORY_LAUNCHER) || !meInstalled(a)) {
                return false;
            }
            final Intent open = new Intent(ME_OPEN_TALK).setPackage(ME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            if (a.getPackageManager().resolveActivity(open, 0) == null) {
                return false;
            }
            a.startActivity(open);
            a.overridePendingTransition(0, 0);
            return true;
        } catch (Throwable e) {
            Log.w("tgx", "icon into the messenger: " + e);
            return false;
        }
    }

    /** The messenger opened us (its «T»): the action becomes MAIN, so LaunchActivity shows the chat list as usual. */
    public static void normalize(Intent intent) {
        if (intent != null && ACTION_OPEN.equals(intent.getAction())) {
            intent.setAction(Intent.ACTION_MAIN);
        }
    }

    // ---------- the number of unread chats ----------

    private static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    static int unreadNow(Context c) {
        return prefs(c).getInt("unread", 0);
    }

    /** From NotificationsController.setBadge (the same number as the launcher badge): kept, the messenger is told. */
    public static void unread(int count) {
        final Context c = ApplicationLoader.applicationContext;
        if (c == null) {
            return;
        }
        try {
            final SharedPreferences p = prefs(c);
            if (p.getInt("unread", -1) == count) {
                return;
            }
            p.edit().putInt("unread", count).apply();
            if (meInstalled(c)) {
                // no data in it: only «read again» — the number itself goes through MeProvider to the messenger alone
                c.sendBroadcast(new Intent(ACTION_UNREAD).setPackage(ME));
            }
        } catch (Throwable e) {
            Log.w("tgx", "me unread: " + e);
        }
    }

    // ---------- the way back ----------

    /** The launcher entry of the messenger (its enabled alias: Vice Me or Cloud Messenger, holiday or not). */
    private static Intent meLaunch(Context c) {
        return c.getPackageManager().getLaunchIntentForPackage(ME);
    }

    /** The messenger's chat list as the first screen of a task (a notification opened Talk without it). */
    private static Intent meChats() {
        return new Intent(Intent.ACTION_MAIN).setComponent(new ComponentName(ME, ME_CHATS)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
    }

    /** Top left of the chat list: the messenger's icon instead of nothing (only while the messenger is installed). */
    public static void decorate(ActionBar bar, Context c) {
        if (bar == null || c == null || !meInstalled(c)) {
            return;
        }
        try {
            final Intent l = meLaunch(c);
            final Drawable icon = l != null ? c.getPackageManager().getActivityIcon(l) : c.getPackageManager().getApplicationIcon(ME);
            final int s = org.telegram.messenger.AndroidUtilities.dp(30);
            icon.setBounds(0, 0, s, s);
            bar.setBackButtonDrawable(new SizedDrawable(icon, s));
            final View b = bar.getBackButton();
            if (b != null) {
                b.setTag(TAG);
                b.setContentDescription(Brand.isVice() ? "Vice Me" : "Cloud Messenger");
            }
        } catch (Throwable e) {
            Log.w("tgx", "me icon: " + e);
        }
    }

    /** The back button of the chat list is our messenger's icon. */
    public static boolean isMeButton(ActionBar bar) {
        final View b = bar == null ? null : bar.getBackButton();
        return b != null && b.getTag() == TAG;
    }

    /** The messenger's icon or back from the root: Talk closes and the messenger's chat list is there. */
    public static void backToMe(Activity a) {
        if (a == null) {
            return;
        }
        beforeFinish(a);
        a.finish();
        a.overridePendingTransition(0, 0);
    }

    /** LaunchActivity is about to finish from its root: if it started the task itself, the messenger's chats come up. */
    public static void beforeFinish(Activity a) {
        try {
            if (a != null && a.isTaskRoot() && meInstalled(a)) {
                a.startActivity(meChats());
                a.overridePendingTransition(0, 0);
            }
        } catch (Throwable e) {
            Log.w("tgx", "back to the messenger: " + e);
        }
    }

    /** A notification: the chat on top of the messenger's chat list (back goes there); without the messenger — as before. */
    public static PendingIntent notification(Context c, Intent chat, int flags) {
        if (meInstalled(c)) {
            try {
                return PendingIntent.getActivities(c, 0, new Intent[]{meChats(), chat}, flags);
            } catch (Throwable e) {
                Log.w("tgx", "me notification: " + e);
            }
        }
        return PendingIntent.getActivity(c, 0, chat, flags);
    }

    /** An icon drawable of a fixed size (the action bar asks the intrinsic size). */
    private static final class SizedDrawable extends android.graphics.drawable.Drawable {
        private final Drawable d;
        private final int size;

        SizedDrawable(Drawable d, int size) {
            this.d = d;
            this.size = size;
        }

        @Override
        public void draw(android.graphics.Canvas canvas) {
            final android.graphics.Rect b = getBounds();
            final int x = b.centerX() - size / 2, y = b.centerY() - size / 2;
            d.setBounds(x, y, x + size, y + size);
            d.draw(canvas);
        }

        @Override
        public int getIntrinsicWidth() {
            return size;
        }

        @Override
        public int getIntrinsicHeight() {
            return size;
        }

        @Override
        public void setAlpha(int alpha) {
            d.setAlpha(alpha);
        }

        @Override
        public void setColorFilter(android.graphics.ColorFilter cf) {
            // the messenger's icon keeps its colours: the action bar tints its back button with the theme
        }

        @SuppressWarnings("deprecation")
        @Override
        public int getOpacity() {
            return android.graphics.PixelFormat.TRANSLUCENT;
        }
    }
}
