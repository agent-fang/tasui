import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Dialogs

ApplicationWindow {
    id: root

    visible: true
    width: startupWidth
    height: startupHeight
    minimumWidth: 960
    minimumHeight: 640
    title: "libTAS modified"
    color: Material.background
    font.pixelSize: theme.fontSizeBody

    Material.theme: Material.Dark
    Material.background: theme.background
    Material.foreground: theme.foreground
    Material.accent: theme.accent
    Material.roundedScale: Material.NotRounded

    property string gamePath: backend.initialGame
    property string moviePath: backend.initialMovie
    property string gameArgs: ""
    property string author: ""
    property bool recordingEnabled: true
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

    /* 默认比例：输入 52% / 右侧 48%；右侧内 游戏 45% / 功能 55%。
     * 两条分隔条均可拖动调整。 */
    readonly property real inputRatio: 0.52
    readonly property real gameRatio: 0.45

    function movieLength() {
        const sec = root.state.movieLengthSec ?? 0
        const nsec = root.state.movieLengthNsec ?? 0
        return sec + "." + String(Math.floor(nsec / 1000000)).padStart(3, "0") + " s"
    }

    function currentTime() {
        const sec = root.state.currentTimeSec ?? 0
        const nsec = root.state.currentTimeNsec ?? 0
        return sec + "." + String(Math.floor(nsec / 1000000)).padStart(3, "0") + " s"
    }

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
        if (selectedFrame < 0 || selectedColumn < 2)
            return 0
        return backend.inputModel.data(backend.inputModel.index(selectedFrame, selectedColumn), Qt.DisplayRole)
    }

    function applyValue(value) {
        if (selectedFrame < 0 || selectedColumn < 2)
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

    menuBar: MenuBar {
        background: Rectangle {
            border.width: 0
            color: theme.background
        }
        delegate: MenuBarItem {
            id: barItem
            implicitHeight: theme.controlHeight
            font.pixelSize: theme.fontSizeBody
            background: Rectangle {
                radius: 0
                border.width: 0
                color: barItem.highlighted ? Qt.alpha(theme.accent, 0.18) : "transparent"
            }
        }
        Menu {
            title: "文件"
            font.pixelSize: theme.fontSizeBody
            MenuItem { text: "打开可执行文件"; onTriggered: backend.browseGame() }
            MenuItem { text: "打开电影"; onTriggered: backend.browseMovie() }
            MenuSeparator { }
            MenuItem { text: "退出"; onTriggered: Qt.quit() }
        }
        Menu {
            title: "设置"
            font.pixelSize: theme.fontSizeBody
            MenuItem { text: "运行"; onTriggered: backend.showNative("runtime") }
            MenuItem { text: "电影"; onTriggered: backend.showNative("movie") }
            MenuItem { text: "输入"; onTriggered: backend.showNative("input") }
            MenuItem { text: "音频"; onTriggered: backend.showNative("audio") }
            MenuItem { text: "视频"; onTriggered: backend.showNative("video") }
            MenuItem { text: "调试"; onTriggered: backend.showNative("debug") }
            MenuItem { text: "游戏专用"; onTriggered: backend.showNative("game") }
            MenuItem { text: "路径"; onTriggered: backend.showNative("path") }
            MenuSeparator { }
            MenuItem { text: "可执行文件选项"; onTriggered: backend.showNative("executable") }
        }
        Menu {
            title: "电影"
            font.pixelSize: theme.fontSizeBody
            MenuItem { text: "电影设置"; onTriggered: backend.showNative("moviesettings") }
            MenuItem { text: "注释"; onTriggered: backend.showNative("annotations") }
            MenuItem { text: "保存电影"; enabled: root.connected; onTriggered: backend.saveMovie() }
            MenuItem { text: "导出电影"; enabled: root.connected; onTriggered: exportDialog.open() }
            MenuSeparator { }
            MenuItem { text: "输入编辑器（原生）"; onTriggered: backend.showNative("inputeditor") }
        }
        Menu {
            title: "工具"
            font.pixelSize: theme.fontSizeBody
            MenuItem { text: "编码器"; onTriggered: backend.showNative("encode") }
            MenuItem { text: "截图"; enabled: root.connected; onTriggered: backend.takeScreenshot() }
            MenuItem { text: "游戏信息"; onTriggered: backend.showNative("gameinfo") }
            MenuItem { text: "时间追踪"; onTriggered: backend.showNative("timetrace") }
            MenuSeparator { }
            MenuItem { text: "内存搜索"; onTriggered: backend.showNative("ramsearch") }
            MenuItem { text: "内存监视"; onTriggered: backend.showNative("ramwatch") }
            MenuItem { text: "十六进制查看"; onTriggered: backend.showNative("hexview") }
            MenuItem { text: "Lua 控制台"; onTriggered: backend.showNative("lua") }
        }
        Menu {
            title: "输入"
            font.pixelSize: theme.fontSizeBody
            MenuItem { text: "输入映射"; onTriggered: backend.showNative("inputmapping") }
            MenuItem { text: "控制器输入"; onTriggered: backend.showNative("controller") }
            MenuItem { text: "输入编辑器（原生）"; onTriggered: backend.showNative("inputeditor") }
        }
    }

    footer: Rectangle {
        implicitHeight: 28
        border.width: 0
        color: theme.background

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 16

            Label { text: root.statusLabel(root.state.status); font.pixelSize: theme.fontSizeCaption }
            Label { text: "帧 " + (root.state.frame ?? 0) + " / " + (root.state.movieFrames ?? 0); font.pixelSize: theme.fontSizeCaption }
            Label { text: "当前时间 " + root.currentTime(); font.pixelSize: theme.fontSizeCaption }
            Label {
                text: "当前帧率 " + ((root.state.currentFpsDen ?? 0) > 0
                                     ? ((root.state.currentFpsNum ?? 0) + "/" + root.state.currentFpsDen)
                                     : "-/-")
                font.pixelSize: theme.fontSizeCaption
            }
            Label { text: "电影长度 " + root.movieLength(); font.pixelSize: theme.fontSizeCaption }
            Label { text: "重录 " + (root.state.rerecords ?? 0); font.pixelSize: theme.fontSizeCaption }
            Item { Layout.fillWidth: true }
            Label { text: root.lastScreenshot; elide: Text.ElideMiddle; Layout.maximumWidth: 500; font.pixelSize: theme.fontSizeCaption }
        }
    }

    SplitView {
        anchors.fill: parent
        orientation: Qt.Horizontal

        handle: Rectangle {
            implicitWidth: 6
            border.width: 0
            color: hover.hovered ? theme.accent : "transparent"
            HoverHandler { id: hover }
        }

        /* 输入区：整列 */
        Item {
            SplitView.preferredWidth: root.width * root.inputRatio
            SplitView.minimumWidth: 420

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    Layout.margins: 8
                    spacing: 8

                    SectionLabel { text: "输入编辑器" }
                    Label {
                        text: "点击帧回退/定位，双击切换布尔输入"
                        color: Material.hintTextColor
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                    }
                    Label {
                        text: (root.state.movieFrames ?? 0) + " 帧"
                        color: Material.hintTextColor
                    }
                    SquareButton {
                        text: "＋列"
                        enabled: root.connected
                        onClicked: {
                            backend.requestAvailableInputs()
                            addColumnDialog.open()
                        }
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

                    SquareTextField {
                        id: markerText
                        Layout.fillWidth: true
                        Layout.minimumWidth: 120
                        Layout.maximumWidth: 260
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
                        Layout.preferredWidth: 200
                        Layout.minimumWidth: 140
                        model: backend.markers
                        textRole: "label"
                        displayText: count > 0 ? currentText : "跳转到标记"
                        onActivated: {
                            const marker = backend.markers[index]
                            root.selectedFrame = marker.frame
                            table.positionViewAtRow(marker.frame, 0)
                            backend.seek(marker.frame)
                        }
                    }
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
                    Layout.preferredHeight: 26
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
                        if (column === 0) return 44
                        if (column === 1) return 70
                        return 150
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

                        color: selected ? theme.selection : "transparent"
                        border.width: 0

                        Text {
                            anchors.centerIn: parent
                            text: column === 0
                                  ? (value > 0 ? (value === 10 ? "B" : String(value)) : "")
                                  : (column === 1 ? String(row)
                                                  : (isBoolean ? (value ? "●" : "") : String(value)))
                            color: column < 2 ? Material.hintTextColor : Material.foreground
                            font.pixelSize: theme.fontSizeBody
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (column < 2) {
                                    root.selectedFrame = row
                                    root.selectedColumn = -1
                                    backend.seek(row)
                                    return
                                }
                                root.selectedFrame = row
                                root.selectedColumn = column
                                root.selLocked = backend.inputModel.columnFlag(column, "locked")
                                root.selAutohold = backend.inputModel.columnFlag(column, "autohold")
                                root.selAutofire = backend.inputModel.columnFlag(column, "autofire")
                                valueField.text = value
                                backend.seek(row)
                            }
                            onDoubleClicked: {
                                if (column < 2)
                                    return
                                backend.inputModel.setData(
                                    backend.inputModel.index(row, column), value ? 0 : 1)
                            }
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    Layout.margins: 8
                    spacing: 8

                    Label {
                        height: 36
                        verticalAlignment: Text.AlignVCenter
                        text: root.selectedFrame < 0
                              ? "未选择帧"
                              : "帧 " + root.selectedFrame
                                + (root.selectedColumn >= 2
                                   ? " · " + backend.inputModel.headerData(root.selectedColumn, Qt.Horizontal, Qt.DisplayRole)
                                   : "")
                    }

                    SquareTextField {
                        id: valueField
                        Layout.preferredWidth: 100
                        placeholderText: "值"
                        enabled: root.selectedColumn >= 2
                        onAccepted: root.applyValue(text)
                    }
                    SquareButton {
                        text: "应用"
                        enabled: root.selectedColumn >= 2
                        onClicked: root.applyValue(valueField.text)
                    }
                    SquareCheckBox {
                        text: "锁定"
                        visible: root.selectedColumn >= 2
                        checked: root.selLocked
                        onToggled: {
                            root.selLocked = checked
                            backend.setInputFlag(root.selectedColumn, "locked", checked)
                        }
                    }
                    SquareCheckBox {
                        text: "自动保持"
                        visible: root.selectedColumn >= 2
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
                    SquareCheckBox {
                        text: "自动连发"
                        visible: root.selectedColumn >= 2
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

        /* 右列：上游戏、下功能 */
        SplitView {
            orientation: Qt.Vertical
            SplitView.minimumWidth: 420

            handle: Rectangle {
                implicitHeight: 6
                border.width: 0
                color: hover2.hovered ? theme.accent : "transparent"
                HoverHandler { id: hover2 }
            }

            Rectangle {
                SplitView.preferredHeight: root.height * root.gameRatio
                SplitView.minimumHeight: 220
                color: "#000000"
                border.width: 0

                Image {
                    id: preview
                    anchors.fill: parent
                    anchors.margins: 6
                    source: backend.previewSource
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                }

                Label {
                    anchors.centerIn: parent
                    visible: backend.previewSource.length === 0
                    text: root.connected ? "游戏画面" : "未连接游戏"
                    color: Material.hintTextColor
                    font.pixelSize: theme.fontSizeTitle
                }

                Label {
                    id: overlay
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 8
                    text: root.statusLabel(root.state.status) + " · 帧 " + (root.state.frame ?? 0)
                    color: "#ffffff"
                    style: Text.Outline
                    styleColor: "#000000"
                    font.pixelSize: theme.fontSizeCaption
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    visible: backend.alertText.length > 0
                    height: visible ? alertRow.implicitHeight + 12 : 0
                    border.width: 0
                    color: Qt.alpha(Material.color(Material.Orange, Material.Shade900), 0.9)

                    RowLayout {
                        id: alertRow
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 8
                        Label {
                            Layout.fillWidth: true
                            text: backend.alertText
                            wrapMode: Text.Wrap
                        }
                        SquareButton {
                            text: "关闭"
                            onClicked: backend.clearAlert()
                        }
                    }
                }
            }

            Item {
                SplitView.preferredHeight: root.height * (1.0 - root.gameRatio)
                SplitView.minimumHeight: 260

                ScrollView {
                    anchors.fill: parent
                    clip: true
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: parent.width
                        spacing: theme.spacing
                        Layout.margins: 8
                        Layout.bottomMargin: 16

                        SectionLabel { text: "传输"; Layout.leftMargin: 8; Layout.topMargin: 8 }

                        Flow {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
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
                                            movieEnabled: root.recordingEnabled,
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
                            SquareCheckBox {
                                text: "快进"
                                checked: root.state.fastforward === true
                                enabled: root.connected
                                onToggled: backend.setFastForward(checked)
                            }
                            RowLayout {
                                spacing: 6
                                Label { text: "速度"; height: 36; verticalAlignment: Text.AlignVCenter }
                                SquareComboBox {
                                    model: ["100%", "50%", "25%", "12%"]
                                    enabled: root.connected
                                    currentIndex: 0
                                    onActivated: backend.setSpeed([1, 2, 4, 8][index])
                                }
                            }
                            RowLayout {
                                spacing: 6
                                Label { text: "启动方式"; height: 36; verticalAlignment: Text.AlignVCenter }
                                SquareComboBox {
                                    model: ["普通", "GDB", "LLDB", "strace"]
                                    enabled: !backend.sessionRunning
                                    currentIndex: root.debugIndex
                                    onActivated: root.debugIndex = index
                                }
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            RowLayout {
                                spacing: 6
                                Label { text: "存档位"; height: 36; verticalAlignment: Text.AlignVCenter }
                                SquareSpinBox {
                                    id: slotBox
                                    from: 1
                                    to: 10
                                    editable: false
                                }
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
                                text: "读分支"
                                enabled: root.connected
                                onClicked: backend.loadBranch(slotBox.value)
                            }
                            SquareButton {
                                text: "保存电影"
                                enabled: root.connected
                                onClicked: backend.saveMovie()
                            }
                            SquareButton {
                                text: "导出电影"
                                enabled: root.connected
                                onClicked: exportDialog.open()
                            }
                            SquareButton {
                                text: "截图"
                                enabled: root.connected
                                onClicked: backend.takeScreenshot()
                            }
                            SquareButton {
                                text: "编码"
                                enabled: root.connected
                                onClicked: backend.toggleEncode()
                            }
                        }

                        SectionLabel { text: "游戏执行"; Layout.leftMargin: 8; Layout.topMargin: 8 }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            Label { text: "可执行文件" }
                            SquareTextField {
                                Layout.fillWidth: true
                                text: root.gamePath
                                placeholderText: "游戏可执行文件路径"
                                onTextEdited: root.gamePath = text
                            }
                            SquareButton { text: "浏览"; onClicked: backend.browseGame() }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            Label { text: "参数" }
                            SquareTextField {
                                Layout.fillWidth: true
                                text: root.gameArgs
                                placeholderText: "游戏命令行参数"
                                onTextEdited: root.gameArgs = text
                            }
                        }

                        SectionLabel { text: "电影录制"; Layout.leftMargin: 8; Layout.topMargin: 8 }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            Label { text: "电影文件" }
                            SquareTextField {
                                Layout.fillWidth: true
                                text: root.moviePath
                                placeholderText: "留空则使用 ~/.local/share/tasui/<游戏名>.ltm"
                                onTextEdited: root.moviePath = text
                            }
                            SquareButton { text: "浏览"; onClicked: backend.browseMovie() }
                        }

                        Flow {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            SquareCheckBox {
                                text: "录制"
                                checked: root.recordingEnabled
                                onToggled: root.recordingEnabled = checked
                            }
                            SquareRadioButton {
                                text: "写入"
                                checked: root.recording
                                enabled: root.recordingEnabled && !backend.sessionRunning
                                onToggled: if (checked) root.recording = true
                            }
                            SquareRadioButton {
                                text: "回放"
                                checked: !root.recording
                                enabled: root.recordingEnabled && !backend.sessionRunning
                                onToggled: if (checked) root.recording = false
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            Label { text: "作者" }
                            SquareTextField {
                                Layout.fillWidth: true
                                text: root.author
                                placeholderText: "电影作者"
                                onTextEdited: root.author = text
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 16
                            Label { text: "电影帧数: " + (root.state.movieFrames ?? 0) }
                            Label { text: "电影长度: " + root.movieLength() }
                            Label { text: "重录次数: " + (root.state.rerecords ?? 0) }
                        }

                        SectionLabel { text: "选项"; Layout.leftMargin: 8; Layout.topMargin: 8 }

                        Flow {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            SquareCheckBox {
                                text: "自动重启"
                                checked: root.state.autoRestart === true
                                enabled: root.connected
                                onToggled: backend.setAutoRestart(checked)
                            }
                            SquareCheckBox {
                                text: "鼠标相对模式"
                                checked: root.state.mouseRelative === true
                                enabled: root.connected
                                onToggled: backend.setMouseRelative(checked)
                            }
                            SquareCheckBox {
                                text: "跳过电影设置"
                                checked: root.skipSettings
                                onToggled: root.skipSettings = checked
                            }
                            RowLayout {
                                spacing: 6
                                Label { text: "暂停于帧"; height: 36; verticalAlignment: Text.AlignVCenter }
                                SquareSpinBox {
                                    from: 0
                                    to: 9999999
                                    editable: true
                                    enabled: root.connected
                                    value: root.state.pauseFrame ?? 0
                                    onValueModified: backend.setPauseAtFrame(value)
                                }
                            }
                            RowLayout {
                                spacing: 6
                                Label { text: "快进模式"; height: 36; verticalAlignment: Text.AlignVCenter }
                                SquareComboBox {
                                    model: ["睡眠+混音", "仅睡眠", "不跳过"]
                                    enabled: root.connected
                                    currentIndex: root.state.fastforwardMode === 3 ? 0
                                                  : (root.state.fastforwardMode === 1 ? 1 : 2)
                                    onActivated: backend.setFastForwardMode([3, 1, 0][index])
                                }
                            }
                            RowLayout {
                                spacing: 6
                                Label { text: "渲染"; height: 36; verticalAlignment: Text.AlignVCenter }
                                SquareComboBox {
                                    model: ["全部", "部分", "不渲染"]
                                    enabled: root.connected
                                    currentIndex: root.state.fastforwardRender ?? 1
                                    onActivated: backend.setFastForwardRender(index)
                                }
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            RowLayout {
                                spacing: 6
                                Label { text: "初始帧率"; height: 36; verticalAlignment: Text.AlignVCenter }
                                SquareSpinBox {
                                    from: 1
                                    to: 1000000
                                    editable: true
                                    enabled: root.connected
                                    value: root.fpsNum
                                    onValueModified: root.fpsNum = value
                                }
                                Label { text: "/"; height: 36; verticalAlignment: Text.AlignVCenter }
                                SquareSpinBox {
                                    from: 1
                                    to: 1000000
                                    editable: true
                                    enabled: root.connected
                                    value: root.fpsDen
                                    onValueModified: root.fpsDen = value
                                }
                            }
                            RowLayout {
                                spacing: 6
                                Label { text: "初始时间"; height: 36; verticalAlignment: Text.AlignVCenter }
                                SquareSpinBox {
                                    from: 0
                                    to: 2147483647
                                    editable: true
                                    enabled: root.connected
                                    value: root.elapsedSec
                                    onValueModified: root.elapsedSec = value
                                }
                                SquareSpinBox {
                                    from: 0
                                    to: 999999999
                                    editable: true
                                    enabled: root.connected
                                    value: root.elapsedNsec
                                    onValueModified: root.elapsedNsec = value
                                }
                            }
                            Label { text: "系统时间"; height: 36; verticalAlignment: Text.AlignVCenter }
                            SquareSpinBox {
                                from: 0
                                to: 2147483647
                                editable: true
                                enabled: root.connected
                                value: root.realSec
                                onValueModified: root.realSec = value
                            }
                            SquareSpinBox {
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
                                onClicked: backend.setRealtime(root.realSec, root.realNsec)
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: backend.error.length > 0 ? theme.controlHeight : 0
                            visible: backend.error.length > 0
                            border.width: 0
                            color: Material.color(Material.Red, Material.Shade900)
                            Label {
                                anchors.centerIn: parent
                                text: backend.error
                            }
                        }
                    }
                }
            }
        }
    }

    Dialog {
        id: addColumnDialog
        title: "添加输入列"
        modal: true
        width: 520
        height: 560
        anchors.centerIn: Overlay.overlay

        header: Label {
            text: addColumnDialog.title
            font.pixelSize: theme.fontSizeBody
            font.weight: Font.DemiBold
            leftPadding: 12
            topPadding: 10
            bottomPadding: 10
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 6

            SquareTextField {
                id: columnFilter
                Layout.fillWidth: true
                placeholderText: "筛选输入"
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: backend.availableInputs.filter(function(item) {
                    return columnFilter.text.length === 0
                        || item.description.toLowerCase().indexOf(columnFilter.text.toLowerCase()) >= 0
                })
                delegate: ItemDelegate {
                    required property var modelData
                    width: ListView.view.width
                    implicitHeight: theme.controlHeight
                    font.pixelSize: theme.fontSizeBody
                    text: modelData.description
                    onClicked: {
                        backend.addColumn(modelData.type, modelData.which, modelData.description)
                        addColumnDialog.close()
                    }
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
}
