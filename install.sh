#!/bin/sh
# UniEmacs 一键安装器（Linux / macOS / Android-Termux）
#
# 用法（一条命令）：
#   curl -fsSL https://raw.githubusercontent.com/ShineBreaker/UniEmacs/main/install.sh | sh
# 或克隆后：
#   sh install.sh
#
# 中国大陆网络（GitHub 常不可达）改用 Gitee 镜像：
#   curl -fsSL https://gitee.com/brokenshine/UniEmacs/raw/main/install.sh | sh -s -- --mirror gitee
#
# 选项：
#   --mirror <github|gitee>  仓库来源，默认 github；gitee 为国内镜像（自动同步）
#   --neomacs                用 Neomacs 做首次启动验证（默认用 GNU Emacs）
#   -h, --help               显示说明
#
# 做三件事：
#   1. 仓库 clone 到 ~/.config/emacs（桌面默认位置；已存在则 git pull）
#   2. 入口文件就位：仓库即默认位置，无需副本；Android 时复制到
#      Emacs 应用家目录（.emacs.d），Termux 惯例位置仓库本体不变
#   3. 首次启动验证：batch 加载默认档，失败给出诊断命令
#
# 幂等：重复运行安全。UNI_EMACS_REPO / repo-location.el 高级覆盖不受影响
# （early-init 的解析优先级里环境变量与 repo-location 仍高于本默认位置）。
set -eu

msg() { printf '\033[1;32m==>\033[0m %s\n' "$1"; }
die() {
	printf '\033[1;31m错误:\033[0m %s\n' "$1" >&2
	exit 1
}

usage() {
	cat <<'USAGE'
用法: install.sh [--mirror <github|gitee>] [--neomacs]

  --mirror <源>  仓库来源：github（默认）或 gitee（国内镜像，与主仓库自动同步）
  --neomacs      用 Neomacs 做首次启动验证（默认用 GNU Emacs）
  -h, --help     显示本说明

一条命令安装（需已装好 git 与 emacs）：
  curl -fsSL https://raw.githubusercontent.com/ShineBreaker/UniEmacs/main/install.sh | sh

国内网络：脚本地址换 Gitee，并用 sh -s -- 传参指定镜像：
  curl -fsSL https://gitee.com/brokenshine/UniEmacs/raw/main/install.sh | sh -s -- --mirror gitee
USAGE
}

# ── 参数 ────────────────────────────────────────────────────
# 仓库来源：默认 GitHub。国内走 Gitee 镜像（与主仓库自动同步），clone 与
# 后续 git pull 都落在镜像上。
# 前端：默认 GNU Emacs；--neomacs 切到 Neomacs（两者 --batch 语义对下方
# 显式 -l 的验证序列一致）。
MIRROR=github
FRONTEND=emacs
while [ $# -gt 0 ]; do
	case "$1" in
	--mirror)
		[ $# -ge 2 ] || die "--mirror 缺少取值（github 或 gitee）"
		MIRROR="$2"
		shift 2
		;;
	--mirror=*)
		MIRROR="${1#--mirror=}"
		shift
		;;
	--neomacs)
		FRONTEND=neomacs
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		usage >&2
		die "未知参数：$1"
		;;
	esac
done

case "$MIRROR" in
github) REPO_URL="https://github.com/ShineBreaker/UniEmacs.git" ;;
gitee) REPO_URL="https://gitee.com/brokenshine/UniEmacs.git" ;;
*) die "未知镜像：$MIRROR（可用：github / gitee）" ;;
esac

EMACS_BIN="$FRONTEND"

TARGET="${HOME}/.config/emacs"
ANDROID_EMACS_HOME="/data/data/org.gnu.emacs/files/.emacs.d"
TERMUX_REPO="/data/data/com.termux/files/home/.config/emacs"
REPO_TARGET="$TARGET"

# ── 前置检查 ────────────────────────────────────────────────
command -v git >/dev/null 2>&1 || die "需要 git（Termux: pkg install git）"
command -v "$EMACS_BIN" >/dev/null 2>&1 || die "需要 ${EMACS_BIN}（Termux 需同签名重签版，见 docs/mobile/README.md；用 Neomacs 时加 --neomacs）"

# ── 1. 仓库就位 ─────────────────────────────────────────────
if [ -d /data/data/org.gnu.emacs ]; then
	# Android：仓库本体只放在 Termux 家目录。Emacs 应用家目录只保存
	# 入口副本，因为两个应用的 UID 不同，不能在那里维护 .git。
	REPO_TARGET="$TERMUX_REPO"
	if [ -d "${REPO_TARGET}/.git" ]; then
		msg "Android：更新 Termux 仓库…"
		git -C "$REPO_TARGET" pull --ff-only
	elif [ -e "$REPO_TARGET" ] && [ ! -d "$REPO_TARGET" ]; then
		die "${REPO_TARGET} 存在但不是目录，请先处理"
	else
		msg "Android：克隆仓库到 Termux 家目录 ${REPO_TARGET}…"
		mkdir -p "$(dirname "$REPO_TARGET")"
		git clone --depth=1 "$REPO_URL" "$REPO_TARGET"
	fi
	msg "Android：入口文件复制到 Emacs 应用家目录…"
	mkdir -p "$ANDROID_EMACS_HOME"
	cp "${REPO_TARGET}/early-init.el" "${REPO_TARGET}/init.el" "$ANDROID_EMACS_HOME/"
else
	if [ -d "${REPO_TARGET}/.git" ]; then
		msg "仓库已存在，更新到最新…"
		git -C "$REPO_TARGET" pull --ff-only
	elif [ -e "$REPO_TARGET" ] && [ ! -d "$REPO_TARGET" ]; then
		die "${REPO_TARGET} 存在但不是目录，请先处理（它是 UniEmacs 的标准落点）"
	else
		msg "克隆 UniEmacs 到 ${REPO_TARGET}…"
		mkdir -p "$(dirname "$REPO_TARGET")"
		git clone --depth=1 "$REPO_URL" "$REPO_TARGET"
	fi
fi
# 桌面：~/.config/emacs 即仓库，入口即仓库文件，无需任何副本。

# ── 3. 首次启动验证 ─────────────────────────────────────────
msg "首次启动验证（首次会安装第三方包，可能 15–35 分钟，期间无输出属正常）…"
if UNI_EMACS_REPO="$REPO_TARGET" "$EMACS_BIN" --batch -q \
	-l "${REPO_TARGET}/early-init.el" -l "${REPO_TARGET}/init.el" \
	--eval '(message "INSTALL-VERIFY-OK")' </dev/null 2>&1 | tail -5; then
	:
fi
# 上面 tail -5 已把关键输出放行；用哨兵再判定一次。
if UNI_EMACS_REPO="$REPO_TARGET" "$EMACS_BIN" --batch -q \
	-l "${REPO_TARGET}/early-init.el" -l "${REPO_TARGET}/init.el" \
	--eval '(message "INSTALL-VERIFY-OK")' </dev/null 2>&1 |
	grep -q "INSTALL-VERIFY-OK"; then
	msg "安装完成。直接启动 ${EMACS_BIN} 即可（默认 standard 档）。"
	msg "切档：M-x self/set-profile；诊断：M-x self/deploy-diagnose"
else
	die "首次启动验证失败。运行 ${EMACS_BIN} 后 M-x self/deploy-diagnose 查看诊断，或重跑本脚本。"
fi
