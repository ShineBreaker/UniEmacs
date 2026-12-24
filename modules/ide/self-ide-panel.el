;;; self-ide-panel.el --- IDE 档左侧项目文件树（Treemacs）与面板键位接管 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: ide
;; Requires: self-keys（`self:binding-spec'、`self/binding--record'、
;;           `self/binding--register-which-key'）、self-terminal
;; Packages: treemacs, treemacs-nerd-icons
;;
;; 左侧项目工具窗（IDEA Alt+1）：一棵带文件图标和 Git 状态色的项目树。
;; standard 档的同位设施是 self-project 的 Dired 面板——目录平铺、无树形
;; 折叠、无图标。ide 档改用 Treemacs：
;;
;;   · nerd-icons 主题提供文件图标（self-glyph 的 NF 资产兜底逻辑同样生效，
;;     treemacs-nerd-icons 复用 nerd-icons 字体族）；
;;   · treemacs-git-mode 'deferred：异步打 Git 状态色，不阻塞打开；
;;   · treemacs-filewatch-mode 关闭：本机 inotify 实例上限 128，打开监视会
;;     inotify_init 失败。树内目录刷新交给手动 g（treemacs-refresh）；
;;   · treemacs-follow-mode：切换缓冲区时树自动定位当前文件；
;;   · treemacs-tag-follow-mode：树内展开当前文件的 imenu 符号。
;;     结构工具窗本身仍是 consult-imenu 弹出（Alt+7），不是常驻大纲。
;;
;; 键位接管：C-b / C-S-e / C-c w f/d/T 经 `self/ide--rebind' 改绑到
;; Treemacs 等价物；`self:binding-spec' 尚无该键条目时新建记录（带分组），
;; 已有条目则就地改写命令与说明，让帮助页与 Which-key 提示不漂移。
;; `self/bind' 对重复声明直接报错，档内覆写只能绕过它——这是刻意的档
;; 私有覆写手段，仅限本模块使用。
;;
;; Treemacs 自身的打开行为：RET/TAB 打开文件到「最近使用的非树窗口」，
;; side-window 身份使文件自然落进主编辑区，无需额外窗口路由。

;;; Code:

(require 'self-lib)

(defvar self/binding--index)
(declare-function self/binding--record "self-keys" (entry))
(declare-function self/open-terminal "self-terminal")
(declare-function self--terminal-existing-buffer "self-terminal")
(declare-function project-current "project" (&optional maybe-prompt directory))
(declare-function treemacs "treemacs")
(declare-function treemacs-find-file "treemacs")
(declare-function treemacs-get-local-window "treemacs")
(declare-function treemacs-add-and-display-current-project "treemacs")
(declare-function treemacs-load-theme "treemacs")
(declare-function treemacs-refresh "treemacs" ())
(declare-function treemacs-git-mode "treemacs-async" (&optional arg))
(declare-function treemacs-single-click-expand-action "treemacs-mouse-interface" (event))

(defun self/ide-treemacs-mouse-down (event)
  "单击按下时只把光标放到项目树的这一行。
展开目录和打开文件留到松开。Treemacs 默认在按下图标时就展开，
和松开时的再展开叠在同一次点击里会互相抵消。
交互命令：项目树里按下鼠标左键。"
  (interactive "e")
  (let ((start (event-start event))
        (win nil)
        (pos nil))
    (setq win (posn-window start))
    (setq pos (posn-point start))
    (when (windowp win)
      (select-window win))
    (when (number-or-marker-p pos)
      (goto-char pos))))

;; ─── Treemacs 配置 ─────────────────────────────────────────────────
;; 这一组 defcustom 都是「先赋值、后由 treemacs 启动时读取」的模式：
;; 对未加载包的变量先挂值、treemacs 首次显示时再消费，:custom 通道
;; （customize-set-variable）正是这个语义，且不会产生 byte-compile
;; 自由变量告警。

;; 急切加载（不写 :defer t）：:custom 里 treemacs-tag-follow-mode 这类
;; minor-mode defcustom 经 custom 置值时就已拉起 tag-follow 的 require
;; 链，惰性本来名存实亡；更关键的是 treemacs-persistence 只由伞特性
;; (require 'treemacs) 顶层拉起——treemacs--maybe-load-workspaces 被
;; define-inline 在编译期内联进 workspaces/tag-follow 的调用点，展开体
;; 直接调 treemacs--restore，persistence 缺位即 void-function（daemon
;; 日志里 tag-follow timer 报的正是这个）。伞特性 require 一次兜住
;; 全部 inline 调用点，ide 档启动也本就要开树。
(defun self/ide--treemacs-polish ()
  "消除 Treemacs 右缘截断箭头噪音并微调行距，贴近 IDEA New UI 项目树。"
  (let ((dt (make-display-table)))
    (set-display-table-slot dt 'truncation ?…)
    (setq-local buffer-display-table dt))
  (setq-local line-spacing 0.14
              fringe-indicator-alist '((truncation nil nil)
                                       (continuation nil nil))))

(defun self/ide--treemacs-ignore-p (filename _abs-path)
  "在项目树里静默过滤编译产物与本地沙箱目录。"
  (or (string-suffix-p ".elc" filename)
      (member filename '(".sandbox" ".sandbox-gui" "__pycache__" ".DS_Store"))))

(defvar treemacs-ignored-file-predicates)

(use-package treemacs
  :custom
  (treemacs-width 30)                    ; 约 30 列，接近 IDE 侧栏宽度
  (treemacs-position 'left)
  (treemacs-filewatch-mode nil)          ; inotify 实例紧张，关
  (treemacs-follow-mode t)               ; 树跟随当前文件
  (treemacs-tag-follow-mode t)           ; 树内展开当前文件符号
  ;; indent guide 保持关闭（其 ┃ 参考线继承 font-lock-comment-face，本
  ;; 主题里是一条鲑红竖线）。注意不能经 :custom 显式置
  ;; nil——customize-set-variable 走 custom-set-minor-mode 会执行 mode
  ;; 函数体，其关闭分支把 treemacs-indentation(-string) 回写成从未初始
  ;; 化的 saved 值 nil，之后每个 treemacs buffer 初始化时在
  ;; treemacs--build-indentation-cache 里 (% n (length nil)) 除零抛
  ;; arith-error，树初始化半途即挂（timer 里静默失败，树面板不显示）。
  ;; 默认就是关，什么都不写。
  ;; self-modeline 把全局 mode-line-format 置 nil（无窗口状态栏设计），
  ;; 但 treemacs--setup-mode-line 在 mode 启动时 setq 了 buffer-local
  ;; mode-line-format，默认值管不到它；官方旋钮 'none 才是正确关法。
  (treemacs-user-mode-line-format 'none)
  (treemacs-recenter-after-file-follow 'always)
  :config
  ;; treemacs-git-mode 不能走 :custom：custom-set-minor-mode 以 arg=1
  ;; 调 mode 函数，treemacs--git-mode 无先值时落进 call-interactively 的
  ;; completing-read（batch 直接 EOF，交互式启动弹问）。传符号直命中
  ;; memq 分支完成 setup，与 indent-guide 那条注释同一个坑。
  (treemacs-git-mode 'deferred)          ; 异步 Git 状态，不卡打开
  (add-to-list 'treemacs-ignored-file-predicates #'self/ide--treemacs-ignore-p)
  (add-hook 'treemacs-mode-hook #'self/ide--treemacs-polish)
  ;; nerd-icons 主题须在 treemacs 本体加载后切换。
  (require 'treemacs-nerd-icons)
  (treemacs-load-theme "nerd-icons")
  ;; 单击展开目录、打开文件，和 IDEA 的项目树一样。Treemacs 默认单击只
  ;; 移动光标，展开要双击；双击在单击已经打开之后会再关一次，这里拿掉。
  (define-key treemacs-mode-map (kbd "<down-mouse-1>")
    #'self/ide-treemacs-mouse-down)
  (define-key treemacs-mode-map (kbd "<mouse-1>")
    #'treemacs-single-click-expand-action)
  (define-key treemacs-mode-map (kbd "<double-mouse-1>") #'ignore))

;; ─── 面板命令 ──────────────────────────────────────────────────────

(defun self/ide-panel-visible-p ()
  "Treemacs 面板窗口当前是否显示。"
  (and (fboundp 'treemacs-get-local-window)
       (treemacs-get-local-window)))

(defun self/ide-panel-toggle ()
  "开关左侧 Treemacs 文件树（IDEA Alt+1 的项目工具窗）。
交互命令：M-x self/ide-panel-toggle。Alt+1 的项目工具窗调用本命令。
C-b 在本档是跳转到声明，由 self-ide-keys 覆写。"
  (interactive)
  (treemacs))

(defun self/ide-panel-open ()
  "确保左侧项目树可见且内容最新，不抢焦点。"
  (interactive)
  (unless (self/ide-panel-visible-p)
    (treemacs))
  (when (self/ide-panel-visible-p)
    (treemacs-refresh)))

(defun self/ide-panel-reveal ()
  "打开项目树并定位当前文件（IDEA Alt+F1）。
无文件的缓冲区退化为只开树。treemacs-find-file 对不在工作区内的
文件自行报 user-error，信息本身有解释力，不做额外包装。
交互命令：M-x self/ide-panel-reveal，也绑在 C-c w d。
Alt+F1 的「在项目树中定位」调用本命令。C-S-e 在本档是最近位置。"
  (interactive)
  (if buffer-file-name
      (treemacs-find-file)
    (treemacs)))

;; ─── 双面板总开关（左 Treemacs / 底部槽）─────────────────────────────
;; 结构照搬 self-keys-desktop 的 self/panels-toggle：任一开着则全关、
;; 全关则按 per-frame 快照恢复（默认全开）、焦点回主区。standard 档的
;; 「右 Agent」在 ide 档不是面板——self-ide-slots 的槽位契约把
;; agent-shell 声明为编辑区内容 tab，底槽用 window-side=bottom 判定。

(defun self/ide-panels-toggle ()
  "一键开关双面板布局（左 Treemacs / 底部槽）。
任一面板显示则隐藏全部并把各自状态快照存到当前帧；再调用时按快照
精确恢复（只开过左树就只恢复左树，只开过底槽就只恢复底槽；没有
快照时默认全开）。缓冲区保留，会话不中断。
交互命令：M-x self/ide-panels-toggle，也绑在 C-c w T。"
  (interactive)
  (let* ((frame (selected-frame))
         (tree-win (self/ide-panel-visible-p))
         (bottom-win (seq-find
                      (lambda (w)
                        (eq (window-parameter w 'window-side) 'bottom))
                      (window-list frame)))
         (any-visible (or tree-win bottom-win)))
    (if any-visible
        (progn
          (set-frame-parameter frame 'self:ide-panel-snapshot
                               (cons (and tree-win t) (and bottom-win t)))
          (when tree-win (delete-window tree-win))
          (when bottom-win (delete-window bottom-win)))
      (let ((snapshot (frame-parameter frame 'self:ide-panel-snapshot)))
        (if snapshot
            (progn
              (when (car snapshot) (self/ide-panel-open))
              (when (cdr snapshot) (self/ide--show-bottom-terminal)))
          (self/ide-panel-open)
          (self/ide--show-bottom-terminal)))))
  (when-let* ((main (seq-find
                     (lambda (w) (not (window-parameter w 'window-side)))
                     (window-list (selected-frame)))))
    (select-window main)))

;; IDEA 双击编辑器标签最大化编辑区（收起全部工具窗），再双击恢复。
;; tab-line 单击仍是切换标签，双击叠加本绑定不干扰单击；恢复使用
;; `self/ide-panels-toggle' 的 per-frame 快照，精确还原隐藏前的面板组合。
(defvar tab-line-tab-map)
(with-eval-after-load 'tab-line
  (define-key tab-line-tab-map [tab-line double-mouse-1] #'self/ide-panels-toggle)
  (define-key tab-line-tab-map [double-mouse-1] #'self/ide-panels-toggle))

;; ─── 档私有键位覆写 ─────────────────────────────────────────────────

(defun self/ide--rebind (key command description &optional group)
  "把全局键 KEY 改绑到 COMMAND 并同步帮助数据源。
`self/bind' 对重复 (key . mode) 声明直接报错，档内覆写只能用本函数：
keymap-global-set 换实际绑定；`self:binding-spec' 已有条目时就地改写
命令、说明与分组，尚无条目时经 `self/binding--record' 新建记录（带
GROUP，缺省归入 IDEA 键位组），保证 `<f1> ?' 帮助页与重复声明检查
都覆盖这条键。Which-key 描述走 `self/binding--register-which-key'。"
  (keymap-global-set key command)
  (let ((entry (gethash (cons key 'global) self/binding--index)))
    (if entry
        (progn
          (plist-put entry :command command)
          (plist-put entry :description description)
          (when group
            (plist-put entry :group group)))
      (self/binding--record
       (list :key key
             :command command
             :description description
             :group (or group "IDEA 键位")))))
  (self/binding--register-which-key key description))

(self/ide--rebind "C-b" #'self/ide-panel-toggle "文件树开关" "窗口与面板")
(self/ide--rebind "C-S-e" #'self/ide-panel-reveal "文件树定位当前文件" "窗口与面板")
(self/ide--rebind "C-c w f" #'self/ide-panel-open "文件树面板" "窗口与面板")
(self/ide--rebind "C-c w d" #'self/ide-panel-reveal "面板定位当前文件" "窗口与面板")
(self/ide--rebind "C-c w T" #'self/ide-panels-toggle "双面板总开关" "窗口与面板")

;; ─── 新帧自动摆布局（左侧项目树）─────────────────────────────────
;; IDEA 启动只开左侧项目树，底槽终端留给 Alt+F12。本段覆盖
;; 两条进入路径：
;;
;;   · standalone `emacs <路径>'：emacs-startup-hook 时 current-buffer
;;     已是最后访问的目标 buffer，直接判定；
;;   · daemon `emacsclient -c <路径>'（本机主力形态）：新 client 帧走
;;     server-after-make-frame-hook。两个坑都在「上下文不在场」：
;;     hook 触发点 current-buffer 还是 *server*（server-visit-files 用
;;     save-current-buffer 包着，文件 buffer 要等 server-switch-buffer
;;     才切换上台）；timer 触发点 select-frame 又不改 current-buffer
;;     （它只是显示层选择，buffer 上下文仍是计时器环境的 *server* 或
;;     上个前台 buffer）。所以只排队一个 0s timer，等 server-execute
;;     整个收尾，再手动把帧选中窗的 buffer 设为判定上下文——与
;;     self/dashboard--on-frame-make 同一手法。
;;
;; 「值得摆布局」的上下文：本次打开的是文件或目录（buffer-file-name /
;; dired-mode），或当前目录本来就在 project 内。裸 `emacs' /
;; `emacsclient -c' 无参数时在 project cwd 下同样带上项目树；
;; 非 project 目录不用自己解析根，
;; treemacs-add-and-display-current-project 内部的解析链是
;; project.el → 当前目录，直接以打开目录为根。
;;
;; 每帧只摆一次：frame 参数 self:ide-layout-seen 置位后不再触发，
;; 之后手动关掉面板不会被下一次 emacsclient 调用重新顶开。
;; Treemacs 与终端打开时都会抢焦点，save-selected-window 把焦点
;; 还给主区。

(defun self/ide--layout-context-p ()
  "当前 buffer 是否属于「打开了东西」的上下文：文件、目录或 project 内。"
  (or buffer-file-name
      (derived-mode-p 'dired-mode)
      (project-current nil)))

(defun self/ide--layout-window (frame)
  "在 FRAME 内找「布局上下文窗口」：优先返回选中窗，其后按窗序取第一个
buffer 满足 `self/ide--layout-context-p' 的窗口；都没有返回 nil。

不能盲信 `frame-selected-window'：0s timer 会被 `(redisplay t)' 让路
抢跑——它可能在第三方包的 with-selected-window 瞬态内触发，此时帧
记录的选中窗是那个包的内部 buffer，而不是用户正在看的文件；按它判定
上下文必假，布局永久跳过（seen 未置位）。扫描全部窗口则不受这类
瞬态选中影响。"
  (let ((sel (frame-selected-window frame))
        (hit nil)
        (rest (window-list frame 'no-minibuf)))
    (if (with-current-buffer (window-buffer sel)
          (self/ide--layout-context-p))
        sel
      (while (and rest (not hit))
        (let ((w (car rest)))
          (when (with-current-buffer (window-buffer w)
                  (self/ide--layout-context-p))
            (setq hit w)))
        (setq rest (cdr rest)))
      hit)))

(defun self/ide--show-bottom-terminal ()
  "在当前帧底槽就位一个终端 buffer。
已有 ghostel buffer 时用 display-buffer 显示到本帧（同一终端会话
多帧共显）；本帧已在显示则不动；没有则 `self/open-terminal' 新建。"
  (let ((buf (self--terminal-existing-buffer)))
    (cond ((null buf) (self/open-terminal))
          ((get-buffer-window buf (selected-frame)) nil)
          (t (display-buffer buf)))))

;; Platform: gui
(defun self/ide--startup-layout ()
  "当前帧上下文值得时摆出 IDEA 式布局：左侧项目树 + 编辑区。
底槽终端不自动打开，交给 Alt+F12。GUI 帧且 `self/ide--layout-context-p'
成立才动作；每帧最多执行一次（frame 参数 self:ide-layout-seen 标记）。"
  (when (and (not noninteractive)
             (display-graphic-p)
             (not (frame-parameter nil 'self:ide-layout-seen))
             (self/ide--layout-context-p))
    (set-frame-parameter nil 'self:ide-layout-seen t)
    (save-selected-window
      (unless (self/ide-panel-visible-p)
        (treemacs-add-and-display-current-project)))))

(defun self/ide--layout-timer-tick (frame attempts)
  "布局调度的 timer 体：在 FRAME 上找上下文窗口并执行 `self/ide--startup-layout'。
找不到上下文窗口时最多重试 ATTEMPTS 次（间隔 0.15s）——0s timer
可能被别的 timer 里的 `(redisplay t)' 让路抢跑，赶上
server-switch-buffer 尚未把文件 buffer 摆上窗口的瞬间，稍候重试
兜底；裸 `emacsclient -c'（只开 dashboard）重试耗尽后自然放弃。"
  (when (frame-live-p frame)
    (with-selected-frame frame
      (let ((win (self/ide--layout-window frame)))
        (if win
            (with-selected-window win
              (self/ide--startup-layout))
          (when (< attempts 3)
            (run-at-time 0.15 nil #'self/ide--layout-timer-tick
                         frame (1+ attempts))))))))

(defun self/ide--schedule-startup-layout ()
  "在 client 帧上下文里排队执行 `self/ide--startup-layout'（0s timer）。
捕获触发时的 selected frame：timer 触发瞬间用户可能已切到别处，
布局必须落在刚建立的那个帧上。"
  (let ((frame (selected-frame)))
    (run-at-time 0 nil #'self/ide--layout-timer-tick frame 0)))

(add-hook 'emacs-startup-hook #'self/ide--startup-layout)
(add-hook 'server-after-make-frame-hook #'self/ide--schedule-startup-layout)

(provide 'self-ide-panel)
;;; self-ide-panel.el ends here
