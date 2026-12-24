;;; self-ui-touch.el --- 移动端 UI：字体/主题/极简 mode-line/失焦保存 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: portable
;; Requires: self-glyph, self-session, self-editing, self-completion
;; Packages: （主题已统一到 self-theme，无第三方包）
;;
;; 移植自移动端配置（主题、mode-line 两段从桌面配置简化而来）：
;; · Maple Mono NF CN 主字体（中英等宽 + Nerd 图标字形）
;; · 主题统一由 self-theme 提供（Modus 深浅色 + 底部栏「色」钮切换）
;; · mode-line 极简档 + 右端按钮组——右端尾钮是对外发命令的固定出口
;;   （与 tool-bar、modifier-bar 构成触屏三件套），其余模块的
;;   buffer 局部钮表都靠 `self/mode-line--add-local-buttons' 插到它前面
;; · 去 frame 标题（信息由 mode-line 承担）
;; · 移动端数据保全兜底（失焦保存本体已上提 self-session）
;;
;; mode-line 按钮命令与其他模块的交叉引用都是 declare-function 级的惰性
;; 引用（只在用户点击时求值）；本模块按 profile 契约先于 self-touch /
;; self-touch-completion / self-help-zh 加载，不反向依赖它们。
;;
;; 文件中段「编辑行为」里的基础编辑开关（覆盖选区 / 电配对 / 括号高亮 /
;; CJK 类别折行）与软换行已归 self-editing 唯一声明，本模块只留移动端专属
;; 的行号与锁文件策略。
;;
;; 会话持久化（recentf / savehist / saveplace）由底座 self-session 统一
;; 管理，本模块不重复设点。

;;; Code:

(defvar self:font-family)

;; ─── 主字体：Maple Mono NF CN（中英等宽 + Nerd 图标字形） ──────────
;; 家族名唯一真相源在 self-lib 的 `self:font-family'；安装落点见
;; self-bootstrap（Windows per-user 目录 + HKCU，Linux fontconfig，
;; Android 应用 fonts/）。未装时 find-font 返回 nil，自动跳过。
;; 字号加大可同步放大 modifier-bar 按钮（其尺寸随 frame 字体）。
(defcustom self/default-font-height 160
  "默认字号（1/10 pt）。加大可同步放大 modifier-bar 按钮。"
  :type 'integer
  :group 'self)

;; Platform: gui
(let ((spec (font-spec :family self:font-family)))
  (when (and (display-graphic-p) (find-font spec))
    (set-face-attribute 'default nil :font spec
                        :height self/default-font-height)))

;; 移动端 App 窗口保持实色不透明，避免透明合成导致按钮盒边与底色出现双层边。
(add-to-list 'default-frame-alist '(alpha-background . 100))
(when (display-graphic-p)
  (set-frame-parameter nil 'alpha-background 100))

;; 主题（Modus 深浅色 + 切换）已统一到 modules/ui/self-theme.el（桌面与
;; Android 共用一套，不再依赖 ef-themes）。

;; ─── frame 标题：去除（信息由 mode-line 承担） ─────────────────────

(setq frame-title-format '(""))

;; ─── mode-line：极简档 ─────────────────────────────────────────────

;; 触屏无新手引导，抑制启动屏
(setq inhibit-startup-screen t)

;; echo area 按需伸缩，避免底部空行残留
(setq resize-mini-windows 'grow-and-shrink)

(defun self/mode-line--percent ()
  "当前位置百分比（%p/%P 在顶底部会显示 Top/Bottom/All）。"
  (format "%d%%%%"
          (floor (* 100.0 (point)) (max (point-max) 1))))

;; 行首放关闭当前 buffer 按钮（tap=mouse-1，与工具栏同机制）。
;; 缓冲区切换也放 mode-line：点击时所属窗口被选中，目标窗口正确。
(declare-function consult-buffer "consult")

(defun self/mode-line-switch-buffer ()
  "在当前窗口切换缓冲区。"
  (interactive)
  (consult-buffer))

(declare-function self/which-key-next-page "self-help-zh")
(declare-function self/glyph "self-glyph")
(declare-function self/glyph-nf-p "self-glyph")
(declare-function consult-org-heading "consult")
(declare-function consult-imenu "consult")
(declare-function consult-line "consult")
(declare-function self/mobile-command-palette "self-touch-completion")

(defun self/mode-line-navigate ()
  "当前文档内导航：org 大纲 / epub 章节 / 其余本页搜索。"
  (interactive)
  (cond
   ((derived-mode-p 'org-mode) (consult-org-heading))
   ((derived-mode-p 'nov-mode) (consult-imenu))
   (t (consult-line))))

(defun self/mode-line-execute-command ()
  "打开触屏命令面板（含 M-x 入口，按需启动补全栈）。"
  (interactive)
  (self/mobile-command-palette))

;; ─── 右端按钮组：数据表驱动 ────────────────────────────────────────
;; 不用官方 `mode-line-format-right-align'：它以 right-fringe 为参照，
;; 右 fringe 非零时尾钮越出文本区右缘，落在 fringe 上的 tap 不派发
;; （真机 × 右侧约 1/4 不可点）。改自算弹性空格，宽度按当前宽度表
;; （GUI 的 NF 字形 advance 恰 1 列，仅 NF tty 校验模式置 2）。

(defconst self/mode-line--right-buttons
  '(("\uF120" "命" "触屏命令面板（含 M-x）" self/mode-line-execute-command)
    ("\uF002" "寻" "文档内导航（org 大纲 / epub 章节 / 本页搜索）"
     self/mode-line-navigate)
    ("\uF0A9" "»" "which-key 下一页" self/which-key-next-page)
    ("\uF0EC" "换" "切换缓冲区" self/mode-line-switch-buffer)
    ("\uF00D" "×" "关闭当前 buffer 及其窗口" kill-buffer-and-window))
  "右端按钮表：(NF 字形 tty 回退 帮助 命令)，从左到右。
首项 M-x 在 dired 下隐藏，见 `self/mode-line--buttons'。")

(defun self/mode-line--button (spec &optional pad)
  "按 SPEC（字形 回退 帮助 命令）构造单颗按钮，前导 PAD 列空格（默认 2）。"
  ;; SPEC 是 `self/mode-line--right-buttons' 表里的一项，四个位置固定：
  ;; 0 字形 / 1 tty 回退 / 2 help-echo / 3 命令。表是本文件里的字面量常量，
  ;; 缺项时 nil 会一路传下去（回退缺失、命令缺失），故不必再判长度。
  (let ((glyph (nth 0 spec))
        (fallback (nth 1 spec))
        (help (nth 2 spec))
        (command (nth 3 spec)))
    (propertize
     (concat (make-string (or pad 2) ?\s) (self/glyph glyph fallback))
     'local-map (make-mode-line-mouse-map 'mouse-1 command)
     'mouse-face 'highlight
     'help-echo help)))

(defun self/mode-line--add-local-buttons (fn)
  "buffer-local：在右端钮组前插入 (:eval (FN)) 按钮串（幂等，
mode 重复激活不会叠加同一钮组）。"
  (let* ((fmt (default-value 'mode-line-format))
         (pos (seq-position fmt '(:eval (self/mode-line--right-part)))))
    (when (and pos (not (member `(:eval (,fn)) mode-line-format)))
      (setq-local mode-line-format
                  (append (seq-take fmt pos)
                          (list `(:eval (,fn)))
                          (seq-drop fmt pos))))))

(defcustom self/mode-line-edge-padding 1
  "mode-line 左右两侧边距（列）。"
  :type 'integer
  :group 'self)

(defvar self/mode-line--buttons-cache (make-vector 4 nil)
  "右端按钮串 4 槽位缓存：下标 (dired-p*2 + nf-p) → propertized 串。
零 cons 分配、避免每次 redisplay 滚动帧重复创建 5 份 mouse-map keymap。")

(defvar self/mode-line--right-part-cache nil
  "右端整体（弹性空格 + 按钮串）缓存：#(BTNS PAD RESULT)。")

(defun self/mode-line--buttons ()
  "右端按钮组串（带缓存）。dired 下省去首项 M-x：该场景局部文件操作钮
已占满宽度（40 列下仅余 2 列），且文件管理时 M-x 需求低。"
  (let* ((dired-p (derived-mode-p 'dired-mode))
         (nf-p (self/glyph-nf-p))
         (idx (+ (if dired-p 2 0) (if nf-p 1 0))))
    (or (aref self/mode-line--buttons-cache idx)
        (let ((built (mapconcat #'self/mode-line--button
                                (if dired-p
                                    (cdr self/mode-line--right-buttons)
                                  self/mode-line--right-buttons)
                                nil)))
          (aset self/mode-line--buttons-cache idx built)
          built))))

(defun self/mode-line--clear-buttons-cache (&rest _)
  "主题切换后清空移动端右端按钮与对齐缓存。"
  (fillarray self/mode-line--buttons-cache nil)
  (setq self/mode-line--right-part-cache nil))

(add-hook 'enable-theme-functions #'self/mode-line--clear-buttons-cache)

(defun self/mode-line--right-part ()
  "mode-line 右端整体：弹性空格 + 按钮串（按按钮串与边距缓存，零逐帧分配）。
一次构造按钮串并复用其宽度——弹性空格与按钮串原先是两个 :eval，
每次重绘会把整组按钮（含各自新建的 mouse-map keymap）构造两遍。

弹性空格的对齐说明：官方 `mode-line-format-right-align' 以 right-fringe
（fringe 外缘）为参照，右 fringe 非零的环境里按钮组整体多移一个 fringe
宽，尾钮单元越出文本区右缘、落在 fringe 上的 tap 不派发（真机 × 右侧
约 1/4 不可点）；改以 `right'（文本区右缘）为参照，宽度按当前宽度表
（GUI 与 advance 一致，NF 校验模式已同步置 2）。"
  (let ((btns (self/mode-line--buttons))
        (pad self/mode-line-edge-padding)
        (cache self/mode-line--right-part-cache))
    (if (and cache
             (eq btns (aref cache 0))
             (eql pad (aref cache 1)))
        (aref cache 2)
      (let ((res (concat
                  (propertize
                   " " 'display
                   `(space . (:align-to (- right ,(+ (string-width btns) pad)))))
                  btns)))
        (setq self/mode-line--right-part-cache (vector btns pad res))
        res))))

(defun self/mode-line--mode-name ()
  "mode-name，超 12 列截断（窄屏防挤出右端按钮）。"
  (truncate-string-to-width (format-mode-line mode-name)
                            12 nil nil "…"))

(defun self/mode-line-debug ()
  "弹出 mode-line 排版诊断（窗宽/列宽/字形像素），真机排障取证。"
  (interactive)
  (let ((buf (get-buffer-create "*mode-line 诊断*")))
    (with-current-buffer buf
      (fundamental-mode)
      (erase-buffer)
      (insert
       (format
        "window: %d 列 / %d px   frame-char-width: %d px\n\
fringe 左右(px): %S\n\
string-pixel-width: a=%d 中=%d ·=%d ●=%d F002=%d F00D=%d\n\
string-width: F002=%S F00D=%S ·=%S ●=%S\n\
右组串: %S\n\
右组串宽(列): %S\n\
mode-line 渲染串宽(列): %S"
        (window-total-width) (window-pixel-width) (frame-char-width)
        (butlast (window-fringes) 3)
        (string-pixel-width "a") (string-pixel-width "中")
        (string-pixel-width "·") (string-pixel-width "●")
        (string-pixel-width "\uF002") (string-pixel-width "\uF00D")
        (string-width "\uF002") (string-width "\uF00D")
        (string-width "·") (string-width "●")
        (self/mode-line--buttons)
        (string-width (self/mode-line--buttons))
        (string-width (format-mode-line mode-line-format))))
      (goto-char (point-min)))
    (pop-to-buffer buf)))

(defun self/mode-line--status-dot ()
  "当前 buffer 的状态圆点：文件修改显示实心点，Flomo 首屏显示安静点。"
  (cond
   ((derived-mode-p 'self/flomo-mode) "·")
   ((buffer-modified-p) "●")
   (t "·")))

(defun self/mode-line--position ()
  "阅读/编辑缓冲显示进度百分比；Flomo 首屏省去百分比保持干净。"
  (if (derived-mode-p 'self/flomo-mode)
      ""
    (concat "  " (self/mode-line--percent))))

;; 左段：修改标记 mode-name 百分比；右端按钮组从左到右：
;; 命 面板、寻 导航、» 翻页、换 切缓冲区、× 关闭
(setq-default mode-line-format
              '("%e"
                (:eval (make-string self/mode-line-edge-padding ?\s))
                (:eval (self/mode-line--status-dot))
                " "
                (:eval (self/mode-line--mode-name))
                (:eval (self/mode-line--position))
                (:eval (self/mode-line--right-part))))

;; ─── 编辑行为（自桌面配置移植）───────────────────────────────────────
;; 覆盖选区 / 电配对 / 括号高亮 / CJK 类别折行（word-wrap-by-category）
;; 四处基础编辑开关统一在 self-editing 声明——四档都要，本模块不再重复
;; 设点（否则两处取值漂移时无从判断哪份生效）。
;;
;; 长文档滚动更跟手（fast-but-imprecise-scrolling）属进程级环境变量，
;; 已上提到 core/self-lib.el，四档一次设好。
;;
;; org 目录在 Syncthing 共享存储上：.# 锁文件与 #file# auto-save 文件会
;; 被同步成各端垃圾；丢数据风险由失焦自动保存兜底（见下）
(setq create-lockfiles nil
      auto-save-default nil)

(defvar self/color-scheme-current-mode)

(defun self/ui-touch--style-mode-line (&rest _)
  "为移动端 mode-line 应用扁平、带呼吸边距的现代 App 底栏样式。"
  (when (display-graphic-p)
    (let* ((dark-p (eq (bound-and-true-p self/color-scheme-current-mode) 'dark))
           (bg (if dark-p "#141728" "#f0e9dd"))
           (bg-inactive (if dark-p "#101222" "#f5efe5"))
           (fg (if dark-p "#cfd5e8" "#3a3632"))
           (fg-inactive (if dark-p "#737c9e" "#8c8276"))
           (border (if dark-p "#262b46" "#dfd4c3")))
      (set-face-attribute 'mode-line nil
                          :background bg :foreground fg
                          :overline border
                          :box `(:line-width (6 . 6) :color ,bg)
                          :height 0.90)
      (set-face-attribute 'mode-line-inactive nil
                          :background bg-inactive :foreground fg-inactive
                          :overline border
                          :box `(:line-width (6 . 6) :color ,bg-inactive)
                          :height 0.90))))

(self/ui-touch--style-mode-line)
(add-hook 'enable-theme-functions #'self/ui-touch--style-mode-line)

;; ─── 移动端行号与阅读排版 ───────────────────────────────────────────
;; 仅代码缓冲（prog-mode）保留极窄行号；Org / Markdown / EPUB 等笔记阅读
;; 视图关闭行号与当前行高亮，给足左右留白与行距，对齐现代笔记 App 手感。

(add-hook 'prog-mode-hook #'display-line-numbers-mode)
(setq-default display-line-numbers-width 2)
(set-face-attribute 'line-number nil :height 0.8)
(set-face-attribute 'line-number-current-line nil :height 0.8)

(defun self/ui-touch--setup-prose-buffer ()
  "为移动端笔记与阅读缓冲关闭行号/行高亮，并增加留白与舒适行距。"
  (display-line-numbers-mode -1)
  (setq-local global-hl-line-mode nil)
  (when (fboundp 'hl-line-mode)
    (hl-line-mode -1))
  (when (display-graphic-p)
    (setq-local line-spacing 0.24)
    (setq-local left-margin-width 1
                right-margin-width 1)
    (when (get-buffer-window (current-buffer))
      (set-window-margins (get-buffer-window (current-buffer)) 1 1))))

(dolist (hook '(org-mode-hook markdown-mode-hook gfm-view-mode-hook nov-mode-hook))
  (add-hook hook #'self/ui-touch--setup-prose-buffer 80))

;; ─── 移动端数据保全兜底 ────────────────────────────────────────────
;;
;; 失焦保存的机制本体（空闲 1s 保存改过的本地文件 buffer）统一在
;; self-session 声明——四档共用，本模块只声明不重复定义。
;;
;; 下面两项是**移动端专属兜底**，不上提到共享模块：Android 后台随时可能
;; 被系统杀掉进程，kill-emacs-hook 不执行、after-focus-change-function 在
;; Android 端口的触发也未证实，故需要更「笨」的地板手段。

(declare-function self/user-file-buffer-p "self-session"
  "当前 buffer 是否为可保存的本地用户文件 buffer。")

(declare-function recentf-save-list "recentf")
;; 下面整个 Android 分支在 byte-compile 时被跳过，其中的 defun 不会被
;; 登记，故对分支内的互调显式声明。
(declare-function self/recentf-save "self-ui-touch")
(declare-function self/save-buffer-and-recentf "self-ui-touch")

;; Platform: android
(when self:android-p
  ;; 访问文件定期真保存：直写访问文件、无 #file# 垃圾。30s 定时器是 FUSE
  ;; 共享存储上写频率的保守取值，代价是被杀时最多丢 30s 编辑。
  (setq auto-save-visited-interval 30)
  (auto-save-visited-mode 1)

  ;; 持久化 recentf 列表：后台被杀前由显式保存点触发。
  (defun self/recentf-save ()
    "把 recentf 列表立即落盘。"
    (when (bound-and-true-p recentf-mode)
      (recentf-save-list)))

  (defun self/save-buffer-and-recentf ()
    "保存当前 buffer 并持久化 recentf 列表（tool-bar 保存按钮用）。
交互命令：M-x self/save-buffer-and-recentf，也被 tool-bar 的「存」钮绑定。"
    (interactive)
    (save-buffer)
    (self/recentf-save)))

(provide 'self-ui-touch)
;;; self-ui-touch.el ends here
