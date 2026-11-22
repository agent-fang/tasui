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
    minimumWidth: 1920
    minimumHeight: 1080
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
    property string addColumnKind: "boolean"
    property bool markersPanelVisible: true
    property bool disableAutoScroll: false
    property bool rewindSeek: true
    property var inputClipboard: []

    readonly property var state: backend.state
    readonly property bool connected: backend.connected

    function movieLength() {
        const sec = root.state.movieLengthSec ?? 0
        const nsec = root.state.movieLengthNsec ?? 0
        return Math.floor(sec / 60) + "m " + (sec % 60) + "s"
    }

    function currentTime() {
        const sec = root.state.currentTimeSec ?? 0
        const nsec = root.state.currentTimeNsec ?? 0
        return Math.floor(sec / 60) + "m " + (sec % 60) + "s"
    }

    function copyFrame() {
        if (root.selectedFrame < 0)
            return
        root.inputClipboard = [backend.inputModel.rowValues(root.selectedFrame)]
    }

    function cutFrame() {
        if (root.selectedFrame < 0)
            return
        copyFrame()
        backend.removeFrames(root.selectedFrame, 1)
    }

    function duplicateFrame() {
        if (root.selectedFrame < 0)
            return
        const values = backend.inputModel.rowValues(root.selectedFrame)
        backend.insertFrames(root.selectedFrame, 1)
        for (let i = 0; i < values.length; i++)
            backend.setInput(root.selectedFrame, i, values[i])
    }

    function clearFrame() {
        if (root.selectedFrame < 0)
            return
        const count = backend.inputModel.rowValues(root.selectedFrame).length
        for (let i = 0; i < count; i++)
            backend.setInput(root.selectedFrame, i, 0)
    }

    function pasteFrame() {
        if (root.selectedFrame < 0 || root.inputClipboard.length === 0)
            return
        const values = root.inputClipboard[0]
        for (let i = 0; i < values.length; i++)
            backend.setInput(root.selectedFrame, i, values[i])
    }

    function pasteInsertFrame() {
        if (root.selectedFrame < 0 || root.inputClipboard.length === 0)
            return
        backend.insertFrames(root.selectedFrame, root.inputClipboard.length)
        for (let frame = 0; frame < root.inputClipboard.length; frame++) {
            const values = root.inputClipboard[frame]
            for (let i = 0; i < values.length; i++)
                backend.setInput(root.selectedFrame + frame, i, values[i])
        }
    }

    function truncateFrames() {
        if (root.selectedFrame < 0)
            return
        const remaining = backend.inputModel.frames() - root.selectedFrame - 1
        if (remaining > 0)
            backend.removeFrames(root.selectedFrame + 1, remaining)
    }

    function startSession(mode) {
        backend.startSession({
            game: root.gamePath,
            args: root.gameArgs,
            movie: root.moviePath,
            recording: root.recording,
            movieEnabled: root.recordingEnabled,
            author: root.author,
            debug: mode,
            skipSettings: root.skipSettings,
            fpsNum: root.fpsNum,
            fpsDen: root.fpsDen,
            elapsedSec: root.elapsedSec,
            elapsedNsec: root.elapsedNsec,
            realSec: root.realSec,
            realNsec: root.realNsec
        })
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

    footer: Rectangle {
        implicitHeight: 28
        border.width: 0
        color: theme.background

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 16

            Label {
                text: root.state.recording === 1 ? "Recording" : (root.state.recording === 2 ? "Playback" : "")
                font.pixelSize: theme.fontSizeCaption
            }
            Label { text: "Frame: " + (root.state.frame ?? 0); font.pixelSize: theme.fontSizeCaption }
            Label { text: "Current time: " + root.currentTime(); font.pixelSize: theme.fontSizeCaption }
            Label {
                text: "Current FPS: " + ((root.state.currentFpsDen ?? 0) > 0
                                     ? ((root.state.currentFpsNum ?? 0) + " / " + root.state.currentFpsDen)
                                     : "- / -")
                font.pixelSize: theme.fontSizeCaption
            }
            Label { text: "Movie length: " + root.movieLength(); font.pixelSize: theme.fontSizeCaption }
            Label { text: "Rerecord count: " + (root.state.rerecords ?? 0); font.pixelSize: theme.fontSizeCaption }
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
            SplitView.preferredWidth: 634
            SplitView.minimumWidth: 420

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

            MenuBar {
                Layout.fillWidth: true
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
                        title: "File"
                        font.pixelSize: theme.fontSizeBody
                        MenuItem { text: "Open Executable..."; onTriggered: backend.browseGame() }
                        MenuItem { text: "Open Movie..."; onTriggered: backend.browseMovie() }
                        MenuSeparator { }
                    }
                    Menu {
                        title: "Settings"
                        font.pixelSize: theme.fontSizeBody
                        MenuItem { text: "Runtime..."; onTriggered: backend.showNative("runtime") }
                        MenuItem { text: "Movie..."; onTriggered: backend.showNative("movie") }
                        MenuItem { text: "Inputs..."; onTriggered: backend.showNative("input") }
                        MenuItem { text: "Audio..."; onTriggered: backend.showNative("audio") }
                        MenuItem { text: "Video..."; onTriggered: backend.showNative("video") }
                        MenuItem { text: "Debug..."; onTriggered: backend.showNative("debug") }
                        MenuItem { text: "Game Specific..."; onTriggered: backend.showNative("game") }
                        MenuItem { text: "Paths..."; onTriggered: backend.showNative("path") }
                        MenuSeparator { }
                        MenuItem { text: "Executable Options..."; onTriggered: backend.showNative("executable") }
                    }
                    Menu {
                        title: "Movie"
                        font.pixelSize: theme.fontSizeBody
                        MenuItem { text: "Movie Settings..."; onTriggered: backend.showNative("moviesettings") }
                        MenuItem { text: "Annotations..."; onTriggered: backend.showNative("annotations") }
                        MenuItem { text: "Save Movie"; enabled: root.connected; onTriggered: backend.saveMovie() }
                        MenuItem { text: "Export Movie..."; enabled: root.connected; onTriggered: exportDialog.open() }
                        MenuItem { text: "Pause Movie at frame..."; enabled: root.connected; onTriggered: pauseMovieDialog.open() }
                        MenuItem {
                            text: "Auto-restart game"
                            checkable: true
                            checked: root.state.autoRestart === true
                            onTriggered: backend.setAutoRestart(checked)
                        }
                        MenuItem {
                            text: "Don't enforce movie settings"
                            checkable: true
                            checked: root.skipSettings
                            onTriggered: root.skipSettings = checked
                        }
                        MenuSeparator { }
                        MenuItem { text: "Input Editor..."; onTriggered: backend.showNative("inputeditor") }
                    }
                    Menu {
                        title: "Tools"
                        font.pixelSize: theme.fontSizeBody
                        MenuItem { text: "Configure encode..."; onTriggered: backend.showNative("encode") }
                        MenuItem { text: "Screenshot..."; enabled: root.connected; onTriggered: backend.takeScreenshot() }
                        Menu {
                            title: "Slow Motion"
                            font.pixelSize: theme.fontSizeBody
                            MenuItem { text: "100% (normal speed)"; onTriggered: backend.setSpeed(1) }
                            MenuItem { text: "50%"; onTriggered: backend.setSpeed(2) }
                            MenuItem { text: "25%"; onTriggered: backend.setSpeed(4) }
                            MenuItem { text: "12%"; onTriggered: backend.setSpeed(8) }
                        }
                        Menu {
                            title: "Fast-forward mode"
                            font.pixelSize: theme.fontSizeBody
                            MenuItem {
                                text: "Skipping sleep"
                                checkable: true
                                checked: (root.state.fastforwardMode & 1) !== 0
                                onTriggered: backend.setFastForwardMode(checked ? ((root.state.fastforwardMode | 1)) : (root.state.fastforwardMode & ~1))
                            }
                            MenuItem {
                                text: "Skipping audio mixing"
                                checkable: true
                                checked: (root.state.fastforwardMode & 2) !== 0
                                onTriggered: backend.setFastForwardMode(checked ? ((root.state.fastforwardMode | 2)) : (root.state.fastforwardMode & ~2))
                            }
                            MenuSeparator { }
                            MenuItem { text: "Skipping no rendering"; onTriggered: backend.setFastForwardRender(0) }
                            MenuItem { text: "Skipping most rendering"; onTriggered: backend.setFastForwardRender(1) }
                            MenuItem { text: "Skipping all rendering"; onTriggered: backend.setFastForwardRender(2) }
                        }
                        Menu {
                            title: "Save State"
                            font.pixelSize: theme.fontSizeBody
                            MenuItem { text: "Slot 1"; onTriggered: backend.saveState(1) }
                            MenuItem { text: "Slot 2"; onTriggered: backend.saveState(2) }
                            MenuItem { text: "Slot 3"; onTriggered: backend.saveState(3) }
                            MenuItem { text: "Slot 4"; onTriggered: backend.saveState(4) }
                            MenuItem { text: "Slot 5"; onTriggered: backend.saveState(5) }
                            MenuItem { text: "Slot 6"; onTriggered: backend.saveState(6) }
                            MenuItem { text: "Slot 7"; onTriggered: backend.saveState(7) }
                            MenuItem { text: "Slot 8"; onTriggered: backend.saveState(8) }
                            MenuItem { text: "Slot 9"; onTriggered: backend.saveState(9) }
                            MenuItem { text: "Slot 10"; onTriggered: backend.saveState(10) }
                        }
                        Menu {
                            title: "Load State"
                            font.pixelSize: theme.fontSizeBody
                            MenuItem { text: "Slot 1"; onTriggered: backend.loadState(1) }
                            MenuItem { text: "Slot 2"; onTriggered: backend.loadState(2) }
                            MenuItem { text: "Slot 3"; onTriggered: backend.loadState(3) }
                            MenuItem { text: "Slot 4"; onTriggered: backend.loadState(4) }
                            MenuItem { text: "Slot 5"; onTriggered: backend.loadState(5) }
                            MenuItem { text: "Slot 6"; onTriggered: backend.loadState(6) }
                            MenuItem { text: "Slot 7"; onTriggered: backend.loadState(7) }
                            MenuItem { text: "Slot 8"; onTriggered: backend.loadState(8) }
                            MenuItem { text: "Slot 9"; onTriggered: backend.loadState(9) }
                            MenuItem { text: "Slot 10"; onTriggered: backend.loadState(10) }
                        }
                        Menu {
                            title: "Load Branch"
                            font.pixelSize: theme.fontSizeBody
                            MenuItem { text: "Slot 1"; onTriggered: backend.loadBranch(1) }
                            MenuItem { text: "Slot 2"; onTriggered: backend.loadBranch(2) }
                            MenuItem { text: "Slot 3"; onTriggered: backend.loadBranch(3) }
                            MenuItem { text: "Slot 4"; onTriggered: backend.loadBranch(4) }
                            MenuItem { text: "Slot 5"; onTriggered: backend.loadBranch(5) }
                            MenuItem { text: "Slot 6"; onTriggered: backend.loadBranch(6) }
                            MenuItem { text: "Slot 7"; onTriggered: backend.loadBranch(7) }
                            MenuItem { text: "Slot 8"; onTriggered: backend.loadBranch(8) }
                            MenuItem { text: "Slot 9"; onTriggered: backend.loadBranch(9) }
                            MenuItem { text: "Slot 10"; onTriggered: backend.loadBranch(10) }
                        }
                        MenuItem { text: "Game information..."; onTriggered: backend.showNative("gameinfo") }
                        MenuItem { text: "Time Trace..."; onTriggered: backend.showNative("timetrace") }
                        MenuSeparator { }
                        MenuItem { text: "Ram Search..."; onTriggered: backend.showNative("ramsearch") }
                        MenuItem { text: "Ram Watch..."; onTriggered: backend.showNative("ramwatch") }
                        MenuItem { text: "Hex Edit..."; onTriggered: backend.showNative("hexview") }
                        MenuItem { text: "Lua Console..."; onTriggered: backend.showNative("lua") }
                    }
                    Menu {
                        title: "Input"
                        font.pixelSize: theme.fontSizeBody
                        MenuItem { text: "Configure mapping..."; onTriggered: backend.showNative("inputmapping") }
                        MenuItem {
                            text: "Mouse relative mode"
                            checkable: true
                            checked: root.state.mouseRelative === true
                            onTriggered: backend.setMouseRelative(checked)
                        }
                        MenuItem { text: "Joystick inputs..."; onTriggered: backend.showNative("controller") }
                        MenuItem { text: "Input Editor..."; onTriggered: backend.showNative("inputeditor") }
                    }
                }

                MenuBar {
                    Layout.fillWidth: true
                    font.pixelSize: theme.fontSizeBody
                    background: Rectangle {
                        border.width: 0
                        color: theme.background
                    }
                    delegate: MenuBarItem {
                        id: editorBarItem
                        implicitHeight: theme.controlHeight
                        font.pixelSize: theme.fontSizeBody
                        background: Rectangle {
                            radius: 0
                            border.width: 0
                            color: editorBarItem.highlighted ? Qt.alpha(theme.accent, 0.18) : "transparent"
                        }
                    }

                    Menu {
                        title: "Inputs"
                        font.pixelSize: theme.fontSizeBody
                        MenuItem {
                            text: "Add boolean input column"
                            onTriggered: {
                                root.addColumnKind = "boolean"
                                backend.requestAvailableInputs()
                                addColumnDialog.open()
                            }
                        }
                        MenuItem {
                            text: "Add analog input column"
                            onTriggered: {
                                root.addColumnKind = "analog"
                                backend.requestAvailableInputs()
                                addColumnDialog.open()
                            }
                        }
                    }

                    Menu {
                        title: "Frames"
                        font.pixelSize: theme.fontSizeBody

                        MenuItem {
                            action: Action {
                                text: "Edit frame events"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: backend.editFrameEvents(root.selectedFrame)
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Insert"
                                shortcut: "Ctrl++"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: backend.insertFrames(root.selectedFrame, 1)
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Insert # frames"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: insertFramesDialog.open()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Add marker"
                                shortcut: "Ctrl+M"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: markerDialog.open()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Remove marker"
                                shortcut: "Ctrl+R"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: backend.removeMarker(root.selectedFrame)
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Duplicate"
                                shortcut: "Ctrl+D"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.duplicateFrame()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Delete"
                                shortcut: "Ctrl+-"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: backend.removeFrames(root.selectedFrame, 1)
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Truncate"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.truncateFrames()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Clear"
                                shortcut: "Del"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.clearFrame()
                            }
                        }
                        MenuSeparator { }
                        MenuItem {
                            action: Action {
                                text: "Copy"
                                shortcut: "Ctrl+C"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.copyFrame()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Cut"
                                shortcut: "Ctrl+X"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.cutFrame()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Paste"
                                shortcut: "Ctrl+V"
                                enabled: root.connected && root.selectedFrame >= 0
                                        && root.inputClipboard.length > 0
                                onTriggered: root.pasteFrame()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Paste Insert"
                                shortcut: "Ctrl+Shift+V"
                                enabled: root.connected && root.selectedFrame >= 0
                                        && root.inputClipboard.length > 0
                                onTriggered: root.pasteInsertFrame()
                            }
                        }
                        MenuSeparator { }
                        MenuItem {
                            action: Action {
                                text: "Undo"
                                shortcut: "Ctrl+Z"
                                enabled: root.connected
                                onTriggered: backend.undoEditor()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: "Redo"
                                shortcut: "Ctrl+Shift+Z"
                                enabled: root.connected
                                onTriggered: backend.redoEditor()
                            }
                        }
                    }

                    Menu {
                        title: "Panels"
                        font.pixelSize: theme.fontSizeBody
                        MenuItem {
                            text: "Markers"
                            checkable: true
                            checked: root.markersPanelVisible
                            onTriggered: root.markersPanelVisible = checked
                        }
                    }

                    Menu {
                        title: "Options"
                        font.pixelSize: theme.fontSizeBody
                        MenuItem {
                            text: "Disable autoscrolling"
                            checkable: true
                            checked: root.disableAutoScroll
                            onTriggered: root.disableAutoScroll = checked
                        }
                        MenuItem {
                            text: "Rewind seeks to current frame"
                            checkable: true
                            checked: root.rewindSeek
                            onTriggered: root.rewindSeek = checked
                        }
                    }
                }

                Connections {
                    target: backend.inputModel
                    function onModelReset() {
                        table.forceLayout()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 0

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
                        if (column === 0) return 20
                        if (column === 1) return 80
                        if (column === backend.inputModel.plusColumn()) return 20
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
                        readonly property bool plusColumn: column === backend.inputModel.plusColumn()
                        readonly property bool isBoolean: {
                            const type = backend.inputModel.columnType(column)
                            return type === 0 || type === 5 || type === 10
                                || type === 15 || type === 17 || type === 19 || type === 21
                        }

                        color: selected ? theme.selection : "transparent"
                        border.width: 0

                        Text {
                            anchors.centerIn: parent
                            text: plusColumn
                                  ? ""
                                  : (column === 0
                                     ? (value > 0 ? (value === 10 ? "B" : String(value)) : "")
                                     : (column === 1 ? String(row)
                                                     : (isBoolean ? (value ? "●" : "") : String(value))))
                            color: column < 2 ? Material.hintTextColor : Material.foreground
                            font.pixelSize: theme.fontSizeBody
                        }

                        Rectangle {
                            anchors.right: parent.right
                            width: 1
                            height: parent.height
                            color: theme.border
                            opacity: 0.5
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: theme.border
                            opacity: 0.5
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton

                            function selectCell() {
                                root.selectedFrame = row
                                root.selectedColumn = column
                                if (column >= 2) {
                                    root.selLocked = backend.inputModel.columnFlag(column, "locked")
                                    root.selAutohold = backend.inputModel.columnFlag(column, "autohold")
                                    root.selAutofire = backend.inputModel.columnFlag(column, "autofire")
                                }
                            }

                            onClicked: function(mouse) {
                                if (mouse.button !== Qt.LeftButton)
                                    return
                                if (plusColumn) {
                                    addColumnMenu.popup()
                                    return
                                }
                                selectCell()
                                if (root.rewindSeek)
                                    backend.seek(row)
                            }
                            onPressed: function(mouse) {
                                if (mouse.button !== Qt.RightButton || column < 2)
                                    return
                                selectCell()
                                columnMenu.popup()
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
                    }

                    ColumnLayout {
                        visible: root.markersPanelVisible
                        Layout.preferredWidth: 170
                        Layout.fillHeight: true
                        spacing: 0

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            border.width: 0
                            color: theme.surface
                            Label {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                text: "Markers"
                            }
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: backend.markers
                            delegate: ItemDelegate {
                                required property var modelData
                                width: ListView.view.width
                                implicitHeight: theme.controlHeight
                                text: modelData.label
                                onClicked: {
                                    root.selectedFrame = modelData.frame
                                    table.positionViewAtRow(modelData.frame, 0)
                                    if (root.rewindSeek)
                                        backend.seek(modelData.frame)
                                }
                            }
                        }
                    }
                }

                Connections {
                    target: backend
                    function onStateChanged() {
                        if (!root.disableAutoScroll && root.state.frame >= 0)
                            table.positionViewAtRow(root.state.frame, TableView.Contain)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.margins: 8
                    spacing: 8
                    Label {
                        height: 36
                        verticalAlignment: Text.AlignVCenter
                        text: root.selectedFrame < 0
                              ? "No frame selected"
                              : "1 frame selected"
                    }
                    Item { Layout.fillWidth: true }
                }

                Menu {
                    id: addColumnMenu
                    MenuItem {
                        text: "Add boolean input column"
                        onTriggered: {
                            root.addColumnKind = "boolean"
                            backend.requestAvailableInputs()
                            addColumnDialog.open()
                        }
                    }
                    MenuItem {
                        text: "Add analog input column"
                        onTriggered: {
                            root.addColumnKind = "analog"
                            backend.requestAvailableInputs()
                            addColumnDialog.open()
                        }
                    }
                }

                Menu {
                    id: columnMenu
                    MenuItem {
                        text: "Lock input column"
                        checkable: true
                        checked: root.selLocked
                        enabled: root.selectedColumn >= 2
                        onTriggered: {
                            root.selLocked = checked
                            backend.setInputFlag(root.selectedColumn, "locked", checked)
                        }
                    }
                    MenuItem {
                        text: "Auto-hold"
                        checkable: true
                        checked: root.selAutohold
                        enabled: root.selectedColumn >= 2
                        onTriggered: {
                            root.selAutohold = checked
                            backend.setInputFlag(root.selectedColumn, "autohold", checked)
                            if (checked && root.selAutofire) {
                                root.selAutofire = false
                                backend.setInputFlag(root.selectedColumn, "autofire", false)
                            }
                        }
                    }
                    MenuItem {
                        text: "Auto-fire"
                        checkable: true
                        checked: root.selAutofire
                        enabled: root.selectedColumn >= 2
                        onTriggered: {
                            root.selAutofire = checked
                            backend.setInputFlag(root.selectedColumn, "autofire", checked)
                            if (checked && root.selAutohold) {
                                root.selAutohold = false
                                backend.setInputFlag(root.selectedColumn, "autohold", false)
                            }
                        }
                    }
                }
            }
        }

        /* 右列：游戏 1280×720（1:1）在上，功能区在下 */
        SplitView {
            orientation: Qt.Vertical
            SplitView.preferredWidth: 1280
            SplitView.maximumWidth: 1280
            SplitView.minimumWidth: 640

            handle: Rectangle {
                implicitHeight: 6
                border.width: 0
                color: hover2.hovered ? theme.accent : "transparent"
                HoverHandler { id: hover2 }
            }

            Rectangle {
                SplitView.preferredHeight: 720
                SplitView.minimumHeight: 240
                color: "#000000"
                border.width: 0
                clip: true

                Image {
                    id: preview
                    width: 1280
                    height: 720
                    anchors.right: parent.right
                    anchors.top: parent.top
                    horizontalAlignment: Image.AlignRight
                    verticalAlignment: Image.AlignTop
                    source: backend.previewSource
                    fillMode: Image.Pad
                    asynchronous: true
                    cache: false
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
                            text: "OK"
                            onClicked: backend.clearAlert()
                        }
                    }
                }
            }

            Item {
                SplitView.minimumHeight: 240

                ScrollView {
                    anchors.fill: parent
                    clip: true
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: parent.width
                        spacing: 8
                        Layout.margins: 8
                        Layout.bottomMargin: 16

                        Flow {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            SquareButton {
                                text: backend.sessionRunning ? "Stop" : "Start"
                                highlighted: !backend.sessionRunning
                                onClicked: {
                                    if (backend.sessionRunning)
                                        backend.stopSession()
                                    else
                                        root.startSession("")
                                }
                            }
                            SquareCheckBox {
                                text: "Pause"
                                checked: root.state.paused === true
                                enabled: root.connected
                                onToggled: backend.pause(checked)
                            }
                            SquareCheckBox {
                                text: "Fast-forward"
                                checked: root.state.fastforward === true
                                enabled: root.connected
                                onToggled: backend.setFastForward(checked)
                            }
                            SquareComboBox {
                                model: ["100% (normal speed)", "50%", "25%", "12%"]
                                enabled: root.connected
                                onActivated: backend.setSpeed([1, 2, 4, 8][index])
                            }
                            SquareButton {
                                text: "Launch with GDB"
                                enabled: !backend.sessionRunning
                                onClicked: launchMenu.open()
                                Menu {
                                    id: launchMenu
                                    MenuItem { text: "Launch with GDB"; onTriggered: root.startSession("gdb") }
                                    MenuItem { text: "Launch with LLDB"; onTriggered: root.startSession("lldb") }
                                    MenuItem { text: "Launch with strace"; onTriggered: root.startSession("strace") }
                                }
                            }
                            SquareButton {
                                text: "Save Movie"
                                enabled: root.connected
                                onClicked: backend.saveMovie()
                            }
                            SquareButton {
                                text: "Export Movie..."
                                enabled: root.connected
                                onClicked: exportDialog.open()
                            }
                            SquareButton {
                                text: "Screenshot..."
                                enabled: root.connected
                                onClicked: backend.takeScreenshot()
                            }
                            SquareButton {
                                text: "Start encode"
                                enabled: root.connected
                                onClicked: backend.toggleEncode()
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 16

                            ColumnLayout {
                                width: 310
                                spacing: 8

                                SectionLabel { text: "Game execution" }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Label { text: "Game executable" }
                                    SquareTextField {
                                        Layout.fillWidth: true
                                        text: root.gamePath
                                        onTextEdited: root.gamePath = text
                                    }
                                    SquareButton { text: "Browse..."; onClicked: backend.browseGame() }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Label { text: "Command-line options" }
                                    SquareTextField {
                                        Layout.fillWidth: true
                                        text: root.gameArgs
                                        onTextEdited: root.gameArgs = text
                                    }
                                }
                            }

                            ColumnLayout {
                                width: 500
                                spacing: 8

                                SectionLabel { text: "Movie recording" }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Label { text: "Movie file:" }
                                    SquareTextField {
                                        Layout.fillWidth: true
                                        text: root.moviePath
                                        onTextEdited: root.moviePath = text
                                    }
                                    SquareButton { text: "Browse..."; onClicked: backend.browseMovie() }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SquareCheckBox {
                                        text: "Movie recording"
                                        checked: root.recordingEnabled
                                        onToggled: root.recordingEnabled = checked
                                    }
                                    Label { text: "Movie status"; height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareRadioButton {
                                        text: "Recording"
                                        checked: root.recording
                                        enabled: root.recordingEnabled && !backend.sessionRunning
                                        onToggled: if (checked) root.recording = true
                                    }
                                    SquareRadioButton {
                                        text: "Playback"
                                        checked: !root.recording
                                        enabled: root.recordingEnabled && !backend.sessionRunning
                                        onToggled: if (checked) root.recording = false
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Label { text: "Authors:" }
                                    SquareTextField {
                                        Layout.fillWidth: true
                                        text: root.author
                                        onTextEdited: root.author = text
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 16
                                    Label { text: "Movie frame count: " + (root.state.movieFrames ?? 0) }
                                    Label { text: "Movie length: " + root.movieLength() }
                                    Label { text: "Rerecord count: " + (root.state.rerecords ?? 0) }
                                }
                            }

                            ColumnLayout {
                                width: 420
                                spacing: 8

                                SectionLabel { text: "General options" }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Label { text: "Frames per second:"; height: 36; verticalAlignment: Text.AlignVCenter }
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
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Label { text: "Elapsed time:"; height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 0
                                        to: 2147483647
                                        editable: true
                                        enabled: root.connected
                                        value: root.elapsedSec
                                        onValueModified: root.elapsedSec = value
                                    }
                                    Label { text: "sec"; height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 0
                                        to: 999999999
                                        editable: true
                                        enabled: root.connected
                                        value: root.elapsedNsec
                                        onValueModified: root.elapsedNsec = value
                                    }
                                    Label { text: "nsec"; height: 36; verticalAlignment: Text.AlignVCenter }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Label { text: "System time:"; height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 0
                                        to: 2147483647
                                        editable: true
                                        enabled: root.connected
                                        value: root.realSec
                                        onValueModified: root.realSec = value
                                    }
                                    Label { text: "sec"; height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 0
                                        to: 999999999
                                        editable: true
                                        enabled: root.connected
                                        value: root.realNsec
                                        onValueModified: root.realNsec = value
                                    }
                                    Label { text: "nsec"; height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareButton {
                                        text: "Set"
                                        enabled: root.connected
                                        onClicked: backend.setRealtime(root.realSec, root.realNsec)
                                    }
                                }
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
        id: insertFramesDialog
        title: "Insert # frames"
        modal: true
        width: 360
        height: 160
        anchors.centerIn: Overlay.overlay

        ColumnLayout {
            anchors.fill: parent
            spacing: 8
            SquareSpinBox {
                id: insertFrameCount
                Layout.fillWidth: true
                from: 1
                to: 999
                value: 1
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                SquareButton { text: "Cancel"; onClicked: insertFramesDialog.close() }
                SquareButton {
                    text: "OK"
                    onClicked: {
                        backend.insertFrames(root.selectedFrame, insertFrameCount.value)
                        insertFramesDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        id: pauseMovieDialog
        title: "Pause Movie"
        modal: true
        width: 360
        height: 160
        anchors.centerIn: Overlay.overlay

        ColumnLayout {
            anchors.fill: parent
            spacing: 8
            SquareSpinBox {
                id: pauseFrameValue
                Layout.fillWidth: true
                from: 0
                to: 9999999
                editable: true
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                SquareButton { text: "Cancel"; onClicked: pauseMovieDialog.close() }
                SquareButton {
                    text: "OK"
                    onClicked: {
                        backend.setPauseAtFrame(pauseFrameValue.value)
                        pauseMovieDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        id: markerDialog
        title: "Add marker"
        modal: true
        width: 360
        height: 160
        anchors.centerIn: Overlay.overlay

        ColumnLayout {
            anchors.fill: parent
            spacing: 8
            SquareTextField {
                id: markerInput
                Layout.fillWidth: true
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                SquareButton { text: "Cancel"; onClicked: markerDialog.close() }
                SquareButton {
                    text: "OK"
                    onClicked: {
                        backend.addMarker(root.selectedFrame, markerInput.text)
                        markerDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        id: addColumnDialog
        title: root.addColumnKind === "analog" ? "Add analog input column" : "Add boolean input column"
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
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: backend.availableInputs.filter(function(item) {
                    const booleanTypes = [0, 5, 10, 15, 17, 19, 21]
                    const isBoolean = booleanTypes.indexOf(item.type) >= 0
                    const matchesKind = root.addColumnKind === "analog" ? !isBoolean : isBoolean
                    const matchesText = columnFilter.text.length === 0
                        || item.description.toLowerCase().indexOf(columnFilter.text.toLowerCase()) >= 0
                    return matchesKind && matchesText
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
        title: "Export Movie..."
        fileMode: FileDialog.SaveFile
        nameFilters: ["libTAS movie files (*.ltm)"]
        onAccepted: backend.exportMovie(selectedFile.toString().replace(/^file:\/\//, ""))
    }
}
