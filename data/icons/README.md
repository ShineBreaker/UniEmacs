# tool-bar 图标（data/icons/）

来源：[Papirus icon theme](https://github.com/PapirusDevelopmentTeam/papirus-icon-theme)
tag `20260801` 的 24×24 symbolic 系列（单色、`ColorScheme-Text` CSS 变量着色）。
上游许可证 **GPL-3.0**（见上游仓库 LICENSE）；`.svg` 为统一 24×30 画布、
内容顶对齐（底部留 6 单位手势死区）的副本，`.png` 为管线内重着色
（#808080）后 72×90 光栅化的兜底资产。

由 justfile `icons` 配方生成（幂等，缺啥补啥）；按钮与图标名的映射
见该配方内 `spec` 表，运行端加载与主题重着色见 `modules/touch/self-glyph.el`
与 `modules/touch/self-bar.el`。

| 按钮 | Papirus 图标 |
| --- | --- |
| modbar | devices/input-keyboard-symbolic |
| open | actions/document-open-symbolic |
| save | actions/document-save-symbolic |
| copy | actions/edit-copy-symbolic |
| paste | actions/edit-paste-symbolic |
| cut | actions/edit-cut-symbolic |
| search | actions/edit-find-symbolic |
| theme | status/night-light-symbolic |
| config | places/folder-symbolic |
| quick | actions/feather-zap-symbolic |
| undo | actions/edit-undo-symbolic |
| redo | actions/edit-redo-symbolic |
| outline | actions/view-list-symbolic |
| fold | actions/view-conceal-symbolic |

另有一组 **modifier-bar 徽章** `mod-*.pbm` / `mod-*.png`（32×32，Tab/Esc
为 64×32；字母 C/S/M/A/s/H 与 Tab/Esc）——非 Papirus 资产：由 `just
icons` 用 Cozette 像素字体渲染出 PNG，再按 alpha 阈值生成 PBM（笔画位=1，
供官方 modifier-bar 按工具栏前景色着色，深浅主题自动适配）。运行端由
`modules/touch/self-touch.el` 的 `self/modbar--setup` 加载，PBM 优先、
PNG 兜底。官方六修饰键原图是 35×19 PBM 位图徽章，整套重建统一风格。
