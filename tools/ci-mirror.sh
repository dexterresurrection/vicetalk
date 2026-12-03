#!/bin/bash
# Tree of the private build repository of Cloud/Vice Talk (its own CI account, see the server's CI map) by the
# owner's rules 03.12.2026: the program's real code by plain git push, no encrypted archives; the workflow builds this
# repository's code; no signing keys there (signing here, tools/release-android.sh); GitHub only through the account's
# own server. Layout: the committed tree (git archive HEAD) without .github, native/lib/<abi>/*.so —
# Telegram's native libraries built earlier from the pinned sources (NATIVE, default /root/ci-mirrors/talk-native),
# .github/workflows/build.yml = tools/ci/android-mirror.yml (Android only; no emulators on GitHub).
#   tools/ci-mirror.sh <git repo dir>      (everything but .git is replaced)
set -euo pipefail
cd "$(dirname "$0")/.."
dst=${1:?git repo dir}
NATIVE=${NATIVE:-/root/ci-mirrors/talk-native}
[ -d "$dst/.git" ] || { echo "no $dst/.git"; exit 1; }
[ -d "$NATIVE/lib/arm64-v8a" ] || { echo "no $NATIVE/lib"; exit 1; }
[ -z "$(git status --porcelain)" ] || echo "WARNING: uncommitted changes — the mirror gets HEAD"
find "$dst" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
git archive HEAD | tar -x -C "$dst"
rm -rf "$dst/.github" && mkdir -p "$dst/.github/workflows" "$dst/native"
cp tools/ci/android-mirror.yml "$dst/.github/workflows/build.yml"
cp -r "$NATIVE/lib" "$dst/native/"
{
  echo "vicetalk: $(git branch --show-current) $(git rev-parse --short HEAD), version $(cat VERSION), build $(cat android/BUILD)"
  echo "native/lib: Telegram 13.2.2 native libraries, native job of tgx-android.yml (run 44854937850, dexterresurrection/vicetalk)"
} > "$dst/SOURCES.txt"
cat "$dst/SOURCES.txt"
bad=$(python3 -I /root/vpn222/gh-android/scan_secrets.py "$dst" 2>&1 | grep '^НАХОДКА' | grep -Ev '\.(go|kts|java|gradle):[0-9]+: пароль в настройках$' || true)
[ -z "$bad" ] || { echo "$bad"; echo "secret-like files found — not pushing"; exit 1; }
echo "no secrets"
du -sh --exclude=.git "$dst"
