/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.util.Log;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.NotificationCenter;
import org.telegram.ui.ActionBar.Theme;

import kotlin.Unit;
import uk.zjd.cvdesign.CvHostSkin;
import uk.zjd.cvdesign.CvSeason;
import uk.zjd.cvdesign.CvSkin;
import uk.zjd.cvdesign.CvTheme;

/**
 * The 12 skins of the design kit (Vice Me's set, owner 15.12.2026: «приведём все наши приложения к единому виду») in Talk.
 * Every skin is a Telegram theme (tools/make_skins.py: colours of the skin, the chat wallpaper = its sky + scene, still);
 * the chat list has the skin's live sky behind it (SkinBackdrop). The active Telegram theme is the truth: a skin theme is
 * on — that skin; one of Telegram's own themes — no skin (the plain Telegram look).
 *
 * Three values are kept, as in the kit (prefs tgx_brand): the base theme ({@code cv_theme}), the holiday ({@code xmas},
 * the key of 0.1.2–0.1.5) and the skin id ({@code cv_skin}); {@link CvSkin.Companion#resolve} reads them back.
 *
 * Inside our messenger (MeLaunchActivity, Vice Me / Cloud Messenger) Telegram follows the host: Intent-extra
 * {@code cv_skin} (or {@code cv_theme} + {@code cv_season}), applied without saving (CvHostSkin.follow); no own choice
 * there. Our own icon (LaunchActivity) — the person's own theme again.
 *
 * The line (Cloud / Vice: icon, names) stays the one of the APK; the launcher icon follows the holiday of the own skin
 * (LauncherIcon, New Year skins → holiday icon).
 */
public final class Skins {
    private static final String TAG = "tgx";
    private static final String P_THEME = "cv_theme", P_XMAS = "xmas", P_SKIN = "cv_skin", P_FX = "cv_season_fx", P_MIGRATED = "skins_v1";
    /** The 4 New Year entries of 0.1.2–0.1.5 (base theme + holiday flag) → the New Year skins. */
    private static final String[][] OLD_XMAS = {{"Night", "New Year Night"}, {"Day", "New Year Day"},
            {"Vice Night", "Vice New Year Night"}, {"Vice Day", "Vice New Year Day"}};

    private static CvSkin host;
    private static int hostAutoNight = -1;
    private static boolean seasonLoaded;

    private Skins() {
    }

    static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("tgx_brand", Context.MODE_PRIVATE);
    }

    private static SharedPreferences mainPrefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("mainconfig", Context.MODE_PRIVATE);
    }

    public static CvSkin byId(String id) {
        return id == null ? null : CvSkin.Companion.byId(id);
    }

    /** Telegram theme key of a skin. */
    public static String themeKey(CvSkin s) {
        final int i = s == null ? -1 : SkinThemes.indexOfSkin(s.getId());
        return i < 0 ? null : SkinThemes.KEYS[i][1];
    }

    public static Theme.ThemeInfo themeOf(CvSkin s) {
        final String k = themeKey(s);
        return k == null ? null : Theme.getTheme(k);
    }

    /** The skin of a Telegram theme; null — one of Telegram's own themes. */
    public static CvSkin ofThemeKey(String key) {
        final int i = key == null ? -1 : SkinThemes.index(key);
        return i < 0 ? null : byId(SkinThemes.KEYS[i][0]);
    }

    /** Index in SkinThemes of the skin, -1 — none. */
    public static int index(CvSkin s) {
        return s == null ? -1 : SkinThemes.indexOfSkin(s.getId());
    }

    /** The skin on screen now (the host's inside our messenger); null — a Telegram theme, no skin. */
    public static CvSkin current() {
        try {
            final Theme.ThemeInfo t = Theme.getActiveTheme();
            return t == null ? null : ofThemeKey(t.getKey());
        } catch (Throwable e) {
            return null;
        }
    }

    /** The person's own skin (saved Telegram theme), also while Telegram shows the host's. */
    public static CvSkin own() {
        try {
            return ofThemeKey(mainPrefs().getString("theme", null));
        } catch (Throwable e) {
            return null;
        }
    }

    /** Opened by our messenger in its skin: no own choice here. */
    public static boolean hosted() {
        return host != null;
    }

    /** For the sheet: the skin on screen, or the nearest one when a Telegram theme is on (kit: CvSkin.of). */
    public static CvSkin forSheet() {
        final CvSkin s = current();
        if (s != null) {
            return s;
        }
        if (Brand.isVice()) {
            return Theme.isCurrentThemeDark() ? CvSkin.VICE_NIGHT : CvSkin.VICE_DAY;
        }
        return CvSkin.Companion.of(Theme.isCurrentThemeDark() ? CvTheme.DARK : CvTheme.LIGHT, false);
    }

    /** New Year skin chosen by the person (launcher icon). Before the 0.1.6 migration ran — the old flag. */
    public static boolean festive() {
        try {
            final CvSkin s = own();
            if (s != null) {
                return s.getXmas();
            }
            final SharedPreferences p = prefs();
            return !p.getBoolean(P_MIGRATED, false) && p.getBoolean(P_XMAS, false);
        } catch (Throwable e) {
            return false;
        }
    }

    /** The three values of the kit, read back (CvSkin.resolve): what the person chose last. */
    public static CvSkin saved() {
        final SharedPreferences p = prefs();
        final CvTheme t = CvTheme.Companion.byId(p.getString(P_THEME, null));
        if (t == null) {
            return null;
        }
        return CvSkin.Companion.resolve(p.getString(P_SKIN, null), t, p.getBoolean(P_XMAS, false));
    }

    private static void store(CvSkin s) {
        prefs().edit().putString(P_THEME, s.getBase().getId()).putBoolean(P_XMAS, s.getXmas()).putString(P_SKIN, s.getId())
                .putBoolean("theme_chosen", true).apply();
    }

    /** «Снег и огоньки» of the sheet (kit CvSeason.fx) and the holiday of the own skin; once per process. */
    private static void loadSeason() {
        if (seasonLoaded) {
            return;
        }
        seasonLoaded = true;
        CvSeason.INSTANCE.load(festive() ? "on" : "off", prefs().getBoolean(P_FX, true));
        CvSeason.INSTANCE.onChange(() -> {
            prefs().edit().putBoolean(P_FX, CvSeason.INSTANCE.getFx()).apply();
            return Unit.INSTANCE;
        });
    }

    /** The person picked a skin on the sheet (Settings → «Тема»): saved and applied in place. */
    public static void pick(CvSkin s) {
        final Theme.ThemeInfo t = themeOf(s);
        if (t == null) {
            return;
        }
        final boolean was = festive();
        store(s);
        CvSeason.INSTANCE.set(s.getXmas() ? uk.zjd.cvdesign.CvSeasonMode.ON : uk.zjd.cvdesign.CvSeasonMode.OFF);
        Log.i(TAG, "skin: picked " + s.getId() + " (theme " + t.getKey() + ")");
        // follow the choice, not the system's night mode
        Theme.selectedAutoNightType = Theme.AUTO_NIGHT_TYPE_NONE;
        Theme.saveAutoNightThemeConfig();
        NotificationCenter.getGlobalInstance().postNotificationName(NotificationCenter.needSetDayNightTheme, t, false, null, -1);
        if (was != s.getXmas()) {
            AndroidUtilities.runOnUIThread(() -> {
                if (LauncherIcon.pending(ApplicationLoader.applicationContext)) {
                    android.widget.Toast.makeText(ApplicationLoader.applicationContext,
                            Brand.t("Значок на рабочем столе сменится, когда вы выйдете из приложения",
                                    "The home screen icon changes when you leave the app"), android.widget.Toast.LENGTH_LONG).show();
                }
            }, 300);
        }
    }

    /** LaunchActivity.onCreate, before its views: the host's skin (MeLaunchActivity) or the person's own again. */
    public static void beforeCreate(Activity a) {
        try {
            migrate();
            loadSeason();
            if (a instanceof MeLaunchActivity) {
                follow(a.getIntent());
            } else {
                unfollow();
            }
        } catch (Throwable e) {
            Log.w(TAG, "skin: " + e);
        }
    }

    /** MeLaunchActivity.onNewIntent: the messenger may have another skin now — true if Telegram must redraw. */
    public static boolean followAgain(Intent i) {
        final CvSkin before = current();
        follow(i);
        return current() != before;
    }

    /** The host's skin from the Intent: cv_skin, or cv_theme + cv_season (kit CvHostSkin / CvHostTheme / CvSeason). */
    static CvSkin hostSkin(Intent i) {
        if (i == null) {
            return null;
        }
        CvSkin s = byId(i.getStringExtra(CvHostSkin.EXTRA));
        if (s == null) {
            final CvTheme t = CvTheme.Companion.byId(i.getStringExtra("cv_theme"));
            if (t != null) {
                s = CvSkin.Companion.of(t, "xmas".equals(i.getStringExtra(CvSeason.EXTRA)));
            }
        }
        return s;
    }

    private static void follow(Intent i) {
        final CvSkin s = hostSkin(i);
        if (s == null) {      // an older messenger without its skin: the person's own theme
            unfollow();
            return;
        }
        final Theme.ThemeInfo t = themeOf(s);
        if (t == null) {
            return;
        }
        if (host == null) {
            hostAutoNight = Theme.selectedAutoNightType;
        }
        host = s;
        CvHostSkin.INSTANCE.follow(s);
        CvSeason.INSTANCE.follow(s.getXmas() ? "xmas" : "none");
        Theme.selectedAutoNightType = Theme.AUTO_NIGHT_TYPE_NONE;   // in memory only: the host decides day or night
        if (Theme.getActiveTheme() != t) {
            Theme.applyTheme(t, false, false);                          // not saved: our own icon opens the own theme
        }
        Log.i(TAG, "skin: host " + s.getId());
    }

    private static void unfollow() {
        if (host == null) {
            return;
        }
        host = null;
        CvHostSkin.INSTANCE.follow(null);
        CvSeason.INSTANCE.follow(null);
        if (hostAutoNight >= 0) {
            Theme.selectedAutoNightType = hostAutoNight;
            hostAutoNight = -1;
        }
        final String k = mainPrefs().getString("theme", null);
        final Theme.ThemeInfo own = Theme.getTheme(k != null ? k : "Blue");
        if (own != null && Theme.getActiveTheme() != own) {
            Theme.applyTheme(own, false, false);
        }
        Log.i(TAG, "skin: own " + (own != null ? own.getKey() : "?"));
    }

    /**
     * 0.1.6: the 4 New Year entries of 0.1.2–0.1.5 (Telegram theme + holiday flag) become the 4 New Year skins of the 12;
     * the three values are written for whoever is on a skin theme already (Vice Night / Vice Day).
     */
    private static void migrate() {
        final SharedPreferences p = prefs();
        if (p.getBoolean(P_MIGRATED, false)) {
            return;
        }
        final String k = mainPrefs().getString("theme", null);
        if (p.getBoolean(P_XMAS, false)) {
            for (String[] m : OLD_XMAS) {
                if (m[0].equals(k)) {
                    final Theme.ThemeInfo t = Theme.getTheme(m[1]);
                    if (t != null) {
                        Theme.applyTheme(t, true, false);
                        Log.i(TAG, "skin: 0.1.5 New Year «" + k + "» → " + m[1]);
                    }
                    break;
                }
            }
        }
        final CvSkin s = own();
        if (s != null) {
            store(s);
        } else {
            p.edit().putBoolean(P_XMAS, false).apply();
        }
        p.edit().putBoolean(P_MIGRATED, true).apply();
    }

    /** Address of one of our pages with the skin (kit CvHostSkin.withAll: cv_theme, cv_season, cv_skin); no skin — as is. */
    public static String withAll(String url) {
        final CvSkin s = current();
        return s == null ? url : CvHostSkin.INSTANCE.withAll(url, s);
    }

    /** The «theme=» value our pages had before the skins (light / dark / vice-night / vice-day). */
    public static String pageTheme() {
        final CvSkin s = current();
        if (s != null) {
            return s.getBase().getId();
        }
        final boolean dark = Theme.isCurrentThemeDark();
        return Brand.isVice() ? (dark ? "vice-night" : "vice-day") : (dark ? "dark" : "light");
    }
}
