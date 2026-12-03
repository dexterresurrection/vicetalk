// Копия /root/s3client/client/V2rayNG/ourvpn/src/main/java/uk/zjd/ourvpn/Policy.java (docs/OUR_VPN.md) — правьте там.
package uk.zjd.ourvpn;

/**
 * Чистое решение «как этому приложению ходить в сеть» — без Android, проверяется обычными тестами (PolicyTest).
 *
 * Правило владельца (02.12.2026): наш VPN включён — приложение ходит через него и свой обход не включает; наш выключен
 * (прямой адрес) или включён чужой — включает свой обход; включили наш, пока приложение работало, — оно замечает это,
 * выключает свой обход и ходит через VPN. Подробно — docs/OUR_VPN.md в /root/s3client.
 */
public final class Policy {
    private Policy() {}

    /** Как ходить в сеть сейчас. */
    public enum Route {
        /** Сети нет. */
        OFFLINE,
        /** VPN нет, адрес прямой: нужен свой обход. */
        NO_VPN,
        /** Чужой VPN, наш только фильтрует DNS или не подтвердил, что это он: нужен свой обход. */
        OTHER_VPN,
        /** Трафик приложения уже идёт в туннель нашего VPN: свой обход выключить, ходить напрямую. */
        OUR_VPN;

        /** Включать ли свой обход. */
        public boolean useInternal() {
            return this != OUR_VPN;
        }
    }

    /** Туннель нашего VPN везёт весь трафик. */
    public static final String KIND_TUNNEL = "tunnel";
    /** Наш VPN только фильтрует DNS (блокировка рекламы без VPN): трафик идёт напрямую. */
    public static final String KIND_DNS = "dns";

    /** Ответ нашего VPN-приложения (OurVpnProvider). */
    public static final class Answer {
        public final boolean on;
        public final String kind;
        /** Network.getNetworkHandle() сети нашего VPN; 0 — не знает. */
        public final long net;

        public Answer(boolean on, String kind, long net) {
            this.on = on;
            this.kind = kind;
            this.net = net;
        }
    }

    /** Что видит приложение. */
    public static final class Probe {
        /** handle своей сети по умолчанию; null — сети нет. */
        public final Long net;
        /** У неё TRANSPORT_VPN. */
        public final boolean netIsVpn;
        /** Провайдер нашего VPN найден и подписан нашим ключом. */
        public final boolean trusted;
        /** Его ответ; null — не ответил (нет приложения, старое, ошибка). */
        public final Answer answer;

        public Probe(Long net, boolean netIsVpn, boolean trusted, Answer answer) {
            this.net = net;
            this.netIsVpn = netIsVpn;
            this.trusted = trusted;
            this.answer = answer;
        }
    }

    /** Решение и объяснение словами (для журнала и экрана). */
    public static final class Verdict {
        public final Route route;
        public final String why;
        /** Сеть, к которой относится решение (null — нет сети). */
        public final Long net;

        public Verdict(Route route, String why, Long net) {
            this.route = route;
            this.why = why;
            this.net = net;
        }

        public boolean useInternal() {
            return route.useInternal();
        }

        @Override
        public String toString() {
            return route + " (" + why + ")";
        }
    }

    public static Verdict classify(Probe p) {
        if (p.net == null) return new Verdict(Route.OFFLINE, "нет сети", null);
        if (!p.netIsVpn) return new Verdict(Route.NO_VPN, "VPN нет, адрес прямой", p.net);
        if (!p.trusted) return new Verdict(Route.OTHER_VPN, "VPN не наш: нашего VPN-приложения нет или подпись чужая", p.net);
        Answer a = p.answer;
        if (a == null) return new Verdict(Route.OTHER_VPN, "наш VPN не ответил — VPN считаем чужим", p.net);
        if (!a.on) return new Verdict(Route.OTHER_VPN, "наш VPN выключен — VPN чужой", p.net);
        if (!KIND_TUNNEL.equals(a.kind)) return new Verdict(Route.OTHER_VPN, "наш VPN только фильтрует DNS, трафик идёт напрямую", p.net);
        if (a.net == 0 || a.net != p.net) return new Verdict(Route.OTHER_VPN, "сеть этого приложения — не туннель нашего VPN", p.net);
        return new Verdict(Route.OUR_VPN, "через наш VPN", p.net);
    }

    /**
     * Спрашивать ли наш VPN заново. Сеть та же и уже было «через наш VPN» — нет: Android шлёт onCapabilitiesChanged
     * часто (сила сигнала, скорость), а вызов провайдера может поднять процесс VPN-приложения.
     */
    public static boolean needsAsk(Verdict last, Long net, boolean netIsVpn) {
        if (!netIsVpn || net == null) return false;
        return last == null || last.route != Route.OUR_VPN || !net.equals(last.net);
    }

    /** Быстрые перепроверки после смены сети, мс: VPN поднимает сеть раньше, чем отвечает «подключено». */
    public static final long[] QUICK = {800, 2000, 5000, 10000};

    /** Через сколько перепроверить после попытки [attempt] (0 — первая после события); -1 — не нужно. */
    public static long recheckDelay(Verdict v, boolean netIsVpn, int attempt) {
        if (!netIsVpn || v.route == Route.OUR_VPN) return -1;
        return attempt < QUICK.length ? QUICK[attempt] : -1;
    }

    /** Поменялось ли то, что важно приложению. */
    public static boolean changed(Verdict a, Verdict b) {
        return a == null || b == null || a.route != b.route;
    }
}
