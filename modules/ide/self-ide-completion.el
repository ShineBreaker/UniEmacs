;;; self-ide-completion.el --- IDE 档补全栈：命令面板、行内补全与文档浮窗 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: ide
;; Requires: self-completion（被本档接管 completion-preview）、self-keys、self-daemon
;; Packages: vertico, orderless, marginalia, consult, embark, embark-consult,
;;           corfu, cape, kind-icon, eldoc-box
;;
;; 两套补全界面，对应 IDEA 的 Search Everywhere / 补全弹窗：
;;
;;   · 命令与文件：minibuffer 里的竖排列表。vertico 提供候选，
;;     orderless 给无序子串匹配，marginalia 加类型注解列，consult 把
;;     xref / 搜索结果接到预览式界面。随处搜索是 Ctrl+Shift+P，
;;     只搜命令是 Ctrl+Shift+A。
;;   · 行内补全：光标下方的弹出菜单，带符号类型图标与文档侧窗。对应
;;     corfu（弹窗）+ kind-icon（类型图标）+ corfu-popupinfo（文档窗），
;;     cape-file 补路径片段。corfu 停顿自动弹出，手动触发补全用
;;     `C-c c c`（completion-at-point，由 self-prog 绑定）。
;;
;; self-touch-completion 已在 portable 档（Android 触屏点选）装过同款栈；
;; 本模块是桌面的 ide 档自选安装，两份 use-package 因平台/档位
;; 互斥不会同时生效，故允许并存而不抽公共模块——抽了反而要在调用处加
;; 守卫，违背「档位差异只走 manifest」的约定。
;;
;; 与 standard 档行为的差分：
;;   · completion-preview-mode 的行内幽灵文本在本档关闭：corfu 弹窗已
;;     覆盖同一触发场景，两套 UI 叠在同一光标处会打架；
;;   · completion-styles 从 flex 换 orderless：命令面板里可以多词乱序匹配；
;;   · embark-act 挂 C-;（C-. 留给了 bind-key 常见约定之外的空隙）。

;;; Code:

(require 'self-lib)
(defvar self:daemon-warmup-features)

(declare-function global-completion-preview-mode "completion-preview")
(declare-function vertico-mode "vertico")
(declare-function vertico-mouse-mode "vertico")
(declare-function marginalia-mode "marginalia")
(declare-function consult-xref "consult")
(declare-function consult-imenu "consult")
(declare-function consult-ripgrep "consult")
(declare-function self/ide--rebind "self-ide-panel"
                  (key command description &optional group))
(declare-function global-corfu-mode "corfu")
(declare-function corfu-popupinfo-mode "corfu-popupinfo")
(declare-function kind-icon-margin-formatter "kind-icon")
(declare-function cape-file "cape")
(declare-function eldoc-box-hover-at-point-mode "eldoc-box")

;; ─── 命令面板栈（minibuffer）────────────────────────────────────────

;; orderless：无序子串匹配，「magit blame」可命中 magit-blame。
;; file 类别留 partial-completion，~/P/E 这类路径缩写仍能用。
(use-package orderless
  :defer t
  :init
  (setq completion-styles '(orderless basic)
        completion-category-overrides
        '((file (styles partial-completion)))))

(use-package vertico
  :custom
  (vertico-count 12)
  :init
  ;; vertico 接管 minibuffer 呈现后关掉原生 `*Completions*' 自动弹出，
  ;; 防止双候选窗口叠在一起。
  (setq completion-auto-help nil)
  (vertico-mode)
  ;; 桌面保留鼠标点选候选。
  (vertico-mouse-mode))

(use-package marginalia
  :init (marginalia-mode))

;; consult：xref 定义/引用列表换预览式界面（IDEA Find Usages 的列表）。
(use-package consult
  :defer t
  :custom
  (xref-show-xrefs-function #'consult-xref)
  (xref-show-definitions-function #'consult-xref))

;; 键位接管：符号大纲与项目搜索换 consult 预览式等价物。
;; 本档不加载 self-keys-desktop：C-S-o / M-s p 经 self/ide--rebind 在
;; binding-spec 无条目时新建记录，有既有声明时改写。consult-imenu 是
;; 文件结构弹出（IDEA Ctrl+F12 的同类），consult-ripgrep 无参默认在项目根下
;; 搜（目录解析链：project.el → default-directory）。IDEA 的 Ctrl+Shift+F
;; 由 self-ide-keys 再绑到 consult-ripgrep；这里保留 M-s p 这条入口。
;; 覆写只能走 `self/ide--rebind'：self/bind 对重复声明报错。
(self/ide--rebind "C-S-o" #'consult-imenu "符号大纲（预览式）" "代码")
(self/ide--rebind "M-s p" #'consult-ripgrep "项目搜索（ripgrep）" "搜索")

;; embark：候选上的「右键菜单」——对文件条目做 copy/rename/delete 等动作。
(use-package embark
  :defer t
  :bind (("C-;" . embark-act)))

(use-package embark-consult
  :after (embark consult))

;; ─── 行内补全栈 ────────────────────────────────────────────────────

;; 幽灵文本与 corfu 弹窗在同一光标处竞争显示，关前者。
;; global-completion-preview-mode 由 self-completion :demand 加载，
;; 此时必然已 bound，可直接关闭。
(global-completion-preview-mode -1)

(use-package corfu
  :demand t
  :custom
  (corfu-auto t)            ; 停顿后自动弹出补全
  (corfu-auto-delay 0.12)   ; 120ms 轻快响应，不抢打字节奏
  (corfu-auto-prefix 2)
  (corfu-cycle t)
  (corfu-preselect 'prompt) ; 不预选首项，RET 语义留给用户
  :config
  (global-corfu-mode 1))

(defvar corfu-popupinfo-delay)

;; corfu-popupinfo：补全项的文档侧窗。
;; 扩展文件随 corfu 包分发，Guix 包一并安装；缺库时静默降级为无文档窗。
(when (locate-library "corfu-popupinfo")
  (require 'corfu-popupinfo)
  (setq corfu-popupinfo-delay '(0.35 . 0.15))
  (corfu-popupinfo-mode 1))

(use-package kind-icon
  :after corfu
  :config
  ;; corfu 的边栏格式器表：corfu 延迟加载，编译期不可见，就近声明。
  (defvar corfu-margin-formatters)
  ;; Maple Mono NF CN 自带 NF 字形，kind-icon 的类型图标直接可用。
  (add-to-list 'corfu-margin-formatters #'kind-icon-margin-formatter))

(use-package cape
  :after corfu
  :config
  (add-to-list 'completion-at-point-functions #'cape-file))

;; ─── 文档浮窗 ──────────────────────────────────────────────────────
;; 参数信息与快速文档的浮窗。Eglot 把 signature/documentation 都喂给
;; eldoc，eldoc-box 将其渲染为 posframe 浮窗而不是挤进 echo area
;; （echo area 已被 minibuffer-line 状态条占用）。

(use-package eldoc-box
  :defer t
  :hook ((prog-mode . eldoc-box-hover-at-point-mode))
  :custom
  (eldoc-box-max-pixel-width 560)
  (eldoc-box-max-pixel-height 240)
  (eldoc-box-cleanup-interval 0.5)
  (eldoc-box-clear-with-C-g t))

;; IDE 的 daemon 预热追加：补全栈与项目树随首个 client 连接一起就绪。
(dolist (feature '(vertico consult corfu treemacs))
  (add-to-list 'self:daemon-warmup-features feature t))

(provide 'self-ide-completion)
;;; self-ide-completion.el ends here
