# UniEmacs 手机（Android）指南

Android 原生 Emacs（GNU Emacs 30.2+，包名 `org.gnu.emacs`）上的部署与使用
指南。UniEmacs 在 Android 自动选用 `portable` 档（触屏优化），与桌面共用
同一份仓库、同一套模块（平台差异在模块内用 `self:android-p` 守卫，档位
划分见 `docs/architecture.md`）。

与 Emacs 同签名的 Termux 系 APK（主程序与插件）由独立仓库
[termux-emacs](https://github.com/ShineBreaker/termux-emacs) 产出（GitHub Action 自动重签发布），
机制见其 [docs/mechanism.md](https://github.com/ShineBreaker/termux-emacs/blob/main/docs/mechanism.md)。

## 0. 交互一览

纯触屏交互，组件用官方分层：

- **tool-bar**（底部，官方）按 buffer 上下文切换两套按钮（各 10 钮，单行不换行）：基础栏（速记/其他 buffer）= 修饰键栏开关、打开、保存、复制、粘贴、剪切、搜索、深浅主题、配置文件夹(dired)、剪贴板速存；org 笔记栏 = 修饰键栏开关、保存、撤销、重做、复制、粘贴、剪切、搜索、文档内导航（大纲/章节）、折叠/展开当前标题。图标为 [Papirus](https://github.com/PapirusDevelopmentTeam/papirus-icon-theme) symbolic 矢量 SVG（加载时按深浅主题重着色直渲，无 librsvg 构建回退中灰 PNG 兜底；`just icons` 幂等重建，上游 GPL-3.0，来源见 `data/icons/README.md`；复制剪切有选区作用于选区、无选区作用于当前行；撤销/重做在笔记栏有独立钮，modbar 的 `C-z`/`C-S-z` 同样可用）。
- **modifier-bar**（官方）承载修饰键（tap 后下一个输入带修饰），默认隐藏；首次点 tool-bar「修」钮时才启用并按主题重绘徽章。
- **mode-line** 承载命令入口与 buffer/窗口控制——命 打开触屏命令面板（含 M-x 入口；dired 下隐藏，给文件操作钮留宽）、寻 文档内导航、» which-key 翻页、换 切换缓冲区、✕ 关闭当前 buffer 及其窗口（仅剩主窗时只关 buffer）。
- **org buffer 局部钮**——「作」（操作面板：新笔记/收件箱/TODO/排程/截止/计时/插标题/移动/升降级/折叠/跳转/标签/链接）与「选」（expreg 语义扩选，连点 词→句→段 逐级扩大）；其余 text/prog buffer 同样带「选」。
- **折叠双击**——org（及 outline）标题行双击/短间隔连点两下切换子树展开与收起；普通正文双击仍按原有选词行为，点击链接/按钮不走此路径。
- **补全列表**（M-x/找文件/consult）——候选可直接点选（vertico-mouse，tap=选中，tap 输入区照常唤键盘）。
- **Flomo 速记首屏**（启动首屏）——纯内建顶栏（日期 + 问候 + 刷新/深浅色）与可写输入区，三颗速记大钮 [发送闪念]（`C-c C-c` 或钮，纯文本追加 inbox.org，不加载 org）/ [剪贴板速存] / [新长笔记]；扩展坞两行入口 [收件箱] [双链] [议程] / [命令面板] [Markdown] [EPUB] 与辅助 [笔记目录] [性能自检]，全部按需懒加载；下方为最近 5 条速记（点按跳到收件箱对应条目）与最近 4 篇笔记（目录一次 stat + 读前 4KB 标题，零 SQLite 开销）。

## 1. APK 选择

termux 版 Emacs 在 `https://ftp.gnu.org/gnu/emacs/android/termux/`（国内镜像：[阿里云](https://mirrors.aliyun.com/gnu/emacs/android/termux/)），文件名规则 `emacs-<版本>-<最低Android API>-<ABI>.apk`。现代 arm 手机选 `emacs-30.2-29-arm64-v8a.apk`（Android 10+）；ABI 与设备不符会导致子进程执行失败。termux 版与根目录独立版 Emacs **不能共存**，切换需先卸载。

## 2. Termux 签名兼容

机制：termux 版 Emacs 与 Termux 的 manifest 都声明 `sharedUserId`，Android 只给**同签名**的包分配同一 UID，Emacs 才能执行 Termux 内的程序（git 等）。F-Droid/Play/GitHub 版 Termux 签名各不相同，不能直接混用，也无法跨签名覆盖升级。**Termux 插件（Termux:API/Boot/Styling/Tasker/Widget 等）同样声明该属性，必须与主程序同一把签名**。机制详解见 [termux-emacs 的 mechanism.md](https://github.com/ShineBreaker/termux-emacs/blob/main/docs/mechanism.md)。

获取与 Emacs 同签名的 Termux 系 APK（主程序 + 插件）：

1. **termux-emacs 流水线产物（推荐）**：到 [termux-emacs Releases](https://github.com/ShineBreaker/termux-emacs/releases) 下载所需的 `*-emacs-signed.apk`（release tag 形如 `termux-api-v0.53.0`）。其 GitHub Action 每周自动检查上游新版，经官方 checksums 校验后用 Emacs 公开构建密钥重签、断言证书指纹再发布（已发布过的版本直接跳过）。没有所需版本时到其 Actions 页手动触发，或本地一条龙（该仓库的 `just all`，见其 README）。

2. **官方同签名版**：[SourceForge: android-ports-for-gnu-emacs](https://sourceforge.net/projects/android-ports-for-gnu-emacs/files/termux/) 的 `termux-app_apt-android-7-release_universal.apk`，无需任何签名操作，但版本较旧（不支持 Android 16），且不含插件。

3. **手动重签**：完整指南（密钥获取、签名命令参数、指纹校验、渠道选择）见 [termux-emacs 的 manual-resign.md](https://github.com/ShineBreaker/termux-emacs/blob/main/docs/manual-resign.md)。

安装（流程来自 [GNU 官方 README](https://ftp.gnu.org/gnu/emacs/android/README)）：

1. 备份并卸载已有的 Emacs 与 Termux（卸载会清数据目录）
2. **先**装 Termux（上述任一同签名版本）
3. **再**装 GNU termux 目录的 Emacs APK（顺序不能反）
4. 打开 Termux 执行 `pkg update && pkg upgrade`，之后 `pkg install git` 等即可在 Emacs 内使用

升级注意：重签版签名与官方不同，无法从 F-Droid/Play 覆盖升级，只能用新版本 APK 重签后覆盖安装（本仓库流水线每周跟进上游预览版，已发布版本自动跳过）。

装好后在 Emacs 侧无需额外配置：本配置 `early-init.el` 已按官方建议把 `/data/data/com.termux/files/usr/bin` 注入 `PATH`/`exec-path`。**不要设置 `LD_LIBRARY_PATH`**（官方 README 明确旧 FAQ 的该建议是错的，会导致系统库与 Termux 库冲突）。上述流程未在本机真机实测，装完后按 §7 清单验证。

## 3. 权限

**存储**：未授予时启动 Flomo 速记首屏顶部会出现可点警示行，点按弹出官方授权面板（「所有文件访问」或按目录授权到 `/content/storage/`）；也可随时 `M-x self/android-request-storage-access`。手动路径：设置 → 特殊应用访问 → 所有文件访问 → 授予 Emacs。授予后 `/storage/emulated/0/`（= `/sdcard/`）可 POSIX 直读直写。未授予时 org 目录静默回退到 Emacs 私有目录（能写但不在 Syncthing 同步范围）。

**通知**：议程提醒走系统通知（`android-notifications-notify`，org agenda 的 deadline/scheduled/时间戳到点项在 agenda 加载时建表、每次刷新重建）。Android 13+ 首次弹通知时系统会询问是否允许；进程被系统杀掉则提醒失效（Emacs 靠常驻通知保命，存活率尚可但不保证）。

## 4. 部署

部署是**两处位置、各放各的（缺一不可）**：

- **仓库本体**：clone 到 Termux home 的 `~/.config/emacs`（= `/data/data/com.termux/files/home/.config/emacs`）——core/、modules/、profiles/ 与 git 都在这。
- **入口两文件的副本**：放 Emacs 应用自己家目录的 `.emacs.d`（= `/data/data/org.gnu.emacs/files/.emacs.d/`）——Android 原生 Emacs 只读自己家目录下的 init，**不会**自动读 Termux 目录；副本里 `early-init.el` 的探测逻辑负责把加载位置重定向到 Termux 仓库。

```sh
# Termux 中执行（国内网络把地址换成 https://gitee.com/brokenshine/UniEmacs.git）
git clone https://github.com/ShineBreaker/UniEmacs.git ~/.config/emacs
mkdir -p /data/data/org.gnu.emacs/files/.emacs.d
cp ~/.config/emacs/early-init.el ~/.config/emacs/init.el \
   /data/data/org.gnu.emacs/files/.emacs.d/
```

加载链路：Emacs home 的 `early-init.el` 探测到 Termux 仓库后重定向 `user-emacs-directory` 并加载仓库版本；`init.el` 的加载位置虽不随重定向变化（Emacs 机制，已实测），但此时 `user-emacs-directory` 已指向仓库，require 的即 Termux 仓库中的 modules。两个入口文件更新后需重新复制。注意上面「Emacs home」指 Emacs 应用家目录（`/data/data/org.gnu.emacs/files/`），不是 Termux home；且 Emacs 的 XDG 规则下，若该家目录里同时存在 `.config/emacs/`，它会优先于 `.emacs.d/`——配置没生效时先检查这一点。

数据均不进仓库（`self:data-home`：Android = Termux home，桌面沙箱 = HOME，见 `core/self-lib.el`）：

| 落点 | Android 路径 |
| --- | --- |
| 插件缓存（elpaca） | `~/.cache/emacs/elpaca/` |
| org-roam 数据库 | `~/.cache/emacs/org-roam.db` |
| 持久化状态（recentf/savehist/saveplace/主题状态） | `~/.local/state/emacs/` |

在 Termux 里安装 Termux 版 Emacs（`pkg install emacs`）时，它会按 XDG 惯例直接加载 `~/.config/emacs` 的同一套配置（触屏特化自动跳过：Termux 里 `system-type` 非 android）——手机上两版 Emacs 共用配置，后续可按需调优。

### 排查

启动报错或行为异常时，先在 Emacs 里执行 `M-x self/deploy-diagnose`：它会弹出 buffer 列出部署链路各环节状态（`self:repo` 解析、仓库三目录、load-path、包后端、git/rg/sqlite3 可用性、Termux home 可访问性与 Termux bin 存在性、外部存储权限）并给出结论与修复指引。init 加载失败的报错信息本身也会带根因结论。

### 依赖一键补全

先装 Termux 基础依赖：`pkg install git`（clone 仓库用）。然后在本仓库目录执行 `just emacs`，一键补全全部配置侧依赖（Termux 包 → 字体 → 图标 → 插件预构建）；其中 `just termux-deps` 单独负责 Termux 包安装（桌面环境自动跳过）：

```sh
just emacs    # termux-deps → font → icons → packages，一条命令补全
```

- `just termux-deps`：Termux 里安装配置侧依赖包 `curl unzip fontconfig emacs git sqlite ripgrep`（包名已按 termux-packages 源核实；curl/sqlite 为 libcurl/libsqlite 子包，sqlite3 无独立包）
- `just font`：下载 [Maple Mono NF CN](https://github.com/subframe7536/maple-font)（中英等宽主字体）→ Android 装到 Emacs home 的 `fonts/`（sfnt-android 启动时枚举，装后重启 Emacs 生效），桌面装到 fontconfig 用户目录；已装则跳过
- `just icons`：生成 tool-bar 图标（Papirus symbolic SVG + 72px PNG 兜底，`data/icons/` 已随仓库分发，真机无需执行；缺失时在装有 librsvg `rsvg-convert` 的桌面重建）
- `just packages`：跑一遍完整 init 预构建全部插件（真机默认 portable 档，缓存进真实 HOME；桌面进 `.sandbox/` 隔离）

首次启动插件装包（非 Guix 环境走 elpaca）耗时数分钟。org 笔记目录：配置探测 `/storage/emulated/0/Data/Syncthing/notebook/org/`，存在则使用；不存在则回退 Emacs 私有目录（桌面沙箱全功能测试用）。

## 5. org-roam 首次建库

```elisp
M-x org-roam-db-sync   ; 从 org 文件重建 db（db 在缓存区，不随 Syncthing 同步）
```

## 6. 镜像源

- ELPA/MELPA：默认 TUNA，改 `core/self-package.el` 里的 `self:elpa-mirror`（`'tuna` / `'ustc` / `nil` 官方）。
- GitHub 代理：`self:github-proxy`（默认 nil 直连；作用于 elpaca bootstrap 脚本下载）。
- 插件版本 pin：elpaca lockfile（`data/elpaca-lockfile.el`，随仓库提交；生成与更新流程见 `core/self-package.el` 注释）。

## 7. 验证清单（真机执行）

```elisp
(eq system-type 'android)        ; => t
(window-system)                  ; => android
(executable-find "git")          ; Termux 协作是否生效
(native-comp-available-p)        ; 预计 nil，配置不依赖 .eln
(executable-find "sqlite3")      ; org-roam 依赖（CLI 后端，非内置模块）
(self/perf-report)               ; 关键路径耗时实测（列笔记目录/速记最近笔记/模块耗时）
```

行为回归：

- 速记首屏「命令面板」的「搜索」或工具栏「搜」→ 默认检索目录应为 org 根而非共享存储根（后者全盘扫描分钟级）。
- 编辑文件不保存直接切后台 ≥30s → 回来后文件已自动落盘（`auto-save-visited-mode`）。
- `M-x self/deploy-diagnose` → 「sqlite3 CLI 可用」「ripgrep (rg) 可用」行显示路径；「外部存储权限」行显示已授予/未授予；「Termux home 可访问」「Termux bin 存在」行均为 t。
- 未授予存储权限时重启 → Flomo 速记首屏顶部出现「未授予存储权限」警示行，点按弹出授权面板。
- agenda 含今日带时刻的 SCHEDULED/DEADLINE 条目 → 到点弹系统通知（通知栏可见，点击回 Emacs）。
- 浏览器分享 `org-protocol://capture?url=...&title=...&body=...` 到 Emacs → 直接落 inbox（`kp` 模板，不弹编辑）。
- eww 打开网页 → mode-line 出现「退」「外」两钮；「外」把当前页交给系统浏览器。
- 「命」→ 触屏命令面板（含 M-x 入口）/「开」→ 文件列表 → 候选项 tap 直接选中（不再无响应）；点选后不额外弹键盘，点输入行才唤键盘。
- modbar 依次点 Ctrl、z → 撤销一步（undo-only 到最早即停，不反向）；Ctrl+Shift+z → 重做。
- org buffer → mode-line 出现「作」「选」两钮：「作」弹操作面板，点「TODO 循环」等直接作用于源 buffer；「选」在词上连点逐级扩选。
- 「作」→「排程/截止」→ 弹出日期选择：日历 tap 与 `+3d`/`tomorrow` 式键盘输入都可用，任一能完成即算通过。
- 速记首屏点「新长笔记」→ 不出现抓笔记模板选择面板，直接进入空白 org buffer 并弹键盘；输入首行并保存后回速记首屏，刷新后最近笔记显示该首行（无 `#+title:` 回退首行）。
- 速记首屏点「收件箱」→ 打开 inbox.org 光标定位末尾并弹键盘，可直接续写；Android 档 `org-capture-templates` 不再注册可见的 `ki/kd/ke/kr` 模板，但工具栏「速」剪贴板速存（`kq`）与协议分享（`kp`）仍可直接落 inbox。
- org 标题行双击/连点两下 → 子树展开，再次双击收起；普通正文双击仍选词；点击标题内链接/按钮行为不变。
- org buffer 底部工具条切到笔记栏（含撤/重/纲/折 等 10 钮），速记首屏与其他 buffer 用基础栏（含开/存 等 10 钮）；两套各 10 钮在手机上保持单行不换行；「折」切换当前标题或全局折叠；「纲」打开文档内导航；点「色」后两套工具条图标均按新主题色重着色。
- 新笔记/收件箱入口集中在速记首屏扩展坞与 org「作」面板；面板还可用计时（开始/停止/跳转）按钮并保留原 TODO/排程/折叠/标签/链接操作，并补齐查双链/反向链接/插双链/今日议程。

## 8. 常见问题

- **安装报 `INSTALL_FAILED_SHARED_USER_INCOMPATIBLE`**：设备上有包占着 `com.termux` 共享用户且签名不同，最常见原因是 **Termux 插件残留**（Termux:API/Widget/Boot/Float 同样声明 `sharedUserId="com.termux"`，只卸主应用不够）。把 Termux 系应用全部卸载（必要时重启手机），再按先 Termux 后 Emacs 的顺序安装。插件请用 [termux-emacs](https://github.com/ShineBreaker/termux-emacs) 的重签版（与主程序同签名）。
- **虚拟键盘遮挡**：tap 任意处唤出（`touch-screen-display-keyboard t`）；键盘与 magit/transient 的冲突已知，portable 档不装 magit。
- **启动后无响应/卡死**：先看 echo area 与 `*Warnings*`（`⛔ Error (use-package <模块>/<阶段>)` 直接指明出错模块与阶段）。疑似 org-roam 库卡住时，在 Termux 里三件套取证：
  ```sh
  ps -ef | grep -E "emacs|sqlite3"   # 残留 sqlite3 子进程 = 持库锁
  ls -la ~/.cache/emacs/             # org-roam.db-journal 存在 = 写事务未提交
  top -n 1 | head                     # emacs CPU 满载 = elisp 长计算
  ```
  库损坏或锁死时删 `~/.cache/emacs/org-roam.db` 重建：保存笔记后自动增量补录，或 `M-x org-roam-db-sync` 手动全量（有进度、可预期）。
- **后台被杀**：系统设置中锁定后台 / 关闭对 Emacs 的电池优化；厂商定制系统的额外限制见 [dontkillmyapp.com](https://dontkillmyapp.com/)。
- **Termux 子进程被周期性杀掉（Android 12+）**：系统「幽灵进程杀手」每 5 分钟检查并终止 CPU 占用最高的后台子进程——elpaca 的 git、org-roam 的 sqlite3 CLI、consult-ripgrep 都可能中招（表现为间歇性失败、db 查询报错）。用 adb 关闭（手机开启「USB 调试」后在电脑执行）：
  ```sh
  adb shell "settings put global settings_enable_monitor_phantom_procs false"
  ```
- **init 出错无法启动（官方逃生通道）**：Android 无命令行参数，可用系统设置里 Emacs 的偏好设置界面以 `--quick`（跳过 init）或 `--debug-init` 启动（Android 7+：设置 → 应用 → Emacs 的应用信息页入口；旧系统：桌面「Emacs options」图标，因厂商而异）。若报转储文件（dump file）损坏，同一界面可删除 Emacs 文件目录中的转储文件修复；也可用任意文件管理器经 Emacs 导出的 documents provider 直接改名/删除 init 文件。
- **从其他 app 打开文件**：系统把文件作为启动参数交给 Emacs；手机端不常驻 emacsclient server，每次打开应用都是冷启动。
- **从浏览器/其他 app 分享链接进 Emacs**：wrapper 同时注册了 `org-protocol://` handler；分享到 `org-protocol://capture?url=...&title=...&body=...` 直接落入 inbox（`kp` 模板，不弹编辑）。手机端不常驻 server，协议在 Emacs 启动/会话内处理。分享纯文本时标题取正文首行。
- **按音量键没有调音量**：Emacs 默认把音量下键留作「无键盘 quit」——键盘忙碌/卡死时双击音量下键可中断（`android-quit-keycode` 可换键）。想让音量键恢复正常调音量，设 `(setq android-pass-multimedia-buttons-to-system t)`（代价：失去该 quit 兜底）。
- **想授予 Emacs 某个目录而非整个存储**：`M-x android-request-directory-access`（内置命令）调系统文件选择器，授权目录挂在 `/content/storage/` 下。
- **底部栏切换闪动**：切换会重算 frame 布局，若真机上明显需迭代。

## 9. 桌面开发期验证（沙箱，不污染真实配置）

```sh
just verify       # 启动后路径探针（portable 档）+ 图标字形覆盖 + 四档沙箱冒烟
just compile      # 全模块 byte-compile 零警告（须先加载完整配置，否则误报）
just probe        # 只跑启动后路径探针
just glyph-check  # 只做图标字形覆盖检查（无 Maple 字体时跳过）
```

等价的原理命令与手机比例（18:9 ≈ 40×80）排版校验：

```sh
# 加载冒烟测试
HOME=$(pwd)/.sandbox UNI_EMACS_PROFILE=portable emacs --batch -q \
  -l early-init.el -l init.el </dev/null

# 启动后路径探针（Flomo 首屏 / 图标资产 / tool-bar 安装，batch 冒烟不覆盖）
HOME=$(pwd)/.sandbox emacs --batch -q -l scripts/verify-probe.el </dev/null

# byte-compile 单模块（必须先加载完整配置，否则误报）
HOME=$(pwd)/.sandbox UNI_EMACS_PROFILE=portable emacs --batch -q \
  -l early-init.el -l init.el \
  --eval '(byte-compile-file "modules/touch/self-<名>.el")'

# 手机比例排版校验
tmux new-session -d -s mob -x 40 -y 80
tmux send-keys -t mob \
  "HOME=$(pwd)/.sandbox TERM=xterm-256color UNI_EMACS_PROFILE=portable emacs -nw" Enter
```

Android 特化全部在 `(when self:android-p …)` 守卫内，桌面加载自动跳过；探针覆盖的正是这些被跳过的路径中桌面可达的部分（触屏交互归 §7 真机清单）。
