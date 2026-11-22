# libTAS modified

`libTAS modified`（二进制 `tasui`）是 libTAS 的独立 Qt6/QML 图形界面：Wayland 原生、跟随 Omarchy 主题。

布局：左侧输入编辑器整列；右侧上方游戏画面（实时抓取游戏窗口），下方功能区。默认比例 输入 52% / 右侧 48%，右侧内 游戏 55% / 功能 45%；两条分隔条均可拖动调整。

![tasui](docs/screenshot.png)

## 界面规范

- 容器不画边框：窗口内只有背景与内容，不嵌套面板矩形。
- 所有控件统一 36 px 高，不使用边框线：按钮、输入框、下拉框、数值框用同一填充色区分，聚焦时换成选中色。
- 分隔条默认完全透明；分隔条、状态栏、面板之间不画横线。
- 界面文字统一为中文；仅保留品牌名、协议名与路径示例中的拉丁字符。
- 所有界面文字统一为 14 px、同一字族；分组标题仅用字重区分，不再使用不同字号。代码中不再出现临时字号。
- 间距按 8 的网格：控件间距 8，分组间距 16；窗口最小 960 × 640，窄窗口下头部省略、标记/底栏自动换行。
- 原生设置/工具窗口使用同一深色调色板与 14 px 字体；它们仍是 libTAS 的 Qt5 控件。
- 表格不画单元格描边、不使用斑马纹；选中仅用底色。
- 分隔条默认透明，悬停或拖动时显示强调色。
- 状态文字使用描边而不是浮层矩形；警报条仅在出现警报时显示。

## 图标与归属

桌面图标使用 libTAS 原始 `libTAS.svg`（作者 Clément Gallet，GPL-3.0-or-later），未改绘。代码为 MIT；该图标遵循其 GPL 许可。

## 组成

- `tasui`：Qt6/QML 前端（本仓库）。
- libTAS 后端：新增 `--ipc <socket>` 本地控制通道，以无界面方式运行游戏。
- 两者用 Unix socket 上的逐行 JSON 通信，前端不直接操作游戏或电影文件。

## 构建

```sh
bin/build          # qmake6 + make -> build/tasui
```

## 安装

```sh
bin/install        # 构建 Arch 包并安装
```

后端默认为 `/opt/libtas/usr/bin/libTAS`，可用 `TASUI_BACKEND` 覆盖。

## 使用

1. 选择游戏可执行文件；电影留空时使用 `~/.local/share/tasui/<游戏名>.ltm`。
2. 启动后会话停在首帧，按空格或“继续”开始。
3. 输入编辑器在左侧整列：单击帧会 seek 回退/定位，双击切换布尔输入；底栏可写入数值、插入或删除帧，并管理标记。
4. 原生功能菜单打开 libTAS 自带的窗口：各项设置、输入映射、原生输入编辑器、编码器、内存搜索/监视、十六进制、Lua 控制台、注释、时间追踪等。

## 覆盖的原生功能

- 会话：游戏路径与命令行参数、电影路径与作者、录制/回放、初始帧率与初始时间、系统时间设置。
- 传输：启动（普通/GDB/LLDB/strace）、停止、暂停/继续、单帧、快进开关、速度倍率、快进模式与渲染。
- 电影：保存、导出、跳过电影设置、暂停于帧、自动重启、存/读档 1–10、读分支。
- 编辑：帧与布尔/模拟值编辑、插入/删除帧、标记增删与跳转、列锁定、自动保持、自动连发。
- 工具：截图、编码开关、鼠标相对模式。
- 原生窗口：8 类设置、可执行文件、电影元数据、编码器、游戏信息、控制器、输入映射、原生输入编辑器、内存搜索/监视、十六进制、Lua 控制台、注释、时间追踪。它们使用与主界面相同的深色主题调色板。

## 快捷键

| 按键 | 动作 |
| --- | --- |
| `Space` | 暂停 / 继续 |
| `.` | 前进一帧 |
| `Ctrl+S` | 保存电影 |

## 后端协议

`--ipc` 命令：`state`、`control.pause|fastforward|frameAdvance|save|load|start|stop|speed|screenshot|encode|autoRestart|pauseAtFrame|fastforwardMode|fastforwardRender`、`editor.setVisible`、`inputs.meta|range|set|insert|remove`、`markers.list|add|remove`、`native.show`、`movie.save`。
