;;; self-dired-touch.el --- 移动端目录浏览器：现代文件列表、顶栏导航与触屏操作卡 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: portable
;; Requires: self-glyph, self-ui-touch, self-touch
;; Packages: 无
;;
;; 把 Emacs 内建的 Dired 打磨成适合手机单手浏览的现代目录视图，零第三方依赖，
;; 启动期不 require dired（首次打开目录才生效）：
;; · 顶栏 header-line：大触控「‹ 上级」按钮 + 当前目录名 + 排序/新建/回首屏
;; · 目录优先排序、隐藏无用的 . / .. 与顶行长路径、关闭行号与当前行高亮
;; · 文件类型彩色图标 + Org 笔记自动显示 #+title: 标题 + 右侧日期与「···」操作卡
;; · 严禁绑定 touchscreen-begin，确保长目录滑动翻页顺滑零误触
;;
;;; Code:

(defvar self:android-p)
(defvar self:org-directory)
(defvar self/color-scheme-current-mode)
(defvar dired-mode-map)
(defvar dired-listing-switches)
(defvar dired-kill-when-opening-new-dired-buffer)
(defvar dired-use-ls-dired)
(defvar ls-lisp-dirs-first)
(defvar ls-lisp-use-insert-directory-program)
(defvar touch-screen-display-keyboard)
(defvar touch-screen-enable-hscroll)

(declare-function self/glyph "self-glyph")
(declare-function self/mode-line--button "self-ui-touch")
(declare-function self/mode-line--add-local-buttons "self-ui-touch")
(declare-function self/touch-confirm "self-touch")
(declare-function self/touch-confirm-mode "self-touch")
(declare-function self/touch-show-keyboard "self-touch")
(declare-function self/flomo-home-buffer "self-flomo")
(declare-function self/flomo--note-title "self-flomo")
(declare-function self/flomo--note-date-label "self-flomo")
(declare-function dired-hide-details-mode "dired")
(declare-function dired-mouse-find-file "dired")
(declare-function dired-find-file "dired")
(declare-function dired-up-directory "dired")
(declare-function dired-revert "dired")
(declare-function dired-sort-toggle-or-edit "dired")
(declare-function dired-create-empty-file "dired")
(declare-function dired-create-directory "dired")
(declare-function dired-current-directory "dired")
(declare-function dired-get-filename "dired")
(declare-function dired-move-to-filename "dired")

;; ─── 配色与 Face（与 Flomo 首屏同源，自动跟随 Modus 深浅色） ─────────

(defconst self/dired--palette-light
  '(:bar-bg "#f0e9dd" :bar-border "#dfd4c3" :bar-fg "#1d1a16"
    :pill-bg "#e7decb" :pill-fg "#3a3630" :accent "#26735c"
    :dir "#ba6a18" :org "#26735c" :md "#285ea8"
    :book "#ba4938" :img "#7b4699" :code "#49667d" :muted "#857b6f")
  "浅色主题下的移动端目录配色。")

(defconst self/dired--palette-dark
  '(:bar-bg "#141728" :bar-border "#262b46" :bar-fg "#f2f5ff"
    :pill-bg "#1d223b" :pill-fg "#cdd4ea" :accent "#58cba4"
    :dir "#eba954" :org "#58cba4" :md "#73a9ff"
    :book "#f08272" :img "#c594ea" :code "#88abc7" :muted "#7f8aae")
  "深色主题下的移动端目录配色。")

(defun self/dired--dark-p ()
  "当前是否为深色主题。"
  (or (eq (bound-and-true-p self/color-scheme-current-mode) 'dark)
      (eq (frame-parameter nil 'background-mode) 'dark)))

(defun self/dired--color (key)
  "按当前主题取目录设计令牌 KEY 的色值。"
  (plist-get (if (self/dired--dark-p)
                 self/dired--palette-dark
               self/dired--palette-light)
             key))

(defun self/dired--style-header-line (&rest _)
  "为移动端目录顶栏应用扁平现代 App 导航条样式。"
  (when (display-graphic-p)
    (let ((bg (self/dired--color :bar-bg))
          (fg (self/dired--color :bar-fg))
          (border (self/dired--color :bar-border)))
      (set-face-attribute 'header-line nil
                          :background bg :foreground fg
                          :underline border
                          :box `(:line-width (6 . 6) :color ,bg)
                          :height 0.94))))

(add-hook 'enable-theme-functions #'self/dired--style-header-line)

;; ─── 目录列表行为：目录优先、隐藏 . / ..、不堆积僵尸 buffer ──────────

(setq ls-lisp-dirs-first t
      dired-kill-when-opening-new-dired-buffer t)

(defun self/dired--best-listing-switches ()
  "返回当前平台安全的 `dired-listing-switches'：隐藏 . / ..，支持则目录优先。"
  (if (and (not (bound-and-true-p ls-lisp-use-insert-directory-program))
           (eq system-type 'gnu/linux)
           (executable-find "ls")
           (zerop (call-process "ls" nil nil nil "--group-directories-first" "/dev/null")))
      "-Alh --group-directories-first"
    "-Alh"))

(with-eval-after-load 'dired
  (setq dired-listing-switches (self/dired--best-listing-switches))
  ;; 点按文件或目录一律在当前窗口打开（不触发桌面分屏）；
  ;; 不绑 touchscreen-begin，确保滑动翻页不被抢占。
  (define-key dired-mode-map [mouse-1] #'dired-mouse-find-file)
  (define-key dired-mode-map [mouse-2] #'dired-mouse-find-file))

;; ─── 顶栏导航：‹ 上级 + 当前目录名 + 排序 / 新建 / 首屏 ───────────────

(defun self/dired--header-button (label command help &optional accent-p)
  "构造顶栏可点击按钮（只绑 mouse-1/mouse-2，不抢占滑动）。"
  (let ((map (make-sparse-keymap))
        (fg (if accent-p (self/dired--color :accent) (self/dired--color :pill-fg)))
        (bg (self/dired--color :bar-bg)))
    (define-key map [header-line mouse-1] command)
    (define-key map [header-line mouse-2] command)
    (propertize label
                'face `(:foreground ,fg :background ,bg :weight semi-bold)
                'mouse-face 'highlight
                'local-map map
                'help-echo help
                'pointer 'hand)))

(defun self/dired-touch-new-note ()
  "在当前目录直接新建一条带时间戳的 .org 笔记并打开。"
  (interactive)
  (let* ((dir (dired-current-directory))
         (name (read-string "新建笔记名（留空用时间戳）: ")))
    (let* ((clean (string-trim name))
           (base (if (string-empty-p clean)
                     (format-time-string "%Y%m%d-%H%M%S.org")
                   (if (string-match-p "\\.[a-zA-Z0-9]+\\'" clean)
                       clean
                     (concat clean ".org"))))
           (file (expand-file-name base dir)))
      (find-file file)
      (when self:android-p
        (self/touch-show-keyboard)))))

(defun self/dired-touch-up ()
  "返回上一级目录。"
  (interactive)
  (dired-up-directory))

(defun self/dired-touch-toggle-sort ()
  "在「按名称」与「按修改时间」之间切换目录排序，并保持中文模式名。"
  (interactive)
  (dired-sort-toggle-or-edit)
  (setq-local mode-name "目录"))

(defun self/dired--folder-title ()
  "当前目录的简短显示名（根目录显示 /）。"
  (let* ((dir (directory-file-name (expand-file-name default-directory)))
         (name (file-name-nondirectory dir)))
    (truncate-string-to-width (if (string-empty-p name) "/" name)
                              14 nil nil "…")))

(defvar-local self/dired--header-dir nil
  "目录顶栏缓存键：上次渲染时的 `default-directory'。")
(defvar-local self/dired--header-dark :init
  "目录顶栏缓存键：上次渲染时的深色主题标志。")
(defvar-local self/dired--header-gui :init
  "目录顶栏缓存键：上次渲染时的图形帧标志。")
(defvar-local self/dired--header-cache nil
  "移动端目录顶栏渲染串缓存，滚动重绘零分配。")

(defun self/dired--header-line ()
  "生成移动端目录顶栏字符串（按目录、主题与图形能力标量缓存，零逐帧分配）。"
  (let ((dark (and (self/dired--dark-p) t))
        (gui (and (display-graphic-p) t)))
    (if (and self/dired--header-cache
             (eq default-directory self/dired--header-dir)
             (eq dark self/dired--header-dark)
             (eq gui self/dired--header-gui))
        self/dired--header-cache
      (let* ((up (self/dired--header-button
                  (format " %s 上级 " (self/glyph "\uF104" "‹"))
                  #'self/dired-touch-up "返回上一级目录" t))
             (title (propertize
                     (format " %s %s" (self/glyph "\uF07C" "") (self/dired--folder-title))
                     'face `(:foreground ,(self/dired--color :bar-fg) :weight bold)))
             (sort-btn (self/dired--header-button
                        (format " %s " (self/glyph "\uF0DC" "排"))
                        #'self/dired-touch-toggle-sort "切换按名称/时间排序"))
             (new-btn (self/dired--header-button
                       (format " %s " (self/glyph "\uF067" "+"))
                       #'self/dired-touch-new-note "在当前目录新建笔记" t))
             (home-btn (self/dired--header-button
                        (format " %s " (self/glyph "\uF015" "首"))
                        #'self/flomo-home-buffer "返回闪念首屏"))
             (right (concat sort-btn " " new-btn " " home-btn))
             (rwidth (+ (string-width right) 2))
             (rendered (concat " " up " " title
                               (propertize " " 'display `(space :align-to (- right ,rwidth)))
                               right)))
        (setq self/dired--header-dir default-directory
              self/dired--header-dark dark
              self/dired--header-gui gui
              self/dired--header-cache rendered)
        rendered))))

;; ─── 行内视觉美化：语义图标 + Org 标题 + 右侧日期与「···」操作卡 ─────

(defvar-local self/dired--overlays nil
  "当前目录 buffer 由本模块创建的视觉美化 overlay 列表。")
(defvar-local self/dired--last-width nil
  "上次渲染目录美化时的窗口列宽，窗口变化时据此按需重绘。")

(defun self/dired--clear-overlays ()
  "清理当前 buffer 的旧目录美化 overlay。"
  (dolist (ov self/dired--overlays)
    (delete-overlay ov))
  (setq self/dired--overlays nil))

(defun self/dired--content-width (&optional win)
  "当前目录可用的文本区列宽（严格取实际 `window-body-width'，自动扣除边距/fringe/滚动条）。"
  (let* ((buf-win (or win (get-buffer-window (current-buffer))))
         (fallback (selected-window)))
    (cond
     ((and buf-win (window-live-p buf-win))
      (max 24 (window-body-width buf-win)))
     ((and fallback (window-live-p fallback) (not noninteractive))
      (max 24 (- (window-body-width fallback) 4)))
     (t 36))))

(defun self/dired--file-icon (file)
  "按 FILE 类型返回 (图标字符串 . 颜色键)。"
  (let ((ext (downcase (or (file-name-extension file) ""))))
    (cond
     ((file-directory-p file) (cons (self/glyph "\uF07B" "夹") :dir))
     ((equal ext "org") (cons (self/glyph "\uF15C" "记") :org))
     ((member ext '("md" "markdown")) (cons (self/glyph "\uF0F6" "文") :md))
     ((member ext '("epub" "pdf")) (cons (self/glyph "\uF02D" "书") :book))
     ((member ext '("png" "jpg" "jpeg" "webp" "svg" "gif"))
      (cons (self/glyph "\uF1C5" "图") :img))
     ((member ext '("el" "scm" "sh" "py" "rs" "json" "toml" "yaml" "yml"))
      (cons (self/glyph "\uF013" "码") :code))
     (t (cons (self/glyph "\uF15B" "件") :muted)))))

(defun self/dired--display-label (file max-w)
  "生成 FILE 的友好展示名：.org 笔记优先显示 #+title:，目录保留原名。"
  (let* ((base (file-name-nondirectory (directory-file-name file)))
         (ext (downcase (or (file-name-extension file) "")))
         (label (if (and (equal ext "org")
                         (not (file-directory-p file))
                         (fboundp 'self/flomo--note-title))
                    (self/flomo--note-title file)
                  base)))
    (truncate-string-to-width label (max 10 max-w) nil nil "…")))

(defun self/dired--action-button (file)
  "构造行尾「···」触屏文件操作按钮（只绑 mouse-1/mouse-2）。"
  (let ((map (make-sparse-keymap))
        (path file))
    (define-key map [mouse-1]
      (lambda () (interactive) (self/dired-touch-file-actions path)))
    (define-key map [mouse-2]
      (lambda () (interactive) (self/dired-touch-file-actions path)))
    (propertize (self/glyph "\uF141" "…")
                'face `(:foreground ,(self/dired--color :muted) :height 0.92)
                'mouse-face 'highlight
                'keymap map
                'help-echo "打开该项的文件操作菜单（重命名/移动/删除）"
                'pointer 'hand)))

(defun self/dired--decorate-row (file width)
  "为当前光标所在 Dired 文件行贴上图标、友好标题与右缘对齐的日期/操作钮。
收掉 Dired 行首 2 列缩进空格，让整个列表与窗口左右各 2 列页边距完全对称；
右侧日期与「···」锚定在窗口右缘，按实际屏宽自适应伸展，标题与日期间保底
留出 2 列呼吸空隙绝不黏连。"
  (let* ((bol (line-beginning-position))
         (name-start (point))
         (name-end (line-end-position))
         (dir-p (file-directory-p file))
         (icon-pair (self/dired--file-icon file))
         (meta (if dir-p "目录"
                 (if (fboundp 'self/flomo--note-date-label)
                     (self/flomo--note-date-label file)
                   "")))
         (more-btn (self/dired--action-button file))
         ;; 留出 1 列安全缓冲防止截断箭头：「···」稳落内容区最右缘，
         ;; 日期以 0.80 缩放占据约 4 列，固定在「···」左侧 2 列处对齐成直线。
         (more-col (max 18 (- width 2)))
         (meta-w (max 4 (ceiling (* (string-width meta) 0.85))))
         (date-col (max 12 (- more-col (+ meta-w 2))))
         (title-max (max 10 (- date-col 5)))
         (label (self/dired--display-label file title-max))
         (label-face (if dir-p
                         `(:foreground ,(self/dired--color :bar-fg) :weight semi-bold)
                       `(:foreground ,(self/dired--color :bar-fg))))
         (icon-str (propertize (concat (car icon-pair) "  ")
                               'face `(:foreground ,(self/dired--color (cdr icon-pair)))))
         (ov-name (make-overlay name-start name-end))
         (ov-tail (make-overlay name-end name-end)))
    ;; 折叠行首 2 列 Dired 缩进空格，使左右留白严格等于窗口对称页边距（各 2 列）
    (when (> name-start bol)
      (let ((ov-lead (make-overlay bol (min (+ bol 2) name-start))))
        (overlay-put ov-lead 'invisible t)
        (push ov-lead self/dired--overlays)))
    (overlay-put ov-name 'before-string icon-str)
    (overlay-put ov-name 'display (propertize label 'face label-face))
    (overlay-put ov-tail 'after-string
                 (concat
                  (propertize " " 'display `(space :align-to ,date-col))
                  (propertize meta
                              'face `(:foreground ,(self/dired--color :muted)
                                      :height 0.80))
                  (propertize " " 'display `(space :align-to ,more-col))
                  more-btn))
    (push ov-name self/dired--overlays)
    (push ov-tail self/dired--overlays)))

(defun self/dired--hide-first-header-line ()
  "顶栏已显示当前目录名，把 Dired 首行长路径转为柔和顶部留白。"
  (save-excursion
    (goto-char (point-min))
    (when (looking-at-p "^  /")
      (let ((ov (make-overlay (line-beginning-position) (line-end-position))))
        (overlay-put ov 'display (propertize " " 'face '(:height 0.40)))
        (push ov self/dired--overlays)))))

(defun self/dired-touch--decorate (&optional win)
  "为当前 Dired buffer 的所有可见条目刷新移动端美化 overlay。"
  (when (derived-mode-p 'dired-mode)
    (self/dired--clear-overlays)
    (self/dired--hide-first-header-line)
    (let ((width (self/dired--content-width win)))
      (setq self/dired--last-width width)
      (save-excursion
        (goto-char (point-min))
        (while (not (eobp))
          (let ((file (dired-get-filename nil t)))
            (when (and file (dired-move-to-filename))
              (self/dired--decorate-row file width)))
          (forward-line 1))))))

(defun self/dired-touch--sync-window (win)
  "为展示 Dired 的窗口 WIN 应用对称页边距并在宽度变化时立即重排。"
  (when (window-live-p win)
    (with-current-buffer (window-buffer win)
      (when (derived-mode-p 'dired-mode)
        (when (display-graphic-p)
          (set-window-fringes win 0 0)
          (set-window-margins win 2 2))
        (let ((width (self/dired--content-width win)))
          (unless (eql width self/dired--last-width)
            (self/dired-touch--decorate win)))))))

(defun self/dired-touch--refresh-for-window (&optional frame-or-win)
  "窗口显示或尺寸变化时同步重排目录列宽（不依赖可能被系统延后的 idle timer）。"
  (cond
   ((windowp frame-or-win)
    (self/dired-touch--sync-window frame-or-win))
   ((framep frame-or-win)
    (dolist (win (window-list frame-or-win 'no-minibuf))
      (self/dired-touch--sync-window win)))
   (t
    (dolist (win (window-list nil 'no-minibuf))
      (self/dired-touch--sync-window win)))))

;; ─── 单项触屏文件操作卡（点行尾「···」直达，无需再次选文件） ──────────

(defun self/dired--action-card-button (label action &optional danger-p)
  "在文件操作卡中渲染一颗饱满的触屏胶囊按钮。"
  (let* ((bg (if danger-p (self/dired--color :book) (self/dired--color :pill-bg)))
         (fg (if danger-p "#ffffff" (self/dired--color :bar-fg)))
         (map (make-sparse-keymap)))
    (define-key map [mouse-1] (lambda () (interactive) (funcall action)))
    (define-key map [mouse-2] (lambda () (interactive) (funcall action)))
    (define-key map (kbd "RET") (lambda () (interactive) (funcall action)))
    (insert "  "
            (propertize (format "   %s   " label)
                        'face `(:background ,bg :foreground ,fg
                                :weight semi-bold :height 0.96
                                :box (:line-width (8 . 5) :color ,bg))
                        'mouse-face 'highlight
                        'keymap map
                        'pointer 'hand)
            "\n\n")))

(defun self/dired-touch-file-actions (file)
  "弹出针对 FILE 的触屏操作卡：打开 / 重命名 / 移动 / 删除 / 取消。"
  (interactive (list (dired-get-filename nil t)))
  (when file
    (let* ((src-buf (current-buffer))
           (name (file-name-nondirectory (directory-file-name file)))
           (dir (file-name-directory (directory-file-name file)))
           (dir-p (file-directory-p file))
           (finish (lambda (fn)
                     (when (buffer-live-p (current-buffer))
                       (kill-buffer))
                     (when (buffer-live-p src-buf)
                       (switch-to-buffer src-buf))
                     (funcall fn))))
      (switch-to-buffer (get-buffer-create "*文件操作*"))
      (self/touch-confirm-mode)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "\n  "
                (propertize (format "%s  %s"
                                    (if dir-p (self/glyph "\uF07B" "夹")
                                      (self/glyph "\uF15C" "件"))
                                    name)
                            'face '(:weight bold :height 1.12))
                "\n\n")
        (self/dired--action-card-button
         "打开"
         (lambda () (funcall finish (lambda () (find-file file)))))
        (self/dired--action-card-button
         "重命名"
         (lambda ()
           (funcall finish
                    (lambda ()
                      (self/touch-show-keyboard)
                      (let ((new (read-string "新名称: " name)))
                        (unless (or (string-empty-p (string-trim new))
                                    (equal new name))
                          (rename-file file (expand-file-name new dir))
                          (dired-revert)))))))
        (self/dired--action-card-button
         "移动到其他目录"
         (lambda ()
           (funcall finish
                    (lambda ()
                      (let ((dest (read-directory-name "移动到: " dir nil t)))
                        (rename-file file (expand-file-name name dest))
                        (dired-revert))))))
        (self/dired--action-card-button
         (if dir-p "删除整个目录" "删除文件")
         (lambda ()
           (funcall finish
                    (lambda ()
                      (self/touch-confirm
                       (format "确认删除 %s ？" name)
                       (lambda ()
                         (if dir-p
                             (delete-directory file t)
                           (delete-file file))
                         (when (buffer-live-p src-buf)
                           (with-current-buffer src-buf
                             (dired-revert))))))))
         t)
        (self/dired--action-card-button
         "取消"
         (lambda () (funcall finish #'ignore)))
        (goto-char (point-min))))))

;; ─── 底栏快捷操作（与旧探针兼容，修掉异常字形 \uF304 → \uF040） ──────

(defun self/dired-touch-rename ()
  "重命名：点选文件 → 输入新名。"
  (interactive)
  (let* ((dir (dired-current-directory))
         (old (read-file-name "重命名（点选文件）: " dir nil t))
         (new (read-file-name "新名字: " dir nil nil
                              (file-name-nondirectory old))))
    (unless (equal old new)
      (rename-file old new)
      (dired-revert))))

(defun self/dired-touch-delete ()
  "删除：点选文件 → 确认面板 → 删除。"
  (interactive)
  (let* ((dir (dired-current-directory))
         (file (read-file-name "删除（点选文件）: " dir nil t)))
    (self/touch-confirm
     (format "删除 %s ？" (file-name-nondirectory (directory-file-name file)))
     (lambda ()
       (if (file-directory-p file)
           (delete-directory file t)
         (delete-file file))
       (dired-revert)))))

(defun self/dired--op-buttons ()
  "dired 文件操作钮串：改名/删除/建笔记/建目录。"
  (concat
   (self/mode-line--button (list "\uF040" "改" "重命名（点选文件）"
                                 #'self/dired-touch-rename)
                           1)
   (self/mode-line--button (list "\uF1F8" "删" "删除（点选文件）"
                                 #'self/dired-touch-delete)
                           1)
   (self/mode-line--button (list "\uF15B" "文" "新建笔记"
                                 #'self/dired-touch-new-note)
                           1)
   (self/mode-line--button (list "\uF07B" "夹" "新建目录"
                                 #'dired-create-directory)
                           1)))

;; ─── 进入 dired-mode 时的移动端全套装配 ──────────────────────────────

(defun self/dired-touch--setup ()
  "为当前 Dired buffer 装配移动端视觉、顶栏导航、防误触与底栏按钮。"
  (dired-hide-details-mode 1)
  (display-line-numbers-mode -1)
  (setq-local global-hl-line-mode nil)
  (when (fboundp 'hl-line-mode)
    (hl-line-mode -1))
  (let ((dt (make-display-table)))
    (set-display-table-slot dt 'truncation ?\s)
    (setq-local buffer-display-table dt))
  (setq-local mode-name "目录"
              truncate-lines t
              line-spacing 0.42
              cursor-type nil
              left-margin-width 2
              right-margin-width 2
              touch-screen-display-keyboard nil
              touch-screen-enable-hscroll nil
              header-line-format '(:eval (self/dired--header-line)))
  (let ((win (get-buffer-window (current-buffer))))
    (when (and win (display-graphic-p))
      (set-window-fringes win 0 0)
      (set-window-margins win 2 2)))
  (self/dired--style-header-line)
  (self/mode-line--add-local-buttons #'self/dired--op-buttons)
  (self/dired-touch--decorate))

(defun self/dired-touch--on-theme-change (&rest _)
  "主题切换后重绘全部移动端 Dired buffer 的图标与顶栏。"
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when (derived-mode-p 'dired-mode)
        (setq self/dired--header-cache nil)
        (self/dired-touch--decorate)))))

(add-hook 'dired-mode-hook #'self/dired-touch--setup)
(add-hook 'dired-after-readin-hook #'self/dired-touch--decorate)
(add-hook 'window-size-change-functions #'self/dired-touch--refresh-for-window)
(add-hook 'window-buffer-change-functions #'self/dired-touch--refresh-for-window)
(add-hook 'enable-theme-functions #'self/dired-touch--on-theme-change)

(provide 'self-dired-touch)
;;; self-dired-touch.el ends here
