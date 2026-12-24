# IDE 档与 IntelliJ IDEA

ide 档按 **IntelliJ IDEA 的 Windows / Linux 默认键图** 覆盖日常操作，外观按 **IDEA 2023+ New UI 的 Dark / Islands** 来配。它以 minimal 底座加桌面共享能力层装配，再叠加 `modules/ide/` 专属层，不加载 standard 的 `self-roam` / `self-dashboard` / `self-discover` / `self-keys-desktop`。macOS 键图把 Ctrl 换成 Command，和本仓库桌面档的 Ctrl 习惯不一致，所以不用那一套。

选择本档：

```bash
UNI_EMACS_PROFILE=ide emacs
```

或 `M-x self/set-profile` 写成 `ide`，下次启动生效。standard 档不加载这些覆写。

## 外观

| IDEA New UI | 本档 |
| --- | --- |
| Dark 编辑区 `#1E1F22`、工具窗 `#2B2D30`、强调蓝 `#3574F0` | 盖在 Modus 之上的 face。浅色切换后再盖回来 |
| Islands：面板之间有缝、圆角 | 帧内边距 10（写入 `default-frame-alist` 并挂 `after-make-frame-functions`，`emacsclient -c` 新帧同样有缝）+ 8px 窗口缝，底色 `#131314`。Emacs 窗口是直角，圆角做不到 |
| 紧凑主工具栏、汉堡菜单 | 帧顶 `tab-bar`：菜单、项目名、运行、调试、停止、搜索、终端、分支、设置。菜单栏本身关掉 |
| 左侧工具窗竖条 | Emacs 没有这条窗口原语。按钮收在顶栏，快捷键仍是 Alt+数字 |
| 编辑器标签 | 窗口顶部 `tab-line`。当前标签与编辑区同色，其余贴在 `#2B2D30` 上 |
| 面包屑 | 标签下方可点击 header-line：项目相对路径 › 当前函数。目录段打开 Dired、文件名段切换同目录文件、函数段弹 `consult-imenu`；`[down-mouse-1]` 屏蔽全局 header 拖拽 |
| 状态栏 | echo area。左：检查计数与分支。右：`行:列`、LF/CRLF、缩进、编码、语言 |
| 编辑器字体 | 沿用全局 `self:font-family`（Maple Mono NF CN）。ide 档不另换 JetBrains Mono 或界面字体。没装 Maple 时留下系统默认 |
| 行号、VCS 色条、断点/折叠 | 绝对行号；`diff-hl` 画在左 fringe（增绿、改蓝、删红）；单击行号槽或 fringe 切换 dape 断点，Shift+点击或双击行号槽折叠/展开代码块（`hs-minor-mode`） |
| 行内诊断 / 悬停 | `flymake-show-diagnostics-at-end-of-line`（Emacs 30+ 才画在行尾）；诊断 tooltip 用 New UI 暗色 `tooltip` face；鼠标静止 0.7s 在 prog-mode 触发 `eldoc-print-current-symbol-info`（eldoc-box 浮窗显示）；同一行有 Flymake 诊断时行尾 blame 让位 |

启动图形帧时只打开左侧项目树，终端等 Alt+F12 或顶栏「终端」，和 IDEA 一样不默认铺底栏。项目树单击展开目录、单击打开文件。底栏终端后端是 ghostel：再关一次只藏窗口，进程还在，下一次打开同一条会话。第一次打开若还没有本机模块，直接下载预编译模块，不再停在「下载 / 编译 / 跳过」的询问里。下载失败时这条命令失败，没有自动改用内建 `term`。

## 键位对照

下表是 Windows / Linux 默认键与鼠标操作，以及本档实际调用的命令。`<f1> ?` 的帮助页里这些条目在「IDEA 键位」组。

| IDEA 操作 | 键 | 本档命令 |
| --- | --- | --- |
| Search Everywhere | 双击 Shift，见下文 | `self/ide-search-everywhere`（Ctrl+Shift+P） |
| Find Action | Ctrl+Shift+A | `execute-extended-command` |
| Go to Class | Ctrl+N | `consult-imenu-multi` |
| Go to File | Ctrl+Shift+N | `project-find-file` |
| Go to Symbol | Ctrl+Alt+Shift+N | `self/workspace-symbol`（工作区符号，有 LSP 时走 Eglot） |
| Recent Files | Ctrl+E | `consult-recent-file` |
| Recent Locations | Ctrl+Shift+E | `consult-global-mark` |
| Go to Line | Ctrl+G，见下文 | Ctrl+Shift+G 与 `M-g g` |
| Go to Declaration | Ctrl+B，Ctrl+点击 | `xref-find-definitions`，鼠标沿用 `xref-find-definitions-at-mouse` |
| Find Usages | Alt+F7 | `xref-find-references` |
| Rename | Shift+F6 | `self/rename-dwim`（有 LSP 时走 eglot-rename） |
| Reformat Code | Ctrl+Alt+L | `apheleia-format-buffer`，没有格式化器时缩进全缓冲 |
| Optimize Imports | Ctrl+Alt+O | `eglot-code-action-organize-imports` |
| Comment / Uncomment | Ctrl+/ | `comment-line` |
| Block comment | Ctrl+Shift+/ | `self/ide-comment-block` |
| Duplicate Line | Ctrl+D | `duplicate-dwim` |
| Delete Line | Ctrl+Y | `kill-whole-line` |
| Move Line | Alt+Shift+Up/Down | `self/code-move-line-up` / `down` |
| Extend / Shrink Selection | Ctrl+W / Ctrl+Shift+W | `er/expand-region` / `er/contract-region` |
| 下一处多光标 | Alt+J | `self/ide-select-next-occurrence` |
| 取消一处 | Alt+Shift+J | `self/ide-unselect-occurrence` |
| 全部出现 | Ctrl+Alt+Shift+J | `self/ide-select-all-occurrences` |
| Alt+点击加光标 | Alt+点击（Alt+Shift 兼容） | `self/mc-add-cursor-on-click`。`M-<down-mouse-1>` 与 `M-S-<down-mouse-1>` 同命令，IDEA Windows 默认是 Alt+点击 |
| Show Intention Actions | Alt+Enter | `eglot-code-actions`。Org 缓冲里这个键仍是 Org 的标题命令，用 `C-.` |
| Basic Completion | 停顿自动弹出（corfu）；手动 `C-c c c` | `completion-at-point`（corfu） |
| Parameter Info | Ctrl+P | `self/ide-parameter-info`（eldoc-box 浮窗） |
| Quick Documentation | Ctrl+Q | `eldoc-doc-buffer` |
| 查找引用（鼠标） | Ctrl+Alt+点击 | `xref-find-references-at-mouse`；`C-M-<down-mouse-1>` 防拖拽误触 |
| 悬停文档 / 诊断 | 鼠标静止 0.7s | `eldoc-print-current-symbol-info`（eldoc-box 浮窗显示，prog-mode 空闲定时器触发）；行尾诊断悬停为原生 tooltip |
| 代码折叠 | 行号槽 Shift+点击 / 双击 | `hs-toggle-hiding`；prog-mode 默认启用 `hs-minor-mode` |
| 标签右键菜单 | 标签右键 | 关闭当前 / 其他 / 右侧 / 全部（`self/tabs-close-buffer`） |
| 标签滚轮切换 | 标签栏 Shift+滚轮 | `self/tabs-previous` / `self/tabs-next`；无修饰滚轮继续横向滚动标签栏 |
| 拖拽调窗 | 窗口边框 / 分隔线拖拽 | `mouse-drag-line`（vertical）/ `mouse-drag-vertical-line` / `mouse-drag-mode-line` |
| Find / Replace | Ctrl+F / Ctrl+R | `self/isearch-forward-dwim` / `query-replace` |
| Find / Replace in Path | Ctrl+Shift+F / Ctrl+Shift+R | `consult-ripgrep` / `project-query-replace-regexp` |
| Run | Shift+F10 | `self/ide-run`（有编译缓冲则 `recompile`） |
| Debug | Shift+F9 | `dape`，已有会话则继续 |
| Stop | Ctrl+F2 | `dape-quit` 或停掉编译 |
| Build | Ctrl+F9 | `project-compile` |
| Toggle Breakpoint | Ctrl+F8 | `dape-breakpoint-toggle`。单击行号槽或 fringe 同样有效 |
| Step Over / Into / Out | F8 / F7 / Shift+F8 | `dape-next` / `dape-step-in` / `dape-step-out` |
| Resume | F9 | `dape-continue` |
| Next / Previous Highlighted Error | F2 / Shift+F2 | `flymake-goto-next-error` / `prev` |
| Back / Forward | Ctrl+Alt+Left / Right | `xref-go-back` / `xref-go-forward` |
| 上一个 / 下一个标签 | Alt+Left / Right | `self/tabs-previous` / `next` |
| 上一个 / 下一个方法 | Alt+Up / Down | `beginning-of-defun` / `end-of-defun` |
| Project | Alt+1 | Treemacs |
| Bookmarks | Alt+2 | `bookmark-bmenu-list` |
| Find | Alt+3 | 关掉已有结果窗，否则 `consult-ripgrep` |
| Run 工具窗 | Alt+4 | `*compilation*` |
| Debug 工具窗 | Alt+5 | 同 Shift+F9 |
| Problems | Alt+6 | `self/flymake-list-errors-dwim` |
| Structure | Alt+7，Ctrl+F12 | `consult-imenu`（弹出，不是常驻侧栏） |
| Services | Alt+8 | `list-processes` |
| Git | Alt+9 | `magit-status` |
| Commit | Alt+0，Ctrl+K | `magit-commit` |
| Terminal | Alt+F12 | ghostel 终端，再按一次关掉 |
| Update Project | Ctrl+T | `magit-pull-from-upstream` |
| Push | Ctrl+Shift+K | `magit-push-current-to-pushremote` |
| Close Tab | Ctrl+F4 | `kill-current-buffer` |
| 最大化编辑区 / 恢复面板 | 双击标签 | `self/ide-panels-toggle`（per-frame 记录左树/底槽各自状态并精确恢复） |
| Undo / Redo | Ctrl+Z / Ctrl+Shift+Z | `undo` / `undo-redo` |
| Save All | Ctrl+S | `save-some-buffers`。只存当前文件仍是 `C-x C-s` |
| Select All | Ctrl+A | `mark-whole-buffer` |
| Copy / Cut / Paste | Ctrl+C / X / V | 见下文 cua。Ctrl+V 在全局键图上是 `cua-paste`（粘贴） |
| Paste from History | Ctrl+Shift+V | `yank-from-kill-ring` |
| Settings | Ctrl+Alt+S | `customize-group` `self-ide`。打开仓库配置文件仍是 `C-,` |
| 在项目树中定位 | Alt+F1 | `self/ide-panel-reveal` |
| 上一个工具窗 | F12 | 再执行上一次的工具窗命令 |
| 书签 | F11 | `bookmark-set` |
| 重新加载文件 | F5 | `revert-buffer` |
| 下方新开一行 | Shift+Enter | `self/open-line-below` |

迷你缓冲（查找、补全输入）里 `C-a` `C-e` `C-f` `C-b` `C-n` `C-p` `C-y` 等仍是行编辑。vertico 打开时 `C-n` / `C-p` 移动候选。

## 做不到或故意改过的地方

1. **双击 Shift。** Shift 只是修饰键，图形 Emacs 收不到「按下又松开」，所以 Search Everywhere 放在 **Ctrl+Shift+P**。Find Action 仍是 **Ctrl+Shift+A**。
2. **Ctrl+G 跳到行。** `C-g` 是 Emacs 的取消键，改掉以后 isearch、补全、哪步出错都退不出来。跳行是 **Ctrl+Shift+G**，`M-g g` 也还在。
3. **Ctrl+C / Ctrl+X 不能永远当复制 / 剪切。** `C-c` 下面是代码、Git、窗口这些前缀，`C-x` 下面是文件和窗口。`cua-mode` 的规则：有选区时这两个键复制 / 剪切；没有选区，或者按住约 0.2 秒，它们仍是前缀。没有选区时复制当前行用 **Ctrl+Shift+C**，剪切用 **Ctrl+Shift+X**。**Ctrl+V** 始终是粘贴。输入替换选区由 `delete-selection-mode` 打开。
4. **Ctrl+H 不是类型层次。** 本档 `C-h` 是左移，帮助在 `<f1>`。没有一个跨语言、又和 IDEA 的类型层次同一回事的命令。
5. **Ctrl+J 不是 Live Template。** `C-j` 仍是下移。模板展开在 `C-c e t`（tempel）。上移的 `C-k` 让给了提交，上移用方向键。
6. **Ctrl+P / Ctrl+F / Ctrl+E / Ctrl+N / Ctrl+Y / Ctrl+W** 不再是上一行、右移、行尾、下一行、粘贴、杀区域。对应关系见上表。右移仍是 `C-l`，下移仍是 `C-j`，行尾用 End，粘贴是 `Ctrl+V`。
7. **Alt+1 … Alt+0 不再是数字参数。** 它们是工具窗。数字前缀用 `C-u` 或 `C-1` … `C-9`。
8. **结构工具窗是弹出列表**，不是 IDEA 左侧那棵常驻大纲。Treemacs 的 tag-follow 会在项目树里展开当前文件的符号，算半个替代。
9. **Services（Alt+8）** 打开的是进程列表，不是 IDEA 的 Services 视图。
10. **Run / Build 都走 Emacs 的 compile**，不是 IDEA 的运行配置下拉框。第一次会问命令，之后 Shift+F10 重复上一次。调试走 dape，第一次要选适配器。
11. **Go to Class** 在多语言里没有「只列类」的索引，用的是项目 imenu（类、函数、标题都会出现）。
12. **块注释** 依赖 major mode 的 `comment-end`。没有块注释语法的语言退回逐行注释。
13. **Optimize Imports** 只在 Eglot 托管、并且语言服务器提供这个 code action 时成功。
14. **Islands 的圆角和真正的浮动卡片** Emacs 的窗口模型做不到，只做了暗色缝隙和不同的底色。
15. **窗口管理器可能吃掉 Ctrl+F4**（有的桌面用它关窗口）。Emacs 收不到就关不了标签，改按 `C-x k`。

原先桌面档的一批直达键还留着，只要不和上表冲突：`C-S-o` 文件结构、`M-s p` 项目搜索、`C-.` 代码操作、`C-,` 打开配置文件、`<menu>` 右键菜单、`<f1> ?` 快捷键帮助、`C-S-c` / `C-S-x` 无选区复制/剪切。`C-h j k l` 里只剩 `C-h` 左、`C-j` 下、`C-l` 右；`C-k` 是提交。

## 核对

`just verify` 在 ide 档冒烟之后会加载 `scripts/verify-ide-keys.el`，核对 `self:ide-keymap-rebinds` / `binds` 的全局绑定与 `self:binding-spec` 登记（含分组），确认 `cua-mode` 开启、关键鼠标键（`C-<mouse-1>`、`C-M-<mouse-1>`、`M-<down-mouse-1>`）存在、右键「代码」子菜单 `:keys` 与 IDEA 键图一致，以及 `C-c` / `C-x` 前缀、迷你缓冲 `C-f`、`<f1> ?` / `<menu>`、状态栏布局 `idea`。单独跑：

```bash
HOME=$(pwd)/.sandbox UNI_EMACS_PROFILE=ide \
  emacs --batch -q -l early-init.el -l init.el \
  -l scripts/verify-ide-keys.el </dev/null
```

看到 `IDE-KEYS-OK` 即通过。
