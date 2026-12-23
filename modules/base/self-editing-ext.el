;;; self-editing-ext.el --- 编辑增强：第三方编辑包、Eglot 重命名与第三方编辑键位 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: portable, standard, ide
;; Requires: self-lib self-keys self-editing
;; Packages: editorconfig, indent-bars, goto-chg, multiple-cursors,
;;           expand-region, vundo, idle-highlight-mode, tempel
;;
;; self-editing.el 的第三方扩展层：承接全部第三方编辑增强包与键位，
;; 并给主文件的 `self/rename-symbol-function' 注入 Eglot 符号重命名。
;; minimal 档不加载本模块，保持纯内建底座。
;;
;; 第三方包一律走延迟形态（`:commands' / `:hook'）；唯一做不到延迟的是
;; 全局 minor mode 类型的包（本文件的 editorconfig 与 self-vcs 的
;; diff-hl），必须在加载期开启，故用 `(when (locate-library …))` 守卫。

;;; Code:

(declare-function self/bind "self-keys"
                  (key target description group &rest properties))
(declare-function eglot-managed-p "eglot" nil)
(declare-function eglot-rename "eglot" ())

(defvar self:etc-directory)
(defvar self/rename-symbol-function)

;; editorconfig 是全局 minor mode，没有命令入口可挂 `:commands'，所以它
;; 是本文件唯一做不到纯延迟的第三方包：用 locate-library 守卫——包不存在时
;; 整段跳过，只是少了按项目 .editorconfig 自动对齐的排版。
(when (locate-library "editorconfig")
  (require 'editorconfig)
  ;; delete-trailing-whitespace-mode 在较旧构建可能缺失，守卫保证可用。
  (when (fboundp 'delete-trailing-whitespace-mode)
    (setq editorconfig-trim-whitespaces-mode 'delete-trailing-whitespace-mode))
  (editorconfig-mode 1))

;; ─── 编辑辅助包（indent-bars, goto-chg, multiple-cursors,
;;     expand-region, vundo, idle-highlight-mode, tempel）────────
;;
;; · indent-bars：基于 Tree-sitter 语法树计算缩进，在代码左侧绘制淡色
;;   对齐竖线；仅在图形终端启用。
;; · goto-chg：快速在最近修改过代码的各个位置来回跳转。
;; · multiple-cursors：多光标编辑。支持多行光标以及标记所有同名匹配项。
;; · expand-region：语义选区扩展，按词、引号内容、括号表达式逐步扩大或
;;   收缩选区。
;; · vundo：可视化撤销树，以图形分支展现全部编辑撤销历史，按回车跳回
;;   目标历史状态。
;; · idle-highlight-mode：光标停驻 0.35s 后自动高亮当前符号在文件内的所有
;;   出现处（对齐 VSCode 的 occurrencesHighlight）。
;; · tempel：轻量代码模板展开，模板文件统一放在 etc/templates/*.eld，
;;   前置到补全函数链首优先匹配。

;; Platform: gui
(defun self--maybe-enable-indent-bars ()
  "ts-mode hook 回调：仅图形 frame 开 `indent-bars-mode'。

竖线由 stipple（XBM 位图）绘制，终端 frame 没有位图可画；颜色也取自当前
frame 的主题背景，batch/哑终端 frame 上取不到值，只会退化成无效 face
spec。此处用运行期的 `display-graphic-p' 而非 core 的 `self:gui-p'
（后者是加载期求值的 defconst，分屏或新建 frame 后不更新）。

须先于下方 use-package 定义：`:hook' 展开时若目标非 fboundp，
use-package 会生成一个指向包内文件的 autoload 占位，顺序颠倒会留下重复
定义警告。"
  (when (display-graphic-p)
    (indent-bars-mode 1)))

(use-package indent-bars
  :defer t
  :hook ((c-ts-mode c++-ts-mode go-ts-mode java-ts-mode json-ts-mode
                    python-ts-mode rust-ts-mode typescript-ts-mode tsx-ts-mode
                    yaml-ts-mode) .
                    self--maybe-enable-indent-bars)
  :custom
  (indent-bars-color-by-depth nil)
  (indent-bars-pattern ".")
  (indent-bars-width-frac 0.15)
  (indent-bars-zigzag nil))

(use-package goto-chg
  :defer t
  :commands (goto-last-change goto-last-change-reverse))

(use-package multiple-cursors
  :defer t
  :commands (mc/edit-lines
             mc/mark-next-like-this mc/mark-previous-like-this
             mc/mark-all-like-this mc/mark-all-like-this-in-defun
             mc/mark-next-lines mc/mark-previous-lines
             mc/skip-to-next-like-this mc/create-fake-cursor-at-point))

(use-package expand-region
  :defer t
  :commands (er/expand-region er/contract-region))

(use-package vundo
  :defer t
  :commands (vundo))

(use-package idle-highlight-mode
  :defer t
  :if (locate-library "idle-highlight-mode")
  :hook (prog-mode . idle-highlight-mode)
  :custom (idle-highlight-idle-time 0.35))

(use-package tempel
  :defer t
  :commands (tempel-expand tempel-complete)
  :config
  ;; 模板目录归 `self:etc-directory'（core/self-lib.el 定义），不借道
  ;; 外部目录隔离包的函数——本配置不依赖它，在无该包环境调用会直接
  ;; 报 void-function。放在 :config 里是因为 :init 会即时求值，
  ;; 那时 tempel 尚未加载，配置根本保存不住。
  (setq tempel-path
        (expand-file-name "templates/*.eld" self:etc-directory)))

(defun self/tempel--setup-capf ()
  "把 tempel-complete 前置到 buffer-local capf 链首。"
  (setq-local completion-at-point-functions
              (cons 'tempel-complete
                    (remq 'tempel-complete completion-at-point-functions))))

(dolist (hook '(prog-mode-hook text-mode-hook))
  (add-hook hook #'self/tempel--setup-capf))

;; ─── Eglot 符号重命名接入 ──────────────────────────────────────────
;; 主文件 `self/rename-dwim' 通过 `self/rename-symbol-function' 选择符号
;; 重命名命令；此处注入 Eglot 的实现，由其管辖的缓冲区走项目级重命名。

(defun self/editing-ext--rename-symbol-command ()
  "Eglot 管辖当前缓冲区时返回 `eglot-rename'，否则返回 nil。"
  (when (and (fboundp 'eglot-managed-p)
             (eglot-managed-p)
             (fboundp 'eglot-rename))
    #'eglot-rename))

(setq self/rename-symbol-function #'self/editing-ext--rename-symbol-command)

;; ─── 第三方编辑键位（C-c e 与 GUI 备用键）─────────────────────────
;;
;; 多光标：`C-c e l`（每行一个光标）、`C-c e n` / `p`（标记下一个/上一个
;; 匹配）、`C-c e a`（标记全部匹配）、`C-c e d`（函数内全部匹配）、
;; `C-c e s`（跳过下一个匹配，对齐 VSCode 的 Ctrl+K Ctrl+D）。
;; 语义选区：`C-c e x` / `X`，GUI 下另可用 `M-S-<right>' / `M-S-<left>'`。
;; 撤销与位置：`C-c e .` / `,`（上一个/下一个修改点）、`C-c e u`（Vundo）。
;; 模板：`C-c e t`（tempel 展开）。
;; 多光标行操作：`C-M-<down>' / `C-M-<up>'` 及终端备用键
;; `C-c e <down>' / `C-c e <up>'`。

(self/bind "C-c e l" #'mc/edit-lines "每行一个多光标" "编辑变换")
(self/bind "C-c e n" #'mc/mark-next-like-this "标记下一个匹配" "编辑变换")
(self/bind "C-c e p" #'mc/mark-previous-like-this "标记上一个匹配" "编辑变换")
(self/bind "C-c e a" #'mc/mark-all-like-this "标记全部匹配" "编辑变换")
(self/bind "C-c e d" #'mc/mark-all-like-this-in-defun "函数内全部匹配" "编辑变换")
(self/bind "C-c e ." #'goto-last-change "上一处修改" "编辑变换")
(self/bind "C-c e ," #'goto-last-change-reverse "下一处修改" "编辑变换")
(self/bind "C-c e u" #'vundo "撤销树" "编辑变换")
(self/bind "C-c e t" #'tempel-expand "展开模板" "编辑变换")
(self/bind "C-c e x" #'er/expand-region "扩展选区" "编辑变换")
(self/bind "C-c e X" #'er/contract-region "收缩选区" "编辑变换")
(self/bind "M-S-<right>" #'er/expand-region "扩展选区" "编辑变换")
(self/bind "M-S-<left>" #'er/contract-region "收缩选区" "编辑变换")
(self/bind "C-c e s" #'mc/skip-to-next-like-this "跳过下一个匹配" "编辑变换")
(self/bind "C-M-<down>" #'mc/mark-next-lines "下方行加光标" "编辑变换")
(self/bind "C-M-<up>" #'mc/mark-previous-lines "上方行加光标" "编辑变换")
(self/bind "C-c e <down>" #'mc/mark-next-lines "下方行加光标" "编辑变换")
(self/bind "C-c e <up>" #'mc/mark-previous-lines "上方行加光标" "编辑变换")

(defun self/mc-add-cursor-on-click (event)
  "在 EVENT 点击处追加一个 fake cursor（对齐 VSCode Alt+Click）。

`mc/create-fake-cursor-at-point' 只创建 overlay，下一条命令才随真实光标
同步执行，因此可连续多次点击铺出多个光标。
交互命令：以 \"e\" 接收鼠标事件，绑在 M-<down-mouse-1>。"
  (interactive "e")
  (require 'multiple-cursors)
  (mouse-set-point event)
  (mc/create-fake-cursor-at-point))

(self/bind "M-<down-mouse-1>" #'self/mc-add-cursor-on-click "点击加光标" "编辑变换")

(provide 'self-editing-ext)

;;; self-editing-ext.el ends here
