#!/usr/bin/env bash
#
# GitHub CLI 认证引导 wizard
# 用途：引导用户在浏览器创建 PAT，并配置到 gh CLI（wsft 环境）
# 生成 by /wizard skill；library 部分与 template.sh 一致，不手改。
#
set -euo pipefail

if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && [[ "$(tput colors 2>/dev/null || echo 0)" -ge 8 ]]; then
  BOLD=$(tput bold); DIM=$(tput dim); RESET=$(tput sgr0)
  BLUE=$(tput setaf 4); GREEN=$(tput setaf 2); YELLOW=$(tput setaf 3); RED=$(tput setaf 1)
else
  BOLD=""; DIM=""; RESET=""; BLUE=""; GREEN=""; YELLOW=""; RED=""
fi

TOTAL_STAGES=0
_STAGE_INDEX=0
ENV_FILE="${ENV_FILE:-.env}"
WRITTEN_ENV=(); WRITTEN_SECRET=(); SKIPPED=()

_clear() { [[ -t 1 ]] || return 0; if command -v tput >/dev/null 2>&1; then tput clear; else printf '\033[2J\033[3J\033[H'; fi; }
banner() { _clear; printf '\n%s%s  %s%s\n' "$BOLD" "$BLUE" "$1" "$RESET"; printf '%s  %s stages%s\n\n' "$DIM" "$TOTAL_STAGES" "$RESET"; printf '  这个向导帮你把 GitHub CLI 配置好，之后就能创建仓库并上传 HUD 素材。\n\n'; pause "准备好开始?"; }
stage() { _clear; _STAGE_INDEX=$((_STAGE_INDEX+1)); printf '\n%s%s▸ Stage %s/%s · %s%s\n' "$BOLD" "$BLUE" "$_STAGE_INDEX" "$TOTAL_STAGES" "$1" "$RESET"; }
say() { printf '  %s\n' "$1"; }
step() { printf '  %s•%s %s\n' "$BLUE" "$RESET" "$1"; }
note() { printf '  %s%s%s\n' "$DIM" "$1" "$RESET"; }
warn() { printf '  %s⚠ %s%s\n' "$YELLOW" "$1" "$RESET"; }
open_url() {
  local url="$1"
  printf '  %s↗ opening%s %s\n' "$GREEN" "$RESET" "$url"
  { if command -v wslview >/dev/null 2>&1; then wslview "$url"
    elif command -v explorer.exe >/dev/null 2>&1; then explorer.exe "$url"
    elif command -v xdg-open >/dev/null 2>&1; then xdg-open "$url"
    elif command -v open >/dev/null 2>&1; then open "$url"
    else warn "couldn't open browser"; fi; } >/dev/null 2>&1 || warn "couldn't open browser; visit manually: $url"
}
pause() { printf '  %s%s%s ' "$DIM" "${1:-按回车继续}" "$RESET"; read -r _ || true; }
confirm() { local reply=""; printf '  %s? %s [y/N] ' "$YELLOW" "$1"; read -r reply || true; [[ "$reply" =~ ^[Yy] ]]; }
_existing() { [[ -f "$ENV_FILE" ]] || return 1; local line; line=$(grep -E "^${1}=" "$ENV_FILE" | tail -n1) || return 1; printf '%s' "${line#*=}"; }
ask() {
  local key="$1" prompt="$2" current input
  current=$(_existing "$key" || true)
  if [[ -n "$current" ]]; then printf '  %s%s%s %s[Enter 保持当前值]%s ' "$BOLD" "$prompt" "$RESET" "$DIM" "$RESET"; else printf '  %s%s%s ' "$BOLD" "$prompt" "$RESET"; fi
  read -r input || true
  [[ -z "$input" && -n "$current" ]] && input="$current"
  printf -v "$key" '%s' "$input"
}
ask_secret() {
  local key="$1" prompt="$2" current input
  current=$(_existing "$key" || true)
  if [[ -n "$current" ]]; then printf '  %s%s%s %s[Enter 保持当前值]%s ' "$BOLD" "$prompt" "$RESET" "$DIM" "$RESET"; else printf '  %s%s%s ' "$BOLD" "$prompt" "$RESET"; fi
  read -rs input || true; printf '\n'
  [[ -z "$input" && -n "$current" ]] && input="$current"
  printf -v "$key" '%s' "$input"
}
write_env() {
  local key="$1" value="$2" tmp
  touch "$ENV_FILE"; tmp=$(mktemp)
  grep -vE "^${key}=" "$ENV_FILE" > "$tmp" || true
  printf '%s=%s\n' "$key" "$value" >> "$tmp"; mv "$tmp" "$ENV_FILE"
  WRITTEN_ENV+=("$key"); printf '  %s✓ wrote%s %s → %s\n' "$GREEN" "$RESET" "$key" "$ENV_FILE"
}
finish() {
  _clear; printf '\n%s%s  ✓ GitHub CLI 认证完成%s\n' "$BOLD" "$GREEN" "$RESET"
  (( ${#WRITTEN_ENV[@]} )) && note "写入 $ENV_FILE: ${WRITTEN_ENV[*]}"
  printf '\n'; note "接下来我会用 gh 创建仓库并上传 HUD 素材。"
}

# gh CLI 路径（本环境 zip 版）
GH="$(cd "$(dirname "$0")/.." && pwd)/tools/ghcli/gh.exe"
[[ -x "$GH" ]] || GH="gh"

TOTAL_STAGES=3
banner "GitHub 认证向导"

stage "确认 gh CLI"
say "gh CLI 位置: $GH"
"$GH" --version || { warn "gh 不可用"; exit 1; }
pause

stage "浏览器登录 GitHub"
open_url "https://github.com/settings/tokens"
say "这一步需要你在浏览器里登录 GitHub（如果还没登录）。"
step "打开后，点右上角头像 → Settings → Developer settings → Personal access tokens → Tokens (classic)。"
step "点 'Generate new token' → 'Generate new token (classic)'。"
step "Note 填: KRO HUD Upload；Expiration 选 90 days；勾选 repo 权限（完整仓库访问）。"
step "滚到底点 'Generate token'，复制那串 ghp_ 开头的 token（只显示一次）。"
pause "复制好 token 后再按回车"

stage "输入 Token 并配置 gh"
ask_secret GH_TOKEN "粘贴 token（输入不回显）:"
if [[ -z "$GH_TOKEN" ]]; then warn "token 为空，退出"; exit 1; fi
printf '%s' "$GH_TOKEN" | "$GH" auth login --with-token
"$GH" auth status
write_env GH_TOKEN "$GH_TOKEN"

finish
