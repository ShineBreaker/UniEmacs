#!/usr/bin/env bash
# bisect-modules.sh <profile> [eval-expr] — 二分定位首个导致启动失败的模块
#
# 用法: scripts/bisect-modules.sh <minimal|portable|standard|ide> [eval-expr]
#
# 从 profiles/<profile>.el 的 self/require-all 提取模块加载顺序，利用
# UNI_EMACS_STOP_AFTER 逐段截断启动链，以 verify/smoke-sentinel 的
# SMOKE-DONE 哨兵判定成败；[eval-expr] 是可选 elisp 成功条件（默认 t），
# 求值为 nil 或抛错均视为失败。每次探测使用独立临时 HOME 与 XDG_* 隔离。
#
# 结果行：`=== BISECT <profile> OK（全量通过，未发现失败模块）==='
# 或：    `=== BISECT <profile> culprit=<模块>（首个失败前缀 <k>/<n>）==='
set -euo pipefail
cd "$(dirname "$0")/.."
repo_root="$(pwd)"

usage() {
  echo "usage: $(basename "$0") <minimal|portable|standard|ide> [eval-expr]" >&2
  exit 2
}

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
  usage
fi
profile="$1"
condition="${2:-t}"
case "$profile" in
  minimal | portable | standard | ide) ;;
  *) echo "error: 非法 profile '$profile'（可选 minimal/portable/standard/ide）" >&2
     usage ;;
esac
[ -f "profiles/$profile.el" ] || { echo "error: 找不到 profiles/$profile.el" >&2; exit 2; }

# 提取 self/require-all 块内的模块名（按加载顺序）。
modules=()
while IFS= read -r mod; do
  [ -n "$mod" ] && modules+=("$mod")
done < <(
  awk '/self\/require-all/{started=1} started{print} started&&/\)/{exit}' \
    "profiles/$profile.el" \
    | grep -oE "'self-[a-z0-9-]+" | sed "s/^'//"
)
n=${#modules[@]}
if [ "$n" -eq 0 ]; then
  echo "error: 未能从 profiles/$profile.el 提取模块列表" >&2
  exit 2
fi

# 跑一次只加载到 STOP_AFTER 的启动检查；返回 0 表示哨兵打出（成功）。
run_check() {
  local stop_after="$1"
  local home_dir out_file
  home_dir="$(mktemp -d "${TMPDIR:-/tmp}/uniemacs-bisect.XXXXXX")"
  out_file="$home_dir/out.log"
  mkdir -p "$home_dir/.config" "$home_dir/.local/share" \
           "$home_dir/.local/state" "$home_dir/.cache"

  local check_form
  check_form="$(printf '(if %s (progn (verify/smoke-sentinel) (message "BISECT-OK")) (error "BISECT-COND-NIL"))' "$condition")"

  HOME="$home_dir" \
  XDG_CONFIG_HOME="$home_dir/.config" \
  XDG_DATA_HOME="$home_dir/.local/share" \
  XDG_STATE_HOME="$home_dir/.local/state" \
  XDG_CACHE_HOME="$home_dir/.cache" \
  UNI_EMACS_PROFILE="$profile" \
  UNI_EMACS_STOP_AFTER="$stop_after" \
    emacs --batch -q -l early-init.el -l init.el \
         -l "$repo_root/scripts/verify-common.el" \
         --eval "$check_form" \
    </dev/null >"$out_file" 2>&1 || true

  if grep -q "SMOKE-DONE" "$out_file"; then
    rm -rf "$home_dir"
    return 0
  fi
  rm -rf "$home_dir"
  return 1
}

# 先判全量：通过则无需二分。
if run_check ""; then
  echo "=== BISECT $profile OK（全量通过，未发现失败模块）==="
  exit 0
fi

# 二分找首个失败前缀：lo=1..n，prefix k 以 STOP_AFTER=modules[k-1] 代表。
lo=1
hi="$n"
while [ "$lo" -lt "$hi" ]; do
  mid=$(((lo + hi) / 2))
  if run_check "${modules[mid - 1]}"; then
    echo "bisect: prefix $mid/$n PASS (stop_after=${modules[mid - 1]})" >&2
    lo=$((mid + 1))
  else
    echo "bisect: prefix $mid/$n FAIL (stop_after=${modules[mid - 1]})" >&2
    hi=$mid
  fi
done

culprit="${modules[lo - 1]}"
echo "=== BISECT $profile culprit=$culprit（首个失败前缀 $lo/$n）==="
