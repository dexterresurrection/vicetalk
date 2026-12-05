/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.app.Activity;
import android.app.Application;
import android.content.ComponentName;
import android.content.Context;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

/**
 * The launcher icon follows the person's theme (owner's rule 03.12.2026): a New Year theme (Settings → Theme) — the
 * holiday icon of the line, any other — the usual one. Four launcher aliases of LaunchActivity: DefaultIcon (Cloud),
 * DefaultIconXmas, ViceIcon (Vice), ViceIconXmas; exactly one is on. The switch happens only 2 s after the app went to
 * the background (every screen stopped): turning off the alias the visible task was started from makes Android close
 * that task. Java port of CvLauncherIcon from the design kit (/root/cloudvpn-design android/view/CvLauncherIcon.kt):
 * every state that matches the manifest stays DEFAULT, so the other line's APK installed over this one (Vice over Cloud,
 * tools/brand_apk.py swaps DefaultIcon/ViceIcon) takes its own manifest values.
 */
public final class LauncherIcon {
    private static final String[] KEYS = {"cloud", "cloud-xmas", "vice", "vice-xmas"};
    private static final String[] NAMES = {"DefaultIcon", "DefaultIconXmas", "ViceIcon", "ViceIconXmas"};
    private static final long DELAY_MS = 2000;

    private static final Handler main = new Handler(Looper.getMainLooper());
    private static Application app;
    private static int started;
    private static boolean installed;
    private static final Runnable task = () -> {
        if (started == 0 && app != null) {
            try {
                applyNow(app);
            } catch (Throwable e) {
                Log.w("tgx", "launcher icon: " + e);
            }
        }
    };

    private LauncherIcon() {
    }

    /** Our helper owns the launcher aliases: Telegram's own start-up fix (LauncherIconController) stays out. */
    public static boolean owns() {
        return true;
    }

    /** Called from Brand.init (application start); idempotent. */
    public static void install(Context ctx) {
        if (installed || !(ctx.getApplicationContext() instanceof Application)) {
            return;
        }
        installed = true;
        app = (Application) ctx.getApplicationContext();
        app.registerActivityLifecycleCallbacks(new Application.ActivityLifecycleCallbacks() {
            @Override
            public void onActivityStarted(Activity a) {
                started++;
                main.removeCallbacks(task);
            }

            @Override
            public void onActivityStopped(Activity a) {
                started = Math.max(0, started - 1);
                if (started == 0 && !a.isChangingConfigurations()) {
                    main.removeCallbacks(task);
                    main.postDelayed(task, DELAY_MS);
                }
            }

            @Override
            public void onActivityCreated(Activity a, Bundle b) {
            }

            @Override
            public void onActivityResumed(Activity a) {
            }

            @Override
            public void onActivityPaused(Activity a) {
            }

            @Override
            public void onActivitySaveInstanceState(Activity a, Bundle b) {
            }

            @Override
            public void onActivityDestroyed(Activity a) {
            }
        });
    }

    /** The key wanted now: the line of this APK × the New Year theme. */
    public static String want() {
        return (Brand.isVice() ? "vice" : "cloud") + (ThemePicker.festive() ? "-xmas" : "");
    }

    /** The launcher icon is not the wanted one yet: it changes when the app goes to the background. */
    public static boolean pending(Context ctx) {
        final PackageManager pm = ctx.getPackageManager();
        final String t = hidden(ctx) ? "" : want();
        for (int i = 0; i < KEYS.length; i++) {
            final ComponentName cn = component(ctx, i);
            if (exists(pm, cn) && effective(pm, cn) != KEYS[i].equals(t)) {
                return true;
            }
        }
        return false;
    }

    /**
     * Talk keeps its own icon also next to our messenger: on Android 10+ a launcher shows a synthetic «app info» icon for
     * an app that asks for permissions once its launcher activities are all disabled (emulator API 34, 04.12.2026), so
     * hiding gave an icon that opens the settings. Next to the messenger our icon opens Telegram inside the messenger's
     * task instead (MeLink.redirect).
     */
    private static boolean hidden(Context ctx) {
        return false;
    }

    /** Turn on the wanted alias, then turn off the others; never from the visible app. */
    public static boolean applyNow(Context ctx) {
        final PackageManager pm = ctx.getPackageManager();
        if (hidden(ctx)) {
            boolean changed = false;
            for (int i = 0; i < KEYS.length; i++) {
                final ComponentName cn = component(ctx, i);
                if (exists(pm, cn) && effective(pm, cn)) {
                    put(pm, cn, false);
                    changed = true;
                }
            }
            return changed;
        }
        final String t = want();
        int target = -1;
        boolean same = true;
        for (int i = 0; i < KEYS.length; i++) {
            final ComponentName cn = component(ctx, i);
            if (!exists(pm, cn)) {
                continue;
            }
            if (KEYS[i].equals(t)) {
                target = i;
            }
            if (effective(pm, cn) != KEYS[i].equals(t)) {
                same = false;
            }
        }
        if (target < 0 || same) {
            return false;
        }
        put(pm, component(ctx, target), true);
        for (int i = 0; i < KEYS.length; i++) {
            final ComponentName cn = component(ctx, i);
            if (i != target && exists(pm, cn)) {
                put(pm, cn, false);
            }
        }
        return true;
    }

    private static ComponentName component(Context ctx, int i) {
        return new ComponentName(ctx.getPackageName(), "org.telegram.messenger." + NAMES[i]);
    }

    private static void put(PackageManager pm, ComponentName cn, boolean on) {
        final int state = on == manifestEnabled(pm, cn) ? PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                : on ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED : PackageManager.COMPONENT_ENABLED_STATE_DISABLED;
        if (pm.getComponentEnabledSetting(cn) != state) {
            pm.setComponentEnabledSetting(cn, state, PackageManager.DONT_KILL_APP);
        }
    }

    private static boolean effective(PackageManager pm, ComponentName cn) {
        switch (pm.getComponentEnabledSetting(cn)) {
            case PackageManager.COMPONENT_ENABLED_STATE_ENABLED:
                return true;
            case PackageManager.COMPONENT_ENABLED_STATE_DEFAULT:
                return manifestEnabled(pm, cn);
            default:
                return false;
        }
    }

    @SuppressWarnings("deprecation")
    private static int flags() {
        return Build.VERSION.SDK_INT >= 24 ? PackageManager.MATCH_DISABLED_COMPONENTS : PackageManager.GET_DISABLED_COMPONENTS;
    }

    private static boolean exists(PackageManager pm, ComponentName cn) {
        try {
            pm.getActivityInfo(cn, flags());
            return true;
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        }
    }

    /** android:enabled of this APK's manifest (ActivityInfo.enabled — without changes made by the app). */
    private static boolean manifestEnabled(PackageManager pm, ComponentName cn) {
        try {
            final ActivityInfo ai = pm.getActivityInfo(cn, flags());
            return ai.enabled;
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        }
    }
}
