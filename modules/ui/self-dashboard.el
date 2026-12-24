;;; self-dashboard.el --- 启动欢迎屏：启动路由、版心排版与导航仪表盘 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: standard
;; Requires: self-org（`self/org--ensure-agenda-file'）、self-help-zh（`self/show-help'）；
;;           self-discover（`self/emacs-tour'）可选调用；知识库按钮按
;;           `agenote-knowledge-browse' 能力可选显示（个人层）。
;; Packages: dashboard, nerd-icons
;;
;; standard 档专属的桌面欢迎屏（移动端 portable 档已使用独立纯内建的
;; `self-flomo'，本文件不再承载窄屏触屏代码，保持高度精简）：
;;
;; ─── 启动路由 ────────────────────────────────────────────────────
;;
;; · daemon 场景：`initial-buffer-choice' 指向 `self/dashboard-initial-buffer'，
;;   无文件参数的 `emacsclient -c' 直接进入欢迎屏，带文件参数照常开文件。
;; · standalone 场景：不设全局 `initial-buffer-choice'（否则 `emacs foo.el'
;;   会被 command-line-1 强行切成「左 dashboard + 右文件」的分屏），改由
;;   `emacs-startup-hook' 仅在无文件打开且停留在 `*scratch*' 时全屏展开。
;;
;; ─── 重绘控制与单次 agenda 缓存 ───────────────────────────────────
;;
;; · 宽度记忆 `self/dashboard--rendered-width'：窗口正文宽未变时跳过重绘；
;; · resize 防抖：拖拽窗口时只挂一个 0.3s idle timer，静止后按最终宽刷一次；
;; · agenda 单次缓存：上游 `dashboard-insert-section' 宏会对列表参数求值 4 次，
;;   在单次渲染入口 let 绑定缓存，把 4 次全量 `org-map-entries' 降为 1 次。

;;; Code:

(require 'dashboard)
(require 'nerd-icons)

;; ─── 声明 ───────────────────────────────────────────────────────────

(declare-function self/show-help "self-help-zh")
(declare-function self/org--ensure-agenda-file "self-org")
(declare-function project-switch-project "project")
(declare-function nerd-icons-octicon "nerd-icons")
(declare-function agenote-knowledge-browse "agenote")
(declare-function self/emacs-tour "self-discover")
(declare-function org-clocking-p "org")
(declare-function org-clock-goto "org-clock")
(defvar dashboard-set-navigator)
(defvar dashboard-banner-logo-title)

;; ─── 版心计算 ──────────────────────────────────────────────────────

(defcustom self:dashboard-content-ratio 0.78
  "Dashboard 版心占窗口正文宽度的比例，两侧留白各占 (1-ratio)/2。"
  :type 'number
  :group 'self)

(defcustom self:dashboard-min-content-width 40
  "触发重绘的最小版心宽度（列），避免拖拽经过极窄中间态时画坏。"
  :type 'integer
  :group 'self)

(defcustom self:dashboard-line-spacing 6
  "板块内行间距（像素），标题与条目统一生效。"
  :type 'integer
  :group 'self)

(defconst self:dashboard-heading-indent 4
  "标题行缩进列数。")

(defun self/dashboard--content-width (&optional window)
  "WINDOW（默认 selected）下的 dashboard 版心宽度（列）。"
  (floor (* self:dashboard-content-ratio
            (window-body-width window))))

;; ─── 路径压缩与截断 ────────────────────────────────────────────────

(defun self/dashboard--dir-initial (dir)
  "返回目录 DIR 压缩成的首字母项（隐藏目录保留前导点）。"
  (cond ((string-empty-p dir) dir)
        ((string-prefix-p "." dir)
         (if (> (length dir) 1)
             (concat "." (substring dir 1 2))
           dir))
        (t (substring dir 0 1))))

(defun self/dashboard--compress-middle-dirs (abbrev)
  "把 ABBREV 的中间目录压为首字母，保留首段与文件名。"
  (let* ((parts (split-string abbrev "/" t))
         (len (length parts))
         (head (car parts))
         (file (car (last parts)))
         (middle (seq-subseq parts 1 (1- len)))
         (compressed '()))
    (dolist (dir middle)
      (push (self/dashboard--dir-initial dir) compressed))
    (concat head "/"
            (mapconcat #'identity (nreverse compressed) "/")
            "/" file)))

(defun self/dashboard--truncate-to-width (path width)
  "PATH 超出 WIDTH 列时按显示宽度安全截断补 ...（CJK 占 2 列）。"
  (if (<= (string-width path) width)
      path
    (if (<= width 3)
        "..."
      (let ((limit (- width 3))
            (chars 0)
            (cols 0))
        (catch 'exceed
          (dolist (ch (string-to-list path))
            (let ((w (char-width ch)))
              (when (> (+ cols w) limit)
                (throw 'exceed t))
              (setq cols (+ cols w)
                    chars (1+ chars)))))
        (concat (substring path 0 chars) "...")))))

(defun self/dashboard--shorten-path (path _type)
  "dashboard-shorten-path 的替代：先压中间目录为首字母，仍超版心再截断。"
  (let* ((abbrev (abbreviate-file-name path))
         (width (- (self/dashboard--content-width) 6))
         (parts (split-string abbrev "/" t))
         (p (if (<= (length parts) 3)
                abbrev
              (self/dashboard--compress-middle-dirs abbrev))))
    (self/dashboard--truncate-to-width p (max 16 width))))

;; ─── 品牌横幅、导览与 Emacs 每日技巧 ───────────────────────────────

(defconst self:dashboard-banner-ascii
  "███████╗  ███╗   ███╗   █████╗    ██████╗  ███████╗
██╔════╝  ████╗ ████║  ██╔══██╗  ██╔════╝  ██╔════╝
█████╗    ██╔████╔██║  ███████║  ██║       ███████╗
██╔══╝    ██║╚██╔╝██║  ██╔══██║  ██║       ╚════██║
███████╗  ██║ ╚═╝ ██║  ██║  ██║  ╚██████╗  ███████║
╚══════╝  ╚═╝     ╚═╝  ╚═╝  ╚═╝   ╚═════╝  ╚══════╝"
  "Dashboard 顶部 ASCII banner。")

(defconst self:dashboard-heading-keys
  '("C-c o a" "C-x C-r" "C-x p p")
  "各标题行右缘显示的快捷键，顺序与 `dashboard-items' 一致。")

(defconst self:dashboard-tips
  '("窄化专注：C-x n t 只看当前函数，再按一次恢复全文件"
    "活体求值：C-c e = 在任意文件就地求值 Lisp 或 Calc 数学公式"
    "对照窄化：C-x 4 i 同一文件左右分屏对照窄化，实时共享文本"
    "批量改名：Dired 内按 C-x C-q 把文件名当文本改，C-c C-c 落盘"
    "结果即编辑：Occur (M-s o) 或 Grep 结果页按 e 就地编辑回写"
    "键盘宏：F3 开始录制、F4 结束/回放，C-x C-k i 生成 Lisp 代码"
    "多剪贴板：C-x r s 存选区到寄存器、C-x r i 随时插入不覆写"
    "3 分钟掌握全部独门绝技：按 C-c h t 打开互动导览与实验场")
  "Dashboard 底部轮播的 Emacs 独门技巧提示。")

;; ─── 顶部导航按钮 ───────────────────────────────────────────────────

(defun self/dashboard-button-icon (name)
  "取 dashboard 导航按钮的 nerd-icons octicon 图标串。"
  (if (display-graphic-p)
      (nerd-icons-octicon name :height 1.15 :v-adjust -0.05)
    ""))

(defun self/dashboard-goto-clock-or-agenda (&rest _)
  "Dashboard 按钮：正在计时的任务则跳转，否则打开今日议程。"
  (interactive)
  (require 'org-clock)
  (call-interactively
   (if (org-clocking-p) #'org-clock-goto #'org-agenda-list)))

(defun self/dashboard-jump-bookmark (&rest _)
  "Dashboard 按钮：交互式跳转书签。"
  (interactive)
  (call-interactively #'bookmark-jump))

(defun self/dashboard-browse-knowledge (&rest _)
  "Dashboard 按钮：打开知识库总览（个人层提供 agenote 时可用）。"
  (interactive)
  (if (and (featurep 'self-agenote) (fboundp 'agenote-knowledge-browse))
      (call-interactively #'agenote-knowledge-browse)
    (user-error "当前未启用个人层知识库（M-x self/toggle-personal-modules）")))

(defun self/dashboard-show-shortcuts (&rest _)
  "Dashboard 按钮：打开快捷键帮助。"
  (interactive)
  (call-interactively #'self/show-help))

(defun self/dashboard-show-tour (&rest _)
  "Dashboard 按钮：打开 Emacs 纯正体验导览。"
  (interactive)
  (if (fboundp 'self/emacs-tour)
      (call-interactively #'self/emacs-tour)
    (message "按 <f1> ? 查看快捷键帮助")))

(defun self/dashboard--nav-buttons ()
  "桌面导航按钮单行排布：计时 · 书签 · 导览（或知识库）· 快捷键。"
  (let ((third (if (featurep 'self-agenote)
                   (list (self/dashboard-button-icon "nf-oct-book") "知识库"
                         "知识库总览 (RET 打开卡片)"
                         #'self/dashboard-browse-knowledge)
                 (list (self/dashboard-button-icon "nf-oct-rocket") "独门导览"
                       "3 分钟上手 Emacs 独门绝技 (C-c h t)"
                       #'self/dashboard-show-tour))))
    (list
     (list
      (list (self/dashboard-button-icon "nf-oct-clock") "计时/议程"
            "计时的任务: 跳转；否则打开今日议程"
            #'self/dashboard-goto-clock-or-agenda)
      (list (self/dashboard-button-icon "nf-oct-bookmark") "书签"
            "跳转书签 (C-x r b)"
            #'self/dashboard-jump-bookmark)
      third
      (list (self/dashboard-button-icon "nf-oct-question") "快捷键"
            "快捷键帮助 (F1 ?)"
            #'self/dashboard-show-shortcuts)))))

;; ─── 标题装饰与版心居中 ─────────────────────────────────────────────

(defun self/dashboard-insert-heading-deco (fn heading &optional shortcut icon)
  "HEADING 两侧加短装饰线 `──── icon 标题 ────'。"
  (prog1 (funcall fn heading shortcut icon)
    (save-excursion
      (goto-char (line-beginning-position))
      (insert (propertize "──── " 'face 'shadow)))
    (insert (propertize " ────" 'face 'shadow))))

(advice-add #'dashboard-insert-heading :around
            #'self/dashboard-insert-heading-deco)

(defun self/dashboard--heading-overlay-p (ov)
  "OV 是有效的板块标题 overlay 时返回 t。"
  (and (eq (overlay-get ov 'face) 'dashboard-heading)
       (> (overlay-end ov) (overlay-start ov))))

(defun self/dashboard--heading-overlays ()
  "收集 dashboard buffer 内有效的标题 overlay，按位置升序返回。"
  (let (ovs)
    (dolist (ov (overlays-in (point-min) (point-max)))
      (when (self/dashboard--heading-overlay-p ov)
        (push ov ovs)))
    (sort (nreverse ovs)
          (lambda (a b) (< (overlay-start a) (overlay-start b))))))

(defun self/dashboard--replace-section-separator (ov separator)
  "把板块尾第一段空行换成 SEPARATOR，并为板块内行加行间距。"
  (save-excursion
    (goto-char (overlay-start ov))
    (let ((lines '())
          blank)
      (while (and (not blank) (< (point) (point-max)))
        (let ((beg (line-beginning-position))
              (end (line-end-position)))
          (if (= end beg)
              (setq blank t)
            (push (cons beg end) lines)
            (forward-line 1))))
      (when blank
        (dolist (line lines)
          (put-text-property (car line) (cdr line)
                             'line-spacing self:dashboard-line-spacing))
        (delete-region (line-beginning-position) (line-end-position))
        (insert separator)))))

(defun self/dashboard--indent-heading (ov)
  "标题行缩进 `self:dashboard-heading-indent' 列，并把 OV 拨回原位。"
  (goto-char (overlay-start ov))
  (let ((line-start (line-beginning-position))
        (off-s (- (overlay-start ov) (line-beginning-position)))
        (off-e (- (overlay-end ov) (line-beginning-position))))
    (goto-char line-start)
    (let ((prefix (get-text-property line-start 'line-prefix)))
      (insert (propertize
               (make-string self:dashboard-heading-indent ?\s)
               'line-prefix prefix
               'line-spacing self:dashboard-line-spacing))
      (move-overlay ov
                    (+ line-start self:dashboard-heading-indent off-s)
                    (+ line-start self:dashboard-heading-indent off-e)))))

(defun self/dashboard--suffix-heading-key (ov key width icon-w)
  "把 KEY 右贴到标题行行尾，补齐到 WIDTH 版心宽。"
  (let* ((name (or (overlay-get ov 'display)
                   (buffer-substring-no-properties
                    (overlay-start ov) (overlay-end ov))))
         (used (+ self:dashboard-heading-indent 5 icon-w
                  (string-width name))))
    (goto-char (line-end-position))
    (insert (concat
             (make-string
              (max 1 (- width used (string-width key))) ?\s)
             (propertize key 'face 'font-lock-comment-face)))))

(defun self/dashboard--tty-width (str)
  "STR 在终端（TTY）下的显示列数（校正 box-drawing 宽度为 1）。"
  (let ((w 0))
    (dotimes (i (length str))
      (let ((ch (aref str i)))
        (setq w (+ w (if (and (>= ch #x2500) (<= ch #x257F))
                         1
                       (char-width ch))))))
    w))

;; Platform: gui, tty
(defun self/dashboard--line-width (str)
  "STR 的显示列数：GUI 走插件的像素量法，TTY 走终端列宽校正。"
  (if (display-graphic-p)
      (dashboard-str-len str)
    (self/dashboard--tty-width str)))

(defun self/dashboard--displayed-text (beg end)
  "BEG..END 的显示文本：把 overlay `display' 替换计入测量。"
  (let ((str (buffer-substring-no-properties beg end))
        (shift 0))
    (dolist (ov (overlays-in beg end))
      (let ((disp (overlay-get ov 'display)))
        (when (stringp disp)
          (let* ((s (+ shift (max 0 (- (overlay-start ov) beg))))
                 (e (+ shift (min (length str)
                                  (- (overlay-end ov) beg))))
                 (tail (substring str (min e (length str)))))
            (setq str (concat (substring str 0 (min s (length str)))
                              disp tail)
                  shift (+ shift (- (length disp) (- e s))))))))
    str))

(defun self/dashboard--center-line (body-width)
  "把当前行按自身行宽居中；超过 BODY-WIDTH 不加前缀防左溢。"
  (let* ((beg (line-beginning-position))
         (end (line-end-position))
         (w (self/dashboard--line-width
             (self/dashboard--displayed-text beg end))))
    (when (and (> w 0) (<= w body-width))
      (let ((p (propertize
                " " 'display
                `(space . (:align-to (- center ,(/ w 2)))))))
        (add-text-properties beg end
                             (list 'line-prefix p 'indent-prefix p))))))

(defun self/dashboard--center-groups (ovs width window)
  "分组居中：板块区共用版心前缀，其余行逐行自身居中。"
  (remove-text-properties (point-min) (point-max)
                          '(line-prefix nil indent-prefix nil))
  (let* ((sec-beg (save-excursion
                    (goto-char (overlay-start (car ovs)))
                    (line-beginning-position)))
         (sec-end (save-excursion
                    (goto-char (point-max))
                    (search-backward "─" nil t)
                    (line-end-position)))
         (block-prefix (propertize
                        " " 'display
                        `(space . (:align-to (- center ,(/ width 2))))))
         (body-width (window-body-width window)))
    (save-excursion
      (goto-char (point-min))
      (while (< (point) sec-beg)
        (self/dashboard--center-line body-width)
        (forward-line 1))
      (add-text-properties sec-beg sec-end
                           `(line-prefix ,block-prefix
                                         indent-prefix ,block-prefix))
      (dolist (ov ovs)
        (save-excursion
          (goto-char (overlay-start ov))
          (self/dashboard--center-line body-width)))
      (goto-char sec-end)
      (while (and (< (point) (point-max))
                  (progn (forward-line 1) t))
        (self/dashboard--center-line body-width)))))

(defun self/dashboard--section-separator (width)
  "按版心宽 WIDTH 生成板块尾部的主题融合细分割线。"
  (propertize
   (make-string
    (max 1 (/ (* width (frame-char-width))
              (max 1 (string-pixel-width "─")))) ?─)
   'face 'shadow))

(defun self/dashboard--localize-empty-items ()
  "把 dashboard 英文空状态文案本地化为柔和中文提示。"
  (save-excursion
    (goto-char (point-min))
    (while (search-forward "--- No items ---" nil t)
      (replace-match (propertize "（暂无条目）" 'face 'shadow) t t))))

(defun self/dashboard--heading-pairs (ovs keys)
  "把标题 overlay OVS 与右贴快捷键 KEYS 按倒序配对为 (OV . KEY)。"
  (let (pairs)
    (dolist (ov ovs)
      (when keys
        (push (cons ov (pop keys)) pairs)))
    pairs))

(defun self/dashboard--decorate-heading (ov key separator width icon-w)
  "对单个标题 OV 执行三步装饰：分割线、缩进、右贴快捷键 KEY。"
  (when key
    (self/dashboard--replace-section-separator ov separator)
    (self/dashboard--indent-heading ov)
    (self/dashboard--suffix-heading-key ov key width icon-w)))

(defun self/dashboard--decorate-headings (&optional window)
  "渲染后装饰标题行、右贴快捷键、行间距与分割线，最后分组居中。"
  (when-let* ((window (or window (selected-window)))
              (buf (get-buffer dashboard-buffer-name)))
    (with-current-buffer buf
      (let* ((width (self/dashboard--content-width window))
             (icon-w (if (and (dashboard-display-icons-p)
                              dashboard-set-heading-icons)
                         2 0))
             (separator (self/dashboard--section-separator width))
             (ovs (self/dashboard--heading-overlays))
             (inhibit-read-only t))
        (self/dashboard--localize-empty-items)
        (dolist (pair (self/dashboard--heading-pairs
                       ovs self:dashboard-heading-keys))
          (self/dashboard--decorate-heading (car pair) (cdr pair)
                                            separator width icon-w))
        (when ovs
          (self/dashboard--center-groups ovs width window))))))

;; ─── 渲染窗口定位、尺寸防抖与自愈 ──────────────────────────────────

(defvar self/dashboard--rendered-width nil
  "上次渲染 dashboard 时的窗口正文宽度。")

(defvar self/dashboard--resize-timer nil
  "Resize 合并刷新的 pending idle timer。")

(defun self/dashboard--real-frame-p (frame)
  "FRAME 是否为用户可见的真实 frame（排除 daemon 哑初始终端帧）。"
  (and (frame-live-p frame)
       (or (not (daemonp))
           (frame-parameter frame 'client))))

(defun self/dashboard--dashboard-window ()
  "返回真实 frame 中显示 dashboard 的窗口，无则 nil。"
  (let (found)
    (dolist (w (get-buffer-window-list dashboard-buffer-name nil 0))
      (when (and (not found) (self/dashboard--real-frame-p (window-frame w)))
        (setq found w)))
    found))

(defun self/dashboard--refresh-in-window (&optional win)
  "在显示 dashboard 的窗口 WIN 上下文里强制重渲染并装饰。"
  (when-let* ((win (or win (self/dashboard--dashboard-window))))
    (with-selected-window win
      (setq self/dashboard--rendered-width (window-body-width win))
      (setq dashboard-navigator-buttons (self/dashboard--nav-buttons))
      (dashboard-open)
      (self/dashboard--decorate-headings win))))

(defun self/dashboard--refresh-if-stale ()
  "目标窗口宽度与上次渲染不同时才重渲染 dashboard。"
  (when-let* ((win (self/dashboard--dashboard-window)))
    (and (>= (self/dashboard--content-width win)
             self:dashboard-min-content-width)
         (/= (window-body-width win)
             (or self/dashboard--rendered-width 0))
         (self/dashboard--refresh-in-window win))))

(defun self/dashboard--on-frame-make (&rest _)
  "新 client frame 就绪后，渲染宽度不匹配才重渲染自愈。"
  (run-at-time 0 nil #'self/dashboard--refresh-if-stale))

(defun self/dashboard--on-resize-idle ()
  "Resize 静止后的合并刷新回调。"
  (setq self/dashboard--resize-timer nil)
  (self/dashboard--refresh-if-stale))

(defun self/dashboard--on-resize (frame)
  "FRAME 尺寸变化时防抖重渲染 dashboard，避免拖拽过程卡顿。"
  (when (and (self/dashboard--real-frame-p frame)
             (get-buffer-window dashboard-buffer-name frame))
    (unless self/dashboard--resize-timer
      (setq self/dashboard--resize-timer
            (run-with-idle-timer
             0.3 nil #'self/dashboard--on-resize-idle)))))

;; ─── agenda 扫描单次缓存 ───────────────────────────────────────────

(defvar self/dashboard--agenda-once nil
  "单次渲染内的 agenda 请求级缓存。")

(defun self/dashboard--agenda-scan-once (orig &rest _)
  "dashboard-get-agenda 的 :around advice：单次渲染内只扫一次。"
  (or self/dashboard--agenda-once
      (setq self/dashboard--agenda-once (funcall orig))))

(defun self/dashboard--insert-lists-once (orig &rest args)
  "dashboard-insert-startupify-lists 的 :around advice：绑定单次缓存。"
  (let ((self/dashboard--agenda-once nil))
    (apply orig args)))

;; ─── 启动路由与插件配置 ─────────────────────────────────────────────

(defun self/dashboard-initial-buffer ()
  "打开并装饰 dashboard buffer（供 daemon `initial-buffer-choice' 与启动钩子使用）。"
  (self/org--ensure-agenda-file)
  (require 'org-agenda)
  (setq dashboard-navigator-buttons (self/dashboard--nav-buttons))
  (let ((buffer (dashboard-open)))
    (self/dashboard--decorate-headings)
    (setq self/dashboard--rendered-width (window-body-width))
    buffer))

(defun self/dashboard--open-on-standalone-startup ()
  "独立启动且未传入文件参数时，在主窗口打开欢迎屏。
避免把 `initial-buffer-choice' 暴露给 standalone 命令行文件参数，导致
`emacs file.el' 被切分成左 dashboard + 右文件的双窗。"
  (when (and (not noninteractive)
             (not (daemonp))
             (one-window-p)
             (null (buffer-file-name))
             (string= (buffer-name) "*scratch*"))
    (switch-to-buffer (self/dashboard-initial-buffer))))

(defun self/dashboard--mode-setup ()
  "Dashboard 缓冲区视觉降噪：关闭当前行高亮与行号，避免亮条横贯标题。"
  (setq-local global-hl-line-mode nil)
  (when (fboundp 'hl-line-mode)
    (hl-line-mode -1))
  (display-line-numbers-mode -1))

(add-hook 'dashboard-mode-hook #'self/dashboard--mode-setup)

(unless noninteractive
  (if (daemonp)
      (setq initial-buffer-choice #'self/dashboard-initial-buffer)
    (add-hook 'emacs-startup-hook
              #'self/dashboard--open-on-standalone-startup)))

(setq dashboard-center-content t
      dashboard-show-shortcuts nil
      dashboard-set-heading-icons t
      dashboard-set-navigator t
      dashboard-icon-type 'nerd-icons
      dashboard-heading-icons '((recents . "nf-oct-history")
                                (agenda . "nf-oct-calendar")
                                (projects . "nf-oct-rocket"))
      dashboard-startup-banner 'ascii
      dashboard-banner-ascii self:dashboard-banner-ascii
      dashboard-banner-logo-title "欢迎回到 Emacs · 万物皆 Buffer，一切可编程"
      dashboard-items '((agenda . 5) (recents . 6) (projects . 6))
      dashboard-projects-backend 'project-el
      dashboard-projects-switch-function #'project-switch-project
      dashboard-week-agenda nil
      dashboard-filter-agenda-entry #'dashboard-filter-agenda-by-todo
      dashboard-agenda-sort-strategy '(time-up)
      dashboard-agenda-prefix-format "%i %s"
      dashboard-agenda-release-buffers t
      dashboard-item-names '(("Agenda for today:" . "待办")
                             ("Recent Files:" . "最近文件")
                             ("Projects:" . "项目"))
      dashboard-footer-messages self:dashboard-tips
      dashboard-footer-icon (propertize "✦ " 'face 'font-lock-keyword-face)
      dashboard-navigator-buttons (self/dashboard--nav-buttons))

;; dashboard 1.8 的两处内部行为无钩子可配，故用 advice：
;; 1) 两级路径缩写（先缩中间目录，仍超版心再安全截断）；
;; 2) 单次渲染内 memoize agenda 扫描（避免 4 次重复 org-map-entries）。
(advice-add 'dashboard-shorten-path :override
            #'self/dashboard--shorten-path)
(advice-add 'dashboard-get-agenda :around
            #'self/dashboard--agenda-scan-once)
(advice-add 'dashboard-insert-startupify-lists :around
            #'self/dashboard--insert-lists-once)

(add-hook 'server-after-make-frame-hook #'self/dashboard--on-frame-make)
(add-hook 'window-size-change-functions #'self/dashboard--on-resize)

(provide 'self-dashboard)
;;; self-dashboard.el ends here
