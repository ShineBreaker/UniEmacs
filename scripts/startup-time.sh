#!/usr/bin/env bash
# startup-time.sh <profile> — batch 初始化耗时中位数
#
# 用法: scripts/startup-time.sh <minimal|portable|standard|ide>
#
# 每轮用独立临时 HOME（并隔离 XDG_CONFIG_HOME / XDG_DATA_HOME /
# XDG_STATE_HOME / XDG_CACHE_HOME）跑 3 次
# `emacs --batch -q -l early-init.el -l init.el`，要求输出 SMOKE-DONE 哨兵，
# 同时收集 (emacs-init-time) 与 self--module-timings，抓 INIT-TIME 行取中位数。
# 注意：测的是 batch 初始化耗时，不是 GUI 启动耗时。
# 结论行：`=== STARTUP <profile> median=<秒>s (runs: <x>, <y>, <z>) ==='
# 另打印 `=== STARTUP <profile> slowest: <模块> <秒>s, ... ==='（最慢 3 个模块）。

set -euo pipefail
cd "$(dirname "$0")/.."
repo_root="$(pwd)"

usage() {
  echo "usage: $(basename "$0") <minimal|portable|standard|ide>" >&2
  exit 2
}

[ $# -eq 1 ] || usage
profile="$1"
case "$profile" in
  minimal | portable | standard | ide) ;;
  *) echo "error: 非法 profile '$profile'（可选 minimal/portable/standard/ide）" >&2
     usage ;;
esac

for entry in early-init.el init.el; do
  if [ ! -f "$entry" ]; then
    echo "note: 入口文件 $entry 尚不存在（core 脚手架未交付），跳过 $profile 计时。"
    echo "=== STARTUP $profile SKIP（入口缺失） ==="
    exit 0
  fi
done

runs=3
times=()
last_slowest=""

eval_expr='(progn (verify/smoke-sentinel) (message "INIT-TIME %s" (emacs-init-time)) (dolist (entry self--module-timings) (message "MODULE-TIMING %s %.6f" (car entry) (cdr entry))))'

for _ in $(seq "$runs"); do
  home_dir="$(mktemp -d "${TMPDIR:-/tmp}/uniemacs-startup.XXXXXX")"
  out_file="$home_dir/out.log"
  mkdir -p "$home_dir/.config" "$home_dir/.local/share" \
           "$home_dir/.local/state" "$home_dir/.cache"
  # stdin /dev/null：防 batch 中的交互提示把计时跑挂（见 smoke-profile.sh）。
  HOME="$home_dir" \
  XDG_CONFIG_HOME="$home_dir/.config" \
  XDG_DATA_HOME="$home_dir/.local/share" \
  XDG_STATE_HOME="$home_dir/.local/state" \
  XDG_CACHE_HOME="$home_dir/.cache" \
  UNI_EMACS_PROFILE="$profile" \
    emacs --batch -q -l early-init.el -l init.el \
         -l "$repo_root/scripts/verify-common.el" \
         --eval "$eval_expr" \
    </dev/null >"$out_file" 2>&1 || true

  if ! grep -q "SMOKE-DONE" "$out_file"; then
    echo "--- $profile 启动哨兵缺失，关键输出 ---" >&2
    grep -E "UniEmacs|Error|error:|Warning" "$out_file" | head -20 >&2 || true
    rm -rf "$home_dir"
    echo "=== STARTUP $profile FAIL ==="
    exit 1
  fi

  t="$(sed -n 's/^INIT-TIME \([0-9.]*\) seconds$/\1/p' "$out_file" | tail -1)"
  if [ -n "$t" ]; then
    times+=("$t")
  fi

  # 记录最后一轮成功启动的模块耗时 Top 3（按秒数降序）。
  last_slowest=""
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    set -- $line
    last_slowest="${last_slowest:+$last_slowest, }$2 ${3}s"
  done < <(grep '^MODULE-TIMING ' "$out_file" | sort -k3,3nr | head -3)

  rm -rf "$home_dir"
done

if [ ${#times[@]} -eq 0 ]; then
  echo "error: 未抓到任何 INIT-TIME 行（启动链可能失败）。" >&2
  echo "=== STARTUP $profile FAIL ==="
  exit 1
fi

# 中位：升序排序后取中间行。样本数为偶数时取中间两个的均值。
sorted="$(printf '%s\n' "${times[@]}" | sort -n)"
n=${#times[@]}
if [ $((n % 2)) -eq 1 ]; then
  median="$(printf '%s\n' "$sorted" | awk -v m=$((n / 2 + 1)) 'NR==m{print}')"
else
  median="$(printf '%s\n' "$sorted" | awk -v a=$((n / 2)) -v b=$((n / 2 + 1)) \
             'NR==a{x=$0} NR==b{y=$0} END{printf "%.6f", (x+y)/2}')"
fi

runs_list="$(printf '%s, ' "${times[@]}")"
runs_list="${runs_list%, }"
echo "=== STARTUP $profile median=${median}s (runs: $runs_list) ==="
if [ -n "$last_slowest" ]; then
  echo "=== STARTUP $profile slowest: $last_slowest ==="
fi
