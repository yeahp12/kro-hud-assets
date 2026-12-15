#!/usr/bin/env bash
# 认证完成后运行：把 HUD 素材 + 生成脚本上传到 GitHub
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GH="$ROOT/tools/ghcli/gh.exe"

# 本环境 gh 配置与代理（gh.exe 是 Windows 程序，配置目录需 Windows 路径）
export GH_CONFIG_DIR="$(cygpath -w "$ROOT/.ghconfig")"
export HTTPS_PROXY="${HTTPS_PROXY:-http://127.0.0.1:7897}"
export HTTP_PROXY="${HTTP_PROXY:-http://127.0.0.1:7897}"
REPO="${1:-kro-hud-assets}"

echo "== 1/5 检查 gh 认证 =="
"$GH" auth status || { echo "请先运行 scripts/setup_gh_auth.sh 完成认证"; exit 1; }
LOGIN=$("$GH" api user --jq .login)
echo "账号: $LOGIN"

echo "== 2/5 初始化 git =="
git init -q 2>/dev/null || true
git config user.name "$LOGIN"
git config user.email "${LOGIN}@users.noreply.github.com"

echo "== 3/5 暂存文件（仅素材 + 脚本，不含游戏 EXE/备份）=="
git add -f \
  artifacts/hudgen/hud_status_bg.png \
  artifacts/hudgen/hud_panel.png \
  artifacts/hudgen/hud_slot.png \
  artifacts/hudgen/hud_slot_square.png \
  artifacts/hudgen/hud_bar_gold.png \
  "artifacts/hudgen/HUD素材预览.png" \
  artifacts/hudgen/README.md \
  scripts/analysis/extract_hud_palette.py \
  scripts/analysis/gen_hud_assets.py \
  scripts/analysis/make_hud_sheet.py \
  scripts/setup_gh_auth.sh \
  scripts/upload_hud_assets.sh

echo "== 4/5 提交 =="
git commit -q -m "Add Kingdom Rush Origins style HUD assets" || echo "（无新变更或已提交）"

echo "== 5/5 创建仓库并推送 =="
if "$GH" repo view "$LOGIN/$REPO" >/dev/null 2>&1; then
  "$GH" auth setup-git >/dev/null 2>&1 || true
  git remote remove origin 2>/dev/null || true
  git remote add origin "https://github.com/$LOGIN/$REPO.git"
  git push -u origin HEAD
else
  "$GH" repo create "$REPO" --public --source=. --remote=origin --push
fi
echo ""
echo "✓ 上传完成: https://github.com/$LOGIN/$REPO"
