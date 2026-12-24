;;; portable.el --- portable 档：移动端（Android）Flomo 速记优先的冷启动精简档 -*- lexical-binding: t; -*-

;;; Commentary:
;; 跑在 Android 原生 Emacs 上的移动端档：手机端没有常驻 server，每次打开
;; 都是一次冷启动，故在 minimal 纯内建微核上只保留触屏刚需的 11 个第三方
;; 包，首屏直接落到 self-flomo 的纯内建速记页（不加载 dashboard / org /
;; org-agenda / org-roam / vertico）。Org 大纲 / 双链 / 议程 / Capture、
;; Markdown 视图与 EPUB 阅读都由触屏入口按需懒加载。
;;
;; Profiles: portable
;; Requires: self-lib self-package
;;
;; 本档与 standard 档共享 core/ 与 modules/ 里标 Profiles: portable 的模块，
;; 差异只在清单勾选：桌面专属的编程栈（self-prog / self-langs / self-vcs /
;; self-project / self-apps）、终端面板（self-terminal）、agenote 知识库
;; （self-agenote）、桌面编辑扩展（self-editing-ext）、欢迎屏（self-dashboard）
;; 与桌面键位表（self-keys-desktop）都不在本档加载。
;;
;; 平台差异（`self:android-p'）由各模块内部守卫承担，不在这里做——例如
;; self-touch-completion 的软键盘抑制、self-touch 的 modifier-bar 按需开关、
;; self-org 的操作面板与议程提醒、self-flomo 的存储权限提示，都是模块内
;; `(when self:android-p …)'。

;;; Code:

;; ─── 本档第三方包清单 ─────────────────────────────────────────────
;; MELPA 包名，逐档汇总各模块头部的 `;; Packages:' 去重而来。
;; 注意新增第三方包须同时在 manifest.scm（Guix 侧）登记。
;; 移动端刚需：补全栈 + 触屏扩选 + Org 排版/双链 + Markdown/EPUB 阅读。
;; dashboard / nerd-icons / corfu / cape / embark 等桌面重包不进本档；
;; which-key / winner / editorconfig / modus-themes / context-menu（mouse.el）
;; 等在 Emacs 30+ 均为内建，不再登记；geiser / arei / magit 虽在 self-help-zh
;; 的 Packages 头里，但触屏端只消费它的 which-key 中文层，不进本清单。
(setq self:profile-packages
      '(vertico orderless marginalia consult expreg
        org-appear org-modern org-modern-indent org-roam emacsql
        markdown-mode nov))

;; 主题用 Modus（Emacs 内建，桌面/Android 共用，切档见 modules/ui/self-theme.el），
;; 故不再装 ef-themes。emacsql 包自带 emacsql-sqlite.el（org-roam 2.2.x 的
;; `sqlite' 连接器）；Emacs 29+ 的 Android 构建已内置 sqlite3，org-roam 2.3+
;; 自动选内置后端。

(self/package-ensure)

;; ─── 模块 require 序列（即本档的依赖契约，顺序不可随意调换）────────
;;
;; · self-glyph       图标字形回退表，被 self-ui-touch / self-touch /
;;                     self-flomo / self-bar 引用。
;; · self-session     建立 var/ etc/ 落盘位置与 custom-file；recentf /
;;                     savehist / saveplace 与失焦保存由它统一管理。
;; · self-bootstrap   首次启动后台补全字体（Android 落应用 fonts/），
;;                     只依赖 self-lib 与 self-package。
;; · self-keys        键位机制层底座，必须早于任何用 self/bind 的模块。
;; · self-debug       纯内建调试工具箱（C-c D），依赖 self-keys。
;; · self-theme       主题与菜单中文化，早于按主题面构造视觉的 UI 模块。
;; · self-editing     依赖 self-keys 与 self-lib 路径常量；触屏基础编辑行为
;;                    由本模块声明，第三方编辑增强不再进本档。
;; · self-completion  纯内建 minibuffer / isearch / 行内补全；触屏第三方
;;                     补全栈由 self-touch-completion 按需启动。
;; · self-ui-touch    触屏 mode-line 按钮与配色；内部有 self/mode-line--button
;;                     的加载期求值，先于调用它的 self-touch 加载。
;; · self-touch       触屏键盘、确认面板、expreg 钮表与存储权限入口；加载期
;;                     调用 self-ui-touch 的 self/mode-line--button。
;; · self-touch-completion  vertico / orderless / marginalia / consult 的按需
;;                     启动入口与触屏命令面板，启动期零包加载。
;; · self-help-zh     which-key 中文层与帮助入口，依赖 self-keys。
;; · self-org         Org 栈；其 Android 分支在加载期派生自 self-touch 的
;;                     self/touch-confirm-mode，且 org/org-agenda 延迟加载，故
;;                     必须晚于 self-touch 但启动期零 org 加载。
;; · self-roam        双链笔记，依赖 self-keys 与 self-org 的路径常量；无 DB
;;                     时目录标题快搜，启动期不碰 org-roam。
;; · self-markdown    触屏 Markdown 阅读视图。
;; · self-flomo       Flomo 速记首屏（纯内建，initial-buffer-choice 入口），
;;                     依赖 self-glyph / self-touch / self-org；扩展坞按需懒加载。
;; · self-bar         触屏功能栏，Requires 列了 self-org，故排其后。
;; · self-reading     触屏阅读器（nov / eww），依赖 self-ui-touch。
;; · self-misc        性能面板与状态页，依赖 self-flomo 与 self-org。

(self/require-all
 'self-glyph 'self-session 'self-bootstrap 'self-keys 'self-debug
 'self-theme 'self-editing 'self-completion
 'self-ui-touch 'self-touch 'self-dired-touch 'self-touch-completion 'self-help-zh
 'self-org 'self-roam 'self-markdown 'self-flomo
 'self-bar 'self-reading 'self-misc)

(provide 'self-profile-portable)
;;; portable.el ends here
