;;; self-misc.el --- 移动端运行时杂项：真机性能取证 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: portable
;; Requires: self-flomo, self-org
;; Packages: 无
;;
;; 移植自移动端配置的 misc 段，只留 `self/perf-report'：真机性能取证。
;; 启动路径耗时只能真机测（桌面 I/O 与 CPU 差距大），该命令现场重测关键
;; 路径，并展示 core/self-lib 记录的 `self--module-timings'——数字明显大于
;; 桌面（列目录通常 <0.01s）即说明是存储/CPU 瓶颈，否则是代码路径问题。
;;
;; 原 misc 段的 recentf / savehist / saveplace 由 self-session 统一管理；
;; 手机端没有常驻 server，每次打开都是冷启动，不再起 emacsclient server。
;; 原「目录常量/GC 复位/后台预编译」属基础设施，归 core。
;;
;;; Code:

(declare-function self/flomo--recent-notes "self-flomo")
(declare-function self/flomo--note-title "self-flomo")
(declare-function org-element-parse-buffer "org-element")
(defvar self--module-timings)  ; core/self-lib 记录的模块加载耗时
(defvar self:org-roam-directory)  ; self-lib 定义的派生路径，只读

;; ─── 真机性能诊断 ───────────────────────────────────────────────────

(defun self/perf--elapsed (thunk)
  "执行 THUNK，返回 (耗时 . 结果)。"
  (let ((t0 (float-time)))
    (let ((res (funcall thunk)))
      (cons (- (float-time) t0) res))))

(defun self/perf--bench (n thunk)
  "跑 THUNK 共 N 次，返回 (总秒 . 每次毫秒)。"
  (let ((t0 (float-time)))
    (dotimes (_ n) (funcall thunk))
    (let ((el (- (float-time) t0)))
      (cons el (* 1000.0 (/ el n))))))

(defun self/perf--module-timings-text ()
  "把 `self--module-timings' 格式化为模块数、合计与最慢 5 个模块。"
  (if (null self--module-timings)
      "（尚未记录模块耗时）"
    (let ((total 0.0)
          (sorted (sort (copy-sequence self--module-timings)
                        (lambda (a b) (> (cdr a) (cdr b)))))
          (top nil)
          (n 0))
      (dolist (entry self--module-timings)
        (setq total (+ total (cdr entry))))
      (while (and sorted (< n 5))
        (push (car sorted) top)
        (setq sorted (cdr sorted)
              n (1+ n)))
      (concat
       (format "已加载 %d 个模块，耗时合计 %.3f s；最慢 %d 个：\n"
               (length self--module-timings) total (length top))
       (mapconcat (lambda (entry)
                    (format "  %-26s %.3f s" (car entry) (cdr entry)))
                  (nreverse top) "\n")))))

(defun self/perf--report-text (roam dash title timings ml parse-line)
  "格式化性能测量结果：ROAM/DASH/TITLE/TIMINGS/ML/PARSE-LINE。"
  (format "启动总耗时:        %s
已加载特性数:      %d
GC 阈值:           %s
recentf 条目数:    %d
org 笔记目录:      %s

── 模块耗时（self--module-timings）──
%s

── 现场重测 I/O（缓存可能已热，看量级不看绝对值）──
列笔记目录:        %.3f s（%d 个 .org）
速记最近笔记:      %.3f s（%d 条）
笔记标题读取:      %.3f s（首条 %s）

── 交互基准（纯 CPU，与存储无关）──
mode-line 重绘:    100 次共 %.3f s（每次 %.2f ms）
当前 buffer parse: %s

参考：桌面列目录 <0.01s、mode-line 重绘每次亚毫秒。
I/O 偏大属 FUSE 存储差异；mode-line 每次偏大 → 每按键每滚动都付费；
parse 偏大 → 保存该尺寸的 org 笔记会卡（走 after-save 增量索引）。"
          (emacs-init-time)
          (length features)
          gc-cons-threshold
          (and (bound-and-true-p recentf-mode) (length recentf-list))
          (or self:org-roam-directory "(未定义)")
          timings
          (car roam) (cdr roam)
          (car dash) (cdr dash)
          (car title) (or (cdr title) "(无)")
          (car ml) (cdr ml)
          parse-line))

(defun self/perf-report ()
  "实测关键路径耗时并弹出 buffer（真机排障用）。"
  (interactive)
  (let* ((roam (self/perf--elapsed
                (lambda ()
                  ;; 目录可能尚未建好（新设备首启）：报 0 而非 file-error
                  (if (file-directory-p self:org-roam-directory)
                      (length (directory-files self:org-roam-directory t
                                               "\\.org\\'"))
                    0))))
         (dash (self/perf--elapsed
                (lambda () (length (self/flomo--recent-notes 4)))))
         (title (self/perf--elapsed
                 (lambda ()
                   (let ((f (car (self/flomo--recent-notes 1))))
                     (and f (self/flomo--note-title f))))))
         (timings (self/perf--module-timings-text))
         ;; 交互基准：全部在 pop-to-buffer 之前、调用者原 buffer/窗口上下文里测
         (ml (self/perf--bench 100
                             (lambda () (format-mode-line mode-line-format))))
         (bsize (buffer-size))
         (org-p (derived-mode-p 'org-mode))
         (parse (and org-p (< bsize 300000)
                     (self/perf--bench 1
                                      (lambda () (org-element-parse-buffer)))))
         (parse-line (cond (parse (format "%.3f s（%d 字节）" (car parse) bsize))
                           (org-p (format "跳过（buffer %d 字节，超 300KB）" bsize))
                           (t (format "跳过（非 org buffer，%d 字节）" bsize))))
         (buf (get-buffer-create "*UniEmacs 性能*")))
    (with-current-buffer buf
      (fundamental-mode)
      (erase-buffer)
      (insert (self/perf--report-text roam dash title timings ml parse-line))
      (goto-char (point-min)))
    (pop-to-buffer buf)))

(provide 'self-misc)
;;; self-misc.el ends here
