/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.content.ContentProviderClient;
import android.content.Context;
import android.content.pm.ProviderInfo;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.SystemClock;
import android.util.Log;

/**
 * «Разбудить VPN» (owner 16.12.2026, links between our apps): our VPN (Cloud / Vice VPN) carries Telegram, but Telegram
 * stays in «Connecting…» — ask the VPN app to check its link now, the way Vice Grinch does (GrinchActivity.wakeVpn):
 * {@code call("wake", reason)} on its provider {@code content://uk.zjd.cloudvpn.ourvpn} (/root/s3client/docs/OUR_VPN.md:
 * the VPN wakes its core, checks the link, reconnects if needed; it takes one wake per 20 s from all our apps and checks
 * that the caller is ours — Talk is in its list). Only to the provider in our VPN package signed with our key, never on
 * the UI thread, not more often than VpnWakeRule.GAP_MS. A VPN app that does not know «wake» answers null — nothing else.
 */
public final class VpnWake {
    private static long lastWake;

    private VpnWake() {
    }

    /** Bypass.tick (UI thread, every 2 s). */
    public static void tick(Context ctx, Handler bg, boolean ourVpn, long connectingSince) {
        final long now = SystemClock.elapsedRealtime();
        if (ctx == null || bg == null || !VpnWakeRule.due(ourVpn, connectingSince, now, lastWake)) {
            return;
        }
        lastWake = now;
        final String reason = "Talk: Telegram не подключается " + (now - connectingSince) / 1000 + " с";
        bg.post(() -> call(ctx.getApplicationContext(), reason));
    }

    static String authority(Context ctx) {
        return VpnWakeRule.choose(uk.zjd.ourvpn.OurVpn.VPNS, new VpnWakeRule.Lookup() {
            @Override
            public String providerPackage(String authority) {
                try {
                    final ProviderInfo pi = ctx.getPackageManager().resolveContentProvider(authority, 0);
                    return pi == null ? null : pi.packageName;
                } catch (Throwable t) {
                    return null;
                }
            }

            @Override
            public String cert(String pkg) {
                return uk.zjd.ourvpn.OurVpn.certOf(ctx, pkg);
            }
        });
    }

    static void call(Context ctx, String reason) {
        final String auth = authority(ctx);
        if (auth == null) {
            Log.i("tgx", "vpn wake: no VPN app of ours to ask");
            return;
        }
        ContentProviderClient client = null;
        try {
            client = ctx.getContentResolver().acquireUnstableContentProviderClient(Uri.parse("content://" + auth));
            if (client == null) {
                return;
            }
            final Bundle b = client.call("wake", reason, null);
            Log.i("tgx", "vpn wake: " + (b == null ? "no answer (older VPN)" : "ok=" + b.getBoolean("ok", false)) + " — " + reason);
        } catch (Throwable t) {
            Log.w("tgx", "vpn wake: " + t);
        } finally {
            if (client != null) {
                try {
                    if (Build.VERSION.SDK_INT >= 24) {
                        client.close();
                    } else {
                        client.release();
                    }
                } catch (Throwable ignore) {
                }
            }
        }
    }
}
