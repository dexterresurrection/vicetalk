// Копия /root/s3client/client/V2rayNG/ourvpn/src/main/java/uk/zjd/ourvpn/OurVpnWatcher.java (docs/OUR_VPN.md) — правьте там.
package uk.zjd.ourvpn;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.Log;

/**
 * Следит, везёт ли наш VPN трафик приложения, и сообщает при каждой смене решения — в том числе сразу после start().
 * Смена своей сети по умолчанию (включили/выключили любой VPN, сменился Wi-Fi) — проверка через 300 мс и несколько
 * быстрых перепроверок, пока VPN не подтвердил «это мой туннель».
 *
 * Listener зовётся на собственном фоновом потоке наблюдателя. Обычно: в Application.onCreate
 * {@code new OurVpnWatcher(this, v -> router.setSystemVpn(!v.useInternal())).start()}.
 */
public final class OurVpnWatcher {
    public interface Listener {
        void onRoute(Policy.Verdict v);
    }

    private final Context app;
    private final Listener listener;
    private final ConnectivityManager cm;
    private HandlerThread thread;
    private Handler h;
    private Engine engine;
    private volatile Policy.Verdict current;
    private ConnectivityManager.NetworkCallback cb;

    public OurVpnWatcher(Context ctx, Listener listener) {
        this.app = ctx.getApplicationContext() != null ? ctx.getApplicationContext() : ctx;
        this.listener = listener;
        this.cm = (ConnectivityManager) app.getSystemService(Context.CONNECTIVITY_SERVICE);
    }

    /** Последнее решение; null — ещё не проверяли. */
    public Policy.Verdict current() {
        return current;
    }

    /** Включать ли свой обход сейчас (до первой проверки — да: так было и без наблюдателя). */
    public boolean useInternal() {
        Policy.Verdict v = current;
        return v == null || v.useInternal();
    }

    private final Runnable run = new Runnable() {
        @Override
        public void run() {
            try {
                engine.evaluate();
            } catch (Throwable t) {
                Log.w(OurVpn.TAG, "проверка: " + t);
            }
        }
    };

    public synchronized void start() {
        if (thread != null) return;
        thread = new HandlerThread("ourvpn");
        thread.start();
        h = new Handler(thread.getLooper());
        engine = new Engine(new Engine.Env() {
            @Override
            public Long net() {
                if (Build.VERSION.SDK_INT < 23 || cm == null) return null;
                Network n = cm.getActiveNetwork();
                return n == null ? null : n.getNetworkHandle();
            }

            @Override
            public boolean netIsVpn() {
                if (Build.VERSION.SDK_INT < 23 || cm == null) return false;
                Network n = cm.getActiveNetwork();
                NetworkCapabilities c = n == null ? null : cm.getNetworkCapabilities(n);
                return c != null && c.hasTransport(NetworkCapabilities.TRANSPORT_VPN);
            }

            @Override
            public Engine.Asked ask() {
                return OurVpn.ask(app);
            }

            @Override
            public void schedule(long delayMs) {
                h.removeCallbacks(run);
                h.postDelayed(run, delayMs);
            }

            @Override
            public void deliver(Policy.Verdict v) {
                current = v;
                Log.i(OurVpn.TAG, app.getPackageName() + ": " + v);
                try {
                    listener.onRoute(v);
                } catch (Throwable t) {
                    Log.w(OurVpn.TAG, "listener: " + t);
                }
            }
        });
        if (Build.VERSION.SDK_INT >= 24 && cm != null) {
            cb = new ConnectivityManager.NetworkCallback() {
                @Override
                public void onAvailable(Network network) {
                    poke();
                }

                @Override
                public void onLost(Network network) {
                    poke();
                }

                @Override
                public void onCapabilitiesChanged(Network network, NetworkCapabilities caps) {
                    poke();
                }

                @Override
                public void onLinkPropertiesChanged(Network network, LinkProperties lp) {
                    poke();
                }
            };
            try {
                if (Build.VERSION.SDK_INT >= 26) cm.registerDefaultNetworkCallback(cb, h);
                else cm.registerDefaultNetworkCallback(cb);
            } catch (Throwable t) {
                Log.w(OurVpn.TAG, "NetworkCallback: " + t);
                cb = null;
            }
        }
        poke();
    }

    /** Проверить заново (например, приложение вернулось на экран). */
    public void poke() {
        Handler hh = h;
        if (hh == null) return;
        hh.post(new Runnable() {
            @Override
            public void run() {
                engine.poke();
                hh.removeCallbacks(OurVpnWatcher.this.run);
                hh.postDelayed(OurVpnWatcher.this.run, 300);
            }
        });
    }

    public synchronized void stop() {
        if (thread == null) return;
        if (cb != null && cm != null) {
            try {
                cm.unregisterNetworkCallback(cb);
            } catch (Throwable ignored) {
            }
        }
        cb = null;
        h.removeCallbacksAndMessages(null);
        thread.quitSafely();
        thread = null;
        h = null;
    }
}
