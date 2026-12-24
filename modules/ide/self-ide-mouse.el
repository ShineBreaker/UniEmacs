;;; self-ide-mouse.el --- ide 档鼠标交互层：Ctrl 点击/悬停/横滚/gutter/标签/右键 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: ide
;; Requires: self-keys（`self/bind'）、self-tabline（标签关闭与切换）、
;;           self-ide-panel（双击标签恢复面板快照）、self-ide-keys（键位动态查询）
;; Packages: 无新包（dape/eglot/consult/eldoc-box/treemacs 均已在 ide 清单内，经懒加载入口调用）
;;
;; ide 档的鼠标行为对齐 IDEA 的日常操作：点项目树、点标签、滚轮、
;; 行号槽断点/折叠、悬停文档与代码右键菜单。
;; 依赖的既有设施（写在这里是为了不再重复实现，也便于读者自助查证）：
;;
;;   · Ctrl+点击跳定义：有 `global-xref-mouse-mode' 的 Emacs 由 self-prog
;;     打开它；本文件再把 C-<mouse-1> 声明进帮助表，并让
;;     C-<drag-mouse-1> 只落光标、C-M-<mouse-1> 跳引用；
;;   · 鼠标侧键前进/后退：<mouse-8>/<mouse-9>→xref-go-back/forward
;;     （self-prog）；
;;   · Alt+点击加多光标：M-<down-mouse-1>（self-editing-ext），
;;     M-S-<down-mouse-1> 同命令仅作兼容保留；
;;   · Tab 点击切换/中键关闭（self-tabline）；本文件补右键菜单与
;;     Shift+滚轮切标签；
;;   · 右键菜单本地化与「查找与替换/窗口」子菜单（self-help-zh）、
;;     context-menu-mode 开启与 pixel-scroll 平滑滚动（self-theme）。
;;
;; 本模块补上剩下的缝隙：
;;
;;   · 把 Ctrl+点击 / Ctrl+滚轮缩放再声明进 `self:binding-spec'——
;;     行为不变（同键同命令），但帮助页速查表只认这张表，不登记等于
;;     功能不可发现；
;;   · 鼠标静止 0.7s 在 prog-mode 上触发 eldoc-box 文档浮窗；空闲定时器
;;     只在非输入阶段检查鼠标像素位置，打字与滚动时不跑 I/O；
;;   · Shift+滚轮横滚交给内建 mwheel-scroll，键位仍登记进帮助表；
;;     触摸板 tilt 同走横滚；
;;   · 窗口边框/分隔线拖拽调窗（vertical-border / right-divider /
;;     bottom-divider）；
;;   · gutter 单击切换断点，Shift+点击或双击切换 hideshow 折叠；
;;     prog-mode 统一启用 `hs-minor-mode'；
;;   · prog buffer 右键菜单顶部追加「代码」子菜单（跳转/重构/折叠/断点/
;;     定位文件树），:keys 从 IDEA 键图动态读取。
;;
;; 右键菜单的追加走 `context-menu-functions'：负 depth 让本函数在默认
;; 菜单项（撤销/剪贴板族）之前运行，条目落在菜单顶部，对齐 IDE 里
;; 「跳转与操作在上」的排布。

;;; Code:

(require 'seq)
(require 'subr-x)
(require 'hideshow)

(declare-function self/bind "self-keys"
                  (key target description group &rest properties))
(declare-function dape-breakpoint-toggle "dape" nil)
(declare-function xref-find-references-at-mouse "xref" (event))
(declare-function apheleia-format-buffer "apheleia" (&optional formatter))
(declare-function consult-imenu "consult")
(declare-function self/rename-dwim "self-editing")
(declare-function self/flymake-list-errors-dwim "self-prog")
(declare-function self/ide-panel-reveal "self-ide-panel")
(declare-function self/ide-intention "self-ide-keys")
(declare-function self/ide-tool-problems "self-ide-keys")
(declare-function self/ide-toggle-breakpoint "self-ide-keys" ())
(declare-function self/ide-select-in-project "self-ide-keys")
(declare-function self/tabs-close-buffer "self-tabline" (&optional window buffer))
(declare-function self/tabs-next "self-tabline" (&optional arg))
(declare-function self/tabs-previous "self-tabline" (&optional arg))
(declare-function eldoc-print-current-symbol-info "eldoc" (&optional interactive))
(declare-function mouse-drag-line "mouse" (start-event line))
(declare-function mouse-drag-vertical-line "mouse" (start-event))
(declare-function mouse-drag-mode-line "mouse" (start-event))
(declare-function mwheel-scroll "mwheel" (event &optional arg))
(declare-function hs-minor-mode "hideshow" (&optional arg))
(declare-function hs-toggle-hiding "hideshow" (&optional e))
(declare-function tab-line-hscroll-left "tab-line" (&optional arg event))
(declare-function tab-line-hscroll-right "tab-line" (&optional arg event))

(defvar self:ide-keymap-rebinds)
(defvar self:ide-keymap-binds)
(defvar tab-line-tab-map)
(defvar tab-line-tabs-function)
(defvar mouse-wheel-scroll-amount-horizontal)
(defvar mouse-wheel-progressive-speed)

;; eglot 的受管状态存在 buffer-local 私有变量里；bound-and-true-p 判读
;; 不触发 eglot 加载（菜单渲染路径禁止拉起整个 LSP 栈）。
(defvar eglot--managed-mode)

;; ─── Ctrl+点击：登记 + 拖拽防误触 ─────────────────────────────────
;;
;; xref-mouse-mode 已经把 C-<mouse-1> 绑到定义跳转；这里按「同键同命令」
;; 再声明一遍换取帮助页条目，并把拖拽释放绑成「只落光标」。Ctrl+Meta+点击
;; 跳引用是 Emacs 32 内建命令；Ctrl+滚轮缩放是内建（mouse-wheel-text-scale），
;; 同样只登记不改行为。

(self/bind "C-<mouse-1>" #'xref-find-definitions-at-mouse
           "Ctrl+点击跳定义" "鼠标")
(self/bind "C-<drag-mouse-1>" #'mouse-set-point
           "Ctrl+拖拽只移光标" "鼠标")
(self/bind "C-M-<mouse-1>" #'xref-find-references-at-mouse
           "Ctrl+Meta+点击跳引用" "鼠标")
(self/bind "C-M-<down-mouse-1>" #'ignore
           "Ctrl+Meta+拖拽防误触" "鼠标")
(self/bind "C-<wheel-up>" #'mouse-wheel-text-scale
           "Ctrl+滚轮放大字号" "鼠标")
(self/bind "C-<wheel-down>" #'mouse-wheel-text-scale
           "Ctrl+滚轮缩小字号" "鼠标")

;; ─── 悬停文档：鼠标静止后触发 eldoc-box ───────────────────────────
;;
;; 空闲定时器每 0.7s 只在 Emacs 空闲时检查鼠标像素位置；位置未变且落在
;; prog-mode 窗口才触发文档浮窗，打字、滚动、拖拽会重置空闲时间，热路径
;; 不发起任何 I/O。每个位置只显示一次，鼠标移动后重新武装。
(defvar self:ide--hover-last nil
  "上一次检查到的鼠标位置 (FRAME PX PY)。")
(defvar self:ide--hover-shown nil
  "已显示过文档浮窗的鼠标位置，避免同一位置反复弹窗。")

(defun self/ide--hover-posn-at-pixels (px py frame)
  "在 FRAME 上找像素坐标 PX/PY 所属窗口的 posn；不在窗口内返回 nil。"
  (let (hit)
    (dolist (win (window-list frame 'no-minibuf))
      (let ((edges (window-pixel-edges win)))
        (when (and (not hit)
                   (<= (nth 0 edges) px) (< px (nth 2 edges))
                   (<= (nth 1 edges) py) (< py (nth 3 edges)))
          (setq hit (posn-at-x-y (- px (nth 0 edges))
                                 (- py (nth 1 edges))
                                 win t)))))
    hit))

(defun self/ide--hover-show (win point)
  "在 WIN 的 POINT 位置触发 ElDoc 文档浮窗。"
  (save-selected-window
    (select-window win)
    (with-current-buffer (window-buffer win)
      (save-excursion
        (goto-char point)
        (when (require 'eldoc-box nil t)
          (require 'eldoc)
          (eldoc-print-current-symbol-info t))))))

;; Platform: gui
(defun self/ide--hover-tick ()
  "空闲定时器体：鼠标在 prog-mode 窗口静止时显示当前符号文档。"
  (let* ((pixel-pos (mouse-pixel-position))
         (frame (car pixel-pos))
         (px (cadr pixel-pos))
         (py (cddr pixel-pos)))
    (if (not (and (frame-live-p frame)
                  (display-graphic-p frame)
                  (numberp px)
                  (numberp py)))
        (setq self:ide--hover-last nil
              self:ide--hover-shown nil)
      (let ((here (list frame px py)))
        (unless (equal here self:ide--hover-last)
          (setq self:ide--hover-last here
                self:ide--hover-shown nil))
        (unless (equal here self:ide--hover-shown)
          (let* ((posn (self/ide--hover-posn-at-pixels px py frame))
                 (win (and posn (posn-window posn)))
                 (pt (and posn (posn-point posn))))
            (when (and (window-live-p win)
                       (numberp pt)
                       (not (window-minibuffer-p win))
                       (with-current-buffer (window-buffer win)
                         (derived-mode-p 'prog-mode)))
              (setq self:ide--hover-shown here)
              (self/ide--hover-show win pt))))))))

(defvar self:ide--hover-timer
  (unless noninteractive
    (when (or (display-graphic-p) (daemonp))
      (run-with-idle-timer 0.7 t #'self/ide--hover-tick)))
  "鼠标静止 0.7s 触发文档浮窗的空闲定时器（仅图形界面与 daemon 启用）。")

;; ─── Shift+滚轮 / 触摸板 tilt：横向滚动 ────────────────────────────
;;
;; Shift+滚轮交给内建 `mwheel-scroll'（默认 mouse-wheel-scroll-amount 已把
;; shift 映射到 hscroll），随 pixel-scroll 平滑插值与 progressive speed；
;; 这里只调步长并维持帮助表登记，不改变键位与命令。旧版自写 scroll-right
;; 硬编码 8 列会绕开这些机制，已移除。
(setq mouse-wheel-tilt-scroll t
      mouse-wheel-progressive-speed t
      mouse-wheel-scroll-amount-horizontal 4)

(self/bind "S-<wheel-up>" #'mwheel-scroll "横滚向左" "鼠标")
(self/bind "S-<wheel-down>" #'mwheel-scroll "横滚向右" "鼠标")
(self/bind "S-<wheel-left>" #'mwheel-scroll "横滚向左" "鼠标")
(self/bind "S-<wheel-right>" #'mwheel-scroll "横滚向右" "鼠标")

;; ─── 窗口分隔线拖拽调窗 ────────────────────────────────────────────
(defun self/ide-drag-vertical-border (event)
  "拖动垂直边框分隔线调整左右窗口宽度。"
  (interactive "e")
  (mouse-drag-line event 'vertical))

(self/bind "<vertical-border> <down-mouse-1>" #'self/ide-drag-vertical-border
           "拖拽调整左右窗宽" "鼠标")
(self/bind "<right-divider> <down-mouse-1>" #'mouse-drag-vertical-line
           "拖拽右侧分隔缝调窗宽" "鼠标")
(self/bind "<bottom-divider> <down-mouse-1>" #'mouse-drag-mode-line
           "拖拽底部分隔缝调窗高" "鼠标")

;; ─── 标签栏增强：右键菜单 + Shift 滚轮切标签 ────────────────────────

(defun self/ide--event-tab-buffer (event)
  "取 EVENT 在标签栏点击位置对应的 buffer；取不到退回落点窗口的 buffer。"
  (let* ((posn (event-start event))
         (spot (posn-string posn))
         (tab-buf (and (consp spot)
                       (stringp (car spot))
                       (get-text-property (cdr spot) 'tab (car spot)))))
    (if (bufferp tab-buf)
        tab-buf
      (let ((win (posn-window posn)))
        (and (window-live-p win) (window-buffer win))))))

(defun self/ide--tab-buffer-list (event)
  "按 `tab-line-tabs-function' 取 EVENT 所在窗口的标签 buffer 列表。"
  (let ((win (posn-window (event-start event))))
    (if (window-live-p win)
        (save-selected-window
          (select-window win)
          (funcall tab-line-tabs-function))
      (funcall tab-line-tabs-function))))

(defun self/ide--tab-close (win buffer)
  "经 `self/tabs-close-buffer' 关闭 WIN 的 BUFFER 标签（保留缓冲区）。"
  (when (and (window-live-p win) (buffer-live-p buffer))
    (self/tabs-close-buffer win buffer)))

(defun self/ide--tab-context-menu (event)
  "在标签上右键弹出 IDEA/VSCode 风格标签管理菜单。"
  (interactive "e")
  (let* ((win (posn-window (event-start event)))
         (clicked (self/ide--event-tab-buffer event))
         (buffers (self/ide--tab-buffer-list event))
         (pos (seq-position buffers clicked)))
    (when (and (window-live-p win) clicked buffers)
      (popup-menu
       (let ((map (make-sparse-keymap "标签")))
         (define-key-after map [close-current]
           `(menu-item "关闭当前标签"
                       ,(lambda ()
                          (interactive)
                          (self/ide--tab-close win clicked))
                       :help "关闭当前标签（保留缓冲区）"))
         (define-key-after map [close-others]
           `(menu-item "关闭其他标签"
                       ,(lambda ()
                          (interactive)
                          (dolist (buf buffers)
                            (unless (eq buf clicked)
                              (self/ide--tab-close win buf))))
                       :help "关闭除当前标签外的全部标签"))
         (define-key-after map [close-right]
           `(menu-item "关闭右侧标签"
                       ,(lambda ()
                          (interactive)
                          (when pos
                            (dolist (buf (nthcdr (1+ pos) buffers))
                              (self/ide--tab-close win buf))))
                       :enable ,pos
                       :help "关闭当前标签右侧的全部标签"))
         (define-key-after map [close-all]
           `(menu-item "全部关闭"
                       ,(lambda ()
                          (interactive)
                          (dolist (buf buffers)
                            (self/ide--tab-close win buf)))
                       :help "关闭全部标签（保留缓冲区）"))
         map)
       event))))

(defun self/ide--install-tab-line-extras ()
  "给 tab-line-tab-map 补充右键标签菜单与 Shift+滚轮切标签。
同时登记带 `<tab-line>' 前缀的实际事件键与无前缀键，覆盖 Emacs 32
标签栏事件的两种派发形态；无修饰滚轮仍走内建横向滚动。"
  (dolist (key '([tab-line down-mouse-3] [down-mouse-3]))
    (define-key tab-line-tab-map key #'self/ide--tab-context-menu))
  (dolist (key '([tab-line S-wheel-up] [S-wheel-up]))
    (define-key tab-line-tab-map key #'self/tabs-previous))
  (dolist (key '([tab-line S-wheel-down] [S-wheel-down]))
    (define-key tab-line-tab-map key #'self/tabs-next))
  (dolist (pair '(([tab-line wheel-up] . tab-line-hscroll-left)
                  ([wheel-up] . tab-line-hscroll-left)
                  ([tab-line wheel-down] . tab-line-hscroll-right)
                  ([wheel-down] . tab-line-hscroll-right)
                  ([tab-line wheel-left] . tab-line-hscroll-left)
                  ([wheel-left] . tab-line-hscroll-left)
                  ([tab-line wheel-right] . tab-line-hscroll-right)
                  ([wheel-right] . tab-line-hscroll-right)))
    (define-key tab-line-tab-map (car pair) (cdr pair))))

(with-eval-after-load 'tab-line
  (self/ide--install-tab-line-extras))

;; ─── gutter 点击断点与代码折叠 ─────────────────────────────────────
;;
;; IDEA 里点行号槽切换断点/折叠。Emacs 的行号数字**不是**独立鼠标区：点它
;; 派发普通 mouse-1（posn-area 为 nil），left-fringe/left-margin 事件则
;; 直接带区域名。故先判 `posn-area'，再按首列像素分流：正文首列以左即
;; gutter。prog buffer 接管 [mouse-1]/[S-mouse-1]/[double-mouse-1]，非
;; gutter 回退原有绑定或 mouse-set-point。全局只保留 <left-fringe> <mouse-1>；
;; 撤掉 <left-margin> <mouse-1> 把 margin 点击让给 Flymake 诊断指示器。
;; 断点只对 prog-mode 派生 buffer 有意义；dape 懒加载，首次点击现 require。

(defvar-local self/ide--original-mouse-1 nil
  "prog buffer 接管 [mouse-1] 前的原有本地绑定；非 gutter 点击时回退使用。")

(defun self/ide-toggle-breakpoint-at-mouse (event)
  "在点击行（或直接调用时的当前行）切换 DAP 断点。
点行号槽或左 fringe 切换断点；非 prog-mode buffer 只提示不动作。
交互命令：点击行号区或左 fringe 触发，也可 M-x 在当前行切换。"
  (interactive "e")
  ;; event 经鼠标触发时带落点位置;经 M-x/键盘触发时 posn-window 不是
  ;; window 对象，退回选中窗口，posn-point 则给出当前 point。
  (let* ((posn (event-start event))
         (posn-win (posn-window posn))
         (win (if (windowp posn-win) posn-win (selected-window))))
    (with-current-buffer (window-buffer win)
      (if (not (derived-mode-p 'prog-mode))
          (message "断点仅在代码缓冲可用")
        ;; posn-point 是点击处的 buffer 位置;save-excursion 保证切换
        ;; 断点不把用户光标拽走。dape 无 autoload cookie，fboundp 守卫
        ;; 会永远停在「未加载」，这里首次点击现 require 再切换。
        (save-excursion
          (when (posn-point posn)
            (goto-char (posn-point posn)))
          (if (require 'dape nil t)
              (dape-breakpoint-toggle)
            (message "dape 未安装，无法切换断点")))))))

(self/bind "<left-fringe> <mouse-1>" #'self/ide-toggle-breakpoint-at-mouse
           "点击 fringe 切换断点" "鼠标")

(defun self/ide--gutter-click-p (posn)
  "POSN 落点是否在 gutter 区（fringe+行号，正文首列以左）。
先看 `posn-area' 是否为 left-fringe/left-margin；普通 mouse-1（区域为
nil）再比较落点像素 x 与行首文本列。落点不在窗口或无 buffer 位置返回 nil。"
  (let ((area (posn-area posn))
        (win (posn-window posn))
        (pt (posn-point posn)))
    (cond
     ((memq area '(left-fringe left-margin)) t)
     ((and (windowp win) (number-or-marker-p pt))
      (with-current-buffer (window-buffer win)
        (let ((line-pos (posn-at-point
                         (save-excursion
                           (goto-char pt)
                           (line-beginning-position))
                         win)))
          (and line-pos
               (< (car (posn-x-y posn))
                  (car (posn-x-y line-pos)))))))
     (t nil))))

(defun self/ide-toggle-fold-at-mouse (event)
  "在点击行切换代码折叠（IDEA 行号槽 Shift+点击 / 双击）。
非 prog-mode buffer 只提示不动作。交互命令：gutter Shift+点击或双击。"
  (interactive "e")
  (let* ((posn (event-start event))
         (win (posn-window posn))
         (pt (posn-point posn)))
    (with-current-buffer (if (windowp win) (window-buffer win) (current-buffer))
      (if (not (derived-mode-p 'prog-mode))
          (message "折叠仅在代码缓冲可用")
        (save-excursion
          (when (number-or-marker-p pt) (goto-char pt))
          (hs-toggle-hiding))))))

(defun self/ide--gutter-fallback (event)
  "非 gutter 点击回退：优先调用接管前保存的本地 [mouse-1] 命令，否则落光标。"
  (if (and (commandp self/ide--original-mouse-1)
           (not (eq self/ide--original-mouse-1 #'self/ide-gutter-mouse-1)))
      (funcall self/ide--original-mouse-1 event)
    (mouse-set-point event)))

(defun self/ide-gutter-mouse-1 (event)
  "prog buffer 的 mouse-1：gutter 区切换断点，其余回退原有行为。
IDEA 点行号槽打断点；Emacs 行号区点击是普通 mouse-1，这里按落点分流
（见 `self/ide--gutter-click-p'）。交互命令：prog buffer 内单击触发。"
  (interactive "e")
  (if (self/ide--gutter-click-p (event-start event))
      (self/ide-toggle-breakpoint-at-mouse event)
    (self/ide--gutter-fallback event)))

(defun self/ide-gutter-fold-mouse-1 (event)
  "prog buffer 的 Shift+点击：gutter 区切换代码折叠，其余落光标。"
  (interactive "e")
  (if (self/ide--gutter-click-p (event-start event))
      (self/ide-toggle-fold-at-mouse event)
    (mouse-set-point event)))

(defun self/ide-gutter-double-mouse-1 (event)
  "prog buffer 的双击：gutter 区切换代码折叠，其余落光标。"
  (interactive "e")
  (if (self/ide--gutter-click-p (event-start event))
      (self/ide-toggle-fold-at-mouse event)
    (mouse-set-point event)))

(defun self/ide--gutter-setup ()
  "prog buffer 启用 `hs-minor-mode'，并接管 gutter 鼠标点击。
保存原有本地 [mouse-1] 供非 gutter 点击回退；只读缓冲与
compilation-mode/grep-mode 等特殊模式跳过接管，保留其自身绑定。
接管键写在新建的稀疏 map（parent 指向原 local map）上，不写共享的
major-mode keymap，避免同模式的新 buffer 继承旧 buffer 的绑定。"
  (hs-minor-mode 1)
  (unless (or buffer-read-only
              (derived-mode-p 'compilation-mode 'grep-mode))
    (unless (local-variable-p 'self/ide--original-mouse-1)
      (let ((base (current-local-map))
            (map (make-sparse-keymap)))
        (setq-local self/ide--original-mouse-1
                    (and base (lookup-key base [mouse-1])))
        (when base (set-keymap-parent map base))
        (define-key map [mouse-1] #'self/ide-gutter-mouse-1)
        (define-key map [S-mouse-1] #'self/ide-gutter-fold-mouse-1)
        (define-key map [double-mouse-1] #'self/ide-gutter-double-mouse-1)
        (use-local-map map)))))

(add-hook 'prog-mode-hook #'self/ide--gutter-setup)

;; ─── 代码右键菜单 ──────────────────────────────────────────────────
;;
;; 追加在菜单顶部（负 depth 先跑），只在点击位置属于 prog-mode buffer
;; 时出现。eglot/dape 相关条目用 bound-and-true-p / fboundp 做 :enable，
;; 懒加载库不在菜单渲染路径上被拉起。

(defconst self:ide-key-aliases
  '((apheleia-format-buffer . self/ide-reformat)
    (dape-breakpoint-toggle . self/ide-toggle-breakpoint)
    (eglot-code-actions . self/ide-intention)
    (self/flymake-list-errors-dwim . self/ide-tool-problems)
    (self/ide-panel-reveal . self/ide-select-in-project))
  "右键菜单命令到 IDEA 键图直接命令的等价映射。
仅用于包装命令；实际键串仍从 `self:ide-keymap-rebinds' 与
`self:ide-keymap-binds' 动态读取，单一真相源。")

(defun self/ide--key-for-command (command)
  "从 IDEA 键图两表查 COMMAND 的键串；包装命令经等价别名查询。
找不到返回 nil。键位唯一真相源是 `self:ide-keymap-rebinds' 与
`self:ide-keymap-binds'，菜单提示因此永不随键图漂移。"
  (let* ((goal (or (cdr (assq command self:ide-key-aliases)) command))
         (entry (seq-find (lambda (item) (eq (nth 1 item) goal))
                          (append self:ide-keymap-rebinds
                                  self:ide-keymap-binds))))
    (and entry (nth 0 entry))))

(defun self/ide--context-menu-code (menu click)
  "给 MENU 顶部追加「代码」子菜单；点击位置在 prog-mode buffer 才生效。
CLICK 是右键事件，经 `posn-window' 判定目标 buffer 的 major mode。"
  (let ((win (posn-window (event-start click))))
    (when (and (window-live-p win)
               (with-current-buffer (window-buffer win)
                 (derived-mode-p 'prog-mode)))
      ;; 先子菜单后分隔线：本函数最先跑，条目落在菜单最顶部，分隔线
      ;; 在「代码」段与默认撤销/剪贴板段之间（顶部放分隔线会是空行）。
      (define-key-after menu [code]
        (list 'menu-item "代码" (self/ide--code-menu)))
      (define-key-after menu [code-separator] menu-bar-separator))
    menu))

(defun self/ide--menu-item (label command help &optional enable)
  "构造一条代码右键菜单项：HELP 为提示，ENABLE 为启用表达式。
:keys 在每次构造菜单时经 `self/ide--key-for-command' 从 IDEA 键图取值。"
  (let ((item (list 'menu-item label command
                    :help help
                    :keys (self/ide--key-for-command command))))
    (when enable
      (setq item (append item (list :enable enable))))
    item))

(defun self/ide--code-menu-nav (map)
  "往 MAP 尾插「代码」子菜单的导航段，返回 MAP。"
  (define-key-after map [definition]
    (self/ide--menu-item "跳转到定义" 'xref-find-definitions
                         "跳到光标符号的定义处（Ctrl+点击同义）"))
  (define-key-after map [references]
    (self/ide--menu-item "查找引用" 'xref-find-references
                         "列出当前符号的全部引用（Ctrl+Meta+点击同义）"))
  (define-key-after map [back]
    (self/ide--menu-item "后退" 'xref-go-back "回到上一处跳转点"))
  (define-key-after map [outline]
    (self/ide--menu-item "符号大纲…" 'consult-imenu "文件内符号列表跳转"))
  (define-key-after map [separator-nav] menu-bar-separator)
  map)

(defun self/ide--code-menu-edit (map)
  "往 MAP 尾插「代码」子菜单的编辑/断点段，返回 MAP。"
  (define-key-after map [rename]
    (self/ide--menu-item "重命名符号" 'self/rename-dwim
                         "LSP 接管时走 eglot-rename，否则替换选区"
                         '(fboundp 'self/rename-dwim)))
  (define-key-after map [actions]
    (self/ide--menu-item "代码操作…" 'eglot-code-actions
                         "LSP 提供的 quickfix/重构动作"
                         '(and (fboundp 'eglot-code-actions)
                               (bound-and-true-p eglot--managed-mode))))
  (define-key-after map [diagnostics]
    (self/ide--menu-item "诊断列表" 'self/flymake-list-errors-dwim
                         "打开/关闭 Flymake 诊断面板"))
  (define-key-after map [format]
    (self/ide--menu-item "格式化缓冲" 'apheleia-format-buffer
                         "按语言表调用外部 formatter"
                         '(fboundp 'apheleia-format-buffer)))
  (define-key-after map [comment]
    (self/ide--menu-item "切换注释" 'comment-line
                         "注释/取消注释当前行或选区"))
  (define-key-after map [fold]
    (self/ide--menu-item "折叠/展开代码块" 'hs-toggle-hiding
                         "折叠或展开光标所在代码块"
                         '(fboundp 'hs-toggle-hiding)))
  (define-key-after map [separator-edit] menu-bar-separator)
  (define-key-after map [breakpoint]
    (self/ide--menu-item "切换断点" 'dape-breakpoint-toggle
                         "在当前行添加/移除 DAP 断点（点行号槽同义）"
                         '(fboundp 'dape-breakpoint-toggle)))
  (define-key-after map [reveal]
    (self/ide--menu-item "文件树中定位" 'self/ide-panel-reveal
                         "在 Treemacs 面板里定位当前文件"))
  map)

(defun self/ide--code-menu ()
  "构造「代码」右键子菜单，条目对齐 IDE 编辑区右键的常用段。
用 `define-key-after' 尾插而非 `define-key':后者往 keymap 头部 cons,
显示顺序会与定义顺序相反;尾插保证「导航在上、编辑居中、断点/定位在下」。"
  (let ((map (make-sparse-keymap "代码")))
    (self/ide--code-menu-edit (self/ide--code-menu-nav map))))

;; 负 depth 让本函数在 context-menu-functions 里最先跑，「代码」子菜单
;; 落到菜单最顶部（默认项与 self-help-zh 的两个子菜单都在其后追加）。
(add-hook 'context-menu-functions #'self/ide--context-menu-code -90)

(provide 'self-ide-mouse)

;;; self-ide-mouse.el ends here
