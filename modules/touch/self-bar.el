;;; self-bar.el --- 官方 tool-bar：基础/笔记上下文按钮（Papirus 图标，Android 底部） -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: portable
;; Requires: self-glyph, self-ui-touch, self-touch, self-org, self-dashboard
;; Packages: 无
;;
;; 移植自移动端配置。官方 tool-bar 承载两套上下文按钮：基础表（新/家/
;; 开/存/剪贴板/搜索/主题/配置/速存）与 org 笔记表（撤/重/大纲/折叠）。
;; 按钮表数据驱动，`self/bar--build-map' 生成 keymap；org buffer 用
;; buffer-local `tool-bar-map' 切到笔记表，切换 buffer 自动跟随。
;;
;; 图标 = Papirus symbolic 矢量（data/icons/*.svg，GPL-3.0，`just
;; icons' 重建）：SVG 直渲任意缩放，加载时把 ColorScheme-Text 的 CSS
;; 色替换为当前主题色（深浅色各自 defcustom）；无 librsvg 的构建
;; 回退 72px 中灰 PNG。资产与按钮名的对照见 data/icons/README.md。
;; 主题切换时 advice 按新色重建基础 map 并刷新所有 org buffer 的局部 map。

;;; Code:

;; GNU Emacs 里 `tool-bar-position' 是 C 层 defvar；Neomacs 无此变量，
;; 但 setq 与 frame parameter 两条路径在 GNU 下都要走，故就近声明消音。
(defvar tool-bar-position)

(defcustom self/bar-icon-height 48
  "tool-bar 图标显示高度（像素）。SVG 矢量任意缩放；PNG 兜底资产为 2× 超采样。"
  :type 'integer
  :group 'self)

(defcustom self/bar-button-margin 6
  "tool-bar 按钮边距（触控 padding，像素）。"
  :type 'integer
  :group 'self)

(defcustom self/bar-icon-color-light "#3d3d3d"
  "浅色主题下的图标色（Papirus symbolic 重着色目标）。"
  :type 'string
  :group 'self)

(defcustom self/bar-icon-color-dark "#c8c8c8"
  "深色主题下的图标色（Papirus symbolic 重着色目标）。"
  :type 'string
  :group 'self)

(defvar self/color-scheme-current-mode)  ; 定义在 self-theme
(defvar image-load-path)  ; image.el，未加载时 void，需先声明避免启动崩
(declare-function self/color-scheme-apply-theme "self-theme")
(declare-function self/color-scheme-toggle "self-theme")

(defun self/bar--icon-color ()
  "当前主题对应的图标色（主题未定时按浅色）。"
  (if (eq self/color-scheme-current-mode 'dark)
      self/bar-icon-color-dark
    self/bar-icon-color-light))

(defun self/bar--image (key)
  "构造 KEY 按钮的图标图像：SVG 重着色直渲优先，PNG 兜底。"
  (self/icon-asset (symbol-name key) nil self/bar-icon-height
                     (self/bar--icon-color)))

(declare-function self/save-buffer-and-recentf "self-ui-touch")
(declare-function self/inbox-quick-capture "self-org")
(declare-function self/icon-asset "self-glyph")
(declare-function self/touch-toggle-modifier-bar "self-touch")
(declare-function self/touch-find-file "self-touch")
(declare-function self/touch-copy "self-touch")
(declare-function self/touch-cut "self-touch")
(declare-function self/touch-search "self-touch")
(declare-function self/touch-open-config "self-touch")
(declare-function self/dashboard-home "self-dashboard")
(declare-function self/new-note "self-org")
(declare-function self/inbox-open "self-org")
(declare-function self/touch-fold-dwim "self-touch")
(declare-function self/mode-line-navigate "self-ui-touch")

(defconst self/bar--base-buttons
  '((modbar "修" self/touch-toggle-modifier-bar "显示/隐藏修饰键栏")
    (new "新" self/new-note "新建笔记并直接开始写")
    (home "家" self/dashboard-home "回到笔记主页（仪表盘）")
    (open "开" self/touch-find-file "打开文件（默认共享存储根）")
    (save "存" self/save-buffer-and-recentf "保存并记录最近文件")
    (copy "复" self/touch-copy "复制选区/当前行")
    (paste "贴" yank "粘贴 (C-y)")
    (cut "剪" self/touch-cut "剪切选区/当前行")
    (search "搜" self/touch-search "搜索（rg 或当前缓冲区）")
    (theme "色" self/color-scheme-toggle "切换深浅色主题")
    (config "配" self/touch-open-config "打开配置文件夹（dired）")
    (quick "速" self/inbox-quick-capture "剪贴板一键速存到 inbox"))
  "基础工具栏按钮表：(图标键 标签 命令 帮助)。")

(defconst self/bar--note-buttons
  '((modbar "修" self/touch-toggle-modifier-bar "显示/隐藏修饰键栏")
    (new "新" self/new-note "新建笔记并直接开始写")
    (home "家" self/dashboard-home "回到笔记主页（仪表盘）")
    (save "存" self/save-buffer-and-recentf "保存并记录最近文件")
    (undo "撤" undo-only "撤销上一步")
    (redo "重" undo-redo "重做撤销的操作")
    (copy "复" self/touch-copy "复制选区/当前行")
    (paste "贴" yank "粘贴 (C-y)")
    (cut "剪" self/touch-cut "剪切选区/当前行")
    (search "搜" self/touch-search "搜索（rg 或当前缓冲区）")
    (outline "纲" self/mode-line-navigate "文档内导航（大纲/章节/搜索）")
    (fold "折" self/touch-fold-dwim "折叠/展开当前标题"))
  "org 笔记工具栏按钮表：(图标键 标签 命令 帮助)。")

(defun self/bar--build-map (buttons)
  "由 BUTTONS 表构造 tool-bar keymap，显示顺序 = 表序。"
  (let ((map (make-sparse-keymap)))
    (dolist (btn buttons)
      (define-key map (vector (car btn))
        `(menu-item ,(nth 1 btn) ,(nth 2 btn)
                    :help ,(nth 3 btn)
                    :image ,(self/bar--image (car btn)))))
    ;; keymap 按插入逆序渲染，反转一次使显示顺序 = 定义顺序（修=最左）
    (cons 'keymap (reverse (cdr map)))))

(defvar self/bar--installed-color nil
  "上次安装按钮时的图标色（色未变的重装直接跳过）。")

(defun self/bar--note-setup ()
  "org buffer 局部换用笔记工具栏（幂等）。"
  (setq-local tool-bar-map (self/bar--build-map self/bar--note-buttons))
  (when (fboundp 'tool-bar--flush-cache)
    (tool-bar--flush-cache))
  (force-mode-line-update t))

(defun self/bar--refresh-note-buffers ()
  "把当前主题的 org 笔记工具栏同步到已有 org buffer。"
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when (derived-mode-p 'org-mode)
        (setq-local tool-bar-map (self/bar--build-map self/bar--note-buttons))))))

(defun self/bar--install ()
  "安装底部 tool-bar 按钮（基础表 + 同步 org 局部笔记表）。"
  ;; 主题加载后 advice 会按新色重装一次；色相同则跳过（省一遍 SVG 读取）
  (let ((color (self/bar--icon-color)))
    (unless (equal color self/bar--installed-color)
      (setq self/bar--installed-color color)
      ;; 底部 tool-bar 须设 frame parameter（bug#64174），三处同设覆盖当前与后续 frame
      (setq tool-bar-position 'bottom)
      (set-frame-parameter nil 'tool-bar-position 'bottom)
      (add-to-list 'default-frame-alist '(tool-bar-position . bottom))

      ;; 按钮过小是 Android 已知缺陷（margins 不随密度缩放），边距作触控 padding 单独调
      (setq tool-bar-button-margin self/bar-button-margin)

      ;; image-load-path 须在 find-image 调用前就位，early-init 禁了 package.el 时 image 特性可能未加载
      (require 'image)
      (add-to-list 'image-load-path
                   (expand-file-name "data/icons" user-emacs-directory))

      (setq tool-bar-map (self/bar--build-map self/bar--base-buttons))
      (self/bar--refresh-note-buffers)
      (when (fboundp 'tool-bar--flush-cache)
        (tool-bar--flush-cache))
      (tool-bar-mode 1))))

;; Platform: android
(when self:android-p
  (self/bar--install)
  (add-hook 'org-mode-hook #'self/bar--note-setup)
  ;; 挂在被调方而不是调用方：套主题的入口不止一处（切换命令、D-Bus 回调、
  ;; 启动时的初始套用），逐个调用点包一层必漏。装法是整个重建 tool-bar 而
  ;; 非改图标的 fill 属性——SVG 图标的着色信息在文件字节里，重着色等于重写
  ;; 资源，`self/bar--install' 才能拿到新主题的那一份。
  ;; `:after'：不关心 apply-theme 的返回值，装完就算完。
  (advice-add 'self/color-scheme-apply-theme :after
              (lambda (&rest _)
                (when (display-graphic-p)
                  (self/bar--install)))))

(provide 'self-bar)
;;; self-bar.el ends here
