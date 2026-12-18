/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

/**
 * When to ask our VPN app to check its link (VpnWake) and which app to ask — no Android here, so the rule has a plain
 * Java test (android/ci/unit/VpnWakeRuleTest.java).
 */
public final class VpnWakeRule {
    /** Telegram «Connecting…» this long under our VPN = stuck (the same grace as the own route in auto mode). */
    public static final long STUCK_MS = 8_000;
    /** Not more often than this while it stays stuck (the VPN itself takes one «wake» per 20 s from all our apps). */
    public static final long GAP_MS = 30_000;

    public interface Lookup {
        /** Package that owns the content provider with this authority, null — none. */
        String providerPackage(String authority);

        /** SHA-256 of the package's signing certificate, null — not installed or several signers. */
        String cert(String pkg);
    }

    private VpnWakeRule() {
    }

    /** Ask now? Only with our VPN on, Telegram connecting for STUCK_MS, and the last ask GAP_MS ago (0 = never asked). */
    public static boolean due(boolean ourVpn, long connectingSince, long now, long lastWake) {
        if (!ourVpn || connectingSince <= 0 || now - connectingSince < STUCK_MS) {
            return false;
        }
        return lastWake <= 0 || now - lastWake >= GAP_MS;
    }

    /**
     * Authority of the provider to call: the first of our VPN apps ({package, certificate}; Cloud VPN and Vice VPN are one
     * package, the line is inside the APK) whose provider «<package>.ourvpn» lives in that very package signed with our key.
     */
    public static String choose(String[][] vpns, Lookup l) {
        for (String[] app : vpns) {
            final String auth = app[0] + ".ourvpn";
            if (app[0].equals(l.providerPackage(auth)) && app[1].equals(l.cert(app[0]))) {
                return auth;
            }
        }
        return null;
    }
}
