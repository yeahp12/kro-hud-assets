#!/usr/bin/env bash
# 绕过 gh auth 校验，直接用 classic token + git 建仓推送
# 用法: bash scripts/raw_git_upload.sh <ghp_TOKEN> [repo名]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
TOKEN="${1:?need ghp_ token}"
REPO="${2:-kro-hud-assets}"
export HTTPS_PROXY="${HTTPS_PROXY:-http://127.0.0.1:7897}"
export HTTP_PROXY="${HTTP_PROXY:-http://127.0.0.1:7897}"

echo "== 1 读账号 =="
LOGIN=$(curl -s -H "Authorization: token $TOKEN" https://api.github.com/user | grep -m1 '"login"' | sed -E 's/.*"login": *"([^"]+)".*/\1/')
echo "账号: $LOGIN"

echo "== 2 建仓 =="
curl -s -X POST https://api.github.com/user/repos \
  -H "Authorization: token $TOKEN" \
  -H "Accept: application/vnd.github+json" \
  -d "{\"name\":\"$REPO\",\"public\":true,\"description\":\"Kingdom Rush Origins style HUD assets\"}" \
  > /tmp/repo_create.json
if grep -q '"full_name"' /tmp/repo_create.json; then
  echo "创建成功"
elif grep -q '"message"' /tmp/repo_create.json && ! grep -q 'already exists' /tmp/repo_create.json; then
  echo "建仓失败:"; cat /tmp/repo_create.json; exit 1
else
  echo "仓库已存在，继续"
fi

echo "== 3 git init + commit =="
git init -q 2>/dev/null || true
git config user.name "$LOGIN"
git config user.email "${LOGIN}@users.noreply.github.com"
git add -f \
  artifacts/hudgen/hud_status_bg.png artifacts/hudgen/hud_panel.png \
  artifacts/hudgen/hud_slot.png artifacts/hudgen/hud_slot_square.png \
  artifacts/hudgen/hud_bar_gold.png "artifacts/hudgen/HUD素材预览.png" \
  artifacts/hudgen/README.md \
  scripts/analysis/extract_hud_palette.py scripts/analysis/gen_hud_assets.py \
  scripts/analysis/make_hud_sheet.py scripts/setup_gh_auth.sh \
  scripts/upload_hud_assets.sh scripts/reauth_and_upload.sh scripts/raw_git_upload.sh
git commit -q -m "Add Kingdom Rush Origins style HUD assets" || echo "（无新变更）"

echo "== 4 push（带 token URL）=="
URL="https://${TOKEN}@github.com/${LOGIN}/${REPO}.git"
git remote remove origin 2>/dev/null || true
git remote add origin "$URL"
git branch -M main
git push -u origin main

echo ""
echo "✓ 完成: https://github.com/$LOGIN/$REPO"
