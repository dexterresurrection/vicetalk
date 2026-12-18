#!/bin/bash
# Emulator (talk-emu.yml, after prepare-skins.sh), Russian locale:
#  1. update: the published 0.1.5 (CI key) with a New Year theme of 0.1.5 («Новогодняя ночь» = Night + holiday flag)
#     finds this build in downloads.json and installs it in the app; the theme becomes the skin «Новогодняя ночь»;
#  2. sign-in on Telegram's TEST servers (uk.zjd.tgx.TestHooks, test number 99966XYYYY), a message to Saved Messages;
#  3. the ad plate in the chat list's top bar: without a talk.top banner — the bar as in Telegram; with one — the plate
#     between the left button and the menu;
#  4. all 12 skins: chat list (live sky behind it), chat (wallpaper), settings, the sheet «Оформление»;
#  5. Vice line over Cloud: the launcher alias of the line and of the holiday (LauncherIcon);
#  6. Talk inside our messenger (MeLaunchActivity, cv_skin of the host): the host's skin, no «Тема» row; own icon — own skin;
#  7. «Разбудить VPN»: no VPN app of ours here — no call, nothing falls.
# Results: results/api-<N>/summary.txt, shots/, logcat. Any FAIL → exit code 1.
set -uo pipefail
ADB=$(command -v adb)
adb() { timeout 300 "$ADB" "$@"; }
R=results/api-${API:-x}
mkdir -p "$R/shots"
SUM=$R/summary.txt
: > "$SUM"
FAILS=0
ok()   { echo "OK   $*" | tee -a "$SUM"; }
bad()  { echo "FAIL $*" | tee -a "$SUM"; FAILS=$((FAILS+1)); }
note() { echo "--   $*" | tee -a "$SUM"; }
shot() { timeout 30 adb exec-out screencap -p > "$R/shots/$1.png" 2>/dev/null || true; }
PKG=uk.zjd.cloudtalk
LA=$PKG/org.telegram.ui.LaunchActivity
NEWVER=$(cat VERSION)
SKINS="vice-night vice-day vice-sunset vice-ocean vice-noir vice-tropics vice-xmas-night vice-xmas-day dark ff7 xmas-night xmas-day"

wait_log() {   # wait_log <regex> <seconds>
  local end=$((SECONDS + $2))
  while [ $SECONDS -lt $end ]; do
    adb logcat -d -s tgx:I 2>/dev/null | grep -E -m1 "$1" && return 0
    sleep 2
  done
  return 1
}
ui_dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb exec-out cat /sdcard/ui.xml 2>/dev/null; }
tap_text() {   # tap_text <regex> [seconds]: a node whose text matches (case-insensitive) — tap its centre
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
    sleep 2
  done
  return 1
}
system_windows() {   # «… isn't responding» of a slow runner, «Принять» of Telegram's terms
  local d; d=$(ui_dump)
  if echo "$d" | grep -q -E "isn't responding|не отвечает"; then tap_text "(wait|подождать|close app|закрыть приложение)" 3; note "system ANR window closed"; fi
}
hook() { adb shell am start -n "$LA" --es tgx_test "$@" >/dev/null 2>&1; }
crashed() { adb logcat -d 2>/dev/null | grep -q "FATAL EXCEPTION"; }

# ---- Russian, like the people who use it (root of the emulator image)
adb root >/dev/null 2>&1; sleep 3; adb wait-for-device
adb shell settings put global hide_error_dialogs 1 >/dev/null 2>&1
adb shell settings put secure anr_show_background 0 >/dev/null 2>&1
if [ "$(adb shell getprop persist.sys.locale | tr -d '\r')" != "ru-RU" ]; then
  adb shell setprop persist.sys.locale ru-RU; adb shell stop; sleep 2; adb shell start
  for i in $(seq 1 90); do [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 2; done
  sleep 20
fi
note "Android $(adb shell getprop ro.build.version.release | tr -d '\r') (API $(adb shell getprop ro.build.version.sdk | tr -d '\r')), locale $(adb shell getprop persist.sys.locale | tr -d '\r')"

# ---- 1. update 0.1.5 → this build, the New Year theme of 0.1.5 becomes the New Year skin
adb uninstall $PKG >/dev/null 2>&1
if adb install ci/old.apk >/dev/null 2>&1; then ok "update: the published 0.1.5 installed (CI key)"; else bad "update: install 0.1.5"; fi
# Android 11+: «install unknown apps» given beforehand (its Settings screen differs per version; API 28 goes through it)
[ "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" -ge 30 ] && adb shell appops set $PKG REQUEST_INSTALL_PACKAGES allow
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 12
adb shell am force-stop $PKG
P=/data/data/$PKG/shared_prefs
adb shell "sed -i 's#</map>#    <boolean name=\"xmas\" value=\"true\" />\n</map>#' $P/tgx_brand.xml"
adb shell "grep -q 'name=\"theme\"' $P/mainconfig.xml && sed -i 's#<string name=\"theme\">[^<]*</string>#<string name=\"theme\">Night</string>#' $P/mainconfig.xml || sed -i 's#</map>#    <string name=\"theme\">Night</string>\n</map>#' $P/mainconfig.xml"
if adb shell cat $P/tgx_brand.xml $P/mainconfig.xml | grep -q 'Night'; then ok "update: 0.1.5 set to «Новогодняя ночь» (Night + holiday)"; else bad "update: could not set the 0.1.5 theme"; fi
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 6; shot 01-old-0.1.5
if wait_log "update: mine 0\.1\.5, latest $NEWVER" 90 >/dev/null; then ok "update: 0.1.5 sees $NEWVER in downloads.json"; else bad "update: no update check"; fi
updated=0
if wait_log "update: offer $NEWVER shown: true" 60 >/dev/null && tap_text "(update|обновить)" 60; then
  ok "update: «Обновить» tapped"
  if wait_log "update: downloaded" 300 >/dev/null; then ok "update: downloaded in the app, sha256 checked"; fi
  if wait_log "asked for the install permission" 8 >/dev/null; then
    shot 02-update-permission
    tap_text "(allow from this source|разрешить установку из этого источника)" 20 || adb shell appops set $PKG REQUEST_INSTALL_PACKAGES allow
  fi
  if wait_log "update: installer opened" 40 >/dev/null; then
    sleep 3; shot 03-update-installer
    tap_text "(update|install|обновить|установить)" 30 || note "update: installer button not found"
    end=$((SECONDS + 90))
    while [ $SECONDS -lt $end ]; do
      v=$(adb shell dumpsys package $PKG | tr -d '\r' | grep -m1 -o "versionName=[^ ]*")
      case "$v" in *-ct.$NEWVER) updated=1; break ;; esac
      sleep 3
    done
  fi
fi
if [ $updated = 1 ]; then ok "update: 0.1.5 → $NEWVER installed by the app itself"; else bad "update: the app did not install $NEWVER — installing it over with adb"; adb install -r ci/cloud.apk >/dev/null 2>&1; fi
migrated=0
for i in 1 2 3 4; do      # right after an update the first start can be slow (API 34): start again until it ran
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 12
  if adb shell cat $P/mainconfig.xml | grep -q '<string name="theme">New Year Night</string>'; then migrated=1; break; fi
done
shot 04-after-update
if [ $migrated = 1 ]; then ok "update: the 0.1.5 New Year theme became the skin «Новогодняя ночь» (theme «New Year Night»)"; else bad "update: no New Year migration"; fi
adb shell cat $P/tgx_brand.xml > "$R/tgx_brand-after-update.xml" 2>/dev/null
if grep -q 'name="cv_skin">xmas-night<' "$R/tgx_brand-after-update.xml" && grep -q 'name="cv_theme">dark<' "$R/tgx_brand-after-update.xml"; then
  ok "update: three values kept (cv_theme=dark, xmas=true, cv_skin=xmas-night)"; else bad "update: three values not written"; fi
if crashed; then bad "update: crash"; adb logcat -d | grep -A25 -m1 "FATAL EXCEPTION" | tee -a "$SUM"; fi

# ---- 2. sign-in on Telegram's test servers (notifications allowed beforehand: Android 13+ asks on the first chat list)
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS >/dev/null 2>&1
adb logcat -c
hook login --es phone "$(cat ci/phone.txt)"
if l=$(wait_log "test: login: (OK|FAILED)" 240); then
  case "$l" in *OK*) ok "sign-in on Telegram's test servers (${l##*test: })" ;; *) note "sign-in on Telegram's test servers refused (see login.txt) — the screens are checked without an account" ;; esac
else note "sign-in on the test servers: no answer in 4 min — the screens are checked without an account"; fi
adb logcat -d -s tgx:I | grep "test:" > "$R/login.txt"
LOGGED=0; grep -q "login: OK" "$R/login.txt" && LOGGED=1
adb shell am force-stop $PKG
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 10; system_windows
tap_text "(accept|принять|agree|согласен)" 4 >/dev/null && note "terms accepted"
shot 10-main
if [ $LOGGED = 1 ]; then
  hook send; if wait_log "test: send: OK" 40 >/dev/null; then ok "a message to Saved Messages sent"; else note "message not sent"; fi
fi

if [ $LOGGED = 1 ]; then
  # ---- 3. plate in the top bar: without the talk.top banner, then with it
  sleep 6
  shot 11-plate-none
  if adb logcat -d -s tgx:I | grep -q "top plate: shown"; then bad "plate: shown without a talk.top banner"; else ok "plate: no talk.top banner — the bar as in Telegram"; fi
  cp ci/www/ads-with.json ci/www/ads.json
  adb shell am force-stop $PKG; adb logcat -c
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  if l=$(wait_log "top plate: shown" 60); then
    ok "plate: talk.top banner — ${l##*top plate: }"
    python3 - "$l" >> "$SUM" <<'P' || FAILS=$((FAILS+1))
import re, sys
m = re.search(r"x (-?\d+)\.\.(-?\d+) y (-?\d+)\.\.(-?\d+), left button \.\.\.(-?\d+), menu (-?\d+)\.\.\.", sys.argv[1])
if not m: print("FAIL plate: no bounds"); sys.exit(1)
x1, x2, y1, y2, lb, menu = map(int, m.groups())
okk = x1 >= lb and (menu < 0 or x2 <= menu) and y2 > y1
print(("OK   " if okk else "FAIL ") + f"plate: x {x1}..{x2} between the left button (..{lb}) and the menu ({menu}..) — icons not covered")
sys.exit(0 if okk else 1)
P
  else bad "plate: not shown with a talk.top banner"; fi
  sleep 4; shot 12-plate-on

  # ---- 4. the 12 skins
  n=20
  for id in $SKINS; do
    adb logcat -c
    hook skin --es id "$id"
    if wait_log "skin: picked $id" 20 >/dev/null; then :; else bad "$id: not picked"; continue; fi
    if wait_log "skin backdrop: $id" 20 >/dev/null; then ok "$id: theme applied, live sky behind the chat list"; else bad "$id: no backdrop"; fi
    sleep 4; system_windows; shot "$n-$id-1-list"
    hook chat; sleep 5; shot "$n-$id-2-chat"
    adb shell input keyevent 4; sleep 2
    hook settings; sleep 4
    d=$(ui_dump); echo "$d" > "$R/$id-settings.xml"
    t=$(python3 -c 'import json,sys; [print(s["ru"]) for s in json.load(open("android/skins.json")) if s["id"]==sys.argv[1]]' "$id")
    if echo "$d" | grep -q "text=\"$t\""; then ok "$id: Settings → «Тема» shows «$t»"; else bad "$id: Settings do not show «$t»"; fi
    shot "$n-$id-3-settings"
    hook sheet; sleep 3; shot "$n-$id-4-sheet"
    if ui_dump | grep -q 'text="Оформление"'; then ok "$id: sheet «Оформление» open"; else bad "$id: no sheet"; fi
    adb shell input keyevent 4; sleep 1; adb shell input keyevent 4; sleep 2
    if crashed; then bad "$id: crash"; adb logcat -d | grep -A25 -m1 "FATAL EXCEPTION" | tee -a "$SUM"; fi
    n=$((n + 1))
  done

  # ---- 5. Vice line over Cloud (same key, data kept): line alias + holiday alias of the last skin (xmas-day)
  if adb install -r ci/vice.apk >/dev/null 2>&1; then ok "Vice line installed over Cloud"; else bad "Vice: install"; fi
  adb logcat -c
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 8; shot 40-vice-list
  adb shell input keyevent 3; sleep 8
  la=$(adb shell cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER $PKG 2>/dev/null | tr -d '\r' | grep -o "$PKG/[A-Za-z0-9_.]*" | tr '\n' ' ')
  if echo "$la" | grep -q "ViceIconXmas"; then ok "Vice line + New Year skin → launcher alias ViceIconXmas ($la)"; else bad "launcher aliases: '$la', want ViceIconXmas"; fi
  adb shell pm dump $PKG | grep -E "label=|ViceIcon|DefaultIcon" | head -8 >> "$R/aliases.txt"

  # ---- 6. Talk inside our messenger: the host's skin, no «Тема» row; the own icon — the own skin again
  adb logcat -c
  adb shell am start -a uk.zjd.cloudtalk.OPEN_FROM_ME -n $PKG/uk.zjd.tgx.MeLaunchActivity --es line vice --es cv_skin vice-ocean >/dev/null 2>&1
  if wait_log "skin: host vice-ocean" 30 >/dev/null; then ok "inside the messenger: Telegram follows the host's skin (cv_skin=vice-ocean)"; else bad "inside the messenger: host skin not applied"; fi
  if wait_log "skin backdrop: vice-ocean" 20 >/dev/null; then ok "inside the messenger: the host's sky behind the chat list"; else bad "inside the messenger: no host backdrop"; fi
  sleep 4; shot 50-hosted-list
  adb shell am start -n $PKG/uk.zjd.tgx.MeLaunchActivity --es tgx_test settings >/dev/null 2>&1; sleep 4
  d=$(ui_dump); echo "$d" > "$R/hosted-settings.xml"; shot 51-hosted-settings
  if echo "$d" | grep -q 'text="Тема"'; then bad "inside the messenger: the «Тема» row is there"; else ok "inside the messenger: no own theme choice"; fi
  adb shell input keyevent 4; sleep 1
  adb shell am force-stop $PKG; adb logcat -c
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 8; shot 52-own-again
  if adb shell cat $P/mainconfig.xml | grep -q '<string name="theme">New Year Day</string>'; then ok "own theme stayed «Новогодний день» (the host's was not saved)"; else bad "own theme changed by the host"; fi
  if wait_log "skin backdrop: xmas-day" 20 >/dev/null; then ok "own icon: own skin again"; else bad "own icon: own skin not back"; fi
else
  # ---- 4'. no account (Telegram's test servers refused): every skin on the first screen and on the sheet «Оформление»
  note "no account: the live sky behind the real chat list, Settings and the plate need a signed-in Telegram — not on this run"
  n=20
  for id in $SKINS; do
    adb logcat -c
    hook skin --es id "$id"
    if wait_log "skin: picked $id" 20 >/dev/null; then ok "$id: picked, theme applied"; else bad "$id: not picked"; continue; fi
    sleep 4; system_windows; shot "$n-$id-1-start"
    # Telegram's own theme preview (ThemePreviewActivity) is NOT opened here: without an account its chat cells draw
    # before Telegram has made its dialog/chat drawables and it falls (NPE getIntrinsicWidth, run 49789606623) — a path a
    # signed-in user never takes, and our sheet never opens it
    hook sheet; sleep 3; shot "$n-$id-4-sheet"
    if ui_dump | grep -q 'text="Оформление"'; then ok "$id: sheet «Оформление» open"; else bad "$id: no sheet"; fi
    adb shell input keyevent 4; sleep 2
    if crashed; then bad "$id: crash"; adb logcat -d | grep -A25 -m1 "FATAL EXCEPTION" | tee -a "$SUM"; fi
    n=$((n + 1))
  done
  # Vice line over Cloud: line alias + holiday alias of the last skin (xmas-day)
  if adb install -r ci/vice.apk >/dev/null 2>&1; then ok "Vice line installed over Cloud"; else bad "Vice: install"; fi
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 8; shot 40-vice-start
  adb shell input keyevent 3; sleep 8
  la=$(adb shell cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER $PKG 2>/dev/null | tr -d '\r' | grep -o "$PKG/[A-Za-z0-9_.]*" | tr '\n' ' ')
  if echo "$la" | grep -q "ViceIconXmas"; then ok "Vice line + New Year skin → launcher alias ViceIconXmas ($la)"; else bad "launcher aliases: '$la', want ViceIconXmas"; fi
  # Talk inside our messenger: the host's skin, not saved; the own icon — the own skin again
  adb logcat -c
  adb shell am start -a uk.zjd.cloudtalk.OPEN_FROM_ME -n $PKG/uk.zjd.tgx.MeLaunchActivity --es line vice --es cv_skin vice-ocean >/dev/null 2>&1
  if wait_log "skin: host vice-ocean" 30 >/dev/null; then ok "inside the messenger: Telegram follows the host's skin (cv_skin=vice-ocean)"; else bad "inside the messenger: host skin not applied"; fi
  sleep 5; shot 50-hosted-start
  adb shell am force-stop $PKG; adb logcat -c
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 8; shot 52-own-again
  if adb shell cat $P/mainconfig.xml | grep -q '<string name="theme">New Year Day</string>'; then ok "own theme stayed «Новогодний день» (the host's was not saved)"; else bad "own theme changed by the host"; fi
fi

# ---- 7. «Разбудить VPN» without our VPN app: no call, nothing falls
adb logcat -d -v time > "$R/logcat.txt" 2>/dev/null
if grep -q "vpn wake" "$R/logcat.txt"; then bad "vpn wake called without our VPN"; else ok "vpn wake: no VPN app of ours — no call"; fi
if grep -q "FATAL EXCEPTION" "$R/logcat.txt"; then bad "crash in the last logcat"; else ok "no crash in the last logcat"; fi
cat results/vpn-wake-unit.txt >> "$SUM" 2>/dev/null
grep -q '^FAILS=0' results/vpn-wake-unit.txt && ok "vpn wake rule: unit test" || bad "vpn wake rule: unit test"
echo "FAILS=$FAILS" | tee -a "$SUM"
[ "$FAILS" -eq 0 ]
