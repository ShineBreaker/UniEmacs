;;; self-superchat.el --- Superchat：跑在 Emacs 里的 Agent 循环 -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Profiles: standard, ide
;; Requires: self-keys（`self/bind'、`self/declare-binding-group'）、
;;           self-lib（`self:var-directory'）
;; Packages: superchat
;;
;; Superchat 是 Emacs 内的 Agent 循环：模型在会话里读写 buffer、跑 Elisp
;; 与 shell，每一步都记进 Tape（`superchat-directory' 下的 SQLite），
;; `/learn' 能把做通的流程沉淀成 skill。`M-x superchat' 在当前项目开会话。
;;
;; 模型接入：本机 magpie 网关
;; --------------------------
;; 上游内置的 provider 都是公有云服务；任意 OpenAI 兼容端点要自己往
;; `superchat-llm-providers' 加一条（上游 docs/reference.md 的 Providers
;; 一节就是这么写的）。这里加的是本机 magpie 网关：OpenAI Chat
;; Completions 协议，只监听 127.0.0.1，本机调用不需要 key（upstream 的
;; 无 key 占位串 "none" 网关照收）。
;;
;; 模型清单不写死在配置里：它从 pi 的 `~/.config/pi/models.json' 读——
;; 那是 magpie 给 pi 写入的同一份清单，id、上下文窗口、最大输出、是否
;; 思考都在里面。pi 那边连上新模型，重启后这里 `/model' 跟着看到，不用
;; 两边各维护一份（模型集合在首次使用时构建并缓存，会话中不重读）。
;; 文件缺失或没有 magpie 段时退回只含默认模型的一条，`M-x superchat'
;; 照常可用。
;;
;; 默认模型 `auto/deepseek-v4.1-flash' 是 magpie 的路由组（当前落到
;; DeepSeek V4.1 Flash，换后端不需要改这里）。`superchat-llm-reasoning'
;; 保持 nil，即不显式要求思考强度；要固定档位就设成 high / low 等。
;;
;; 状态落盘：Tape、笔记与 skill 都收进 `self:var-directory'，跟本配置
;; 其余持久化状态一样按 XDG state 语义存放，不写进 ~/.config/emacs。
;;
;; 加载策略：`:defer t'。第一次 `M-x superchat' 或按 C-c a s s 时才载入
;; 包；provider 条目与默认模型在那一刻装好，启动期不读 JSON、不连网关。
;;
;; 键位（`C-c a' 前缀由 self-keys 声明）：
;;   C-c a s s  开会话
;;   C-c a s a  就选区提问
;;   C-c a s r  改写选区

;;; Code:

(require 'json)

(declare-function self/bind (key target description group &rest properties))
(declare-function self/declare-binding-group (key description))
(declare-function superchat-bridge-openai-compatible-provider
                  "superchat-bridge-providers" (&rest args))

;; 变量由 superchat / superchat-llm 定义，先声明出来让编译器认识。
(defvar self:var-directory)
(defvar superchat-directory)
(defvar superchat-llm-providers)
(defvar superchat-llm-provider)
(defvar superchat-llm-model)

;; ─── magpie：endpoint、默认模型与 pi 的模型清单 ────────────────────

(defconst self:superchat-provider "magpie"
  "`superchat-llm-providers' 里本机网关的条目名。")

(defconst self:superchat-base-url "http://127.0.0.1:3425/v1"
  "magpie 网关的 OpenAI Chat Completions 端点；pi 的模型清单没有时用它。")

(defconst self:superchat-default-model "auto/deepseek-v4.1-flash"
  "会话的默认模型：magpie 的 DeepSeek V4.1 Flash 路由组。")

(defcustom self:superchat-pi-models-file
  (expand-file-name "~/.config/pi/models.json")
  "pi 的模型清单文件；magpie 段里的模型元数据是 superchat 的模型来源。
文件读不到或没有 magpie 段时，superchat 只提供默认模型一条。"
  :type 'file
  :group 'self)

(defun self/superchat--model-spec (model)
  "把 MODEL 转成 provider 需要的模型 plist。
MODEL 是 `json-read-file' 解出的 alist，字段名与 pi 的 models.json 一致；
plist 的键是 `superchat-bridge-openai-compatible-provider' 认的那几个。"
  (list :id (alist-get 'id model)
        :context-window (alist-get 'contextWindow model)
        :max-tokens (alist-get 'maxTokens model)
        :reasoning (eq (alist-get 'reasoning model) t)))

(defun self/superchat--pi-magpie ()
  "返回 pi 模型清单里 magpie 段的 (BASE-URL . MODELS)。
MODELS 是 `superchat-bridge-openai-compatible-provider' 要的 plist 列表；
文件不可读、JSON 解析失败或没有 magpie 段时返回 nil。"
  (when (file-readable-p self:superchat-pi-models-file)
    (condition-case nil
        (let* ((json-array-type 'list)
               (json-object-type 'alist)
               (json-key-type 'symbol)
               (data (json-read-file self:superchat-pi-models-file))
               (provider (alist-get 'magpie (alist-get 'providers data))))
          (when provider
            (let (models)
              (dolist (model (alist-get 'models provider))
                (push (self/superchat--model-spec model) models))
              (cons (alist-get 'baseUrl provider) (nreverse models)))))
      ;; 只兜文件 I/O 与 JSON 语法：坏文件不能拖垮整个包清单的构建。
      (error nil))))

(defun self/superchat--fallback-model ()
  "pi 的模型清单不可用时提供的唯一一条默认模型。
数值取自 pi 里 `auto/deepseek-v4.1-flash' 那条（1M 上下文、384k 输出、
支持思考），即使 pi 不在也不至于退回 128k/16k 的默认值。"
  (list :id self:superchat-default-model
        :context-window 1000000
        :max-tokens 384000
        :reasoning t))

(defun self/superchat--magpie-provider ()
  "返回本机 magpie 网关的 bridge provider。
端点与模型清单优先取 pi 的 models.json，让两个 agent 共享同一份模型
元数据；取不到时用本文件里的常量与默认模型兜底。无 key 时 bridge 发
占位串 \"none\"，magpie 本机照收。"
  (let* ((from-pi (self/superchat--pi-magpie))
         (base-url (or (car from-pi) self:superchat-base-url))
         (models (or (cdr from-pi) (list (self/superchat--fallback-model)))))
    (superchat-bridge-openai-compatible-provider
     :id self:superchat-provider
     :name "Magpie"
     :base-url base-url
     :models models)))

;; ─── 包的 autoload 与默认配置 ──────────────────────────────────────
;;
;; 包管理器（Guix 生成 autoloads、elpaca 构建时生成）会负责真正的
;; autoload；这里按上游 docs/reference.md 的「Installing by hand」再声明
;; 一遍，是为了不依赖 site-start 的加载顺序。重复定义 autoload 无副作用。

(unless (fboundp 'superchat)
  (autoload 'superchat "superchat-chat" "开始或打开 Superchat 会话。" t))
(unless (fboundp 'superchat-ask)
  (autoload 'superchat-ask "superchat-inline" "就选区向 Superchat 提问。" t))
(unless (fboundp 'superchat-rewrite)
  (autoload 'superchat-rewrite "superchat-inline" "让 Superchat 改写选区。" t))

;; `superchat' 加载时（→ superchat-chat → superchat-llm）先登记 provider，
;; 再设默认 provider/model；两者都必须在第一次请求之前就位。
(use-package superchat
  :defer t
  ;; 包不在编译期加载：provider 函数只用 `declare-function' 声明，
  ;; :config 在第一次 `M-x superchat' 时才跑。
  :no-require t
  :config
  (require 'superchat-llm)
  (push (cons self:superchat-provider #'self/superchat--magpie-provider)
        superchat-llm-providers)
  (setq superchat-directory (expand-file-name "superchat/" self:var-directory)
        superchat-llm-provider self:superchat-provider
        superchat-llm-model self:superchat-default-model))

;; ─── 入口 ──────────────────────────────────────────────────────────

(self/declare-binding-group "C-c a s" "Superchat")
(self/bind "C-c a s s" #'superchat "Superchat 会话" "生活应用")
(self/bind "C-c a s a" #'superchat-ask "就选区提问" "生活应用")
(self/bind "C-c a s r" #'superchat-rewrite "改写选区" "生活应用")

(provide 'self-superchat)
;;; self-superchat.el ends here
