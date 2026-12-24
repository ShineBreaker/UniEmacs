;;; help-zh.el --- Localized Emacs data -*- lexical-binding: t; -*-

;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;; SPDX-License-Identifier: MIT
;; This file contains non-binding help copy only.  Binding rows are generated
;; from self:binding-spec in modules/base/self-keys.el.

(setq self:help-introduction
      '("本配置按 Emacs 原生前缀组织命令；下表由实际键位声明实时生成。"
        "C-h 在桌面档保留为左移，F1 是原生帮助前缀（describe-* 等）。"
        ""
        "独门技巧（无键位、在特定界面内生效）：Dired 里 C-x C-q 进入 Wdired，"
        "把文件名当普通文本改，C-c C-c 落盘即批量重命名；Occur 结果页按 e 进入"
        "occur-edit 直接编辑回写源 buffer；任意缓冲区按 C-c e = 可行内活体求值"
        "Lisp 或 Calc 数学/符号公式（C-u 就地替换）；C-x 4 i 建立同文件实时共享"
        "对照窄化视图；有选区时 undo 只撤销选区内的改动（undo-in-region）；"
        "M-x proced 是 Emacs 自己的进程管理器。"
        "导航暗器：C-u C-SPC 后连按 C-SPC 沿标记环回跳，C-x C-SPC 弹全局标记"
        "跨缓冲回跳；C-x ESC ESC 回放最近一条复杂命令（可改参数再跑）。"))

;; Magit 状态页速查卡。键位核对自 Magit 4.7.1 的 magit-status-mode-map：
;; 状态页内单键不经过 self/bind 声明，故以静态数据直接供帮助页渲染。
;; 改动键位或升级 Magit 后请同步本表，实时行为可在状态页按 C-h k 核对。
(setq self:help-magit-notes
      '("状态页是一份分组清单：改动按「未跟踪/未暂存/已暂存」分组列出，改动集中"
        "的目录折叠为单条目。C-c g s 打开状态页。"
        "TAB 只折叠/展开分组，不是暂存；s 弹出的补全候选只列单个文件——整目录"
        "暂存请用 C-c g a（目录感知）或 Dired 面板内的 C-c s。"))

(setq self:help-magit-keys
      '(("s" . "暂存光标处文件（弹补全，可多选）")
        ("S" . "暂存全部已修改文件")
        ("u" . "取消暂存光标处文件")
        ("U" . "取消全部暂存")
        ("c" . "提交：再按 c 写信息，C-c C-c 确认")
        ("P" . "推送：再按 u 推到上游")
        ("z" . "贮藏：再按 z 保存当前修改")
        ("k" . "丢弃光标条目的改动（带确认）")
        ("g" . "刷新状态页")
        ("?" . "弹出全部命令面板")
        ("TAB" . "折叠/展开分组")
        ("RET" . "打开光标处文件（进主编辑窗口）")))
