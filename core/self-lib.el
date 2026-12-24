;;; self-lib.el --- 平台谓词、路径常量、进程环境与加载辅助 -*- lexical-binding: t; -*-

;;; Commentary:
;; 四档 profile 共享的基础设施：平台判断、目录常量、外部命令名、进程级
;; 环境设置、profile 加载器、模块耗时记录、启动优化复位、后台补编译。
;; 只读 early-init.el 定义的 `self:repo'、`self:profile' 与
;; `self--startup-file-name-handlers'，不做防御性改写。
;;
;; 路径常量（含 Org 笔记目录与 data/ 本地化数据目录）在本文件里是**唯一
;; 真相源**——功能模块只做 `(defvar self:org-directory)' 这类就近声明，
;; 不再各自 defconst，免得同一路径在四档里悄悄长出四个值。
;;
;; Org 根目录是唯一的例外：`M-x self/org-relocate' 可在 Emacs 内改它，
;; 由 `self:org-config-file' 持久化，启动时在本文件派生路径之前读回；
;; Roam/收件箱/知识库都是它的派生值，不单独可配（见该段注释）。
;;
;; Profiles: all
;; Requires: （无——只读 early-init 的变量，见文件头的 defvar 声明）

;;; Code:

(defgroup self nil
  "UniEmacs 统一配置。"
  :group 'emacs)

;; early-init.el 定义，本文件只读。声明出来是为了单独编译本文件时
;; 不报「引用自由变量」警告；运行时由加载顺序保证已定义。
(defvar self:repo)
(defvar self:profile)
(defvar self--startup-file-name-handlers)

;; ─── 平台谓词 ────────────────────────────────────────────────────
;; Platform: android, gui, tty

(defconst self:android-p (eq system-type 'android)
  "是否运行在 Android 原生 Emacs 上。")

;; GUI 与否跟 frame 走：daemon 启动时还没有图形 frame，`display-graphic-p'
;; 只能看到启动时刻的状态，所以这里保留启动时刻常量。需要按当前 frame
;; 判断时（如新建 frame 的钩子），直接调用 (display-graphic-p [frame])
;; 的函数形式，不要读这两个常量。
(defconst self:gui-p (display-graphic-p)
  "启动时刻是否为图形显示。daemon 场景下可能为 nil，见上面的取舍注释。")

(defconst self:tty-p (not (display-graphic-p))
  "启动时刻是否为终端显示。与 `self:gui-p' 相反，取舍同上。")

;; ─── 前端谓词 ────────────────────────────────────────────────────
;; Frontend: neomacs, gnu
;;
;; 前端是独立于 OS 与显示的一条轴：同一个 Neomacs 二进制跑在 Linux GUI 上，
;; 显示轴仍然是 gui。Neomacs 自报 "GNU Emacs"，`emacs-version' 与
;; `featurep' 都分不出来，所以按进程启动命令的 basename 判断——
;; daemon 内 `command-line-args' 首项是 neomacs，经 neomacsclient 连接的
;; 求值同样发生在该 daemon 里，判定一致。

(defconst self:neomacs-p
  (and (boundp 'command-line-args)
       command-line-args
       (not (null (member (file-name-nondirectory (car command-line-args))
                          '("neomacs" "neomacsclient")))))
  "当前前端是否为 Neomacs（Rust 重写显示层的 GPU Emacs）。
GNU Emacs 下为 nil；Neomacs 专属模块一律用它守卫，不各自重复判定。
注意它的显示能力（`:background-gradient'、光标效果）不随
`self:gui-p' 变化——TTY 下 Neomacs 同样没有这些渲染特性。")

;; ─── 路径常量 ────────────────────────────────────────────────────

;; Platform: android
(defconst self:data-home
  (if (eq system-type 'android)
      "/data/data/com.termux/files/home/"
    (let ((xdg (getenv "XDG_DATA_HOME")))
      (if (and xdg (> (length xdg) 0))
          xdg
        (expand-file-name "~/"))))
  "缓存与持久化状态的根目录。
Android 用 Termux 家目录；其余取 $XDG_DATA_HOME（空字符串视为未设置），
无则回退家目录。沙箱冒烟时 HOME 被隔离，状态自动落进沙箱。")

;; Platform: android
(defconst self:var-directory
  (if (eq system-type 'android)
      (expand-file-name ".local/state/emacs/" self:data-home)
    (let ((xdg (getenv "XDG_STATE_HOME")))
      (if (and xdg (> (length xdg) 0))
          (expand-file-name "emacs/" xdg)
        (expand-file-name "~/.local/state/emacs/"))))
  "持久化状态目录（XDG state 语义），不存在则自动创建。
桌面端走 $XDG_STATE_HOME（缺省 ~/.local/state）；Android 无 XDG，
回退 Termux 家目录下的 .local/state。")

(unless (file-directory-p self:var-directory)
  (make-directory self:var-directory t))

;; Platform: android
(defconst self:cache-directory
  (if (eq system-type 'android)
      (expand-file-name ".cache/emacs/" self:data-home)
    (let ((xdg (getenv "XDG_CACHE_HOME")))
      (if (and xdg (> (length xdg) 0))
          (expand-file-name "emacs/" xdg)
        (expand-file-name "~/.cache/emacs/"))))
  "缓存根目录（$XDG_CACHE_HOME/emacs）：eln 与 elpaca 等放仓库外，
避免污染仓库源码目录。")

(unless (file-directory-p self:cache-directory)
  (make-directory self:cache-directory t))

(defconst self:etc-directory
  (expand-file-name "config/emacs/" self:var-directory)
  "用户自定义文件目录：custom.el 的落点。")

;; ─── Org 与笔记目录 ──────────────────────────────────────────────
;;
;; 平台差异写进默认值定义本身（AGENTS.md §2：平台正交于档位，用平台谓词在
;; 定义处分支，模块里不再重复判断）。桌面端沿用原配置的固定家目录路径，
;; Android 端优先用 Syncthing 同步目录，存在性检测一次，缺失则回退本地。
;;
;; 目录可在 Emacs 内改：`M-x self/org-relocate' 把新根目录写进
;; `self:org-config-file'（状态目录下，不污染仓库），并在当场重算下面的
;; 派生路径、触发 `self/org-relocate-hook'。下次启动由本文件在派生路径**之前**
;; 读回该文件，故四档、各次启动拿到的仍是同一个值。

;; Platform: android
(defconst self:org-default-directory
  (if self:android-p
      (if (file-directory-p "/storage/emulated/0/Data/Syncthing/notebook/org/")
          "/storage/emulated/0/Data/Syncthing/notebook/org/"
        (expand-file-name "org/" user-emacs-directory))
    (expand-file-name "~/Documents/Org/"))
  "平台默认的 Org 根目录（未被用户覆盖时生效）。
桌面端为家目录下的 ~/Documents/Org/；Android 端优先 Syncthing 同步目录，
检测不到时回退仓库内的 org/（保证沙箱与新设备首次启动可用）。")

(defconst self:org-config-file
  (expand-file-name "org-locations.el" self:etc-directory)
  "用户 Org 目录覆盖文件（放 `self:etc-directory' 状态目录，不污染仓库）。
由 `M-x self/org-relocate' 写入，也可手工编辑：只需一行
`(setq self:org-directory \"...\")'。本文件在派生 Roam/收件箱/知识库路径
之前加载，故改动只此一处，派生值自动跟随。")

(defvar self:org-directory self:org-default-directory
  "Org 文件根目录。默认取 `self:org-default-directory'；
用户经 `M-x self/org-relocate'（写 `self:org-config-file'）覆盖。
派生值见 `self--org-recompute-paths'。")

;; 覆盖必须在派生路径之前应用，否则 Roam/收件箱会停在平台默认。文件被
;; 手改坏时不静默吞掉，警示后退回默认，避免整个启动因一份数据文件失败。
(when (file-exists-p self:org-config-file)
  (condition-case err
      (load self:org-config-file nil t)
    (error
     (display-warning 'self-lib
                      (format "Org 目录覆盖文件加载失败（%s），改用平台默认：%s"
                              self:org-config-file (error-message-string err))))))

(defvar self:org-roam-directory
  (expand-file-name "roam" self:org-directory)
  "Org-roam 笔记目录（派生自 `self:org-directory'）。")

(defvar self:org-inbox-file
  (expand-file-name "inbox.org" self:org-directory)
  "Org 收件箱文件（派生自 `self:org-directory'）。")

(defvar self:org-knowledge-directory
  (expand-file-name "experiences" self:org-directory)
  "知识库经验卡片目录（派生自 `self:org-directory'，人类域）。")

;; ─── Org 目录重定位（在 Emacs 内改笔记目录） ─────────────────────
;;
;; 机制分两半：core 改路径并广播，各 Org 模块把**已加载的第三方包变量**
;; （org-directory / org-roam-directory / agenote-*）挂到钩子上跟着走。
;; 这样 core 不必知道 org-roam 的内部变量，模块也不必关心持久化格式。

(defvar self/org-relocate-hook nil
  "Org 根目录被 `self/org-relocate' 改动后运行的钩子（无参数）。
各 Org 模块在此注册刷新函数，把已加载的第三方变量同步到新的
`self:org-directory'；核心路径由 `self--org-recompute-paths' 直接更新。")

(defun self--org-recompute-paths ()
  "按当前的 `self:org-directory' 重算全部派生路径。
改 `self:org-directory' 后必须调用，否则 Roam/收件箱/知识库仍指旧目录。"
  (setq self:org-roam-directory
        (expand-file-name "roam" self:org-directory)
        self:org-inbox-file
        (expand-file-name "inbox.org" self:org-directory)
        self:org-knowledge-directory
        (expand-file-name "experiences" self:org-directory)))

(defun self--org-write-config ()
  "把当前 `self:org-directory' 写进 `self:org-config-file'。
文件是一份最小可读的 Lisp（只有一行 setq），启动时被本文件加载即生效。"
  (let ((dir (file-name-directory self:org-config-file)))
    (unless (file-directory-p dir)
      (make-directory dir t)))
  (with-temp-file self:org-config-file
    (insert ";;; org-locations.el --- 用户 Org 目录覆盖 -*- lexical-binding: t; -*-\n"
            ";; 由 M-x self/org-relocate 写入，也可手工编辑；\n"
            ";; self-lib 在派生 Roam/收件箱路径之前加载本文件。\n\n"
            (format "(setq self:org-directory %S)\n" self:org-directory))))

(defun self--org-move-contents (from to)
  "把 FROM 下的顶层条目搬到 TO（含隐藏文件）。
逐个 `rename-file'，单个失败只警示不中断（跨文件系统或权限不足时
可能失败）。FROM 不存在、或两目录互相嵌套（搬进去会自我递归）时
直接跳过。"
  (when (and (file-directory-p from)
             (not (file-in-directory-p to from))
             (not (file-in-directory-p from to)))
    (unless (file-directory-p to)
      (make-directory to t))
    (dolist (entry (directory-files from t "\\`\\(?:[^.]\\|\\.[^.]\\)"))
      (let ((target (expand-file-name (file-name-nondirectory entry) to)))
        (condition-case err
            (rename-file entry target)
          (error
           (display-warning 'self-lib
                            (format "移动 %s 到 %s 失败：%s"
                                    entry target (error-message-string err)))))))))

(defun self/org-relocate (directory &optional move)
  "把 Org 根目录改到 DIRECTORY，持久化并让已加载的 Org 栈立刻跟随。
交互命令：M-x self/org-relocate；前缀参数（C-u）表示把现有内容搬过去。

这是「在 Emacs 内改笔记目录」的唯一入口：改完后 Roam、收件箱、agenda、
知识库经验卡全部指向新根目录，无需重启，也无需手改仓库源码。目录可以尚
不存在——`self/org-relocate-hook' 上的各模块会补齐自己那部分骨架。

副作用：写 `self:org-config-file'（下次启动直接生效）；是否随迁旧内容由
MOVE 决定，跨设备搬迁失败会逐个报错但不中断。"
  (interactive
   (list (read-directory-name "新的 Org 根目录: "
                              (file-name-as-directory self:org-directory))
         current-prefix-arg))
  (let ((new (file-name-as-directory (expand-file-name directory))))
    (unless (file-directory-p new)
      (make-directory new t))
    (when move
      (self--org-move-contents self:org-directory new))
    (setq self:org-directory new)
    (self--org-recompute-paths)
    (self--org-write-config)
    (run-hooks 'self/org-relocate-hook)
    (message "Org 根目录已改为 %s（已写入 %s）"
             self:org-directory self:org-config-file)))

;; ─── 本地化数据目录 ──────────────────────────────────────────────

(defconst self:i18n-data-directory
  (expand-file-name "data/" self:repo)
  "本地化纯数据文件目录（翻译表、图标资产等字面量数据）。
挂在仓库根下而非 `user-emacs-directory' 下：data/ 是仓库的一部分
（见 AGENTS.md §2 的目录契约），而 user-emacs-directory 只是入口文件的
安装位置——桌面仓库 clone 到任意位置，两者并不相等。")

;; ─── 外部命令声明 ────────────────────────────────────────────────
;;
;; 为什么只写命令名、不写绝对路径：在 GNU Guix 系统上，每次系统升级后
;; /gnu/store/ 里软件包的哈希（即 store path）都会变。把绝对路径硬编码进
;; 配置，升级后旧路径立即失效。这里只记录命令名（如 "git"），由 Emacs 运行时
;; 通过 `exec-path' 动态查找——即便后台守护进程跨代系升级，也能拿到最新工具。

;; Platform: guix
(let* ((guix-profile (or (getenv "GUIX_PROFILE")
                         (expand-file-name "~/.guix-profile")))
       (guix-bin (expand-file-name "bin" guix-profile))
       (local-bin (expand-file-name "~/.local/bin")))
  ;; 候选目录存在的才加入，候选在前（先命中 Guix profile 的显式安装）。
  (when (file-directory-p local-bin)
    (add-to-list 'exec-path local-bin))
  (when (file-directory-p guix-bin)
    (add-to-list 'exec-path guix-bin))
  ;; 把 exec-path 同步写回 process-environment 的 PATH。少了这一步，
  ;; executable-find 找得到（它读 exec-path），但 make-process /
  ;; call-process 派生的子进程仍按启动时的旧 PATH 找命令——LSP、外部工具
  ;; 会出现「Emacs 里找得到、子进程里 not found」的分裂现象。
  ;; 注意 Emacs 内建没有 `set-exec-path' 这个函数（那是若干配置的私有
  ;; 封装），同步 PATH 的办法就是自己用 path-separator 拼回去。
  (setenv "PATH" (mapconcat #'identity exec-path path-separator)))

(defconst self:executable-aspell "aspell"
  "拼写检查程序名，供 ispell-program-name 使用。")

(defconst self:executable-agenote "agenote"
  "卡片盒笔记工具 agenote 的命令名。")

(defconst self:executable-direnv "direnv"
  "direnv 的命令名，用于环境加载检测。")

(defconst self:executable-git "git"
  "git 的命令名，供状态查询一类命令直接拼进进程参数。")

(defconst self:executable-godot "godot"
  "Godot 编辑器的命令名，供 gdscript-mode 指定解释器。")

;; ─── 进程运行环境 ────────────────────────────────────────────────
;;
;; 描述的是 Emacs **进程**而非「用户会话」的行为：任何模块被 require 之前
;; 就该生效，且不随某档的模块清单增减而反复重设。全部是内建变量，四档共用。
;; （垃圾回收节律另见 `self/restore-startup-perf'，由 Emacs 内建定时器负责。）

;; 子进程、显示与输入流畅度（Emacs 32 核心调优）：
;; · 抬高 read-process-output-max 提升 LSP 与终端吞吐，关自适应读缓冲降延迟；
;; · bidi 固定左到右并禁用双向括号算法（BPA），跳过每行双向排版扫描；
;; · 连续输入/滚动时跳过即时 font-lock（空闲间隙补全），禁止 GC 压缩字体缓存，
;;   消除中英混排与 Nerd Font 滚动时的微卡顿；
;; · PGTK（Wayland）下把 GTK 事件等待超时从 100ms 压到 1ms；
;; · 非活动窗口不绘空心光标与选区，聚焦更清晰且减少无效重绘。
(setq-default bidi-display-reordering 'left-to-right
              bidi-paragraph-direction 'left-to-right
              cursor-in-non-selected-windows nil)

(setq read-process-output-max (* 4 1024 1024)
      process-adaptive-read-buffering nil
      fast-but-imprecise-scrolling t
      bidi-inhibit-bpa t
      redisplay-skip-fontification-on-input t
      jit-lock-defer-time 0
      inhibit-compacting-font-caches t
      highlight-nonselected-windows nil
      use-short-answers t
      scroll-preserve-screen-position t
      help-window-select t
      next-error-message-highlight 'keep
      window-combination-resize t
      kill-buffer-delete-auto-save-files t
      undo-limit (* 8 1024 1024)
      undo-strong-limit (* 12 1024 1024))

(when (boundp 'pgtk-wait-for-event-timeout)
  (setq pgtk-wait-for-event-timeout 0.001))

;; 启动问候语与图形弹窗：安静启动。
;; use-dialog-box / use-file-dialog 在无 GTK 端口时本来也会自动回退，
;; 这里显式关掉以免桌面端弹出原生对话框打断输入。
(setq inhibit-startup-screen t
      initial-scratch-message nil
      ring-bell-function 'ignore
      confirm-kill-processes nil
      use-dialog-box nil
      use-file-dialog nil)

;; ─── 跨模块共享的能力与阈值（唯一真相源） ─────────────────────────
;;
;; 曾被多个模块各自重复声明的变量归并于此；模块侧只写不带值的 defvar。

(defconst self:font-family "Maple Mono NF CN"
  "主字体家族名（中英等宽 + Nerd 图标字形），全配置唯一真相源。
self-theme 的外观应用、self-ui-touch 触屏档与 self-bootstrap 的安装
判定都读它。ide 档不另换字体族，编辑区、顶栏和终端沿用这里。
普通版 Maple Mono 无 NF 图标字形，装了也不算数（判定只认这个全名）。")

(defcustom self:large-file-size-threshold (* 2 1024 1024)
  "关闭高成本显示功能的文件大小阈值（字节）。
self-theme 的行号开关与 self-prog 的大文件降级共用同一阈值。"
  :type 'integer
  :group 'self)

;; ─── profile 加载器 ──────────────────────────────────────────────

(defun self/load-profile (profile)
  "加载 profiles/<PROFILE>.el，PROFILE 为 minimal、portable、standard、ide 之一。
加载失败时报错并带上 profile 名与文件路径。成功返回 t。"
  (interactive
   (list (let ((name (completing-read
                      "Profile (minimal/portable/standard/ide): "
                      '("minimal" "portable" "standard" "ide") nil t)))
           (cond
            ((equal name "minimal") 'minimal)
            ((equal name "portable") 'portable)
            ((equal name "ide") 'ide)
            (t 'standard)))))
  ;; load 是文件 I/O，condition-case 包裹是允许的场景。
  (setq self--module-timings nil
        self--skipped-modules nil
        self--failed-modules nil
        self--require-stopped nil)
  (let ((file (expand-file-name (format "profiles/%s.el" profile)
                                self:repo)))
    (condition-case err
        (progn
          (load file nil nil)
          (message "UniEmacs: 已加载 profile %s" profile)
          t)
      (error
       (error "UniEmacs: 加载 profile %s 失败（%s）：%s"
              profile file (error-message-string err))))))

(defun self/set-profile (profile)
  "把 PROFILE 写入家目录 profile.el，下次启动生效。
PROFILE 为 minimal、portable、standard、ide 之一。优先级方面
UNI_EMACS_PROFILE 环境变量更高，存在时本文件被忽略；删除
profile.el 即回到平台默认档（桌面 standard）。本命令不改当前会话
已加载的模块，切换后需重启 Emacs，daemon 用
`herd restart emacs-daemon'。"
  (interactive
   (list (intern (completing-read "Profile: "
                                  '("minimal" "portable" "standard" "ide")
                                  nil t))))
  (let ((file (expand-file-name "profile.el" user-emacs-directory)))
    (with-temp-file file
      (insert ";;; profile.el --- UniEmacs 档位选择 -*- lexical-binding: t; -*-\n"
              ";; 由 M-x self/set-profile 生成；删除本文件即回到默认档（standard）。\n"
              (format "(setq self:profile '%s)\n" profile)))
    (message "已写入 %s：下次启动加载 %s 档（当前会话不变）。" file profile)))

;; ─── 个人可选层开关与加载 ─────────────────────────────────────────
;;
;; 个人层模块集中在 modules/personal/ 与 profiles/personal.el，由
;; standard / ide 档末尾经 `self/load-personal-layer' 按开关加载。优先级：
;; 环境变量 UNI_EMACS_PERSONAL（1/0）→ personal.el 覆盖 → 桌面档且个人包已存在。

(defconst self:personal-config-file
  (expand-file-name "personal.el" self:etc-directory)
  "个人模块层开关覆盖文件（放 `self:etc-directory' 状态目录，不污染仓库）。
由 `M-x self/toggle-personal-modules' 写入，内容形如
`(setq self:enable-personal-modules t)'；环境变量 UNI_EMACS_PERSONAL
（1 开 / 0 关）优先级更高。")

(defvar self:enable-personal-modules nil
  "个人模块层开关覆盖值，由 `self:personal-config-file' 在启动时读入。")

(when (file-exists-p self:personal-config-file)
  (condition-case err
      (load self:personal-config-file nil t)
    (error
     (display-warning 'self-lib
                      (format "个人层开关文件加载失败（%s），按自动探测处理：%s"
                              self:personal-config-file (error-message-string err))))))

(defun self/personal-layer-enabled-p ()
  "判断个人模块层是否启用（优先级从高到低）：
1. 环境变量 `UNI_EMACS_PERSONAL' 为 \"1\" 开启、\"0\" 关闭；
2. 覆盖文件 `self:personal-config-file' 存在时取 `self:enable-personal-modules'；
3. 自动探测：仅 standard / ide 档且个人包（agenote / superchat / dsh-emacs）
   已有任一个可 locate 时默认开启，全新安装默认关闭。"
  (let ((env (getenv "UNI_EMACS_PERSONAL")))
    (cond
     ((equal env "1") t)
     ((equal env "0") nil)
     ((file-exists-p self:personal-config-file)
      (and self:enable-personal-modules t))
     ((and (memq self:profile '(standard ide))
           (or (locate-library "agenote")
               (locate-library "superchat")
               (locate-library "dsh-emacs")))
      t)
     (t nil))))

(defun self/load-personal-layer ()
  "在 `self/personal-layer-enabled-p' 为真时加载 profiles/personal.el。
只供 `profiles/standard.el' 与 `profiles/ide.el' 末尾调用；加载过则跳过（幂等）。
加载失败直接报错，个人层是显式启用的可选层。"
  (when (and (self/personal-layer-enabled-p)
             (not (featurep 'self-profile-personal)))
    (let ((file (expand-file-name "profiles/personal.el" self:repo)))
      (condition-case err
          (load file nil nil)
        (error
         (error "UniEmacs: 加载个人层失败（%s）：%s"
                file (error-message-string err)))))))

(defun self/toggle-personal-modules ()
  "切换个人模块层开关并写入 `self:personal-config-file'，下次启动生效。
交互命令：M-x self/toggle-personal-modules；当前会话不改变已加载模块。
环境变量 UNI_EMACS_PERSONAL 优先级高于本文件时，其值仍生效。"
  (interactive)
  (let ((next (not (self/personal-layer-enabled-p)))
        (dir (file-name-directory self:personal-config-file)))
    (unless (file-directory-p dir)
      (make-directory dir t))
    (with-temp-file self:personal-config-file
      (insert ";; 由 M-x self/toggle-personal-modules 生成；\n"
              ";; 环境变量 UNI_EMACS_PERSONAL（1 开 / 0 关）优先于本文件。\n"
              (format "(setq self:enable-personal-modules %s)\n"
                      (if next "t" "nil"))))
    (setq self:enable-personal-modules next)
    (message "个人模块层已%s（写入 %s，下次启动生效）。"
             (if next "开启" "关闭") self:personal-config-file)))

;; ─── 模块耗时记录与排障环境变量 ──────────────────────────────────

(defvar self--module-timings '()
  "已加载模块的耗时表，元素为 (FEATURE . 秒数）。
由 `self/require-all' 记录，供 `self/startup-report' 打印。")

(defvar self--skipped-modules '()
  "本次加载被跳过的模块列表（符号，按加载顺序）。
来源：`UNI_EMACS_SKIP_MODULES' 与 `UNI_EMACS_STOP_AFTER' 截断后的剩余模块。")

(defvar self--failed-modules '()
  "安全模式下加载失败的模块表，元素为 (FEATURE . 错误消息字符串)。")

(defvar self--require-stopped nil
  "是否已命中 `UNI_EMACS_STOP_AFTER' 截断点。
保存在跨多次 `self/require-all' 调用间，避免后续可选层绕过截断。")

(defun self--env-enabled-p (name)
  "环境变量 NAME 的值是否为字符串 \"1\"。"
  (equal (getenv name) "1"))

(defun self--env-module-list (name)
  "读取逗号分隔的环境变量 NAME，返回去空白的模块名字符串列表。"
  (let ((value (getenv name)))
    (when value
      (let (names)
        (dolist (part (split-string (replace-regexp-in-string
                                          "[ \t\n\r]+" "" value)
                                        "," t))
          (push part names))
        (nreverse names)))))

(defun self--env-module-name (name)
  "读取环境变量 NAME 中的单个模块名（去掉空白），未设置或为空时返回 nil。"
  (let ((trimmed (replace-regexp-in-string
                 "[ \t\n\r]+" "" (or (getenv name) ""))))
    (when (> (length trimmed) 0)
      trimmed)))

(defun self--record-timing (feat start)
  "把 FEAT 从 START 起的耗时记入 `self--module-timings'。"
  (push (cons feat (float-time (time-subtract (current-time) start)))
        self--module-timings))

(defun self--load-module-with-timing (feat debug)
  "加载 FEAT 并记录耗时；DEBUG 非 nil 时打印 [load] 行。"
  (let ((start (current-time)))
    (require feat)
    (self--record-timing feat start)
    (when debug
      (message "[load] %s ... %.3fs" feat
               (cdr (assoc feat self--module-timings))))
    t))

(defun self--load-module-safe (feat debug)
  "安全模式下加载 FEAT；失败时不中断并记入 `self--failed-modules'。"
  (condition-case err
      (self--load-module-with-timing feat debug)
    (error
     (let ((msg (error-message-string err)))
       (setq self--failed-modules
             (append self--failed-modules (list (cons feat msg))))
       (display-warning 'self-lib
                        (format "UniEmacs: 模块 %s 加载失败：%s" feat msg))
       nil))))

(defun self/require-all (&rest features)
  "按序 require FEATURES，并把耗时与排障状态累加记入对应变量。
供各 profile 与可选层文件使用；同一次启动可调用多次而不覆盖先前计时。
默认加载失败直接报错中断：profile 的 require 序列即依赖契约，不静默跳过。
环境变量：`UNI_EMACS_SKIP_MODULES'（逗号分隔，命中跳过）、
`UNI_EMACS_STOP_AFTER'（加载完该模块即停，其余记入跳过）、
`UNI_EMACS_SAFE_MODE'（=1 时单个模块失败不中断）、
`UNI_EMACS_DEBUG'（=1 时打开 debug-on-error 并打印每个模块耗时）。"
  (let ((debug (self--env-enabled-p "UNI_EMACS_DEBUG"))
        (safe (self--env-enabled-p "UNI_EMACS_SAFE_MODE"))
        (skip (self--env-module-list "UNI_EMACS_SKIP_MODULES"))
        (stop-after (self--env-module-name "UNI_EMACS_STOP_AFTER")))
    (when debug
      (setq debug-on-error t))
    (dolist (feat features)
      (let ((name (symbol-name feat)))
        (cond
         ((or self--require-stopped (member name skip))
          (setq self--skipped-modules
                (append self--skipped-modules (list feat)))
          (message "UniEmacs: 跳过模块 %s" name))
         (t
          (if safe
              (self--load-module-safe feat debug)
            (self--load-module-with-timing feat debug))
          (when (equal name stop-after)
            (setq self--require-stopped t))))))))

(defun self--format-timing (entry)
  "把 (FEATURE . 秒数) 格式化为可读字符串。"
  (format "%s %.3fs" (car entry) (cdr entry)))

(defun self--startup-report-text ()
  "生成 `*UniEmacs 启动报告*' 的完整文本。"
  (let* ((entries (reverse self--module-timings))
         (total 0.0)
         (top (seq-take (sort (copy-sequence entries)
                              (lambda (a b) (> (cdr a) (cdr b))))
                        5)))
    (dolist (entry entries)
      (setq total (+ total (cdr entry))))
    (concat
     (format "=== UniEmacs 启动报告 ===\nprofile: %s\n总耗时: %.3fs（已加载 %d 个模块）\n\n"
             self:profile total (length entries))
     (format "── 最慢 Top %d ──\n%s\n\n" (length top)
             (mapconcat #'self--format-timing top "\n"))
     "── 各模块（加载顺序）──\n"
     (mapconcat #'self--format-timing entries "\n")
     "\n\n── 已跳过模块 ──\n"
     (if self--skipped-modules
         (mapconcat #'symbol-name self--skipped-modules "\n")
       "（无）")
     "\n\n── 失败模块 ──\n"
     (if self--failed-modules
         (mapconcat (lambda (entry)
                      (format "%s: %s" (car entry) (cdr entry)))
                    self--failed-modules "\n")
       "（无）"))))

(defun self--show-startup-report-buffer ()
  "在 `*UniEmacs 启动报告*' buffer 中展示启动报告。"
  (let ((buf (get-buffer-create "*UniEmacs 启动报告*")))
    (with-current-buffer buf
      (fundamental-mode)
      (erase-buffer)
      (insert (self--startup-report-text))
      (goto-char (point-min)))
    (pop-to-buffer buf)))

(defun self/startup-report ()
  "在 echo 区打印模块总耗时；交互调用时打开完整启动报告 buffer。"
  (interactive)
  (if (null self--module-timings)
      (message "UniEmacs: 尚未记录模块耗时")
    (let ((total 0.0))
      (dolist (entry self--module-timings)
        (setq total (+ total (cdr entry))))
      (message "UniEmacs 模块总耗时 %.3fs（共 %d 个模块，C-c D r 查看完整报告）"
               total (length self--module-timings)))
    (when (called-interactively-p 'any)
      (self--show-startup-report-buffer))))

;; ─── 启动优化复位 ────────────────────────────────────────────────

(defconst self:idle-gc-delay 10
  "空闲 GC 定时器的间隔秒数。
只在 Emacs 没有输入时触发，避免把完整回收插进连续编辑的按键路径。")

(defvar self--idle-gc-timer nil
  "UniEmacs 空闲 GC 定时器。")

(defun self/idle-gc ()
  "在没有待处理输入或活动 minibuffer 时运行一次原生 GC。"
  (when (and (not (input-pending-p))
             (not (active-minibuffer-window)))
    (garbage-collect)))

(defun self/enable-idle-gc ()
  "启用可重复、可取消的空闲 GC 定时器。
重复加载配置时先取消旧定时器，避免每次重载都增加一条 GC 调度链。"
  (when (timerp self--idle-gc-timer)
    (cancel-timer self--idle-gc-timer))
  (setq self--idle-gc-timer
        (run-with-idle-timer self:idle-gc-delay self:idle-gc-delay
                             #'self/idle-gc)))


;; Platform: android
(defun self/restore-startup-perf ()
  "恢复 GC 稳态阈值与文件名处理器，空闲时回收一次启动垃圾。
挂在 `emacs-startup-hook' 上：after-init 的首屏生成仍在高阈值下进行。
桌面取 64MB 压低编辑期 GC 触发频率，Android 保守取 32MB 控制内存占用。
（移植自移动端配置的同名函数语义。）"
  (setq gc-cons-threshold (if self:android-p
                              (* 32 1024 1024)
                            (* 64 1024 1024))
        gc-cons-percentage 0.1)
  ;; early-init 未运行的极端场景下变量不存在，boundp 兜底。
  (when (boundp 'self--startup-file-name-handlers)
    (setq file-name-handler-alist self--startup-file-name-handlers))
  (self/enable-idle-gc))

(add-hook 'emacs-startup-hook #'self/restore-startup-perf)

;; ─── modules 后台补编译 ──────────────────────────────────────────
;; 源码慢于字节码；空闲时逐文件补齐。byte-compile 跑在主线程同步执行、
;; 期间阻塞输入，所以间隔取 2 秒：有输入即重置计时，真正避让用户。

(defcustom self:compile-on-idle (not (equal (getenv "UNI_EMACS_NO_COMPILE") "1"))
  "是否允许空闲时后台补编译 modules/ 的过期 .elc。
为 nil 时跳过后台编译，避免排障时旧字节码混入；启动前设环境变量
UNI_EMACS_NO_COMPILE=1 可默认关闭。"
  :type 'boolean
  :group 'self)

(defvar self--compile-timer nil
  "空闲后台补编译的待触发定时器。")

(defun self/lib--el-stale-p (el)
  "EL 对应的 .elc 缺失或旧于源码时返回非 nil。"
  (let ((elc (concat el "c")))
    (when (file-exists-p el)
      (let ((el-attributes (file-attributes el))
            (elc-attributes (and (file-exists-p elc)
                                 (file-attributes elc))))
        (or (null elc-attributes)
            (and el-attributes
                 (time-less-p (file-attribute-modification-time
                               elc-attributes)
                              (file-attribute-modification-time
                               el-attributes))))))))

(defun self/compile-modules ()
  "编译 modules/ 下缺失或过期的 .el，编完一个再约下一轮。"
  (when self:compile-on-idle
    (let ((stale '()))
      (dolist (el (directory-files-recursively
                   (expand-file-name "modules" self:repo) "\\.el\\'"))
        (when (self/lib--el-stale-p el)
          (push el stale)))
      (setq stale (nreverse stale))
      (when stale
        ;; 空闲编译一次只编一个文件，而且当时没加载那个模块的依赖。
        ;; bytecomp 的警告走 display-warning，会把 *Compile-log* 弹到
        ;; 用户正在看的窗口上（minimal 档编 self-terminal 时实测如此）。
        ;; 警告仍写进 *Compile-log*，只是不弹窗。
        (let ((warning-suppress-types '((bytecomp))))
          (condition-case err
              (byte-compile-file (car stale))
            (error
             (display-warning
              'self-lib
              (format "后台编译 %s 失败：%s"
                      (car stale) (error-message-string err))))))
        (setq self--compile-timer
              (run-with-idle-timer 2 nil #'self/compile-modules))))))

(defun self/lib--schedule-compile ()
  "启动后若允许且 modules/ 可写，空闲 8 秒后开始后台补编译。"
  (when (timerp self--compile-timer)
    (cancel-timer self--compile-timer))
  (setq self--compile-timer nil)
  (when (and self:compile-on-idle
             (file-writable-p (expand-file-name "modules" self:repo)))
    (setq self--compile-timer
          (run-with-idle-timer 8 nil #'self/compile-modules))))

(add-hook 'emacs-startup-hook #'self/lib--schedule-compile)

;; ─── 上游 defface 修补 ────────────────────────────────────────────
;; 一些上游包的 defface 用反引号在 spec 里内联求值 face-foreground /
;; face-background 之类的取色式（svg-lib 按钮 face、treemacs
;; fringe-indicator face 都是此类）；daemon 启动时尚无 GUI 帧，取色式
;; 求值出 nil。defface 对现存帧 recalc 时 nil 直达 C 层，打出
;; "nil value is invalid" 警告——警告在 defface 执行当下发生，事后改
;; spec 拦不住，只能在 `set-face-attribute' 入口归一化。
;; xfaces.c 的 HANDLE_INVALID_NIL_VALUE 只检查 :foreground /
;; :distant-foreground / :background 三个 attr 的 nil，且该宏自身就把
;; nil 改写成 unspecified——advice 做同样的替换，语义与上游兜底完全一致。

(defun self/lib--face-attr-de-nil (args)
  "把 `set-face-attribute' 参数 plist 中三个颜色 attr 的 nil 值改为 unspecified。
ARGS 是 (face frame &rest attrs) 形状的调用参数列表（:filter-args advice）。"
  (let ((tail (cddr args)))
    (while tail
      (when (and (memq (car tail) '(:foreground :background :distant-foreground))
                 (null (cadr tail)))
        (setcar (cdr tail) 'unspecified))
      (setq tail (cddr tail))))
  args)

(advice-add 'set-face-attribute :filter-args #'self/lib--face-attr-de-nil)

(provide 'self-lib)
;;; self-lib.el ends here
