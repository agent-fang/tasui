# libTAS modified

`libTAS modified`（二进制 `tasui`）是 libTAS 的独立 Qt6/QML 图形界面。TasUI 以原生 Wayland 窗口运行，跟随 Omarchy 主题和输出缩放。游戏使用 libTAS 的独立 XWayland 窗口。

TasUI 按 1920×1080 请求初始窗口尺寸，屏幕逻辑可用区域较小时按 16:9 缩小。浮动和平铺窗口的实际尺寸由合成器决定。菜单、控件、表格、状态栏和弹层统一随窗口等比缩放，默认保留左侧输入编辑器及右侧预览下方的三栏功能区。

默认预览保持 16:9，宽和高分别以窗口宽和高的三分之二为上限。空间充足时，先达到上限的一边决定预览尺寸：1920×1080 窗口对应 1280×720 预览。游戏、影片和常规设置在预览下方按可用宽度排栏，超出时可滚动。拖动分隔条可在上限内调整预览大小；「面板 → 预览宽高比」可手动更换比例，两个上限仍然适用。

![TasUI 简体中文主界面：左侧输入编辑器，右侧游戏预览及三栏功能区](docs/screenshot.png)

验收条件见 [Wayland 双窗口需求](docs/wayland-window-requirements.md)。

## 界面规范

- 容器不画边框：窗口内只有背景与内容，不嵌套面板矩形。
- 所有控件统一 36 px 高，不使用边框线：按钮、输入框、下拉框、数值框用同一填充色区分，聚焦时换成选中色。
- 分隔条默认完全透明；分隔条、状态栏、面板之间不画横线。
- 界面以简体中文显示；品牌、协议与操作系统 API 名称等技术标识保留原文。
- 所有界面文字统一为 14 px、同一字族；分组标题仅用字重区分，不再使用不同字号。代码中不再出现临时字号。
- 间距按 8 的网格：控件间距 8，分组间距 16；常规屏幕上的窗口最小尺寸为 480×420 逻辑像素。
- 设定、输入与工具子界面由 Qt6/QML 渲染；界面不打开 libTAS 原生设置窗口。
- 表格不画单元格描边、不使用斑马纹；选中仅用底色。
- 分隔条默认透明，悬停或拖动时显示强调色。
- 状态栏固定保留「消息」入口。收到通知时入口高亮，预览、表格和功能区保持原位。点击可在独立弹层滚动查看全文。

## 界面文本

界面文案逐项对照原生菜单、控件、提示与对话框；翻译检查覆盖 QML/C++ 字面文案和固定 libTAS 版本的动态输入标签，并校验占位符与用户自定义按键名称。

## 架构与协议

分层边界、版本解耦策略、错误处理归属及已知技术债见 [架构说明](docs/architecture.md) 与 [后端 IPC 协议](docs/protocol.md)。开发约定见 [AGENTS.md](AGENTS.md)。

## 几何检查

```sh
bin/test                                    # 独立运行架构门禁、翻译、构建、协议兼容、偏好与几何检查
LIBTAS_SOURCE=/path/to/pinned/libTAS bin/test --require-libtas  # 额外校验旧版固定补丁清单
```

1920×1080 界面与 1280×720 游戏是布局设计母版。实际窗口的尺寸和位置由合成器决定。`bin/test` 默认不依赖 `LIBTAS_SOURCE`，可独立验证 TasUI；提供 `LIBTAS_SOURCE` 时会额外提取固定 revision 并运行清单检查。独立的几何测试程序在 offscreen 平台加载与发行版相同的 QML，并在多种窗口尺寸下导出可见元素坐标、尺寸、边框与圆角：

- 所有交互控件高度为 36 px；按钮、输入框、下拉框、数值框的填充块必须与控件矩形完全重合（上下左右误差 ≤ 0.6 px）。
- 同一行内水平相邻、垂直重叠的控件，顶端与底端对齐（容差 0.6 px）。
- 不存在大尺寸的边框线或圆角；只允许小于 20 px 的图标/滚动条细元素。
- 不存在遗留的 `Frame` 容器。
- 预览锚点随布局缩放，完整落在主窗口内。独立游戏窗口的显示与输入由 Hyprland 实测覆盖。
- 所有交互控件位于窗口边界内。

几何测试包括 779×527 的实际浮动窗口尺寸，检查默认三栏的全部控件首屏可见，并覆盖消息到达、滚动阅读和关闭。

## 图标与归属

桌面图标使用 libTAS 原始 `libTAS.svg`（作者 Clément Gallet，GPL-3.0-or-later），未改绘。代码为 MIT；该图标遵循其 GPL 许可。

## 组成

- `tasui`：Qt6/QML 前端（本仓库）。
- libTAS 后端：针对固定上游 revision 增加 `--ipc <socket>` 本地控制通道，报告游戏窗口的 X11 ID。
- 两者用 Unix socket 上的逐行 JSON 通信；只有后端命令实际支持的操作会执行。
- `tasui-preview`：Hyprland 插件，复用游戏提交的画面缓冲。游戏显示在预览区内，TasUI 的菜单和对话框叠在游戏上方。

## 构建

```sh
bin/build                                  # qmake6 + make -> build/tasui
bin/build-hyprland-plugin                  # 用本机 Hyprland 的头文件构建显示插件
bin/build-libTAS /path/to/official/libTAS  # 应用 patches/v1/*.patch 并构建官方基线后端
```

`bin/build-libTAS` 默认将 `patches/v1/*.patch` 应用于官方 `clementgallet/libTAS` 源码树（如 `03eabffe`），并执行 autotools/configure/make；如需复现已弃用的历史 `8eef3f1` 构建，可显式传入 `--legacy`。详情见 [patches/README.md](patches/README.md)。

插件与运行中的 Hyprland 使用同一构建 ABI。升级 Hyprland 后，重新构建并载入插件。

## 安装

```sh
bin/install        # 构建 Arch 包并安装
```

后端优先使用 `~/.local/share/libtas/usr/bin/libTAS`，其次使用 `/opt/libtas/usr/bin/libTAS`。可用 `TASUI_BACKEND` 指定补丁构建出的后端。

在当前 Hyprland 会话载入插件，再启动游戏：

```sh
hyprctl plugin load /usr/lib/tasui/hyprland-preview.so
```

使用源码构建时，改用 `build/hyprland-preview.so` 的绝对路径。本版 TasUI 要求 `hyprctl tasui-preview version` 返回 `2`；`hyprctl tasui-preview status` 返回 `ok` 或缺失的可选 hook 名称。`bin/build-hyprland-plugin` 按本机安装的 Hyprland 头文件构建，`hyprland/compat.hpp` 根据头文件布局自动选择窗口 API（0.57+ 的 window-backend API 或 0.56 及更早的旧 API），hook 按导出的函数名和稳定签名片段查找，可选 hook 缺失时降级而不是让整个插件失败。Hyprland 升级时先结束游戏会话，卸载旧插件，重新运行 `bin/build-hyprland-plugin` 并载入新构建。插件缺失或版本不兼容时，TasUI 会显示提示。

## 使用

1. 选择游戏可执行文件；电影留空时使用 `~/.local/share/tasui/<游戏名>.ltm`。
2. 启动后会话停在首帧。取消“暂停”即可继续；点击游戏画面后，F12、F1–F10 等热键会送达游戏窗口。
3. 输入编辑器高亮并跟随当前帧，为已执行帧着色。按 `Alt+D` 可关闭自动滚动。单击布尔输入格设置或清除按键，拖动把起点的动作应用到同一列的整段，`Ctrl` 拖动隔帧设置。双击模拟输入格可填写数值。点击帧号选择帧；清除或移除整列请用列标题的右键菜单。
4. 菜单与工具以 QML 弹层呈现，操作通过有类型的 IPC 交给 libTAS 后端。内存和调试工具已接入 `tools.*` IPC；原生窗口调用 `native.show` 已移除。各界面剩余行为与验收记录见[原生界面清单](tests/native_ui_inventory.json)。

### 输入编辑与剪贴板

- 输入表格以 14.4（存档和添加列）、33.6（帧号）、27.6（布尔输入）和 38.4（模拟输入）逻辑像素为默认宽度。列宽随表头、帧号和输入值扩展，完整显示文字。普通输入编辑保留当前表格位置。
- 内容超出表格时，可拖动底部滚动条查看其他列，或拖动右侧滚动条查看其他帧。横向滚动时表头随列移动。
- 在帧号列用 `Shift` 选连续区间，用 `Ctrl` 增减不相邻的帧。复制、剪切和粘贴使用系统剪贴板；截断会先确认，并保留选中的起始帧。
- 复制后打开「帧数 → 输入剪贴板归档」，输入名称并保存。可保存多份；重开 TasUI 后仍可复制回系统剪贴板，或直接粘贴到选区、插入为新帧。替换和删除归档均需确认。
- 在编辑器中按 `Home`／`End` 到首尾。按住鼠标右键向下滚动推进一帧，暂停时向上滚动回退一帧。历史编辑需要可用存档；编辑器显示存档加载和定位进度。
- 选择「添加布尔输入列」后按目标键，使用 libTAS 的输入映射。拖动输入列标题调整顺序；拖动模拟输入列标题的右边缘调整列宽。
- 点击编辑器菜单右侧的「运行」，输入目标帧并确认。运行沿用界面的「快进」开关和速度设置，到达该帧后暂停。编辑器右侧还提供「保存状态」「加载状态」「加载分支」的 1–10 号槽位。
- 存档列在对应帧显示槽号。同一帧有多个存档时列出所有槽号。三个槽位菜单在已占用槽位后标注帧号；覆盖保存会更新两处显示。

## QML 界面与功能

- 会话：游戏路径与命令行参数、电影路径与作者、录制/回放、初始帧率与初始时间、系统时间设置。
- 传输：启动（普通/GDB/LLDB/strace）、停止、暂停/继续、单帧、快进开关、速度倍率、快进模式与渲染。
- 电影：保存、导出、跳过电影设置、暂停于帧、自动重启、存/读档 1–10、读分支。
- 编辑：帧与布尔/模拟值编辑、插入/删除帧、标记增删与跳转、列锁定、自动保持、自动连发。
- 工具：截图、编码开关、鼠标相对模式。
- 设置、可执行文件、电影元数据、编码、游戏信息、控制器、输入映射、输入事件、内存与调试工具的界面均为 QML；具体可执行行为以“后端协议”中的 IPC 命令为准。

此清单描述界面覆盖，不代表所有原生操作均已验收。已实现的 IPC 命令见下方；尚未完成或验证的操作保留在[原生界面清单](tests/native_ui_inventory.json)。

## 快捷键

| 按键 | 动作 |
| --- | --- |
| `Space` | 暂停 / 继续 |
| `.` | 前进一帧 |
| `Ctrl+S` | 保存电影 |

## 后端协议

`--ipc` 当前支持：`state`、`control.pause|fastforward|seek|runToFrame|frameAdvance|save|load|loadBranch|start|stop|speed|setRealtime|encode|autoRestart|pauseAtFrame|fastforwardMode|fastforwardRender|screenshot`、`input.mouseRelative`、`executable.options.get|set`、`settings.runtime.get|set`、`settings.movie.get|set`、`settings.paths.get|set`、`movie.author|annotations.get|annotations.set|skipSettings|export|initial|settings.get|settings.set|save`、`encode.config.get|set|default`、`preview.frame`、`inputs.available|addColumn|flag|meta|range|set|insert|remove`、`editor.setVisible|undo|redo|events.get|events.set`、`markers.list|add|remove`、`tools.gameInfo` 与 `tools.ramSearch.*|ramWatch.*|ramWatchEdit.*|pointerScan.*|hex.*|lua.*|trace.*`。`native.show` 和 `editor.editEvents` 已移除。

`control.stop` 请求正常退出；重复发送不会强制结束。前端等待 `status=inactive` 和 `gameWindowId=0`。超时仍在退出时，经用户确认发送 `control.forceStop`；后端仅在 `QUITTING` 状态接受。TasUI 连接后端时通过 `protocol.hello` 协商版本与能力，可兼容 v1.x 后端并自动回退至旧版无握手 v0 后端。
