#!/bin/bash
# In the emulator, after prepare-autopick.sh: the server auto-pick from the sign-in to the sign-out. LINE=cloud|vice.
# Result: results/api-<N>/summary.txt, screenshots, the log of the app. Any FAIL → exit code 1.
# no pipefail here: «adb … | grep -q» closes the pipe at the first match, and a found line would then count as not found
set -u
ADB=$(command -v adb)
adb() { timeout 300 "$ADB" "$@"; }
LINE=${LINE:-vice}
R=results/api-${API:-x}-$LINE
mkdir -p "$R"
SUM=$R/summary.txt
cp results/host.txt "$SUM" 2>/dev/null || : > "$SUM"
FAILS=$(grep -c '^FAIL' "$SUM" || true)
ok()   { echo "OK   $*" | tee -a "$SUM"; }
bad()  { echo "FAIL $*" | tee -a "$SUM"; FAILS=$((FAILS+1)); }
note() { echo "--   $*" | tee -a "$SUM"; }
shot() { timeout 30 adb exec-out screencap -p > "$R/$1.png" 2>/dev/null || true; }
PKG=uk.zjd.cloudtalk
LA=$PKG/org.telegram.ui.LaunchActivity
D=/data/data/$PKG/files/tgx
CABLOG=results/cabinet.log; PORT=8081
[ "$LINE" = vice ] && { CABLOG=results/cabinet-vice.log; PORT=8082; }
hook() { adb shell am start -n "$LA" --es tgx_test "$@" >/dev/null 2>&1; }
save_log() { adb logcat -d -v time -s tgx:I >> "$R/tgx.txt" 2>/dev/null; }
mark() { save_log; adb logcat -c; }   # from here on only new lines count
wait_log() {   # wait_log <regex> <seconds>: the line
  local end=$((SECONDS + $2))
  while [ $SECONDS -lt $end ]; do
    adb logcat -d -s tgx:I 2>/dev/null | tr -d '\r' | grep -E -m1 "$1" && return 0
    sleep 2
  done
  return 1
}
picked() { sed -E 's/.*ready, auto (.*), [0-9]+ ms.*/\1/' <<<"$1"; }
ui_dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb exec-out cat /sdcard/ui.xml 2>/dev/null; }
wait_ui() { local end=$((SECONDS + $2)); while [ $SECONDS -lt $end ]; do ui_dump | grep -qE "$1" && return 0; sleep 2; done; return 1; }
tap_text() {   # tap_text <regex> [seconds]: a node whose text matches (case-insensitive)
  local end=$((SECONDS + ${2:-20})) xy
  while [ $SECONDS -lt $end ]; do
    xy=$(ui_dump | python3 -c '
import re, sys
x, want = sys.stdin.read(), re.compile(sys.argv[1], re.I)
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    t = re.search(r" text=\"([^\"]*)\"", n); b = re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", n)
    if t and b and want.fullmatch(t.group(1).strip()):
        x1, y1, x2, y2 = map(int, b.groups()); print((x1 + x2) // 2, (y1 + y2) // 2); break
' "$1")
    if [ -n "$xy" ]; then adb shell input tap $xy; return 0; fi
    tap_wait
    sleep 2
  done
  return 1
}
tap_wait() { ui_dump | grep -q "isn't responding" && adb shell input keyevent 4; true; }
start_app() { adb shell am force-stop $PKG; mark; adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }
helper_runs() { adb shell ps -A 2>/dev/null | grep -q libtalknet; }
helper_gone() {   # not the same as «not seen»: the list of processes has to be there and be whole
  local l; l=$(adb shell ps -A 2>/dev/null | tr -d '\r')
  grep -q "$PKG" <<<"$l" && grep -q adbd <<<"$l" && ! grep -q libtalknet <<<"$l"
}
# a server goes down for good: connections of the app are reset, new ones are refused
down() { for p in "$@"; do sudo iptables -I INPUT -p tcp --dport "$p" -j REJECT --reject-with tcp-reset; done; }
up() { for p in "$@"; do while sudo iptables -D INPUT -p tcp --dport "$p" -j REJECT --reject-with tcp-reset 2>/dev/null; do :; done; done; }
port_of() { case "$1" in *Berlin*) echo 7443 ;; *Oslo*) echo 7444 ;; *Lisbon*) echo 7463 ;; *Vienna*) echo 7461 ;; *Prague*) echo 7462 ;; *Madrid*) echo 7464 ;; *) echo 0 ;; esac; }
tg_through() { sudo grep -cE '(149\.154\.|91\.108\.)[0-9.]+:(443|80|5222)' "/opt/xr/$1/access.log" 2>/dev/null || true; }
connected() {   # connected <seconds>: Telegram says so itself, twice in a row
  local end=$((SECONDS + $1)) n=0 l
  while [ $SECONDS -lt $end ]; do
    hook state; sleep 3
    l=$(adb logcat -d -s tgx:I 2>/dev/null | tr -d '\r' | grep -o "telegram state now [0-9]*" | tail -1)
    if [ "$l" = "telegram state now 3" ]; then n=$((n+1)); [ $n -ge 2 ] && return 0; else n=0; fi
  done
  return 1
}

adb root >/dev/null 2>&1; sleep 3; adb wait-for-device
adb shell settings put global hide_error_dialogs 1 >/dev/null 2>&1
adb shell settings put secure anr_show_background 0 >/dev/null 2>&1
note "Android $(adb shell getprop ro.build.version.release | tr -d '\r') (API $(adb shell getprop ro.build.version.sdk | tr -d '\r')), $LINE"
adb uninstall $PKG >/dev/null 2>&1
if adb install "ci/pick-$LINE.apk" >/dev/null 2>&1; then ok "installed"; else bad "install"; exit 1; fi
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS >/dev/null 2>&1

# ---- 1. before the sign-in there is nothing to pick from: the sign-in is offered
start_app
if wait_log "offer: sign in for the bypass" 90 >/dev/null; then ok "1. Telegram blocked, not signed in: the sign-in is offered"; else bad "1. no offer of the sign-in"; fi
if helper_gone; then ok "1. the helper does not run without an account"; else bad "1. the helper runs without an account"; fi

# ---- 2. the sign-in: the catalogue arrives and a server is picked
tap_text "(sign in|войти)" 20 || tap_text "(always connected|всегда на связи)" 20
[ "$LINE" = vice ] && tap_text "vice vpn" 10
if tap_text "google" 30; then sleep 4; adb shell input keyevent 4; else bad "2. no button «Google»"; shot 2-ways; fi
code=''
for i in 1 2 3 4 5 6 7 8; do
  code=$(ui_dump | grep -oE "[0-9A-F]{4}-[0-9A-F]{4}" | head -1); [ -n "$code" ] && break; sleep 2
done
[ -n "$code" ] || { bad "2. no sign-in code on screen"; shot 2-code; }
curl -s -o /dev/null -X POST -H 'Authorization: Bearer donor' -d "{\"user_code\":\"$code\"}" "http://127.0.0.1:$PORT/api/cabinet/auth/device/approve"
if wait_log "sign-in: done" 40 >/dev/null; then ok "2. signed in"; else bad "2. sign-in"; fi
if wait_log "catalogue: saved" 40 >/dev/null; then ok "2. the catalogue is downloaded after the sign-in"; else bad "2. no catalogue"; fi
if grep -q "companion-sub ok brand=$LINE" "$CABLOG"; then ok "2. asked with the headers of the line"; else bad "2. the request for the catalogue"; fi
cur=''
if l=$(wait_log "auto-pick: ready, auto" 120); then cur=$(picked "$l"); ok "2. picked: ${l##*ready, }"; else bad "2. nothing was picked"; fi
case "$cur" in "CI Berlin"|"CI Oslo"|"CI Lisbon") ok "2. it is one of the good servers" ;; *) bad "2. picked «$cur»" ;; esac
if wait_log "telegram state 3 \(bypass\)" 60 >/dev/null; then ok "2. Telegram connected through the picked server"; else bad "2. Telegram did not connect"; fi
if helper_runs && ! adb shell ps -A | grep -q libxray; then ok "2. the helper runs, no xray core"; else bad "2. processes"; fi
sleep 5
if [ "$(tg_through "$(tr 'A-Z' 'a-z' <<<"${cur#CI }")")" -gt 0 ]; then ok "2. its log has connections to Telegram"; else bad "2. no connections to Telegram in its log"; fi
if ui_dump | grep -q "$cur"; then ok "2. the server is on the screen «Always connected»"; else note "2. the server is not on screen"; fi
shot 2-picked

# ---- 3. «Change the server»: the other good one
mark
if tap_text "(change the server|сменить сервер)" 8; then ok "3. the button «Change the server»"; else bad "3. no button «Change the server»"; hook server; fi
if l=$(wait_log "auto-pick: (ready, auto|no other server)" 120); then new=$(picked "$l"); else new=''; fi
if [ -n "$new" ] && [ "$new" != "$cur" ] && [ "$(port_of "$new")" != 0 ]; then ok "3. changed: $cur → $new"; cur=$new; else bad "3. the server was not changed: ${l:-no answer}"; fi
sleep 5
if connected 30; then ok "3. Telegram stays connected"; else bad "3. Telegram is not connected after the change"; fi
shot 3-changed

# ---- 4. the server dies: Telegram gets stuck, the server is changed by itself
mark; t0=$SECONDS
down "$(port_of "$cur")"
if l=$(wait_log "auto-pick: ready, auto" 150); then new=$(picked "$l"); else new=''; fi
if [ -n "$new" ] && [ "$new" != "$cur" ]; then ok "4. the dead server was replaced by itself in $((SECONDS - t0)) s: $cur → $new"; old=$cur; cur=$new; else bad "4. the dead server was not replaced: «$new»"; old=$cur; fi
if connected 60; then ok "4. Telegram connected again"; else bad "4. Telegram did not connect again"; fi
up "$(port_of "$old")"

# ---- 5. all servers of the catalogue die: the servers of the subscription
mark; t0=$SECONDS
down 7443 7444 7463
if wait_log "auto-pick: ready, fallback" 150 >/dev/null; then ok "5. all servers dead: the servers of the subscription in $((SECONDS - t0)) s"; else bad "5. no fallback"; fi
sleep 8
if connected 60; then ok "5. Telegram works through them"; else bad "5. Telegram does not work through the fallback"; fi
if [ "$(tg_through own)" -gt 0 ]; then ok "5. their log has connections to Telegram"; else bad "5. no connections in the log of the fallback"; fi
shot 5-fallback
# ---- and everything is dead: it says so, then recovers by itself
mark; down 7447 7446
adb shell am force-stop $PKG; sleep 1; adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
if l=$(wait_log "auto-pick: failed" 180); then ok "5. nothing answers: ${l##*auto-pick: }"; else bad "5. no «failed» when everything is dead"; fi
up 7443 7444 7446 7447 7461 7462 7463 7464
if l=$(wait_log "auto-pick: ready, auto" 150); then ok "5. the servers are back: ${l##*auto-pick: }"; else bad "5. no recovery"; fi

# ---- 6. another network: picked again without closing the port
sleep 5; mark
adb shell svc wifi disable
if wait_log "auto-pick: the network changed \(cellular\)" 40 >/dev/null; then ok "6. Wi-Fi off: the change of the network is noticed"; else bad "6. the change of the network"; fi
if l=$(wait_log "auto-pick: ready, auto" 120); then ok "6. on the mobile network: ${l##*auto-pick: }"; else bad "6. nothing picked on the mobile network"; fi
if connected 60; then ok "6. Telegram works on it"; else bad "6. Telegram does not work on it"; fi
adb shell svc wifi enable; sleep 12

# ---- 7. our VPN is on: no bypass of our own; off — back
mark; hook ourvpn --es state on
if wait_log "disable: our VPN is on" 15 >/dev/null; then ok "7. our VPN on: the bypass is off"; else bad "7. our VPN on"; fi
sleep 4
if helper_gone; then ok "7. the helper is stopped"; else bad "7. the helper still runs under our VPN"; fi
# meanwhile somebody takes our port silently (UDP only: nobody answers there): another one is chosen
port=$(adb shell cat /data/data/$PKG/shared_prefs/tgx_bypass.xml | tr -d '\r' | sed -n 's/.*name="port" value="\([0-9]*\)".*/\1/p')
adb push ci/holdport /data/local/tmp/holdport >/dev/null 2>&1; adb shell chmod 755 /data/local/tmp/holdport
("$ADB" shell "/data/local/tmp/holdport $port 120; echo exit \$?" > "$R/holdport.txt" 2>&1 &)
held=''; for i in 1 2 3 4 5; do sleep 1; adb shell cat /proc/net/udp | grep -qi "0100007F:$(printf %04X "$port") " && { held=1; break; }; done
if [ -n "$held" ]; then ok "7. (the port $port is held by another program)"; else
  bad "7. the check could not take the port $port"
  { adb shell "ls -lZ /data/local/tmp/; ps -A | grep holdport; id; uname -a; cat /proc/net/udp"; } >> "$R/holdport.txt" 2>&1
fi
mark; hook ourvpn --es state off
if wait_log "enable: our VPN is off" 15 >/dev/null && l=$(wait_log "auto-pick: ready, auto" 120); then ok "7. our VPN off: ${l##*auto-pick: }"; else bad "7. no bypass after our VPN"; fi
if adb logcat -d -s tgx:I | grep -q "the port $port is taken"; then ok "7. the port $port was taken: another one"; else bad "7. the taken port $port was not noticed"; fi
if connected 60; then ok "7. Telegram works on the new port"; else bad "7. Telegram does not work after our VPN"; fi

# ---- 8. a catalogue without suitable servers (only RU): the servers of the subscription
adb shell am force-stop $PKG
cp ci/catalog-empty.json ci/catalog.json
adb shell rm -f $D/catalog.json $D/pick.json
start_app
if wait_log "auto-pick: ready, fallback" 60 >/dev/null; then ok "8. nothing suitable in the catalogue: the servers of the subscription"; else bad "8. no fallback with an empty catalogue"; fi
if adb logcat -d -s tgx:I | grep -q "auto-pick: ready, auto"; then bad "8. a server in RU was picked"; else ok "8. the server in RU was not picked"; fi
cp ci/catalog-full.json ci/catalog.json

# ---- 9. the sign-out: nothing of the account stays
mark; hook signout
wait_log "test: signed out" 15 >/dev/null || bad "9. sign-out"
sleep 5
left=$(adb shell ls $D 2>/dev/null | tr -d '\r' | grep -E 'catalog|pick|profiles' | tr '\n' ' ')
if [ -z "$left" ]; then ok "9. signed out: no catalogue, no memory of the pick, no servers"; else bad "9. left after the sign-out: $left"; fi
if helper_gone; then ok "9. the helper is stopped"; else bad "9. the helper still runs"; fi

save_log
adb logcat -d -v time > "$R/logcat.txt" 2>/dev/null
if grep -q "FATAL EXCEPTION" "$R/logcat.txt"; then bad "crash"; grep -A25 -m1 "FATAL EXCEPTION" "$R/logcat.txt" | tee -a "$SUM"; fi
if grep -E "vless://|10\.0\.2\.2:74|cvx1:|[ar]-[0-9a-f]{16}" "$R/tgx.txt" | head -3 | grep .; then bad "log: a link, an address, the catalogue or a token"; else ok "log: no links, addresses or tokens"; fi
sudo tail -n 3 /opt/xr/*/access.log > "$R/servers.txt" 2>/dev/null
echo "FAILS=$FAILS" | tee -a "$SUM"
[ "$FAILS" -eq 0 ]
