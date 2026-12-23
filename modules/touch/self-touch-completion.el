;;; self-touch-completion.el --- 移动端触屏补全栈：vertico/consult/corfu 组合 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: portable
;; Requires: self-completion
;; Packages: vertico, orderless, marginalia, consult, embark, embark-consult,
;;           corfu, cape
;;
;; Android 触屏专属的第三方补全栈：触屏没有物理键盘，候选列表要能滚动、
;; 要能点选、要点选后不弹系统键盘。vertico + orderless + marginalia +
;; consult + embark + corfu + cape 就是为此组合的；桌面端（含 standard /
;; ide）用 self-completion.el 的纯内建方案即可。
;;
;; 平台差异用 `self:android-p' 在模块内部守卫（AGENTS.md §2），不在
;; 桌面运行时加载这些包。

;;; Code:

(defvar self:android-p)

;; Android 第三方补全栈入口函数：包全部延迟加载，byte-compile 时
;; 看不到定义，逐个声明以免误报。
(declare-function vertico-mode "vertico")
(declare-function vertico-mouse-mode "vertico")
(declare-function marginalia-mode "marginalia")
(declare-function global-corfu-mode "corfu")
(declare-function cape-file "cape")

;; ─── Android 触摸补全栈 ─────────────────────────────────────────────
;; Platform: android
(when self:android-p
  (setq completion-styles '(orderless basic))

  (use-package vertico
    :init (vertico-mode)
          ;; 候选可点选（vertico 自带扩展）：真机 tap 经 touch-screen 翻译
          ;; 为 mouse-1（候选无 button/follow-link 属性，不会转 mouse-2），
          ;; 命中候选上的 vertico-mouse-map → RET 语义直接选中
          (vertico-mouse-mode)
    :custom (vertico-resize t))

  ;; tap 候选行选中后不唤系统键盘：候选 tap 解析出的命令不在
  ;; touch-screen-set-point-commands 内，display-keyboard 为 nil 时键盘
  ;; 逻辑只服务于 set-point 类命令；tap 输入区（mouse-set-point）仍照常
  ;; 唤键盘输入查询文本。桌面该变量本就为 nil，此设置无影响。
  (defvar touch-screen-display-keyboard)
  (add-hook 'minibuffer-setup-hook
            (lambda () (setq-local touch-screen-display-keyboard nil)))

  (use-package orderless)

  (use-package marginalia
    :init (marginalia-mode))

  ;; 搜索/导航：consult 接管 xref 展示
  (use-package consult
    :custom (xref-show-xrefs-function #'consult-xref)
            (xref-show-definitions-function #'consult-xref))

  ;; 上下文动作：embark + embark-consult
  (use-package embark
    :bind (("C-." . embark-act)))

  (use-package embark-consult
    :after (embark consult))

  ;; 行内补全：corfu + cape
  (use-package corfu
    :init (global-corfu-mode)
    :custom (corfu-auto t)
            (corfu-cycle t))

  (use-package cape
    :after corfu
    :init
    (add-to-list 'completion-at-point-functions #'cape-file)))

(provide 'self-touch-completion)

;;; self-touch-completion.el ends here
