#!/usr/bin/env bash
# 用新的 fine-grained token 重新认证并上传（一条龙）
# 用法: bash scripts/reauth_and_upload.sh <NEW_TOKEN> [repo名]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GH="$ROOT/tools/ghcli/gh.exe"
export GH_CONFIG_DIR="$(cygpath -w "$ROOT/.ghconfig")"
export HTTPS_PROXY="${HTTPS_PROXY:-http://127.0.0.1:7897}"
export HTTP_PROXY="${HTTP_PROXY:-http://127.0.0.1:7897}"

NEW_TOKEN="${1:?用法: bash scripts/reauth_and_upload.sh <TOKEN> [repo名]}"
REPO="${2:-kro-hud-assets}"

echo "== 1 清除旧认证 =="
rm -f "$ROOT/.ghconfig/hosts.yml" 2>/dev/null || true

echo "== 2 用新 token 登录 =="
printf '%s' "$NEW_TOKEN" | "$GH" auth login --with-token
LOGIN=$("$GH" api user --jq .login)
echo "账号: $LOGIN"

echo "== 3 建仓推送 =="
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
  scripts/upload_hud_assets.sh scripts/reauth_and_upload.sh
git commit -q -m "Add Kingdom Rush Origins style HUD assets" || echo "（无新变更）"

if "$GH" repo view "$LOGIN/$REPO" >/dev/null 2>&1; then
  git remote remove origin 2>/dev/null || true
  git remote add origin "https://github.com/$LOGIN/$REPO.git"
  "$GH" auth setup-git >/dev/null 2>&1 || true
  git push -u origin HEAD
else
  "$GH" repo create "$REPO" --public --source=. --remote=origin --push
fi
echo ""
echo "✓ 上传完成: https://github.com/$LOGIN/$REPO"
