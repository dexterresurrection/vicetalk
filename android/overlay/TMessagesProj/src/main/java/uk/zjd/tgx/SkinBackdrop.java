/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.content.Context;
import android.util.Log;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import org.telegram.messenger.NotificationCenter;

import uk.zjd.cvdesign.CvSkin;
import uk.zjd.cvdesign.CvSkinBackgroundView;

/**
 * The skin's live background behind the main chat list (kit CvSkinBackgroundView: sky, motion ≤ 25 fps while visible,
 * scene at the bottom), under a glass of the skin. The glass is as light as the skin allows: its alpha is the lowest at
 * which chat names and previews keep 4.5:1 over every pixel of the sky and scene (tools/make_skins.py, SkinThemes).
 * The first child of DialogsActivity's content view: the list, header and buttons lie on top of it. One of Telegram's own
 * themes — nothing here (GONE). Follows theme switches without rebuilding the screen (didSetNewTheme).
 */
public final class SkinBackdrop extends FrameLayout implements NotificationCenter.NotificationCenterDelegate {
    private final CvSkinBackgroundView sky;
    private final View glass;
    private CvSkin shown;

    private SkinBackdrop(Context c) {
        super(c);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        sky = new CvSkinBackgroundView(c);
        glass = new View(c);
        addView(sky, new LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        addView(glass, new LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setVisibility(GONE);
    }

    /** DialogsActivity.createView, right after its content view exists (before the list): main chat list only. */
    public static void attach(ViewGroup content, boolean mainList) {
        if (content == null || !mainList) {
            return;
        }
        try {
            final SkinBackdrop b = new SkinBackdrop(content.getContext());
            content.addView(b, 0, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            b.update();
        } catch (Throwable t) {
            Log.w("tgx", "skin backdrop: " + t);
        }
    }

    private void update() {
        final CvSkin s = Skins.current();
        final int i = Skins.index(s);
        if (s == null || i < 0) {
            if (shown != null) {
                Log.i("tgx", "skin backdrop: off");
            }
            shown = null;
            sky.setSkin(null);
            setVisibility(GONE);
            return;
        }
        glass.setBackgroundColor(SkinThemes.LIST_GLASS[i]);
        if (s != shown) {
            shown = s;
            sky.setSkin(s);
            Log.i("tgx", "skin backdrop: " + s.getId());
        }
        setVisibility(VISIBLE);
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        NotificationCenter.getGlobalInstance().addObserver(this, NotificationCenter.didSetNewTheme);
        update();
    }

    @Override
    protected void onDetachedFromWindow() {
        NotificationCenter.getGlobalInstance().removeObserver(this, NotificationCenter.didSetNewTheme);
        super.onDetachedFromWindow();
    }

    @Override
    public void didReceivedNotification(int id, int account, Object... args) {
        if (id == NotificationCenter.didSetNewTheme) {
            post(this::update);
        }
    }
}
