import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Dialogs

ApplicationWindow {
    id: root

    visible: true
    width: 1280
    height: 900
    title: "libTAS modified"
    color: Material.background

    Material.theme: Material.Dark
    Material.background: theme.background
    Material.foreground: theme.foreground
    Material.accent: theme.accent
    Material.roundedScale: Material.NotRounded

    property string gamePath: backend.initialGame
    property string moviePath: backend.initialMovie
    property string gameArgs: ""
    property string author: ""
    property bool recording: true
    property bool skipSettings: false
    property int debugIndex: 0
    property int fpsNum: 60
    property int fpsDen: 1
    property int elapsedSec: 0
    property int elapsedNsec: 0
    property int realSec: 0
    property int realNsec: 0
    property int selectedFrame: -1
    property int selectedColumn: -1
    property bool selLocked: false
    property bool selAutohold: false
    property bool selAutofire: false
    property string lastScreenshot: ""

    readonly property var state: backend.state
    readonly property bool connected: backend.connected

    function statusLabel(status) {
        switch (status) {
        case 0: return "未运行"
        case 1: return "启动中"
        case 2: return "运行中"
        case 3: return "退出中"
        case 4: return "重启中"
        default: return "未运行"
        }
    }

    function selectedValue() {
        if (selectedFrame < 0 || selectedColumn < 1)
            return 0
        return backend.inputModel.data(backend.inputModel.index(selectedFrame, selectedColumn), Qt.DisplayRole)
    }

    function applyValue(value) {
        if (selectedFrame < 0 || selectedColumn < 1)
            return
        backend.inputModel.setData(backend.inputModel.index(selectedFrame, selectedColumn), Number(value))
    }

    Shortcut {
        sequence: "Space"
        onActivated: backend.pause(!root.state.paused)
    }
    Shortcut {
        sequence: "."
        onActivated: backend.frameAdvance()
    }
    Shortcut {
        sequence: "Ctrl+S"
        onActivated: backend.saveMovie()
    }

    Connections {
        target: backend
        function onScreenshotTaken(path) {
            root.lastScreenshot = path
        }
        function onPathBrowsed(kind, path) {
            if (kind === "game")
                root.gamePath = path
            else if (kind === "movie")
                root.moviePath = path
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Frame {
            Layout.fillWidth: true
            padding: 8

            ColumnLayout {
                anchors.fill: parent
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Label { text: "游戏" }
                    TextField {
                        Layout.fillWidth: true
                        text: root.gamePath
                        placeholderText: "游戏可执行文件路径"
                        onTextEdited: root.gamePath = text
                    }
                    SquareButton {
                        text: "浏览"
                        onClicked: backend.browseGame()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Label { text: "参数" }
                    TextField {
                        Layout.fillWidth: true
                        text: root.gameArgs
                        placeholderText: "游戏命令行参数"
                        onTextEdited: root.gameArgs = text
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Label { text: "电影" }
                    TextField {
                        Layout.fillWidth: true
                        text: root.moviePath
                        placeholderText: "留空则使用 ~/.local/share/tasui/&lt;游戏名&gt;.ltm"
                        onTextEdited: root.moviePath = text
                    }
                    SquareButton {
                        text: "浏览"
                        onClicked: backend.browseMovie()
                    }
                    CheckBox {
                        text: "录制"
                        checked: root.recording
                        onToggled: root.recording = checked
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Label { text: "作者" }
                    TextField {
                        Layout.fillWidth: true
                        text: root.author
                        placeholderText: "电影作者"
                        onTextEdited: root.author = text
                    }
                }
            }
        }

        Frame {
            Layout.fillWidth: true
            padding: 8

            ColumnLayout {
                spacing: 6

                RowLayout {
                    spacing: 8

                    SquareButton {
                    text: backend.sessionRunning ? "停止" : "启动"
                    highlighted: !backend.sessionRunning
                    onClicked: {
                        if (backend.sessionRunning)
                            backend.stopSession()
                        else
                            backend.startSession({
                                game: root.gamePath,
                                args: root.gameArgs,
                                movie: root.moviePath,
                                recording: root.recording,
                                author: root.author,
                                debug: ["", "gdb", "lldb", "strace"][root.debugIndex],
                                skipSettings: root.skipSettings,
                                fpsNum: root.fpsNum,
                                fpsDen: root.fpsDen,
                                elapsedSec: root.elapsedSec,
                                elapsedNsec: root.elapsedNsec,
                                realSec: root.realSec,
                                realNsec: root.realNsec
                            })
                    }
                }

                SquareButton {
                    text: root.state.paused ? "继续" : "暂停"
                    enabled: root.connected
                    onClicked: backend.pause(!root.state.paused)
                }

                SquareButton {
                    text: "单帧"
                    enabled: root.connected
                    onClicked: backend.frameAdvance()
                }

                CheckBox {
                    text: "快进"
                    checked: root.state.fastforward === true
                    enabled: root.connected
                    onToggled: backend.setFastForward(checked)
                }

                Item { Layout.fillWidth: true }

                Label {
                    text: "帧 " + (root.state.frame ?? 0) + " / " + (root.state.movieFrames ?? 0)
                    font.family: "monospace"
                }
                Label {
                    text: root.statusLabel(root.state.status)
                    color: root.connected ? Material.foreground : Material.hintTextColor
                }
                Label {
                    text: root.state.fpsDen > 0 ? ((root.state.fpsNum ?? 0) + "/" + root.state.fpsDen + " FPS") : "FPS —"
                    color: Material.hintTextColor
                }

                SquareSpinBox {
                    id: slotBox
                    Material.roundedScale: Material.NotRounded
                    from: 1
                    to: 10
                    editable: false
                }
                SquareButton {
                    text: "存档"
                    enabled: root.connected
                    onClicked: backend.saveState(slotBox.value)
                }
                SquareButton {
                    text: "读档"
                    enabled: root.connected
                    onClicked: backend.loadState(slotBox.value)
                }
                SquareButton {
                    text: "保存电影"
                    enabled: root.connected
                    onClicked: backend.saveMovie()
                }
                }

                RowLayout {
                    spacing: 8

                    Label { text: "速度" }
                    SquareComboBox {
                        id: speedBox
                        Material.roundedScale: Material.NotRounded
                        model: ["100%", "50%", "25%", "12%"]
                        currentIndex: 0
                        enabled: root.connected
                        onActivated: backend.setSpeed([1, 2, 4, 8][index])
                    }

                    SquareButton {
                        text: "截图"
                        enabled: root.connected
                        onClicked: backend.takeScreenshot()
                    }
                    Label {
                        text: root.lastScreenshot
                        color: Material.hintTextColor
                        elide: Text.ElideMiddle
                        Layout.fillWidth: true
                    }

                    SquareButton {
                        text: "原生功能"
                        enabled: root.connected
                        onClicked: nativeMenu.open()
                        Menu {
                            id: nativeMenu
                            MenuItem { text: "运行设置"; onTriggered: backend.showNative("runtime") }
                            MenuItem { text: "电影设置"; onTriggered: backend.showNative("movie") }
                            MenuItem { text: "输入设置"; onTriggered: backend.showNative("input") }
                            MenuItem { text: "音频设置"; onTriggered: backend.showNative("audio") }
                            MenuItem { text: "视频设置"; onTriggered: backend.showNative("video") }
                            MenuItem { text: "调试设置"; onTriggered: backend.showNative("debug") }
                            MenuItem { text: "游戏专用设置"; onTriggered: backend.showNative("game") }
                            MenuItem { text: "路径设置"; onTriggered: backend.showNative("path") }
                            MenuSeparator { }
                            MenuItem { text: "可执行文件"; onTriggered: backend.showNative("executable") }
                            MenuItem { text: "电影元数据"; onTriggered: backend.showNative("moviesettings") }
                            MenuItem { text: "编码器"; onTriggered: backend.showNative("encode") }
                            MenuItem { text: "游戏信息"; onTriggered: backend.showNative("gameinfo") }
                            MenuItem { text: "控制器输入"; onTriggered: backend.showNative("controller") }
                            MenuSeparator { }
                            MenuItem { text: "内存搜索"; onTriggered: backend.showNative("ramsearch") }
                            MenuItem { text: "内存监视"; onTriggered: backend.showNative("ramwatch") }
                            MenuItem { text: "十六进制查看"; onTriggered: backend.showNative("hexview") }
                            MenuItem { text: "Lua 控制台"; onTriggered: backend.showNative("lua") }
                            MenuItem { text: "注释"; onTriggered: backend.showNative("annotations") }
                            MenuItem { text: "输入映射"; onTriggered: backend.showNative("inputmapping") }
                            MenuItem { text: "输入编辑器（原生）"; onTriggered: backend.showNative("inputeditor") }
                            MenuItem { text: "时间追踪"; onTriggered: backend.showNative("timetrace") }
                        }
                    }
                }

                RowLayout {
                    spacing: 8

                    SquareButton {
                        text: "编码"
                        enabled: root.connected
                        onClicked: backend.toggleEncode()
                    }
                    CheckBox {
                        text: "自动重启"
                        checked: root.state.autoRestart === true
                        enabled: root.connected
                        onToggled: backend.setAutoRestart(checked)
                    }
                    Label { text: "暂停于帧" }
                    SquareSpinBox {
                        id: pauseFrameBox
                        from: 0
                        to: 9999999
                        editable: true
                        enabled: root.connected
                        value: root.state.pauseFrame ?? 0
                    }
                    SquareButton {
                        text: "设置"
                        enabled: root.connected
                        onClicked: backend.setPauseAtFrame(pauseFrameBox.value)
                    }
                    Label { text: "快进模式" }
                    SquareComboBox {
                        model: ["睡眠+混音", "仅睡眠", "不跳过"]
                        enabled: root.connected
                        currentIndex: root.state.fastforwardMode === 3 ? 0
                                      : (root.state.fastforwardMode === 1 ? 1 : 2)
                        onActivated: backend.setFastForwardMode([3, 1, 0][index])
                    }
                    Label { text: "渲染" }
                    SquareComboBox {
                        model: ["全部", "部分", "不渲染"]
                        enabled: root.connected
                        currentIndex: root.state.fastforwardRender ?? 1
                        onActivated: backend.setFastForwardRender(index)
                    }
                }

                RowLayout {
                    spacing: 8

                    Label { text: "启动方式" }
                    SquareComboBox {
                        model: ["普通", "GDB", "LLDB", "strace"]
                        enabled: !backend.sessionRunning
                        currentIndex: root.debugIndex
                        onActivated: root.debugIndex = index
                    }
                    SquareButton {
                        text: "导出电影"
                        enabled: root.connected
                        onClicked: exportDialog.open()
                    }
                    SquareButton {
                        text: "读分支"
                        enabled: root.connected
                        onClicked: backend.loadBranch(slotBox.value)
                    }
                    CheckBox {
                        text: "鼠标相对模式"
                        checked: root.state.mouseRelative === true
                        enabled: root.connected
                        onToggled: backend.setMouseRelative(checked)
                    }
                    CheckBox {
                        text: "跳过电影设置"
                        checked: root.skipSettings
                        onToggled: root.skipSettings = checked
                    }
                }

                RowLayout {
                    spacing: 8

                    Label { text: "初始帧率" }
                    SquareSpinBox {
                        id: fpsNumBox
                        from: 1
                        to: 1000000
                        editable: true
                        enabled: root.connected
                        value: root.fpsNum
                        onValueModified: root.fpsNum = value
                    }
                    Label { text: "/" }
                    SquareSpinBox {
                        id: fpsDenBox
                        from: 1
                        to: 1000000
                        editable: true
                        enabled: root.connected
                        value: root.fpsDen
                        onValueModified: root.fpsDen = value
                    }
                    Label { text: "初始时间" }
                    SquareSpinBox {
                        id: elapsedSecBox
                        from: 0
                        to: 2147483647
                        editable: true
                        enabled: root.connected
                        value: root.elapsedSec
                        onValueModified: root.elapsedSec = value
                    }
                    SquareSpinBox {
                        id: elapsedNsecBox
                        from: 0
                        to: 999999999
                        editable: true
                        enabled: root.connected
                        value: root.elapsedNsec
                        onValueModified: root.elapsedNsec = value
                    }
                }

                RowLayout {
                    spacing: 8

                    Label { text: "系统时间" }
                    SquareSpinBox {
                        id: realtimeSecBox
                        from: 0
                        to: 2147483647
                        editable: true
                        enabled: root.connected
                        value: root.realSec
                        onValueModified: root.realSec = value
                    }
                    SquareSpinBox {
                        id: realtimeNsecBox
                        from: 0
                        to: 999999999
                        editable: true
                        enabled: root.connected
                        value: root.realNsec
                        onValueModified: root.realNsec = value
                    }
                    SquareButton {
                        text: "设置"
                        enabled: root.connected
                        onClicked: backend.setRealtime(realtimeSecBox.value, realtimeNsecBox.value)
                    }
                }
            }
        }

        FileDialog {
            id: exportDialog
            title: "导出电影"
            fileMode: FileDialog.SaveFile
            nameFilters: ["libTAS 电影 (*.ltm)"]
            onAccepted: backend.exportMovie(selectedFile.toString().replace(/^file:\/\//, ""))
        }

        Rectangle {
            Layout.fillWidth: true
            height: backend.error.length > 0 ? 32 : 0
            visible: backend.error.length > 0
            color: Material.color(Material.Red, Material.Shade900)
            Label {
                anchors.centerIn: parent
                text: backend.error
                color: Material.foreground
            }
        }

        Frame {
            Layout.fillWidth: true
            Layout.fillHeight: true
            padding: 0

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    Layout.margins: 8
                    spacing: 8

                    Label {
                        text: "输入编辑器"
                        font.bold: true
                    }
                    Label {
                        text: "点击选择单元格，双击切换布尔输入"
                        color: Material.hintTextColor
                        Layout.fillWidth: true
                    }
                    Label {
                        text: (root.state.movieFrames ?? 0) + " 帧"
                        color: Material.hintTextColor
                    }
                    SquareButton {
                        text: "刷新"
                        onClicked: backend.refreshInputs()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    spacing: 8

                    TextField {
                        id: markerText
                        Layout.preferredWidth: 220
                        placeholderText: "标记文本"
                    }
                    SquareButton {
                        text: "添加标记"
                        enabled: root.connected && root.selectedFrame >= 0
                        onClicked: backend.addMarker(root.selectedFrame, markerText.text)
                    }
                    SquareButton {
                        text: "删除标记"
                        enabled: root.connected && root.selectedFrame >= 0
                        onClicked: backend.removeMarker(root.selectedFrame)
                    }
                    SquareComboBox {
                        id: markerBox
                        Layout.preferredWidth: 260
                        model: backend.markers
                        textRole: "label"
                        displayText: count > 0 ? currentText : "跳转到标记"
                        onActivated: {
                            const marker = backend.markers[index]
                            root.selectedFrame = marker.frame
                            table.positionViewAtRow(marker.frame, 0)
                        }
                    }
                    Item { Layout.fillWidth: true }
                }

                Connections {
                    target: backend.inputModel
                    function onModelReset() {
                        table.forceLayout()
                    }
                }

                HorizontalHeaderView {
                    id: header
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    syncView: table
                    clip: true
                }

                TableView {
                    id: table
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: backend.inputModel
                    clip: true
                    reuseItems: true
                    boundsBehavior: Flickable.StopAtBounds

                    columnWidthProvider: function(column) {
                        return column === 0 ? 80 : 150
                    }
                    rowHeightProvider: function(row) {
                        return 26
                    }

                    delegate: Rectangle {
                        required property int row
                        required property int column
                        required property int value

                        readonly property bool selected: row === root.selectedFrame && column === root.selectedColumn
                        readonly property bool isBoolean: {
                            const type = backend.inputModel.columnType(column)
                            return type === 0 || type === 5 || type === 10
                                || type === 15 || type === 17 || type === 19 || type === 21
                        }

                        color: selected
                               ? theme.selection
                               : (row % 2 ? Qt.alpha(Material.foreground, 0.03) : "transparent")

                        Text {
                            anchors.centerIn: parent
                            text: column === 0 ? row : (isBoolean ? (value ? "●" : "") : value)
                            color: column === 0 ? Material.hintTextColor : Material.foreground
                            font.family: column === 0 ? "monospace" : "sans-serif"
                            font.pixelSize: 13
                        }

                        Rectangle {
                            anchors.fill: parent
                            color: "transparent"
                            border.width: selected ? 1 : 0
                            border.color: theme.accent
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                root.selectedFrame = row
                                root.selectedColumn = column
                                root.selLocked = column > 0 ? backend.inputModel.columnFlag(column, "locked") : false
                                root.selAutohold = column > 0 ? backend.inputModel.columnFlag(column, "autohold") : false
                                root.selAutofire = column > 0 ? backend.inputModel.columnFlag(column, "autofire") : false
                                valueField.text = column === 0 ? "" : value
                            }
                            onDoubleClicked: {
                                if (column === 0)
                                    return
                                backend.inputModel.setData(
                                    backend.inputModel.index(row, column), value ? 0 : 1)
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.margins: 8
                    spacing: 8

                    Label {
                        text: root.selectedFrame < 0
                              ? "未选择帧"
                              : "帧 " + root.selectedFrame
                                + (root.selectedColumn > 0
                                   ? " · " + backend.inputModel.headerData(root.selectedColumn, Qt.Horizontal, Qt.DisplayRole)
                                   : "")
                    }

                    TextField {
                        id: valueField
                        Layout.preferredWidth: 100
                        placeholderText: "值"
                        enabled: root.selectedColumn > 0
                        onAccepted: root.applyValue(text)
                    }
                    SquareButton {
                        text: "应用"
                        enabled: root.selectedColumn > 0
                        onClicked: root.applyValue(valueField.text)
                    }
                    CheckBox {
                        text: "锁定"
                        visible: root.selectedColumn > 0
                        checked: root.selLocked
                        onToggled: {
                            root.selLocked = checked
                            backend.setInputFlag(root.selectedColumn, "locked", checked)
                        }
                    }
                    CheckBox {
                        text: "自动保持"
                        visible: root.selectedColumn > 0
                        checked: root.selAutohold
                        onToggled: {
                            root.selAutohold = checked
                            backend.setInputFlag(root.selectedColumn, "autohold", checked)
                            if (checked && root.selAutofire) {
                                root.selAutofire = false
                                backend.setInputFlag(root.selectedColumn, "autofire", false)
                            }
                        }
                    }
                    CheckBox {
                        text: "自动连发"
                        visible: root.selectedColumn > 0
                        checked: root.selAutofire
                        onToggled: {
                            root.selAutofire = checked
                            backend.setInputFlag(root.selectedColumn, "autofire", checked)
                            if (checked && root.selAutohold) {
                                root.selAutohold = false
                                backend.setInputFlag(root.selectedColumn, "autohold", false)
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    SquareSpinBox {
                        id: countBox
                        from: 1
                        to: 999
                        value: 1
                    }
                    SquareButton {
                        text: "插入帧"
                        enabled: root.connected && root.selectedFrame >= 0
                        onClicked: backend.insertFrames(root.selectedFrame, countBox.value)
                    }
                    SquareButton {
                        text: "删除帧"
                        enabled: root.connected && root.selectedFrame >= 0
                        onClicked: backend.removeFrames(root.selectedFrame, countBox.value)
                    }
                }
            }
        }
    }
}
