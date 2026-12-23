;;; ide.el --- ide 档：对齐 IntelliJ IDEA 的桌面 -*- lexical-binding: t; -*-

;;; Commentary:
;; IDE 档：对齐 IntelliJ IDEA（Windows / Linux 默认键图 + 2023+ New UI
;; Dark / Islands 外观）。以 minimal 底座加桌面共享能力层装配，
;; 尾部叠加 modules/ide/ 的专属模块：Treemacs 项目树、命令面板式补全栈
;; （vertico/corfu/kind-icon）、可点击面包屑、行内 Git blame、鼠标平权
;; （Ctrl+点击跳定义/引用、Shift+滚轮横滚、行槽断点/折叠、代码右键菜单），
;; 以及 IDEA 键图与 New UI 顶栏。桌面默认档是 standard，本档需显式选择：
;;
;;   UNI_EMACS_PROFILE=ide
;;
;; Profiles: ide
;; Requires: self-lib self-package
;;
;; 定位与关系：
;;   · minimal   纯内建底座；
;;   · portable  移动端触屏；
;;   · standard  桌面全量、语法可读优先，定位「学习用完备配置」；
;;   · ide       本档。底座取 minimal 五模块，桌面侧取外观/窗口/Org/编程/
;;               版本控制/工程/状态栏/标签栏/daemon 共享能力层，末端追加
;;               modules/ide/ 的覆写/新增模块。不加载 standard 的
;;               self-roam / self-dashboard / self-discover / self-keys-desktop。
;;               standard 档保持可读性版本，不要把 ide 的实现塞回 standard。
;;               键图与外观对照见 docs/ide-intellij.md。
;;
;; 覆写发生在 ide 模块内部（面包屑接管 header-line、corfu 接管行内
;; 补全、self-ide-keys 把日常键收成 IDEA Windows 键图），不在本文件；
;; 本文件只负责包清单与 require 序列两件事。

;;; Code:

;; ─── 本档第三方包清单 ─────────────────────────────────────────────
;; 桌面共享层与 ide 专属层实际用到的包；体验层专属包（dashboard、
;; org-roam、geiser、arei、olivetti 等）不再声明。
;; 新增第三方包须同时在 manifest.scm（Guix 侧）登记。
;; vertico 栈在本档是桌面组件而非 Android 专属（与 portable 档共用同一批包）。
(setq self:profile-packages
      '(nerd-icons minibuffer-line
        indent-bars goto-chg multiple-cursors expand-region
        vundo idle-highlight-mode tempel
        magit diff-hl forge magit-fast
        org-appear org-modern org-modern-indent
        markdown-mode
        apheleia dape envrc rainbow-delimiters
        fish-mode gdscript-mode kdl-mode nix-mode pdf-tools zig-mode
        ghostel

        ;; ide 档新增
        vertico orderless marginalia consult embark embark-consult
        corfu cape kind-icon eldoc-box
        treemacs treemacs-nerd-icons
        colorful-mode))

(self/package-ensure)

;; ─── 模块 require 序列 ────────────────────────────────────────────
;;
;; 分三层：minimal 底座 → 桌面共享能力层 → ide 专属层。
;; ide 专属模块按「外观 → 面板 → 槽位 → 补全 → 鼠标 → blame → 键图」
;; 排列，键图必须最后落地。

;; minimal 底座：与 minimal.el 同序。
(self/require-all
 'self-session 'self-keys 'self-debug 'self-editing 'self-completion)

;; 桌面共享能力层：外观、窗口、终端、Org、编程栈与状态栏/标签栏。
(self/require-all
 'self-editing-ext 'self-bootstrap 'self-windowing 'self-theme
 'self-help-zh 'self-terminal 'self-org 'self-prog 'self-langs
 'self-vcs 'self-project 'self-modeline 'self-tabline 'self-glyph
 'self-daemon)

;; ─── ide 专属层 ───────────────────────────────────────────────────
;;
;; · self-ide-chrome      字体分轨、绝对行号、可点击面包屑 header-line、
;;                        标签 Git/诊断着色、frame 标题、colorful。
;;                        依赖 self-theme/self-tabline/self-modeline 的
;;                        face 与缓存变量，排在其后。
;; · self-ide-panel       Treemacs 项目树 + 接管 C-c w f/d/T（C-b/C-S-e
;;                        最终由 self-ide-keys 改成 IDEA 语义）。
;; · self-ide-slots       三槽位窗口契约（左树/底面板/编辑区）：
;;                        display-buffer-alist 双层注册收编一切弹窗。
;; · self-ide-completion  vertico/corfu/kind-icon/eldoc-box 补全栈；
;;                        关掉 self-completion 的 completion-preview，
;;                        排在其后，并向 daemon 预热队列追加补全/树库。
;; · self-ide-mouse       鼠标平权层：Ctrl+点击跳定义/引用、悬停文档、
;;                        Shift+滚轮横滚、窗口分隔线拖拽、gutter 断点/折叠、
;;                        标签右键菜单、代码右键子菜单。
;; · self-ide-blame       行内 Git blame，无三方包依赖；行尾诊断优先。
;; · self-ide-keys        IDEA Windows 默认键图。必须最后加载：前面的
;;                        模块会先占一批键，这里再覆写成 IDEA 的日常操作。

(self/require-all
 'self-ide-chrome 'self-ide-panel 'self-ide-slots 'self-ide-completion
 'self-ide-mouse 'self-ide-blame 'self-ide-keys)

;; 个人可选层：agenote / apps / superchat / jupyter / neomacs 在开关打开时加载。
(self/load-personal-layer)
(provide 'self-profile-ide)
;;; ide.el ends here
