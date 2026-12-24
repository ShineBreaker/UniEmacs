;;; self-discover.el --- Emacs 独门特性发现层：窄化/寄存器/宏/矩形/间接缓冲/Ediff -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: standard
;; Requires: self-keys（`self/bind'、`self/declare-binding-group'）
;; Packages: 无（本模块只做内建机制的显式化，零第三方依赖）
;;
;; standard 档的目标体验是「把 Emacs 当 Emacs 用」：让用户学到并掌握其它
;; 编辑器里没有同构物的机制——窄化（Narrowing）、寄存器、矩形编辑、
;; 键盘宏、间接缓冲、Sexp 结构化编辑、Ediff、hi-lock、递归
;; minibuffer……这些命令大多有内建键位，但入口深埋且无中文提示，
;; 新手根本意识不到它们存在。
;;
;; 本模块做两件事：
;;
;;   1. *再声明*：对内建键位用 `self/bind' 按「同键、同命令」原样再
;;      登记一遍。行为零变化（写入的目标与默认绑定相同，幂等），换来
;;      的是 Which-key 中文提示与 `self:binding-spec' 条目——帮助页
;;      只认这张表，不登记的内建键位在 <f1> ? 速查表里等于不存在。
;;      查重闸只拦本配置内部的重复声明，对 Emacs 出厂键位不生效。
;;   2. *补齐*：少数值得默认打开的行为开关（标记环连按、kill-ring
;;      去重、递归 minibuffer、解除 disabled 限制），以及缺默认键位的
;;      新绑定（C-x C-k i、C-x 4 n、C-x n t 等）。
;;
;; ─── 为什么是一个独立模块而不是并进 self-editing ─────────────────────
;;
;; self-editing 是四档共用底座（minimal 也加载），它的内容是「编辑就该
;; 有的基础体感」；本模块是「按 Emacs 语义重学一遍」的选修面，只被
;; standard 档勾选。合进去会让 minimal 背上它不需要的键位面。
;;
;; ─── 使用指引 ────────────────────────────────────────────────────────
;;
;; · <f1> ? 打开快捷键帮助页，本模块贡献的分组：窄化、寄存器与矩形、
;;   键盘宏、结构化编辑、求值、比较与差异。
;; · 窄化中的 buffer 状态由 mode-line 的 `mode-line-modes' 段给出
;;   Narrow 标志；恢复永远是 C-x n w，忘路时先按它。
;; · 宏持久化三步：C-x C-k n 命名 → C-x C-k i 生成 Lisp 定义 →
;;   把输出贴进自己的配置（<f1> f insert-kbd-macro 看细节）。
;; · 无键位的独门功能集中提示在 data/help-zh.el 的导读段：Wdired
;;   （Dired 里 C-x C-q 把文件名当文本改）、occur-edit（Occur 结果页
;;   按 e 直接编辑回写）、undo-in-region（有选区时 undo 只撤销选区）、
;;   repeat-complex-command（C-x ESC ESC 回放复杂命令）。

;;; Code:

(declare-function self/bind "self-keys"
                  (key target description group &rest properties))
(declare-function self/declare-binding-group "self-keys" (key description))
(declare-function describe-repeat-maps "repeat")

;; 懒加载库里的变量就近声明（不带值），消除 byte-compile 自由变量告警。
(defvar apropos-do-all)
(defvar dired-dwim-target)
(defvar wdired-allow-to-change-permissions)
(defvar ediff-window-setup-function)

;; ─── 值得默认打开的内建开关 ────────────────────────────────────────
;;
;; 每项一行一注：这几个变量定义在懒加载库里，直接 setq 先占住值，
;; 库加载时 defcustom 遇到已绑定的变量不会覆盖（defvar 语义）。

(setq set-mark-command-repeat-pop t           ; C-u C-SPC 后连按 C-SPC 继续弹标记环
      kill-do-not-save-duplicates t           ; kill-ring 不收重复条目
      save-interprogram-paste-before-kill t   ; 系统剪贴板内容入环后再被覆盖
      apropos-do-all t                        ; C-h a 搜索全部符号而非仅命令
      enable-recursive-minibuffers t          ; minibuffer 里允许再开 minibuffer
      dired-dwim-target t                     ; 双 Dired 窗口时拷贝/移动目标自动为对面
      wdired-allow-to-change-permissions t    ; Wdired 里可直接改权限位
      ediff-window-setup-function 'ediff-setup-windows-plain) ; Ediff 单帧三窗，不弹控制 frame

;; 递归 minibuffer 打开后，深度指示让「当前在几层」可见（Emacs 28+ 内建）。
(minibuffer-depth-indicate-mode 1)

;; Emacs 出厂把「容易吓到新手」的命令标成 disabled——首次执行会弹确认。
;; 本档面向学习，确认一次后它们就该静默可用，故直接摘除标记。
(dolist (command '(narrow-to-region narrow-to-page
                   upcase-region downcase-region
                   scroll-left scroll-right))
  (put command 'disabled nil))

;; ─── 窄化（Narrowing）── C-x n ────────────────────────────────────
;;
;; 把 buffer 暂时收窄到选区/函数/页来专注编辑，其余文本隐身但完好。
;; C-x n t 是本模块新增的 DWIM 开关：已窄化则恢复，有选区收窄到选区，
;; 否则收窄到当前函数。窄化期间顶部 header-line 浮现柔和聚焦提示条，
;; 明确标出隐藏行数并提供一键点击恢复，彻底消除新手「内容去哪了」的不安。

(self/declare-binding-group "C-x n" "窄化 (Narrowing)")

(defvar-local self/narrow--saved-header nil
  "窄化前保存的 `header-line-format'，恢复全缓冲时原样还原。")
(defvar-local self/narrow--header-active nil
  "当前 buffer 是否已挂上窄化聚焦提示条。")
(defvar-local self/narrow--banner-bounds nil
  "上次构造窄化顶栏时的 `(point-min point-max . buffer-chars-modified-tick)'。")
(defvar-local self/narrow--banner-string ""
  "缓存好的窄化聚焦顶栏静态串，redisplay 直接读取，零扫描、零分配。")

(defconst self/narrow--banner-map
  (let ((map (make-sparse-keymap)))
    (define-key map [header-line mouse-1] #'self/widen)
    map)
  "窄化聚焦顶栏恢复按钮共用的静态键图。")

(defun self/narrow--build-banner ()
  "一次性计算当前窄化范围的聚焦顶栏字符串（不在 redisplay 中调用）。"
  (let* ((pmin (point-min))
         (pmax (point-max))
         (beg-line (line-number-at-pos pmin t))
         (end-line (line-number-at-pos pmax t))
         (total (save-restriction
                  (widen)
                  (line-number-at-pos (point-max) t)))
         (hidden (max 0 (- total (1+ (- end-line beg-line))))))
    (concat
     (propertize "  ◈ 窄化聚焦 " 'face '(:inherit warning :weight bold))
     (propertize (format "第 %d–%d 行 · 其余 %d 行已安全隐藏  "
                         beg-line end-line hidden)
                 'face 'shadow)
     (propertize "[恢复全缓冲 C-x n w]"
                 'face '(:inherit link :weight bold)
                 'mouse-face 'highlight
                 'local-map self/narrow--banner-map
                 'help-echo "点击或按 C-x n w 恢复完整缓冲区"))))

(defun self/narrow--sync-banner (&rest _)
  "同步窄化聚焦顶栏；未窄化时仅做一次 O(1) 布尔判断即返回。
不依赖对 C 原语 `narrow-to-region'/`widen' 挂 advice（字节编译后会生成
直调字节码绕过 advice），改为在命令入口与 `post-command-hook' 同步状态，
并把顶栏缓存成静态字符串，彻底消除 redisplay 期扫描与分配。"
  (if (buffer-narrowed-p)
      (let ((sig (list (point-min) (point-max) (buffer-chars-modified-tick))))
        (unless (and self/narrow--header-active
                     (equal sig self/narrow--banner-bounds))
          (unless self/narrow--header-active
            (setq self/narrow--saved-header header-line-format
                  self/narrow--header-active t))
          (setq self/narrow--banner-bounds sig
                self/narrow--banner-string (self/narrow--build-banner)
                header-line-format self/narrow--banner-string)))
    (when self/narrow--header-active
      (setq header-line-format self/narrow--saved-header
            self/narrow--saved-header nil
            self/narrow--header-active nil
            self/narrow--banner-bounds nil
            self/narrow--banner-string ""))))

(add-hook 'post-command-hook #'self/narrow--sync-banner)

(defun self/widen ()
  "恢复全缓冲并立即撤下窄化聚焦顶栏。
交互命令：M-x self/widen，也绑在 C-x n w 与聚焦顶栏点击按钮。"
  (interactive)
  (widen)
  (self/narrow--sync-banner))

(defun self/narrow-dwim ()
  "窄化/恢复切换：已窄化则恢复；有选区收窄到选区；否则收窄到当前函数。
交互命令：M-x self/narrow-dwim，也绑在 C-x n t。"
  (interactive)
  (cond
   ((buffer-narrowed-p) (widen))
   ((use-region-p) (narrow-to-region (region-beginning) (region-end)))
   (t (narrow-to-defun)))
  (self/narrow--sync-banner))

(self/bind "C-x n n" #'narrow-to-region "窄化到选区" "窄化")
(self/bind "C-x n d" #'narrow-to-defun "窄化到函数" "窄化")
(self/bind "C-x n w" #'self/widen "恢复全缓冲" "窄化")
(self/bind "C-x n p" #'narrow-to-page "窄化到页" "窄化")
(self/bind "C-x n g" #'goto-line-relative "窄化内跳行" "窄化")
(self/bind "C-x n t" #'self/narrow-dwim "窄化/恢复切换" "窄化")

;; ─── 寄存器 / 矩形 / 书签 ─── C-x r 与 C-x SPC ─────────────────────
;;
;; 寄存器是 Emacs 的「命名剪贴板 + 快照箱」：文本、位置、窗口布局、
;; Frame 布局各存一格，C-x r SPC 存位置 / C-x r j 跳回是最常用的对儿。
;; 书签是带名字的持久化位置（跨会话）；矩形编辑把选区换成「列块」，
;; C-x SPC 进入矩形选区后 C-w/M-w/粘贴全部按块操作。

(self/declare-binding-group "C-x r" "寄存器 / 矩形 / 书签")

(self/bind "C-x r SPC" #'point-to-register "存光标位置到寄存器" "寄存器与矩形")
(self/bind "C-x r j" #'jump-to-register "跳到寄存器" "寄存器与矩形")
(self/bind "C-x r s" #'copy-to-register "存选区到寄存器" "寄存器与矩形")
(self/bind "C-x r i" #'insert-register "插入寄存器内容" "寄存器与矩形")
(self/bind "C-x r n" #'number-to-register "存数字到寄存器" "寄存器与矩形")
(self/bind "C-x r F" #'file-to-register "存文件位置到寄存器" "寄存器与矩形")
(self/bind "C-x r w" #'window-configuration-to-register "存窗口布局到寄存器" "寄存器与矩形")
(self/bind "C-x r f" #'frameset-to-register "存 Frame 布局到寄存器" "寄存器与矩形")
(self/bind "C-x r r" #'copy-rectangle-to-register "存矩形到寄存器" "寄存器与矩形")
(self/bind "C-x r m" #'bookmark-set "设置书签" "寄存器与矩形")
(self/bind "C-x r b" #'bookmark-jump "跳转书签" "寄存器与矩形")
(self/bind "C-x r l" #'bookmark-bmenu-list "书签列表" "寄存器与矩形")
(self/bind "C-x SPC" #'rectangle-mark-mode "矩形选区开关" "寄存器与矩形")
(self/bind "C-x r t" #'string-rectangle "矩形填充/替换" "寄存器与矩形")
(self/bind "C-x r k" #'kill-rectangle "矩形剪切" "寄存器与矩形")
(self/bind "C-x r y" #'yank-rectangle "矩形粘贴" "寄存器与矩形")
(self/bind "C-x r o" #'open-rectangle "矩形右侧开空白" "寄存器与矩形")
(self/bind "C-x r c" #'clear-rectangle "矩形清空" "寄存器与矩形")
(self/bind "C-x r N" #'rectangle-number-lines "矩形行编号" "寄存器与矩形")

;; ─── 键盘宏 ─── F3/F4、C-x ( 系与 C-x C-k ─────────────────────────
;;
;; 键盘宏把一串操作录下来重放：F3 开始录、F4 结束或回放是最顺手的入口，
;; C-x ( / C-x ) / C-x e 是 Emacs 经典三键。C-x C-k 前缀下有整棵宏树：
;; 编辑、命名、对选区逐行执行、执行中交互确认，以及把宏写成 Lisp 持久化。
;;
;; C-x C-k 的子 keymap 是懒加载占位符号，往里写新键（C-x C-k i）会先
;; 拉起 kmacro.el；显式 require 把这次加载摆在明面上，也让
;; kmacro-edit-lossage 等名字在 byte-compile 期可解析。
(require 'kmacro)

(self/declare-binding-group "C-x C-k" "键盘宏")

(self/bind "<f3>" #'kmacro-start-macro-or-insert-counter "宏：开始录制/插计数" "键盘宏")
(self/bind "<f4>" #'kmacro-end-or-call-macro "宏：结束/回放" "键盘宏")
(self/bind "C-x (" #'kmacro-start-macro "开始录制宏" "键盘宏")
(self/bind "C-x )" #'kmacro-end-macro "结束录制宏" "键盘宏")
(self/bind "C-x e" #'kmacro-end-and-call-macro "结束并回放宏" "键盘宏")
(self/bind "C-x q" #'kbd-macro-query "宏执行中交互确认" "键盘宏")
(self/bind "C-x C-k e" #'edit-kbd-macro "编辑宏" "键盘宏")
(self/bind "C-x C-k l" #'kmacro-edit-lossage "最近按键转宏" "键盘宏")
(self/bind "C-x C-k n" #'kmacro-name-last-macro "命名最近宏" "键盘宏")
(self/bind "C-x C-k r" #'apply-macro-to-region-lines "选区逐行执行宏" "键盘宏")
(self/bind "C-x C-k i" #'insert-kbd-macro "把命名宏写成 Lisp" "键盘宏")

;; ─── 间接缓冲与「其他窗口」─── C-x 4 ───────────────────────────────
;;
;; 间接缓冲与原 buffer 共享同一份文本，但各有自己的光标、窄化与选区：
;; 同一文件「全览 + 窄化到某函数」两个视图就靠它。C-x 4 c 在其他窗口
;; 克隆（内建），C-x 4 n 在当前窗口克隆，C-x 4 i 一键打开「对照窄化视图」。

(self/declare-binding-group "C-x 4" "其他窗口 / Frame")

(defun self/clone-focus-side-by-side ()
  "把当前文件克隆为侧窗间接缓冲并窄化到当前函数/选区。
左右两窗实时共享同一份文本（任意一边编辑另一边立刻同步），但各自
拥有独立的光标、折叠与窄化范围——Emacs 独有的活体多视图能力。
交互命令：M-x self/clone-focus-side-by-side，也绑在 C-x 4 i。"
  (interactive)
  (let ((beg (and (use-region-p) (region-beginning)))
        (end (and (use-region-p) (region-end)))
        (pos (point)))
    (deactivate-mark)
    (let ((buf (clone-indirect-buffer-other-window nil t)))
      (with-current-buffer buf
        (goto-char pos)
        (if (and beg end)
            (narrow-to-region beg end)
          (ignore-errors (narrow-to-defun)))
        (self/narrow--sync-banner))
      (message "已建立对照窄化视图：与原窗口实时共享文本，C-x k 关闭"))))

(self/bind "C-x 4 c" #'clone-indirect-buffer-other-window "克隆间接缓冲（其他窗口）" "间接缓冲")
(self/bind "C-x 4 n" #'clone-indirect-buffer "克隆间接缓冲（本窗口）" "间接缓冲")
(self/bind "C-x 4 i" #'self/clone-focus-side-by-side "对照窄化视图（共享实时编辑）" "间接缓冲")
(self/bind "C-x C-j" #'dired-jump "回到当前文件的 Dired 目录" "文件 / 缓冲区 / 窗口 / 标签")
(self/bind "C-x C-SPC" #'pop-global-mark "弹全局标记（跨缓冲回跳）" "基础移动与直达键")

;; 可编辑结果缓冲的轻量顶栏提示（Occur / Wdired）：让隐藏超能力一眼可见。
(defun self/discover--occur-banner ()
  "在 Occur 结果页顶栏提示可按 e 直接就地编辑并回写原文件。"
  (unless header-line-format
    (setq-local header-line-format
                (propertize "  ✦ Occur 结果页：按 e 就地编辑所有匹配行，C-c C-c 写回原文件 · q 退出"
                            'face 'shadow))))

(defun self/discover--wdired-banner ()
  "在 Wdired 批量改名模式顶栏提示提交与取消键。"
  (setq-local header-line-format
              (propertize "  ✦ Wdired 批量改名模式：像编辑普通文本一样改文件名 · C-c C-c 落盘 · C-c ESC 取消"
                          'face '(:inherit warning :weight bold))))

(add-hook 'occur-mode-hook #'self/discover--occur-banner)
(add-hook 'wdired-mode-hook #'self/discover--wdired-banner)

;; ─── 结构化编辑（Sexp 导航）─── C-M-* ──────────────────────────────
;;
;; 按「表达式/括号/函数」而非字符移动：在任何语言里 C-M-f/b 按括号语义
;; 跳，Lisp 里则是真正的语法单元。先学 C-M-f/b/u/d 四个移动，
;; 再学 C-M-t 交换、C-M-SPC 标记、C-M-a/e/h 函数级操作。

(self/bind "C-M-f" #'forward-sexp "前向表达式" "结构化编辑")
(self/bind "C-M-b" #'backward-sexp "后向表达式" "结构化编辑")
(self/bind "C-M-u" #'backward-up-list "上跳出括号" "结构化编辑")
(self/bind "C-M-d" #'down-list "下进入括号" "结构化编辑")
(self/bind "C-M-k" #'kill-sexp "删除表达式" "结构化编辑")
(self/bind "C-M-t" #'transpose-sexps "交换相邻表达式" "结构化编辑")
(self/bind "C-M-SPC" #'mark-sexp "标记表达式" "结构化编辑")
(self/bind "C-M-a" #'beginning-of-defun "跳到函数头" "结构化编辑")
(self/bind "C-M-e" #'end-of-defun "跳到函数尾" "结构化编辑")
(self/bind "C-M-h" #'mark-defun "标记整个函数" "结构化编辑")

;; ─── 求值与命令回放 ────────────────────────────────────────────────
;;
;; Emacs 是一台活的 Lisp 机：C-x C-e 就地求值光标前的表达式，
;; 配置写一半就能验证；C-x ESC ESC 把最近一条复杂命令连同参数完整
;; 摆回 minibuffer 里改改再跑——两者都是「改配置立刻见结果」的回路。

(self/bind "C-x C-e" #'eval-last-sexp "求值光标前表达式" "求值")
(self/bind "C-M-x" #'eval-defun "求值顶层表达式" "求值")
(self/bind "M-:" #'eval-expression "求值表达式" "求值")
(self/bind "C-x ESC ESC" #'repeat-complex-command "回放最近复杂命令" "求值")

;; ─── 比较与差异（Ediff）─── C-c d ─────────────────────────────────
;;
;; Ediff 是 Emacs 的可视化 diff/merge 界面：两/三份内容逐块对照，
;; 按 a/b 选边把差异块拷到对方。顶层前缀「C-c d」的登记在 self-keys
;; 的前缀目录里（其余顶层前缀也在那里）。

(self/bind "C-c d d" #'diff-buffer-with-file "缓冲与磁盘文件对比" "比较与差异")
(self/bind "C-c d b" #'ediff-buffers "两缓冲 Ediff 对比" "比较与差异")
(self/bind "C-c d f" #'ediff-files "两文件 Ediff 对比" "比较与差异")
(self/bind "C-c d 3" #'ediff-buffers3 "三缓冲 Ediff 合并" "比较与差异")
(self/bind "C-c d r" #'ediff-revision "与历史版本 Ediff 对比" "比较与差异")

;; ─── 搜索的行级操作与高亮 ─── M-s ──────────────────────────────────
;;
;; occur 之外的同族独门：keep/flush-lines 按正则保/删整行，how-many
;; 只数不跳；hi-lock 是交互式高亮（M-s h 前缀），写注释、读日志时
;; 让关键词一直亮着，还能把高亮规则写回文件持久化。

(self/declare-binding-group "M-s h" "高亮 (hi-lock)")

(self/bind "M-s k" #'keep-lines "只保留匹配行" "搜索")
(self/bind "M-s x" #'flush-lines "删除匹配行" "搜索")
(self/bind "M-s n" #'how-many "计数匹配" "搜索")
(self/bind "M-s h r" #'highlight-regexp "高亮正则" "搜索")
(self/bind "M-s h ." #'highlight-symbol-at-point "高亮光标符号" "搜索")
(self/bind "M-s h l" #'highlight-lines-matching-regexp "高亮匹配行" "搜索")
(self/bind "M-s h u" #'unhighlight-regexp "取消高亮" "搜索")
(self/bind "M-s h w" #'hi-lock-write-interactive-patterns "高亮规则写入文件" "搜索")

;; ─── 窗口独门 ──────────────────────────────────────────────────────
;;
;; follow-mode 让并排两个窗口显示同一份 buffer 的连续段落（长文双栏
;; 连续阅读）；scroll-all-mode 让滚动命令同步滚动全部窗口（并排 diff
;; 两份文件时尤其趁手）。

(self/bind "C-c w F" #'follow-mode "双窗连续阅读" "窗口与面板")
(self/bind "C-c w A" #'scroll-all-mode "联动滚动全部窗口" "窗口与面板")

;; ─── 编辑变换补遗 ──────────────────────────────────────────────────
;;
;; 这一组是「有选区/光标处就能用」的内建变换：选区大小写（已解除
;; disabled）、行/词级交换、dabbrev 动态缩写补全（无需补全框架），
;; 以及补进 C-c e 表的清理与排序。

(self/bind "C-x C-u" #'upcase-region "选区转大写" "编辑变换")
(self/bind "C-x C-l" #'downcase-region "选区转小写" "编辑变换")
(self/bind "C-x C-t" #'transpose-lines "交换相邻行" "编辑变换")
(self/bind "M-t" #'transpose-words "交换相邻词" "编辑变换")
(self/bind "M-^" #'delete-indentation "并入上一行" "编辑变换")
(self/bind "M-/" #'dabbrev-expand "动态缩写补全" "编辑变换")
(self/bind "C-c e w" #'whitespace-cleanup "清理空白" "编辑变换")
(self/bind "C-c e S" #'sort-lines "排序选区行" "编辑变换")

;; ─── 独门应用入口 ─── C-c a ────────────────────────────────────────
;;
;; 生活应用前缀下补四个纯内建的「 Emacs 才有」入口：eshell（Lisp 写的
;; shell，命令输出可当文本编辑）、ielm（Elisp REPL）、calc（栈式科学
;; 计算器）、proced（进程管理器，Emacs 自己的 htop）。

(self/bind "C-c a e" #'eshell "Eshell (Lisp shell)" "生活应用")
(self/bind "C-c a i" #'ielm "IELM (Elisp REPL)" "生活应用")
(self/bind "C-c a c" #'calc "Calc 计算器" "生活应用")
(self/bind "C-c a p" #'proced "进程管理器" "生活应用")

;; ─── 场景速查与新手互动导览 ──────────────────────────────────────

(defconst self:discover-scenarios
  '(("只想专注改一个函数" "C-x n d" "窄化到当前函数（narrow-to-defun），C-x n w 恢复")
    ("像改文本一样批量重命名文件" "C-x C-q（Dired 内）" "Wdired：把文件名当文本改，C-c C-c 落盘")
    ("把一段重复编辑录成宏" "F3 / F4" "F3 开始录制，F4 结束并回放（C-x e 同义）")
    ("多处复制不覆盖剪贴板" "C-x r s / C-x r i" "寄存器：C-x r s 存选区，C-x r i 插入")
    ("快速对比两个文件或缓冲" "C-c d b" "ediff-buffers；C-c d f 对比两个文件")
    ("按正则筛出全文所有匹配行" "M-s o" "occur：结果页按 e 可编辑回写源 buffer")
    ("随时排查配置问题" "C-c D m / C-c D r" "模块诊断与启动耗时报告"))
  "常见场景到快捷键/命令的速查表。
每行是 (场景 按键 命令说明)，供 `self/emacs-tour` 与帮助页渲染。")

(defconst self:emacs-tour--sections
  '(("窄化 (Narrowing)"
     "把 buffer 暂时收窄到当前函数，只看见这一段；其余内容完好但隐身。"
     "C-x n d 窄化到函数 · C-x n w 恢复全缓冲" narrow-to-defun
     "试用 narrow-to-defun：光标进一个函数里再点")
    ("寄存器 (Registers)"
     "命名剪贴板与快照箱：文本、光标位置、窗口布局都能存进一个寄存器。"
     "C-x r s 存选区 · C-x r i 插入 · C-x r SPC / j 存跳位置" copy-to-register
     "试用 copy-to-register（按提示选起止与寄存器名）")
    ("键盘宏 (Keyboard Macros)"
     "把一串操作录成宏反复回放；命名后还能落成 Lisp 定义长期复用。"
     "F3 开始录制 · F4 结束/回放 · C-x ( / C-x ) / C-x e"
     kmacro-start-macro-or-insert-counter
     "试用开始录制（之后按 F4 结束并回放）")
    ("矩形编辑 (Rectangles)"
     "把选区当成列块而不是连续文本，批量改多行的同一列。"
     "C-x SPC 矩形选区 · C-x r t 填充/替换 · C-x r k / y 剪切/粘贴"
     rectangle-mark-mode "试用矩形选区开关")
    ("Ediff 可视化对比"
     "把两个文件或缓冲、甚至三份内容逐块并排对比与合并。"
     "C-c d b 两缓冲 · C-c d f 两文件 · C-c d 3 三缓冲" ediff-buffers
     "试用 ediff-buffers（选两个 buffer）")
    ("Occur 结果页"
     "列出全文匹配某正则的行，并在结果页里直接编辑、回写源 buffer。"
     "M-s o 全文匹配行 · M-s l 当前缓冲区匹配行" occur
     "试用 occur（输入正则）")
    ("Wdired 批量改名"
     "在 Dired 里把目录列表当成文本编辑，C-c C-c 一次落盘批量改名。"
     "Dired 内 C-x C-q 进入 Wdired · C-c C-c 提交"
     self/emacs-tour--open-dired
     "试用打开当前目录的 Dired（进去后按 C-x C-q）")
    ("调试与自检"
     "出错进调试器、启动耗时报告、模块诊断一键直达。"
     "C-c D m 模块诊断 · C-c D r 启动报告 · C-c D d 部署诊断"
     self/debug-modules "试用打开模块诊断"))
  "交互导览的各节：(标题 说明 键位 试用命令 按钮提示)。")

(declare-function self/debug-modules "self-debug")

(defun self/emacs-tour--open-dired ()
  "打开当前目录 Dired，供新手体验 C-x C-q 进入 Wdired。"
  (interactive)
  (dired default-directory))

(defun self/emacs-tour--try (command)
  "点击导览页的试用按钮时交互调用 COMMAND；出错只在回显区提示。"
  (condition-case err
      (if (commandp command)
          (call-interactively command)
        (message "命令 %S 不可用" command))
    (error (message "试用 %S：%s" command (error-message-string err)))))

(defun self/emacs-tour--link (label action help)
  "生成可点击文本 LABEL：鼠标点击或回车执行交互命令 ACTION。"
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") action)
    (define-key map [mouse-1] action)
    (define-key map [mouse-2] action)
    (propertize label 'face 'link 'mouse-face 'highlight 'follow-link t
                'keymap map 'help-echo help)))

(defun self/emacs-tour--insert-section (section)
  "在导览 buffer 插入 SECTION：(标题 说明 键位 试用命令 按钮提示)。"
  (let ((title (nth 0 section))
        (description (nth 1 section))
        (keys (nth 2 section))
        (command (nth 3 section))
        (help (nth 4 section)))
    (insert (propertize (format "◆ %s\n" title)
                        'face '(:weight bold :height 1.3)))
    (insert "  " description "\n")
    (insert "  快捷键：" (propertize keys 'face 'font-lock-keyword-face) "\n")
    (insert "  ")
    (insert (self/emacs-tour--link
             "[立即试用]"
             (lambda () (interactive) (self/emacs-tour--try command))
             help))
    (insert "\n\n")))

(defun self/emacs-tour--insert-scenarios ()
  "插入 `self:discover-scenarios' 常见场景速查表。"
  (insert (propertize "◆ 常见场景速查\n" 'face '(:weight bold :height 1.3)))
  (dolist (row self:discover-scenarios)
    (insert (format "  %s：%s\n      %s\n"
                    (nth 0 row)
                    (propertize (nth 1 row) 'face 'font-lock-keyword-face)
                    (nth 2 row)))))

(defun self/emacs-playground ()
  "打开带预设示例的 `*Emacs 独门绝技实验场*'，零风险亲手体验全部特性。
交互命令：M-x self/emacs-playground，可从导览页一键打开。"
  (interactive)
  (let ((buf (get-buffer-create "*Emacs 独门绝技实验场*")))
    (with-current-buffer buf
      (erase-buffer)
      (org-mode)
      (insert "#+title: Emacs 独门绝技互动实验场（随意折腾，不写磁盘）\n\n"
              "* 1. 活体求值（C-c e =）——把任意笔记变成活的计算器与 Lisp 机\n"
              "  把光标放到下面任意一行，按 C-c e = 看行尾浮现结果（加 C-u 就地替换）：\n"
              "  (185 + 240) * 0.85 =\n"
              "  2^16 =\n"
              "  deriv(x^3 + 2*x, x) =\n\n"
              "* 2. 窄化专注（C-x n t）与实时共享对照视图（C-x 4 i）\n"
              "  光标停在这里按 C-x n t：顶部出现聚焦提示条，其余内容暂时隐身；再按 C-x n t 恢复。\n"
              "  按 C-x 4 i：右侧打开只看本节的对照视图，在任一边修改文字，另一边实时同步！\n\n"
              "* 3. 矩形列块编辑（C-x SPC）\n"
              "  把光标移到下面第一行行首，按 C-x SPC，下移两行，再按 C-x r t 输入「- [ ] 」回车：\n"
              "  准备需求文档\n"
              "  实现核心逻辑\n"
              "  跑完验收测试\n\n"
              "* 4. 键盘宏（F3 录制 · F4 回放）\n"
              "  状态栏出现红色 ● REC 表示正在录制；录完一行格式整理，连按 F4 自动刷完其余行：\n"
              "  alpha, 10\n"
              "  beta, 20\n"
              "  gamma, 30\n")
      (goto-char (point-min)))
    (pop-to-buffer buf)
    buf))

(defun self/emacs-tour ()
  "打开图文并茂、可点击试用的 `*Emacs 纯正体验导览*' buffer。
交互命令：M-x self/emacs-tour，也绑在 C-c h t。"
  (interactive)
  (let ((buf (get-buffer-create "*Emacs 纯正体验导览*")))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (special-mode)
        (insert "\n")
        (insert (propertize "Emacs 纯正体验导览\n\n"
                            'face '(:height 1.5 :weight bold)))
        (insert "3 分钟亲手体验其它编辑器没有的机制。所有快捷键与本配置一致：\n")
        (insert "  C-h/C-j/C-k/C-l 是左/下/上/右移动，帮助前缀是 <f1>，\n")
        (insert "  快捷键速查表 <f1> ?，常见场景速查见下表与 `self:discover-scenarios'。\n\n")
        (insert "  ")
        (insert (self/emacs-tour--link
                 "▶ [打开零风险互动实验场（亲自试玩全部独门绝技）]"
                 #'self/emacs-playground
                 "新建临时实验场 buffer，内置活体求值/窄化/对照视图/矩形/宏挑战"))
        (insert "\n\n")
        (self/emacs-tour--insert-scenarios)
        (insert "\n")
        (dolist (section self:emacs-tour--sections)
          (self/emacs-tour--insert-section section))
        (insert (propertize "提示：" 'face '(:weight bold)))
        (insert "按 q 关闭导览；每个可点击的 [立即试用] 都支持鼠标点击或回车。\n")
        (goto-char (point-min))))
    (pop-to-buffer buf)
    buf))

;; describe-repeat-maps 列出 repeat-mode 认得的全部连按表；repeat.el 非预加载，
;; 显式 require 一次后直接把 C-c h r 绑到内建命令。
(require 'repeat)
(self/bind "C-c h r" #'describe-repeat-maps "可连按命令一览" "帮助")
(self/bind "C-c h t" #'self/emacs-tour "Emacs 纯正体验导览" "帮助")

(provide 'self-discover)

;;; self-discover.el ends here
