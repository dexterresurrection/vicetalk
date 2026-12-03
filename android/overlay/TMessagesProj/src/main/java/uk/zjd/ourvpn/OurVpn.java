// Копия /root/s3client/client/V2rayNG/ourvpn/src/main/java/uk/zjd/ourvpn/OurVpn.java (docs/OUR_VPN.md) — правьте там.
package uk.zjd.ourvpn;

import android.content.ContentProviderClient;
import android.content.ContentResolver;
import android.content.Context;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.ProviderInfo;
import android.content.pm.Signature;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;

import java.security.MessageDigest;

/**
 * «Везёт ли уже наш VPN трафик этого приложения» (docs/OUR_VPN.md в /root/s3client).
 *
 * Признак — два факта вместе: своя сеть по умолчанию — VPN (её видит только само приложение: если наш VPN его
 * исключил, сеть будет обычной), и наше VPN-приложение, подписанное нашим ключом, подтверждает через OurVpnProvider,
 * что это сеть его туннеля (тот же Network handle), а не DNS-фильтр. Чужой VPN, подделка пакета, DNS-фильтр, сеть
 * не нашего туннеля — «свой обход».
 *
 * Только Android SDK, без библиотек: папку src можно скопировать в любой проект (Java — подходит и Talk).
 */
public final class OurVpn {
    private OurVpn() {}

    public static final String TAG = "OurVpn";
    public static final String METHOD = "state";
    public static final int V = 1;

    /**
     * Наши VPN-приложения: пакет и SHA-256 сертификата подписи (сняты с опубликованного CloudVPN.apk 2026-12-03).
     * Cloud VPN и Vice VPN для Android — один пакет и один ключ (линия — brand.json внутри APK).
     */
    public static final String[][] VPNS = {
            {"uk.zjd.cloudvpn", "908609876adf946eeb4da928052dd2d60dde28945a24d377d958dcd947d1628d"},
    };

    public static String authority(String pkg) {
        return pkg + ".ourvpn";
    }

    /** Проверить сейчас. Не на UI-потоке: вызов провайдера — межпроцессный. */
    public static Policy.Verdict check(Context ctx) {
        // Android 5: ни своей сети по умолчанию, ни её handle — как раньше, по настройкам приложения (свой обход)
        if (Build.VERSION.SDK_INT < 23) return new Policy.Verdict(Policy.Route.NO_VPN, "Android ниже 6: проверка недоступна", 0L);
        ConnectivityManager cm = (ConnectivityManager) ctx.getSystemService(Context.CONNECTIVITY_SERVICE);
        Network n = cm == null ? null : cm.getActiveNetwork();
        if (n == null) return Policy.classify(new Policy.Probe(null, false, false, null));
        NetworkCapabilities c = cm.getNetworkCapabilities(n);
        boolean vpn = c != null && c.hasTransport(NetworkCapabilities.TRANSPORT_VPN);
        if (!vpn) return Policy.classify(new Policy.Probe(n.getNetworkHandle(), false, false, null));
        Engine.Asked a = ask(ctx);
        return Policy.classify(new Policy.Probe(n.getNetworkHandle(), true, a.trusted, a.answer));
    }

    /** Спросить наши VPN-приложения. Ответ берётся только от провайдера, чей пакет подписан нашим ключом. */
    public static Engine.Asked ask(Context ctx) {
        boolean trusted = false;
        Policy.Answer best = null;
        for (String[] app : VPNS) {
            String auth = authority(app[0]);
            ProviderInfo pi;
            try {
                pi = ctx.getPackageManager().resolveContentProvider(auth, 0);
            } catch (Throwable t) {
                pi = null;
            }
            // провайдер с нашим именем должен быть именно в нашем пакете и с нашей подписью
            if (pi == null || !app[0].equals(pi.packageName) || !app[1].equals(certOf(ctx, app[0]))) continue;
            trusted = true;
            Policy.Answer a = call(ctx, auth);
            if (a != null && (best == null || a.on)) best = a;
            if (best != null && best.on) break;
        }
        return new Engine.Asked(trusted, best);
    }

    private static Policy.Answer call(Context ctx, String auth) {
        ContentResolver cr = ctx.getContentResolver();
        ContentProviderClient client = null;
        try {
            // «нестабильный» клиент: если процесс VPN-приложения упадёт, упадёт вызов, а не это приложение
            client = cr.acquireUnstableContentProviderClient(Uri.parse("content://" + auth));
            if (client == null) return null;
            Bundle in = new Bundle();
            in.putInt("v", V);
            Bundle b = client.call(METHOD, null, in);
            if (b == null || b.getInt("v", 0) < 1) return null;
            return new Policy.Answer(b.getBoolean("on", false), b.getString("kind", ""), b.getLong("net", 0L));
        } catch (Throwable t) {
            return null;
        } finally {
            if (client != null) {
                try {
                    if (Build.VERSION.SDK_INT >= 24) client.close();
                    else client.release();
                } catch (Throwable ignored) {
                }
            }
        }
    }

    /** Установлено ли наше VPN-приложение с нашей подписью (для подсказки «включите Cloud VPN»). */
    public static boolean installed(Context ctx) {
        for (String[] app : VPNS) {
            if (app[1].equals(certOf(ctx, app[0]))) return true;
        }
        return false;
    }

    /** SHA-256 сертификата подписи пакета; несколько подписей или пакета нет — null. */
    @SuppressWarnings("deprecation")
    public static String certOf(Context ctx, String pkg) {
        try {
            PackageManager pm = ctx.getPackageManager();
            Signature[] sigs;
            if (Build.VERSION.SDK_INT >= 28) {
                PackageInfo pi = pm.getPackageInfo(pkg, PackageManager.GET_SIGNING_CERTIFICATES);
                if (pi.signingInfo == null || pi.signingInfo.hasMultipleSigners()) return null;
                sigs = pi.signingInfo.getApkContentsSigners();
            } else {
                sigs = pm.getPackageInfo(pkg, PackageManager.GET_SIGNATURES).signatures;
            }
            if (sigs == null || sigs.length != 1) return null;
            byte[] d = MessageDigest.getInstance("SHA-256").digest(sigs[0].toByteArray());
            StringBuilder sb = new StringBuilder();
            for (byte x : d) sb.append(String.format("%02x", x));
            return sb.toString();
        } catch (Throwable t) {
            return null;
        }
    }
}
