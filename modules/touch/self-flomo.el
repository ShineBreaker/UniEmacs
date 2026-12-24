;;; self-flomo.el --- Flomo 速记首屏：移动端卡片美学与懒加载扩展坞 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: portable
;; Requires: self-lib self-glyph self-touch self-org
;; Packages: 无
;;
;; 手机端没有常驻 server——每次打开应用都是一次冷启动。首屏直接落到本模块
;; 的纯内建 Flomo 风格速记页：不加载 dashboard / org / org-agenda /
;; org-roam / vertico，打开即写闪念。
;;
;; 视觉层次（自动适配 Modus 浅色暖纸 / 深色夜空两套调色板）：
;; · 顶部品牌栏：大字号标题、日期问候、速记计数与右侧图标胶囊
;; · 闪念输入卡：纯白/提亮纸面输入区（非输入区只读防误删）+ 剪贴板/新笔记/翡翠「发送」
;; · 2×3 快捷工作台：等宽彩色图标磁贴，按需懒加载全部 Emacs 特色能力
;; · 最近闪念卡片流：最新在前、左侧翡翠色标、时间戳 + 标题 + 正文摘要
;; · 最近笔记列表：轻量目录 stat + 前 4KB 标题提取，零 SQLite 开销
;;
;;; Code:

(defvar self:android-p)
(defvar self:org-directory)
(defvar self:org-roam-directory)
(defvar self:org-inbox-file)
(defvar self/touch-storage-root)
(defvar self/color-scheme-current-mode)

(declare-function self/glyph "self-glyph")
(declare-function self/touch-show-keyboard "self-touch")
(declare-function self/android-storage-granted-p "self-touch")
(declare-function self/android-request-storage-access "self-touch")
(declare-function self/new-note "self-org")
(declare-function self/inbox-open "self-org")
(declare-function self/clipboard-content "self-org")
(declare-function self/org-open-agenda "self-org")
(declare-function self/org--ensure-directories "self-org")
(declare-function self/roam-find-or-browse "self-roam")
(declare-function self/mobile-command-palette "self-touch-completion")
(declare-function self/perf-report "self-misc")
(declare-function self/color-scheme-toggle "self-theme")

;; ─── 设计令牌与 Face 体系（浅色暖纸 / 深色夜空） ────────────────────

(defconst self/flomo--palette-light
  '(:card-bg "#eee6d8" :card-border "#dfd5c4" :input-bg "#ffffff"
    :pill-bg "#ebe2d3" :accent "#26735c" :accent-fg "#ffffff" :stripe "#2f856b"
    :fg-strong "#1d1a16" :fg "#454039" :fg-muted "#857b6f"
    :kicker "#8a8073" :link "#26735c"
    :dock-inbox "#26735c" :dock-roam "#7b4699" :dock-agenda "#ba6a18"
    :dock-cmd "#285ea8" :dock-md "#49667d" :dock-epub "#ba4938")
  "浅色主题（modus-operandi-tinted）移动端调色板。")

(defconst self/flomo--palette-dark
  '(:card-bg "#171c31" :card-border "#262d4d" :input-bg "#1e2440"
    :pill-bg "#1c223b" :accent "#36a682" :accent-fg "#061812" :stripe "#48c49b"
    :fg-strong "#f2f5ff" :fg "#c6cee6" :fg-muted "#7f8aae"
    :kicker "#7a86ab" :link "#58cba4"
    :dock-inbox "#58cba4" :dock-roam "#c594ea" :dock-agenda "#eba954"
    :dock-cmd "#73a9ff" :dock-md "#88abc7" :dock-epub "#f08272")
  "深色主题（modus-vivendi-tinted）移动端调色板。")

(defface self/flomo-brand-face '((t :weight bold :height 1.24))
  "Flomo 顶栏品牌图标 face。" :group 'self)
(defface self/flomo-title-face '((t :weight bold :height 1.24))
  "Flomo 顶栏标题 face。" :group 'self)
(defface self/flomo-subtitle-face '((t :height 0.82))
  "Flomo 顶栏日期与统计副标题 face。" :group 'self)
(defface self/flomo-kicker-face '((t :weight semi-bold :height 0.80))
  "区块小标题 face。" :group 'self)
(defface self/flomo-link-face '((t :height 0.80))
  "区块右侧轻量文字链接 face。" :group 'self)
(defface self/flomo-composer-face '((t :extend t))
  "速记输入区提亮纸面 face。" :group 'self)
(defface self/flomo-composer-hint-face '((t :height 0.80 :slant italic :extend t))
  "输入卡顶部引导语 face。" :group 'self)
(defface self/flomo-cta-face '((t :weight bold :height 0.88))
  "主操作「发送」翡翠胶囊按钮 face。" :group 'self)
(defface self/flomo-pill-face '((t :height 0.85))
  "次级胶囊按钮 face。" :group 'self)
(defface self/flomo-icon-pill-face '((t :height 0.88))
  "顶栏静默图标按钮 face。" :group 'self)
(defface self/flomo-tile-face '((t :weight medium :height 0.88))
  "工作台磁贴表面 face。" :group 'self)
(defface self/flomo-card-face '((t :weight semi-bold :height 0.92 :extend t))
  "速记卡片标题行 face。" :group 'self)
(defface self/flomo-card-meta-face '((t :height 0.74 :extend t))
  "速记卡片时间戳行 face。" :group 'self)
(defface self/flomo-card-body-face '((t :height 0.82 :extend t))
  "速记卡片正文摘要行 face。" :group 'self)
(defface self/flomo-card-stripe-face '((t :weight bold))
  "速记卡片左侧翡翠色标 face。" :group 'self)
(defface self/flomo-note-face '((t :height 0.90))
  "最近笔记标题行 face。" :group 'self)
(defface self/flomo-note-date-face '((t :height 0.76))
  "最近笔记右侧日期 face。" :group 'self)
(defface self/flomo-tag-face '((t :height 0.76 :weight medium))
  "Flomo #标签 胶囊 face。" :group 'self)
(defface self/flomo-tag-active-face '((t :height 0.76 :weight bold))
  "当前选中筛选的 #标签 胶囊 face。" :group 'self)

(defun self/flomo--dark-p ()
  "当前是否为深色主题。"
  (or (eq (bound-and-true-p self/color-scheme-current-mode) 'dark)
      (eq (frame-parameter nil 'background-mode) 'dark)))

(defun self/flomo--color (key)
  "按当前深浅色返回设计令牌 KEY 的十六进制色值。"
  (plist-get (if (self/flomo--dark-p)
                 self/flomo--palette-dark
               self/flomo--palette-light)
             key))

(defvar self/flomo--applied-mode nil
  "上次同步 Flomo face 时的深浅色模式（`dark' 或 `light'）。
同一主题下重复渲染首屏时跳过 19 次 `set-face-attribute'。")

(defun self/flomo--apply-faces (&optional force)
  "把当前主题的设计令牌同步到全部 Flomo face。
FORCE 非 nil 或深浅色模式变化时才重设 face。"
  (let ((mode (if (self/flomo--dark-p) 'dark 'light)))
    (when (or force (not (eq mode self/flomo--applied-mode)))
      (setq self/flomo--applied-mode mode)
      (let ((card (self/flomo--color :card-bg))
            (input (self/flomo--color :input-bg))
            (pill (self/flomo--color :pill-bg))
            (accent (self/flomo--color :accent))
            (accent-fg (self/flomo--color :accent-fg))
            (strong (self/flomo--color :fg-strong))
            (fg (self/flomo--color :fg))
            (muted (self/flomo--color :fg-muted)))
        (set-face-attribute 'self/flomo-brand-face nil :foreground accent)
        (set-face-attribute 'self/flomo-title-face nil :foreground strong)
        (set-face-attribute 'self/flomo-subtitle-face nil :foreground muted)
        (set-face-attribute 'self/flomo-kicker-face nil :foreground (self/flomo--color :kicker))
        (set-face-attribute 'self/flomo-link-face nil :foreground (self/flomo--color :link))
        (set-face-attribute 'self/flomo-composer-face nil :background input :foreground strong)
        (set-face-attribute 'self/flomo-composer-hint-face nil :background input :foreground muted)
        (set-face-attribute 'self/flomo-cta-face nil
                            :background accent :foreground accent-fg
                            :box `(:line-width (8 . 4) :color ,accent))
        (set-face-attribute 'self/flomo-pill-face nil
                            :background pill :foreground fg
                            :box `(:line-width (6 . 4) :color ,pill))
        (set-face-attribute 'self/flomo-icon-pill-face nil
                            :background pill :foreground muted
                            :box `(:line-width (5 . 3) :color ,pill))
        (set-face-attribute 'self/flomo-tile-face nil
                            :background card :foreground strong
                            :box `(:line-width (6 . 5) :color ,card))
        (set-face-attribute 'self/flomo-card-face nil :background card :foreground strong)
        (set-face-attribute 'self/flomo-card-meta-face nil :background card :foreground muted)
        (set-face-attribute 'self/flomo-card-body-face nil :background card :foreground fg)
        (set-face-attribute 'self/flomo-card-stripe-face nil
                            :background card :foreground (self/flomo--color :stripe))
        (set-face-attribute 'self/flomo-note-face nil :foreground strong)
        (set-face-attribute 'self/flomo-note-date-face nil :foreground muted)
        (set-face-attribute 'self/flomo-tag-face nil
                            :background pill :foreground (self/flomo--color :link)
                            :box `(:line-width (4 . 2) :color ,pill))
        (set-face-attribute 'self/flomo-tag-active-face nil
                            :background accent :foreground accent-fg
                            :box `(:line-width (4 . 2) :color ,accent))))))

;; ─── 首屏模式、窗口留白与输入区状态 ─────────────────────────────────

(defvar-local self/flomo--input-start nil
  "闪念输入区起始 marker（buffer-local）。")
(defvar-local self/flomo--input-end nil
  "闪念输入区结束 marker（buffer-local）。")
(defvar-local self/flomo--input-ov nil
  "为输入区持续着色纸面背景的 overlay。")
(defvar-local self/flomo--last-width nil
  "上次渲染时的窗口列宽，用于避开无关重绘。")
(defvar-local self/flomo--active-tag nil
  "当前选中的 #标签 筛选条件；nil 表示显示全部闪念。")
(defvar self/flomo--memo-cache nil
  "收件箱纯文本解析缓存：(FILE MTIME SIZE . ALL-MEMOS)。
文件未变更时重绘首屏、切换标签筛选或窗口缩放直接复用，零磁盘重读。")
(defvar self/flomo--note-title-cache (make-hash-table :test #'equal)
  "笔记标题缓存：FILE → (MTIME SIZE . TITLE)，文件未改动时零磁盘读。")
(defvar self/flomo--resize-timer nil
  "窗口尺寸变化后的防抖重绘 timer。")

(defvar touch-screen-display-keyboard)
(defvar touch-screen-keyboard-function)
(defvar touch-screen-enable-hscroll)

(defun self/flomo--in-composer-p ()
  "当前光标是否位于闪念输入区内（供 `touch-screen-keyboard-function' 判断）。"
  (and (markerp self/flomo--input-start)
       (markerp self/flomo--input-end)
       (<= (marker-position self/flomo--input-start) (point))
       (<= (point) (marker-position self/flomo--input-end))))

(define-derived-mode self/flomo-mode fundamental-mode "Flomo"
  "Flomo 速记首屏模式：现代移动端卡片布局、保护只读外壳与可编辑输入区。"
  (display-line-numbers-mode -1)
  (setq-local global-hl-line-mode nil)
  (when (fboundp 'hl-line-mode)
    (hl-line-mode -1))
  (let ((dt (make-display-table)))
    (set-display-table-slot dt 'truncation ?\s)
    (setq-local buffer-display-table dt))
  ;; 触屏防误触与防意外弹键盘：
  ;; 1. 仅点进输入区时才弹系统软键盘（外围滚动/点按按钮绝不乱弹键盘）；
  ;; 2. 首屏专为竖屏定宽设计，关闭横向滑动避免斜向翻页把页面拖偏。
  (setq-local truncate-lines t
              word-wrap t
              line-spacing 0.22
              cursor-type '(bar . 2)
              left-margin-width 2
              right-margin-width 2
              touch-screen-display-keyboard nil
              touch-screen-keyboard-function #'self/flomo--in-composer-p
              touch-screen-enable-hscroll nil
              buffer-read-only nil)
  (self/flomo--apply-window-margins))

(define-key self/flomo-mode-map (kbd "C-c C-c") #'self/flomo-submit)

(defun self/flomo--apply-window-margins (&optional win)
  "在 WIN（或当前 buffer 所在窗口）应用干净的左右页边距并去掉 fringe。"
  (let ((w (or win (get-buffer-window (current-buffer)))))
    (when (and w (display-graphic-p))
      (set-window-fringes w 0 0)
      (set-window-margins w 2 2))))

(defun self/flomo--content-width ()
  "当前窗口内可用的安全文本列宽（优先本缓冲窗口，未显示时取选中窗口）。"
  (let* ((buf-win (get-buffer-window (current-buffer)))
         (win (or buf-win (selected-window))))
    (cond
     ((and buf-win (window-live-p buf-win))
      (max 26 (- (window-body-width buf-win) 1)))
     ((and win (window-live-p win) (not noninteractive))
      (max 26 (- (window-total-width win) 5)))
     (t 32))))

(defun self/flomo--spacer (height)
  "插入一个 HEIGHT 倍行高的空白呼吸间隔行。"
  (insert (propertize "\n" 'face `(:height ,height) 'read-only t)))

(defun self/flomo--align-col (col)
  "生成右对齐到确定整数列 COL 的空白占位串（buffer 正文下跨前端稳定）。"
  (propertize " " 'display `(space :align-to ,(max 1 col))))

(defun self/flomo--dispatch-tap (&optional event)
  "统一分发 Flomo 可点击元素的点按动作（全页共用一份 keymap，零逐项分配）。"
  (interactive (list last-input-event))
  (let* ((pos (if (mouse-event-p event)
                  (posn-point (event-start event))
                (point)))
         (action (and (number-or-marker-p pos)
                      (get-text-property pos 'self/flomo-action))))
    (cond
     ((commandp action) (call-interactively action))
     ((functionp action) (funcall action)))))

(defconst self/flomo--shared-tap-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mouse-1] #'self/flomo--dispatch-tap)
    (define-key map [mouse-2] #'self/flomo--dispatch-tap)
    (define-key map (kbd "RET") #'self/flomo--dispatch-tap)
    map)
  "Flomo 全部按钮/磁贴/卡片共用的点按 keymap。
严禁绑定 `touchscreen-begin'：按下即触发会绕过 `touch-screen-translate-touch'
的手势识别，导致手指在卡片/按钮上滑动翻页时瞬间误触；只绑 `mouse-1'/`mouse-2'
即可让滑动走原生滚动、原地抬手才合成点击。")

(defun self/flomo--pill (text face command help)
  "构造带 FACE 样式的可点击胶囊文本串。"
  (propertize text
              'face face
              'mouse-face 'highlight
              'help-echo help
              'keymap self/flomo--shared-tap-map
              'self/flomo-action command
              'pointer 'hand))

(defun self/flomo--greeting ()
  "按当前小时返回简短问候语。"
  (let ((hour (string-to-number (format-time-string "%H"))))
    (cond ((< hour 6) "夜深了")
          ((< hour 12) "早上好")
          ((< hour 18) "下午好")
          (t "晚上好"))))

(defun self/flomo--input-text ()
  "返回当前输入区的纯文本内容（无输入区时返回空串）。"
  (if (and (markerp self/flomo--input-start)
           (markerp self/flomo--input-end)
           (eq (marker-buffer self/flomo--input-start) (current-buffer))
           (eq (marker-buffer self/flomo--input-end) (current-buffer)))
      (buffer-substring-no-properties (marker-position self/flomo--input-start)
                                      (marker-position self/flomo--input-end))
    ""))

;; ─── 速记写入与读取（纯文本，零 org 加载） ───────────────────────────

(defun self/flomo-append-memo (text)
  "把 TEXT 以纯文本追加到 `self:org-inbox-file'，不加载 org-mode。
首行作标题、其余行作正文，格式为 `* [YYYY-MM-DD Day HH:MM] 标题'。
返回写入的标题。"
  (let* ((trimmed (string-trim-right text))
         (lines (split-string trimmed "\n"))
         (title (string-trim (or (car lines) "")))
         (body (mapconcat #'identity (cdr lines) "\n"))
         (stamp (format-time-string "%Y-%m-%d %a %H:%M"))
         (dir (file-name-directory self:org-inbox-file)))
    (when (and dir (not (file-directory-p dir)))
      (make-directory dir t))
    (with-temp-buffer
      (insert (format "\n* [%s] %s\n" stamp title))
      (unless (string-empty-p body)
        (insert body "\n"))
      (append-to-file (point-min) (point-max) self:org-inbox-file))
    title))

(defun self/flomo--extract-preview ()
  "从当前行之后扫描首个非空正文行（遇下条 `* ' 或属性抽屉停止）。"
  (save-excursion
    (let (preview)
      (while (and (not preview) (= (forward-line 1) 0))
        (let ((text (string-trim
                     (buffer-substring-no-properties
                      (line-beginning-position) (line-end-position)))))
          (cond
           ((string-prefix-p "* " text) (goto-char (point-max)))
           ((or (string-empty-p text)
                (string-prefix-p ":" text)
                (string-prefix-p "#+" text))
            nil)
           (t (setq preview text)))))
      preview)))

(defun self/flomo--extract-tags (text)
  "从 TEXT 提取去重后的 #标签 列表（如 `#灵感'、`#读书/笔记'）。
要求 `#' 位于行首、空白或左括号之后（排除 URL 中的 `#frag'），并剥除
尾部中英文标点，同时保护全局 match-data 不被破坏。"
  (save-match-data
    (let ((pos 0)
          (tags nil))
      (while (string-match
              "\\(?:^\\|[ \t\n\r(\\[（【]\\)#\\([^ \t\n\r#,，。！？；：]+\\)"
              text pos)
        (let ((raw (string-trim-right
                    (match-string 1 text)
                    "[].,;:!?)}）」』\"'”’]+")))
          (unless (string-empty-p raw)
            (let ((tag (concat "#" raw)))
              (unless (member tag tags)
                (push tag tags)))))
        (setq pos (match-end 1)))
      (nreverse tags))))

(defun self/flomo--parse-inbox-all ()
  "读取并解析 `self:org-inbox-file' 全部 `* ' 速记（最新在前），带 mtime/size 缓存。
纯文本扫描，绝不加载 org-mode。"
  (when (file-exists-p self:org-inbox-file)
    (let* ((attrs (file-attributes self:org-inbox-file))
           (sig (list self:org-inbox-file
                      (file-attribute-modification-time attrs)
                      (file-attribute-size attrs))))
      (if (equal sig (car-safe self/flomo--memo-cache))
          (cdr self/flomo--memo-cache)
        (let ((entries nil)
              (line 0))
          (with-temp-buffer
            (insert-file-contents self:org-inbox-file)
            (goto-char (point-min))
            (while (not (eobp))
              (setq line (1+ line))
              (let ((text (buffer-substring-no-properties
                           (line-beginning-position) (line-end-position))))
                (when (string-match "^\\* \\(?:\\[\\([^]]+\\)\\] \\)?\\(.*\\)$" text)
                  (let* ((time (match-string 1 text))
                         (title (or (match-string 2 text) ""))
                         (preview (self/flomo--extract-preview))
                         (tags (self/flomo--extract-tags
                                (concat title " " (or preview "")))))
                    (push (list :title title
                                :time time
                                :preview preview
                                :tags tags
                                :line line)
                          entries))))
              (forward-line 1)))
          (setq self/flomo--memo-cache (cons sig entries))
          entries)))))

(defun self/flomo--recent-memos (&optional n tag)
  "读 `self:org-inbox-file' 末尾最近 N 条 `* ' 速记，**最新在前**返回（默认 5）。
TAG 非 nil 时仅返回包含该 #标签 的条目。纯文本扫描，不加载 org-mode。"
  (let ((limit (or n 5))
        (entries (self/flomo--parse-inbox-all))
        (out nil)
        (i 0))
    (while (and entries (< i limit))
      (let ((item (car entries)))
        (when (or (null tag) (member tag (plist-get item :tags)))
          (push item out)
          (setq i (1+ i))))
      (setq entries (cdr entries)))
    (nreverse out)))

(defun self/flomo--collect-tags (entries &optional limit)
  "从最近 ENTRIES 中收集高频 #标签（最多 LIMIT 个，默认 6）。"
  (let ((counts nil))
    (dolist (memo entries)
      (dolist (tag (plist-get memo :tags))
        (let ((cell (assoc tag counts)))
          (if cell
              (setcdr cell (1+ (cdr cell)))
            (push (cons tag 1) counts)))))
    (let ((sorted (sort counts (lambda (a b) (> (cdr a) (cdr b)))))
          (out nil)
          (i 0)
          (cap (or limit 6)))
      (while (and sorted (< i cap))
        (push (car (car sorted)) out)
        (setq sorted (cdr sorted)
              i (1+ i)))
      (nreverse out))))

(defun self/flomo--toggle-tag-filter (tag)
  "切换 Flomo 首屏的 #标签 筛选条件 TAG 并保留草稿重绘。"
  (setq self/flomo--active-tag
        (if (equal self/flomo--active-tag tag) nil tag))
  (self/flomo--render t))

(defun self/flomo--short-time (stamp)
  "把 `2026-12-24 Thu 11:20' 精简为优雅的 `12-24 11:20'。"
  (cond
   ((null stamp) "")
   ((string-match "[0-9]\\{4\\}-\\([0-9-]+\\) [^ ]+ \\([0-9:]+\\)" stamp)
    (format "%s %s" (match-string 1 stamp) (match-string 2 stamp)))
   (t stamp)))

(defun self/flomo--note-title-read (file)
  "从 FILE 前 4KB 读取显示标题（优先 #+title:，次选首行，回退文件名）。"
  (or (ignore-errors
        (with-temp-buffer
          (insert-file-contents file nil 0 4096)
          (goto-char (point-min))
          (let (title line)
            (while (and (not (eobp)) (not (or title line)))
              (let ((text (string-trim
                           (buffer-substring-no-properties
                            (line-beginning-position) (line-end-position)))))
                (cond
                 ((string-match "\\`#\\+title:[ \t]*\\(.*\\)" text)
                  (let ((value (string-trim (match-string 1 text))))
                    (unless (string-empty-p value) (setq title value))))
                 ((and (not (string-empty-p text))
                       (not (string-prefix-p "#+" text))
                       (not (string-prefix-p ":" text)))
                  (setq line (replace-regexp-in-string "\\`[ \t*]+" "" text)))))
              (forward-line 1))
            (or title line))))
      (file-name-nondirectory file)))

(defun self/flomo--note-title (file &optional attrs)
  "笔记 FILE 的显示标题，按 (mtime, size) 缓存避免重复 4KB 读盘。
ATTRS 可选传入已 stat 的 `file-attributes' 省去二次 stat。"
  (let* ((attrs (or attrs (file-attributes file)))
         (mtime (and attrs (file-attribute-modification-time attrs)))
         (size (and attrs (file-attribute-size attrs)))
         (cached (gethash file self/flomo--note-title-cache)))
    (if (and attrs cached
             (equal mtime (nth 0 cached))
             (eql size (nth 1 cached)))
        (nth 2 cached)
      (let ((title (self/flomo--note-title-read file)))
        (when attrs
          (puthash file (list mtime size title) self/flomo--note-title-cache))
        title))))

(defun self/flomo--recent-note-items (&optional n)
  "最近修改的 N 篇 roam 笔记 (FILE . ATTRS) 列表（默认 4），一次 stat 排序。"
  (when (file-directory-p self:org-roam-directory)
    (let ((limit (or n 4))
          (entries (sort (directory-files-and-attributes
                          self:org-roam-directory t "\\.org\\'")
                         (lambda (a b)
                           (time-less-p
                            (file-attribute-modification-time (cdr b))
                            (file-attribute-modification-time (cdr a))))))
          (out nil)
          (i 0))
      (while (and entries (< i limit))
        (push (car entries) out)
        (setq entries (cdr entries)
              i (1+ i)))
      (nreverse out))))

(defun self/flomo--recent-notes (&optional n)
  "最近修改的 N 篇 roam 笔记路径（默认 4），一次 stat 排序、零 SQLite。"
  (mapcar #'car (self/flomo--recent-note-items n)))

(defun self/flomo--note-date-label (file &optional attrs today yesterday)
  "返回 FILE 修改时间的简短中文日期（今天 / 昨天 / MM-DD）。
可选传入已 stat 的 ATTRS 以及 TODAY / YESTERDAY 避免循环内重复计算。"
  (let* ((attrs (or attrs (file-attributes file)))
         (mtime (and attrs (file-attribute-modification-time attrs)))
         (day (and mtime (format-time-string "%Y-%m-%d" mtime)))
         (today (or today (format-time-string "%Y-%m-%d")))
         (yesterday (or yesterday
                        (format-time-string
                         "%Y-%m-%d" (time-subtract (current-time) (days-to-time 1))))))
    (cond ((null day) "")
          ((equal day today) "今天")
          ((equal day yesterday) "昨天")
          (t (format-time-string "%m-%d" mtime)))))

(defun self/flomo-open-memo (line)
  "打开收件箱并跳到 LINE 行（速记卡片点击动作）。"
  (self/org--ensure-directories)
  (find-file self:org-inbox-file)
  (goto-char (point-min))
  (forward-line (1- line)))

;; ─── 区块渲染：顶栏 / 闪念输入卡 / 工作台磁贴 / 卡片流 / 笔记 ─────────

(defun self/flomo--render-header (memo-count width)
  "渲染顶部应用栏：品牌标题、右侧刷新/深浅色图标钮与日期副标题。"
  (let* ((theme-icon (if (self/flomo--dark-p)
                         (self/glyph "\uF185" "浅")
                       (self/glyph "\uF186" "深")))
         (refresh-btn (self/flomo--pill
                       (format " %s " (self/glyph "\uF021" "刷"))
                       'self/flomo-icon-pill-face #'self/flomo-refresh
                       "刷新卡片流"))
         (theme-btn (self/flomo--pill
                     (format " %s " theme-icon)
                     'self/flomo-icon-pill-face #'self/color-scheme-toggle
                     "切换深浅色主题"))
         (right (concat refresh-btn "  " theme-btn))
         (target-col (- width (+ (string-width right) 2))))
    (insert (propertize (self/glyph "\uF0E7" "✦") 'face 'self/flomo-brand-face)
            " "
            (propertize "闪念" 'face 'self/flomo-title-face)
            (self/flomo--align-col target-col)
            right "\n")
    (insert (propertize
             (format "%s · %s · %d 条速记\n"
                     (format-time-string "%m月%d日 %a")
                     (self/flomo--greeting)
                     memo-count)
             'face 'self/flomo-subtitle-face))))

;; Platform: android
(defun self/flomo--insert-permission-notice ()
  "Android 存储权限未授予时插入一键申请提示；其他平台静默。"
  (when (and self:android-p (not (self/android-storage-granted-p)))
    (self/flomo--spacer 0.35)
    (insert (propertize (concat (self/glyph "\uF071" "!") " 未授予存储权限 ")
                        'face 'self/flomo-subtitle-face)
            (self/flomo--pill " 点我授权 " 'self/flomo-cta-face
                              #'self/android-request-storage-access
                              "申请外部存储权限")
            "\n")))

(defun self/flomo--render-composer (draft width)
  "渲染提亮纸面速记输入卡与底部操作行；DRAFT 非空时恢复草稿。
注意：输入区背景 overlay 不在此处创建，而在整页插入完成后按最终
`input-start'/`input-end' 精准贴上，避免 rear-advance 吞没下方卡片。"
  (self/flomo--spacer 0.40)
  (insert (propertize "\n" 'face '(:inherit self/flomo-composer-face :height 0.25)))
  (insert (propertize (format " %s 记下此刻的想法…\n" (self/glyph "\uF040" "✎"))
                      'face 'self/flomo-composer-hint-face))
  (put-text-property (point-min) (point) 'read-only t)
  (put-text-property (1- (point)) (point) 'rear-nonsticky '(read-only face))
  ;; 输入区：保留 1 个换行符让 start 严格小于 end；用户输入总落在 end 之前。
  (let ((start (copy-marker (point) nil)))
    (insert "\n")
    (setq self/flomo--input-start start
          self/flomo--input-end (copy-marker (point) nil))
    (when (and draft (not (string-empty-p draft)))
      (save-excursion
        (goto-char start)
        (insert draft))))
  (let ((after-start (point)))
    (insert (propertize "\n" 'face '(:inherit self/flomo-composer-face :height 0.30)))
    (self/flomo--spacer 0.38)
    (let* ((clip-btn (self/flomo--pill
                      (format " %s 剪贴板 " (self/glyph "\uF0EA" "贴"))
                      'self/flomo-pill-face #'self/flomo-quick-clip
                      "剪贴板直接追加到收件箱"))
           (new-btn (self/flomo--pill
                     (format " %s 新笔记 " (self/glyph "\uF15C" "新"))
                     'self/flomo-pill-face #'self/new-note
                     "新建带时间戳的 .org 笔记"))
           (send-btn (self/flomo--pill
                      (format " %s 发送 " (self/glyph "\uF1D8" "发"))
                      'self/flomo-cta-face #'self/flomo-submit
                      "发送闪念到收件箱（C-c C-c）"))
           (left-w (+ (string-width clip-btn) 2 (string-width new-btn)))
           (send-col (max (+ left-w 2) (- width (+ (string-width send-btn) 2)))))
      (insert clip-btn "  " new-btn
              (self/flomo--align-col send-col)
              send-btn "\n"))
    (put-text-property after-start (point) 'read-only t)))

(defconst self/flomo--dock-rows
  '((("\uF01C" "收" "收件" :dock-inbox self/inbox-open "打开收件箱")
     ("\uF0C1" "链" "双链" :dock-roam self/roam-find-or-browse "双链查找")
     ("\uF073" "程" "议程" :dock-agenda self/org-open-agenda "今日议程"))
    (("\uF120" "命" "命令" :dock-cmd self/mobile-command-palette "触屏命令面板")
     ("\uF0F6" "文" "文稿" :dock-md self/flomo-open-markdown "打开 Markdown")
     ("\uF02D" "书" "阅读" :dock-epub self/flomo-open-epub "打开 EPUB")))
  "工作台 2×3 磁贴定义：(NF图标 回退 标题 色键 命令 帮助)。")

(defun self/flomo--render-tile (spec tile-w)
  "渲染单个等宽工作台磁贴（目标宽 TILE-W 列），带独立色图标与柔和卡片底。"
  (let* ((icon (self/glyph (nth 0 spec) (nth 1 spec)))
         (label (nth 2 spec))
         (icon-color (self/flomo--color (nth 3 spec)))
         (cmd (nth 4 spec))
         (help (nth 5 spec))
         (card (self/flomo--color :card-bg))
         (core-w (+ (string-width icon) 1 (string-width label)))
         (pad-total (max 2 (- tile-w core-w)))
         (pad-l (make-string (max 1 (/ pad-total 2)) ?\s))
         (pad-r (make-string (max 1 (- pad-total (/ pad-total 2))) ?\s))
         (text (concat
                (propertize pad-l 'face 'self/flomo-tile-face)
                (propertize icon
                            'face `(:inherit self/flomo-tile-face
                                    :foreground ,icon-color
                                    :background ,card))
                (propertize (concat " " label pad-r) 'face 'self/flomo-tile-face))))
    (propertize text
                'mouse-face 'highlight
                'help-echo help
                'keymap self/flomo--shared-tap-map
                'self/flomo-action cmd
                'pointer 'hand)))

(defun self/flomo--render-dock (width)
  "按窗口宽度 WIDTH 渲染等宽三列对齐的 2×3 快捷工作台。"
  (self/flomo--spacer 0.55)
  (insert (propertize "工作台\n" 'face 'self/flomo-kicker-face))
  (self/flomo--spacer 0.25)
  (let* ((col-step (max 10 (/ width 3)))
         (tile-w (max 8 (- col-step 2))))
    (dolist (row self/flomo--dock-rows)
      (let ((idx 0))
        (dolist (spec row)
          (when (> idx 0)
            (insert (self/flomo--align-col (* idx col-step))))
          (insert (self/flomo--render-tile spec tile-w))
          (setq idx (1+ idx))))
      (insert "\n")
      (self/flomo--spacer 0.42))))

(defun self/flomo--render-section-bar (title right-items width)
  "渲染区块标题栏：左侧 TITLE，右侧右对齐 RIGHT-ITEMS（(文字 命令 帮助) 列表）。"
  (let* ((links (mapconcat
                 (lambda (it)
                   (self/flomo--pill (nth 0 it) 'self/flomo-link-face
                                     (nth 1 it) (nth 2 it)))
                 right-items "   "))
         (target-col (- width (+ (string-width links) 1))))
    (insert (propertize title 'face 'self/flomo-kicker-face))
    (when right-items
      (insert (self/flomo--align-col (max (+ (string-width title) 2) target-col))
              links))
    (insert "\n")))

(defun self/flomo--render-memo-card (memo width)
  "渲染单张 Flomo 风格速记卡片：翡翠左侧标 + 时间戳 + 标题 + 正文摘要。
仅在卡片标题与右上角「打开 ›」挂点按 keymap，正文摘要与上下留白保留为
纯滚动安全区，进一步避免翻页停手时误开卡片。"
  (let* ((stripe (propertize "▎ " 'face 'self/flomo-card-stripe-face))
         (target-line (plist-get memo :line))
         (time (self/flomo--short-time (plist-get memo :time)))
         (title (or (plist-get memo :title) ""))
         (preview (plist-get memo :preview))
         (max-w (max 18 (- width 4)))
         (cmd (lambda () (self/flomo-open-memo target-line)))
         (open-lbl (format "打开 %s" (self/glyph "\uF105" "›")))
         (open-col (max 14 (- width (+ (string-width open-lbl) 2))))
         (meta-str (format "%s %s" (self/glyph "\uF017" "·")
                           (if (string-empty-p time) "刚刚" time))))
    (insert (propertize "\n" 'face '(:inherit self/flomo-card-face :height 0.24)))
    (insert stripe
            (propertize meta-str 'face 'self/flomo-card-meta-face)
            (propertize " "
                        'face 'self/flomo-card-meta-face
                        'display `(space :align-to ,open-col))
            (propertize (concat open-lbl "\n")
                        'face `(:inherit self/flomo-card-meta-face
                                :foreground ,(self/flomo--color :link))
                        'mouse-face 'highlight
                        'keymap self/flomo--shared-tap-map
                        'self/flomo-action cmd
                        'help-echo "点击打开该条闪念"
                        'pointer 'hand))
    (insert stripe
            (propertize (concat (truncate-string-to-width title max-w nil nil "…") "\n")
                        'face 'self/flomo-card-face
                        'mouse-face 'highlight
                        'keymap self/flomo--shared-tap-map
                        'self/flomo-action cmd
                        'help-echo "点击打开该条闪念"
                        'pointer 'hand))
    (when (and preview (not (string-empty-p preview)))
      (insert stripe
              (propertize (concat (truncate-string-to-width preview max-w nil nil "…") "\n")
                          'face 'self/flomo-card-body-face)))
    (let ((tags (plist-get memo :tags)))
      (when tags
        (insert stripe)
        (dolist (tag tags)
          (let ((target tag))
            (insert (self/flomo--pill
                     (concat " " tag " ")
                     (if (equal tag self/flomo--active-tag)
                         'self/flomo-tag-active-face
                       'self/flomo-tag-face)
                     (lambda () (interactive) (self/flomo--toggle-tag-filter target))
                     (format "按 %s 筛选闪念" tag))
                    " ")))
        (insert "\n")))
    (insert (propertize "\n" 'face '(:inherit self/flomo-card-face :height 0.24)))
    (self/flomo--spacer 0.35)))

(defun self/flomo--render-tag-bar (tags width)
  "有 #标签 时渲染单行筛选胶囊条（全部 + 热门标签），超宽自动截停防折行。"
  (when tags
    (let ((used 0))
      (let ((all-chip (self/flomo--pill
                       " 全部 "
                       (if (null self/flomo--active-tag)
                           'self/flomo-tag-active-face
                         'self/flomo-tag-face)
                       (lambda () (interactive) (self/flomo--toggle-tag-filter nil))
                       "显示全部闪念")))
        (insert all-chip " ")
        (setq used (+ used (string-width all-chip) 2)))
      (dolist (tag tags)
        (let* ((target tag)
               (chip (self/flomo--pill
                      (concat " " tag " ")
                      (if (equal tag self/flomo--active-tag)
                          'self/flomo-tag-active-face
                        'self/flomo-tag-face)
                      (lambda () (interactive) (self/flomo--toggle-tag-filter target))
                      (format "筛选 %s" tag)))
               (w (+ (string-width chip) 2)))
          (when (<= (+ used w) width)
            (insert chip " ")
            (setq used (+ used w)))))
      (insert "\n")
      (self/flomo--spacer 0.26))))

(defun self/flomo--render-memos (memos tags width)
  "渲染最近闪念卡片流与可选 #标签 筛选条。"
  (self/flomo--spacer 0.25)
  (self/flomo--render-section-bar
   (if self/flomo--active-tag
       (format "最近闪念 · %s" self/flomo--active-tag)
     "最近闪念")
   `((,(format "全部 %s" (self/glyph "\uF105" "›"))
      self/inbox-open "打开完整收件箱"))
   width)
  (self/flomo--spacer 0.22)
  (self/flomo--render-tag-bar tags width)
  (if (null memos)
      (insert (propertize (if self/flomo--active-tag
                              (format "  没有带 %s 的闪念\n" self/flomo--active-tag)
                            "  还没有闪念，在上方写下第一条吧\n")
                          'face 'self/flomo-subtitle-face))
    (dolist (memo memos)
      (self/flomo--render-memo-card memo width))))

(defun self/flomo--render-notes (width)
  "渲染最近修改的笔记列表，右侧对齐日期与目录/自检入口。"
  (self/flomo--spacer 0.30)
  (self/flomo--render-section-bar
   "最近笔记"
   `((,(format "%s 目录" (self/glyph "\uF07B" "目"))
      self/flomo-open-notes-dir "打开笔记目录")
     (,(format "%s 自检" (self/glyph "\uF0E4" "检"))
      self/perf-report "真机性能报告"))
   width)
  (self/flomo--spacer 0.18)
  (let ((notes (self/flomo--recent-note-items 4)))
    (if (null notes)
        (insert (propertize "  暂无长期笔记\n" 'face 'self/flomo-subtitle-face))
      (let ((today (format-time-string "%Y-%m-%d"))
            (yesterday (format-time-string
                        "%Y-%m-%d" (time-subtract (current-time) (days-to-time 1))))
            (icon (propertize (self/glyph "\uF15C" "·")
                              'face `(:foreground ,(self/flomo--color :dock-inbox)))))
        (dolist (entry notes)
          (let* ((file (car entry))
                 (attrs (cdr entry))
                 (date (self/flomo--note-date-label file attrs today yesterday))
                 (date-w (string-width date))
                 (max-w (max 14 (- width date-w 6)))
                 (title (truncate-string-to-width (self/flomo--note-title file attrs)
                                                  max-w nil nil "…"))
                 (path file)
                 (row-start (point))
                 (cmd (lambda () (find-file path))))
            (insert " " icon " "
                    (propertize title 'face 'self/flomo-note-face)
                    (self/flomo--align-col (- width (+ date-w 1)))
                    (propertize (concat date "\n") 'face 'self/flomo-note-date-face))
            (add-text-properties row-start (point)
                                 (list 'keymap self/flomo--shared-tap-map
                                       'self/flomo-action cmd
                                       'mouse-face 'highlight
                                       'help-echo "点击打开笔记（按需加载 org-mode）"
                                       'pointer 'hand))))))))

(defun self/flomo--attach-composer-overlay ()
  "在整页渲染完成后为输入区范围精准挂上纸面背景 overlay。"
  (when (overlayp self/flomo--input-ov)
    (delete-overlay self/flomo--input-ov))
  (when (and (markerp self/flomo--input-start)
             (markerp self/flomo--input-end))
    (setq self/flomo--input-ov
          (make-overlay (marker-position self/flomo--input-start)
                        (marker-position self/flomo--input-end)
                        nil nil nil))
    (overlay-put self/flomo--input-ov 'face 'self/flomo-composer-face)
    (overlay-put self/flomo--input-ov 'line-prefix
                 (propertize " " 'face 'self/flomo-composer-face))
    (overlay-put self/flomo--input-ov 'wrap-prefix
                 (propertize " " 'face 'self/flomo-composer-face))))

(defun self/flomo--render (&optional keep-input)
  "重建 Flomo 首屏；KEEP-INPUT 非 nil 时保留输入区草稿与光标偏移。"
  (self/flomo--apply-faces)
  (self/flomo--apply-window-margins)
  (let* ((draft (and keep-input (self/flomo--input-text)))
         (draft-offset (when (and keep-input (self/flomo--in-composer-p))
                         (- (point) (marker-position self/flomo--input-start))))
         (width (self/flomo--content-width))
         (all-memos (self/flomo--parse-inbox-all))
         (tags (self/flomo--collect-tags all-memos 6))
         (memos (self/flomo--recent-memos 5 self/flomo--active-tag))
         (inhibit-read-only t))
    (setq self/flomo--last-width width)
    (erase-buffer)
    (self/flomo--spacer 0.35)
    (self/flomo--render-header (length all-memos) width)
    (self/flomo--insert-permission-notice)
    (self/flomo--render-composer draft width)
    (let ((tail-start (point)))
      (self/flomo--render-dock width)
      (self/flomo--render-memos memos tags width)
      (self/flomo--render-notes width)
      (self/flomo--spacer 0.45)
      (put-text-property tail-start (point) 'read-only t))
    (self/flomo--attach-composer-overlay)
    (set-buffer-modified-p nil)
    (let* ((start (marker-position self/flomo--input-start))
           (max-pos (+ start (length (or draft "")))))
      (goto-char (min max-pos (+ start (or draft-offset 0)))))))

;; ─── 主题切换与窗口尺寸联动 ──────────────────────────────────────────

(defun self/flomo--refresh-if-live (&rest _)
  "主题切换后刷新所有 Flomo 首屏的配色与布局，保留草稿。"
  (self/flomo--apply-faces t)
  (let ((buf (get-buffer "*Flomo 速记*")))
    (when (buffer-live-p buf)
      (with-current-buffer buf
        (when (derived-mode-p 'self/flomo-mode)
          (self/flomo--render t))))))

(defun self/flomo--on-window-resize (&optional _frame)
  "窗口宽度变化时防抖重绘 Flomo 首屏，保证卡片与磁贴永不换行溢出。"
  (when (timerp self/flomo--resize-timer)
    (cancel-timer self/flomo--resize-timer))
  (setq self/flomo--resize-timer
        (run-with-idle-timer
         0.2 nil
         (lambda ()
           (let ((buf (get-buffer "*Flomo 速记*")))
             (when (buffer-live-p buf)
               (with-current-buffer buf
                 (when (and (derived-mode-p 'self/flomo-mode)
                            (not (eql self/flomo--last-width
                                      (self/flomo--content-width))))
                   (self/flomo--render t)))))))))

(add-hook 'enable-theme-functions #'self/flomo--refresh-if-live)
(add-hook 'window-size-change-functions #'self/flomo--on-window-resize)
(add-hook 'window-buffer-change-functions #'self/flomo--on-window-resize)

;; ─── 交互命令 ────────────────────────────────────────────────────────

(defun self/flomo-submit ()
  "发送输入区内容为纯文本闪念，清空输入并刷新卡片流。"
  (interactive)
  (let ((text (self/flomo--input-text)))
    (if (string-empty-p (string-trim text))
        (message "输入为空，未发送")
      (self/flomo-append-memo text)
      (self/flomo--render)
      (message "已发送闪念"))))

(defun self/flomo-quick-clip ()
  "把剪贴板文本直接纯文本追加到收件箱（零 org 加载），并刷新存活的 Flomo 首屏。"
  (interactive)
  (let ((clip (self/clipboard-content)))
    (if (or (null clip) (string-empty-p (string-trim clip)))
        (message "剪贴板为空，未速存")
      (self/flomo-append-memo clip)
      (let ((buf (get-buffer "*Flomo 速记*")))
        (when (buffer-live-p buf)
          (with-current-buffer buf
            (when (derived-mode-p 'self/flomo-mode)
              (self/flomo--render t)))))
      (message "已速存到收件箱"))))

(defun self/flomo-refresh ()
  "刷新 Flomo 首屏卡片流，保留输入区草稿。"
  (interactive)
  (self/flomo--render t))

(defun self/flomo--pick-file (prompt regexp)
  "在 org 根或共享存储中读取文件并打开，文件名需匹配 REGEXP。"
  (when (and self:android-p (fboundp 'self/touch-show-keyboard))
    (self/touch-show-keyboard))
  (let* ((root (if (and (boundp 'self/touch-storage-root)
                        (file-directory-p self/touch-storage-root))
                   self/touch-storage-root
                 self:org-directory))
         (dir (if (file-directory-p root) root default-directory))
         (file (read-file-name prompt dir nil t nil
                               (lambda (name)
                                 (or (file-directory-p name)
                                     (and (string-match-p regexp name) t))))))
    (when (and file (not (string-empty-p file)))
      (find-file file))))

(defun self/flomo-open-notes-dir ()
  "打开长期笔记目录（Dired），方便浏览全部笔记。"
  (interactive)
  (self/org--ensure-directories)
  (let ((dir (if (file-directory-p self:org-roam-directory)
                 self:org-roam-directory
               self:org-directory)))
    (dired dir)))

(defun self/flomo-open-markdown ()
  "按需打开 Markdown 文件（限定 org 根/共享存储）。"
  (interactive)
  (self/flomo--pick-file "打开 Markdown: " "\\.\\(?:md\\|markdown\\)\\'"))

(defun self/flomo-open-epub ()
  "按需打开 EPUB 文件（限定 org 根/共享存储）。"
  (interactive)
  (self/flomo--pick-file "打开 EPUB: " "\\.epub\\'"))

(defun self/flomo-home-buffer ()
  "打开并返回 Flomo 速记首屏 buffer（`initial-buffer-choice' 入口）。"
  (interactive)
  (let ((buf (get-buffer-create "*Flomo 速记*")))
    (with-current-buffer buf
      (unless (derived-mode-p 'self/flomo-mode)
        (self/flomo-mode))
      (self/flomo--render))
    (when (called-interactively-p 'any)
      (switch-to-buffer buf))
    buf))

(unless noninteractive
  (setq initial-buffer-choice #'self/flomo-home-buffer))

(provide 'self-flomo)
;;; self-flomo.el ends here
