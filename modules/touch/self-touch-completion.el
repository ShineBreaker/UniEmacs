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
;; consult 就是为此组合的；桌面端（含 standard / ide）用 self-completion.el
;; 的纯内建方案即可。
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
(defvar touch-screen-display-keyboard)

;; 第三方补全包在 ensure 时才加载，byte-compile 看不到定义，逐个声明。
(declare-function vertico-mode "vertico")
(declare-function vertico-mouse-mode "vertico")
(declare-function marginalia-mode "marginalia")
(declare-function consult-xref "consult")
(declare-function self/touch-show-keyboard "self-touch")

;; 包加载前先声明其 defcustom，避免 byte-compile 自由变量警告。
(defvar vertico-resize)

;; ─── 按需启动补全栈 ──────────────────────────────────────────────────

(defun self/touch-completion--ensure ()
  "按需启动触屏补全栈，一次性函数。
首次打开 minibuffer 或触屏命令面板时调用：require 并启用 vertico /
vertico-mouse / marginalia，切 completion-styles 为 orderless basic，
随后把自己从 `minibuffer-setup-hook' 摘掉，避免每次 minibuffer 重跑。"
  (remove-hook 'minibuffer-setup-hook #'self/touch-completion--ensure)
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

;; ─── 统一触屏命令面板 ────────────────────────────────────────────────

(define-derived-mode self/mobile-palette-mode special-mode "命令面板"
  "触屏命令面板模式：点按按钮执行常用命令。")
;; 触屏点击由 `touch-screen-translate-touch' 在抬手后合成为 mouse-1/mouse-2；
;; 不绑 `touchscreen-begin'，避免列表内滑动翻页时按下即误触。
(define-key self/mobile-palette-mode-map [mouse-1] #'widget-button-click)
(define-key self/mobile-palette-mode-map [mouse-2] #'widget-button-click)

(defconst self/mobile-palette--commands
  '(("返回速记首屏" . self/flomo-home-buffer)
    ("新笔记" . self/new-note)
    ("收件箱" . self/inbox-open)
    ("剪贴板速存" . self/inbox-quick-capture)
    ("打开文件" . self/touch-find-file)
    ("搜索" . self/touch-search)
    ("双链查找" . self/roam-find-or-browse)
    ("今日议程" . self/org-open-agenda)
    ("重定位笔记目录" . self/org-relocate)
    ("切换深浅色" . self/color-scheme-toggle))
  "触屏命令面板常用命令：(标签 . 命令)。")

(defun self/mobile-command-palette ()
  "打开触屏命令面板，并按需启动 vertico/orderless/marginalia 补全栈。"
  (interactive)
  (self/touch-completion--ensure)
  (let ((buf (get-buffer-create "*触屏命令面板*")))
    (with-current-buffer buf
      (self/mobile-palette-mode)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (propertize "  触屏命令面板\n\n" 'face 'bold))
        (insert "  ")
        (widget-create 'item
                       :tag "[ M-x 全部命令 ]"
                       :action (lambda (&rest _)
                                 (when (buffer-live-p (current-buffer))
                                   (kill-buffer))
                                 (self/touch-show-keyboard)
                                 (call-interactively #'execute-extended-command))
                       :button-face 'bold
                       :mouse-face 'highlight
                       :button-prefix "" :button-suffix ""
                       :format "%[%t%]")
        (insert "\n\n")
        (dolist (entry self/mobile-palette--commands)
          (let ((command (cdr entry)))
            (widget-create 'item
                           :tag (concat "[ " (car entry) " ]")
                           :action (lambda (&rest _)
                                     (when (buffer-live-p (current-buffer))
                                       (kill-buffer))
                                     (call-interactively command))
                           :button-face 'bold
                           :mouse-face 'highlight
                           :button-prefix "" :button-suffix ""
                           :format "%[%t%]")
            (insert "\n")))
        (goto-char (point-min))))
    (switch-to-buffer buf)
    buf))

(provide 'self-touch-completion)

;;; self-touch-completion.el ends here
