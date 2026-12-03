// Копия /root/s3client/client/V2rayNG/ourvpn/src/main/java/uk/zjd/ourvpn/Engine.java (docs/OUR_VPN.md) — правьте там.
package uk.zjd.ourvpn;

/**
 * Логика наблюдателя без Android (OurVpnWatcher даёт ей сеть, вызов провайдера и таймер): когда спрашивать наш VPN,
 * когда перепроверить, когда сообщить приложению. Все вызовы — с одного потока.
 */
public final class Engine {
    /** Что Engine берёт снаружи. */
    public interface Env {
        /** handle своей сети по умолчанию; null — сети нет. */
        Long net();

        boolean netIsVpn();

        /** Спросить наш VPN (вызов провайдера с проверкой подписи). */
        Asked ask();

        /** Перепроверить через delayMs (прежний отложенный вызов снимается). */
        void schedule(long delayMs);

        /** Решение поменялось. */
        void deliver(Policy.Verdict v);
    }

    /** Ответ провайдера и проверка его подписи. */
    public static final class Asked {
        public final boolean trusted;
        public final Policy.Answer answer;

        public Asked(boolean trusted, Policy.Answer answer) {
            this.trusted = trusted;
            this.answer = answer;
        }
    }

    private final Env env;
    private Policy.Verdict last;
    private int attempt;
    /** Сколько раз спросили провайдер (для тестов и журнала). */
    public int asks;

    public Engine(Env env) {
        this.env = env;
    }

    public Policy.Verdict last() {
        return last;
    }

    /** Событие сети: следующая проверка — первая в новой серии быстрых перепроверок. */
    public void poke() {
        attempt = 0;
    }

    /** Проверить сейчас. */
    public Policy.Verdict evaluate() {
        Long net = env.net();
        boolean vpn = net != null && env.netIsVpn();
        Policy.Verdict v;
        if (vpn && !Policy.needsAsk(last, net, true)) {
            v = last; // та же сеть, уже подтверждено «через наш VPN»
        } else if (!vpn) {
            v = Policy.classify(new Policy.Probe(net, false, false, null));
        } else {
            Asked a = env.ask();
            asks++;
            v = Policy.classify(new Policy.Probe(net, true, a != null && a.trusted, a == null ? null : a.answer));
        }
        boolean changed = Policy.changed(last, v);
        last = v;
        long d = Policy.recheckDelay(v, vpn, attempt);
        attempt++;
        if (d >= 0) env.schedule(d);
        if (changed) env.deliver(v);
        return v;
    }
}
