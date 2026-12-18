// Plain Java test of uk.zjd.tgx.VpnWakeRule («Разбудить VPN»), no Android needed:
//   javac -d out android/overlay/TMessagesProj/src/main/java/uk/zjd/tgx/VpnWakeRule.java android/ci/unit/VpnWakeRuleTest.java
//   java -cp out VpnWakeRuleTest
import java.util.HashMap;
import java.util.Map;

import uk.zjd.tgx.VpnWakeRule;

public class VpnWakeRuleTest {
    static int fails;

    static void check(boolean ok, String what) {
        System.out.println((ok ? "OK   " : "FAIL ") + what);
        if (!ok) fails++;
    }

    static VpnWakeRule.Lookup lookup(Map<String, String> providers, Map<String, String> certs) {
        return new VpnWakeRule.Lookup() {
            public String providerPackage(String a) { return providers.get(a); }
            public String cert(String p) { return certs.get(p); }
        };
    }

    public static void main(String[] a) {
        final long t0 = 1_000_000;
        // when
        check(!VpnWakeRule.due(false, t0, t0 + 60_000, 0), "no wake without our VPN (any VPN of others, or none)");
        check(!VpnWakeRule.due(true, 0, t0, 0), "no wake while Telegram is connected");
        check(!VpnWakeRule.due(true, t0, t0 + 7_999, 0), "no wake before 8 s of «Connecting…»");
        check(VpnWakeRule.due(true, t0, t0 + 8_000, 0), "wake after 8 s of «Connecting…» under our VPN");
        check(!VpnWakeRule.due(true, t0, t0 + 20_000, t0 + 8_000), "not again 12 s later");
        check(!VpnWakeRule.due(true, t0, t0 + 37_999, t0 + 8_000), "not again before 30 s");
        check(VpnWakeRule.due(true, t0, t0 + 38_000, t0 + 8_000), "again 30 s later if still stuck");
        int n = 0;
        long last = 0;
        for (long now = t0; now <= t0 + 10 * 60_000; now += 2_000) {      // 10 min stuck, tick every 2 s
            if (VpnWakeRule.due(true, t0, now, last)) { n++; last = now; }
        }
        check(n == 20, "10 minutes stuck → 20 wakes (one per 30 s), got " + n);
        // which app
        final String[][] vpns = {{"uk.zjd.cloudvpn", "908609876adf946eeb4da928052dd2d60dde28945a24d377d958dcd947d1628d"}};
        final Map<String, String> prov = new HashMap<>(), certs = new HashMap<>();
        check(VpnWakeRule.choose(vpns, lookup(prov, certs)) == null, "no VPN app installed → nobody to ask");
        prov.put("uk.zjd.cloudvpn.ourvpn", "uk.zjd.cloudvpn");
        certs.put("uk.zjd.cloudvpn", "0000");
        check(VpnWakeRule.choose(vpns, lookup(prov, certs)) == null, "our package name with another key → not asked");
        certs.put("uk.zjd.cloudvpn", vpns[0][1]);
        check("uk.zjd.cloudvpn.ourvpn".equals(VpnWakeRule.choose(vpns, lookup(prov, certs))), "our VPN (both lines, one package) → content://uk.zjd.cloudvpn.ourvpn");
        prov.put("uk.zjd.cloudvpn.ourvpn", "com.evil.app");
        check(VpnWakeRule.choose(vpns, lookup(prov, certs)) == null, "the authority taken by another package → not asked");
        System.out.println("FAILS=" + fails);
        System.exit(fails == 0 ? 0 : 1);
    }
}
