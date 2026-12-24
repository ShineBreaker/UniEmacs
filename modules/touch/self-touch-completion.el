;;; self-touch-completion.el --- 移动端触屏补全栈：按需启动 vertico/orderless/consult -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: portable
;; Requires: self-completion, self-touch
;; Packages: vertico, orderless, marginalia, consult
;;
;; Android 触屏专属的第三方补全栈：触屏没有物理键盘，候选列表要能滚动、
;; 要能点选、要点选后不弹系统键盘。vertico + orderless + marginalia +
;; consult 就是为此组合的；桌面 standard 档用 self-completion.el 的纯内建方案，
;; ide 档的同类第三方栈在 self-ide-completion.el。
;;
;; 冷启动优先：这些包一律延迟到首次打开 minibuffer 或触屏命令面板时才
;; require 并启用（`self/touch-completion--ensure'），启动期不碰 vertico /
;; orderless / marginalia / consult。命令面板 `self/mobile-command-palette'
;; 同时给触屏提供常用命令的大按钮入口与 M-x 出口。
;;
;; 平台差异用 `self:android-p' 在模块内部守卫（AGENTS.md §2）：只给禁用软
;; 键盘自动弹出打平台标记；补全栈随 portable 档在桌面冒烟里也可按需启用。
;;
;;; Code:

(defvar self:android-p)
(defvar self/color-scheme-current-mode)
(defvar touch-screen-display-keyboard)
(defvar touch-screen-enable-hscroll)

;; 第三方补全包在 ensure 时才加载，byte-compile 看不到定义，逐个声明。
(declare-function vertico-mode "vertico")
(declare-function vertico-mouse-mode "vertico")
(declare-function marginalia-mode "marginalia")
(declare-function consult-xref "consult")
(declare-function self/touch-show-keyboard "self-touch")
(declare-function self/glyph "self-glyph")

;; 包加载前先声明其 defcustom，避免 byte-compile 自由变量警告。
(defvar vertico-resize)

;; ─── 按需启动补全栈 ──────────────────────────────────────────────────

(defun self/touch-completion--ensure ()
  "按需启动触屏补全栈，一次性函数。
首次打开 minibuffer 或触屏命令面板时调用：require 并启用 vertico /
vertico-mouse / marginalia，切 completion-styles 为 orderless basic，
关闭原生 `*Completions*' 自动弹出以免与 vertico 叠窗，随后摘除自身。"
  (remove-hook 'minibuffer-setup-hook #'self/touch-completion--ensure)
  (setq completion-auto-help nil)
  (unless (featurep 'vertico)
    (require 'vertico)
    (setq vertico-resize t)
    (vertico-mode 1)
    (vertico-mouse-mode 1))
  (unless (featurep 'marginalia)
    (require 'marginalia)
    (marginalia-mode 1))
  (unless (featurep 'orderless)
    (require 'orderless))
  (setq completion-styles '(orderless basic)))

(add-hook 'minibuffer-setup-hook #'self/touch-completion--ensure -90)

;; consult 只在命令真正调用时注册自动加载与配置，启动期不 require。
(use-package consult
  :defer t
  :commands (consult-buffer consult-line consult-org-heading
             consult-imenu consult-ripgrep consult-xref)
  :config
  (setq xref-show-xrefs-function #'consult-xref
        xref-show-definitions-function #'consult-xref))

;; ─── Android 软键盘：minibuffer 输入时不自动弹出 ───────────────────

;; Platform: android
(when self:android-p
  ;; 候选 tap 解析出的命令不在 touch-screen-set-point-commands 内，
  ;; display-keyboard 为 nil 时键盘逻辑只服务于 set-point 类命令；
  ;; tap 输入区（mouse-set-point）仍照常唤键盘输入查询文本。
  (add-hook 'minibuffer-setup-hook
            (lambda () (setq-local touch-screen-display-keyboard nil))))

;; ─── 统一触屏命令面板（与 Flomo 同源卡片美学） ───────────────────────

(define-derived-mode self/mobile-palette-mode special-mode "命令面板"
  "触屏命令面板模式：现代双列卡片点按执行常用命令。"
  (display-line-numbers-mode -1)
  (setq-local global-hl-line-mode nil)
  (when (fboundp 'hl-line-mode)
    (hl-line-mode -1))
  (setq-local truncate-lines t
              line-spacing 0.32
              cursor-type nil
              left-margin-width 2
              right-margin-width 2
              touch-screen-display-keyboard nil
              touch-screen-enable-hscroll nil))

;; 触屏点击由 `touch-screen-translate-touch' 在抬手后合成为 mouse-1/mouse-2；
;; 不绑 `touchscreen-begin'，避免列表内滑动翻页时按下即误触。
(define-key self/mobile-palette-mode-map [mouse-1] #'widget-button-click)
(define-key self/mobile-palette-mode-map [mouse-2] #'widget-button-click)

(defconst self/mobile-palette--commands
  '(("\uF015" "首" "闪念首屏" self/flomo-home-buffer)
    ("\uF15C" "新" "新建笔记" self/new-note)
    ("\uF01C" "收" "打开收件箱" self/inbox-open)
    ("\uF0EA" "贴" "剪贴板速存" self/inbox-quick-capture)
    ("\uF07C" "开" "打开文件" self/touch-find-file)
    ("\uF002" "搜" "全文搜索" self/touch-search)
    ("\uF0C1" "链" "双链查找" self/roam-find-or-browse)
    ("\uF073" "程" "今日议程" self/org-open-agenda)
    ("\uF07B" "定" "重定位目录" self/org-relocate)
    ("\uF186" "色" "切换深浅色" self/color-scheme-toggle))
  "触屏命令面板常用命令：(NF图标 回退 标签 命令)。")

(defun self/mobile-palette--dark-p ()
  "当前是否为深色主题。"
  (or (eq (bound-and-true-p self/color-scheme-current-mode) 'dark)
      (eq (frame-parameter nil 'background-mode) 'dark)))

(defun self/mobile-palette--pill (label action accent-p)
  "构造触屏面板胶囊按钮（无 touchscreen-begin，保障滑动安全）。"
  (let* ((dark (self/mobile-palette--dark-p))
         (bg (cond (accent-p (if dark "#36a682" "#26735c"))
                   (dark "#171c31")
                   (t "#eee6d8")))
         (fg (cond (accent-p (if dark "#061812" "#ffffff"))
                   (dark "#f2f5ff")
                   (t "#1d1a16")))
         (map (make-sparse-keymap))
         (cmd (lambda () (interactive) (funcall action))))
    (define-key map [mouse-1] cmd)
    (define-key map [mouse-2] cmd)
    (define-key map (kbd "RET") cmd)
    (propertize label
                'face `(:background ,bg :foreground ,fg
                        :weight ,(if accent-p 'bold 'medium)
                        :height 0.94
                        :box (:line-width (8 . 5) :color ,bg))
                'mouse-face 'highlight
                'keymap map
                'pointer 'hand)))

(defun self/mobile-command-palette ()
  "打开触屏命令面板，并按需启动 vertico/orderless/marginalia 补全栈。"
  (interactive)
  (self/touch-completion--ensure)
  (let ((buf (get-buffer-create "*触屏命令面板*")))
    (with-current-buffer buf
      (self/mobile-palette-mode)
      (let ((inhibit-read-only t)
            (col 0))
        (erase-buffer)
        (insert "\n"
                (propertize (format "%s  触屏命令面板\n" (self/glyph "\uF120" "⌘"))
                            'face '(:weight bold :height 1.18))
                (propertize "点按即执行，或打开 M-x 搜索全部 Emacs 命令\n\n"
                            'face 'shadow))
        (insert (self/mobile-palette--pill
                 (format "   %s  M-x 全部命令   " (self/glyph "\uF002" "⌘"))
                 (lambda ()
                   (when (buffer-live-p (current-buffer))
                     (kill-buffer))
                   (self/touch-show-keyboard)
                   (call-interactively #'execute-extended-command))
                 t)
                "\n\n")
        (dolist (entry self/mobile-palette--commands)
          (let* ((icon (self/glyph (nth 0 entry) (nth 1 entry)))
                 (label (format " %s %s " icon (nth 2 entry)))
                 (command (nth 3 entry)))
            (when (= col 1)
              (insert (propertize " " 'display '(space :align-to 19))))
            (insert (self/mobile-palette--pill
                     label
                     (lambda ()
                       (when (buffer-live-p (current-buffer))
                         (kill-buffer))
                       (call-interactively command))
                     nil))
            (setq col (1+ col))
            (when (= col 2)
              (insert "\n\n")
              (setq col 0))))
        (when (= col 1) (insert "\n"))
        (goto-char (point-min))))
    (switch-to-buffer buf)
    (when (display-graphic-p)
      (set-window-fringes (selected-window) 0 0)
      (set-window-margins (selected-window) 2 2))
    buf))

(provide 'self-touch-completion)

;;; self-touch-completion.el ends here
