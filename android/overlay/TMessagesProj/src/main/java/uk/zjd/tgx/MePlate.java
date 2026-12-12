/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.annotation.SuppressLint;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.webkit.ConsoleMessage;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.core.graphics.Insets;
import androidx.core.view.WindowInsetsCompat;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.INavigationLayout;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.DialogsActivity;
import org.telegram.ui.LaunchActivity;
import org.telegram.ui.MainTabsActivity;

/**
 * The ad plate at the bottom of the Telegram main screen when Telegram runs inside our messenger (Vice Me / Cloud
 * Messenger, MeLaunchActivity) — owner 12.12.2026: «чтобы внизу тоже была плашка, а телеграм занимал оставшуюся часть
 * экрана», like every other section of Vice Me. The same slot as the messenger's own bottom plate (messenger.chats).
 *
 * Only on the main screen (tabs / chat list); never in a conversation, never while the keyboard is open, never on
 * tablets (two panes) — Telegram API terms: own ads are allowed (3.1), basic functionality must not be hindered (1.4);
 * sponsored messages in channels are not touched (3.3).
 *
 * How: the drawer container is wrapped in a frame that adds the plate height to the bottom navigation-bar inset, so
 * Telegram itself lays out its list, tabs and buttons above the plate; the plate (design kit cv-ads.js on a local page
 * in a WebView) sits at the bottom right above the system navigation bar. No ad → no plate and no extra inset.
 */
public final class MePlate {
    private static final String SLOT = "messenger.chats";

    private final LaunchActivity activity;
    private final Shim shim;
    private final WebView web;
    private final Handler main = new Handler(Looper.getMainLooper());
    private int plateHeight;      // px of the page content, 0 = no ad
    private boolean on;           // the plate is shown and the extra inset applied
    private boolean resumed;
    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            update();
            if (resumed) {
                main.postDelayed(this, 400);
            }
        }
    };

    private MePlate(LaunchActivity a, Shim s, WebView w) {
        activity = a;
        shim = s;
        web = w;
    }

    /** After LaunchActivity.onCreate: wrap the drawer container and put the plate under it. null — nothing to do. */
    public static MePlate attach(LaunchActivity a) {
        try {
            if (AndroidUtilities.isTablet() || a.frameLayout == null || a.drawerLayoutContainer == null) {
                return null;
            }
            final ViewGroup root = a.frameLayout;
            final View drawer = a.drawerLayoutContainer;
            final int index = root.indexOfChild(drawer);
            if (index < 0) {
                return null;
            }
            // everything that can fail (no WebView on the phone) — before Telegram's views are touched
            final WebView web = page(a);
            final Shim shim = new Shim(a);
            shim.setClipChildren(false);
            shim.setClipToPadding(false);
            final ViewGroup.LayoutParams drawerLp = drawer.getLayoutParams();
            root.removeViewAt(index);
            shim.addView(drawer, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            shim.addView(web, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, AndroidUtilities.dp(160), Gravity.BOTTOM));
            root.addView(shim, index, drawerLp);
            final MePlate p = new MePlate(a, shim, web);
            shim.plate = p;
            // the page reports the plate height as a console line «tgx-plate <css px>» (no JS bridge: nothing for R8 to strip)
            web.setWebChromeClient(new WebChromeClient() {
                @Override
                public boolean onConsoleMessage(ConsoleMessage m) {
                    final String t = m == null ? null : m.message();
                    if (t != null && t.startsWith("tgx-plate ")) {
                        try {
                            p.size(Integer.parseInt(t.substring(10).trim()));
                        } catch (NumberFormatException ignore) {
                        }
                        return true;
                    }
                    return false;
                }
            });
            final boolean dark = Theme.isCurrentThemeDark();
            final String theme = Brand.isVice() ? (dark ? "vice-night" : "vice-day") : (dark ? "dark" : "light");
            web.loadUrl("file:///android_asset/tgx/plate.html?line=" + Brand.line + "&theme=" + theme
                + "&slot=" + Uri.encode(SLOT) + "&cv_season=" + (ThemePicker.festive() ? "xmas" : "none"));
            return p;
        } catch (Throwable t) {
            android.util.Log.w("tgx", "plate: " + t);
            return null;
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private static WebView page(LaunchActivity a) {
        final WebView web = new WebView(a);
        web.setBackgroundColor(Color.TRANSPARENT);
        web.setVerticalScrollBarEnabled(false);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        final WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        web.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                final Uri u = request.getUrl();
                if ("file".equals(u.getScheme())) {
                    return false;
                }
                try {
                    view.getContext().startActivity(new Intent(Intent.ACTION_VIEW, u).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                } catch (Throwable ignore) {
                }
                return true;
            }
        });
        // laid out invisible at full width: the page measures the plate and reports its height (size)
        web.setVisibility(View.INVISIBLE);
        return web;
    }

    public void onResume() {
        resumed = true;
        web.onResume();
        main.removeCallbacks(tick);
        main.post(tick);
    }

    public void onPause() {
        resumed = false;
        main.removeCallbacks(tick);
        web.onPause();
    }

    public void onDestroy() {
        resumed = false;
        main.removeCallbacks(tick);
        try {
            web.destroy();
        } catch (Throwable ignore) {
        }
    }

    /** The Telegram main screen is on top: the tabs, or the chat list itself (not a picker, not a search). */
    private boolean mainScreen() {
        try {
            final INavigationLayout l = activity.getActionBarLayout();
            final BaseFragment f = l == null ? null : l.getLastFragment();
            if (f instanceof MainTabsActivity) {
                return true;
            }
            return f instanceof DialogsActivity && ((DialogsActivity) f).isMainDialogList();
        } catch (Throwable t) {
            return false;
        }
    }

    private void update() {
        final boolean want = plateHeight > 0 && mainScreen() && !shim.ime;
        if (want == on) {
            return;
        }
        on = want;
        web.setVisibility(on ? View.VISIBLE : View.INVISIBLE);
        // Telegram gets the insets again: with the plate the navigation bar is «taller» by its height
        shim.requestApplyInsets();
    }

    /** Height of the plate in CSS px (0 — no ad for this slot); called on the main thread. */
    private void size(final int cssPx) {
        final int h = cssPx <= 0 ? 0 : (int) Math.ceil(cssPx * web.getResources().getDisplayMetrics().density);
        if (h == plateHeight) {
            return;
        }
        plateHeight = h;
        final FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) web.getLayoutParams();
        if (h > 0) {
            lp.height = h;
            web.setLayoutParams(lp);
        }
        if (on) {
            shim.requestApplyInsets();
        }
        update();
    }

    /** Frame around the drawer container: adds the plate to the bottom inset while the plate is shown. */
    private static final class Shim extends FrameLayout {
        MePlate plate;
        boolean ime;

        Shim(@NonNull LaunchActivity a) {
            super(a);
        }

        @Override
        public WindowInsets dispatchApplyWindowInsets(WindowInsets insets) {
            WindowInsets out = insets;
            try {
                final WindowInsetsCompat c = WindowInsetsCompat.toWindowInsetsCompat(insets, this);
                ime = c.isVisible(WindowInsetsCompat.Type.ime()) && c.getInsets(WindowInsetsCompat.Type.ime()).bottom > 0;
                final int navBottom = AndroidUtilities.getDefaultWindowInsets(c, false).bottom;
                if (plate != null) {
                    final FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) plate.web.getLayoutParams();
                    if (lp.bottomMargin != navBottom) {
                        lp.bottomMargin = navBottom;
                        plate.web.setLayoutParams(lp);
                    }
                    if (plate.on && !ime && plate.plateHeight > 0) {
                        final Insets nav = c.getInsets(WindowInsetsCompat.Type.navigationBars());
                        final WindowInsets m = new WindowInsetsCompat.Builder(c)
                            .setInsets(WindowInsetsCompat.Type.navigationBars(),
                                Insets.of(nav.left, nav.top, nav.right, Math.max(nav.bottom, navBottom) + plate.plateHeight))
                            .build().toWindowInsets();
                        if (m != null) {
                            out = m;
                        }
                    }
                }
            } catch (Throwable t) {
                android.util.Log.w("tgx", "plate insets: " + t);
            }
            return AndroidUtilities.fixedDispatchApplyWindowInsets(out, this);
        }
    }
}
