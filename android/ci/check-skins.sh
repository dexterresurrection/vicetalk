#!/bin/bash
# Emulator (talk-emu.yml, after prepare-skins.sh), Russian locale:
#  1. update: the published 0.1.6 (CI key) with the skin «Новогодняя ночь» finds this build in downloads.json and installs
#     it in the app; the skin stays;
#  1'. the sign-in to our account (owner 22.12.2026): five buttons — Telegram, Google, Discord, GitHub, «Почта» —, Telegram
#     leads to the bot, the others to the cabinet page with «via»; Cloud and Vice (fake cabinets, no real sign-in);
#     the icon of the first screen after a change of the skin (0.1.6 showed an empty circle until a restart);
#  SHORT=1 (API 34, a slow emulator) — only these;
#  2. sign-in on Telegram's TEST servers (uk.zjd.tgx.TestHooks, test number 99966XYYYY), a message to Saved Messages;
#  3. the ad plate in the chat list's top bar: without a talk.top banner — the bar as in Telegram; with one — the plate
#     between the left button and the menu;
#  4. all 12 skins: chat list (live sky behind it), chat (wallpaper), settings, the sheet «Оформление»;
#  5. Vice line over Cloud: the launcher alias of the line and of the holiday (LauncherIcon);
#  6. Talk inside our messenger (MeLaunchActivity, cv_skin of the host): the host's skin, no «Тема» row; own icon — own skin;
#  7. «Разбудить VPN»: no VPN app of ours here — no call, nothing falls.
# Results: results/api-<N>/summary.txt, shots/, logcat. Any FAIL → exit code 1.
# no pipefail here: «adb … | grep -q / -m1» closes the pipe at the first match, and a found line would then count as not found
# (a false «host skin not applied» 24.12.2026; a crash or a code in the log could be missed the same way)
set -u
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

# ---- 1. update 0.1.6 → this build, the skin stays
adb uninstall $PKG >/dev/null 2>&1
if adb install ci/old.apk >/dev/null 2>&1; then ok "update: the published 0.1.6 installed (CI key)"; else bad "update: install 0.1.6"; fi
# Android 11+: «install unknown apps» given beforehand (its Settings screen differs per version; API 28 goes through it)
[ "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" -ge 30 ] && adb shell appops set $PKG REQUEST_INSTALL_PACKAGES allow
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS >/dev/null 2>&1
P=/data/data/$PKG/shared_prefs
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 12
hook skin --es id xmas-night
if wait_log "skin: picked xmas-night" 30 >/dev/null; then ok "update: 0.1.6 set to «Новогодняя ночь»"; else bad "update: could not set the skin in 0.1.6"; fi
sleep 3; adb shell am force-stop $PKG
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 6; shot 01-old-0.1.6
if wait_log "update: mine 0\.1\.6, latest $NEWVER" 90 >/dev/null; then ok "update: 0.1.6 sees $NEWVER in downloads.json"; else bad "update: no update check"; fi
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
if [ $updated = 1 ]; then ok "update: 0.1.6 → $NEWVER installed by the app itself"; else bad "update: the app did not install $NEWVER — installing it over with adb"; adb install -r ci/cloud.apk >/dev/null 2>&1; fi
for i in 1 2 3; do      # right after an update the first start can be slow (API 34)
  adb shell am force-stop $PKG; adb logcat -c
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 12
  adb shell pidof $PKG >/dev/null 2>&1 && break
done
system_windows; shot 04-after-update
if adb shell cat $P/mainconfig.xml | grep -q '<string name="theme">New Year Night</string>'; then ok "update: the skin «Новогодняя ночь» stayed"; else bad "update: the skin of 0.1.6 is lost"; fi
if crashed; then bad "update: crash"; adb logcat -d | grep -A25 -m1 "FATAL EXCEPTION" | tee -a "$SUM"; fi

# ---- 1'. the icon of the first screen after a change of the skin (no restart): not the empty white dial of 0.1.6
icon_check() {   # icon_check <shot> <what>
  python3 - "$R/shots/$1.png" <<'P'
import sys
from PIL import Image
try:
    im = Image.open(sys.argv[1]).convert('RGB')
except Exception as e:
    print('no picture', e); sys.exit(2)
w, h = im.size
# the middle of the icon: the circle is ~1/3 of the width, its centre at ~28.5 % of the height (shots of 0.1.6)
s = int(w * .09); cx, cy = w // 2, int(h * .285)
px = list(im.crop((cx - s, cy - s, cx + s, cy + s)).getdata())
white = sum(1 for p in px if min(p) >= 250) / len(px)
print(f'{white:.2f}')
sys.exit(1 if white > .6 else 0)
P
}
tap_text "(done|готово)" 4 >/dev/null 2>&1     # the system's «app installed» window may still be over the app
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 6
for id in vice-night dark xmas-night; do
  adb logcat -c; hook skin --es id "$id"
  wait_log "skin: picked $id" 20 >/dev/null || { bad "icon: $id not picked"; continue; }
  sleep 5; system_windows; shot "05-icon-$id"
  if w=$(icon_check "05-icon-$id"); then ok "first screen: the icon is there after the change to $id (white part $w)"; else bad "first screen: an empty icon after the change to $id (white part $w)"; fi
done

# ---- 1''. the sign-in to our account: five buttons and where each one leads
ways_check() {   # ways_check <cloud|vice> <title regex> <port>
  local line=$1 title=$2 port=$3 d t via label
  tap_text "(always connected|всегда на связи)" 40 || { bad "$line sign-in: the first screen has no «Всегда на связи»"; shot "06-ways-$line-none"; return; }
  sleep 3; system_windows; d=$(ui_dump); echo "$d" > "$R/ways-$line.xml"; shot "06-ways-$line"
  local seen=0; for t in Telegram Google Discord GitHub Почта; do echo "$d" | grep -q "text=\"$t\"" && seen=$((seen + 1)); done
  if [ $seen = 5 ] && echo "$d" | grep -qE "$title"; then ok "$line sign-in: five buttons — Telegram, Google, Discord, GitHub, Почта"; else bad "$line sign-in: $seen of 5 buttons, title $(echo "$d" | grep -oE 'Чем войти[^"]*' | head -1)"; fi
  for via in telegram google discord github email; do
    label=$via; [ $via = email ] && label=почта
    adb logcat -c
    tap_text "$label" 25 || { bad "$line sign-in: no button $label"; shot "06-ways-$line-$via-none"; continue; }
    if [ $via = telegram ]; then want='sign-in: opens https://t\.me/ci via='; else want="sign-in: opens http://10\.0\.2\.2/device via=$via"; fi
    if wait_log "$want" 25 >/dev/null; then ok "$line sign-in: «$label» → $([ $via = telegram ] && echo 'the bot (t.me)' || echo "the cabinet page, via=$via")"
    else bad "$line sign-in: «$label» — $(adb logcat -d -s tgx:I | grep 'sign-in' | tail -1)"; fi
    local st; st=$(adb logcat -d -s ActivityTaskManager:I ActivityManager:I 2>/dev/null | tr -d '\r' | grep "START.*android.intent.action.VIEW" | tail -1)
    if [ -n "$st" ]; then ok "$line sign-in: «$label» — the link is given to the system (opened by $(echo "$st" | grep -oE 'cmp=[^ }]*' | tail -1))"; else bad "$line sign-in: «$label» — nothing opened"; fi
    sleep 2; case $via in telegram|google) shot "06-ways-$line-$via-page" ;; esac
    if adb logcat -d -s tgx:I | grep -qE "[0-9A-F]{4}-[0-9A-F]{4}|webauth_"; then bad "$line sign-in: a code or a token in the log"; fi
    # back to our window as the person does it — by the icon of the app: the screen with the code waits there
    adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 4
    [ $via = google ] && shot "06-ways-$line-code"
    tap_text "отмена" 15 || { bad "$line sign-in: «Отмена» not found after «$label»"; shot "06-ways-$line-$via-back"; adb shell am start -n "$LA" >/dev/null 2>&1; sleep 3; }
    sleep 1
  done
  local n; n=$(grep -c 'device/request' "results/cabinet$([ "$port" = 8082 ] && echo -vice).log" 2>/dev/null)
  if [ "${n:-0}" -ge 5 ]; then ok "$line sign-in: every request went to its own cabinet ($n)"; else bad "$line sign-in: ${n:-0} requests to its cabinet, want 5"; fi
}
adb shell am force-stop $PKG; adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 8; system_windows
: > results/cabinet.log; : > results/cabinet-vice.log
ways_check cloud 'Чем войти в аккаунт CloudVPN' 8081
if [ ! -s results/cabinet-vice.log ]; then ok "cloud sign-in: nothing went to the Vice cabinet"; else bad "cloud sign-in: requests to the Vice cabinet"; fi
# ---- 1'''. the started sign-in outlives the app (owner 22.12.2026): the person confirms the code in Telegram, Android closes
# Talk meanwhile; at the next start Talk keeps waiting for the same code and signs in by itself
adb logcat -c
tap_text "(always connected|всегда на связи)" 30 >/dev/null; sleep 3; system_windows
if tap_text "telegram" 25 && wait_log 'sign-in: opens https://t\.me/ci via=' 25 >/dev/null; then
  sleep 2
  adb shell am force-stop $PKG
  # 23.12.2026: the key is kept and waited for without the screen, and there is no sign-in without the confirmation
  adb logcat -c
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  if wait_log "sign-in: waiting for the confirmation of the started one" 40 >/dev/null; then ok "started sign-in: the key is kept — after Talk was closed it waits for the same code"
  else bad "started sign-in: the key was not kept"; fi
  sleep 8
  if adb logcat -d -s tgx:I 2>/dev/null | grep -q "sign-in: done"; then bad "started sign-in: signed in without the confirmation"
  else ok "started sign-in: no sign-in without the confirmation"; fi
  adb shell am force-stop $PKG
  # every code not confirmed yet: a code left from the buttons above (no «Отмена» found) is the one Talk keeps
  codes=$(curl -s http://127.0.0.1:8081/pending | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin)))')
  if [ -n "$codes" ]; then
    for code in $codes; do
      curl -s -o /dev/null -X POST -H 'Authorization: Bearer donor' -d "{\"user_code\":\"$code\"}" http://127.0.0.1:8081/api/cabinet/auth/device/approve
    done
    adb logcat -c
    adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
    if wait_log "sign-in: waiting for the confirmation of the started one" 40 >/dev/null; then ok "started sign-in: Talk closed while the code was confirmed — it waits again at the next start"
    else bad "started sign-in: lost when Android closed Talk"; fi
    if wait_log "sign-in: done" 30 >/dev/null; then ok "started sign-in: signed in without the screen and a new code"; else bad "started sign-in: no sign-in after the restart"; fi
  else bad "started sign-in: the fake cabinet has no pending code"; fi
else bad "started sign-in: «telegram» did not start a sign-in"; fi
shot 06-started-signin
# a new install of the Vice line: the Vice VPN account by default
adb uninstall $PKG >/dev/null 2>&1
if adb install ci/vice.apk >/dev/null 2>&1; then :; else bad "Vice: install"; fi
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS >/dev/null 2>&1
: > results/cabinet.log
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 12; system_windows; shot 07-vice-first
ways_check vice 'Чем войти в аккаунт Vice VPN' 8082
if [ ! -s results/cabinet.log ]; then ok "vice sign-in: nothing went to the Cloud cabinet"; else bad "vice sign-in: requests to the Cloud cabinet"; fi
# 23.12.2026: the started code is forgotten when its time is out (the emulator clock 11 min ahead) — not waited for again
adb logcat -c
if tap_text "telegram" 25 && wait_log 'sign-in: opens https://t\.me/ci via=' 25 >/dev/null; then
  sleep 2; adb shell am force-stop $PKG
  adb shell settings put global auto_time 0 >/dev/null 2>&1
  adb shell date -u "$(python3 -c 'import datetime as d; print((d.datetime.now(d.timezone.utc)+d.timedelta(minutes=11)).strftime("%m%d%H%M%Y.%S"))')" >/dev/null 2>&1
  note "emulator clock: $(adb shell date -u | tr -d '\r')"
  adb logcat -c
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  if wait_log "sign-in: the started code expired or is not needed — forgotten" 40 >/dev/null; then ok "started sign-in: the key is forgotten when its time is out"
  else bad "started sign-in: the expired key is not forgotten"; fi
  sleep 3
  if adb logcat -d -s tgx:I 2>/dev/null | grep -q "waiting for the confirmation of the started one"; then bad "started sign-in: the expired code is waited for again"
  else ok "started sign-in: the expired code is not waited for again"; fi
  adb shell settings put global auto_time 1 >/dev/null 2>&1
else bad "started sign-in (time out): «telegram» did not start a sign-in"; fi
if crashed; then bad "sign-in: crash"; adb logcat -d | grep -A25 -m1 "FATAL EXCEPTION" | tee -a "$SUM"; fi
if [ -n "${SHORT:-}" ]; then
  adb logcat -d -v time > "$R/logcat.txt" 2>/dev/null
  if grep -q "FATAL EXCEPTION" "$R/logcat.txt"; then bad "crash in the last logcat"; else ok "no crash in the last logcat"; fi
  echo "FAILS=$FAILS" | tee -a "$SUM"
  [ "$FAILS" -eq 0 ]; exit
fi
# back to the Cloud line for the rest
adb uninstall $PKG >/dev/null 2>&1; adb install ci/cloud.apk >/dev/null 2>&1 || bad "Cloud: install again"
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 10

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
