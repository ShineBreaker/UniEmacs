;;; self-debug.el --- 纯内建调试工具箱：排障命令与诊断入口 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: minimal, portable, standard, ide
;; Requires: self-lib self-keys
;; Packages: 无
;;
;; 四档共享的调试入口，全部由 Emacs 内建提供，不引入任何第三方包。
;; 键位统一收在 C-c D 前缀下，覆盖出错进调试器、单步调试、函数断点、
;; CPU/内存采样、模块加载耗时与启动诊断；排障环境变量见 core/self-lib.el
;; 的 `self/require-all'。
;;
;; 新手最常见的用法：
;;   C-c D e  开关「出错时进调试器」，配合 C-h f / C-h v 定位问题。
;;   C-c D r  查看本次启动各模块耗时；C-c D m 获得可复制的二分排障命令。
;;   C-c D p  采一段 CPU/内存，再按一次直接看 profiler 报告。

;;; Code:

(declare-function self/bind "self-keys"
                  (key target description group &rest properties))
(declare-function self/startup-report "self-lib" ())
(declare-function self/lib--schedule-compile "self-lib" ())
(declare-function self--format-timing "self-lib" (entry))
(declare-function self/deploy-diagnose "init" ())
(declare-function profiler-start "profiler" (mode))
(declare-function profiler-stop "profiler" ())
(declare-function profiler-report "profiler" ())
(declare-function profiler-running-p "profiler" ())

(defvar self:repo)
(defvar self:profile)
(defvar self:compile-on-idle)
(defvar self--module-timings)
(defvar self--skipped-modules)
(defvar self--failed-modules)

(defun self/debug-profiler-toggle ()
  "开关 CPU+内存采样：未运行时启动，运行中停止并打开 profiler-report。"
  (interactive)
  (require 'profiler)
  (if (profiler-running-p)
      (progn
        (profiler-stop)
        (profiler-report))
    (profiler-start 'cpu+mem)
    (message "Profiler 已启动（采样一段后再次 C-c D p 停止并查看报告）")))

(defun self/debug-toggle-idle-compile ()
  "开关 `self:compile-on-idle'，控制空闲时是否后台补编译 .elc。"
  (interactive)
  (setq self:compile-on-idle (not self:compile-on-idle))
  (if self:compile-on-idle
      (progn
        (self/lib--schedule-compile)
        (message "空闲后台编译已开启"))
    (message "空闲后台编译已关闭")))

(defun self/debug--format-module-list (entries)
  "把模块名列表 ENTRIES 格式化为每行一项的文本，空表返回 「（无）」。"
  (if entries
      (mapconcat #'symbol-name entries "\n")
    "（无）"))

(defun self/debug--modules-report-text ()
  "生成 `*UniEmacs 模块诊断*' 的文本。"
  (let ((profile-name (symbol-name self:profile)))
    (concat
     (format "=== UniEmacs 模块诊断 ===\nprofile: %s\nrepo: %s\n\n"
             profile-name (or self:repo "未解析"))
     "── 已加载模块及耗时（耗时降序）──\n"
     (if self--module-timings
         (mapconcat #'self--format-timing
                    (sort (copy-sequence self--module-timings)
                          (lambda (a b) (> (cdr a) (cdr b))))
                    "\n")
       "（无）")
     "\n\n── 已跳过模块 ──\n"
     (self/debug--format-module-list self--skipped-modules)
     "\n\n── 失败模块 ──\n"
     (if self--failed-modules
         (mapconcat (lambda (entry)
                      (format "%s: %s" (car entry) (cdr entry)))
                    self--failed-modules "\n")
       "（无）")
     "\n\n── 二分排障命令示例（可在仓库根直接复制运行）──\n"
     (format (concat
              "# 跳过指定模块\n"
              "UNI_EMACS_PROFILE=%s UNI_EMACS_SKIP_MODULES=self-editing "
              "emacs --batch -q -l early-init.el -l init.el\n"
              "# 加载到指定模块后停止\n"
              "UNI_EMACS_PROFILE=%s UNI_EMACS_STOP_AFTER=self-debug "
              "emacs --batch -q -l early-init.el -l init.el\n"
              "# 自动二分定位第一个失败模块\n"
              "scripts/bisect-modules.sh %s\n")
             profile-name profile-name profile-name))))

(defun self/debug-modules ()
  "弹出 `*UniEmacs 模块诊断*'：模块耗时、跳过/失败模块与二分排障命令。"
  (interactive)
  (let ((buf (get-buffer-create "*UniEmacs 模块诊断*")))
    (with-current-buffer buf
      (fundamental-mode)
      (erase-buffer)
      (insert (self/debug--modules-report-text))
      (goto-char (point-min)))
    (pop-to-buffer buf)))

;; ─── 调试与诊断键位（C-c D）────────────────────────────────────────
;; 顶层前缀 C-c D 已在 self-keys.el 注册，子键在此就近声明。

(self/bind "C-c D e" #'toggle-debug-on-error "出错时进入调试器" "调试与诊断")
(self/bind "C-c D q" #'toggle-debug-on-quit "按 C-g 时进入调试器" "调试与诊断")
(self/bind "C-c D r" #'self/startup-report "查看模块加载耗时报告" "调试与诊断")
(self/bind "C-c D d" #'self/deploy-diagnose "部署与运行环境诊断" "调试与诊断")
(self/bind "C-c D m" #'self/debug-modules "模块诊断与二分排障命令" "调试与诊断")
(self/bind "C-c D p" #'self/debug-profiler-toggle "CPU/内存采样开关" "调试与诊断")
(self/bind "C-c D f" #'debug-on-entry "给函数加调用断点" "调试与诊断")
(self/bind "C-c D F" #'cancel-debug-on-entry "取消函数断点" "调试与诊断")
(self/bind "C-c D i" #'edebug-defun "交互式单步调试当前函数" "调试与诊断")
(self/bind "C-c D l" #'view-echo-area-messages "查看 *Messages* 日志" "调试与诊断")
(self/bind "C-c D c" #'self/debug-toggle-idle-compile "开关空闲后台编译" "调试与诊断")

(provide 'self-debug)

;;; self-debug.el ends here
