# UniEmacs 架构设计

> 版本 v0.5（2026-11-12）。改架构先改本文档与 AGENTS.md。

## 1. 目标与四档语义

UniEmacs 把桌面端与手机端两份独立配置统一为单一代码库。四档不是四套配置，而是同一份代码库上的四个**模块清单**：

| 档位       | 定位                                           | 功能水平                                                                                                                                     | 第三方包          |
| ---------- | ---------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- | ----------------- |
| `minimal`  | 全配置的底座，强调可调试性                     | 对标 nano / 未大量配置的 nvim、helix                                                                                                         | **零**（纯内建）  |
| `portable` | Android 原生 Emacs 触屏                        | 触屏交互、tool-bar、移动端 Org/Roam、阅读                                                                                                    | 按环境（Guix / elpaca，见下） |
| `standard` | 桌面全量：增强的完整 Emacs 体验                | 重点是学习与掌握 **Emacs 独有特性**：窄化/寄存器/键盘宏/矩形/间接缓冲/Ediff/Sexp 导航等内建机制全开并中文导航化；编程栈、知识库、daemon 齐备 | 按环境（Guix / elpaca，见下） |
| `ide`      | 对齐 IntelliJ IDEA（Windows 键图 + New UI） | minimal 底座 + 桌面共享能力层 + Treemacs 项目树 / 命令面板 / 可点击面包屑 / 行内 blame / 鼠标平权层 + **IDEA Windows 键图与 New UI Dark**。不加载 standard 体验层（roam/dashboard/discover/keys-desktop）。对照见 [ide-intellij.md](ide-intellij.md) | 按环境（Guix / elpaca，见下） |

第三方包后端由**环境**决定，不是档位：Guix 环境走 profile 校验（`just` 只验不装），非 Guix 环境（Windows / 通用 Linux / Android）经 elpaca 安装，详见 §4。

四档共享 `core/`（基础设施）与 `modules/`（全部功能模块）。档间差异只体现在 `profiles/<档>.el` 勾选了哪些模块、声明了哪些包。

此外有一层非档位的**个人可选层**：agenote、Superchat、Agent Shell/DSH/Guix、Jupyter 与 Neomacs 适配等偏个人或重型模块集中在 `modules/personal/`，由 `profiles/personal.el` 声明包清单（`self:personal-packages`）与加载序列；`standard` 与 `ide` 在文件末尾调用 `self/load-personal-layer`，按「环境变量 `UNI_EMACS_PERSONAL`（1 开 / 0 关）→ `personal.el` 开关文件 → 自动探测（桌面档且个人包已存在才开）」决定是否加载，全新安装默认不拉起。`M-x self/toggle-personal-modules` 切换开关，下次启动生效。

两个桌面档的定位分野是**不同的目标体验**，不是功能强弱：

- `standard` 面向「把 Emacs 当 Emacs 用」：用内建补全栈（flex + 竖排带注释候选窗 + 幽灵文本）、Dired 文件面板，并通过 `self-discover` 模块把窄化、寄存器、矩形、kmacro、间接缓冲、Ediff、hi-lock、递归 minibuffer 这类 Emacs 独门机制显式化——默认键位原样再登记换中文提示与帮助页条目，用户在 <f1> ? 速查表和 which-key 弹窗里就能把它们学完。
- `ide` 面向「从 IntelliJ IDEA 迁过来」：键图用 IDEA 的 Windows / Linux 默认方案，外观用 2023+ New UI 的 Dark / Islands（编辑区浮在更暗的画布上、顶栏、状态栏）。左树、标签、可点击面包屑、行内 blame、命令面板和鼠标平权（Ctrl+点击跳定义/引用、悬停文档、Shift+滚轮横滚、标签右键菜单、行槽断点/折叠、代码右键）由 `modules/ide/` 承担。键位对照与做不到的地方见 [ide-intellij.md](ide-intellij.md)。

`ide` 与 `standard` 共用 `minimal` 底座与桌面共享能力层，但不再把 `standard` 的完整清单当超集：`ide.el` 只勾选 IDE 实际需要的模块，末端追加 `modules/ide/` 层完成覆写（三槽位 display-buffer 契约、corfu 栈接管行内补全、可点击面包屑接管 header-line、鼠标层接管点击/悬停/滚轮语义，最后由 `self-ide-keys` 把日常键收成 IDEA Windows 键图）。standard 档保持语法可读优先；ide 档允许更复杂的实现。

### 设计原则（按优先级）

1. **可读性优先**：代码第一属性是易读、易写、易调试——目标读者是只认识 `defun`/`setq`/`let`/`dolist`/`use-package` 的 Elisp 入门者。省几行的高阶写法（`cl-loop` 解构、`pcase-let` 反引号、多层 lambda 嵌套、宏封装少量重复）一律降级为平铺直白写法；函数体预算 ~40 行，超了就拆具名辅助函数。规范全文见 `AGENTS.md` §3「可读性公约」，它是本仓库优先级最高的编码规范。
2. **单一真相源**：同一概念只允许一处定义；跨模块共享变量归 `core/self-lib.el` 或首个消费模块，其余文件一律不带值 `defvar` / `declare-function`。
3. **档位靠清单而非分支**：档间差异只在 `profiles/` 勾选模块；模块内用 `self:android-p` 等平台谓词守卫平台差异，禁止按 `self:profile` 自我裁剪。

## 2. 目录结构

```
UniEmacs/
├── early-init.el         # 入口①：启动期优化 + 仓库定位 / Android 重定向 + profile 解析
├── init.el               # 入口②：引导加载
├── core/
│   ├── self-lib.el       #   平台谓词、路径常量、profile 解析结果、加载辅助
│   └── self-package.el   #   包后端抽象（guix 校验 / elpaca 安装）
├── modules/              # 功能模块按域归档（require 语义与目录无关）
│   ├── base/             #   共用底座：session / keys / debug / editing / editing-ext / completion / bootstrap
│   ├── ui/               #   视觉层：theme / modeline / tabline / windowing / dashboard / help-zh
│   ├── touch/            #   触屏层：glyph / ui-touch / touch / dired-touch / flomo / touch-completion / bar / markdown / reading / misc
│   ├── org/              #   Org 知识栈：org / roam
│   ├── prog/             #   编程栈：prog / langs / project / vcs / terminal
│   ├── desktop/          #   桌面运行环境：daemon / discover / keys-desktop
│   ├── ide/              #   IDE 档层：chrome / panel / slots / completion / mouse / blame / keys
│   └── personal/         #   个人可选层：agenote / apps / superchat / jupyter / neomacs
├── profiles/
│   ├── minimal.el        #   档清单 = 包声明 + require 序列 + 档内覆写
│   ├── portable.el
│   ├── standard.el
│   ├── ide.el
│   └── personal.el       #   个人可选层包清单与 require（非独立档位）
├── data/                 # 静态数据：翻译表、图标资产（便携包另带 data/fonts/）
├── scripts/              # 运维脚本（验证脚本）
├── docs/                 # 设计文档（本文件等）
│   ├── mobile/           #   手机部署指南
│   ├── windows/          #   Windows 使用与便携包指南
│   ├── platform-matrix.md #  平台分支矩阵
│   ├── ide-intellij.md    #  IDE 档与 IDEA 的键位 / 外观对照
│   └── china.md           #  中国大陆网络使用指南
├── justfile              # 本机命令入口
└── manifest.scm          # Guix 开发环境声明（direnv use guix）
```

## 3. 启动链路

```
emacs
 └─ early-init.el          ① 通用优化：GC 阈值拉高、file-name-handler-alist 置空、
   │                          frame 参数抑制、package-enable-at-startup=nil
   │                        ② 仓库定位 + Android 重定向：确定 self:repo；Android 部署把
   │                          user-emacs-directory 重定向到仓库、Termux bin 注入 exec-path
   │                        ③ 解析 self:profile：UNI_EMACS_PROFILE → 家目录 profile.el
   │                           → android→portable → 默认 standard
   │                          （平台常量 self:android-p 等在 core/self-lib.el 定义，非此处）
 └─ init.el
   ├─ load-path += core/ modules/<八域>/ profiles/
   ├─ (require 'self-lib)          路径常量、谓词、self/load-profile
   ├─ (require 'self-package)      检测后端；暂不安装
   └─ (self/load-profile self:profile)
       └─ load profiles/<档>.el    声明 self:profile-packages → self/package-ensure
                                   按序 require modules/；standard/ide 末尾按开关调
                                   self/load-personal-layer 追加 profiles/personal.el
```

关键不变量：**任何一档都要求 core/ 先就绪，modules/ 只做被勾选的加载，profile 文件是唯一知道"本档要什么"的地方**。

## 4. 包后端抽象

```
self-package 检测顺序（self/package--guix-emacs-p，任一命中即 guix）：
  ① 可执行文件真实路径在 /gnu/store 下（强信号）
  ② locate-library 命中 guix-emacs 库（强信号）
  ③ EMACSLOADPATH 非空（弱兜底：别的工具也会设它）→ backend=guix
    └─ 行为：逐个验证 profile 声明包可 locate，缺失 push 警告列表，启动末统一提示
  其余环境（Android/通用发行版）→ backend=elpaca
    └─ 行为：bootstrap elpaca（镜像可配）→ 对声明包排队安装 → elpaca-wait 收口
           版本 pin 走 elpaca lockfile（elpaca-write-lock-file 产物入库）
```

- 模块体内 `use-package` 永不写 `:ensure` 系关键字。
- 镜像配置沿用三层模型（ELPA 归档镜像 + recipe 仓库镜像 + 可选 GitHub 代理），变量名统一为 `self:elpa-mirror` / `self:github-proxy`。

## 5. 模块划分方案

移植原则是**功能内聚**：一份配置中的同一功能域尽量进同一个模块，平台差异在模块内用谓词守卫（全量分支矩阵与 `;; Platform:` 标记约定见 [platform-matrix.md](platform-matrix.md)）。`modules/` 按域分八个子目录归档（其中 `personal/` 是可选个人层）——目录只是分类归属，`require 'self-<名>` 的语义与目录无关；**共享度优先**：同一概念只允许一处定义（变量真相源归 `core/self-lib.el` 或首个消费模块，其余文件一律不带值 `defvar` / `declare-function`），重复实现一经发现立即收敛。

### 5.1 `modules/base/` —— 共用底座（minimal 只加载 session/keys/debug/editing/completion 五个纯内建模块）

| 模块             | 内容                                             | 来源域              |
| ---------------- | ------------------------------------------------ | ------------------- |
| `self-session`   | 持久化（recentf/savehist/saveplace）、失焦自动保存、auto-revert、备份策略 | startup/core-behavior |
| `self-bootstrap` | 首次启动后台补全字体/语法库（minimal 刻意不含外部命令，不加载）；just font/grammars 的单一真相源 | justfile 配置依赖组 |
| `self-editing`   | 纯内建编辑底座：缩进、软换行、DWIM、快速插入、关闭文件重开、内建文本变换 | editing（基础子集） |
| `self-editing-ext` | 第三方编辑增强与键位（editorconfig、indent-bars、multiple-cursors、tempel 等）及 Eglot 重命名接入；minimal 不加载 | editing（第三方增强） |
| `self-debug`     | 纯内建调试工具箱（C-c D）：断点、单步、profiler、模块诊断与二分排障 | 调试与可观测性 |
| `self-keys`      | `self/bind` 键位声明机制 + 顶层前缀声明          | keys-completion（机制层） |
| `self-completion`| 纯内建补全基座：flex 匹配、竖排带注释候选窗、行内幽灵文本、isearch IDE 化、回显降噪 | completion（内建基座）|

### 5.2 `modules/ui/` —— 视觉层

| 模块             | 档位               | 内容                                             |
| ---------------- | ------------------ | ------------------------------------------------ |
| `self-theme`     | standard, portable, ide | modus 主题 + D-Bus 深浅色 + 字体                 |
| `self-modeline`  | standard, ide           | 桌面自研 modeline（缓存/分段/调度）              |
| `self-tabline`   | standard, ide           | per-frame buffer 标签                            |
| `self-windowing` | standard, ide           | display-buffer 路由、窗口面板布局                |
| `self-dashboard` | standard           | 桌面欢迎屏：启动路由、版心排版、导航仪表盘、agenda 单次缓存 |
| `self-help-zh`   | standard, portable, ide | 帮助系统/右键菜单/which-key 中文化（含触屏分页） |

### 5.3 `modules/touch/` —— 触屏层（portable 为主）

| 模块            | 档位               | 内容                                                    |
| --------------- | ------------------ | ------------------------------------------------------- |
| `self-glyph`    | portable, standard, ide | 图标资产加载、NF 字形降级唯一入口                       |
| `self-ui-touch` | portable           | 移动端 UI（mode-line 按钮、配色状态、Android 落盘兜底） |
| `self-touch-completion` | portable | Android 第三方补全栈（vertico/orderless/marginalia/consult）与触屏命令面板 |
| `self-touch`    | portable           | 触屏交互（tap/选择/键盘联动、标题双击折叠、存储权限）   |
| `self-bar`      | portable           | tool-bar 基础/org 笔记上下文按钮、modifier-bar 按钮管线 |
| `self-markdown` | portable           | 触屏 markdown UX（桌面由 self-langs 管 markdown-mode）  |
| `self-reading`  | portable           | nov/阅读辅助                                            |
| `self-misc`     | portable           | Android 杂项（分享入库、agenda 提醒等）                 |
| `self-dired-touch` | portable        | 移动端目录浏览器：顶栏导航、语义图标、标题与日期、触屏操作卡 |
| `self-flomo`    | portable           | 移动端首屏：纯内建 Flomo 速记、标签筛选、最近笔记与 2×3 扩展坞 |

### 5.4 `modules/org/` —— Org 知识栈

| 模块           | 档位               | 内容                                    |
| -------------- | ------------------ | --------------------------------------- |
| `self-org`     | portable, standard, ide | org 基础、新笔记/收件箱直达、Android 隐藏模板装配、agenda 基线 |
| `self-roam`    | portable, standard | org-roam（Android 降额策略内守卫）      |

### 5.5 `modules/prog/` —— 编程与项目栈（standard 为主）

| 模块            | 档位          | 内容                                                                            |
| --------------- | ------------- | ------------------------------------------------------------------------------- |
| `self-prog`     | standard, ide | tree-sitter、eglot、flymake、apheleia 格式化                                    |
| `self-langs`    | standard, ide | 各语言 mode 注册（fish/kdl/nix/zig/gdscript/markdown 等）与 arei Scheme 染色    |
| `self-project`  | standard, ide | project.el、目录树、项目导航                                                    |
| `self-vcs`      | standard, ide | magit/forge/diff-hl、git 状态展示                                               |
| `self-terminal` | standard, ide | ghostel 终端面板 + GIT_EDITOR 导出                                              |

### 5.6 `modules/desktop/` —— 桌面运行环境（standard 为主）

| 模块                | 档位          | 内容                                                                                                                               |
| ------------------- | ------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `self-daemon`       | standard, ide | server-mode、daemon 预热、client 帧行为                                                                                            |
| `self-discover`     | standard      | Emacs 独门特性发现层：窄化/寄存器/矩形/键盘宏/间接缓冲/Sexp/Ediff/hi-lock/递归 minibuffer 的内建键位再声明与行为开关（零三方依赖） |
| `self-keys-desktop` | standard      | 桌面键位表（C-hjkl 移动、IDE 直达键、面板切换）；机制层在 self-keys                                                                |

### 5.7 `modules/ide/` —— ide 档专属层（minimal 底座与桌面共享能力层之上的覆写/新增）

| 模块                  | 档位  | 内容                                       |
| --------------------- | ----- | ------------------------------------------ |
| `self-ide-chrome`     | ide   | IDEA New UI Dark / Islands 配色与顶栏、绝对行号、可点击面包屑（header-line 键图按段跳转）、标签 Git/诊断着色、裁 menu/tool-bar、frame 标题、colorful-mode；内边距写入 default-frame-alist 并挂 after-make-frame-functions。字体沿用全局 Maple，本档不换家族 |
| `self-ide-panel`      | ide   | Treemacs 左侧项目树（nerd-icons/deferred git/follow/tag-follow），打开面板时刷新一次补偿 filewatch；双击标签按 per-frame 快照精确恢复左树/底槽；C-b 等键随后由 self-ide-keys 改成 IDEA 语义 |
| `self-ide-slots`      | ide   | 三槽位窗口契约（左树/底面板/编辑区）：display-buffer-alist 声明层+兜底层，未声明 buffer 一律进底槽 |
| `self-ide-completion` | ide   | vertico/orderless/marginalia/consult/embark 命令面板栈 + corfu/kind-icon/cape/eldoc-box 行内补全；关闭 completion-preview；C-S-o/M-s p 接管为 consult-imenu/consult-ripgrep；向 daemon 预热队列追加 vertico/consult/corfu/treemacs |
| `self-ide-mouse`      | ide   | 鼠标平权层：Ctrl+点击跳定义、Ctrl+Meta+点击跳引用、鼠标静止 0.7s 触发 eldoc-box 文档浮窗、Shift+滚轮横滚、窗口分隔线拖拽、标签右键菜单与 Shift+滚轮切标签、gutter 单击断点/Shift 或双击折叠（prog-mode 启用 hs-minor-mode）、prog buffer 右键「代码」子菜单（:keys 动态查 IDEA 键图） |
| `self-ide-blame`      | ide   | 行内 Git blame（idle 防抖 + 异步 porcelain + 行尾 overlay）；当前行有 Flymake 诊断时让位不渲染 |
| `self-ide-keys`       | ide   | IDEA Windows / Linux 默认键图（最后加载）；自带帮助/右键/配置入口与 C-hjkl、C-z/C-/ 等基础直达键，不再依赖 self-keys-desktop。双击 Shift、Ctrl+G、无选区的 Ctrl+C/X 等缺口见 [ide-intellij.md](ide-intellij.md) |

### 5.8 `modules/personal/` —— 个人可选层（standard/ide 按开关追加，非档位）

| 模块            | 归属     | 内容                                                                  |
| --------------- | -------- | --------------------------------------------------------------------- |
| `self-agenote`  | personal | agenote 知识库适配、经验卡采集模板与 C-c o k 键位                     |
| `self-apps`     | personal | Agent Shell / dsh-emacs / 内置游戏 / Emacs-Guix 界面集成              |
| `self-superchat`| personal | Superchat Agent 循环接入（本机 magpie 网关与 pi models.json）         |
| `self-jupyter`  | personal | Jupyter 内核 REPL（C-c j）与 Org Babel `jupyter-python`               |
| `self-neomacs`  | personal | Neomacs GPU 前端专属适配；GNU Emacs 下整模块空转                      |


模块清单是演进式的：移植时发现更合理的边界就拆/并，同步更新本表与目录归属。

## 6. 部署模型

- **桌面（标准路径）**：`install.sh` 把仓库 clone 到 `~/.config/emacs/` 本身——入口即仓库文件，零副本零配置（early-init 解析第 3b 优先级直接命中）。**分体路径**：仓库 clone 到任意位置，`~/.config/emacs/`（或 `~/.emacs.d/`）放 `early-init.el` + `init.el` 两个入口副本（或软链），仓库位置用 `UNI_EMACS_REPO` 环境变量或家目录下 `repo-location.el`（`(setq self:repo "...")`）告知入口。代码经 load-path 从仓库加载，桌面**不**重定向 `user-emacs-directory`（重定向只在 Android 分支发生），状态统一进 `self:var-directory`，仓库保持只读源码身份。Guix 继续管包。
- **Android**：入口两文件复制到 Emacs 的 `~/.emacs.d`，仓库 clone 在 Termux home，重定向后全部从仓库加载——沿用在真机上已验证的转发模型；Termux 需为与 Emacs 同签名的重签版，完整安装流程与真机验证清单见 `docs/mobile/README.md`。
- **状态隔离**：缓存/持久化统一进 `self:var-directory`（XDG state 语义），仓库目录保持只读源码身份。
- **手机基建**：与 Emacs 同签名的 Termux 系 APK（主程序 + 插件）由独立仓库 [termux-emacs](https://github.com/ShineBreaker/termux-emacs) 产出（官方公开密钥重签 + CI 自动发布）；`early-init.el` 的 Android 分支把 Termux bin 注入 `exec-path`/`PATH`（Emacs 才能执行 Termux 内的 git/rg/sqlite3）。手机安装与验证见 `docs/mobile/README.md`。

## 7. 移植阶段规划

| 阶段 | 内容                                                                            | 产出                 |
| ---- | ------------------------------------------------------------------------------- | -------------------- |
| P0   | 规矩与环境（本文档、AGENTS、manifest.scm）                                      | 可工作的开发环境     |
| P1   | core 脚手架（early-init/init/self-lib/self-package）+ 四 profile 骨架           | minimal 档冒烟可启动 |
| P2   | 底座模块移植（session/editing/keys/completion）                                 | minimal 档功能完整   |
| P3   | 移动端模块移植（glyph/ui-touch/touch/bar/org/roam/dashboard/reading/markdown）  | portable 档全绿      |
| P4   | 桌面模块抽取（appearance/programming/projects/org-knowledge/system-tools 8 域） | standard 档全绿      |
| P5   | 验证管线硬化 + 部署脚本 + 真机/真桌面验收                                       | 交付                 |

每阶段内的模块移植按依赖拓扑序逐个进行，一个模块一个 commit。

## 8. 用户可改路径：Org 重定位

Org 笔记路径族（`self:org-directory` 及其派生值 Roam / 收件箱 / 知识库）
按 AGENTS.md §2 的单一真相源原则定义在 `core/self-lib.el`。唯一的例外是
**根目录可在 Emacs 内改**，其余派生值跟随它，不单独可配。

### 机制

- **命令**：`M-x self/org-relocate`（portable/standard/ide 档绑在 `C-c o d`）。
  参数取新根目录，前缀参数 `C-u` 表示把现有内容一并搬过去；跨设备搬迁
  失败逐个警示但不中断。命令会补齐骨架目录，无需重启，也无需改仓库源码。
- **持久化**：写 `self:org-config-file`（`self:etc-directory` 下的
  `org-locations.el`，XDG state 目录）。内容是单行
  `(setq self:org-directory "...")`，可手工编辑。
- **启动读取**：`self-lib` 在派生 Roam/收件箱/知识库路径**之前**加载
  `self:org-config-file`，因此各档、各次启动拿到的仍是同一个值。加载失败
  时警示后退回平台默认，不让一份数据文件拖垮启动。
- **广播**：根目录改变后 `self-lib` 重算派生值并运行
  `self/org-relocate-hook`；各 Org 模块在钩子上注册刷新函数，把**自己持有
  的第三方包变量**同步到新路径（`self-org` → org-directory / agenda / capture
  模板，`self-roam` → org-roam-directory，`self-agenote` → agenote-*）。
  core 不感知 org-roam 等包的内部变量，模块也不必关心持久化格式。

### 取舍

- **为什么持久化进状态目录而非仓库**：Org 位置按机器而异（桌面家目录、
  Android 的 Syncthing 目录、沙箱回退各不同），仓库源码保持只读且可多机
  共享；状态目录天然按机隔离。
- **为什么只有根目录可配**：Roam/收件箱/知识库/agenda 都是根目录下的约定
  子目录，拆成多个独立开关会立刻产生“根与子目录不同源”的漂移；org-roam 的
  SQLite 数据库更是明确放在 `self:cache-directory`（不随笔记走，见
  `self-roam.el` 注释），也不受根目录变动影响。
- **为什么不自动重建 org-roam 索引**：根目录变了，缓存区数据库里索引的旧
  文件路径已失效，但全量 `org-roam-db-sync` 在手机 FUSE 存储上是分钟级
  阻塞；重定位命令只提示，由用户按需 `M-x org-roam-db-sync`。
