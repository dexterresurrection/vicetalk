/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.content.Context;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.NotificationCenter;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;

/**
 * Settings → «Тема»: the looks of both lines in one short list (the full theme settings stay in «Chat Settings»).
 * Under a line — the New Year themes (owner's rule 03.12.2026: the holiday is a theme the person picks, no dates):
 * «Новогодняя ночь» / «Новогодний день» / «Vice: новогодняя ночь» / «Vice: новогодний день» = a base theme + the holiday
 * on (the «Vice apps» page in the holiday look, the holiday launcher icon — LauncherIcon). Any usual theme turns it off.
 */
public final class ThemePicker {
    private static final String[] KEYS = {"Vice Night", "Vice Day", "Night", "Day", "Dark Blue", "Blue"};
    /** New Year entries: base theme key, Russian and English name. */
    private static final String[][] XMAS = {
            {"Night", "Новогодняя ночь", "New Year night"},
            {"Day", "Новогодний день", "New Year day"},
            {"Vice Night", "Vice: новогодняя ночь", "Vice: New Year night"},
            {"Vice Day", "Vice: новогодний день", "Vice: New Year day"},
    };
    private static final String PREF = "xmas";

    private ThemePicker() {
    }

    private static android.content.SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("tgx_brand", Context.MODE_PRIVATE);
    }

    /** A New Year theme is chosen (the holiday is on). */
    public static boolean festive() {
        try {
            return prefs().getBoolean(PREF, false);
        } catch (Throwable e) {
            return false;
        }
    }

    public static String currentName() {
        try {
            final Theme.ThemeInfo t = Theme.getActiveTheme();
            if (t != null && festive()) {
                for (String[] x : XMAS) {
                    if (x[0].equals(t.getKey())) {
                        return Brand.t(x[1], x[2]);
                    }
                }
            }
            return t != null ? t.getName() : "";
        } catch (Throwable e) {
            return "";
        }
    }

    public static void show(BaseFragment fragment) {
        if (fragment == null || fragment.getParentActivity() == null) {
            return;
        }
        final CharSequence[] names = new CharSequence[KEYS.length + XMAS.length];
        for (int i = 0; i < KEYS.length; i++) {
            final Theme.ThemeInfo t = Theme.getTheme(KEYS[i]);
            names[i] = t != null ? t.getName() : KEYS[i];
        }
        for (int i = 0; i < XMAS.length; i++) {
            names[KEYS.length + i] = "🎄 " + Brand.t(XMAS[i][1], XMAS[i][2]);
        }
        new AlertDialog.Builder(fragment.getParentActivity())
                .setTitle(Brand.t("Тема", "Theme"))
                .setItems(names, (dialog, which) -> {
                    if (which < KEYS.length) {
                        apply(KEYS[which], false);
                    } else {
                        apply(XMAS[which - KEYS.length][0], true);
                    }
                })
                .show();
    }

    private static void apply(String key, boolean xmas) {
        final Theme.ThemeInfo t = Theme.getTheme(key);
        if (t == null) {
            return;
        }
        final boolean was = festive();
        prefs().edit().putBoolean("theme_chosen", true).putBoolean(PREF, xmas).apply();
        if (was != xmas && LauncherIcon.pending(ApplicationLoader.applicationContext)) {
            AndroidUtilities.runOnUIThread(() -> android.widget.Toast.makeText(ApplicationLoader.applicationContext,
                    Brand.t("Значок на рабочем столе сменится, когда вы выйдете из приложения",
                            "The home screen icon changes when you leave the app"), android.widget.Toast.LENGTH_LONG).show());
        }
        // follow the choice, not the system's night mode
        Theme.selectedAutoNightType = Theme.AUTO_NIGHT_TYPE_NONE;
        Theme.saveAutoNightThemeConfig();
        AndroidUtilities.runOnUIThread(() -> NotificationCenter.getGlobalInstance()
                .postNotificationName(NotificationCenter.needSetDayNightTheme, t, false, null, -1));
    }
}
