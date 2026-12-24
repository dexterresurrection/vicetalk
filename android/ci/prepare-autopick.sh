#!/bin/bash
# Runner host, before the emulator (talk-autopick.yml): the check of the server auto-pick (docs/HELPER.md) with a real
# helper and local servers.
#  helper/                     android/<abi>/libtalknet.so and test/mkcatalog — the helper's own CI build, test keys only
#  VLESS + Reality servers     7443 «CI Berlin» and 7444 «CI Oslo» work; 7446 «CI Mute» works, but Telegram is blocked for it;
#                              7450 «CI Dead» — nobody listens; 7443 again as «CI Moscow» (RU — must never be picked);
#                              7447 — the server of the subscription (talk-profile), the fallback;
#                              7463 «CI Lisbon» — one more good one, so that a single failed probe does not decide the check;
#                              7461 «CI Vienna», 7462 «CI Prague», 7464 «CI Madrid» — good ones, closed until the check opens them: a server
#                              that has failed is not offered again for 30 minutes
#  Telegram                    blocked for everything on this machine but the working servers
set -euo pipefail
mkdir -p results ci
BT=$(ls "$ANDROID_HOME/build-tools" | sort -V | tail -1)

# ---- servers
for u in xrsrv xrmute; do sudo useradd -r -s /usr/sbin/nologin $u 2>/dev/null || true; done
sudo mkdir -p /opt/xr && cd /opt/xr
sudo curl -sSfL --retry 3 -o x.zip "https://github.com/XTLS/Xray-core/releases/download/${XRAY:-v26.11.9}/Xray-linux-64.zip"
sudo unzip -q -o x.zip xray && sudo chmod 755 xray
KEYS=$(./xray x25519)
PRIV=$(echo "$KEYS" | awk -F': ' '/PrivateKey/{print $2}')
PUB=$(echo "$KEYS" | awk -F': ' '/Password|PublicKey/{print $2}' | head -1)
UUID=$(./xray uuid)
SID=$(openssl rand -hex 8)
server() {   # server <user> <name> <port>
  sudo mkdir -p "/opt/xr/$2"
  sudo tee "/opt/xr/$2/server.json" >/dev/null <<J
{"log":{"loglevel":"warning","access":"/opt/xr/$2/access.log"},
 "inbounds":[{"listen":"0.0.0.0","port":$3,"protocol":"vless","settings":{"clients":[{"id":"$UUID","flow":"xtls-rprx-vision"}],"decryption":"none"},
   "streamSettings":{"network":"tcp","security":"reality","realitySettings":{"dest":"www.microsoft.com:443","serverNames":["www.microsoft.com"],"privateKey":"$PRIV","shortIds":["$SID"]}}}],
 "outbounds":[{"protocol":"freedom"}]}
J
  sudo chown -R "$1" "/opt/xr/$2"
  sudo -u "$1" bash -c "nohup /opt/xr/xray run -c /opt/xr/$2/server.json > /opt/xr/$2/server.out 2>&1 &"
}
server xrsrv berlin 7443
server xrsrv oslo 7444
server xrmute mute 7446
server xrsrv own 7447
server xrsrv vienna 7461
server xrsrv prague 7462
server xrsrv lisbon 7463
server xrsrv madrid 7464
for p in 7461 7462 7464; do sudo iptables -I INPUT -p tcp --dport $p -j REJECT --reject-with tcp-reset; done
sleep 2
cd - >/dev/null

# ---- Telegram blocked for everyone except the working servers
for net in 149.154.160.0/20 91.108.4.0/22 91.108.8.0/22 91.108.12.0/22 91.108.16.0/22 91.108.20.0/22 91.108.56.0/22 95.161.64.0/20 185.76.151.0/24; do
  sudo iptables -I OUTPUT -d "$net" -m owner ! --uid-owner xrsrv -j DROP
done
for net in 2001:67c:4e8::/48 2001:b28:f23d::/48 2001:b28:f23f::/48 2001:b28:f23c::/48 2a0a:f280::/32; do
  sudo ip6tables -I OUTPUT -d "$net" -m owner ! --uid-owner xrsrv -j DROP || true
done
{
  if timeout 6 bash -c '</dev/tcp/149.154.167.51/443' 2>/dev/null; then echo "FAIL host: Telegram still reachable directly"; else echo "OK   host: Telegram blocked directly"; fi
  if sudo -u xrsrv timeout 6 bash -c '</dev/tcp/149.154.167.51/443' 2>/dev/null; then echo "OK   host: the working servers reach Telegram"; else echo "FAIL host: the working servers cannot reach Telegram"; fi
  for p in 7443 7444 7446 7447 7463; do if timeout 3 bash -c "</dev/tcp/127.0.0.1/$p" 2>/dev/null; then echo "OK   host: server on $p listens"; else echo "FAIL host: no server on $p"; fi; done
} | tee results/host.txt
# the scripts of the Windows check run only on a paid Windows runner: at least their syntax is checked here
pwsh -NoProfile -Command '$n = 0; Get-ChildItem desktop/ci -Recurse -Filter *.ps1 | ForEach-Object { $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$e); $n++; foreach ($x in $e) { "FAIL host: $($_.Name):$($x.Extent.StartLineNumber): $($x.Message)" } }; "OK   host: $n PowerShell scripts of the Windows check read"' | tee -a results/host.txt

# ---- catalogues with the test key: the usual one, one without suitable servers
link() { echo "vless://$UUID@10.0.2.2:$1?type=tcp&encryption=none&security=reality&flow=xtls-rprx-vision&sni=www.microsoft.com&fp=chrome&pbk=$PUB&sid=$SID#$2"; }
item() { printf '{"id":"%s","n":"%s","u":"%s","cc":"%s"}' "$1" "$2" "$(link "$3" "$1")" "$4"; }
chmod +x helper/test/mkcatalog
CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o ci/holdport android/ci/holdport/main.go
echo "[$(item s1 'CI Berlin' 7443 DE),$(item s2 'CI Oslo' 7444 NO),$(item s3 'CI Mute' 7446 FR),$(item s4 'CI Dead' 7450 NL),$(item s5 'CI Moscow' 7443 RU),$(item s6 'CI Vienna' 7461 AT),$(item s7 'CI Prague' 7462 CZ),$(item s8 'CI Lisbon' 7463 PT),$(item s9 'CI Madrid' 7464 ES)]" | helper/test/mkcatalog > ci/catalog-full.json
echo "[$(item s5 'CI Moscow' 7443 RU)]" | helper/test/mkcatalog > ci/catalog-empty.json
cp ci/catalog-full.json ci/catalog.json
cat > ci/talk-profile.json <<J
{"xray":[{"protocol":"vless","settings":{"vnext":[{"address":"10.0.2.2","port":7447,"users":[{"id":"$UUID","flow":"xtls-rprx-vision","encryption":"none"}]}]},
 "streamSettings":{"network":"tcp","security":"reality","realitySettings":{"serverName":"www.microsoft.com","fingerprint":"chrome","publicKey":"$PUB","shortId":"$SID"}}}],"mtproto":[]}
J
export FAKE_CATALOG=$PWD/ci/catalog.json
(nohup python3 android/ci/signin/fake_cabinet.py 8081 ci/talk-profile.json results/cabinet.log > results/cabinet.out 2>&1 &)
(nohup python3 android/ci/signin/fake_cabinet.py 8082 ci/talk-profile.json results/cabinet-vice.log > results/cabinet-vice.out 2>&1 &)

# ---- the APKs: the helper takes the place of the xray core exactly as in a release (tools/release-android.sh)
keytool -genkeypair -keystore ci/ci.jks -storepass android -keypass android -alias ci -keyalg RSA -keysize 2048 -validity 30 -dname CN=ci >/dev/null 2>&1
printf 'storeFile=ci.jks\nstorePassword=android\nkeyAlias=ci\nkeyPassword=android\n' > ci/ci.properties
BRAND='"v":1,"api_id":17349,"api_hash":"344583e45741c457fe1862106095a5eb","test_hooks":true,"test_origin":"http://10.0.2.2:8081","test_origin_vice":"http://10.0.2.2:8082","bypass":{"mode":"auto","xray":[],"mtproto":[]}'
export BRAND_APK_LOCAL=1 BRAND_APK_BUILD_TOOLS=$BT
python3 tools/brand_apk.py --in out/CloudTalk-unsigned-ci.apk --out ci/pick-cloud.apk --keystore-props ci/ci.properties --any-cert --keep-abi x86_64 \
  --brand "{$BRAND,\"brand\":\"cloud\",\"name\":\"Cloud Talk\",\"product\":\"talk\"}" --helper helper/android
python3 tools/brand_apk.py --in ci/pick-cloud.apk --out ci/pick-vice.apk --keystore-props ci/ci.properties \
  --brand "{$BRAND,\"brand\":\"vice\",\"name\":\"Vice Talk\",\"product\":\"vice-talk\",\"theme\":\"vice-night\"}" --enable ViceIcon --disable DefaultIcon --label alias
unzip -l ci/pick-vice.apk | grep -E 'libtalknet|libxray' | tee results/apk-libs.txt
if grep -q libxray results/apk-libs.txt || ! grep -q x86_64/libtalknet results/apk-libs.txt; then echo "FAIL host: the helper has not replaced the xray core in the APK"; else echo "OK   host: the helper is in the APK instead of the xray core"; fi | tee -a results/host.txt
ls -la ci
