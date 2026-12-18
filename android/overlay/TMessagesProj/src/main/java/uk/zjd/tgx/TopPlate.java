/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.annotation.SuppressLint;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.ConsoleMessage;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.ui.ActionBar.ActionBar;

/**
 * The ad plate in the top bar of the Telegram chat list, between the left button (our messenger's icon, MeLink.decorate)
 * and the menu («⋯») — owner 15.12.2026: «рекламную плашку надо разместить в самом верху между значком vice me и тремя
 * точками». It replaces the bottom plate inside the messenger (MePlate, 12.12). Slot talk.top: a low strip (6:1) from the
 * ad panel; the panel can switch it off for Talk — then there is nothing here and the bar is exactly Telegram's.
 *
 * Shown only on the main chat list and only while the bar shows its plain title: never with search, selection (action
 * mode) or «Connecting…/Waiting for network» (the connection state must stay visible — Telegram API terms 1.4: basic
 * functionality is not hindered); own ads only (3.1), sponsored messages untouched (3.3). While shown, the title (the
 * Telegram logo) is hidden under it; when hidden, the title is back.
 *
 * How: a frame added to the ActionBar (its extra children are measured and laid out by gravity and margins), holding a
 * WebView with the design kit plate (assets/tgx/top.html, cv-ads.js). The page reports the plate height as a console line
 * «tgx-top <css px>»; 0 = no ad for this slot.
 */
public final class TopPlate extends FrameLayout {
    private static final String SLOT = "talk.top";
    private static final int MAX_W_DP = 240;   // strip 6:1 → at most 40 dp high: fits the 56 dp bar
    private static final int MIN_W_DP = 180;   // narrower: the «Реклама · erid» line of a marked ad would not fit — no plate
    private static final int GAP_DP = 6;

    private final ActionBar bar;
    private final Handler main = new Handler(Looper.getMainLooper());
    private WebView web;
    private int pageH;            // px of the plate, 0 = no ad
    private boolean shown;
    private boolean titleHidden;
    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            update();
            main.postDelayed(this, 400);
        }
    };

    private TopPlate(Context c, ActionBar b) {
        super(c);
        bar = b;
        setVisibility(INVISIBLE);
        setClipChildren(true);
    }

    /** After the chat list title is set (DialogsActivity, main list only). Once per ActionBar. */
    public static void attach(ActionBar bar, Context c) {
        if (bar == null || c == null) {
            return;
        }
        try {
            for (int i = 0; i < bar.getChildCount(); i++) {
                if (bar.getChildAt(i) instanceof TopPlate) {
                    return;
                }
            }
            final TopPlate p = new TopPlate(c, bar);
            bar.addView(p, new FrameLayout.LayoutParams(AndroidUtilities.dp(MAX_W_DP), AndroidUtilities.dp(40), Gravity.LEFT | Gravity.TOP));
        } catch (Throwable t) {
            Log.w("tgx", "top plate: " + t);
        }
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        try {
            if (web == null) {
                web = page(getContext());
                addView(web, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            }
        } catch (Throwable t) {   // no WebView on the phone — no plate
            Log.w("tgx", "top plate page: " + t);
            web = null;
        }
        main.removeCallbacks(tick);
        if (web != null) {
            main.post(tick);
        }
    }

    @Override
    protected void onDetachedFromWindow() {
        main.removeCallbacks(tick);
        show(false);
        if (web != null) {
            try {
                removeView(web);
                web.destroy();
            } catch (Throwable ignore) {
            }
            web = null;
            pageH = 0;
        }
        super.onDetachedFromWindow();
    }

    @Override
    protected void onWindowVisibilityChanged(int visibility) {
        super.onWindowVisibilityChanged(visibility);
        main.removeCallbacks(tick);
        if (visibility == VISIBLE && web != null && isAttachedToWindow()) {
            web.onResume();
            main.post(tick);
        } else if (web != null) {
            web.onPause();
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private WebView page(Context c) {
        final WebView w = new WebView(c);
        w.setBackgroundColor(Color.TRANSPARENT);
        w.setVerticalScrollBarEnabled(false);
        w.setHorizontalScrollBarEnabled(false);
        w.setOverScrollMode(View.OVER_SCROLL_NEVER);
        final WebSettings s = w.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        w.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                final Uri u = request.getUrl();
                if ("file".equals(u.getScheme())) {
                    return false;
                }
                try {   // the banner opens in the browser, never inside Telegram
                    view.getContext().startActivity(new Intent(Intent.ACTION_VIEW, u).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                } catch (Throwable ignore) {
                }
                return true;
            }
        });
        // the page reports the plate height as a console line «tgx-top <css px>» (no JS bridge: nothing for R8 to strip)
        w.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onConsoleMessage(ConsoleMessage m) {
                final String t = m == null ? null : m.message();
                if (t != null && t.startsWith("tgx-top ")) {
                    try {
                        final int css = Integer.parseInt(t.substring(8).trim());
                        pageH = css <= 0 ? 0 : (int) Math.ceil(css * getResources().getDisplayMetrics().density);
                    } catch (NumberFormatException ignore) {
                    }
                    update();
                    return true;
                }
                return false;
            }
        });
        String url = "file:///android_asset/tgx/top.html?line=" + Brand.line + "&theme=" + Skins.pageTheme() + "&slot=" + Uri.encode(SLOT);
        final String testAds = Brand.json.optString("test_ads", "");
        if (!testAds.isEmpty() && OurApps.testBuild(c)) {   // emulator check only: a local ads.json with a talk.top banner
            url += "&ads_src=" + Uri.encode(testAds);
        }
        w.loadUrl(Skins.withAll(url));   // the plate in the colours of the skin (kit cv-skins.css), no background of its own
        return w;
    }

    /** The bar shows its plain title: no search, no selection, connected. */
    private boolean plainTitle() {
        try {
            if (bar.getVisibility() != VISIBLE || bar.isActionModeShowed() || bar.isSearchFieldVisible()) {
                return false;
            }
            final View title = bar.getTitleTextView();
            if (title == null || title.getVisibility() != VISIBLE) {
                return false;
            }
            final int st = ConnectionsManager.getInstance(UserConfig.selectedAccount).getConnectionState();
            return st == ConnectionsManager.ConnectionStateConnected || st == ConnectionsManager.ConnectionStateUpdating;
        } catch (Throwable t) {
            return false;
        }
    }

    private void update() {
        if (web == null || !isAttachedToWindow()) {
            show(false);
            return;
        }
        // room between the left button and the menu, in the bar's coordinates
        final int top = bar.getOccupyStatusBar() ? AndroidUtilities.statusBarHeight : 0;
        final View back = bar.getBackButton();
        int left = back != null && back.getVisibility() == VISIBLE && back.getWidth() > 0 ? back.getRight() : AndroidUtilities.dp(12);
        left += AndroidUtilities.dp(GAP_DP);
        int right = bar.getWidth();
        if (bar.menu != null && bar.menu.getVisibility() == VISIBLE && bar.menu.getWidth() > 0) {
            right = bar.menu.getLeft() + firstItemLeft(bar.menu);
        }
        right -= AndroidUtilities.dp(GAP_DP);
        final int room = right - left;
        final int w = Math.min(room, AndroidUtilities.dp(MAX_W_DP));
        final boolean fits = room >= AndroidUtilities.dp(MIN_W_DP);
        // the page lays the strip out at the frame width: keep the frame at the final width also while hidden, so the
        // reported height is the one it will have on screen
        final int h = pageH > 0 ? Math.min(pageH, AndroidUtilities.dp(42)) : AndroidUtilities.dp(40);
        final FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) getLayoutParams();
        if (lp != null && fits) {
            final int topMargin = top + Math.max(0, (ActionBar.getCurrentActionBarHeight() - h) / 2);
            if (lp.width != w || lp.height != h || lp.leftMargin != left || lp.topMargin != topMargin) {
                lp.width = w;
                lp.height = h;
                lp.leftMargin = left;
                lp.topMargin = topMargin;
                lp.gravity = Gravity.LEFT | Gravity.TOP;
                setLayoutParams(lp);
            }
        }
        show(fits && pageH > 0 && plainTitle());
    }

    /** The menu is right-aligned, but its first visible item may start after its left edge. */
    private static int firstItemLeft(ViewGroup menu) {
        for (int i = 0; i < menu.getChildCount(); i++) {
            final View c = menu.getChildAt(i);
            if (c.getVisibility() == VISIBLE && c.getWidth() > 0) {
                return c.getLeft() + (int) c.getTranslationX();
            }
        }
        return 0;
    }

    private void show(boolean on) {
        if (on != shown) {
            shown = on;
            setVisibility(on ? VISIBLE : INVISIBLE);
            final FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) getLayoutParams();
            final View back = bar.getBackButton();
            Log.i("tgx", "top plate: " + (on ? "shown" : "hidden") + (lp == null ? "" : " x " + lp.leftMargin + ".." + (lp.leftMargin + lp.width)
                    + " y " + lp.topMargin + ".." + (lp.topMargin + lp.height)) + ", left button ..." + (back != null ? back.getRight() : 0)
                    + ", menu " + (bar.menu != null ? bar.menu.getLeft() + firstItemLeft(bar.menu) : -1) + "...");
        }
        // the Telegram logo title is under the plate while it is shown; back as soon as the plate is gone
        try {
            final View title = bar.getTitleTextView();
            if (title != null) {
                if (on && title.getAlpha() != 0f) {
                    title.setAlpha(0f);
                    titleHidden = true;
                } else if (!on && titleHidden) {
                    title.setAlpha(1f);
                    titleHidden = false;
                }
            }
        } catch (Throwable ignore) {
        }
    }
}
