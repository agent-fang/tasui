# libTAS modified

`libTAS modified`（二进制 `tasui`）是 libTAS 的独立 Qt6/QML 图形界面：跟随 Omarchy 主题，作为 XWayland（X11）窗口运行，因为嵌入的游戏窗口是 X11 窗口。启动时需要能连上 `$DISPLAY` 对应的 X socket；若会话里的 socket 名为 `X0_` 而缺少 `X0`，先执行 `ln -sfn X0_ /tmp/.X11-unix/X0`。

布局：左侧输入编辑器整列，菜单栏固定在左列顶部；右侧游戏画面贴住窗口右上角，下方功能区。窗口默认按屏幕可用区域的 90% 打开（最大 1600×1000、最小 480×420，可自由缩放），宽度小于 786 时上下堆叠；游戏画面按可用空间等比缩放并加黑边，点击画面把键盘焦点交给游戏，点击其他区域交回界面。输入编辑器按原生结构排布：`Inputs / Frames / Panels / Options` 菜单、网格表格、`Frame` 与末尾 `+` 表头、右侧 `Markers` 面板、底部 `No frame selected` 状态。功能区为一行操作栏（启动、暂停、快进、速度、调试启动、保存/导出/截图/编码）加三列设置（Game execution、Movie recording、General options）。两条分隔条均可拖动调整。

![tasui](docs/screenshot.png)

## 界面规范

- 容器不画边框：窗口内只有背景与内容，不嵌套面板矩形。
- 所有控件统一 36 px 高，不使用边框线：按钮、输入框、下拉框、数值框用同一填充色区分，聚焦时换成选中色。
- 分隔条默认完全透明；分隔条、状态栏、面板之间不画横线。
- 界面以简体中文显示；品牌、协议与操作系统 API 名称等技术标识保留原文。
- 所有界面文字统一为 14 px、同一字族；分组标题仅用字重区分，不再使用不同字号。代码中不再出现临时字号。
- 间距按 8 的网格：控件间距 8，分组间距 16；窗口最小 480 × 420，变窄时左右两栏改为上下堆叠。
- 设定、输入与工具子界面由 Qt6/QML 渲染；界面不打开 libTAS 原生设置窗口。
- 表格不画单元格描边、不使用斑马纹；选中仅用底色。
- 分隔条默认透明，悬停或拖动时显示强调色。
- 状态文字使用描边而不是浮层矩形；警报条仅在出现警报时显示。

## 界面文本

界面文案取自 libTAS 原有菜单、分组、控件、状态与输入编辑器文本；新增可见文案仅限功能所需的操作标识。翻译目录覆盖所有 QML `qsTr` 源文案，并保留格式占位符。

## 几何检查

```sh
bin/test
```

应用在 `TASUI_GEOMETRY` 下导出所有可见元素的坐标、尺寸、边框与圆角，脚本在 offscreen 平台运行（无需显示器），在 480×480、800×720、1920×1080 和 2560×1440 四种窗口下验证：

- 所有交互控件高度为 36 px；按钮、输入框、下拉框、数值框的填充块必须与控件矩形完全重合（上下左右误差 ≤ 0.6 px）。
- 同一行内水平相邻、垂直重叠的控件，顶端与底端对齐（容差 0.6 px）。
- 不存在大尺寸的边框线或圆角；只允许小于 20 px 的图标/滚动条细元素。
- 不存在遗留的 `Frame` 容器。
- 游戏预览随窗口缩放，完整落在主窗口内。
- 所有交互控件位于窗口边界内。

当前结果：256 items、35 controls、0 failures（上述四种尺寸均通过）；geometry smoke 同时确认“开始”按钮已加载简体中文。

## 图标与归属

桌面图标使用 libTAS 原始 `libTAS.svg`（作者 Clément Gallet，GPL-3.0-or-later），未改绘。代码为 MIT；该图标遵循其 GPL 许可。

## 组成

- `tasui`：Qt6/QML 前端（本仓库）。
- libTAS 后端：针对固定上游 revision 增加 `--ipc <socket>` 本地控制通道。
- 两者用 Unix socket 上的逐行 JSON 通信；只有后端命令实际支持的操作会执行。

## 构建

```sh
bin/build              # qmake6 + make -> build/tasui
bin/build-libTAS "$LIBTAS_SOURCE" # 应用固定补丁并构建上游后端
```


`bin/build-libTAS` 仅接受 revision `8eef3f194c6092fc4cc7f269aed9455e82fd148b`，在传入的源码树中应用 `patches/libTAS-typed-ui-ipc.patch`，再运行上游 autotools/configure/make 构建流程，不执行 install 或 AppImage。该命令会修改并构建该源码树。

## 安装

```sh
bin/install        # 构建 Arch 包并安装
```

后端默认为 `/opt/libtas/usr/bin/libTAS`，可用 `TASUI_BACKEND` 覆盖。

## 使用

1. 选择游戏可执行文件；电影留空时使用 `~/.local/share/tasui/<游戏名>.ltm`。
2. 启动后会话停在首帧，按“开始”或 F12 继续；点击游戏画面后 F12、F1–F10 等热键才送达游戏窗口。
3. 输入编辑器在左侧整列：单击帧会 seek 回退/定位，双击切换布尔输入；底栏可写入数值、插入或删除帧，并管理标记。
4. 功能菜单以 QML 对话框呈现。后端不再提供打开原生窗口的 `native.show` 命令；尚未连接 IPC 的 QML 控件不会执行原生操作。内存与调试工具（Game information、Ram Search/Watch、Hex Edit、Pointer Scan、Lua Console、Time Trace）已有界面，但后端尚未提供对应 IPC 命令。

## QML 界面与功能

- 会话：游戏路径与命令行参数、电影路径与作者、录制/回放、初始帧率与初始时间、系统时间设置。
- 传输：启动（普通/GDB/LLDB/strace）、停止、暂停/继续、单帧、快进开关、速度倍率、快进模式与渲染。
- 电影：保存、导出、跳过电影设置、暂停于帧、自动重启、存/读档 1–10、读分支。
- 编辑：帧与布尔/模拟值编辑、插入/删除帧、标记增删与跳转、列锁定、自动保持、自动连发。
- 工具：截图、编码开关、鼠标相对模式。
- 设置、可执行文件、电影元数据、编码、游戏信息、控制器、输入映射、输入事件、内存与调试工具的界面均为 QML；具体可执行行为以“后端协议”中的 IPC 命令为准。

此清单描述界面覆盖；它不表示每个原生设置都已迁移为后端操作。未接入 IPC 的 QML 控件仅呈现界面，不修改 libTAS 状态。

## 快捷键

| 按键 | 动作 |
| --- | --- |
| `Space` | 暂停 / 继续 |
| `.` | 前进一帧 |
| `Ctrl+S` | 保存电影 |

## 后端协议

`--ipc` 当前支持：`state`、`control.pause|fastforward|seek|frameAdvance|save|load|loadBranch|start|stop|speed|setRealtime|encode|autoRestart|pauseAtFrame|fastforwardMode|fastforwardRender|screenshot`、`input.mouseRelative`、`executable.options.get|set`、`settings.runtime.get|set`、`settings.movie.get|set`、`settings.paths.get|set`、`movie.author|annotations.get|annotations.set|skipSettings|export|initial|settings.get|settings.set|save`、`encode.config.get|set|default`、`preview.frame`、`inputs.available|addColumn|flag|meta|range|set|insert|remove`、`editor.setVisible|undo|redo|events.get|events.set`、`markers.list|add|remove`。`native.show` 和 `editor.editEvents` 已移除。
