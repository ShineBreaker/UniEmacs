;;; minimal.el --- minimal 档：纯内建底座 -*- lexical-binding: t; -*-

;;; Commentary:
;; 四档中最轻的一档：只要 Emacs 内建功能，不声明任何第三方包，对标
;; nano 与未配置 nvim 的功能水平与可调试性。跑在任何能启动 Emacs 的
;; 地方，是冒烟测试与故障排查的基准。
;;
;; Profiles: minimal
;; Requires: self-lib self-package self-session self-keys self-debug
;;           self-completion self-editing
;;
;; 本档只有五个模块，全部纯内建实现：
;;   self-session    目录隔离、历史持久化、失焦保存、auto-revert
;;   self-keys       键位机制层（self/bind 声明器 + which-key / winner，
;;                   两者在 Emacs 30+ 均为内建 lisp/ 库，见该文件注释）
;;   self-debug      纯内建调试工具箱（C-c D）、启动报告与二分排障入口
;;   self-editing    缩进排版、软换行、脉冲反馈、行内求值、C-c e 内建变换
;;   self-completion 竖排带注释 minibuffer 补全、幽灵文本、isearch IDE 化
;;
;; 外观层（纯内建、零三方依赖、batch 下跳过保持秒开）：交互运行时使用
;; Emacs 28+ 内建的 Modus 主题（`C-c t T' 随时切深浅色）、平滑像素滚动、
;; 1px 柔和分屏线、紧凑扁平状态栏与 Maple 字体探测，让最小底座同样
;; 赏心悦目且如丝般顺滑。
;;
;; 依赖取向：本档刻意不含外部命令（LSP / 格式化器 / 终端 / VCS 全无），
;; 它要验证的是「配置自身的加载链与内建能力」，不是编程环境。

;;; Code:

;; minimal 档不得声明任何第三方包：保持空表。
(setq self:profile-packages '())

(self/package-ensure)

;; ─── 模块 require 序列（即本档的依赖契约，顺序不可随意调换）────────
;;
;; · self-session  最先：它建立 self:var-directory / self:etc-directory
;;   并据此设置 custom-file 与备份/自动保存落盘位置，其余模块都依赖这些。
;; · self-keys     机制层底座，必须早于任何用 self/bind 的模块。
;; · self-debug    调试工具箱，依赖 self-keys 的 self/bind。
;; · self-editing  依赖 self-keys（键位声明）与 self-lib 的路径常量。
;; · self-completion 无仓库内依赖，放最后即可。
;;
(self/require-all 'self-session 'self-keys 'self-debug 'self-editing 'self-completion)

;; ─── minimal 档纯内建外观与丝滑交互（仅交互启动加载，batch 零成本）──

(require 'subr-x)

(defvar self:font-family)
(defvar self:neomacs-p)
(defvar modus-operandi-tinted-palette-overrides)
(defvar modus-vivendi-tinted-palette-overrides)
(defvar display-line-numbers-type)
(defvar display-line-numbers-width-start)
(defvar window-divider-default-places)
(defvar window-divider-default-right-width)
(defvar window-divider-default-bottom-width)
(defvar pixel-scroll-precision-interpolate-page)
(defvar pixel-scroll-precision-use-momentum)
(declare-function self/bind "self-keys"
                  (key target description group &rest properties))
(declare-function pixel-scroll-precision-mode "pixel-scroll" (&optional arg))
(declare-function context-menu-mode "mouse" (&optional arg))

(defun self/minimal--style-mode-line (&rest _)
  "给 minimal 档的原生 mode-line 应用干净的扁平呼吸边距。"
  (let ((bg (face-background 'mode-line nil t))
        (bg-in (face-background 'mode-line-inactive nil t)))
    (when (stringp bg)
      (set-face-attribute 'mode-line nil
                          :box `(:line-width (2 . 4) :color ,bg)
                          :overline nil))
    (when (stringp bg-in)
      (set-face-attribute 'mode-line-inactive nil
                          :box `(:line-width (2 . 4) :color ,bg-in)
                          :overline nil))))

(defun self/minimal-toggle-theme ()
  "在 Emacs 内建的 Modus 深浅色主题间切换（零第三方包）。
交互命令：M-x self/minimal-toggle-theme，也绑在 C-c t T。"
  (interactive)
  (let ((next (if (eq (car custom-enabled-themes) 'modus-vivendi-tinted)
                  'modus-operandi-tinted
                'modus-vivendi-tinted)))
    (mapc #'disable-theme custom-enabled-themes)
    (load-theme next t)
    (self/minimal--style-mode-line)
    (message "minimal 主题已切换为 %s" next)))

(defun self/minimal--apply-frame (frame)
  "为 minimal 档图形帧配置字体、细条光标与柔和内边距。"
  (when (display-graphic-p frame)
    (with-selected-frame frame
      (set-frame-parameter nil 'cursor-type '(bar . 2))
      (set-frame-parameter nil 'internal-border-width 8)
      (let ((spec (font-spec :family self:font-family)))
        (when (find-font spec)
          (set-face-attribute 'default nil :font spec :height 110))))))

(defun self/minimal--mode-line-badges ()
  "返回 minimal 状态栏的窄化 / 宏录制 / 选区统计徽章。"
  (let (parts)
    (when defining-kbd-macro
      (push (propertize "● REC" 'face 'error) parts))
    (when (buffer-narrowed-p)
      (push (propertize "[窄化]" 'face 'warning) parts))
    (when (use-region-p)
      (let ((lines (count-lines (region-beginning) (region-end)))
            (chars (- (region-end) (region-beginning))))
        (push (propertize (format "选 %d行/%d字" lines chars) 'face 'shadow)
              parts)))
    (if parts
        (concat "  " (string-join (nreverse parts) " "))
      "")))

(defconst self/minimal--mode-line-format
  '(" "
    (:eval (if (buffer-modified-p)
               (propertize "● " 'face 'warning)
             (propertize "· " 'face 'shadow)))
    (:propertize "%b" face bold)
    (:eval (self/minimal--mode-line-badges))
    mode-line-format-right-align
    (:eval (if (stringp vc-mode)
               (propertize (concat (string-trim vc-mode) "  ")
                           'face 'font-lock-type-face)
             ""))
    (:propertize "%l:%c  " face shadow)
    (:propertize mode-name face font-lock-keyword-face)
    "  ")
  "minimal 档纯内建紧凑状态栏格式（仅交互模式启用）。")

(unless noninteractive
  (setq modus-operandi-tinted-palette-overrides
        '((fringe bg-main) (bg-line-number-inactive bg-main))
        modus-vivendi-tinted-palette-overrides
        '((fringe bg-main) (bg-line-number-inactive bg-main)))
  (when (or (display-graphic-p) (>= (display-color-cells) 256))
    (load-theme 'modus-vivendi-tinted t)
    (self/minimal--style-mode-line))
  (setq-default line-spacing 0.12)
  (add-hook 'after-make-frame-functions #'self/minimal--apply-frame)
  (self/minimal--apply-frame (selected-frame))

  ;; 紧凑扁平的纯内建状态栏：去 minor-mode 噪音，保留核心编辑状态。
  (setq-default mode-line-format self/minimal--mode-line-format)

  ;; 纯内建舒适体验：高亮行、编程相对行号、1px 柔和分屏线、平滑滚动、右键菜单。
  (global-hl-line-mode 1)
  (setq display-line-numbers-type 'relative
        display-line-numbers-width-start t)
  (add-hook 'prog-mode-hook #'display-line-numbers-mode)
  (setq window-divider-default-places t
        window-divider-default-right-width 1
        window-divider-default-bottom-width 1)
  (when (display-graphic-p)
    (window-divider-mode 1)
    (context-menu-mode 1))
  (unless self:neomacs-p
    (setq scroll-conservatively 101
          pixel-scroll-precision-interpolate-page t
          pixel-scroll-precision-use-momentum t)
    (pixel-scroll-precision-mode 1)))

(self/bind "C-c t T" #'self/minimal-toggle-theme "切换深浅色主题" "开关")
(self/bind "C-c t l" #'display-line-numbers-mode "行号" "开关")

(provide 'self-profile-minimal)
;;; minimal.el ends here
