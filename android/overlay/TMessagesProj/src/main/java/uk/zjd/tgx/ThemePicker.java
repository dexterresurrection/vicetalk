/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.app.Activity;

import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;

import kotlin.Unit;
import uk.zjd.cvdesign.CvSkin;
import uk.zjd.cvdesign.CvSkinPicker;

/**
 * Settings → «Тема»: the sheet «Оформление» of the design kit (CvSkinPicker — the same live cards of the 12 skins as in
 * Vice Me: groups «Vice» and «Классические»). The 4 New Year entries of 0.1.2–0.1.5 are the 4 New Year skins of the 12
 * (owner's rule 03.12.2026: the holiday is a theme the person picks, no dates). Telegram's own themes stay in Telegram's
 * «Chat settings». Inside our messenger the row is not shown: Telegram follows the messenger's skin there (Skins).
 */
public final class ThemePicker {
    private ThemePicker() {
    }

    /** A New Year skin is the person's own (launcher icon). */
    public static boolean festive() {
        return Skins.festive();
    }

    public static String currentName() {
        try {
            final CvSkin s = Skins.current();
            if (s != null) {
                return s.title(Brand.ru());
            }
            final Theme.ThemeInfo t = Theme.getActiveTheme();
            return t != null ? t.getName() : "";
        } catch (Throwable e) {
            return "";
        }
    }

    public static void show(BaseFragment fragment) {
        final Activity a = fragment == null ? null : fragment.getParentActivity();
        if (a == null || Skins.hosted()) {
            return;
        }
        CvSkinPicker.INSTANCE.show(a, Skins.forSheet(), CvSkin.Companion.getORDER(), Brand.ru(), s -> {
            Skins.pick(s);
            return Unit.INSTANCE;
        });
    }
}
