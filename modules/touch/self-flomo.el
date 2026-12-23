;;; self-flomo.el --- Flomo 速记首屏：纯内建卡片流与扩展坞 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: portable
;; Requires: self-lib self-glyph self-touch self-org
;; Packages: 无
;;
;; 手机端没有常驻 server——每次打开应用都是一次冷启动。首屏直接落到本模块
;; 的纯文本速记页：不加载 dashboard / org / org-agenda / org-roam / vertico，
;; 打开即写闪念。输入区可直接键入，C-c C-c 或「发送闪念」把内容以纯文本
;; 追加进 `self:org-inbox-file'；下方卡片流与最近笔记同样只扫文本或读文件
;; 前 4KB，零 SQLite 开销。扩展坞上的双链 / 议程 / Markdown / EPUB /
;; 命令面板入口全部按需懒加载。
;;
;;; Code:

(defvar self:android-p)
(defvar self:org-directory)
(defvar self:org-roam-directory)
(defvar self:org-inbox-file)
(defvar self/touch-storage-root)

(declare-function self/glyph "self-glyph")
(declare-function self/touch-show-keyboard "self-touch")
(declare-function self/android-storage-granted-p "self-touch")
(declare-function self/android-request-storage-access "self-touch")
(declare-function self/new-note "self-org")
(declare-function self/inbox-open "self-org")
(declare-function self/clipboard-content "self-org")
(declare-function self/org-open-agenda "self-org")
(declare-function self/org--ensure-directories "self-org")
(declare-function self/org-relocate "self-lib")
(declare-function self/roam-find-or-browse "self-roam")
(declare-function self/mobile-command-palette "self-touch-completion")
(declare-function self/perf-report "self-misc")
(declare-function self/color-scheme-toggle "self-theme")

;; ─── 首屏模式与输入区 ────────────────────────────────────────────────

(defvar-local self/flomo--input-start nil
  "闪念输入区起始 marker（buffer-local）。")
(defvar-local self/flomo--input-end nil
  "闪念输入区结束 marker（buffer-local）。")

(define-derived-mode self/flomo-mode fundamental-mode "Flomo"
  "Flomo 速记首屏模式：顶栏、可编辑输入区、扩展坞与最近卡片流。"
  (setq-local truncate-lines nil)
  (setq-local buffer-read-only nil))

(define-key self/flomo-mode-map (kbd "C-c C-c") #'self/flomo-submit)

(defun self/flomo--button (label command help)
  "构造触屏按钮串：LABEL 显示文字，COMMAND 点按执行，HELP 提示。"
  (let ((map (make-sparse-keymap)))
    (define-key map [mouse-1] command)
    (define-key map [touchscreen-begin] command)
    (propertize (format "[ %s ]" label)
                'face 'bold
                'mouse-face 'highlight
                'help-echo help
                'keymap map)))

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

;; ─── 速记写入与读取（纯文本，不加载 org） ────────────────────────────

(defun self/flomo-append-memo (text)
  "把 TEXT 以纯文本追加到 `self:org-inbox-file'，不加载 org-mode。
首行作标题、其余行作正文，条目格式为
`* [YYYY-MM-DD Day HH:MM] 首行标题` 后接正文行。返回写入的标题。"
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

(defun self/flomo--recent-memos (&optional n)
  "读 `self:org-inbox-file' 末尾最近 N 条 `* ' 速记，倒序返回（默认 5）。
每条为 plist：:title 标题、:time 时间戳、:line 标题行号（1 起）。
纯文本扫描，不加载 org-mode。"
  (let ((limit (or n 5))
        (entries nil)
        (line 0))
    (when (file-exists-p self:org-inbox-file)
      (with-temp-buffer
        (insert-file-contents self:org-inbox-file)
        (goto-char (point-min))
        (while (not (eobp))
          (setq line (1+ line))
          (let ((text (buffer-substring-no-properties
                       (line-beginning-position) (line-end-position))))
            (when (string-match "^\\* \\(?:\\[\\([^]]+\\)\\] \\)?\\(.*\\)$" text)
              (push (list :title (or (match-string 2 text) "")
                          :time (match-string 1 text)
                          :line line)
                    entries)))
          (forward-line 1))))
    (let ((out nil)
          (i 0))
      (while (and entries (< i limit))
        (push (car entries) out)
        (setq entries (cdr entries)
              i (1+ i)))
      (nreverse out))))

(defun self/flomo--note-title (file)
  "笔记 FILE 的显示标题：优先 #+title:，否则首个非空正文行，最后回退文件名。
只读前 4KB，避免大文件开销。"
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

(defun self/flomo--recent-notes (&optional n)
  "最近修改的 N 篇 roam 笔记路径（默认 4），一次 stat 排序、零 SQLite。"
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
        (push (car (car entries)) out)
        (setq entries (cdr entries)
              i (1+ i)))
      (nreverse out))))

(defun self/flomo-open-memo (line)
  "打开收件箱并跳到 LINE 行（速记卡片点击动作）。"
  (self/org--ensure-directories)
  (find-file self:org-inbox-file)
  (goto-char (point-min))
  (forward-line (1- line)))

;; ─── 顶栏、输入区、扩展坞与卡片流渲染 ────────────────────────────────

(defun self/flomo--render-header ()
  "插入顶栏：日期问候与刷新 / 深浅色切换钮。"
  (insert (propertize (format "Flomo 速记 · %s · %s\n"
                              (format-time-string "%Y-%m-%d %a")
                              (self/flomo--greeting))
                      'face 'bold))
  (insert "  "
          (self/flomo--button "刷新" #'self/flomo-refresh "刷新卡片流")
          " "
          (self/flomo--button "深浅色" #'self/color-scheme-toggle "切换深浅色主题")
          "\n"))

;; Platform: android
(defun self/flomo--insert-permission-notice ()
  "Android 存储权限未授予时插入一键申请提示；其他平台静默。"
  (when (and self:android-p (not (self/android-storage-granted-p)))
    (insert "  "
            (propertize (self/glyph "\uF071" "!") 'face 'bold)
            " 未授予存储权限：")
    (insert (self/flomo--button
             "点我授权" #'self/android-request-storage-access
             "申请外部存储权限"))
    (insert "\n")))

(defun self/flomo--render-quick-actions ()
  "插入三颗速记大按钮：发送、剪贴板速存、新长笔记。"
  (insert "  "
          (self/flomo--button "发送闪念" #'self/flomo-submit
                              "把输入区内容追加到收件箱")
          " "
          (self/flomo--button "剪贴板速存" #'self/flomo-quick-clip
                              "剪贴板直接追加到收件箱")
          " "
          (self/flomo--button "新长笔记" #'self/new-note
                              "新建带时间戳的 .org 笔记")
          "\n"))

(defun self/flomo--render-dock ()
  "插入扩展坞：6 个懒加载入口分两行，外加笔记目录与性能自检。"
  (insert (propertize "── 扩展坞 ──\n" 'face 'shadow))
  (insert "  "
          (self/flomo--button "收件箱" #'self/inbox-open "打开收件箱")
          " "
          (self/flomo--button "双链" #'self/roam-find-or-browse "双链查找")
          " "
          (self/flomo--button "议程" #'self/org-open-agenda "今日议程")
          "\n  "
          (self/flomo--button "命令面板" #'self/mobile-command-palette
                              "触屏命令面板")
          " "
          (self/flomo--button "Markdown" #'self/flomo-open-markdown
                              "打开 Markdown")
          " "
          (self/flomo--button "EPUB" #'self/flomo-open-epub "打开 EPUB")
          "\n  "
          (self/flomo--button "笔记目录" #'self/org-relocate
                              "重定位 Org 根目录")
          " "
          (self/flomo--button "性能自检" #'self/perf-report "真机性能报告")
          "\n"))

(defun self/flomo--render-memos ()
  "插入最近 5 条速记卡片流，点按跳到收件箱对应条目。"
  (insert (propertize "── 最近速记 ──\n" 'face 'shadow))
  (let ((memos (self/flomo--recent-memos 5)))
    (if (null memos)
        (insert "  （暂无速记）\n")
      (dolist (memo memos)
        (let* ((target-line (plist-get memo :line))
               (time (or (plist-get memo :time) ""))
               (title (or (plist-get memo :title) ""))
               (label (truncate-string-to-width
                       (if (string-empty-p time)
                           title
                         (format "%s %s" time title))
                       34 nil nil "…")))
          (insert "  "
                  (self/flomo--button
                   label
                   (lambda () (interactive) (self/flomo-open-memo target-line))
                   "跳到收件箱对应条目")
                  "\n"))))))

(defun self/flomo--render-notes ()
  "插入最近 4 篇笔记卡片，点按打开对应 .org 文件。"
  (insert (propertize "── 最近笔记 ──\n" 'face 'shadow))
  (let ((notes (self/flomo--recent-notes 4)))
    (if (null notes)
        (insert "  （暂无笔记）\n")
      (dolist (file notes)
        (let ((label (truncate-string-to-width
                      (self/flomo--note-title file) 34 nil nil "…"))
              (path file))
          (insert "  "
                  (self/flomo--button
                   label
                   (lambda () (interactive) (find-file path))
                   "打开笔记（按需加载 org-mode）")
                  "\n"))))))

(defun self/flomo--render (&optional keep-input)
  "重建 Flomo 首屏；KEEP-INPUT 非 nil 时保留输入区草稿。"
  (let ((draft (and keep-input (self/flomo--input-text)))
        (inhibit-read-only t))
    (erase-buffer)
    (self/flomo--render-header)
    (self/flomo--insert-permission-notice)
    (insert "\n")
    (self/flomo--render-quick-actions)
    (insert (propertize "\n写一条闪念（C-c C-c 发送）：\n" 'face 'shadow))
    (let ((start (copy-marker (point) nil)))
      (insert "\n")
      (insert "────────────────────────────────\n")
      (setq self/flomo--input-start start
            self/flomo--input-end (copy-marker (1+ (marker-position start)) t)))
    (when (and draft (not (string-empty-p draft)))
      (save-excursion
        (goto-char self/flomo--input-start)
        (insert draft)))
    (self/flomo--render-dock)
    (self/flomo--render-memos)
    (self/flomo--render-notes)
    (goto-char (1- (marker-position self/flomo--input-end)))))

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
  "把剪贴板文本直接纯文本追加到收件箱（零 org 加载）。"
  (interactive)
  (let ((clip (self/clipboard-content)))
    (if (or (null clip) (string-empty-p (string-trim clip)))
        (message "剪贴板为空，未速存")
      (self/flomo-append-memo clip)
      (when (derived-mode-p 'self/flomo-mode)
        (self/flomo--render t))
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
