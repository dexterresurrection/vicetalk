#!/bin/bash
# Дерево закрытого репозитория сборки Talk для Windows (владелец 05.12.2026: аккаунт Zapret, карта /root/ci-accounts/map.txt
# «talk-windows»): код vicetalk из git HEAD без Android-библиотек, .github/actions как есть, два workflow —
# talk-win-build.yml (exe на библиотеках из релиза «libs») и talk-win-check.yml (установщики из релиза «installers»).
#   tools/ci-mirror-win.sh <git repo dir>      (всё, кроме .git, заменяется)
set -euo pipefail
cd "$(dirname "$0")/.."
dst=${1:?git repo dir}
[ -d "$dst/.git" ] || { echo "no $dst/.git"; exit 1; }
[ -z "$(git status --porcelain)" ] || echo "WARNING: uncommitted changes — the mirror gets HEAD"
find "$dst" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
git archive HEAD | tar -x -C "$dst"
rm -rf "$dst/.github/workflows" && mkdir -p "$dst/.github/workflows"
cp tools/ci/talk-win-build.yml "$dst/.github/workflows/talk-win-build.yml"
cp tools/ci/talk-win-check.yml "$dst/.github/workflows/talk-win-check.yml"
echo "vicetalk: $(git branch --show-current) $(git rev-parse --short HEAD), version $(cat VERSION) — Talk for Windows" > "$dst/SOURCES.txt"
if grep -rIl --exclude-dir=.git -E 'ghp_[A-Za-z0-9]{30}|github_pat_|api_hash"\s*:\s*"[0-9a-f]{32}' "$dst" | grep -v -e 'desktop/ci/wincheck/check.ps1' -e 'tools/ci-mirror-win.sh'; then echo "secret-like text"; exit 1; fi
echo "no secrets"; du -sh "$dst"
