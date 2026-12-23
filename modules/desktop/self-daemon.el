;;; self-daemon.el --- daemon 预热与 client 帧启动噪声降噪 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: standard, ide
;; Requires: 无
;; Packages: 无
;;
;; 移植自桌面端配置「Guix 集成与 daemon 预热」一节，连同桌面「启动与基础
;; 设施」域里的 server-mode 开启段，只留三件都只影响进程启动路径的事：
;;
;; 1. `self/daemon-warmup'：后台守护进程静默启动后分片预热常用交互库。
;;    它是「交互延迟 > 长时运行稳定性 > 启动时间」这条优先级排序的直接
;;    产物——daemon 多花一两秒用户完全无感，而 emacsclient 首次打开才
;;    现加载 Magit / Org-agenda 的卡顿是有感的。重型后台子进程（LSP、外部
;;    聊天客户端）仍保持延迟按需加载，不进预热白名单。
;; 2. `self--warnings-benign-only-p'：daemon 下 display-warning 会把
;;    启动期的警告挂到 after-make-frame-functions 上、压到第一个 client
;;    frame 才弹（warnings.el 的 `(daemonp)' 分支），于是 Guix 的
;;    site-start.el 里那条 "Missing ‘lexical-binding’ cookie" 噪声每次
;;    重启都会从窗口底部冒出来变成 * Warnings *。该文件在 site-start
;;    阶段加载（早于 early-init.el），配置层拦不住「加载」，只能拦
;;    「展示」。
;;
;; 接入点：本模块在 `(when (daemonp) ...)' 下挂 `emacs-startup-hook'，延迟
;; 2 秒后启动分片空闲预热；不依赖 profile 末尾手工调用。警告 advice 则是
;; 加载即生效，无需额外接线。
;;
;; 另有一处从桌面端「启动与基础设施」域并入：非 daemon 的交互式启动顺便
;; 开 server-mode，让 emacsclient 能连上。daemon 启动时 server 已被 Emacs
;; 自己拉起（`daemon' 参数即以 server 模式运行），batch 与非交互场景根本
;; 不该监听 TCP，所以三处都要挡掉。
;;
;; server 这段有两个落点，核心是认证目录必须先于 server-start 定好：
;; · 认证目录钉回 emacsclient 认得的默认落点。emacsclient 是独立 C 程序，
;;   不读 Elisp 的 server-auth-dir，默认只查 ~/.emacs.d/server/（或
;;   $XDG_CONFIG_HOME/emacs/server/）。本模块加载时直接设置该变量，保证
;;   交互式启动和 daemon 启动都在 server-start 前完成设置。
;; · 非 daemon 的 server-mode 经 self/daemon--enable-server-mode 包一层，
;;   延到 after-init-hook，并在 Windows 上先修复认证目录所有权。启动失败只
;;   警告不中断，server 是可选便利。

;;; Code:

(defvar server-auth-dir)
(declare-function server-running-p "server")
(declare-function server-mode "server")

;; ─── server-mode：让 emacsclient 能连上交互式启动的实例 ─────────────
;; 非 daemon 的交互式启动顺手开 server-mode；已经是 daemon 的、或根本不是
;; 交互式的（batch 冒烟、脚本化调用）都不必监听 TCP 端口。

;; Platform: windows
(defun self/daemon--heal-server-auth-dir ()
  "Windows 便携包自愈：server 认证目录被 Administrators 组持有时重建。
Emacs 的 `server-ensure-safe-dir' 只在当前用户是内置 Administrator
（RID 500）时才接受 Administrators 组（RID 544）的所有权；普通管理员
账户（RID≠500）会被拒。以管理员身份跑过一次启动器，认证目录就会落成
544，此后普通启动必报错。目录里只有上一实例的认证文件，确认无存活
server 后删掉，让 `server-start' 以当前用户重建（实测重建即归当前用户）。
机制见 server.el 的 `server-ensure-safe-dir'。"
  (let* ((dir (directory-file-name (expand-file-name server-auth-dir)))
         (attrs (file-attributes dir 'integer)))
    (when (and attrs
               (/= (file-attribute-user-id attrs) (user-uid))
               (not (server-running-p)))
      (delete-directory dir t))))

(defun self/daemon--enable-server-mode ()
  "交互式启动开 server-mode；失败只警告，不中断配置加载。
server 是 emacsclient 的便利入口，属可选能力：认证目录权限一类环境
问题不该让整份配置加载失败（与配置对可选工具缺席一律降级的口径一致）。
server-mode 内部建目录、写认证文件属文件 I/O，condition-case 是允许场景。"
  (require 'server)
  (condition-case err
      (progn
        ;; Platform: windows
        (when (eq system-type 'windows-nt)
          (self/daemon--heal-server-auth-dir))
        (server-mode 1))
    (error
     (display-warning
      'self-daemon
      (format "server-mode 启动失败（emacsclient 不可用）：%s"
              (error-message-string err))))))

;; ─── 认证目录钉回默认落点（emacsclient 的公共约定）──────────────────
;; 钉回必须赶在 server-start 之前：认证文件写去哪由 server-start 那一刻的
;; `server-auth-dir' 决定，server 起来后再改变量并不会挪动已写出的认证文件。
;; 入口模块加载时直接钉定，必然早于 after-init-hook 里的 server-mode，也早于
;; daemon 的 server-start，两条启动路都落在 emacsclient 认得处。
(defun self/daemon--pin-server-auth-dir ()
  "把认证目录钉回 emacsclient 默认查找的位置。"
  (setq server-auth-dir (locate-user-emacs-file "server/")))

(self/daemon--pin-server-auth-dir)

;; 非 daemon 的交互式启动延到 after-init-hook 开 server-mode：此时认证目录已
;; 钉定，heal 与 server-start 都落在最终落点。
(unless (or (daemonp) noninteractive)
  (add-hook 'after-init-hook #'self/daemon--enable-server-mode))

;; ─── daemon 预热：分片非阻塞空闲队列 ───────────────────────────────
;; 预热白名单：这些库都在交互路径上被高频首次触碰（Org 的 agenda 扫描、
;; Capture 模板、project/xref、Magit 的 status、TRAMP 开远程文件），代价
;; 是纯 CPU 与几 MB 常驻内存，对一个常驻后台进程来说无所谓。

(defvar self:daemon-warmup-features
  '(org org-agenda org-capture project xref compile grep dired-x
        magit apheleia tramp)
  "daemon 启动后分片空闲预热的 feature 队列；其他模块可追加。")

(defvar self/daemon-warmup--pending nil
  "本次 daemon 预热尚未处理到的 feature 列表。")

(defvar self/daemon-warmup--loaded nil
  "本次 daemon 预热已处理完成的 feature 列表（按处理顺序）。")

(defvar self/daemon-warmup--timer nil
  "当前等待触发的预热 idle timer；无队列时为 nil。")

(defun self/daemon--warmup-step ()
  "加载队列中的下一个 feature；有输入或 minibuffer 活动时延后 0.5 秒再试。
每个 feature 各自一个空闲阶段，避免长时间占用 command loop 冻结刚连上的
emacsclient；加载失败只记录消息，不影响后续 feature。"
  (setq self/daemon-warmup--timer nil)
  (when self/daemon-warmup--pending
    (if (or (input-pending-p) (active-minibuffer-window))
        (setq self/daemon-warmup--timer
              (run-with-idle-timer 0.5 nil #'self/daemon--warmup-step))
      (let ((feature (pop self/daemon-warmup--pending)))
        (condition-case err
            (if (require feature nil t)
                (setq self/daemon-warmup--loaded
                      (append self/daemon-warmup--loaded (list feature)))
              (message "[self-config] daemon 预热跳过 %s（未找到 feature）" feature))
          (error
           (message "[self-config] daemon 预热 %s 失败：%s"
                    feature (error-message-string err))))
        (when self/daemon-warmup--pending
          (setq self/daemon-warmup--timer
                (run-with-idle-timer 0.5 nil #'self/daemon--warmup-step)))))))

(defun self/daemon-warmup ()
  "把 `self:daemon-warmup-features' 排进分片空闲预热队列，返回队列长度。
daemon 启动时由 `emacs-startup-hook' 延迟 2 秒调用，也可 M-x 手动重排；
每个空闲 0.5 秒只 require 一个 feature，有客户端输入时自动让步。"
  (interactive)
  (when (timerp self/daemon-warmup--timer)
    (cancel-timer self/daemon-warmup--timer))
  (setq self/daemon-warmup--pending (copy-sequence self:daemon-warmup-features)
        self/daemon-warmup--loaded nil
        self/daemon-warmup--timer
        (run-with-idle-timer 0.5 nil #'self/daemon--warmup-step))
  (length self/daemon-warmup--pending))

(defun self/daemon--start-warmup-delayed ()
  "daemon 启动后延迟 2 秒再开始分片预热，避开初始 client 帧。"
  (run-with-timer 2 nil #'self/daemon-warmup))

(when (daemonp)
  (add-hook 'emacs-startup-hook #'self/daemon--start-warmup-delayed))

(defun self/daemon-warmup-status ()
  "查看 daemon 空闲预热的已处理与待处理 feature。
交互命令：M-x self/daemon-warmup-status。"
  (interactive)
  (let ((buf (get-buffer-create "*Daemon 预热状态*"))
        (pending self/daemon-warmup--pending)
        (loaded self/daemon-warmup--loaded))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (special-mode)
        (insert (propertize "Daemon 空闲预热状态\n\n" 'face 'bold))
        (insert (format "daemon 进程：%s\n" (if (daemonp) "是" "否")))
        (insert (format "已处理（%d）：%s\n"
                        (length loaded)
                        (if loaded
                            (mapconcat #'symbol-name loaded "、")
                          "无")))
        (insert (format "待处理（%d）：%s\n"
                        (length pending)
                        (if pending
                            (mapconcat #'symbol-name pending "、")
                          "无")))
        (insert (format "队列配置：%s\n"
                        (mapconcat #'symbol-name self:daemon-warmup-features "、")))
        (goto-char (point-min))))
    (display-buffer buf)
    buf))

;; ─── client 帧的启动警告降噪 ────────────────────────────────────────
;; 判据读文本而不是按钮属性：只数警告头行与其中匹配 cookie 噪声的行数，
;; 两者相等才算「整缓冲全无害」。上游若改了措辞，计数对不上就照常弹窗，
;; 不会静默吞掉真警告。日志本身仍原样留在 * Warnings * 里。

(defun self--warnings-benign-only-p (buffer)
  "BUFFER 中是否只含可忽略的 lexical-binding cookie 警告。
逐条数警告头行与其中匹配 cookie 噪声的行数：两者相等才算「全无害」。
判据读文本而非按钮属性，且只在计数完全对上时才返回 t——上游若改了措辞，
计数对不上即照常弹窗，不会静默吞掉真警告。"
  (with-current-buffer buffer
    (let ((total 0) (benign 0))
      (save-excursion
        (goto-char (point-min))
        (while (re-search-forward
                "^[ \t]*\\(?:[^ \t\n]+[ \t]+\\)?\\(?:Warning\\|Error\\|Emergency\\|Debug\\) ([^)]*): "
                nil t)
          (setq total (1+ total))
          (when (looking-at-p "Missing [‘`']lexical-binding[’'] cookie in ")
            (setq benign (1+ benign)))))
      (and (> total 0) (= total benign)))))

(defun self--skip-benign-warning-display (orig buffer)
  "只含无害噪声时跳过弹出 BUFFER（即 *Warnings*），否则交给 ORIG。"
  (unless (self--warnings-benign-only-p buffer)
    (funcall orig buffer)))

;; 滤在这一处而不是逐个 warning-source 打补丁：lexical-binding cookie 缺失
;; 是本配置里最高频的假阳性（大量第三方单文件脚本如此），而
;; warning--display-buffer 是所有警告弹窗的唯一入口，漏了它就会在启动后
;; 弹一个盖住 dashboard 的 *Warnings*。
;; 用 `:around' + 转发而非 `:override'：判定为非无害时要原样把 ORIG 叫回来，
;; 未来 Emacs 给警告弹窗加的功能不会因为我们拦了一道就丢掉。
(advice-add 'warning--display-buffer :around #'self--skip-benign-warning-display)

(provide 'self-daemon)
;;; self-daemon.el ends here
