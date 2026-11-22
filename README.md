# libTAS modified

`libTAS modified`（二进制 `tasui`）是 libTAS 的独立 Qt6/QML 图形界面：Wayland 原生、跟随 Omarchy 主题，底部固定输入编辑器。

![tasui](docs/screenshot.png)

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
3. 输入编辑器固定在窗口底部：单击选择单元格，双击切换布尔输入；底栏可写入数值、插入或删除帧，并管理标记。
4. 原生功能菜单打开 libTAS 自带的窗口：各项设置、输入映射、原生输入编辑器、编码器、内存搜索/监视、十六进制、Lua 控制台、注释、时间追踪等。

## 覆盖的原生功能

传输控制、单帧、快进开关、快进模式与渲染、慢动作倍率、存/读档（1–10）、保存电影、截图、编码开关、自动重启、暂停于帧、输入编辑（含标记）、输入映射、原生输入编辑器，以及全部原生设置与工具窗口。

## 快捷键

| 按键 | 动作 |
| --- | --- |
| `Space` | 暂停 / 继续 |
| `.` | 前进一帧 |
| `Ctrl+S` | 保存电影 |

## 后端协议

`--ipc` 命令：`state`、`control.pause|fastforward|frameAdvance|save|load|start|stop|speed|screenshot|encode|autoRestart|pauseAtFrame|fastforwardMode|fastforwardRender`、`editor.setVisible`、`inputs.meta|range|set|insert|remove`、`markers.list|add|remove`、`native.show`、`movie.save`。
