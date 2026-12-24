;;; self-modeline.el --- 无窗口状态栏：底部 Minibuffer 状态行（Starship 风格） -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: standard, ide
;; Requires: 无
;; Packages: minibuffer-line, nerd-icons, eglot
;;
;; 移植自桌面端配置的「Modeline」大节（原 CUSTOM_ID：modeline /
;; modeline-core / modeline-helpers / modeline-segments /
;; modeline-render / modeline-refresh / modeline-messages）。
;;
;; 设计：无窗口状态栏。全局把 `mode-line-format' 置 nil 省掉每个分屏的
;; 一行纵向空间，状态信息全部收拢到屏幕最底部的 *Minibuf-0*：Minibuffer
;; 空闲时该 buffer 的内容即 echo area 的显示内容。
;;
;; 整条管线分四段，逐段对应下面各小节：
;;
;; 1. *数据*  —— Flymake 计数、Eglot 连接、VC 状态、project 根目录全部在
;;    对应事件的 hook 里算好，写进 buffer-local 变量；渲染路径只读内存，
;;    热路径零 I/O、零子进程、零同步阻塞。
;; 2. *格式化*  —— 十几个「段函数」各自接收一个尺寸档位，返回一段带 face
;;    的短字符串，不适用就返回空串；`self/modeline--join' 负责过滤空串
;;    并用 Starship 风格分隔符连接。
;; 3. *渲染*  —— `self/modeline--render' 按固定顺序拼左右两段，中间塞一个
;;    带 `(space :align-to)' 的特殊空格做动态右对齐；左段超宽时优先截断
;;    左段，保证右段系统状态永远完整贴右缘。
;; 4. *刷新*  —— 1 秒普通定时器兜底 + post-command / 窗口尺寸变化钩子；
;;    写入前与 buffer 实际内容比较（`equal' 连文本属性一起比），相同就
;;    跳过 erase/insert，空闲期不做无谓的 redisplay 置位。
;;
;; 响应式档位由 `self/modeline-tier' 按 frame 总宽度判定（状态行横跨整个
;; frame，所以按 frame 宽而非窗口宽划分）：
;;
;;   wide   (>=160 列) 全部细节，时间显示到秒
;;   medium (>=120 列) 收敛部分指示，时间只到分
;;   narrow (>=80 列)  隐藏部分状态段
;;   compact (<80 列)  只留 major mode 名字
;;
;; 留白由 `self:modeline-padding' 控制（两侧一致，下限 1）：右缘末列是
;; 强制保留位，GUI 会在右 fringe 画溢出箭头（`overflow-newline-into-fringe'），
;; TTY 会在末列画截断符号，而状态行右段永远贴右缘必中这个标记，所以
;; `self/modeline--usable-width' 统一再减一列根治。
;;
;; 图标统一走 nerd-icons（Nerd Font 私用区），取到后一律
;; `substring-no-properties' 剥掉字体属性：图标 face 的 family 一旦进入
;; echo area 文本，GUI 会把整行渲染成豆腐块，故去属性后由默认字体渲染
;; （其本身带图标字形），着色交给各段的语义 face。图标结果进哈希表缓存，
;; 条目数达到 `self/modeline--icon-cache-limit' 时整体清空。
;;
;; 消息接管：`set-message-functions' 里的 `self/modeline--handle-message'
;; 把「Eglot 连接成功」「Wrote foo.el」这类单行短提示并入左半段（右侧
;; 系统状态保持可见），超过半宽则退回 Emacs 默认整行显示；短消息在下
;; 一次键盘输入（pre-command）或 4 秒后撤下。记录的是并入时刻而非空闲
;; 时长——daemon 长时间空闲时 `current-idle-time' 早已远超阈值，若按空闲
;; 时长算，刚并入的消息会被立刻撤掉。
;;
;; 图标资产（data/icons/）由 self-glyph 统一加载，本模块只用 nerd-icons
;; 的字体图标，不直接引用该目录的路径。

;;; Code:

;; ─── 架构与基础尺寸 ───────────────────────────────────────────────

(defgroup self-modeline nil
  "底部状态行的可定制项。
用 M-x customize-group RET self-modeline 浏览本模块全部 defcustom。"
  :group 'self)

;; 无窗口状态栏：状态信息全部交给底部的 *Minibuf-0* 承载。
(setq-default mode-line-format nil)

;; subr-x 提供 string-empty-p / string-search / string-remove-prefix；
;; warnings 提供按 severity 分类用的 warning-numeric-level。两者都不是
;; 预加载库，不显式 require 在裸 batch 里会报「函数未定义」。
(require 'subr-x)
(require 'warnings)
(require 'battery)
(require 'project)

;; daemon 的初始 TTY 帧（F1）是 face 系统就绪前建的伪帧：
;; `face-set-after-frame-default' 从未对它跑过，face-list 里的 face
;; 不在其 face_hash_table 中。` *Minibuf-0*` 首次被该帧 redisplay 时
;; merge 查表 miss，C 层对每个 named face 打一次
;; "Invalid face reference"（走 add_to_log，Lisp 层拦不住）。
;; 刷新前先给新出现的 frame 补初始化；emacs-startup-hook 再强制全量
;; 补跑一次，兜住 profile 加载后继续 defface 的新 face（treemacs、
;; svg-lib 等），保证完整列表落定后再补全。普通启动与新 client 帧上
;; 该函数已跑过，重复调用是幂等重算。
(defvar self/modeline--face-ready-frames
  (make-hash-table :test 'eq :weakness 'key)
  "已补跑 `face-set-after-frame-default' 的 frame 表。")

;; Platform: gui
(defun self/modeline--setup-frame (frame &optional force)
  "初始化单帧 FRAME 的 face 缓存，并在图形界面清零 minibuffer 右 fringe。
FORCE 非 nil 时即使已登记也强制重跑 `face-set-after-frame-default'。"
  (when (frame-live-p frame)
    (when (or force
              (not (gethash frame self/modeline--face-ready-frames)))
      (face-set-after-frame-default frame)
      (puthash frame t self/modeline--face-ready-frames))
    (when (display-graphic-p frame)
      (let ((mw (minibuffer-window frame)))
        (when (and (window-live-p mw) (> (nth 1 (window-fringes mw)) 0))
          (set-window-fringes mw 0 0))))))

(defun self/modeline--ensure-frame-faces (&optional force)
  "给尚无 face 缓存的 frame 补跑 `face-set-after-frame-default'。
FORCE 非 nil 时对全部现存 frame 强制重算。"
  (dolist (frame (frame-list))
    (self/modeline--setup-frame frame force)))

(defun self/modeline--init-frame-faces ()
  "启动完成后对全部现存帧强制重跑 `face-set-after-frame-default'。"
  (self/modeline--ensure-frame-faces t))

(add-hook 'emacs-startup-hook #'self/modeline--init-frame-faces)
(add-hook 'after-make-frame-functions #'self/modeline--setup-frame)

(declare-function nerd-icons-icon-for-file "nerd-icons")
(declare-function nerd-icons-faicon "nerd-icons")
(declare-function nerd-icons-mdicon "nerd-icons")

;; nerd-icons 默认认独立字体 "Symbols Nerd Font Mono"，本配置不另装它——
;; NF 字形已含在主字体 `self:font-family' 里。家族名必须在包加载前置好：
;; `nerd-icons-define-icon' 加载时把当前值固化进各图标族的 family 函数，
;; 加载后再改就晚了（modeline/tabline/dashboard/treemacs 全在这一处取字形）。
(defvar self:font-family)
(defvar nerd-icons-font-family)
(setq nerd-icons-font-family self:font-family)

(defvar self:nerd-icons-available (require 'nerd-icons nil t)
  "nerd-icons 包是否已加载；图标渲染的统一守卫变量。
缺包环境返回 nil 不报错；UI 模块（modeline/tabline/dashboard）
据此走字形降级链，不在各自文件里重复探测。")

;; 渲染状态放在最前面声明：段求值、刷新调度、消息接管三段都要读它，
; 声明放在用点之后会触发 byte-compile 的自由变量告警。
(defvar self/modeline--target-window nil
  "本次渲染的目标窗口；nil 表示用选中窗口。
按 frame 刷新时把该 frame 的选中窗口动态绑到这里，使段求值与
%l/%c 的窗口上下文一致。")

(defvar self/modeline--message nil
  "当前并入状态行左半的短消息；nil 表示左半显示常规信息。")

(defvar self/modeline--message-time nil
  "短消息并入左半的时刻；`self/modeline--tick' 据此在 4 秒后撤下。")

(defvar self/modeline--rendering nil
  "状态行渲染期标志；渲染途中求值的组件若发消息，退化为整行显示以避免递归。")

(defcustom self:modeline-padding 1
  "状态行左右两侧的留白列数，两侧一致。
下限为 1：右缘末列是强制保留位（写满会触发溢出/截断标记，见
`self/modeline--usable-width'），无法再压缩。"
  :type 'integer
  :group 'self-modeline)

(defcustom self:modeline-show-time t
  "是否在状态行右段显示时间。"
  :type 'boolean
  :group 'self-modeline)

(defcustom self:modeline-show-vcs t
  "是否在状态行显示 VC 分支与状态。"
  :type 'boolean
  :group 'self-modeline)

(defcustom self:modeline-path-max-width 40
  "路径段最大显示宽度。"
  :type 'integer
  :group 'self-modeline)

(defvar self:modeline-layout 'standard
  "状态行布局。
standard 是 Starship 分段，桌面档默认用它。
idea 是 IDEA New UI 状态栏：左检查与分支，右行:列、换行、缩进、编码与语言。
ide 档由 self-ide-chrome 把本变量设成 idea。这里不读 `self:profile'，
档位差异仍由「谁加载谁」决定。")

(defvar self/modeline--icon-cache (make-hash-table :test #'equal)
  "状态行静态图标缓存。")

(defconst self/modeline--icon-cache-limit 256
  "图标缓存的最大条目数。")

(defvar-local self/modeline--flymake-counts '(0 0)
  "当前 buffer 的 Flymake 诊断计数 (ERRORS WARNINGS)。")

(defvar-local self/modeline--eglot-info nil
  "当前 buffer 的 Eglot 连接状态；t 表示已连接。")

(defvar-local self/modeline--project-cache :unknown
  "当前 buffer 的 (ROOT NAME)；:unknown 表示待重算。")

(defvar-local self/modeline--vc-state-cache :unknown
  "当前 buffer 的 VC 状态；:unknown 表示待重算。")

(defvar-local self/modeline--path-cache nil
  "路径段的缓存，形如 (KEY . SEGMENT)。")

(defvar-local self/modeline--name-cache nil
  "buffer 名段的缓存，形如 (KEY . SEGMENT)。")

(defvar self/modeline--major-cache (make-hash-table :test #'eq)
  "major-mode 符号 → 渲染段字符串的缓存，免去每次刷新重复查图标。")

(defvar-local self/modeline--branch-cache nil
  "VCS 分支段缓存：(VC-MODE . SEGMENT)。")

(defvar-local self/modeline--diag-cache nil
  "Flymake 诊断段缓存：#(TIER ERRORS WARNINGS SEGMENT)。")

(defvar-local self/modeline--loc-cache nil
  "行列位置段缓存：#(WINDOW POINT TICK LAYOUT SEGMENT)。")

(defvar-local self/modeline--idea-major-cache nil
  "IDEA 布局语言名段缓存：#(MAJOR-MODE MODE-NAME SEGMENT)。")

(defvar self/modeline--vc-seg-cache (make-hash-table :test #'eq)
  "VC 三态常量段缓存：edited / clean / untracked → 渲染串。")

(defvar self/modeline--coding-cache (make-hash-table :test #'eq)
  "编码段缓存：coding-system → (STANDARD-SEG . IDEA-SEG)。")

(defvar self/modeline--idea-indent-cache (make-hash-table :test #'eq)
  "IDEA 缩进宽度段缓存：tab-width → 渲染串。")

(defvar self/modeline--eglot-seg-cache (make-hash-table :test #'eq)
  "Eglot 状态段缓存：wide / medium → 渲染串。")

(defvar self/modeline--battery-cache nil
  "电池段缓存：(RAW-BATTERY-STRING . SEGMENT)。")

(defvar self/modeline--time-sec nil
  "上次格式化时间段的 Unix 秒数，同秒内所有按键零开销复用。")
(defvar self/modeline--time-wide-seg ""
  "wide 档时间段缓存（HH:MM:SS）。")
(defvar self/modeline--time-short-seg ""
  "medium/narrow 档时间段缓存（HH:MM）。")

(defvar self/modeline--right-w-cache nil
  "右段显示宽度缓存：(RIGHT-STRING . WIDTH)，避免每键重复走 `string-width'。")

(defvar self/modeline--last-raw-text nil
  "上次写入 ` *Minibuf-0*' 前的原始渲染串（未补 base face）。")
(defvar self/modeline--last-tick nil
  "上次写入 ` *Minibuf-0*' 后的 `buffer-modified-tick'。")

(defconst self/modeline--eol-lf (propertize "LF" 'face 'shadow)
  "IDEA 状态栏 LF 常量段。")
(defconst self/modeline--eol-crlf (propertize "CRLF" 'face 'shadow)
  "IDEA 状态栏 CRLF 常量段。")
(defconst self/modeline--eol-cr (propertize "CR" 'face 'shadow)
  "IDEA 状态栏 CR 常量段。")
(defconst self/modeline--indent-tab (propertize "Tab" 'face 'shadow)
  "IDEA 状态栏 Tab 缩进常量段。")

(defun self/modeline--invalidate-render-caches (&rest _)
  "主题变化后清掉宽度与上次写入缓存，确保新样式立刻落地。"
  (setq self/modeline--right-w-cache nil
        self/modeline--last-raw-text nil
        self/modeline--last-tick nil))

(add-hook 'enable-theme-functions #'self/modeline--invalidate-render-caches)

(declare-function mc/num-cursors "multiple-cursors-core")

(defun self/modeline-tier (window)
  "按 WINDOW 所在 frame 的宽度返回 wide、medium、narrow 或 compact。
状态行横跨整个 frame，档位按 frame 宽而非窗口宽划分。"
  (let ((width (window-total-width
                (minibuffer-window (window-frame window)))))
    (cond
     ((>= width 160) 'wide)
     ((>= width 120) 'medium)
     ((>= width 80) 'narrow)
     (t 'compact))))

;; ─── 图标与缓存辅助 ───────────────────────────────────────────────

(declare-function flymake--severity "flymake")

(defun self/modeline--icon (name &optional file)
  "返回去属性的 Nerd Font 图标 NAME；FILE 非 nil 时按文件类型取图标。
NAME 是 nerd-icons 图标名：\"nf-fa-*\" 前缀分发到 nerd-icons-faicon，
其余交给 nerd-icons-mdicon。出错时返回空串。"
  (if self:nerd-icons-available
      (let* ((key (if (and file (stringp file))
                      (list name (file-name-nondirectory file))
                    name))
             (cached (gethash key self/modeline--icon-cache :missing)))
        (if (not (eq cached :missing))
            cached
          (let ((icon
                 (substring-no-properties
                  (or (ignore-errors
                        (cond
                         ((and file (stringp file))
                          (nerd-icons-icon-for-file file))
                         ((string-prefix-p "nf-fa-" name)
                          (nerd-icons-faicon name))
                         (t
                          (nerd-icons-mdicon name))))
                      ""))))
            ;; 达到上限就整体清空：图标是有限集合，一次性重建比分代淘汰简单。
            (when (>= (hash-table-count self/modeline--icon-cache)
                      self/modeline--icon-cache-limit)
              (clrhash self/modeline--icon-cache))
            (puthash key icon self/modeline--icon-cache)
            icon)))
    ""))

(defun self/modeline--with-icon (icon text)
  "组合 ICON 与 TEXT；任一为空则只返回另一个。"
  (cond
   ((string-empty-p icon) (or text ""))
   ((string-empty-p text) icon)
   (t (concat icon " " text))))

(defun self/modeline--segment (text face)
  "用 FACE 呈现非空 TEXT；TEXT 为空串时返回空串（该段不占位）。"
  (if (string-empty-p text)
      ""
    (propertize text 'face face)))

(defun self/modeline--join (&rest segments)
  "以 Starship 风格分隔符连接非空 SEGMENTS。"
  (let (non-empty)
    (dolist (segment segments)
      (when (and (stringp segment) (not (string-empty-p segment)))
        (push segment non-empty)))
    (if non-empty
        (string-join (nreverse non-empty) " · ")
      "")))

(defun self/modeline--join-plain (&rest segments)
  "用两个空格连接非空 SEGMENTS（IDEA 状态栏不用中间点）。"
  (let (non-empty)
    (dolist (segment segments)
      (when (and (stringp segment) (not (string-empty-p segment)))
        (push segment non-empty)))
    (if non-empty
        (string-join (nreverse non-empty) "  ")
      "")))

;; 路径缩写：父目录缩成首字母，当前工程名与文件名保持完整。

(defun self/modeline--path-part-initials (part)
  "把单个路径分量 PART 缩成首字母。
隐藏目录保留前导点：单独的 `.` 保持为 `.`，`.config` 缩为 `.c`——
否则 `string-join' 会留下悬空的 `/`。"
  (if (string-prefix-p "." part)
      (let ((rest (string-remove-prefix "." part)))
        (if (string-empty-p rest)
            "."
          (concat "." (substring rest 0 1))))
    (substring part 0 1)))

(defun self/modeline--path-initials (path)
  "把 PATH 的目录部分缩成首字母。
TRAMP 远程前缀原样保留，只缩本地部分。"
  (let* ((remote (or (file-remote-p path) ""))
         (local (or (file-remote-p path 'localname) path))
         (parts (split-string
                 (string-remove-prefix
                  "~/" (abbreviate-file-name (directory-file-name local)))
                 "/" t))
         (short nil))
    (dolist (part parts)
      (push (self/modeline--path-part-initials part) short))
    (concat remote (string-join (nreverse short) "/"))))

;; 状态缓存刷新：全部在事件 hook 里主动更新，渲染时只读内存。

;; flymake 在 Emacs 32 里是内建库但并非预加载；eglot 是第三方包。
;; 两者都用 with-eval-after-load 挂钩子，故在此声明编译期可见的符号。
(declare-function flymake-diagnostic-type "flymake")
(declare-function eglot-current-server "eglot")

(defun self/modeline--project-info ()
  "返回当前 buffer 的 (ROOT NAME) project 缓存。"
  (when (eq self/modeline--project-cache :unknown)
    (setq self/modeline--project-cache
          (when-let* ((project (project-current nil))
                      (root (project-root project)))
            (list root
                  (file-name-nondirectory (directory-file-name root))))))
  self/modeline--project-cache)

(defun self/modeline--reset-project-cache (&rest _)
  "失效当前 buffer 的 project 缓存。"
  (setq self/modeline--project-cache :unknown
        self/modeline--path-cache nil))

(defun self/modeline--refresh-vc-state (&rest _)
  "通过 VC 公开接口刷新当前 buffer 的状态缓存。"
  (setq self/modeline--vc-state-cache
        (when-let* ((backend (and buffer-file-name
                                  (vc-backend buffer-file-name))))
          (vc-state buffer-file-name backend))))

(defun self/modeline--refresh-flymake-counts (&rest _)
  "刷新错误与警告计数。
严重度经 `flymake--severity' 按类型查询：error 级入 ERRORS，
warning 级入 WARNINGS，note/debug 级不计。Flymake 公开 API 没有
「按类型取严重度」的函数，它自己的 mode-line 计数也走这个私有
函数，是本功能唯一能与内置计数对齐的口径。"
  (setq self/modeline--flymake-counts
        (if (bound-and-true-p flymake-mode)
            (let ((errors 0)
                  (warnings 0))
              (dolist (diagnostic (flymake-diagnostics))
                (let ((severity
                       (flymake--severity
                        (flymake-diagnostic-type diagnostic))))
                  (cond
                   ((>= severity (warning-numeric-level :error))
                    (setq errors (1+ errors)))
                   ((>= severity (warning-numeric-level :warning))
                    (setq warnings (1+ warnings))))))
              (list errors warnings))
          '(0 0))))

(defun self/modeline--refresh-eglot-info (&rest _)
  "通过 Eglot 公开接口刷新连接状态缓存（仅记录是否已连接）。
`eglot-current-server' 是「无连接返回 nil」的查询 API，不需要
错误兜底（会报错的是 `eglot--current-server-or-lose'，我们没用它）。"
  (setq self/modeline--eglot-info
        (and (eglot-current-server) t)))

;; ─── 状态段求值与格式化 ───────────────────────────────────────────
;;
;; 每个段函数接收尺寸档位 TIER（wide / medium / narrow / compact），
;; 返回一段带 face 的短字符串，该档位不适用时返回空串。
;; 左段：工程相对路径、文件名、Git 分支、VC 状态、编码、行列号。
;; 右段：Flymake 诊断、Eglot、全局模式信息、Major Mode、电池、时间。

(defun self/modeline--path-segment (tier)
  "返回 TIER 对应的路径段（目录缩写 + 文件夹图标）。"
  (if (or (eq tier 'compact) (not buffer-file-name))
      ""
    (let* ((project (self/modeline--project-info))
           (key (list buffer-file-name project self:modeline-path-max-width)))
      (if (equal key (car-safe self/modeline--path-cache))
          (cdr self/modeline--path-cache)
        (let* ((root (car-safe project))
               (directory (file-name-directory buffer-file-name))
               (path (if (and root (file-in-directory-p buffer-file-name root))
                         (file-relative-name directory root)
                       directory))
               (display (self/modeline--path-initials path))
               (segment
                (if (string-empty-p (or display ""))
                    ""
                  (self/modeline--segment
                   (self/modeline--with-icon
                    (self/modeline--icon "nf-md-folder_open")
                    (truncate-string-to-width
                     display self:modeline-path-max-width 0 nil t))
                   'shadow))))
          (setq self/modeline--path-cache (cons key segment))
          segment)))))

(defun self/modeline--name-segment (tier)
  "返回 TIER 对应的 buffer 名。
compact 档由 major 段独占左段，此处返回空串避免重复。"
  (if (eq tier 'compact)
      ""
    (let ((key (list tier buffer-file-name (buffer-name))))
      (if (equal key (car-safe self/modeline--name-cache))
          (cdr self/modeline--name-cache)
        (let* ((name (if buffer-file-name
                         (file-name-nondirectory buffer-file-name)
                       (buffer-name)))
               (width (cond
                        ((eq tier 'wide) 32)
                        ((eq tier 'medium) 24)
                        (t 18)))
               (segment
                (self/modeline--segment
                 (self/modeline--with-icon
                  (self/modeline--icon "nf-fa-file_o" buffer-file-name)
                  (truncate-string-to-width name width 0 nil t))
                 'font-lock-function-name-face)))
          (setq self/modeline--name-cache (cons key segment))
          segment)))))

(defun self/modeline--branch-segment (tier)
  "返回 TIER 对应的 VCS 分支（从 `vc-mode' 描述串里解析并按对象缓存）。"
  (if (or (eq tier 'compact) (not self:modeline-show-vcs) (not (stringp vc-mode)))
      ""
    (if (eq vc-mode (car-safe self/modeline--branch-cache))
        (cdr self/modeline--branch-cache)
      (let* ((branch
              (save-match-data
                (when (string-match
                       "\\(?:Git\\|Hg\\|SVN\\)[-:]\\([^() ]+\\)" vc-mode)
                  (string-trim (match-string 1 vc-mode)))))
             (seg (if branch
                      (self/modeline--segment
                       (self/modeline--with-icon
                        (self/modeline--icon "nf-md-source_branch") branch)
                       'font-lock-type-face)
                    "")))
        (setq self/modeline--branch-cache (cons vc-mode seg))
        seg))))

(defun self/modeline--vc-cached-segment (state icon-name label face)
  "按 STATE 复用三态常量段，避免每键重拼图标与文本属性。"
  (or (gethash state self/modeline--vc-seg-cache)
      (let ((seg (self/modeline--segment
                  (self/modeline--with-icon
                   (self/modeline--icon icon-name) label)
                  face)))
        (puthash state seg self/modeline--vc-seg-cache)
        seg)))

(defun self/modeline--vc-segment (tier)
  "返回 TIER 对应的 VC 状态（含状态 icon），收敛为三态。
有未保存改动或 VC 状态为编辑类 → edited(warning)；up-to-date →
clean(success)；unregistered → untracked(warning)；其余（含 ignored、
未受版本控制）不显示。"
  (if (or (eq tier 'compact) (not buffer-file-name))
      ""
    (when (eq self/modeline--vc-state-cache :unknown)
      (self/modeline--refresh-vc-state))
    (cond
     ((or (buffer-modified-p)
          (memq self/modeline--vc-state-cache
                '(edited added removed missing conflict
                         needs-merge needs-update)))
      (self/modeline--vc-cached-segment
       'edited "nf-md-pencil" "edited" 'warning))
     ((eq self/modeline--vc-state-cache 'up-to-date)
      (self/modeline--vc-cached-segment
       'clean "nf-md-check_circle" "clean" 'success))
     ((eq self/modeline--vc-state-cache 'unregistered)
      (self/modeline--vc-cached-segment
       'untracked "nf-md-help_circle" "untracked" 'warning))
     (t ""))))

(defun self/modeline--coding-pair ()
  "返回当前编码的 (STANDARD-SEG . IDEA-SEG) 缓存对。"
  (let* ((cs (or buffer-file-coding-system 'undecided))
         (cached (gethash cs self/modeline--coding-cache)))
    (or cached
        (let* ((label (upcase (symbol-name
                               (or (coding-system-base cs) 'undecided))))
               (pair (cons (self/modeline--segment
                            (self/modeline--with-icon
                             (self/modeline--icon "nf-md-lock") label)
                            'font-lock-string-face)
                           (self/modeline--segment label 'shadow))))
          (puthash cs pair self/modeline--coding-cache)
          pair))))

(defun self/modeline--coding-segment (tier)
  "返回 TIER 对应的文件编码（wide/medium 显示）。"
  (if (memq tier '(wide medium))
      (car (self/modeline--coding-pair))
    ""))

(defun self/modeline--location-segment (tier)
  "返回 TIER 对应的行列坐标 (%l,%c)。compact 档不显示。
位置按 `self/modeline--target-window' 的 point 求值，并按窗口/点位/修改
计数缓存，非移动命令与每秒 tick 零开销复用。"
  (if (eq tier 'compact)
      ""
    (let* ((win self/modeline--target-window)
           (pt (window-point win))
           (tick (buffer-chars-modified-tick))
           (cache self/modeline--loc-cache))
      (if (and cache
               (eq win (aref cache 0))
               (eql pt (aref cache 1))
               (eql tick (aref cache 2))
               (eq 'standard (aref cache 3)))
          (aref cache 4)
        (let ((seg (self/modeline--segment
                    (self/modeline--with-icon
                     (self/modeline--icon "nf-md-map_marker")
                     (format "(%s)" (format-mode-line "%l,%c" nil win)))
                    'shadow)))
          (setq self/modeline--loc-cache (vector win pt tick 'standard seg))
          seg)))))

(defun self/modeline--diagnostics-segment (tier)
  "返回 TIER 对应的 Flymake 诊断计数（wide/medium 显示），按状态缓存。"
  (if (and (memq tier '(wide medium))
           (bound-and-true-p flymake-mode))
      (let ((errors (car self/modeline--flymake-counts))
            (warnings (cadr self/modeline--flymake-counts))
            (cache self/modeline--diag-cache))
        (if (and cache
                 (eq tier (aref cache 0))
                 (eql errors (aref cache 1))
                 (eql warnings (aref cache 2)))
            (aref cache 3)
          (let* ((icon-name (cond
                             ((> errors 0)   "nf-md-times_circle")
                             ((> warnings 0) "nf-md-alert")
                             (t              "nf-md-check_circle")))
                 (text (if (eq tier 'wide)
                           (format "E:%d W:%d" errors warnings)
                         (format "%d:%d" errors warnings)))
                 (face (cond
                        ((> errors 0)   'error)
                        ((> warnings 0) 'warning)
                        (t              'success)))
                 (seg (self/modeline--segment
                       (self/modeline--with-icon
                        (self/modeline--icon icon-name) text)
                       face)))
            (setq self/modeline--diag-cache (vector tier errors warnings seg))
            seg)))
    ""))

(defun self/modeline--eglot-segment (tier)
  "返回 TIER 对应的 Eglot 连接状态（wide 档带名称，wide/medium 显示）。"
  (if (and (memq tier '(wide medium)) self/modeline--eglot-info)
      (or (gethash tier self/modeline--eglot-seg-cache)
          (let ((seg (self/modeline--segment
                      (self/modeline--with-icon
                       (self/modeline--icon "nf-md-server_network")
                       (if (eq tier 'wide) "eglot ●" "●"))
                      'success)))
            (puthash tier seg self/modeline--eglot-seg-cache)
            seg))
    ""))

(defun self/modeline--state-segment ()
  "返回 Emacs 活态徽章：宏录制、窄化、多光标与实时选区统计。
未激活任何状态时只做 4 次 O(1) 布尔判断并返回空串，零视觉噪音、零开销。"
  (let (parts)
    (when defining-kbd-macro
      (push (self/modeline--segment "● REC" 'error) parts))
    (when (buffer-narrowed-p)
      (push (self/modeline--segment
             (self/modeline--with-icon
              (self/modeline--icon "nf-md-arrow_collapse_vertical")
              "窄化")
             'warning)
            parts))
    (when (and (bound-and-true-p multiple-cursors-mode)
               (fboundp 'mc/num-cursors))
      (push (self/modeline--segment
             (format "×%d光标" (mc/num-cursors))
             'font-lock-keyword-face)
            parts))
    (when (use-region-p)
      (let* ((beg (region-beginning))
             (end (region-end))
             (chars (- end beg))
             (label (if (<= chars 100000)
                        (format "选 %d行/%d字" (count-lines beg end) chars)
                      (format "选 %d字" chars))))
        (push (self/modeline--segment label 'font-lock-constant-face) parts)))
    (if parts
        (string-join (nreverse parts) " ")
      "")))

(defun self/modeline--global-segment (tier)
  "返回 TIER 对应的全局状态字符串（compact 档不显示）。
滤掉 `battery-mode-line-string' 和 `display-time-string'，避免与本
模块自定义的电池段、时间段重复；过滤后为空时跳过 `format-mode-line'。"
  (if (or (eq tier 'compact) (null global-mode-string))
      ""
    (let* ((items (if (listp global-mode-string)
                      global-mode-string
                    (list global-mode-string)))
           (filtered nil))
      (dolist (item items)
        (unless (or (null item)
                    (equal item "")
                    (memq item '(battery-mode-line-string
                                 display-time-string)))
          (push item filtered)))
      (if (null filtered)
          ""
        (let ((text (string-trim (format-mode-line (nreverse filtered)))))
          (if (string-empty-p text) "" text))))))

(defun self/modeline--major-segment ()
  "major mode 段（带 icon），按 `major-mode' 符号缓存。
本段不接收 TIER：compact 档放左段压轴，其余档放右段，由
`self/modeline--render' 分流。"
  (or (gethash major-mode self/modeline--major-cache)
      (let ((seg (self/modeline--segment
                  (self/modeline--with-icon
                   (self/modeline--icon "nf-md-code_tags")
                   (symbol-name major-mode))
                  'font-lock-keyword-face)))
        (puthash major-mode seg self/modeline--major-cache)
        seg)))

(defun self/modeline--battery-segment (tier)
  "返回 wide 档电池状态（按电量百分比着色，按原始串缓存）。
依赖 `display-battery-mode' 填充 `battery-mode-line-string'。"
  (if (and (eq tier 'wide) (stringp battery-mode-line-string))
      (if (eq battery-mode-line-string (car-safe self/modeline--battery-cache))
          (cdr self/modeline--battery-cache)
        (let* ((raw (string-trim battery-mode-line-string))
               (percent (save-match-data
                          (when (string-match "\\([0-9]+\\)%" raw)
                            (string-to-number (match-string 1 raw)))))
               (face (cond
                      ((not percent) 'font-lock-doc-face)
                      ((>= percent 50) 'success)
                      ((>= percent 20) 'warning)
                      (t 'error)))
               (seg (if (string-empty-p raw)
                        ""
                      (self/modeline--segment
                       (self/modeline--with-icon
                        (self/modeline--icon "nf-md-battery")
                        raw)
                       face))))
          (setq self/modeline--battery-cache
                (cons battery-mode-line-string seg))
          seg))
    ""))

(defun self/modeline--time-segment (tier)
  "返回非 compact 档时间（wide 档显示到秒），按整秒缓存复用。"
  (if (and self:modeline-show-time (not (eq tier 'compact)))
      (let ((sec (time-convert nil 'integer)))
        (unless (eql sec self/modeline--time-sec)
          (let ((clock (self/modeline--icon "nf-md-clock"))
                (wide-str (format-time-string "%H:%M:%S")))
            (setq self/modeline--time-sec sec
                  self/modeline--time-wide-seg
                  (self/modeline--segment
                   (self/modeline--with-icon clock wide-str)
                   'font-lock-string-face)
                  self/modeline--time-short-seg
                  (self/modeline--segment
                   (self/modeline--with-icon clock (substring wide-str 0 5))
                   'font-lock-string-face))))
        (if (eq tier 'wide)
            self/modeline--time-wide-seg
          self/modeline--time-short-seg))
    ""))

;; ─── 核心渲染与自适应对齐 ─────────────────────────────────────────

(defconst self/modeline--minibuffer " *Minibuf-0*"
  "状态行的承载 buffer；minibuffer 空闲时其内容即 echo area 的显示。")

(defconst self/modeline--display-table
  (let ((dt (make-display-table)))
    (set-display-table-slot dt 'truncation ?\s)
    dt)
  "`*Minibuf-0*' 的 display table：截断标记改为空格，溢出静默裁剪。")


(defun self/modeline--usable-width (frame)
  "返回 FRAME 的 echo area 可用列数。
对 GUI 与 TTY 统一减一列：内容一旦恰好写满窗口宽，行尾位置就会溢出
——GUI 在右 fringe 画溢出箭头，TTY 在末列画截断符号；状态行右段永远
贴右缘，必中这个标记，留出一列即可根治。"
  (1- (window-total-width (minibuffer-window frame))))

(defun self/modeline--standard-left (tier)
  "返回标准布局左段内容：有短消息时顶替常规信息，否则按 TIER 拼文件信息。"
  (or self/modeline--message
      (self/modeline--join
       (self/modeline--state-segment)
       (self/modeline--path-segment tier)
       (self/modeline--name-segment tier)
       (self/modeline--branch-segment tier)
       (self/modeline--vc-segment tier)
       (self/modeline--coding-segment tier)
       (self/modeline--location-segment tier)
       (when (eq tier 'compact)
         (self/modeline--major-segment)))))

(defun self/modeline--standard-right (tier)
  "按 TIER 拼标准布局右段的系统状态段。"
  (self/modeline--join
   (self/modeline--diagnostics-segment tier)
   (self/modeline--eglot-segment tier)
   (self/modeline--global-segment tier)
   (unless (eq tier 'compact)
     (self/modeline--major-segment))
   (self/modeline--battery-segment tier)
   (self/modeline--time-segment tier)))

(defun self/modeline--align-gap (pad right-width)
  "返回把右段贴右缘的 align-to 空格串，留白为 PAD、右段宽 RIGHT-WIDTH。"
  (propertize " " 'display
              (list 'space :align-to
                    (list '- 'right (+ pad right-width)))))

(defun self/modeline--right-width (right)
  "返回右段 RIGHT 的显示列宽，字符串相同时直接命中缓存跳过 `string-width'。"
  (if (equal right (car-safe self/modeline--right-w-cache))
      (cdr self/modeline--right-w-cache)
    (let ((w (string-width right)))
      (setq self/modeline--right-w-cache (cons right w))
      w)))

(defun self/modeline--fit-left (left left-max)
  "左段 LEFT 超出 LEFT-MAX 列时截断。
不含短消息且字符数×2 不超上限时（单字符显示宽恒 ≤2），跳过昂贵的
`string-width' 扫描直接返回。"
  (if (and (null self/modeline--message)
           (<= (* 2 (length left)) left-max))
      left
    (if (> (string-width left) left-max)
        (truncate-string-to-width left (max 1 left-max) nil nil t)
      left)))

(defun self/modeline--render-standard (width pad)
  "渲染 Starship 状态行：左段文件信息在前，右段系统状态贴右缘。
WIDTH 与 PAD 的单位是列；调用方已切入目标窗口的 buffer 并设好
`self/modeline--target-window'。"
  (let* ((tier (self/modeline-tier self/modeline--target-window))
         (left (concat (make-string pad ?\s)
                       (self/modeline--standard-left tier)))
         (right (self/modeline--standard-right tier))
         (right-w (self/modeline--right-width right))
         (left-max (- width pad right-w)))
    ;; 放不下时宁可截左段（右段是常驻系统状态，优先级更高）。
    (concat (self/modeline--fit-left left left-max)
            (self/modeline--align-gap pad right-w)
            right)))

(defun self/modeline--idea-location ()
  "IDEA 状态栏的「行:列」，按窗口/点位/修改计数缓存。"
  (let* ((win self/modeline--target-window)
         (pt (window-point win))
         (tick (buffer-chars-modified-tick))
         (cache self/modeline--loc-cache))
    (if (and cache
             (eq win (aref cache 0))
             (eql pt (aref cache 1))
             (eql tick (aref cache 2))
             (eq 'idea (aref cache 3)))
        (aref cache 4)
      (let ((seg (self/modeline--segment
                  (format-mode-line "%l:%c" nil win) 'shadow)))
        (setq self/modeline--loc-cache (vector win pt tick 'idea seg))
        seg))))

(defun self/modeline--idea-eol ()
  "IDEA 状态栏的换行符：LF / CRLF / CR。编码未决时返回空串。"
  (let ((type (coding-system-eol-type buffer-file-coding-system)))
    (cond ((eq type 0) self/modeline--eol-lf)
          ((eq type 1) self/modeline--eol-crlf)
          ((eq type 2) self/modeline--eol-cr)
          (t ""))))

(defun self/modeline--idea-indent ()
  "IDEA 状态栏的缩进：空格数，或 Tab。"
  (if indent-tabs-mode
      self/modeline--indent-tab
    (or (gethash tab-width self/modeline--idea-indent-cache)
        (let ((seg (self/modeline--segment (number-to-string tab-width) 'shadow)))
          (puthash tab-width seg self/modeline--idea-indent-cache)
          seg))))

(defun self/modeline--idea-coding ()
  "IDEA 状态栏的编码名，不带图标。"
  (cdr (self/modeline--coding-pair)))

(defun self/modeline--idea-major ()
  "IDEA 状态栏右端的语言名，用 mode-name 的短标签（按模式缓存）。"
  (let ((cache self/modeline--idea-major-cache))
    (if (and cache
             (eq major-mode (aref cache 0))
             (equal mode-name (aref cache 1)))
        (aref cache 2)
      (let ((seg (self/modeline--segment
                  (format-mode-line mode-name nil self/modeline--target-window)
                  'shadow)))
        (setq self/modeline--idea-major-cache (vector major-mode mode-name seg))
        seg))))

(defun self/modeline--render-idea (width pad)
  "按 IDEA New UI 拼一条状态行。WIDTH 与 PAD 的单位是列。
调用方已经切到目标窗口的 buffer，并设好 `self/modeline--target-window'。"
  (let* ((left (concat (make-string pad ?\s)
                       (or self/modeline--message
                           (self/modeline--join-plain
                            (self/modeline--state-segment)
                            (self/modeline--diagnostics-segment 'wide)
                            (self/modeline--branch-segment 'wide)))))
         (right (self/modeline--join-plain
                 (self/modeline--idea-location)
                 (self/modeline--idea-eol)
                 (self/modeline--idea-indent)
                 (self/modeline--idea-coding)
                 (self/modeline--eglot-segment 'medium)
                 (self/modeline--idea-major)))
         (right-w (self/modeline--right-width right))
         (left-max (- width pad right-w)))
    (concat (self/modeline--fit-left left left-max)
            (self/modeline--align-gap pad right-w)
            right)))

(defun self/modeline--render (&optional window)
  "渲染状态行。布局由 `self:modeline-layout' 选择。
标准布局的段落说明见 `self/modeline--render-standard'。"
  (let* ((window (or window self/modeline--target-window (selected-window)))
         (self/modeline--target-window window)
         (width (self/modeline--usable-width (window-frame window)))
         (pad (max 1 self:modeline-padding)))
    (with-current-buffer (window-buffer window)
      (if (eq self:modeline-layout 'idea)
          (self/modeline--render-idea width pad)
        (self/modeline--render-standard width pad)))))

(defun self/modeline--apply-base-face (text)
  "给 TEXT 中无 face 的区域补上 minibuffer-line 基 face。
等价于 `format-mode-line' 的 FACE 参数合并语义：已有 face 的段文本保持
不变，无 face 文本（留白、分隔符、图标）继承 minibuffer-line。
逐段用 `next-single-property-change' 跳到下一个 face 边界，避免逐字符
扫描整行（这是每 tick 都跑的路径）。"
  (let ((pos 0)
        (len (length text)))
    (while (< pos len)
      (let ((next (next-single-property-change pos 'face text len)))
        (unless (get-text-property pos 'face text)
          (add-face-text-property pos next 'minibuffer-line nil text))
        (setq pos next))))
  text)

;; ─── 刷新调度与底栏集成 ───────────────────────────────────────────

(defun self/modeline--write-minibuffer-line (raw-text)
  "把 RAW-TEXT 写入 `self/modeline--minibuffer'，内容未变时跳过重写。
通过比对 `buffer-modified-tick' 与上次写入前的原始串，省去每次刷新
复制整行 `(buffer-string)' 及重复补 base face；若外部代码改动了
`*Minibuf-0*'，tick 变化会自动触发重写，不会漏刷。"
  (with-current-buffer (get-buffer-create self/modeline--minibuffer)
    (unless (eq buffer-display-table self/modeline--display-table)
      (setq buffer-display-table self/modeline--display-table))
    (unless (and (eql (buffer-modified-tick) self/modeline--last-tick)
                 (equal-including-properties raw-text self/modeline--last-raw-text))
      (let ((final (self/modeline--apply-base-face (copy-sequence raw-text))))
        (with-silent-modifications
          (erase-buffer)
          (insert final))
        (setq self/modeline--last-raw-text raw-text
              self/modeline--last-tick (buffer-modified-tick))))))

(defun self/modeline--reset-minibuffer-window (mw)
  "把显示底栏的窗口 MW 恢复为 1 行高，并清零滚动偏移。"
  (when (eq (window-buffer mw)
            (get-buffer self/modeline--minibuffer))
    (when (> (window-total-height mw) 1)
      (window-resize mw (- 1 (window-total-height mw))))
    (unless (zerop (window-hscroll mw))
      (set-window-hscroll mw 0))
    (unless (zerop (window-vscroll mw))
      (set-window-vscroll mw 0))))

(defun self/modeline-refresh (&optional frame)
  "把状态行写入 `self/modeline--minibuffer'，内容有变化才重写并置位 redisplay。

FRAME 缺省为选中 frame；挂在 `window-size-change-functions' 上时会传入
尺寸变化的 frame，使 TTY resize、分屏后的右缘对齐立即重算。
整体包 `condition-case'：挂在钩子上的函数一旦抛错会被 Emacs 自动卸载，
刷新函数被移出钩子后状态行会静默停摆——这正是「底栏莫名消失」的路径。
minibuffer 激活期间不刷新：此时底栏是输入区，退出后由 post-command
与每秒 tick 恢复。"
  (when (bound-and-true-p minibuffer-line-mode)
    (condition-case nil
        (unless (active-minibuffer-window)
          (let* ((frame (or frame (selected-frame)))
                 (mw (minibuffer-window frame))
                 (self/modeline--target-window
                  (frame-selected-window frame))
                 (self/modeline--rendering t)
                 (raw-text (self/modeline--render)))
            (self/modeline--write-minibuffer-line raw-text)
            (self/modeline--reset-minibuffer-window mw)))
      (error nil))))

(defun self/modeline--tick ()
  "每秒兜底：重渲染状态行，短消息并入满 4 秒后撤下左半。
刻意用普通 timer 而非 repeat 型 idle timer：后者每个空闲周期只触发一次
（timer.el 重调度后置 `timer--triggered'，要等下次输入事件才复位），
daemon 无键盘输入时空闲周期无限长，idle timer 实际等同失效。"
  (self/modeline-refresh)
  (when (and self/modeline--message
             (or (null self/modeline--message-time)
                 (>= (float-time
                      (time-subtract nil self/modeline--message-time))
                     4)))
    (setq self/modeline--message nil
          self/modeline--message-time nil)
    (self/modeline-refresh)))

(use-package minibuffer-line
  :custom (minibuffer-line-refresh-interval 30)
  :config
  ;; :inherit 置 nil 彻底切断对 mode-line-inactive 底色的继承，
  ;; 使 minibuffer-line 完全融入 echo area 背景，消除字符边框与底色色差。
  (set-face-attribute 'minibuffer-line nil :inherit nil :box nil)
  (self/modeline--ensure-frame-faces)
  (minibuffer-line-mode 1)
  ;; minibuffer-line 有自己那条 30 秒刷新线，若留着它，底栏与 mode-line 会
  ;; 各画一遍：两条线共用同一套 tick 与请求级缓存变量，却从两个入口进来，
  ;; 缓存的清理时机对不上（`self/modeline-refresh' 靠置位
  ;; `self/modeline--rendering' 让重入直接返回）。
  ;; `:override' 整个换掉它的更新函数，是为了让整条底栏只有一个写入口——
  ;; 官方那个实现无参，我们这个接受可选 FRAME（resize 钩子要传）。
  (advice-add 'minibuffer-line--update :override #'self/modeline-refresh)
  (add-hook 'post-command-hook #'self/modeline-refresh)
  (add-hook 'window-size-change-functions #'self/modeline-refresh)
  (add-hook 'window-state-change-hook #'self/modeline-refresh)
  (cancel-function-timers #'self/modeline--tick)
  (run-with-timer 1 1 #'self/modeline--tick))

;; ─── 消息接管与事件防御 ───────────────────────────────────────────

;; Platform: tty
(defun self/modeline--tooltip-hide (orig &rest args)
  "TTY 下 tooltip-hide 的 `(message \"\")` 在无消息可清时跳过。
GUI 分支、有消息可清、或 minibuffer 活动时照原样执行。
TTY 里点击/滚轮会触发 `tooltip-hide'，那次空 message 会清空整条
底栏造成闪烁，这里直接返回 t 表示「已处理」。"
  (if (or (display-graphic-p)
          (current-message)
          (active-minibuffer-window))
      (apply orig args)
    (tooltip-cancel-delayed-tip)
    t))

(advice-add 'tooltip-hide :around #'self/modeline--tooltip-hide)

(defun self/modeline--handle-message (text)
  "把短消息 TEXT 并入状态行左半，返回 t 表示已接管。
超过半宽、非字符串/空串/多行消息、minibuffer 活动期与渲染期返回 nil，
交回 Emacs 默认的整行显示。整体包 `condition-case'：本函数在 `message'
调用路径上，抛错会波及发消息的业务代码，还会被移出 set-message-functions。"
  (condition-case nil
      (when (and (bound-and-true-p minibuffer-line-mode)
                 (stringp text)
                 (not (string-empty-p text))
                 (not self/modeline--rendering)
                 (not (active-minibuffer-window))
                 (not (string-search "\n" text))
                 (let ((w (string-width text)))
                   (and (> w 0)
                        (<= w (/ (window-total-width (minibuffer-window)) 2)))))
        (setq self/modeline--message text
              self/modeline--message-time (current-time))
        (self/modeline-refresh)
        t)
    (error nil)))

(defun self/modeline--clear-message ()
  "撤下左半的短消息。
两个触发点：`pre-command-hook' 对齐 echo area 的清除时机（下一个输入
事件）；`self/modeline--tick' 兜住长时间无输入的情况（并入满 4 秒）。"
  (when self/modeline--message
    (setq self/modeline--message nil
          self/modeline--message-time nil)
    (self/modeline-refresh)))

(add-to-list 'set-message-functions #'self/modeline--handle-message t)
(add-hook 'pre-command-hook #'self/modeline--clear-message)

;; 数据源挂钩：诊断、Eglot、VC、project 变化时更新 buffer-local 缓存，
;; 渲染路径只读内存。
(with-eval-after-load 'flymake
  (add-hook 'flymake-after-diagnostics-hook
            #'self/modeline--refresh-flymake-counts)
  (add-hook 'flymake-mode-hook
            #'self/modeline--refresh-flymake-counts))

(with-eval-after-load 'eglot
  (add-hook 'eglot-managed-mode-hook #'self/modeline--refresh-eglot-info)
  (add-hook 'eglot-server-initialized-hook
            #'self/modeline--refresh-eglot-info))

(add-hook 'find-file-hook #'self/modeline--refresh-vc-state)
(add-hook 'after-save-hook #'self/modeline--refresh-vc-state)
(add-hook 'after-revert-hook #'self/modeline--refresh-vc-state)
(add-hook 'after-save-hook #'self/modeline--reset-project-cache)
(add-hook 'after-change-major-mode-hook #'self/modeline--reset-project-cache)

(display-battery-mode 1)

(provide 'self-modeline)
;;; self-modeline.el ends here
