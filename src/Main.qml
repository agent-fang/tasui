import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: root

    visible: true
    width: 1280
    height: 900
    title: "tasui"
    color: Material.background

    Material.theme: Material.Dark
    Material.background: theme.background
    Material.foreground: theme.foreground
    Material.accent: theme.accent
    Material.roundedScale: theme.radius

    property string gamePath: backend.initialGame
    property string moviePath: backend.initialMovie
    property bool recording: true
    property int selectedFrame: -1
    property int selectedColumn: -1

    readonly property var state: backend.state
    readonly property bool connected: backend.connected

    function statusLabel(status) {
        switch (status) {
        case 0: return "未运行"
        case 1: return "启动中"
        case 2: return "运行中"
        case 3: return "退出中"
        case 4: return "重启中"
        default: return "—"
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
                    Button {
                        text: "浏览"
                        onClicked: backend.browseGame()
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
                    Button {
                        text: "浏览"
                        onClicked: backend.browseMovie()
                    }
                    CheckBox {
                        text: "录制"
                        checked: root.recording
                        onToggled: root.recording = checked
                    }
                }
            }
        }

        Frame {
            Layout.fillWidth: true
            padding: 8

            RowLayout {
                spacing: 8

                Button {
                    text: backend.sessionRunning ? "停止" : "启动"
                    highlighted: !backend.sessionRunning
                    onClicked: {
                        if (backend.sessionRunning)
                            backend.stopSession()
                        else
                            backend.startSession(root.gamePath, root.moviePath, root.recording)
                    }
                }

                Button {
                    text: root.state.paused ? "继续" : "暂停"
                    enabled: root.connected
                    onClicked: backend.pause(!root.state.paused)
                }

                Button {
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

                SpinBox {
                    id: slotBox
                    from: 1
                    to: 10
                    editable: false
                }
                Button {
                    text: "存档"
                    enabled: root.connected
                    onClicked: backend.saveState(slotBox.value)
                }
                Button {
                    text: "读档"
                    enabled: root.connected
                    onClicked: backend.loadState(slotBox.value)
                }
                Button {
                    text: "保存电影"
                    enabled: root.connected
                    onClicked: backend.saveMovie()
                }
            }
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
                    Button {
                        text: "刷新"
                        onClicked: backend.refreshInputs()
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
                    Button {
                        text: "应用"
                        enabled: root.selectedColumn > 0
                        onClicked: root.applyValue(valueField.text)
                    }

                    Item { Layout.fillWidth: true }

                    SpinBox {
                        id: countBox
                        from: 1
                        to: 999
                        value: 1
                    }
                    Button {
                        text: "插入帧"
                        enabled: root.connected && root.selectedFrame >= 0
                        onClicked: backend.insertFrames(root.selectedFrame, countBox.value)
                    }
                    Button {
                        text: "删除帧"
                        enabled: root.connected && root.selectedFrame >= 0
                        onClicked: backend.removeFrames(root.selectedFrame, countBox.value)
                    }
                }
            }
        }
    }
}
