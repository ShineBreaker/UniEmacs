;;; early-init.el --- UniEmacs 启动期优化、仓库定位与 profile 解析 -*- lexical-binding: t; -*-

;;; Commentary:
;; 在图形界面初始化之前运行，只做必须早于启动完成的事：启动优化、
;; 仓库根定位、Android 重定向、profile 解析。
;;
;; Profiles: all
;; Requires: （无——本文件只依赖自身，self-lib 此时不在 load-path）
;;
;; 部署形态：
;; · 桌面标准路径：`~/.config/emacs/` 即仓库本体，入口即仓库文件（零副本）；
;;   分体部署时本文件与 init.el 复制到 Emacs 家目录，仓库本体另行 clone，
;;   靠 `self:repo' 定位代码（不重定向）。
;; · Android：仓库本体在 Termux 家目录 `~/.config/emacs`，入口两文件复制到
;;   Emacs 应用家目录 `~/.emacs.d/`；本文件在下面做一次性重定向。

;;; Code:

;; modules/ 可能有后台补编译的 .elc：源码更新时必须优先加载新源码，
;; 否则更新后的首次启动仍跑旧字节码。
(setq load-prefer-newer t)

(defvar self:repo nil
  "UniEmacs 仓库根目录（末尾带斜杠）。
解析优先级：UNI_EMACS_REPO 环境变量 → 家目录下部署生成的
repo-location.el → 本文件所在目录（含 core/ 时）→ ~/.config/emacs（桌面默认落点）
→ Android 惯例位置。解析失败时为 nil，由 init.el 报错兜底。")

(defvar self:profile nil
  "当前 profile：minimal、portable、standard、ide 之一。
解析顺序：UNI_EMACS_PROFILE 环境变量（非法值警告并按平台推断回退）→
家目录 profile.el（由 `M-x self/set-profile' 写入）→ Android 推断为
portable → 默认 standard。")

(defvar self--startup-file-name-handlers file-name-handler-alist
  "启动前原 file-name-handler-alist，由 self-lib 复位用。")

;; ─── 仓库根解析（只用一次，直接平铺四段） ──────────────────────────

(setq self:repo nil)

;; 1. 环境变量优先。空字符串视为未设置（否则会相对当前目录误判）。
(let ((from-env (getenv "UNI_EMACS_REPO")))
  (when (and from-env
             (> (length from-env) 0)
             (file-directory-p (expand-file-name "core" from-env)))
    (setq self:repo (file-name-as-directory (expand-file-name from-env)))))

;; 2. 家目录下部署时生成的 repo-location.el，内含 (setq self:repo ...)。
;; 文件存在但内容无效（self:repo 仍空或其下无 core/）时回到 nil，
;; 继续走下面的兜底。
(when (and (null self:repo)
           (file-exists-p (expand-file-name "repo-location.el"
                                            user-emacs-directory)))
  (let ((location-file (expand-file-name "repo-location.el"
                                         user-emacs-directory)))
    (condition-case err
        (load location-file nil t)
      (error
       (display-warning
        'self
        (format "仓库位置文件加载失败（%s）：%s"
                location-file (error-message-string err))))))
  (unless (and self:repo
               (condition-case nil
                   (file-directory-p (expand-file-name "core" self:repo))
                 (error nil)))
    (setq self:repo nil)))

;; 3. 本文件所在目录：软链或就地运行场景下其真实路径即仓库根。
(when (and (null self:repo) load-file-name)
  (let ((dir (file-name-directory (file-truename load-file-name))))
    (when (file-directory-p (expand-file-name "core" dir))
      (setq self:repo (file-name-as-directory dir)))))

;; 3b. 桌面默认位置（install.sh 的标准落点）：~/.config/emacs 本身就是
;; 仓库本体时，入口文件即仓库文件，零副本零配置。UNI_EMACS_REPO 与
;; repo-location.el 仍是高级覆盖手段，只是不再需要普通用户了解。
(when (null self:repo)
  (let ((dir (expand-file-name "~/.config/emacs/")))
    (when (file-directory-p (expand-file-name "core" dir))
      (setq self:repo dir))))

;; 4. Android 惯例位置（Termux 家目录下的仓库）。
(when (and (null self:repo)
           (file-directory-p (expand-file-name
                              "core"
                              "/data/data/com.termux/files/home/.config/emacs/")))
  (setq self:repo "/data/data/com.termux/files/home/.config/emacs/"))

;; ─── Android 入口副本：重定向后加载仓库版 ──────────────────────────
;; Platform: android

(if (and self:repo
         (eq system-type 'android)
         (file-directory-p (expand-file-name "core" self:repo))
         (not (file-equal-p user-emacs-directory self:repo)))
    ;; Emacs 家目录里的副本：重定向后加载仓库版本。仓库版里
    ;; user-emacs-directory 已等于仓库，上面的 file-equal-p 成立，
    ;; 不再转发，直接执行下面的本体。
    (progn
      (setq user-emacs-directory self:repo)
      (load (expand-file-name "early-init.el" self:repo) nil t))

  ;; ── 本体（仓库内运行 / 桌面入口副本 / 已重定向后的仓库版） ──

  ;; Android：把 Termux 的 bin 目录前置进 exec-path 与 PATH，让 Emacs 能
  ;; 执行 Termux 里 `pkg install` 的程序（git / rg / sqlite3——org-roam 的
  ;; CLI 后端依赖 sqlite3 才能启用）。GNU 官方 README 建议放在
  ;; early-init.el；未安装 Termux 或未完成同签名重签（见 docs/mobile/）
  ;; 时目录不存在，静默跳过。
  ;; Platform: android
  (when (eq system-type 'android)
    (let ((termux-bin "/data/data/com.termux/files/usr/bin"))
      (when (file-directory-p termux-bin)
        (setenv "PATH" (concat termux-bin path-separator (getenv "PATH")))
        (add-to-list 'exec-path termux-bin))))

  ;; 禁用 package.el 自动初始化（包由各 profile 的包清单管理）；
  ;; 跳过 site-start 与 default.el。
  (setq package-enable-at-startup nil
        inhibit-default-init t
        site-run-file nil)

  ;; frame 参数抑制：初始 frame 不建 menu/tool/scroll bar，
  ;; 省掉先建默认栏再拆的浪费。
  (dolist (param '((menu-bar-lines . 0) (tool-bar-lines . 0)
                   (vertical-scroll-bars . nil)
                   (horizontal-scroll-bars . nil)))
    (add-to-list 'default-frame-alist param))

  ;; TTY frame 初始参数注入（移植自桌面端配置）：daemon client 与
  ;; standalone 启动阶段就继承终端默认前后景，避免短暂显示 Emacs
  ;; 的有色默认 face。t 条目不存在时新建，存在时逐项合入。
  ;; Platform: tty
  (let ((tty-params '((background-color . "unspecified-bg")
                      (foreground-color . "unspecified-fg")
                      (menu-bar-lines . 0)
                      (tool-bar-lines . 0)
                      (vertical-scroll-bars . nil)
                      (horizontal-scroll-bars . nil)))
        (entry (assq t window-system-default-frame-alist)))
    (if entry
        (dolist (param tty-params)
          (setf (alist-get (car param) (cdr entry)) (cdr param)))
      (push (cons t tty-params) window-system-default-frame-alist)))

  ;; 启动性能优化：GC 阈值推高、绕过文件名处理器（启动后由
  ;; self-lib 的 self/restore-startup-perf 复位）。
  (setq gc-cons-threshold most-positive-fixnum
        gc-cons-percentage 0.6
        file-name-handler-alist nil)

  ;; load-path 查找缓存（Emacs 31+ 才有这个变量）：require 时跳过
  ;; 不含目标的目录。boundp 守卫是跨构建变量的合法场景。
  ;; 缓存函数内部用 `regexp-opt' 拼文件名正则，而它是 autoload：在它
  ;; 加载前启用过滤器时，首个 require 会加载 regexp-opt.el，加载动作又
  ;; 触发过滤器 -> 无限递归（Termux 版 Emacs 31.1 实测 "Lisp nesting
  ;; exceeds max-lisp-eval-depth"）。先显式加载再启用。
  (when (boundp 'load-path-filter-function)
    (require 'regexp-opt)
    (setq load-path-filter-function
          #'load-path-filter-cache-directory-files))

  ;; ─── profile 解析：环境变量 → 家目录 profile.el → 平台推断 ──────

  ;; 家目录 profile.el 是「用户在 Emacs 内切换档位」的落点：daemon 从
  ;; shepherd 继承的环境变量改起来要重建 Guix home，所以档位选择另存
  ;; 一个状态文件，由 `M-x self/set-profile'（core/self-lib.el）写入。
  (defun self--profile-from-file ()
    "读家目录 profile.el 里用户选择的档位，没有或非法则返回 nil。
文件内容形如 `(setq self:profile \='standard)'，缺失时由调用方走平台默认值。"
    (let ((file (expand-file-name "profile.el" user-emacs-directory)))
      (when (file-readable-p file)
        (let ((self:profile nil))
          ;; 手写的文件可能语法不完整，读失败按「未设置」处理。
          (condition-case err
              (load file nil t)
            (error
             (display-warning
              'self
              (format "profile.el 读取失败（%s），已忽略。"
                      (error-message-string err)))))
          (cond
           ((memq self:profile '(minimal portable standard ide))
            self:profile)
           ((null self:profile) nil)
           (t
            (display-warning
             'self
             (format "profile.el 里的档位非法（%S），已忽略。" self:profile))
            nil))))))

  ;; 非法值警告一次，并回退到平台推断（与下面两条同逻辑）。
  ;; Platform: android
  (setq self:profile
        (let ((from-env (getenv "UNI_EMACS_PROFILE")))
          (cond
           ((equal from-env "minimal") 'minimal)
           ((equal from-env "portable") 'portable)
           ((equal from-env "standard") 'standard)
           ((equal from-env "ide") 'ide)
           ((and from-env (> (length from-env) 0))
            (display-warning
             'self
             (format "非法的 UNI_EMACS_PROFILE=%S，可选 minimal/portable/standard/ide，已按平台推断回退。"
                     from-env))
            (if (eq system-type 'android) 'portable 'standard))
           ((self--profile-from-file))
           ((eq system-type 'android) 'portable)
           (t 'standard)))))

(provide 'early-init)
;;; early-init.el ends here
