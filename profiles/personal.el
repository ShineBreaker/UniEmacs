;;; personal.el --- 个人可选层：私有与重型个人包 -*- lexical-binding: t; -*-

;;; Commentary:
;; 个人模块层：agenote 知识库、Superchat、Agent Shell / DSH / Guix、Jupyter 与
;; Neomacs 适配等偏个人工作流或偏重型的模块集中在这里，由 `self/load-personal-layer'
;; 在 standard / ide 档末尾按开关加载（见 core/self-lib.el）。全新安装默认不启用，
;; 需要时用 `M-x self/toggle-personal-modules' 或 UNI_EMACS_PERSONAL=1 打开。
;;
;; Profiles: personal
;; Requires: self-lib self-package
;;

;;; Code:

;; ─── 个人层第三方包清单 ───────────────────────────────────────────
;; 这些包从 standard / ide 的 self:profile-packages 移出，只在个人层启用时
;; 校验或安装；新增包须同时在 manifest.scm（Guix 侧）登记。
(setq self:personal-packages
      '(agenote superchat agent-shell dsh-emacs guix jupyter))

(self/package-ensure-extra self:personal-packages)

;; ─── 个人模块加载序列 ───────────────────────────────────────────
;; 通用层（self-org / self-keys 等）已由 standard / ide 先行加载；这里只挂个人层
;; 模块。顺序沿用原依赖关系：agenote 依赖 self-org 装配点，apps / superchat
;; 依赖 self-keys，jupyter 依赖 self-langs，neomacs 最后。
(self/require-all
 'self-agenote 'self-apps 'self-superchat 'self-jupyter 'self-neomacs)

(provide 'self-profile-personal)
;;; personal.el ends here
