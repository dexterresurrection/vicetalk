/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.net.Uri;
import android.graphics.Typeface;
import android.text.TextUtils;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.R;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.ActionBar.ThemeBind;
import org.telegram.ui.Components.LayoutHelper;

import java.util.List;

/** Settings → «Обход блокировок»: mode, state and a short log. */
public class BypassActivity extends BaseFragment {
    private TextView status;
    private TextView logView;
    private TextView account;
    private Button accountButton;
    private Button refreshButton;
    private Button changeButton;
    private RadioGroup choice;
    private LinearLayout donorBox;
    private LinearLayout waysBox;
    private TextView waysTitle;
    private LinearLayout codeBox;
    private TextView codeText;
    private View codeButtons;
    private String verificationUrl, telegramUrl;
    private static final int REQUEST_APPROVE = 7301;
    private SharedSignIn.Donor asking;   // the app whose window is open now
    private final Runnable refresh = new Runnable() {
        @Override
        public void run() {
            update();
            AndroidUtilities.runOnUIThread(this, 2000);
        }
    };

    @Override
    public View createView(Context context) {
        actionBar.setBackButtonImage(R.drawable.ic_ab_back);
        actionBar.setAllowOverlayTitle(false);   // the state is on the screen itself
        actionBar.setTitle(Brand.t("Всегда на связи", "Always connected"));
        actionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
            @Override
            public void onItemClick(int id) {
                if (id == -1) {
                    finishFragment();
                }
            }
        });
        final int fg = Theme.getColor(Theme.key_windowBackgroundWhiteBlackText);
        final int gray = Theme.getColor(Theme.key_windowBackgroundWhiteGrayText);
        final ScrollView scroll = new ScrollView(context);
        scroll.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite));
        final LinearLayout box = new LinearLayout(context);
        box.setOrientation(LinearLayout.VERTICAL);
        final int pad = AndroidUtilities.dp(18);
        // edge-to-edge: nothing of ours under the navigation bar or the rounded corners of the screen
        box.setPadding(pad, pad, pad, pad + AndroidUtilities.navigationBarHeight + AndroidUtilities.dp(24));
        scroll.addView(box);

        box.addView(text(context, Brand.t(
                "Стабильная связь везде: если в вашей сети Telegram отвечает с перебоями, " + Brand.name + " сам ведёт сообщения, файлы и звонки через серверы вашей подписки. "
                        + "Так идёт только трафик этого приложения — другие приложения и браузер не затрагиваются.",
                "A stable connection everywhere: when Telegram is unstable on your network, " + Brand.name + " carries messages, files and calls through the servers of your subscription. "
                        + "Only this app's traffic goes that way."), 15, fg));

        // ---- CloudVPN account: the bypass is part of the subscription
        account = text(context, "", 15, fg);
        account.setPadding(0, AndroidUtilities.dp(14), 0, AndroidUtilities.dp(4));
        box.addView(account);
        // the Vice line has two accounts to choose from; the choice is made before the sign-in
        choice = new RadioGroup(context);
        choice.setPadding(0, 0, 0, AndroidUtilities.dp(8));
        final String[] accounts = Account.choices();
        for (int i = 0; i < accounts.length; i++) {
            final RadioButton rb = radio(context, fg, gray);
            rb.setId(2000 + i);
            rb.setText(Account.VICE.equals(accounts[i]) ? Brand.t("Аккаунт Vice VPN (бот @vicevpnrobot)", "Vice VPN account (@vicevpnrobot)")
                    : Brand.t("Аккаунт Cloud VPN (бот @CloudVPNsafebot)", "Cloud VPN account (@CloudVPNsafebot)"));
            choice.addView(rb);
            if (accounts[i].equals(Account.current(context))) {
                choice.check(2000 + i);
            }
        }
        choice.setOnCheckedChangeListener((g, id) -> {
            if (id < 2000 || !Account.choose(context, accounts[id - 2000])) {
                return;
            }
            donorBox.removeAllViews();
            codeBox.setVisibility(View.GONE);
            update();
            loadDonors();
        });
        box.addView(choice);
        donorBox = new LinearLayout(context);
        donorBox.setOrientation(LinearLayout.VERTICAL);
        donorBox.setVisibility(View.GONE);
        box.addView(donorBox, row());
        // every way to sign in at once: the bot in Telegram, the others on the cabinet page that opens with that way first
        waysBox = new LinearLayout(context);
        waysBox.setOrientation(LinearLayout.VERTICAL);
        waysTitle = text(context, "", 15, fg);
        waysTitle.setPadding(0, AndroidUtilities.dp(4), 0, AndroidUtilities.dp(8));
        waysBox.addView(waysTitle);
        LinearLayout pair = null;
        for (int i = 0; i < WAYS.length; i++) {
            final String via = WAYS[i][0];
            final Button b = button(context);
            b.setText(Brand.t(WAYS[i][1], WAYS[i][2]));
            b.setOnClickListener(v -> startLogin(null, via));
            if (i % 2 == 0) {
                pair = new LinearLayout(context);
                waysBox.addView(pair, row());
            }
            final LinearLayout.LayoutParams half = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
            half.leftMargin = i % 2 == 0 ? 0 : AndroidUtilities.dp(8);
            pair.addView(b, half);
        }
        box.addView(waysBox, row());
        accountButton = button(context);
        accountButton.setOnClickListener(v -> onAccountButton());
        box.addView(accountButton, row());
        codeBox = new LinearLayout(context);
        codeBox.setOrientation(LinearLayout.VERTICAL);
        codeBox.setVisibility(View.GONE);
        codeText = text(context, "", 15, fg);
        codeText.setPadding(0, AndroidUtilities.dp(8), 0, AndroidUtilities.dp(8));
        codeBox.addView(codeText);
        final LinearLayout buttons = new LinearLayout(context);
        buttons.setOrientation(LinearLayout.VERTICAL);
        codeButtons = buttons;
        codeBox.addView(buttons);
        final Button openCabinet = button(context);
        openCabinet.setText(Brand.t("Открыть кабинет и подтвердить", "Open the cabinet and confirm"));
        openCabinet.setOnClickListener(v -> open(verificationUrl));
        buttons.addView(openCabinet, row());
        final Button viaBot = button(context);
        viaBot.setText(Brand.t("Подтвердить через бота", "Confirm in the bot"));
        viaBot.setOnClickListener(v -> open(telegramUrl));
        buttons.addView(viaBot, row());
        box.addView(codeBox);
        refreshButton = button(context);
        refreshButton.setText(Brand.t("Обновить серверы связи", "Refresh servers"));
        refreshButton.setOnClickListener(v -> {
            refreshButton.setEnabled(false);
            new Thread(() -> {
                final Context app = ApplicationLoader.applicationContext;
                final String profile = Account.fetchProfile(app);
                // with the auto-pick the catalogue is what matters, the servers of the subscription are its fallback
                final String err = Bypass.autoPick() && Account.loggedIn(app) && Bypass.refreshCatalog(true) == null ? null : profile;
                AndroidUtilities.runOnUIThread(() -> {
                    refreshButton.setEnabled(true);
                    refreshButton.setText(err == null ? Brand.t("Серверы обновлены", "Servers refreshed") : err);
                    update();
                });
            }).start();
        });
        box.addView(refreshButton, row());
        changeButton = button(context);
        changeButton.setOnClickListener(v -> {
            Bypass.changeServer();
            update();
        });
        box.addView(changeButton, row());

        final RadioGroup group = new RadioGroup(context);
        group.setPadding(0, AndroidUtilities.dp(12), 0, AndroidUtilities.dp(8));
        final String[] titles = {
                Brand.t("Автоматически (рекомендуется)", "Automatic (recommended)"),
                Brand.t("Всегда через наши серверы", "Always via our servers"),
                Brand.t("Выключен — только напрямую", "Off — direct only")};
        for (int i = 0; i < titles.length; i++) {
            final RadioButton rb = radio(context, fg, gray);
            rb.setId(1000 + i);
            rb.setText(titles[i]);
            group.addView(rb);
        }
        group.check(1000 + Bypass.getMode());
        group.setOnCheckedChangeListener((g, id) -> {
            Bypass.setMode(id - 1000);
            update();
        });
        box.addView(group);

        status = text(context, "", 15, fg);
        status.setPadding(0, AndroidUtilities.dp(4), 0, AndroidUtilities.dp(12));
        box.addView(status);

        final Button probe = button(context);
        probe.setText(Brand.t("Проверить прямое соединение", "Check direct connection"));
        probe.setOnClickListener(v -> {
            probe.setEnabled(false);
            probe.setText(Brand.t("Проверяю…", "Checking…"));
            new Thread(() -> {
                final boolean ok = Bypass.probeDirect();
                AndroidUtilities.runOnUIThread(() -> {
                    probe.setEnabled(true);
                    probe.setText(ok ? Brand.t("Напрямую Telegram отвечает", "Telegram answers directly")
                            : Brand.t("Напрямую Telegram не отвечает", "No direct answer from Telegram"));
                });
            }).start();
        });
        box.addView(probe, row());

        final TextView about = text(context, Brand.t(
                Brand.name + " — неофициальный клиент на открытом исходном коде Telegram для Android. Мы не связаны с Telegram. "
                        + "Переписку мы не видим: она зашифрована протоколом Telegram, а наши серверы только передают зашифрованные данные.",
                Brand.name + " is an unofficial client built on the open source code of Telegram for Android. We are not affiliated with Telegram. "
                        + "We cannot read your messages: they are encrypted by Telegram's protocol, our servers only relay encrypted data."), 13, gray);
        about.setPadding(0, AndroidUtilities.dp(16), 0, AndroidUtilities.dp(8));
        box.addView(about);

        logView = text(context, "", 11, gray);
        logView.setTypeface(Typeface.MONOSPACE);
        logView.setGravity(Gravity.START);
        box.addView(logView);

        fragmentView = scroll;
        update();
        return fragmentView;
    }

    private void open(String url) {
        if (url == null || url.isEmpty()) {
            return;
        }
        try {
            getParentActivity().startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)));
        } catch (Throwable ignore) {
        }
    }

    private void onAccountButton() {
        final Context c = getContext();
        if (Account.loggedIn(c)) {
            Account.logout(c);
            update();
            loadDonors();
            return;
        }
        if (accountButton.getTag() != null) {   // a sign-in is in progress: the button cancels it
            Account.abandonLogin(c);
            stopLogin(null);
            return;
        }
        startLogin(null, null);
    }

    /** donor == null — the code is confirmed in the cabinet or in the bot; otherwise that app of ours confirms it. */
    private void startLogin(SharedSignIn.Donor donor, String via) {
        if (donor != null && !donor.origin.equals(Account.origin(getContext()))) {
            return;   // offered for the account that is not chosen any more
        }
        asking = donor;
        accountButton.setTag(Boolean.TRUE);
        donorBox.setVisibility(View.GONE);
        codeBox.setVisibility(View.GONE);
        update();
        final Context c = getContext().getApplicationContext();
        Account.startLogin(c, new Account.LoginListener() {
            @Override
            public void onCode(String userCode, String vUrl, String tgUrl) {
                verificationUrl = page(vUrl, via);
                telegramUrl = tgUrl;
                if (donor != null) {
                    askDonor(c, donor, userCode);
                    return;
                }
                codeText.setText(Brand.t("Код для входа: ", "Sign-in code: ") + userCode + "\n"
                        + Brand.t("Подтвердите его в кабинете " + Account.title(c) + " (или в боте, если Telegram уже работает). Жду подтверждения…",
                        "Confirm it in the " + Account.title(c) + " cabinet (or in the bot if Telegram already works). Waiting…"));
                codeButtons.setVisibility(View.VISIBLE);
                codeBox.setVisibility(View.VISIBLE);
                if (via != null) {
                    final String url = "telegram".equals(via) && !TextUtils.isEmpty(tgUrl) ? tgUrl : verificationUrl;
                    if (OurApps.testBuild(c)) {   // CI: where the button leads, never the code or the token (they are in the query)
                        final Uri u = Uri.parse(url);
                        Log.i("tgx", "sign-in: opens " + u.getScheme() + "://" + u.getHost() + u.getPath() + " via=" + u.getQueryParameter("via"));
                    }
                    open(url);
                }
            }

            @Override
            public void onDone(boolean ok, String error) {
                stopLogin(error);
            }
        });
    }

    /** Names of the ways as the cabinet page knows them (LinkDevice.tsx, VIA), and the labels. */
    private static final String[][] WAYS = {
            {"telegram", "Telegram", "Telegram"}, {"google", "Google", "Google"}, {"discord", "Discord", "Discord"},
            {"github", "GitHub", "GitHub"}, {"email", "Почта", "E-mail"}};

    private static String page(String url, String via) {
        return via == null || TextUtils.isEmpty(url) ? url : url + (url.indexOf('?') < 0 ? "?" : "&") + "via=" + via;
    }

    private void stopLogin(String text) {
        Account.cancelLogin();
        asking = null;
        accountButton.setTag(null);
        codeBox.setVisibility(View.GONE);
        if (text != null) {
            message(text);
        }
        update();
        loadDonors();
    }

    private void askDonor(Context c, SharedSignIn.Donor donor, String userCode) {
        new Thread(() -> {
            final boolean there = SharedSignIn.stillThere(c, donor);
            AndroidUtilities.runOnUIThread(() -> {
                if (asking != donor || getParentActivity() == null) {
                    return;
                }
                try {
                    if (!there) {
                        throw new IllegalStateException();
                    }
                    getParentActivity().startActivityForResult(SharedSignIn.approveIntent(donor, userCode), REQUEST_APPROVE);
                    message(Brand.t("Подтвердите вход в «" + donor.label + "»", "Confirm the sign-in in “" + donor.label + "”"));
                } catch (Throwable e) {
                    stopLogin(Brand.t("«" + donor.label + "» не отвечает — войдите другим способом", "“" + donor.label + "” does not answer — sign in another way"));
                }
            });
        }, "tgx-signin").start();
    }

    @Override
    public void onActivityResultFragment(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQUEST_APPROVE || asking == null) {
            return;
        }
        if (resultCode == Activity.RESULT_OK) {
            Bypass.note("sign-in: confirmed by another app");
            message(Brand.t("Подтверждено, вхожу…", "Confirmed, signing in…"));
        } else {
            Bypass.note("sign-in: not confirmed");
            stopLogin(SharedSignIn.error(data));
        }
    }

    /** One line under the account button. */
    private void message(String text) {
        codeText.setText(text);
        codeButtons.setVisibility(View.GONE);
        codeBox.setVisibility(View.VISIBLE);
    }

    private void loadDonors() {
        final Context c = getContext();
        if (c == null || donorBox == null || Account.loggedIn(c)) {
            return;
        }
        new Thread(() -> {
            final String account = Account.current(c);
            final List<SharedSignIn.Donor> list = SharedSignIn.donors(c.getApplicationContext());
            AndroidUtilities.runOnUIThread(() -> {
                if (donorBox == null || getContext() == null || !account.equals(Account.current(c))) {
                    return;   // another account was chosen meanwhile: its own list is on the way
                }
                donorBox.removeAllViews();
                for (SharedSignIn.Donor d : list) {
                    final Button b = button(donorBox.getContext());
                    b.setText(d.name.isEmpty() ? Brand.t("Войти через «" + d.label + "»", "Sign in through “" + d.label + "”")
                            : Brand.t("Продолжить как " + d.name + " — через «" + d.label + "»", "Continue as " + d.name + " — through “" + d.label + "”"));
                    b.setOnClickListener(v -> startLogin(d, null));
                    donorBox.addView(b, row());
                }
                showDonors();
            });
        }, "tgx-donors").start();
    }

    private void showDonors() {
        donorBox.setVisibility(donorBox.getChildCount() > 0 && accountButton.getTag() == null && !Account.loggedIn(donorBox.getContext())
                ? View.VISIBLE : View.GONE);
    }

    /** First screen: the bypass (and the sign-in to it) is reachable before the sign-in to Telegram. */
    public static void addIntroButton(BaseFragment intro, FrameLayout parent) {
        final TextView t = new TextView(parent.getContext());
        t.setText(Brand.t("Всегда на связи", "Always connected"));
        t.setGravity(Gravity.CENTER);
        t.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 15);
        t.setPadding(AndroidUtilities.dp(16), 0, AndroidUtilities.dp(16), 0);
        ThemeBind.textColor(t, Theme.key_windowBackgroundWhiteBlueText4);
        t.setOnClickListener(v -> intro.presentFragment(new BypassActivity()));
        parent.addView(t, LayoutHelper.createFrame(LayoutHelper.WRAP_CONTENT, 36, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL, 0, 0, 0, 8));
    }

    private static RadioButton radio(Context c, int fg, int gray) {
        final RadioButton rb = new RadioButton(c);
        rb.setTextColor(fg);
        rb.setButtonTintList(new ColorStateList(new int[][]{{android.R.attr.state_checked}, {}},
                new int[]{Theme.getColor(Theme.key_featuredStickers_addButton), gray}));
        rb.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
        rb.setPadding(AndroidUtilities.dp(6), AndroidUtilities.dp(8), 0, AndroidUtilities.dp(8));
        return rb;
    }

    /** Buttons in the colours of the chosen theme (the system's grey ones are unreadable on a dark page). */
    private static Button button(Context c) {
        final Button b = new Button(c);
        b.setAllCaps(false);
        b.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 15);
        b.setTextColor(Theme.getColor(Theme.key_featuredStickers_buttonText));
        b.setStateListAnimator(null);
        b.setPadding(AndroidUtilities.dp(14), AndroidUtilities.dp(10), AndroidUtilities.dp(14), AndroidUtilities.dp(10));
        b.setBackground(Theme.createSimpleSelectorRoundRectDrawable(AndroidUtilities.dp(10), Theme.getColor(Theme.key_featuredStickers_addButton),
                Theme.getColor(Theme.key_featuredStickers_addButtonPressed)));
        return b;
    }

    private static LinearLayout.LayoutParams row() {
        final LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        p.bottomMargin = AndroidUtilities.dp(8);
        return p;
    }

    private static TextView text(Context c, String s, int sp, int color) {
        final TextView t = new TextView(c);
        t.setText(s);
        t.setTextSize(TypedValue.COMPLEX_UNIT_DIP, sp);
        t.setTextColor(color);
        t.setLineSpacing(AndroidUtilities.dp(2), 1f);
        return t;
    }

    private void update() {
        if (status == null) {
            return;
        }
        final boolean in = Account.loggedIn(getContext());
        final String who = Account.userName(getContext());
        final String service = Account.title(getContext());
        choice.setVisibility(Account.choices().length > 1 && !in && accountButton.getTag() == null ? View.VISIBLE : View.GONE);
        account.setText(in ? Brand.t("Аккаунт " + service + ": ", service + " account: ") + (who.isEmpty() ? Brand.t("вход выполнен", "signed in") : who)
                : Brand.t("Стабильная связь входит в подписку " + service + ". Войдите в аккаунт — серверы возьмутся из вашей подписки.",
                "The bypass is part of the " + service + " subscription. Sign in — the bypass servers come from your subscription."));
        accountButton.setText(in ? Brand.t("Выйти из аккаунта", "Sign out")
                : Brand.t("Отмена", "Cancel"));
        accountButton.setVisibility(in || accountButton.getTag() != null ? View.VISIBLE : View.GONE);
        waysBox.setVisibility(!in && accountButton.getTag() == null ? View.VISIBLE : View.GONE);
        waysTitle.setText(Brand.t("Чем войти в аккаунт " + service + ":", "Sign in to " + service + " with:"));
        showDonors();
        refreshButton.setVisibility(in ? View.VISIBLE : View.GONE);
        changeButton.setVisibility(Bypass.canChangeServer() ? View.VISIBLE : View.GONE);
        changeButton.setEnabled(!Bypass.changingServer());
        changeButton.setText(Bypass.changingServer() ? Brand.t("Подбираем сервер…", "Picking a server…") : Brand.t("Сменить сервер", "Change the server"));
        final int st = ConnectionsManager.getInstance(UserConfig.selectedAccount).getConnectionState();
        final String conn;
        switch (st) {
            case ConnectionsManager.ConnectionStateConnected:
                conn = Brand.t("подключено", "connected");
                break;
            case ConnectionsManager.ConnectionStateUpdating:
                conn = Brand.t("обновление", "updating");
                break;
            case ConnectionsManager.ConnectionStateWaitingForNetwork:
                conn = Brand.t("нет сети", "no network");
                break;
            case ConnectionsManager.ConnectionStateConnectingToProxy:
                conn = Brand.t("подключение через прокси…", "connecting to proxy…");
                break;
            default:
                conn = Brand.t("подключение…", "connecting…");
        }
        final StringBuilder sb = new StringBuilder();
        sb.append(Bypass.statusLine()).append('\n');
        sb.append(Brand.t("Telegram: ", "Telegram: ")).append(conn).append('\n');
        if (!Bypass.serverSpeed().isEmpty()) {
            sb.append(Brand.t("Скорость при проверке: ", "Speed when checked: ")).append(Bypass.serverSpeed()).append('\n');
        }
        sb.append(Bypass.autoPick() ? Brand.t("Запасных серверов: ", "Fallback servers: ") : Brand.t("Серверов связи: ", "Servers: ")).append(Bypass.profileCount())
                .append(Brand.t(", MTProto-прокси: ", ", MTProto proxies: ")).append(Bypass.mtprotoCount());
        if (!Bypass.lastError().isEmpty()) {
            sb.append('\n').append(Brand.t("Ошибка: ", "Error: ")).append(Bypass.lastError());
        }
        status.setText(sb);
        logView.setText(Bypass.logTail());
    }

    @Override
    public void onResume() {
        super.onResume();
        AndroidUtilities.runOnUIThread(refresh, 2000);
        if (accountButton != null && accountButton.getTag() == null && Account.loginPending(getContext())) {
            startLogin(null, null);   // the started sign-in: the same code again, waiting for its confirmation
        } else if (accountButton != null && accountButton.getTag() == null && Account.loggedIn(getContext())) {
            update();                 // confirmed while the screen was away (resumeLogin)
        }
        loadDonors();
    }

    @Override
    public void onPause() {
        super.onPause();
        AndroidUtilities.cancelRunOnUIThread(refresh);
    }

    @Override
    public void onFragmentDestroy() {
        Account.cancelLogin();
        Account.resumeLogin(ApplicationLoader.applicationContext);   // the sign-in goes on without the screen until the code expires
        super.onFragmentDestroy();
    }
}
