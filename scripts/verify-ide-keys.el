;;; verify-ide-keys.el --- 核对 ide 档的 IDEA 键图、帮助数据源、鼠标与菜单 -*- lexical-binding: t; -*-

;;; Commentary:
;; 在 ide 档 init 之后用 -l 加载。任何一项不符就 error，成功打印
;; IDE-KEYS-OK。不单独求值：它读的是已经装好的键图、帮助数据源与菜单。

;;; Code:

(defvar self:ide-keymap-rebinds)
(defvar self:ide-keymap-binds)
(defvar self:ide-keymap-group)
(defvar self:ide-key-aliases)
(defvar self:binding-spec)
(defvar self:modeline-layout)

(defun verify-ide-keys--expect (key command)
  "全局键 KEY 必须绑到 COMMAND，否则报错退出。
cua 会把 C-v 改成 `cua-paste'（仍然是粘贴），这算通过。"
  (let ((bound (keymap-lookup global-map key)))
    (unless (or (eq bound command)
                (and (eq command 'yank) (eq bound 'cua-paste)))
      (error "IDE-KEYS %s => %s，期望 %s" key bound command))))

(defun verify-ide-keys--spec-entry (key)
  "返回 `self:binding-spec' 中全局键 KEY 的条目，没有则 nil。"
  (seq-find (lambda (item)
              (and (equal key (plist-get item :key))
                   (eq (or (plist-get item :mode) 'global) 'global)))
            self:binding-spec))

(defun verify-ide-keys--expect-spec (key)
  "KEY 必须登记在 `self:binding-spec' 的全局条目里并带 IDEA 分组。"
  (let ((entry (verify-ide-keys--spec-entry key)))
    (unless entry
      (error "IDE-KEYS binding-spec 缺少全局键 %s" key))
    (unless (equal (plist-get entry :group) self:ide-keymap-group)
      (error "IDE-KEYS %s 分组 => %s，期望 %s"
             key (plist-get entry :group) self:ide-keymap-group))))

(defun verify-ide-keys--menu-rows (map)
  "从右键菜单 MAP 取出 (COMMAND . KEYS) 列表。"
  (let (rows)
    (map-keymap
     (lambda (_key binding)
       (when (and (listp binding) (eq (car binding) 'menu-item))
         (push (cons (nth 2 binding)
                     (plist-get (nthcdr 3 binding) :keys))
               rows)))
     map)
    (nreverse rows)))

(defun verify-ide-keys--table-key (command)
  "在 IDEA 键图两表里查 COMMAND 的键串，找不到返回 nil。"
  (let ((entry (seq-find (lambda (item) (eq (nth 1 item) command))
                         (append self:ide-keymap-rebinds
                                 self:ide-keymap-binds))))
    (and entry (nth 0 entry))))

(defun verify-ide-keys--menu-command-key (command)
  "查菜单 COMMAND 在 IDEA 键图里的期望键串（经 `self:ide-key-aliases' 桥接）。"
  (verify-ide-keys--table-key
   (or (cdr (assq command self:ide-key-aliases)) command)))

(defun verify-ide-keys--check-menu ()
  "核对「代码」子菜单的 :keys 与当前 IDEA 键图一致。"
  (let ((rows (verify-ide-keys--menu-rows (self/ide--code-menu))))
    (unless rows
      (error "IDE-KEYS 代码右键菜单为空"))
    (dolist (row rows)
      (let ((command (car row))
            (keys (cdr row))
            (expected (verify-ide-keys--menu-command-key (car row))))
        (unless (equal keys expected)
          (error "IDE-KEYS 菜单 %s :keys=%S，期望 %S"
                 command keys expected))))))

(dolist (item self:ide-keymap-rebinds)
  (verify-ide-keys--expect (nth 0 item) (nth 1 item))
  (verify-ide-keys--expect-spec (nth 0 item)))
(dolist (item self:ide-keymap-binds)
  (verify-ide-keys--expect (nth 0 item) (nth 1 item))
  (verify-ide-keys--expect-spec (nth 0 item)))

(unless (bound-and-true-p cua-mode)
  (error "IDE-KEYS cua-mode 未启用"))

(dolist (pair '(("C-<mouse-1>" . xref-find-definitions-at-mouse)
                ("C-M-<mouse-1>" . xref-find-references-at-mouse)
                ("M-<down-mouse-1>" . self/mc-add-cursor-on-click)))
  (let ((bound (keymap-lookup global-map (car pair))))
    (unless (eq bound (cdr pair))
      (error "IDE-KEYS 鼠标键 %s => %s，期望 %s"
             (car pair) bound (cdr pair)))))

(unless (keymapp (keymap-lookup global-map "C-c"))
  (error "IDE-KEYS C-c 不再是前缀"))
(unless (keymapp (keymap-lookup global-map "C-x"))
  (error "IDE-KEYS C-x 不再是前缀"))
(unless (eq (keymap-lookup minibuffer-local-map "C-f") 'forward-char)
  (error "IDE-KEYS 迷你缓冲 C-f => %s" (keymap-lookup minibuffer-local-map "C-f")))
(unless (eq (keymap-lookup global-map "C-z") 'undo)
  (error "IDE-KEYS C-z => %s" (keymap-lookup global-map "C-z")))
(unless (eq (keymap-lookup global-map "C-/") 'comment-line)
  (error "IDE-KEYS C-/ => %s" (keymap-lookup global-map "C-/")))
(unless (eq self:modeline-layout 'idea)
  (error "IDE-KEYS 状态栏布局 => %s" self:modeline-layout))
(unless (eq (keymap-lookup global-map "<f1> ?") 'self/show-help)
  (error "IDE-KEYS <f1> ? => %s" (keymap-lookup global-map "<f1> ?")))
(unless (eq (keymap-lookup global-map "<menu>") 'context-menu-open)
  (error "IDE-KEYS <menu> => %s" (keymap-lookup global-map "<menu>")))
(unless (assoc self:ide-keymap-group (self/binding-help-sections))
  (error "IDE-KEYS 帮助页缺少分组 %s" self:ide-keymap-group))

(verify-ide-keys--check-menu)

(message "IDE-KEYS-OK")

;;; verify-ide-keys.el ends here
