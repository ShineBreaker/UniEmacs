;;; self-editing.el --- 编辑体验：排版规范、DWIM 智能编辑、文本变换与编辑辅助 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: minimal, portable, standard, ide
;; Requires: self-keys（`self/bind'、`self/declare-binding-group'）、self-lib（`self:var-directory'、路径常量）
;; Packages: 无
;;
;; 四档共享的纯内建编辑底座：缩进排版、软换行、DWIM 智能编辑、快速插入、
;; 关闭文件重开与 C-c e 下指向内建命令的文本变换。minimal 档整份取用即
;; 对标 nano；第三方编辑增强（editorconfig / indent-bars / multiple-cursors /
;; tempel 等）与其键位在 self-editing-ext.el，不进入 minimal 加载链。
;;
;; ─── 机制说明 ──────────────────────────────────────────────────────
;;
;; · DWIM 函数的两种形状
;;   `self/copy-dwim' 与 `self/cut-dwim' 是同一骨架——`interactive'
;;   声明可交互调用，`cond' 先问 `use-region-p'（有选区的分支）再走
;;   `t'（无选区的兜底），读懂一个就能写下一个。
;;   `self/rename-dwim' 先看 `self/rename-symbol-function'（由
;;   self-editing-ext 注入的选择函数，装 eglot 时返回符号重命名命令），
;;   否则重命名当前文件——骨架相同，分流条件随意图而变。
;;   `self/home-dwim' 则是另一形状：`let' 记住起点，
;;   `back-to-indentation' 跳到行首非空白字符，若光标本来就在那儿则退到
;;   绝对行首——「按一次换一个目标」的循环跳转，不需要选区判断。
;;
;; · `setq-default' 与 `setq' 的分工
;;   「基础缩进与排版规范」用 `setq-default' 设置 `tab-width' 这类
;;   「缓冲区局部变量」的默认值——之后某个 major mode 仍可局部覆盖，
;;   互不破坏。全局唯一的变量（如 `scroll-error-top-bottom'）则直接
;;   `setq`。
;;
;; · 文本变换都是具名函数
;;   「文本变换与快捷键 (C-c e)」下每个变换（大小写、注释、重新缩进……）
;;   都是独立 `defun'，可以 `C-h f' 逐个查看再绑定。本模块刻意不用宏
;;   批量生成，为的就是每个命令都有名字、可跳转、错误栈可读。
;;
;; · 软换行是平台差异，不是档位差异
;;   触屏窗口窄且无横向滚动，org 长行必须物理折行，故全局开
;;   visual-line-mode；桌面按窗口宽度折行更合适，只对 org / markdown /
;;   text 三种阅读型模式开。故写成 `(if self:android-p …)' 平台分支。
;;
;; · `fullwidth-region' / `halfwidth-region' 来自 Emacs 内建库 `quail'，
;;   `upcase-dwim' / `downcase-dwim' / `capitalize-dwim' /
;;   `duplicate-dwim' / `replace-regexp-as-diff' /
;;   `multi-file-replace-regexp-as-diff' / `unix-word-rubout' /
;;   `project-current' 均是 Emacs 内建命令或函数（Emacs 31+），
;;   故不进 `;; Packages:' 清单。

;;; Code:

(declare-function self/bind "self-keys"
                  (key target description group &rest properties))
(declare-function self/declare-binding-group "self-keys" (key description))
(declare-function project-root "project" (project))
(declare-function pulse-momentary-highlight-one-line "pulse"
                  (point &optional face))
(declare-function pulse-momentary-highlight-region "pulse"
                  (start end &optional face))
(declare-function calc-eval "calc" (str &optional separator &rest args))

;; 跨模块变量就近声明（AGENTS.md §2）。不带初值，只做 special 标记，
;; 实际取值由 core/self-lib.el 或延迟加载的内建库给出。
(defvar self:var-directory)
(defvar pulse-iterations)
(defvar pulse-delay)

;; ─── 基础缩进与排版规范 ─────────────────────────────────────────
;;
;; 默认 2 空格缩进、禁止插入 TAB（防跨平台缩进混乱）；按字符类别折行让
;; 中文在任意字符处自然断行；保存时清理行尾空格保持提交干净。
;; 位置保存与寄存器预览则是「回来还在原地」的编辑体感。
(setq-default indent-tabs-mode nil
              tab-width 2
              fill-column 100
              tab-always-indent nil
              truncate-lines t)

(setq word-wrap-by-category t)                ; Emacs 29+ 内建，中文按字折行

(global-so-long-mode 1)                       ; 超长行自动折叠段落

(show-paren-mode 1)
(setq show-paren-delay 0.05)
(save-place-mode 1)
(setopt save-place-autosave-interval 300)     ; 定期落盘光标位置
(repeat-mode 1)                               ; C-x / 重复上一条命令
(setq register-use-preview t)
(setq show-paren-context-when-offscreen 'child-frame)

;; delete-trailing-whitespace-mode 在较旧构建可能缺失，挂 hook 前用
;; fboundp 守卫，保证跨构建可用。
(when (fboundp 'delete-trailing-whitespace-mode)
  (add-hook 'text-mode-hook #'delete-trailing-whitespace-mode))

;; ─── 文本换行与编辑行为 ─────────────────────────────────────────
;;
;; 括号自动配对（有选区时输入括号直接包裹选区）。
;; `kill-region-dwim' 让无选区的 C-w 删掉整行而不是回杀一个词；
;; `kill-ring-deindent-mode' 让入环的多行文本去掉公共缩进。
;; 不开 `which-function-mode'：它的输出挂在 `mode-line-misc-info' 上，
;; 而底部状态栏只渲染 `global-mode-string'，开了也无处显示；且它会用空闲
;; 定时器反复跑 imenu 并强制刷新 mode-line，属不可见的热路径浪费。
;; 确需当前函数名时 M-x which-function-mode 临时开启。
(electric-pair-mode 1)

;; 软换行：触屏与桌面是两套策略（见 Commentary），故按平台分支。
;; Platform: android
(if self:android-p
    ;; 触屏：任何 buffer 都要物理折行，否则长 org 文件一行拉到屏幕外，
    ;; 用户既看不见也无从横向滚动。
    (global-visual-line-mode 1)
  ;; 桌面：只对阅读型的三种模式开折行；代码 buffer 保持 truncate-lines，
  ;; 免得长行被折成两半后行号对不上读代码。
  (dolist (hook '(org-mode-hook markdown-mode-hook text-mode-hook))
    (add-hook hook #'visual-line-mode)
    (add-hook hook #'visual-wrap-prefix-mode)))

(setq kill-region-dwim t)
(kill-ring-deindent-mode 1)
(setopt electric-indent-actions '(yank))

;; 翻页触底时把光标推到文件首/尾行而非报错，对齐 VSCode 持续滚动手感。
;; 左键拖拽移动选区；主选区（中键粘贴）对齐 Linux 编辑器惯例。
(setq scroll-error-top-bottom t
      mouse-drag-and-drop-region t
      select-enable-primary t)

(setq dired-filename-display-length 'window
      dired-movement-style 'cycle
      grep-use-headings t)

;; ─── DWIM 智能编辑核心（copy / cut / rename）─────────────────────
;;
;; 所谓 DWIM 即「按我的意图操作」（Do What I Mean）：根据当前是否有选区、
;; 光标所在上下文自动选最合适的操作。

(defun self/copy-dwim ()
  "智能复制：有选区时复制选区，否则复制当前行。
交互命令：M-x self/copy-dwim，也绑在 C-S-c。"
  (interactive)
  (cond
   ((use-region-p)
    (kill-ring-save (region-beginning) (region-end))
    (deactivate-mark)
    (message "已复制选区"))
   (t
    (kill-ring-save (line-beginning-position) (line-beginning-position 2))
    (message "已复制当前行"))))

;; 选中文字后输入任何字符或执行粘贴，自动覆盖替换选中的内容。
(delete-selection-mode 1)

(defun self/cut-dwim ()
  "智能剪切：有选区时剪切选区，否则剪切整行。
交互命令：M-x self/cut-dwim，也绑在 C-S-x。"
  (interactive)
  (cond
   ((use-region-p)
    (kill-region (region-beginning) (region-end)))
   (t
    (kill-whole-line))))

(defvar self/rename-symbol-function nil
  "符号重命名选择函数，供 self-editing-ext 注入 eglot 等项目级重命名。
无参函数，当前上下文可做符号重命名时返回一个交互命令符号，否则返回 nil；
为 nil 时 `self/rename-dwim' 只做文件重命名。")

(defun self/rename-dwim ()
  "重命名符号或当前文件。
有 `self/rename-symbol-function' 且其返回命令时走该命令（如 Eglot 的
项目级重命名）；否则重命名该文件本身；两者都不满足时报错。
交互命令：M-x self/rename-dwim，也绑在 <f2>。"
  (interactive)
  (let ((symbol-command (and self/rename-symbol-function
                             (funcall self/rename-symbol-function))))
    (cond
     (symbol-command
      (call-interactively symbol-command))
     (buffer-file-name
      (call-interactively #'rename-visited-file))
     (t
      (user-error "当前缓冲区不支持重命名")))))

;; ─── 行级 DWIM 命令（<backtab> 与 C-c i 之外的行操作）───────────
;;
;; `self/outdent-dwim' 的选区分支走 `indent-rigidly-left-to-tab-stop'
;; 逐行退到上一制表位，单行按 `tab-width' 退一级（`indent-line-to' 会把点
;; 一并带回行首缩进位）；选区分支显式置 `deactivate-mark' 为 nil，回缩后
;; 保留选区，可连按 Shift+Tab 逐层回缩（VSCode 行为）。

(defun self/outdent-dwim ()
  "向左回缩到上一制表位：有选区回缩选区，否则回缩当前行（VSCode Shift+Tab）。
单行与选区统一按「退到小于当前缩进的最大 `tab-width' 倍数」计算，
遇到非整倍缩进时两分支语义完全一致。
交互命令：M-x self/outdent-dwim，也绑在 <backtab>。"
  (interactive)
  (if (use-region-p)
      (progn
        (indent-rigidly-left-to-tab-stop (region-beginning) (region-end))
        (setq deactivate-mark nil))
    (let* ((col (current-indentation))
           (step (max 1 tab-width))
           (target (if (> col 0)
                       (* step (/ (1- col) step))
                     0)))
      (indent-line-to target))))

(self/bind "<backtab>" #'self/outdent-dwim "反向缩进" "编辑变换")

(defun self/home-dwim ()
  "智能 Home 键：在行首非空白字符与绝对行首之间循环（VSCode Home 行为）。

`interactive' 的 \"^\" 码保持 Shift+Home 的选区扩张语义。
交互命令：M-x self/home-dwim，也绑在 <home>。"
  (interactive "^")
  (let ((pos (point)))
    (back-to-indentation)
    (when (= pos (point))
      (move-beginning-of-line 1))))

(defun self/open-line-below ()
  "在当前行下方开新行并移入（VSCode Ctrl+Enter）。
交互命令：M-x self/open-line-below，也绑在 C-<return>。"
  (interactive)
  (move-end-of-line 1)
  (newline-and-indent))

(defun self/open-line-above ()
  "在当前行上方开新行并移入（VSCode Ctrl+Shift+Enter）。
继承原行缩进或走主模式缩进规则；在 `fundamental-mode' 顶格行上方
不会凭空插入多余空格。
交互命令：M-x self/open-line-above，也绑在 C-S-<return>。"
  (interactive)
  (let ((orig-indent (current-indentation)))
    (move-beginning-of-line 1)
    (open-line 1)
    (cond
     ((derived-mode-p 'prog-mode) (indent-according-to-mode))
     ((> orig-indent 0) (indent-to orig-indent)))))

;; ─── 快速插入（C-c i）───────────────────────────────────────────
;;
;; `C-c i f' 插入当前文件名；带前缀参数（`C-u C-c i f'）时插入相对项目
;; 根目录的相对路径，写文档或引用时无需手动抄路径。
;; `C-c i u' 直接调用 Emacs 原生 `insert-char'，按字符名或 Unicode 码点
;; 插入特殊符号。

(defun self/insert-file-name (&optional arg)
  "插入当前缓冲区的文件名。

ARG 非空（前缀参数）时插入相对项目根的路径，无项目时插入绝对路径。
交互命令：M-x self/insert-file-name，也绑在 C-c i f。"
  (interactive "P")
  (unless buffer-file-name
    (user-error "当前缓冲区未访问文件"))
  (let ((file buffer-file-name))
    (insert (if arg
                (if-let* ((proj (project-current nil (file-name-directory file)))
                          (root (project-root proj)))
                    (file-relative-name file root)
                  file)
              (file-name-nondirectory file)))))

(self/declare-binding-group "C-c i" "快速插入")
(self/bind "C-c i f" #'self/insert-file-name "插入文件名/路径" "插入")
(self/bind "C-c i u" #'insert-char "插入 Unicode 字符" "插入")

;; ─── 关闭文件历史（C-S-t）──────────────────────────────────────
;;
;; 浏览器「Ctrl+Shift+T」的 Emacs 版：记录最近关闭的 20 个本地文件路径，
;; 按 `C-S-t'（终端下的 `C-x T'）按倒序重开。自动忽略内部隐藏缓冲区与
;; 自动保存临时文件，守护进程常驻也不会累积垃圾。

(defconst self:closed-files-max 20
  "关闭文件历史长度上限。")

(defvar self--closed-files nil
  "最近关闭的文件名列表，最新在前。")

(defun self--on-kill-buffer ()
  "把刚关闭的文件缓冲区记入关闭历史。

排除内部 I/O 路径：库代码常以 `find-file-noselect' + `kill-buffer'
静默读写文件（如读 .dir-locals.el），只判 `buffer-file-name' 会把它们
收进历史。过滤规则：隐藏 buffer（名字以空格开头）、状态目录
（`self:var-directory'，备份与自动保存都落在那里）与备份/自动保存
文件（#...#、~ 结尾）一律不记。"
  (when-let* ((file (buffer-file-name)))
    (unless (or (string-prefix-p " " (buffer-name))
                (file-in-directory-p file self:var-directory)
                (string-match-p "\\`\\.?#\\|~\\'" (file-name-nondirectory file)))
      (setq self--closed-files
            (cons file (delete file self--closed-files)))
      (when (> (length self--closed-files) self:closed-files-max)
        (setq self--closed-files
              (seq-take self--closed-files self:closed-files-max))))))

(add-hook 'kill-buffer-hook #'self--on-kill-buffer)

(defun self/reopen-closed-file ()
  "重新打开最近关闭且仍存在的文件。

按最近在前顺序跳过已被删除的路径；全部失效时报错。
交互命令：M-x self/reopen-closed-file，也绑在 C-S-t 与 C-x T。"
  (interactive)
  (let ((file (seq-find #'file-exists-p self--closed-files)))
    (unless file
      (user-error "没有可重新打开的文件"))
    (setq self--closed-files (delete file self--closed-files))
    (find-file file)))

;; ─── 文本变换与快捷键（C-c e）───────────────────────────────────
;;
(defun self/fullwidth-dwim ()
  "有选区时把选区转全角，无选区时转光标处词。
交互命令：M-x self/fullwidth-dwim，也绑在 C-c e F。"
  (interactive)
  (if (use-region-p)
      (call-interactively #'fullwidth-region)
    (call-interactively #'fullwidth-word)))

(defun self/halfwidth-dwim ()
  "有选区时把选区转半角，无选区时转光标处词。
交互命令：M-x self/halfwidth-dwim，也绑在 C-c e f。"
  (interactive)
  (if (use-region-p)
      (call-interactively #'halfwidth-region)
    (call-interactively #'halfwidth-word)))

;; 格式变换、行操作与全半角/大小写变换（纯内建命令）。
;; · 格式变换：`C-c e q`（取消段落填充）、`C-c e r` / `R`（单文件/多文件
;;   正则替换预览，单文件替换可由 `C-S-h` 直达）、`C-c e F` / `f`
;;   （全半角转换）、`C-c e U` / `L` / `C`（大小写变换）。
;; · 行操作：`C-c e k`（删除整行）、`C-c e D`（复制当前行/选区，
;;   `C-S-d' 的终端备用键）、`<backtab>'（反向缩进，见上方行级 DWIM）。

(self/bind "C-c e q" #'unfill-paragraph "取消段落填充" "编辑变换")
(self/bind "C-c e r" #'replace-regexp-as-diff "正则替换预览" "编辑变换")
(self/bind "C-c e R" #'multi-file-replace-regexp-as-diff "多文件正则替换预览" "编辑变换")
(self/bind "C-c e C-w" #'unix-word-rubout "按词回杀" "编辑变换")
(self/bind "C-c e F" #'self/fullwidth-dwim "转全角" "编辑变换")
(self/bind "C-c e f" #'self/halfwidth-dwim "转半角" "编辑变换")
(self/bind "C-c e U" #'upcase-dwim "转大写" "编辑变换")
(self/bind "C-c e L" #'downcase-dwim "转小写" "编辑变换")
(self/bind "C-c e C" #'capitalize-dwim "首字母大写" "编辑变换")
(self/bind "C-c e k" #'kill-whole-line "删除整行" "编辑变换")
(self/bind "C-c e D" #'duplicate-dwim "复制当前行/选区" "编辑变换")

;; ─── 视觉脉冲反馈（跳转与粘贴的瞬间光标）─────────────────────────
;;
;; 跨窗口切换、跳定义/符号大纲或粘贴大段代码时，眼睛容易一瞬间跟丢
;; 光标位置。用内建 `pulse.el' 在落点行或刚粘贴的选区轻轻亮一下再淡出：
;; 零第三方包、不占热路径（只在切换窗口/跳转/粘贴时刻触发一次）。

(defvar self/pulse--last-window nil
  "上次处于激活状态的窗口；仅当焦点真正跨窗口切换时才脉冲。")

(defun self/pulse-line (&rest _)
  "在当前行轻轻闪烁一次高光，帮助眼睛立刻锁定落点。"
  (when (and (not noninteractive)
             (not (minibufferp))
             (not (derived-mode-p 'dashboard-mode 'self/flomo-mode
                                  'treemacs-mode 'ghostel-mode)))
    (require 'pulse)
    (let ((pulse-iterations 8)
          (pulse-delay 0.03))
      (pulse-momentary-highlight-one-line (point)))))

(defun self/pulse--on-window-change (frame)
  "FRAME 内选中窗口真正切换时，在目标窗口当前行触发脉冲。"
  (let ((win (frame-selected-window frame)))
    (when (and (window-live-p win)
               (not (eq win self/pulse--last-window)))
      (setq self/pulse--last-window win)
      (unless (window-minibuffer-p win)
        (with-selected-window win
          (self/pulse-line))))))

(defun self/pulse--after-yank (&rest _)
  "粘贴后对刚插入的文本块轻轻脉冲（超大块跳过，避免大粘卡顿）。"
  (when (and (not noninteractive)
             (not (minibufferp)))
    (let ((beg (mark t))
          (end (point)))
      (when (and beg end (<= (abs (- end beg)) 8000))
        (require 'pulse)
        (let ((pulse-iterations 8)
              (pulse-delay 0.03))
          (pulse-momentary-highlight-region (min beg end) (max beg end)))))))

(unless noninteractive
  (add-hook 'window-selection-change-functions #'self/pulse--on-window-change)
  (add-hook 'xref-after-jump-hook #'self/pulse-line)
  (add-hook 'imenu-after-jump-hook #'self/pulse-line)
  (add-hook 'consult-after-jump-hook #'self/pulse-line)
  (advice-add 'yank :after #'self/pulse--after-yank)
  (advice-add 'yank-pop :after #'self/pulse--after-yank))

;; ─── 行内活体求值（Elisp + 内建 Calc 符号计算）─────────────────────
;;
;; Emacs 最独特的「活文本」体验：在任意缓冲区选中算式或符号表达式
;; （如 `2^16'、`(185 + 240) * 0.85'、`deriv(x^3, x)' 或 Elisp S-表达式），
;; 按 `C-c e =' 直接在行尾浮现柔光结果 `⇒ ...' 并复制进剪贴环；
;; 加前缀参数 `C-u C-c e =' 就地把表达式替换为求值结果。
;; 在 Elisp 缓冲区按 `C-x C-e' 同样自动在行尾浮现求值结果。

(defvar self/eval--overlay nil
  "当前显示的行内求值结果 overlay，下一次按键自动清除。")

(defun self/eval--clear-overlay ()
  "清除行内求值浮现结果，并从 `pre-command-hook' 摘掉自身。"
  (when (overlayp self/eval--overlay)
    (delete-overlay self/eval--overlay)
    (setq self/eval--overlay nil))
  (remove-hook 'pre-command-hook #'self/eval--clear-overlay))

(defun self/eval--show-overlay (pos text)
  "在 POS 所在行尾浮现行内求值结果 TEXT，下次任意按键后消失。"
  (self/eval--clear-overlay)
  (unless noninteractive
    (save-excursion
      (goto-char pos)
      (let* ((eol (line-end-position))
             (ov (make-overlay eol eol))
             (shown (truncate-string-to-width text 64 nil nil "…")))
        (overlay-put
         ov 'after-string
         (propertize (concat "  ⇒ " shown)
                     'face '(:inherit font-lock-constant-face :slant italic)))
        (setq self/eval--overlay ov)
        (add-hook 'pre-command-hook #'self/eval--clear-overlay)))))

(defun self/eval--elisp-region-or-sexp ()
  "读取选区或光标前的 Elisp 表达式，返回 (起 止 结果字符串)。"
  (let* ((beg (if (use-region-p) (region-beginning)
                (save-excursion (backward-sexp) (point))))
         (end (if (use-region-p) (region-end) (point)))
         (expr (read (buffer-substring-no-properties beg end)))
         (val (eval expr t)))
    (list beg end (prin1-to-string val))))

(defun self/eval--calc-region-or-line ()
  "用内建 Calc 求值选区或当前行算式，返回 (起 止 结果字符串)。
当前行含 `=' 时只求 `=' 之前的左侧算式，方便写笔记时随手验算。"
  (require 'calc)
  (let* ((beg (if (use-region-p)
                  (region-beginning)
                (save-excursion (back-to-indentation) (point))))
         (end (if (use-region-p)
                  (region-end)
                (line-end-position)))
         (raw (string-trim (buffer-substring-no-properties beg end)))
         (expr (if (and (not (use-region-p)) (string-match "\\`\\([^=]+\\)=" raw))
                   (string-trim (match-string 1 raw))
                 raw))
         (result (calc-eval expr)))
    (when (or (not (stringp result)) (string-empty-p result))
      (user-error "无法求值：%s" expr))
    (list beg end result)))

(defun self/eval-dwim (&optional replace)
  "行内活体求值：Elisp 缓冲区跑 Lisp，其余任意缓冲区跑内建 Calc。
结果显示为光标行尾的柔光 `⇒ 结果' 并拷贝到剪贴环；带前缀参数
REPLACE（C-u）时直接就地替换原表达式。
交互命令：M-x self/eval-dwim，也绑在 C-c e =。"
  (interactive "P")
  (let* ((elisp-p (derived-mode-p 'emacs-lisp-mode 'lisp-interaction-mode))
         (res (if elisp-p
                  (self/eval--elisp-region-or-sexp)
                (self/eval--calc-region-or-line)))
         (beg (nth 0 res))
         (end (nth 1 res))
         (text (nth 2 res)))
    (kill-new text)
    (if replace
        (progn
          (delete-region beg end)
          (insert text)
          (self/pulse-line)
          (message "已就地替换为：%s" text))
      (self/eval--show-overlay end text)
      (message "⇒ %s（已复制，C-u C-c e = 可就地替换）" text))))

(defun self/eval--after-eval-last-sexp (value)
  "在交互调用 `eval-last-sexp'（C-x C-e）后同步浮现行内结果。"
  (when (and (not noninteractive)
             (eq this-command 'eval-last-sexp)
             (null current-prefix-arg))
    (self/eval--show-overlay (point) (prin1-to-string value)))
  value)

(advice-add 'eval-last-sexp :filter-return #'self/eval--after-eval-last-sexp)

(self/bind "C-c e =" #'self/eval-dwim "行内活体求值 (Lisp/Calc)" "编辑变换")

;; ─── 通用 buffer 查询 ────────────────────────────────────────────
;;
;; 三面板总开关（self-keys-desktop）与终端面板都要按 mode 找已存在的
;; buffer，故这个「返回所有派生自 MODE 的存活 buffer」的小工具放这里，
;; 由两个调用方各自 declare-function。

(defun self--buffers-in-mode (mode)
  "返回所有派生自 MODE 的存活 buffer（`derived-mode-p'）。"
  (seq-filter (lambda (buf)
                (with-current-buffer buf (derived-mode-p mode)))
              (buffer-list)))

(provide 'self-editing)

;;; self-editing.el ends here
