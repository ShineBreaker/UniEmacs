;;; self-neomacs.el --- Neomacs GPU 前端专属适配 -*- lexical-binding: t; -*-

;;; Commentary:
;; Profiles: standard, ide
;; Requires: self-lib（`self:neomacs-p'）、self-keys（`self/bind'、`self/declare-binding-group'）
;;
;; Neomacs 与 GNU Emacs 共用同一套 Elisp 内核，但显示层是 Rust + wgpu 重写的。
;; 因此它多出一批 GNU 根本不存在的渲染能力：GPU 光标运动与装饰效果、窗口
;; 布局动画、buffer 切换过渡、滚动位置指示器、可调行距/字距、内置 WebKit。
;; 这些变量和函数只在 Neomacs 进程里存在，写进通用模块会让 GNU Emacs 加载
;; 时报未定义变量，所以集中在本文件、整个文件体用 `self:neomacs-p' 守卫：
;; GNU Emacs 下加载本模块等于空操作，不产生任何副作用。
;;
;; 取舍原则（与 AGENTS.md 性能硬约束一致）：
;; · 只启用「低干扰、可预期」的项：滚动指示器替代被关掉的滚动条；buffer
;;   切换用 0.12 秒 crossfade，短到不影响连按 C-x b 的节奏。
;; · 滚动动画用 Neomacs 原生的 `scroll-transition'（GPU 合成，默认 0.15s
;;   slide/ease-out-quad），开启让翻动更顺滑；GNU 的 pixel-scroll 插值在
;;   Neomacs 下关掉（见 self-theme.el），避免两套动画叠加发黏。
;; · 滚轮每格行数从上游默认 1 提到 3：翻长代码更跟手；修饰键组合保持原义。
;; · 窗口/child-frame 动画沿用上游默认（niri 同名 spring，stiffness 800、
;;   damping 1.0），不覆写——本机 niri 用的就是同一组曲线，两处观感一致。
;; · 光标平滑移动与尾迹（Neovide 风格）是 Neomacs 的默认行为，只把默认
;;   0.7 的尾迹收短到 0.4：Emacs 光标常在字符间跳跃，长尾会糊成一片。
;; · 另外启用两个轻量装饰效果：滚动进度线、主题切换过渡；它们都是 GPU
;;   合成、不涉及子进程，且各带一个 self: 开关可随时关掉。Neomacs 的
;;   `focus-mode' 是只保留光标所在段落、压暗前后内容的阅读模式（不是
;;   非活动窗弱化），上游默认关闭，本配置不接管，避免浏览 Org 时整屏
;;   随光标明暗跳变。
;; · 窗口/child-frame 动画一律保持上游默认（用户拍板）。
;;
;; 交互入口集中在 `C-c n'：滚动指示器开关、光标效果循环、WebKit 浏览、
;; 重新应用全部设置。GNU Emacs 下这些键位不注册。

;;; Code:

(declare-function self/bind
                  (key target description group &rest properties))
(declare-function self/declare-binding-group (key description))
(declare-function neomacs-set-scroll-indicators "neomacsterm.c" (enabled))
(declare-function neomacs-set-extra-spacing "neomacsterm.c"
                  (line-spacing letter-spacing))
(declare-function neomacs-scroll-indicator-mode "neo-win" (&optional arg))
(declare-function neomacs-webkit-open-url "neomacs-webkit" (url))
;; 随 neomacs-webkit 懒加载才定义，这里只写值，单独编译本文件时需声明。
(defvar neomacs-webkit-new-window-action)

;; 下面的可调项与命令都在 `self:neomacs-p' 守卫内，字节编译看不到它们
;; 的定义；编译期先声明同名变量与函数以消除警告，运行期不产生副作用。
(eval-when-compile
  (defvar self:neomacs-scroll-indicators)
  (defvar self:neomacs-buffer-transition)
  (defvar self:neomacs-cursor-effect)
  (defvar self:neomacs-cursor-trail-size)
  (defvar self:neomacs-scroll-progress)
  (defvar self:neomacs-theme-transition)
  (defvar self:neomacs-scroll-transition)
  (defvar self:neomacs-wheel-lines)
  (defvar self:neomacs-webkit-external-links)
  (declare-function self--neomacs-fix-key-translation "self-neomacs")
  (declare-function self--neomacs-indicators-wanted-p "self-neomacs")
  (declare-function self--neomacs-apply-scroll-indicators
                    "self-neomacs")
  (declare-function self--neomacs-apply-wheel "self-neomacs")
  (declare-function self--neomacs-apply-scroll-transition
                    "self-neomacs")
  (declare-function self--neomacs-apply-buffer-transition
                    "self-neomacs")
  (declare-function self--neomacs-apply-decorations "self-neomacs")
  (declare-function self--neomacs-apply-cursor-effect "self-neomacs")
  (declare-function self--neomacs-apply-after-frame "self-neomacs")
  (declare-function self/neomacs-apply "self-neomacs")
  (declare-function self/neomacs-toggle-scroll-indicators "self-neomacs")
  (declare-function self/neomacs-cycle-cursor-effect "self-neomacs")
  (declare-function self/neomacs-browse "self-neomacs")
)

;; Frontend: neomacs, gnu
(when self:neomacs-p

  ;; 渲染效果的可调项都定义在 neomacs-effects 里；缺这个文件（旧构建）时
  ;; 下面的 customize-set-variable 会指向未定义变量，故整体放在守卫内。
  (require 'neomacs-effects nil t)

  (defgroup self-neomacs nil
    "Neomacs 前端专属适配。"
    :group 'self)

  ;; ─── 可调项 ──────────────────────────────────────────────────────

  (defcustom self:neomacs-scroll-indicators t
    "是否显示 Neomacs 的滚动位置指示器。
Neomacs 在窗口边缘绘制一条滚动位置指示条，并给活动窗口加聚焦环；
它替代了本配置里被关掉的滚动条。单窗口时两者都不启用：上游 0.0.21
把 minibuffer 也计入窗口数，只拿指示条会给整个 frame 套一圈 2px 聚焦
环；真实分屏时才打开（见 `self--neomacs-indicators-wanted-p'）。"
    :type 'boolean
    :group 'self-neomacs)

  (defcustom self:neomacs-buffer-transition t
    "切换 buffer 时是否播放 Neomacs 过渡动画。
过渡由 GPU 渲染线程合成，0.12 秒 crossfade 对连续切换的节奏影响很小。"
    :type 'boolean
    :group 'self-neomacs)

  (defcustom self:neomacs-cursor-effect nil
    "光标装饰效果名，nil 表示关闭（默认）。
可用名来自 `neomacs-effect-names' 的 cursor 作用域（如 cursor-glow /
cursor-wake / cursor-comet），效果通过窗口参数逐窗口生效。"
    :type '(choice (const :tag "关闭" nil)
                   symbol)
    :group 'self-neomacs)

  (defcustom self:neomacs-cursor-trail-size 0.4
    "光标平滑移动的尾迹长度，0.0 到 1.0。上游默认 0.7。"
    :type 'number
    :group 'self-neomacs)

  (defcustom self:neomacs-scroll-progress t
    "是否启用 Neomacs 滚动进度线（窗口边缘 2px 高亮条）。
与 `self:neomacs-scroll-indicators' 的位置条并存，一个标位置、一个标
进度；真机若觉得重复，C-c n a 之外可用 M-x customize-group RET
self-neomacs 关掉它。"
    :type 'boolean
    :group 'self-neomacs)

  (defcustom self:neomacs-theme-transition t
    "切换深浅主题时是否播放 0.3 秒 GPU 过渡。
当前配置走 Darkman D-Bus 跟随与 C-c w t 手动切换，过渡消除硬闪。"
    :type 'boolean
    :group 'self-neomacs)

  (defcustom self:neomacs-scroll-transition t
    "滚动窗口时是否播放 Neomacs 原生的滚动过渡动画。
由 GPU 合成，沿用上游默认（0.15 秒 slide / ease-out-quad），让翻动更顺滑；
关掉则视口直接跳到新位置。与 GNU 的 pixel-scroll 插值互不叠加。"
    :type 'boolean
    :group 'self-neomacs)

  (defcustom self:neomacs-wheel-lines 3
    "鼠标滚轮每格滚动的行数。上游默认 1 行，翻长代码偏慢。"
    :type 'integer
    :group 'self-neomacs)

  (defcustom self:neomacs-webkit-external-links t
    "内置 WebKit 里点开新窗口的链接是否交系统浏览器。
对应 `neomacs-webkit-new-window-action' 设为 external；为 nil 时沿用
上游默认 new-buffer（在 WebKit buffer 内打开）。"
    :type 'boolean
    :group 'self-neomacs)

  (defconst self:neomacs-cursor-effect-choices
    '(nil cursor-glow cursor-wake cursor-comet cursor-trail-fade
      cursor-sparkle-burst)
    "`self/neomacs-cycle-cursor-effect' 依次轮换的效果名。")

  ;; ─── 应用函数 ────────────────────────────────────────────────────
  ;;
  ;; 这些设置都要送到渲染线程；daemon 启动时可能还没有 GUI host，C 函数
  ;; 会静默跳过。所以加载时应用一次，之后每创建一个 frame 再应用一次，
  ;; 由 `self--neomacs-apply-after-frame' 兜底。

  (defun self--neomacs-fix-key-translation ()
    "恢复 daemon frame 的按键翻译表（上游 bug eval-exec/neomacs#894）。
Neomacs 0.0.21 的 daemon 启动路径丢弃初始键盘状态，替换用的运行时状态
不带翻译表，导致 daemon 创建的 GUI frame 不套用 `local-function-key-map'：
Return/Tab/Backspace 以 <return>/<tab>/<backspace> 原始形式到达而非翻译
后的 RET/TAB/DEL——<backtab> 重映射也随之中断（Shift-Tab 直接表现为
S-<tab>，落到「is undefined」）。上游给出的权宜方案是把现有翻译表重新
赋给它自己，这个赋值动作会让输入读取器重新挂载翻译表。上游修复合入后
本函数可以删除。"
    (setq local-function-key-map local-function-key-map))

  (defun self--neomacs-indicators-wanted-p ()
    "当前布局是否需要渲染层绘制滚动指示器与聚焦环。
Neomacs 0.0.21 的 `render_scroll_indicators' 用 window_infos 的数量
判断多窗口，而 minibuffer 也会产生一条 window_info：只有一个编辑
窗口时它仍会给整个 frame 画 2px 聚焦环。这里改用不含 minibuffer
的 `window-list' 计数，单窗口不再出现四周的边框；真实分屏时仍按
上游设计用环标示当前窗口。"
    (and self:neomacs-scroll-indicators
         (> (length (window-list nil nil)) 1)))

  (defun self--neomacs-apply-scroll-indicators ()
    "按 `self:neomacs-scroll-indicators' 与当前窗口布局开关滚动指示器。
`neomacs-scroll-indicator-mode' 在 GUI 启动后才加载；未定义时直接调 C
子程序，效果相同（mode 变量稍后才与渲染状态对齐）。"
    (let ((enabled (self--neomacs-indicators-wanted-p)))
      (if (fboundp 'neomacs-scroll-indicator-mode)
          (neomacs-scroll-indicator-mode (if enabled 1 0))
        (neomacs-set-scroll-indicators enabled))))

  (defun self--neomacs-apply-wheel ()
    "把滚轮每格行数设为 `self:neomacs-wheel-lines'。
Neomacs 用自己的 GPU 合成滚动，GNU 的 pixel-scroll 插值不参与；
默认每格 1 行翻代码偏慢，提到 3 行更跟手。只改首项（普通竖滚），
保留 shift/meta/ctrl 等修饰键条目原义。"
    (setq mouse-wheel-scroll-amount
          (cons self:neomacs-wheel-lines
                (cdr mouse-wheel-scroll-amount)))
    ;; 当前会话若从旧配置切换过来，pixel-scroll 插值 mode 可能已在内存里
    ;; 开启；这里显式关掉，让 C-c n a 就地生效而不必重启 daemon。
    (when (bound-and-true-p pixel-scroll-precision-mode)
      (pixel-scroll-precision-mode -1)))

  (defun self--neomacs-apply-scroll-transition ()
    "按 `self:neomacs-scroll-transition' 开关 Neomacs 滚动过渡动画。
duration/effect/easing 沿用上游默认（0.15s / slide / ease-out-quad），
只切 enabled；defcustom 自带 :set 钩子会推给渲染线程。"
    (when (featurep 'neomacs-effects)
      (customize-set-variable 'neomacs-scroll-transition-enabled
                              self:neomacs-scroll-transition)))

  (defun self--neomacs-apply-buffer-transition ()
    "按 `self:neomacs-buffer-transition' 配置 buffer 切换过渡。"
    (when (featurep 'neomacs-effects)
      (customize-set-variable 'neomacs-buffer-transition-enabled
                              self:neomacs-buffer-transition)
      (customize-set-variable 'neomacs-buffer-transition-duration 0.12)
      (customize-set-variable 'neomacs-buffer-transition-effect 'crossfade)
      (customize-set-variable 'neomacs-buffer-transition-easing
                              'ease-out-quad)))

  (defun self--neomacs-apply-decorations ()
    "按可调项启用/关闭两个装饰效果（GPU 渲染，GNU 下无此文件）。
这些效果的 defcustom 自带 :set 钩子，`customize-set-variable' 会同步
推给渲染线程，不需要再手动调 neomacs--effect-set。
Neomacs 的 `focus-mode' 是段落聚焦而非非活动窗弱化，上游默认关闭，
本配置不接管。"
    (when (featurep 'neomacs-effects)
      ;; 效果值是 plist，只改 :enabled，保留上游的颜色/尺寸/时长默认值。
      (dolist (spec '((neomacs-effect-scroll-progress
                       self:neomacs-scroll-progress)
                      (neomacs-effect-theme-transition
                       self:neomacs-theme-transition)))
        (let* ((symbol (car spec))
               (enabled (symbol-value (cadr spec)))
               (current (symbol-value symbol))
               (updated (plist-put (copy-sequence current) :enabled enabled)))
          (customize-set-variable symbol updated)))))

  (defun self--neomacs-apply-cursor-effect (&optional _frame)
    "把光标效果写到每个窗口的 `neomacs-cursor-effect' 参数。
渲染层按窗口参数取效果 profile，全局 defcustom 管不到光标效果，
必须逐窗口设置；新窗口出现时由 `window-configuration-change-hook'
再次调用补齐。"
    (let ((profile (when self:neomacs-cursor-effect
                     (list self:neomacs-cursor-effect :enabled t))))
      (dolist (frame (frame-list))
        (dolist (window (window-list frame t))
          (set-window-parameter window 'neomacs-cursor-effect profile)))))

  (defun self/neomacs-apply ()
    "重新应用全部 Neomacs 适配设置。
交互命令：M-x self/neomacs-apply，也绑在 C-c n a。改过上面的 defcustom
后调用它即可生效，不必重启。"
    (interactive)
    (self--neomacs-fix-key-translation)
    (self--neomacs-apply-scroll-indicators)
    (self--neomacs-apply-wheel)
    (self--neomacs-apply-scroll-transition)
    (self--neomacs-apply-buffer-transition)
    (self--neomacs-apply-decorations)
    (self--neomacs-apply-cursor-effect)
    ;; after-make-frame / window-configuration-change 也会调到这里，
    ;; 那两条路径不该在 echo area 留痕。
    (when (called-interactively-p 'interactive)
      (message "Neomacs 适配设置已应用")))

  (defun self--neomacs-apply-after-frame (&optional _frame)
    "新 frame 创建后重新应用设置（渲染 host 此时才就绪）。"
    (self/neomacs-apply))

  ;; ─── 交互命令 ────────────────────────────────────────────────────

  (defun self/neomacs-toggle-scroll-indicators ()
    "开关 Neomacs 滚动位置指示器。
交互命令：M-x self/neomacs-toggle-scroll-indicators，也绑在 C-c n s。"
    (interactive)
    (setq self:neomacs-scroll-indicators
          (not self:neomacs-scroll-indicators))
    (self--neomacs-apply-scroll-indicators)
    (message "Neomacs 滚动指示器：%s"
             (cond ((not self:neomacs-scroll-indicators) "关")
                   ((self--neomacs-indicators-wanted-p) "开")
                   (t "开（分屏时显示）"))))

  (defun self/neomacs-cycle-cursor-effect ()
    "在精选光标效果间循环，nil 表示关闭。
交互命令：M-x self/neomacs-cycle-cursor-effect，也绑在 C-c n c。"
    (interactive)
    (let* ((choices self:neomacs-cursor-effect-choices)
           (next (or (cadr (memq self:neomacs-cursor-effect choices))
                     (car choices))))
      (setq self:neomacs-cursor-effect next)
      (self--neomacs-apply-cursor-effect)
      (message "Neomacs 光标效果：%s" (or next "关闭"))))

  (defun self/neomacs-browse (url)
    "用 Neomacs 内置 WebKit 浏览器打开 URL。
交互命令：M-x self/neomacs-browse，也绑在 C-c n b。"
    (interactive "sURL: ")
    (unless (require 'neomacs-webkit nil t)
      (user-error "当前 Neomacs 构建未包含 WebKit 支持"))
    ;; 这个 defcustom 随 neomacs-webkit 懒加载才存在，无法在 apply 里设。
    (setq neomacs-webkit-new-window-action
          (if self:neomacs-webkit-external-links 'external 'new-buffer))
    (neomacs-webkit-open-url url))

  ;; ─── 装配 ────────────────────────────────────────────────────────

  ;; 光标尾迹只在自定义项变化时推给渲染器，加载时先对齐一次。
  (when (featurep 'neomacs-effects)
    (customize-set-variable 'neomacs-cursor-motion-trail-size
                            self:neomacs-cursor-trail-size))

  (self/neomacs-apply)
  (add-hook 'after-make-frame-functions #'self--neomacs-apply-after-frame)
  (add-hook 'window-configuration-change-hook
            #'self--neomacs-apply-cursor-effect)
  (add-hook 'window-configuration-change-hook
            #'self--neomacs-apply-scroll-indicators)

  (self/declare-binding-group "C-c n" "Neomacs 前端")
  (self/bind "C-c n s" #'self/neomacs-toggle-scroll-indicators
             "滚动指示器开关" "Neomacs 前端")
  (self/bind "C-c n c" #'self/neomacs-cycle-cursor-effect
             "循环光标效果" "Neomacs 前端")
  (self/bind "C-c n b" #'self/neomacs-browse
             "WebKit 浏览器" "Neomacs 前端")
  (self/bind "C-c n a" #'self/neomacs-apply
             "重新应用设置" "Neomacs 前端"))

(provide 'self-neomacs)
;;; self-neomacs.el ends here
