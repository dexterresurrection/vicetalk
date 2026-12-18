/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.annotation.SuppressLint;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.view.View;
import android.widget.FrameLayout;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;

/**
 * Settings → «Vice apps» / «Наши приложения»: the shared plates of the design kit (cv-apps.js, cv-ads.js) on a local
 * page. Outside chats on purpose: no plates in the chat list or in conversations.
 */
public class AppsActivity extends BaseFragment {
    private WebView web;

    public static String title() {
        return Brand.isVice() ? "Vice apps" : Brand.t("Наши приложения", "Our apps");
    }

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    public View createView(Context context) {
        actionBar.setBackButtonImage(R.drawable.ic_ab_back);
        actionBar.setAllowOverlayTitle(true);
        actionBar.setTitle(title());
        actionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
            @Override
            public void onItemClick(int id) {
                if (id == -1) {
                    finishFragment();
                }
            }
        });
        web = new WebView(context);
        web.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite));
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
        // the page follows the app's skin (kit: ?cv_theme=&cv_season=&cv_skin=, CvHostSkin.withAll), no choice of its own;
        // one of Telegram's own themes — the page as before (light / dark), no holiday
        final String url = "file:///android_asset/tgx/apps.html?line=" + Brand.line + "&theme=" + Skins.pageTheme()
                + "&slot=" + Uri.encode(Brand.json.optString("ads_slot", "talk.settings"))
                + "&current=" + Uri.encode(Brand.product) + "&lang=" + (Brand.ru() ? "ru" : "en");
        web.loadUrl(Skins.current() != null ? Skins.withAll(url) : url + "&cv_season=none");
        // the plates end above the navigation bar and the rounded corners of the screen
        final FrameLayout box = new FrameLayout(context);
        box.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite));
        final FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT);
        lp.bottomMargin = AndroidUtilities.navigationBarHeight + AndroidUtilities.dp(12);
        box.addView(web, lp);
        fragmentView = box;
        return fragmentView;
    }

    @Override
    public void onFragmentDestroy() {
        if (web != null) {
            web.destroy();
            web = null;
        }
        super.onFragmentDestroy();
    }
}
