/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.content.Intent;
import android.os.Bundle;
import android.util.Log;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.BuildVars;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.LaunchActivity;
import org.telegram.ui.SettingsActivity;

import java.util.ArrayList;

/**
 * Emulator check only (android/ci/check-skins.sh): a build signed with another key than the release one (CI) whose
 * brand.json has {@code "test_hooks": true} takes commands as Intent extras of LaunchActivity:
 * {@code tgx_test=login [phone=99966XYYYY]} — sign in on Telegram's TEST servers with a test number (code = the data
 * centre digit five times, core.telegram.org/api/auth#test-accounts; a new number is signed up as «Talk CI»);
 * {@code send} — a message to Saved Messages; {@code skin id=<skin>} — as if picked on the sheet; {@code chat} — Saved
 * Messages; {@code settings}; {@code sheet} — the sheet «Оформление»; {@code state}; {@code server} — «Сменить сервер»; {@code ourvpn
 * state=on|off}; {@code signout}. A release build ignores all of it (OurApps.testBuild).
 */
public final class TestHooks {
    private static final String TAG = "tgx";
    private static final int FLAGS = ConnectionsManager.RequestFlagFailOnServerErrors | ConnectionsManager.RequestFlagWithoutLogin
            | ConnectionsManager.RequestFlagTryDifferentDc | ConnectionsManager.RequestFlagEnableUnauthorized;

    private TestHooks() {
    }

    static boolean on(android.content.Context c) {
        return c != null && Brand.json.optBoolean("test_hooks", false) && OurApps.testBuild(c);
    }

    /** LaunchActivity.handleIntent (after Telegram's own handling has been posted). */
    public static void intent(LaunchActivity a, Intent i) {
        final String cmd = i == null ? null : i.getStringExtra("tgx_test");
        if (cmd == null || !on(a)) {
            return;
        }
        final Bundle x = i.getExtras();
        i.removeExtra("tgx_test");
        AndroidUtilities.runOnUIThread(() -> run(a, cmd, x), 700);
    }

    private static void note(String s) {
        Log.i(TAG, "test: " + s);
    }

    private static void run(LaunchActivity a, String cmd, Bundle x) {
        try {
            final BaseFragment last = LaunchActivity.getLastFragment();
            switch (cmd) {
                case "login":
                    login(x.getString("phone", Brand.json.optString("test_phone", "")), 0);
                    break;
                case "send":
                    send(x.getString("text", "Привет! Это проверка темы."));
                    break;
                case "skin":
                    final uk.zjd.cvdesign.CvSkin s = Skins.byId(x.getString("id"));
                    note("skin " + (s != null ? s.getId() : "?"));
                    if (s != null) {
                        Skins.pick(s);
                    }
                    break;
                case "chat":
                    final Bundle args = new Bundle();
                    args.putLong("user_id", UserConfig.getInstance(UserConfig.selectedAccount).getClientUserId());
                    if (last != null) {
                        last.presentFragment(new ChatActivity(args));
                        note("chat opened");
                    }
                    break;
                case "settings":
                    if (last != null) {
                        last.presentFragment(new SettingsActivity());
                        note("settings opened");
                    }
                    break;
                case "state":       // is Telegram connected now
                    note("telegram state now " + ConnectionsManager.getInstance(UserConfig.selectedAccount).getConnectionState());
                    break;
                case "server":      // «Сменить сервер» of the auto-pick
                    Bypass.changeServer();
                    break;
                case "ourvpn":      // state=on|off — as if our VPN app were turned on or off
                    final boolean vpn = "on".equals(x.getString("state"));
                    Bypass.onOurVpn(vpn, "test", vpn ? "on (test)" : "off (test)");
                    break;
                case "signout":
                    Account.logout(a);
                    note("signed out");
                    break;
                case "sheet":
                    ThemePicker.show(last);
                    note("sheet opened");
                    break;
                case "preview":     // Telegram's own preview of the theme: a chat list and a chat with the wallpaper
                    if (last != null) {
                        last.presentFragment(new org.telegram.ui.ThemePreviewActivity(org.telegram.ui.ActionBar.Theme.getActiveTheme()));
                        note("preview opened");
                    }
                    break;
                default:
                    note("unknown " + cmd);
            }
        } catch (Throwable t) {
            note(cmd + " failed: " + t);
        }
    }

    // ---- sign-in on the test servers

    private static void login(String phone, int attempt) {
        if (phone == null || !phone.matches("99966[1-3]\\d{4}")) {
            note("login: no test number");
            return;
        }
        final ConnectionsManager cm = ConnectionsManager.getInstance(UserConfig.selectedAccount);
        if (UserConfig.getInstance(UserConfig.selectedAccount).isClientActivated()) {
            note("login: already signed in");
            return;
        }
        if (!cm.isTestBackend()) {
            cm.switchBackend(false);
            note("login: switched to the test servers");
            AndroidUtilities.runOnUIThread(() -> login(phone, attempt), 4000);
            return;
        }
        final TLRPC.TL_auth_sendCode req = new TLRPC.TL_auth_sendCode();
        req.api_hash = BuildVars.APP_HASH;
        req.api_id = BuildVars.APP_ID;
        req.phone_number = phone;
        req.settings = new TLRPC.TL_codeSettings();
        note("login: sendCode " + phone);
        cm.sendRequest(req, (r, e) -> AndroidUtilities.runOnUIThread(() -> {
            if (r instanceof TLRPC.auth_SentCode) {
                final TLRPC.auth_SentCode sent = (TLRPC.auth_SentCode) r;
                final int len = sent.type != null && sent.type.length > 0 ? sent.type.length : 5;
                note("login: code sent (" + (sent.type != null ? sent.type.getClass().getSimpleName() : "?") + ", " + len + " digits)");
                signIn(phone, sent.phone_code_hash, len, attempt, len == 5 ? 6 : 5);
            } else {
                note("login: sendCode error " + (e != null ? e.code + " " + e.text : "?"));
                retry(phone, attempt, e);
            }
        }), FLAGS);
    }

    private static void retry(String phone, int attempt, TLRPC.TL_error e) {
        if (attempt >= 3) {
            note("login: FAILED");
            return;
        }
        // another number of the same data centre (an existing test account may have a password or be flooded)
        final String next = phone.substring(0, 6) + String.format(java.util.Locale.US, "%04d", Utilities.random.nextInt(10000));
        final long wait = e != null && e.text != null && e.text.startsWith("FLOOD_WAIT_") ? 15000 : 2000;
        AndroidUtilities.runOnUIThread(() -> login(next, attempt + 1), wait);
    }

    private static void signIn(String phone, String hash, int len, int attempt, int other) {
        // the data centre digit repeated as many times as the code is long (5 or 6)
        final StringBuilder sb = new StringBuilder();
        for (int i = 0; i < len; i++) {
            sb.append(phone.charAt(5));
        }
        final String code = sb.toString();
        final TLRPC.TL_auth_signIn req = new TLRPC.TL_auth_signIn();
        req.phone_number = phone;
        req.phone_code_hash = hash;
        req.phone_code = code;
        req.flags |= 1;
        ConnectionsManager.getInstance(UserConfig.selectedAccount).sendRequest(req, (r, e) -> AndroidUtilities.runOnUIThread(() -> {
            if (r instanceof TLRPC.TL_auth_authorization) {
                done((TLRPC.TL_auth_authorization) r);
            } else if (r instanceof TLRPC.TL_auth_authorizationSignUpRequired) {
                signUp(phone, hash, attempt);
            } else if (e != null && "PHONE_CODE_INVALID".equals(e.text) && other > 0) {
                note("login: code " + len + " digits refused, trying " + other);
                signIn(phone, hash, other, attempt, 0);
            } else {
                note("login: signIn error " + (e != null ? e.code + " " + e.text : "?"));
                retry(phone, attempt, e);
            }
        }), FLAGS);
    }

    private static void signUp(String phone, String hash, int attempt) {
        final TLRPC.TL_auth_signUp req = new TLRPC.TL_auth_signUp();
        req.phone_number = phone;
        req.phone_code_hash = hash;
        req.first_name = "Talk";
        req.last_name = "CI";
        ConnectionsManager.getInstance(UserConfig.selectedAccount).sendRequest(req, (r, e) -> AndroidUtilities.runOnUIThread(() -> {
            if (r instanceof TLRPC.TL_auth_authorization) {
                done((TLRPC.TL_auth_authorization) r);
            } else {
                note("login: signUp error " + (e != null ? e.code + " " + e.text : "?"));
                retry(phone, attempt, e);
            }
        }), FLAGS);
    }

    /** What LoginActivity.onAuthSuccess does (without login tokens, stickers and the finishing screens). */
    private static void done(TLRPC.TL_auth_authorization res) {
        final int acc = UserConfig.selectedAccount;
        MessagesController.getInstance(acc).cleanup();
        ConnectionsManager.getInstance(acc).setUserId(res.user.id);
        UserConfig.getInstance(acc).clearConfig();
        MessagesController.getInstance(acc).cleanup();
        UserConfig.getInstance(acc).syncContacts = false;
        UserConfig.getInstance(acc).setCurrentUser(res.user);
        UserConfig.getInstance(acc).saveConfig(true);
        MessagesStorage.getInstance(acc).cleanup(true);
        final ArrayList<TLRPC.User> users = new ArrayList<>();
        users.add(res.user);
        MessagesStorage.getInstance(acc).putUsersAndChats(users, null, true, true);
        MessagesController.getInstance(acc).putUser(res.user, false);
        ConnectionsManager.getInstance(acc).updateDcSettings();
        MessagesController.getInstance(acc).loadAppConfig();
        note("login: OK, user " + res.user.id);
    }

    private static void send(String text) {
        final TLRPC.TL_messages_sendMessage req = new TLRPC.TL_messages_sendMessage();
        req.peer = new TLRPC.TL_inputPeerSelf();
        req.message = text;
        req.random_id = Utilities.random.nextLong();
        ConnectionsManager.getInstance(UserConfig.selectedAccount).sendRequest(req, (TLObject r, TLRPC.TL_error e) -> {
            if (r instanceof TLRPC.Updates) {
                MessagesController.getInstance(UserConfig.selectedAccount).processUpdates((TLRPC.Updates) r, false);
            }
            note("send: " + (e == null ? "OK" : e.text));
        });
    }
}
