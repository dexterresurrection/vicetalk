/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.SystemClock;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.InetAddress;
import java.nio.charset.StandardCharsets;

/**
 * Server auto-pick, the same as in Vice VPN: a separate program (lib/&lt;abi&gt;/libtalknet.so) opens the local SOCKS5 instead
 * of the xray core, picks a working server from the catalogue of the account and changes it without closing the port. It is
 * started as a child process and talks in lines of JSON — docs/HELPER.md. It is not a part of these sources: a build without
 * the file works as before, with the xray core and the servers of the subscription.
 *
 * The app only downloads the catalogue (sealed, it is not opened here), tells about the network and «Telegram is stuck», and
 * shows what the helper answers.
 */
final class AutoPick {
    static final long CATALOG_FRESH_MS = 6 * 3600_000L, CATALOG_IDLE_MS = 48 * 3600_000L;
    private static final long STUCK_MS = 10_000, STUCK_PAUSE_MS = 20_000;

    private static Process process;
    private static OutputStream in;
    private static String net, pendingNet;
    private static long readyAt, stuckAt, strayedSince;
    private static volatile boolean ready, picking;
    private static volatile String via = "", name = "", stage = "", why = "", kept = "";
    private static volatile long ms, kbps;

    private AutoPick() {
    }

    private static File bin(Context c) {
        return new File(c.getApplicationInfo().nativeLibraryDir, "libtalknet.so");
    }

    static boolean available(Context c) {
        return c != null && bin(c).exists();
    }

    static synchronized boolean running() {
        return process != null;
    }

    /** A server (or the servers of the subscription) answers now. */
    static boolean ready() {
        return ready && running();
    }

    static boolean picking() {
        return picking && running();
    }

    static File catalog(File dir) {
        return new File(dir, "catalog.json");
    }

    static long catalogAge(File dir) {
        final long at = catalog(dir).lastModified();
        return at == 0 ? Long.MAX_VALUE : Math.max(0, System.currentTimeMillis() - at);
    }

    /** The answer of the cabinet as it is: {"token", "body"} — sealed, only the helper opens it. */
    static void saveCatalog(File dir, String answer) throws Exception {
        final JSONObject o = new JSONObject(answer);
        if (o.optString("token").isEmpty() || !o.optString("body").startsWith("cvx1:")) {
            throw new IllegalArgumentException("no catalogue");
        }
        final File tmp = new File(dir, "catalog.tmp");
        try (FileOutputStream f = new FileOutputStream(tmp)) {
            f.write(answer.getBytes(StandardCharsets.UTF_8));
        }
        if (!tmp.renameTo(catalog(dir))) {
            throw new java.io.IOException("catalogue not saved");
        }
    }

    /** Signed out: neither the catalogue nor what was picked from it stays. After the helper is stopped. */
    static void forget(File dir) {
        catalog(dir).delete();
        new File(dir, "catalog.tmp").delete();
        new File(dir, "pick.json").delete();
    }

    // ------------------------------------------------------------------ the process

    static Process start(Context c, File dir, int port, String user, String pass, File fallback) throws Exception {
        final ProcessBuilder pb = new ProcessBuilder(bin(c).getAbsolutePath(), "auto");
        pb.directory(dir);
        final Process p = pb.start();
        synchronized (AutoPick.class) {
            process = p;
            in = p.getOutputStream();
            net = signature(c);
            pendingNet = null;
            readyAt = stuckAt = strayedSince = 0;
            ready = false;
            picking = true;
            via = name = stage = why = kept = "";
            ms = kbps = 0;
        }
        read(p, p.getInputStream(), true);
        read(p, p.getErrorStream(), false);
        final JSONObject o = network(c, "start").put("port", port).put("user", user).put("pass", pass)
                .put("dir", dir.getAbsolutePath()).put("catalog", catalog(dir).getAbsolutePath())
                .put("fallback", fallback == null ? "" : fallback.getAbsolutePath());
        send(o);
        return p;
    }

    static synchronized void stopped() {
        process = null;
        in = null;   // the pipe closes with the process: the helper leaves by itself even if it is not killed
        ready = picking = false;
        via = name = stage = why = kept = "";
    }

    private static void send(JSONObject o) {
        String error = null;
        synchronized (AutoPick.class) {
            if (in == null) {
                return;
            }
            try {
                in.write((o.toString() + "\n").getBytes(StandardCharsets.UTF_8));
                in.flush();
            } catch (Throwable e) {
                error = e.getClass().getSimpleName();
            }
        }
        if (error != null) {   // outside: note() takes the lock of Bypass, and Bypass calls us under it
            Bypass.note("auto-pick: the helper does not listen (" + error + ")");
        }
    }

    private static void command(String cmd) {
        try {
            send(new JSONObject().put("cmd", cmd));
        } catch (Throwable ignore) {
        }
    }

    static void change() {
        if (running()) {
            picking = true;
            kept = "";
            stage = "";
            command("change");
        }
    }

    static void catalogArrived() {
        command("catalog");
    }

    static void fallback(File cfg) {
        try {
            send(new JSONObject().put("cmd", "fallback").put("fallback", cfg == null ? "" : cfg.getAbsolutePath()));
        } catch (Throwable ignore) {
        }
    }

    private static void read(Process p, InputStream from, boolean events) {
        final Thread t = new Thread(() -> {
            try (BufferedReader r = new BufferedReader(new InputStreamReader(from, StandardCharsets.UTF_8))) {
                String line;
                while ((line = r.readLine()) != null) {
                    if (!events) {
                        Bypass.note("auto-pick: " + line);
                    } else {
                        synchronized (AutoPick.class) {
                            if (process != p) {
                                return;
                            }
                        }
                        event(new JSONObject(line));
                    }
                }
            } catch (Throwable ignore) {
            }
        }, "tgx-autopick");
        t.setDaemon(true);
        t.start();
    }

    private static void event(JSONObject e) {
        switch (e.optString("ev")) {
            case "hello":
                Bypass.note("auto-pick: helper " + e.optString("ver") + ", catalogue keys " + e.optString("keys"));
                break;
            case "stage":
                stage = e.optString("stage");
                picking = true;
                if (!"ping".equals(stage)) {
                    Bypass.note("auto-pick: " + stage + (e.optInt("total") > 0 ? " " + e.optInt("total") : "")
                            + (e.optString("name").isEmpty() ? "" : " " + e.optString("name")));
                }
                break;
            case "ready":
                via = e.optString("via");
                name = e.optString("name");
                ms = e.optLong("ms");
                kbps = e.optLong("kbps", e.optBoolean("kept") ? kbps : 0);
                why = kept = stage = "";
                picking = false;
                ready = true;
                readyAt = SystemClock.elapsedRealtime();
                Bypass.note("auto-pick: ready, " + via + (name.isEmpty() ? "" : " " + name) + ", " + ms + " ms"
                        + (kbps > 0 ? ", " + kbps + " kbit/s" : "") + (e.optBoolean("kept") ? ", kept" : ""));
                Bypass.onPicked(true);
                break;
            case "keep":
                picking = false;
                stage = "";
                kept = Brand.t("другой рабочий сервер не нашёлся — остался прежний", "no other working server — the same one stays");
                Bypass.note("auto-pick: no other server (" + e.optString("why") + ")");
                break;
            case "fail":
                picking = false;
                ready = false;
                why = e.optString("why");
                Bypass.note("auto-pick: failed, " + why);
                Bypass.onPicked(false);
                break;
            case "catalog":
                Bypass.note("auto-pick: catalogue needed (" + e.optString("why") + ")");
                Bypass.needCatalog();
                break;
            case "log":
                Bypass.note("auto-pick: " + e.optString("text"));
                break;
            default:
        }
    }

    // ------------------------------------------------------------------ the network and «stuck»

    /**
     * Every 2 s while the bypass is on. connectingSince — since when Telegram cannot connect (0 — it is connected);
     * ours — Telegram uses our local port now (false — its rotation has moved to an MTProto proxy).
     */
    static void tick(Context c, long now, long connectingSince, boolean ours) {
        final String s = signature(c);
        if (s != null && !s.equals(net)) {
            if (s.equals(pendingNet)) {   // the same new network twice in a row: it has settled
                net = s;
                pendingNet = null;
                picking = true;
                Bypass.note("auto-pick: the network changed (" + type(c) + ")");
                try {
                    send(network(c, "net"));
                } catch (Throwable ignore) {
                }
                return;
            }
            pendingNet = s;
            return;
        }
        pendingNet = null;
        strayedSince = ours ? 0 : strayedSince == 0 ? now : strayedSince;
        if (!ready || picking || now - readyAt < STUCK_MS || now - stuckAt < STUCK_PAUSE_MS) {
            return;
        }
        if (connectingSince != 0 && now - connectingSince >= STUCK_MS || strayedSince != 0 && now - strayedSince >= STUCK_MS) {
            stuckAt = now;
            Bypass.note("auto-pick: Telegram is stuck, asking about the server");
            command("stuck");
        }
    }

    private static JSONObject network(Context c, String cmd) throws Exception {
        final JSONArray dns = new JSONArray();
        try {
            final ConnectivityManager cm = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
            final LinkProperties lp = cm.getLinkProperties(cm.getActiveNetwork());
            if (lp != null) {
                for (InetAddress a : lp.getDnsServers()) {
                    dns.put(a.getHostAddress());
                }
            }
        } catch (Throwable ignore) {
        }
        return new JSONObject().put("cmd", cmd).put("net", type(c)).put("dns", dns);
    }

    private static String type(Context c) {
        try {
            final ConnectivityManager cm = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
            final NetworkCapabilities nc = cm.getNetworkCapabilities(cm.getActiveNetwork());
            if (nc != null && nc.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                return "wifi";
            }
            if (nc != null && nc.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) {
                return "cellular";
            }
            if (nc != null && nc.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) {
                return "ethernet";
            }
        } catch (Throwable ignore) {
        }
        return "other";
    }

    /** null — no network now (nothing to tell: the helper sees it itself). */
    private static String signature(Context c) {
        try {
            final Network n = ((ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE)).getActiveNetwork();
            return n == null ? null : n + " " + type(c);
        } catch (Throwable e) {
            return null;
        }
    }

    // ------------------------------------------------------------------ for the person

    /** Short: where the traffic goes now or what is being done. */
    static String line() {
        if (picking && !ready) {
            return "offline".equals(stage) ? Brand.t("ждём интернет", "waiting for the internet") : Brand.t("подбираем сервер…", "picking a server…");
        }
        if (!ready) {
            return failure();
        }
        final String s = "fallback".equals(via) ? Brand.t("сейчас через серверы подписки", "now via the servers of the subscription")
                : Brand.t("сейчас через ", "now via ") + name + (ms > 0 ? " · " + ms + Brand.t(" мс", " ms") : "");
        return picking ? s + Brand.t(" · подбираем другой…", " · picking another…") : kept.isEmpty() ? s : s + " · " + kept;
    }

    static String speed() {
        return ready && kbps > 0 ? String.format(java.util.Locale.US, "%.1f ", kbps / 1000.0) + Brand.t("Мбит/с", "Mbit/s") : "";
    }

    static String failure() {
        switch (why) {
            case "no_catalog":
                return Brand.t("список серверов ещё не загружен", "the list of servers is not downloaded yet");
            case "old_app":
                return Brand.t("обновите приложение: список серверов в новом формате", "update the app: the list of servers has a new format");
            case "network":
                return Brand.t("ни один сервер не отвечает — проверьте интернет", "no server answers — check the internet");
            case "":
                return Brand.t("подбираем сервер…", "picking a server…");
            default:
                return Brand.t("рабочий сервер не нашёлся, скоро попробуем снова", "no working server found, trying again soon");
        }
    }
}
