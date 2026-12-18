#!/bin/bash
# Runner host, before the emulator (talk-emu.yml): CI APKs of the build under test with a test brand — Telegram
# Desktop's public development keys, the CI hooks of uk.zjd.tgx.TestHooks (sign-in on Telegram's TEST servers with a
# test number, skin switching, screens), a local ads.json for the plate in the chat list's top bar —, the published
# 0.1.5 re-signed with the same CI key for the update check, and a local server (downloads.json, ads.json).
# Telegram is NOT blocked here (the own route is checked by check-android.sh): this run looks at the 12 skins.
set -euo pipefail
mkdir -p results ci ci/www
BT=$(ls "$ANDROID_HOME/build-tools" | sort -V | tail -1)
NEWVER=$(cat VERSION)
keytool -genkeypair -keystore ci/ci.jks -storepass android -keypass android -alias ci -keyalg RSA -keysize 2048 -validity 30 -dname CN=ci >/dev/null 2>&1
printf 'storeFile=ci.jks\nstorePassword=android\nkeyAlias=ci\nkeyPassword=android\n' > ci/ci.properties
# a test number of data centre 2 (core.telegram.org/api/auth#test-accounts: 99966XYYYY, code XXXXX)
PHONE=${TEST_PHONE:-999662$(printf '%04d' $((RANDOM % 10000)))}
echo "$PHONE" > ci/phone.txt
KEYS='"api_id":17349,"api_hash":"344583e45741c457fe1862106095a5eb"'
TEST='"downloads":"http://10.0.2.2:8080/downloads.json","test_hooks":true,"test_phone":"'$PHONE'","test_ads":"http://10.0.2.2:8080/ads.json"'
CLOUD="{\"v\":1,$TEST,\"brand\":\"cloud\",\"name\":\"Cloud Talk\",\"product\":\"talk\",$KEYS,\"bypass\":{\"mode\":\"off\",\"xray\":[],\"mtproto\":[]},\"ads_slot\":\"talk.settings\"}"
VICE="{\"v\":1,$TEST,\"brand\":\"vice\",\"name\":\"Vice Talk\",\"product\":\"vice-talk\",\"theme\":\"vice-night\",$KEYS,\"bypass\":{\"mode\":\"off\",\"xray\":[],\"mtproto\":[]},\"ads_slot\":\"talk.settings\"}"
export BRAND_APK_LOCAL=1 BRAND_APK_BUILD_TOOLS=$BT
python3 tools/brand_apk.py --in out/CloudTalk-unsigned-ci.apk --out ci/cloud.apk --keystore-props ci/ci.properties --brand "$CLOUD" --any-cert
python3 tools/brand_apk.py --in ci/cloud.apk --out ci/vice.apk --keystore-props ci/ci.properties --brand "$VICE" \
  --enable ViceIcon --disable DefaultIcon --label alias

# the published 0.1.5 (public release file, sha256 from our downloads.json) under the CI key: the update path 0.1.5 → this build
curl -sSfL --retry 3 -o ci/talk-0.1.5.apk https://github.com/dexterresurrection/cloudvpn-downloads/releases/download/talk-v0.1.5/CloudTalk-0.1.5.apk
echo "acff97c3d99cb248d8bb43921d7c5d1ef447df3f1906adf2b72c64881e11bec0  ci/talk-0.1.5.apk" | sha256sum -c
python3 tools/brand_apk.py --in ci/talk-0.1.5.apk --out ci/old.apk --keystore-props ci/ci.properties --brand "$CLOUD" --any-cert
"$ANDROID_HOME/build-tools/$BT/aapt2" dump badging ci/old.apk | grep -o "versionName='[^']*'" | tee results/old-version.txt

# local server: downloads.json (this build as the newer one) and ads.json (first without the talk.top banner)
cp ci/cloud.apk ci/www/cloud.apk
SHA=$(sha256sum ci/cloud.apk | cut -d' ' -f1)
cat > ci/www/downloads.json <<J
{"products":{"talk":{"title":"Cloud Talk","version":"$NEWVER","notes":"CI","files":[{"label":"Android","flavor":"talk-universal","name":"CloudTalk-$NEWVER.apk","sha256":"$SHA","server":"http://10.0.2.2:8080/cloud.apk"}]}}}
J
python3 - <<'P'
import json
d = json.load(open('android/ci/skins/ads.json'))
d['ttl'] = 5
json.dump(d, open('ci/www/ads-with.json', 'w'), ensure_ascii=False)
d2 = json.loads(json.dumps(d)); d2['rev'] += 1
d2['slots'].pop('talk.top', None)
json.dump(d2, open('ci/www/ads-without.json', 'w'), ensure_ascii=False)
P
cp ci/www/ads-without.json ci/www/ads.json
(cd ci/www && nohup python3 -m http.server 8080 --bind 0.0.0.0 > ../../results/http.log 2>&1 &)
sleep 1
curl -s http://127.0.0.1:8080/downloads.json | head -c 200; echo
for f in cloud vice old; do
  "$ANDROID_HOME/build-tools/$BT/aapt2" dump badging "ci/$f.apk" | head -1 | tee -a results/apks.txt
done

# the rule of «Разбудить VPN» without Android (plain Java)
mkdir -p ci/unit
javac -d ci/unit android/overlay/TMessagesProj/src/main/java/uk/zjd/tgx/VpnWakeRule.java android/ci/unit/VpnWakeRuleTest.java
java -cp ci/unit VpnWakeRuleTest | tee results/vpn-wake-unit.txt
