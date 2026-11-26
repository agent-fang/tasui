import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Dialogs
import "ui/settings"
import "ui/input"
import "ui/controllers"
import "ui/tools"
import "ui"

ApplicationWindow {
    id: root

    visible: true
    width: startupWidth
    height: startupHeight
    minimumWidth: minimumWindowWidth
    minimumHeight: minimumWindowHeight
    readonly property bool stackedPanes: width < 786
    title: qsTr("libTAS modified")
    color: backend.previewPaired ? "transparent" : Material.background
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
    property bool skipSettingsUserSet: false
    property int fpsNum: 60
    property int fpsDen: 1
    property int elapsedSec: 0
    property int elapsedNsec: 0
    property int realSec: 0
    property int realNsec: 0

    property int selectedFrame: -1
    property int selectionAnchor: -1
    readonly property int selectionFirst: Math.min(selectedFrame, selectionAnchor)
    readonly property int selectionLast: Math.max(selectedFrame, selectionAnchor)
    property int selectedColumn: -1
    property int editFrame: -1
    property int editColumn: -1
    property bool selLocked: false
    property bool selAutohold: false
    property bool selAutofire: false
    property string lastScreenshot: ""
    property bool markersPanelVisible: false
    property bool disableAutoScroll: false
    property int lastObservedFrame: -1
    property string inputClipboard: ""
    property string launchProfile: ""
    property bool argumentsEdited: false
    property bool mappingRequested: false

    readonly property var sessionBackend: backend
    readonly property var state: backend.state
    readonly property bool connected: backend.connected
    readonly property bool activeGame: root.state.status === 2
    readonly property bool canConfigureGame: !backend.sessionStarting && (!backend.sessionRunning || root.state.status === 0)
    readonly property bool hasMovie: root.connected && root.state.movieLoaded === true && !backend.sessionStarting
    onGamePathChanged: {
        launchProfile = ""
        argumentsEdited = false
    }

    function openSurface(surfaceId) {
        if (surfaceId === "input-editor") {
            table.forceActiveFocus()
        } else if (surfaceId.indexOf("settings-") === 0
                   || surfaceId === "executable-options"
                   || surfaceId === "movie-settings") {
            if (surfaceId !== "movie-settings")
                backend.ensureConfiguration(root.gamePath)
            settingsSurfaces.open(surfaceId)
        } else if (surfaceId === "annotations"
                   || surfaceId === "input-events"
                   || surfaceId === "analog-inputs"
                   || surfaceId === "movie-change-log") {
            if (surfaceId === "input-events")
                inputAuxSurfaces.frameNumber = root.selectedFrame
            inputAuxSurfaces.open(surfaceId)
        } else if (surfaceId === "input-mapping") {
            if (!root.connected || (root.state.status === 0 && root.state.gamePath !== root.gamePath)) {
                backend.ensureConfiguration(root.gamePath)
                root.mappingRequested = backend.sessionRunning && !backend.connected
                if (!backend.connected)
                    return
            }
            controllerSurfaces.open(surfaceId)
        } else if (surfaceId === "controller-inputs") {
            controllerSurfaces.open(surfaceId)
        } else {
            if (surfaceId === "lua-console" || surfaceId === "time-trace"
                    || surfaceId === "ram-watch" || surfaceId === "ram-watch-edit" || surfaceId === "encode")
                backend.ensureConfiguration(root.gamePath)
            toolSurfaces.open(surfaceId)
        }
    }

    function movieLength() {
        const sec = root.state.movieLengthSec ?? 0
        return Math.floor(sec / 60) + "m " + (sec % 60) + "s"
    }


    function selectGame(path) {
        root.gamePath = path
        backend.rememberPath("game", path)
        backend.ensureConfiguration(path)
    }

    function selectFrame(frame, extend) {
        if (!extend || selectionAnchor < 0)
            selectionAnchor = frame
        selectedFrame = frame
    }

    function selectColumn(column) {
        selectedColumn = column
        selLocked = backend.inputModel.columnFlag(column, "locked")
        selAutohold = backend.inputModel.columnFlag(column, "autohold")
        selAutofire = backend.inputModel.columnFlag(column, "autofire")
    }

    function editFrames(operation, count) {
        if (selectionFirst < 0)
            return
        const size = count ?? (selectionLast - selectionFirst + 1)
        const paste = operation === "paste" || operation === "pasteInsert"
        backend.editFrames(operation, selectionFirst, size, paste ? inputClipboard : "", function(result, error) {
            if (!error && (operation === "copy" || operation === "cut"))
                root.inputClipboard = result.clipboard ?? ""
        })
    }

    function seekToFrame(frame) {
        backend.seek(frame)
    }

    function openMarker(frame) {
        const existing = backend.markers.find(marker => marker.frame === frame)
        markerDialog.targetFrame = frame
        markerDialog.editing = !!existing
        markerInput.text = existing?.text ?? ""
        markerDialog.open()
    }

    function scrollMarker(frame) {
        root.selectFrame(frame, false)
        table.positionViewAtRow(frame, TableView.Contain)
    }

    function submitInitialOptions() {
        if (root.state.status !== 0 || root.launchProfile !== root.gamePath)
            return
        backend.setInitialMovieOptions({fpsNum, fpsDen, elapsedSec, elapsedNsec, realSec, realNsec})
    }

    function runDebugger(mode) {
        if (activeGame)
            backend.attachDebugger(mode)
        else
            root.startSession(mode)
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
        enabled: root.activeGame
        onActivated: backend.pause(!root.state.paused)
    }
    Shortcut {
        sequence: "."
        enabled: root.activeGame
        onActivated: backend.frameAdvance()
    }
    Shortcut {
        sequence: "Ctrl+S"
        enabled: root.hasMovie
        onActivated: backend.saveMovie()
    }

    Connections {
        target: backend
        function onStateChanged() {
            if (!root.gamePath && root.state.gamePath)
                root.gamePath = root.state.gamePath
            if (!root.moviePath && root.state.movieLoaded && root.state.moviePath)
                root.moviePath = root.state.moviePath
            if (root.state.gamePath === root.gamePath && root.launchProfile !== root.gamePath) {
                root.launchProfile = root.gamePath
                if (!root.argumentsEdited)
                    root.gameArgs = root.state.gameArgs ?? ""
                root.fpsNum = root.state.initialFpsNum ?? 60
                root.fpsDen = root.state.initialFpsDen ?? 1
                root.elapsedSec = root.state.initialElapsedSec ?? 0
                root.elapsedNsec = root.state.initialElapsedNsec ?? 0
                root.realSec = root.state.initialRealSec ?? 0
                root.realNsec = root.state.initialRealNsec ?? 0
            }
            if (root.state.movieLoaded && root.state.recording === 2)
                root.author = root.state.authors ?? ""
        }
        function onMovieOpened(path) {
            root.moviePath = path
            root.recordingEnabled = true
            root.recording = false
        }
        function onMovieOverwriteRequested(path) {
            movieOverwrite.path = path
            movieOverwrite.open()
        }
        function onConnectedChanged() {
            if (root.mappingRequested && backend.connected) {
                root.mappingRequested = false
                controllerSurfaces.open("input-mapping")
            }
        }
        function onSessionRunningChanged() {
            if (!backend.sessionRunning)
                root.mappingRequested = false
        }
        function onScreenshotTaken(path) {
            root.lastScreenshot = path
        }
        function onPathBrowsed(kind, path) {
            if (kind === "game") {
                root.selectGame(path)
            } else if (kind === "movie") {
                root.moviePath = path
                backend.rememberPath("movie", path)
            }
        }
    }

    footer: MainStatusBar {
        objectName: "mainStatusBar"
        sessionState: root.state
        screenshotPath: root.lastScreenshot
    }

    SplitView {
        anchors.fill: parent
        orientation: root.stackedPanes ? Qt.Vertical : Qt.Horizontal

        handle: Rectangle {
            implicitWidth: 6
            implicitHeight: 6
            border.width: 0
            color: hover.hovered ? theme.accent : (backend.previewPaired ? theme.background : "transparent")
            HoverHandler { id: hover }
        }

        /* 输入区：整列 */
        Rectangle {
            SplitView.preferredWidth: Math.max(460, Math.min(root.width * 0.34, 640))
            SplitView.minimumWidth: root.stackedPanes ? 0 : Math.min(460, root.width * 0.42)
            SplitView.preferredHeight: root.height * 0.34
            SplitView.minimumHeight: 140
            color: theme.background
            border.width: 0

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

            MenuBar {
                objectName: "mainMenuBar"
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
                        Material.roundedScale: Material.NotRounded
                        title: qsTr("File")
                        font.pixelSize: theme.fontSizeBody
                        MenuItem { text: qsTr("Open Executable..."); enabled: root.canConfigureGame; onTriggered: backend.browseGame() }
                        Menu {
                            Material.roundedScale: Material.NotRounded
                            title: qsTr("Recent Game Paths")
                            enabled: backend.recentGamePaths.length > 0
                            Repeater {
                                model: backend.recentGamePaths
                                MenuItem {
                                    required property string modelData
                                    text: modelData
                                    enabled: root.canConfigureGame
                                    onTriggered: root.selectGame(modelData)
                                }
                            }
                        }
                        MenuItem { text: qsTr("Executable Options..."); enabled: root.canConfigureGame; onTriggered: root.openSurface("executable-options") }
                    }
                    Menu {
                        Material.roundedScale: Material.NotRounded
                        title: qsTr("Settings")
                        font.pixelSize: theme.fontSizeBody
                        MenuItem { text: qsTr("Runtime..."); onTriggered: root.openSurface("settings-runtime") }
                        MenuItem { text: qsTr("Movie..."); onTriggered: root.openSurface("settings-movie") }
                        MenuItem { text: qsTr("Inputs..."); onTriggered: root.openSurface("settings-input") }
                        MenuItem { text: qsTr("Audio..."); onTriggered: root.openSurface("settings-audio") }
                        MenuItem { text: qsTr("Video..."); onTriggered: root.openSurface("settings-video") }
                        MenuItem { text: qsTr("Debug..."); onTriggered: root.openSurface("settings-debug") }
                        MenuItem { text: qsTr("Game Specific..."); onTriggered: root.openSurface("settings-game-specific") }
                        MenuItem { text: qsTr("Paths..."); onTriggered: root.openSurface("settings-paths") }
                    }
                    Menu {
                        Material.roundedScale: Material.NotRounded
                        title: qsTr("Movie")
                        font.pixelSize: theme.fontSizeBody
                        MenuItem {
                            text: qsTr("Open Movie...")
                            enabled: root.canConfigureGame && root.gamePath.length > 0
                            onTriggered: openMovieDialog.open()
                        }
                        Menu {
                            Material.roundedScale: Material.NotRounded
                            title: qsTr("Recent Movie Files")
                            enabled: backend.recentMoviePaths.length > 0
                            Repeater {
                                model: backend.recentMoviePaths
                                MenuItem {
                                    required property string modelData
                                    text: modelData
                                    enabled: root.canConfigureGame && root.gamePath.length > 0
                                    onTriggered: {
                                        backend.ensureConfiguration(root.gamePath)
                                        backend.openMovie(modelData)
                                    }
                                }
                            }
                        }
                        MenuItem { text: qsTr("Save Movie"); enabled: root.hasMovie; onTriggered: backend.saveMovie() }
                        MenuItem { text: qsTr("Export Movie..."); enabled: root.hasMovie; onTriggered: exportDialog.open() }
                        MenuItem { text: qsTr("Movie Settings..."); enabled: root.hasMovie; onTriggered: root.openSurface("movie-settings") }
                        MenuItem {
                            text: qsTr("Don't enforce movie settings")
                            checkable: true
                            checked: root.skipSettings
                            onTriggered: {
                                root.skipSettings = checked
                                root.skipSettingsUserSet = true
                                if (root.connected)
                                    backend.setMovieSkipSettings(checked)
                            }
                        }
                        MenuSeparator { }
                        MenuItem { text: qsTr("Annotations..."); enabled: root.hasMovie; onTriggered: root.openSurface("annotations") }
                        MenuSeparator { }
                        MenuItem {
                            text: qsTr("Pause Movie at frame...")
                            enabled: root.activeGame && root.hasMovie
                            onTriggered: {
                                pauseFrameValue.value = root.state.pauseFrame ?? 0
                                pauseMovieDialog.open()
                            }
                        }
                        MenuItem {
                            text: qsTr("Auto-restart game")
                            checkable: true
                            checked: root.state.autoRestart === true
                            enabled: root.connected
                            onTriggered: backend.setAutoRestart(checked)
                        }
                        MenuItem { text: qsTr("Input Editor..."); onTriggered: root.openSurface("input-editor") }
                    }
                    Menu {
                        Material.roundedScale: Material.NotRounded
                        objectName: "toolsMenu"
                        title: qsTr("Tools")
                        font.pixelSize: theme.fontSizeBody
                        MenuItem { text: qsTr("Configure encode..."); onTriggered: root.openSurface("encode") }
                        MenuItem {
                            text: root.state.encodeRunning === true ? qsTr("Stop encode") : qsTr("Start encode")
                            enabled: root.activeGame
                            onTriggered: backend.toggleEncode()
                        }
                        MenuItem { text: qsTr("Screenshot..."); enabled: root.activeGame; onTriggered: backend.takeScreenshot() }
                        MenuSeparator { }
                        Menu {
                            Material.roundedScale: Material.NotRounded
                            title: qsTr("Slow Motion")
                            font.pixelSize: theme.fontSizeBody
                            enabled: root.connected
                            MenuItem { text: qsTr("100% (normal speed)"); onTriggered: backend.setSpeed(1) }
                            MenuItem { text: qsTr("50%"); onTriggered: backend.setSpeed(2) }
                            MenuItem { text: qsTr("25%"); onTriggered: backend.setSpeed(4) }
                            MenuItem { text: qsTr("12%"); onTriggered: backend.setSpeed(8) }
                        }
                        MenuSeparator { }
                        Menu {
                            Material.roundedScale: Material.NotRounded
                            objectName: "fastForwardMenu"
                            title: qsTr("Fast-forward mode")
                            font.pixelSize: theme.fontSizeBody
                            enabled: root.connected
                            MenuItem {
                                text: qsTr("Skipping sleep")
                                checkable: true
                                checked: (root.state.fastforwardMode & 1) !== 0
                                onTriggered: backend.setFastForwardMode(checked ? (root.state.fastforwardMode | 1) : (root.state.fastforwardMode & ~1))
                            }
                            MenuItem {
                                text: qsTr("Skipping audio mixing")
                                checkable: true
                                checked: (root.state.fastforwardMode & 2) !== 0
                                onTriggered: backend.setFastForwardMode(checked ? (root.state.fastforwardMode | 2) : (root.state.fastforwardMode & ~2))
                            }
                            MenuSeparator { }
                            MenuItem { text: qsTr("Skipping no rendering"); onTriggered: backend.setFastForwardRender(0) }
                            MenuItem { text: qsTr("Skipping most rendering"); onTriggered: backend.setFastForwardRender(1) }
                            MenuItem { text: qsTr("Skipping all rendering"); onTriggered: backend.setFastForwardRender(2) }
                        }
                        MenuSeparator { }
                        Menu {
                            Material.roundedScale: Material.NotRounded
                            title: qsTr("Save State")
                            font.pixelSize: theme.fontSizeBody
                            enabled: root.connected
                            MenuItem { text: qsTr("Slot 1"); onTriggered: backend.saveState(1) }
                            MenuItem { text: qsTr("Slot 2"); onTriggered: backend.saveState(2) }
                            MenuItem { text: qsTr("Slot 3"); onTriggered: backend.saveState(3) }
                            MenuItem { text: qsTr("Slot 4"); onTriggered: backend.saveState(4) }
                            MenuItem { text: qsTr("Slot 5"); onTriggered: backend.saveState(5) }
                            MenuItem { text: qsTr("Slot 6"); onTriggered: backend.saveState(6) }
                            MenuItem { text: qsTr("Slot 7"); onTriggered: backend.saveState(7) }
                            MenuItem { text: qsTr("Slot 8"); onTriggered: backend.saveState(8) }
                            MenuItem { text: qsTr("Slot 9"); onTriggered: backend.saveState(9) }
                            MenuItem { text: qsTr("Slot 10"); onTriggered: backend.saveState(10) }
                        }
                        Menu {
                            Material.roundedScale: Material.NotRounded
                            title: qsTr("Load State")
                            font.pixelSize: theme.fontSizeBody
                            enabled: root.connected
                            MenuItem { text: qsTr("Slot 1"); onTriggered: backend.loadState(1) }
                            MenuItem { text: qsTr("Slot 2"); onTriggered: backend.loadState(2) }
                            MenuItem { text: qsTr("Slot 3"); onTriggered: backend.loadState(3) }
                            MenuItem { text: qsTr("Slot 4"); onTriggered: backend.loadState(4) }
                            MenuItem { text: qsTr("Slot 5"); onTriggered: backend.loadState(5) }
                            MenuItem { text: qsTr("Slot 6"); onTriggered: backend.loadState(6) }
                            MenuItem { text: qsTr("Slot 7"); onTriggered: backend.loadState(7) }
                            MenuItem { text: qsTr("Slot 8"); onTriggered: backend.loadState(8) }
                            MenuItem { text: qsTr("Slot 9"); onTriggered: backend.loadState(9) }
                            MenuItem { text: qsTr("Slot 10"); onTriggered: backend.loadState(10) }
                        }
                        Menu {
                            Material.roundedScale: Material.NotRounded
                            title: qsTr("Load Branch")
                            font.pixelSize: theme.fontSizeBody
                            enabled: root.connected
                            MenuItem { text: qsTr("Slot 1"); onTriggered: backend.loadBranch(1) }
                            MenuItem { text: qsTr("Slot 2"); onTriggered: backend.loadBranch(2) }
                            MenuItem { text: qsTr("Slot 3"); onTriggered: backend.loadBranch(3) }
                            MenuItem { text: qsTr("Slot 4"); onTriggered: backend.loadBranch(4) }
                            MenuItem { text: qsTr("Slot 5"); onTriggered: backend.loadBranch(5) }
                            MenuItem { text: qsTr("Slot 6"); onTriggered: backend.loadBranch(6) }
                            MenuItem { text: qsTr("Slot 7"); onTriggered: backend.loadBranch(7) }
                            MenuItem { text: qsTr("Slot 8"); onTriggered: backend.loadBranch(8) }
                            MenuItem { text: qsTr("Slot 9"); onTriggered: backend.loadBranch(9) }
                            MenuItem { text: qsTr("Slot 10"); onTriggered: backend.loadBranch(10) }
                        }
                        MenuSeparator { }
                        MenuItem { text: qsTr("Game information..."); onTriggered: root.openSurface("game-information") }
                        MenuSeparator { }
                        MenuItem { text: qsTr("Ram Search..."); onTriggered: root.openSurface("ram-search") }
                        MenuItem { text: qsTr("Ram Watch..."); onTriggered: root.openSurface("ram-watch") }
                        MenuItem { text: qsTr("Hex Edit..."); onTriggered: root.openSurface("hex-view") }
                        MenuSeparator { }
                        MenuItem { text: qsTr("Lua Console..."); onTriggered: root.openSurface("lua-console") }
                        MenuItem { text: qsTr("Time Trace..."); onTriggered: root.openSurface("time-trace") }
                    }
                    Menu {
                        Material.roundedScale: Material.NotRounded
                        title: qsTr("Input")
                        font.pixelSize: theme.fontSizeBody
                        MenuItem {
                            text: qsTr("Configure mapping...")
                            enabled: root.connected || (!backend.sessionRunning && root.gamePath.length > 0)
                            onTriggered: root.openSurface("input-mapping")
                        }
                        MenuItem {
                            text: qsTr("Mouse relative mode")
                            checkable: true
                            checked: root.state.mouseRelative === true
                            onTriggered: backend.setMouseRelative(checked)
                        }
                        MenuItem { text: qsTr("Joystick inputs..."); onTriggered: root.openSurface("controller-inputs") }
                    }
                }

                MenuBar {
                    objectName: "editorMenuBar"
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
                        Material.roundedScale: Material.NotRounded
                        title: qsTr("Inputs")
                        font.pixelSize: theme.fontSizeBody
                        MenuItem {
                            text: qsTr("Add boolean input column")
                            onTriggered: {
                                backend.requestAvailableInputs()
                                addColumnDialog.open()
                            }
                        }
                        MenuItem {
                            text: qsTr("Add analog input column")
                            onTriggered: root.openSurface("analog-inputs")
                        }
                    }

                    Menu {
                        Material.roundedScale: Material.NotRounded
                        title: qsTr("Frames")
                        font.pixelSize: theme.fontSizeBody

                        MenuItem {
                            action: Action {
                                text: qsTr("Edit frame events")
                                enabled: root.connected && root.selectedFrame >= (root.state.frame ?? 0)
                                         && root.selectedFrame < backend.inputModel.frames()
                                onTriggered: root.openSurface("input-events")
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Insert")
                                shortcut: "Ctrl++"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.editFrames("insert", 1)
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Insert # frames")
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: insertFramesDialog.open()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: backend.markers.some(marker => marker.frame === root.selectedFrame)
                                      ? qsTr("Edit marker") : qsTr("Add marker")
                                shortcut: "Ctrl+M"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.openMarker(root.selectedFrame)
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Remove marker")
                                shortcut: "Ctrl+R"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: backend.removeMarker(root.selectedFrame)
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Duplicate")
                                shortcut: "Ctrl+D"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.editFrames("duplicate")
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Delete")
                                shortcut: "Ctrl+-"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.editFrames("remove")
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Truncate")
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.editFrames("truncate")
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Clear")
                                shortcut: "Del"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.editFrames("clear")
                            }
                        }
                        MenuSeparator { }
                        MenuItem {
                            action: Action {
                                text: qsTr("Copy")
                                shortcut: "Ctrl+C"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.editFrames("copy")
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Cut")
                                shortcut: "Ctrl+X"
                                enabled: root.connected && root.selectedFrame >= 0
                                onTriggered: root.editFrames("cut")
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Paste")
                                shortcut: "Ctrl+V"
                                enabled: root.connected && root.selectedFrame >= 0
                                        && root.inputClipboard.length > 0
                                onTriggered: root.editFrames("paste")
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Paste Insert")
                                shortcut: "Ctrl+Shift+V"
                                enabled: root.connected && root.selectedFrame >= 0
                                        && root.inputClipboard.length > 0
                                onTriggered: root.editFrames("pasteInsert")
                            }
                        }
                        MenuSeparator { }
                        MenuItem {
                            action: Action {
                                text: qsTr("Undo")
                                shortcut: "Ctrl+Z"
                                enabled: root.connected
                                onTriggered: backend.undoEditor()
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Redo")
                                shortcut: "Ctrl+Shift+Z"
                                enabled: root.connected
                                onTriggered: backend.redoEditor()
                            }
                        }
                    }

                    Menu {
                        Material.roundedScale: Material.NotRounded
                        title: qsTr("Panels")
                        font.pixelSize: theme.fontSizeBody
                        MenuItem {
                            text: qsTr("Markers")
                            checkable: true
                            checked: root.markersPanelVisible
                            onTriggered: root.markersPanelVisible = checked
                        }
                        MenuItem { text: qsTr("Change Log"); onTriggered: root.openSurface("movie-change-log") }
                    }

                    Menu {
                        Material.roundedScale: Material.NotRounded
                        title: qsTr("Options")
                        font.pixelSize: theme.fontSizeBody
                        MenuItem {
                            action: Action {
                                text: qsTr("Disable autoscrolling")
                                shortcut: "Alt+D"
                                checkable: true
                                checked: root.disableAutoScroll
                                onTriggered: root.disableAutoScroll = checked
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Rewind seeks to current frame")
                                shortcut: "Alt+R"
                                checkable: true
                                enabled: root.connected
                                checked: root.state.rewindSeek === true
                                onTriggered: backend.setEditorOptions({rewindSeek: checked})
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Disable fastforward during rewind")
                                shortcut: "Alt+F"
                                checkable: true
                                enabled: root.connected
                                checked: root.state.rewindFastforward === false
                                onTriggered: backend.setEditorOptions({rewindFastforward: !checked})
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Autopause on markers")
                                shortcut: "Alt+A"
                                checkable: true
                                enabled: root.connected
                                checked: root.state.markerPause === true
                                onTriggered: backend.setEditorOptions({markerPause: checked})
                            }
                        }
                        MenuItem {
                            action: Action {
                                text: qsTr("Move markers on frame addition or removal")
                                shortcut: "Alt+M"
                                checkable: true
                                enabled: root.connected
                                checked: root.state.markerMove === true
                                onTriggered: backend.setEditorOptions({markerMove: checked})
                            }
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
                            objectName: "inputHeader"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 26
                            syncView: table
                            clip: true
                            delegate: Label {
                                id: headerCell
                                required property int column
                                required property var display
                                textFormat: Text.PlainText
                                text: display ?? ""
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                font.pixelSize: theme.fontSizeBody
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: {
                                        if (headerCell.column < 2 || headerCell.column >= backend.inputModel.plusColumn())
                                            return
                                        root.selectColumn(headerCell.column)
                                        columnMenu.popup()
                                    }
                                }
                                TapHandler {
                                    enabled: headerCell.column === backend.inputModel.plusColumn()
                                    onTapped: addColumnMenu.popup()
                                }
                            }
                        }

                TableView {
                    id: table
                    objectName: "inputTable"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: backend.inputModel
                    clip: true
                    reuseItems: true
                    boundsBehavior: Flickable.StopAtBounds

                    columnWidthProvider: function(column) {
                        if (column === 0) return 24
                        if (column === 1) return 56
                        if (column === backend.inputModel.plusColumn()) return 24
                        const type = backend.inputModel.columnType(column)
                        const isBoolean = type === 0 || type === 5 || type === 10
                            || type === 15 || type === 17 || type === 19 || type === 21
                        return isBoolean ? 46 : 64
                    }
                    rowHeightProvider: function(row) {
                        return 26
                    }

                    DropArea {
                        anchors.fill: parent
                        keys: ["application/x-tasui-input-column"]
                        onDropped: function(event) { inputAuxSurfaces.addDraggedColumn(event) }
                    }

                    delegate: Rectangle {
                        required property int row
                        required property int column
                        required property int value

                        readonly property bool selected: row >= root.selectionFirst && row <= root.selectionLast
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

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton

                            function selectCell(mouse) {
                                root.selectFrame(row, (mouse.modifiers & Qt.ShiftModifier) !== 0)
                                root.selectColumn(column)
                            }

                            onClicked: function(mouse) {
                                if (mouse.button !== Qt.LeftButton)
                                    return
                                if (plusColumn) {
                                    addColumnMenu.popup()
                                    return
                                }
                                selectCell(mouse)
                            }
                            onPressed: function(mouse) {
                                if (mouse.button !== Qt.RightButton || column < 2 || plusColumn)
                                    return
                                selectCell(mouse)
                                columnMenu.popup()
                            }
                            onDoubleClicked: {
                                if (column < 2 || plusColumn)
                                    return
                                if (isBoolean) {
                                    backend.inputModel.setData(
                                        backend.inputModel.index(row, column), value ? 0 : 1)
                                    return
                                }
                                root.editFrame = row
                                root.editColumn = column
                                analogValue.value = value
                                analogValueDialog.open()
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
                                text: qsTr("Markers")
                            }
                        }
                        Label { text: qsTr("Frame") }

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
                                onClicked: root.scrollMarker(modelData.frame)
                                onDoubleClicked: root.seekToFrame(modelData.frame)
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: {
                                        root.scrollMarker(modelData.frame)
                                        markerMenu.popup()
                                    }
                                }
                            }
                        }
                    }
                }

                Connections {
                    target: backend
                    function onStateChanged() {
                        if (!root.skipSettingsUserSet)
                            root.skipSettings = root.state.skipSettings === true
                        const frame = root.state.frame ?? -1
                        if (frame !== root.lastObservedFrame) {
                            root.lastObservedFrame = frame
                            if (!root.disableAutoScroll && frame >= 0)
                                table.positionViewAtRow(frame, TableView.Contain)
                        }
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
                              ? qsTr("No frame selected")
                              : qsTr("1 frame selected")
                    }
                    Item { Layout.fillWidth: true }
                }

                Menu {
                    Material.roundedScale: Material.NotRounded
                    id: addColumnMenu
                    MenuItem {
                        text: qsTr("Add boolean input column")
                        onTriggered: {
                            backend.requestAvailableInputs()
                            addColumnDialog.open()
                        }
                    }
                    MenuItem {
                        text: qsTr("Add analog input column")
                        onTriggered: root.openSurface("analog-inputs")
                    }
                }

                Menu {
                    Material.roundedScale: Material.NotRounded
                    id: markerMenu
                    MenuItem { text: qsTr("Seek To"); enabled: root.activeGame; onTriggered: root.seekToFrame(root.selectedFrame) }
                    MenuItem { text: qsTr("Scroll To"); onTriggered: root.scrollMarker(root.selectedFrame) }
                    MenuItem { text: qsTr("Edit marker"); onTriggered: root.openMarker(root.selectedFrame) }
                    MenuItem { text: qsTr("Remove"); onTriggered: backend.removeMarker(root.selectedFrame) }
                }

                Menu {
                    Material.roundedScale: Material.NotRounded
                    id: columnMenu
                    MenuItem {
                        text: qsTr("Rename label")
                        enabled: root.connected && root.selectedColumn >= 2
                        onTriggered: {
                            columnEdit.factor = false
                            columnValue.text = backend.inputModel.columnName(root.selectedColumn)
                            columnEdit.open()
                        }
                    }
                    MenuItem { text: qsTr("Clear input column"); enabled: root.connected; onTriggered: backend.editColumn("clear", root.selectedColumn, {}) }
                    MenuItem { text: qsTr("Remove input column"); enabled: root.connected; onTriggered: backend.editColumn("remove", root.selectedColumn, {}) }
                    MenuItem {
                        text: qsTr("Multiple values by factor")
                        enabled: root.connected && [1,2,3,4,6,7,8,9,11,12,13,14,16,18,20,22,23,24].includes(backend.inputModel.columnType(root.selectedColumn))
                        onTriggered: {
                            columnEdit.factor = true
                            columnValue.text = "1"
                            columnEdit.open()
                        }
                    }
                    MenuSeparator { }
                    MenuItem {
                        text: qsTr("Lock input column")
                        checkable: true
                        checked: root.selLocked
                        enabled: root.selectedColumn >= 2
                        onTriggered: {
                            root.selLocked = checked
                            backend.setInputFlag(root.selectedColumn, "locked", checked)
                        }
                    }
                    MenuItem {
                        text: qsTr("Auto-hold")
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
                        text: qsTr("Auto-fire")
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

        /* Game and controls share a resizable right pane. */
        SplitView {
            orientation: Qt.Vertical
            SplitView.fillWidth: true
            SplitView.minimumWidth: root.stackedPanes ? 0 : Math.min(480, root.width * 0.57)
            SplitView.fillHeight: true
            handle: Rectangle {
                implicitHeight: 6
                border.width: 0
                color: hover2.hovered ? theme.accent : (backend.previewPaired ? theme.background : "transparent")
                HoverHandler { id: hover2 }
            }

            Rectangle {
                id: gamePreviewAnchor
                objectName: "gamePreviewAnchor"
                SplitView.preferredHeight: Math.min(parent.height * (root.stackedPanes ? 0.55 : 0.62),
                    Math.max(SplitView.minimumHeight, parent.height - sessionContent.implicitHeight - 6))
                SplitView.minimumHeight: Math.min(220, parent.height * 0.40)
                color: backend.previewPaired ? "transparent" : "#000000"
                border.width: 0
                clip: true

                // SplitView can move the anchor's ancestors without changing its local position.
                readonly property rect windowRect: {
                    if (!visible || !root.visible)
                        return Qt.rect(0, 0, 0, 0)

                    let x = 0
                    let y = 0
                    for (let item = gamePreviewAnchor; item; item = item.parent) {
                        x += item.x
                        y += item.y
                    }
                    const left = Math.round(x)
                    const top = Math.round(y)
                    return Qt.rect(left, top, Math.round(x + width) - left, Math.round(y + height) - top)
                }
                readonly property bool controlsActive: Overlay.overlay?.visible ?? false
                function updatePlacement() {
                    backend.setPreviewRect(windowRect, controlsActive)
                }
                onWindowRectChanged: updatePlacement()
                onControlsActiveChanged: updatePlacement()
                Component.onCompleted: updatePlacement()

                Label {
                    anchors.centerIn: parent
                    width: Math.max(0, parent.width - 24)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: "#f7768e"
                    visible: !backend.previewPaired && backend.previewError.length > 0
                    text: backend.previewError
                }
            }

            Rectangle {
                SplitView.minimumHeight: Math.min(320, parent.height * 0.45)
                color: theme.background
                border.width: 0

                ScrollView {
                    id: sessionControls
                    objectName: "sessionControls"
                    anchors.fill: parent
                    clip: true
                    contentWidth: availableWidth
                    contentHeight: sessionContent.implicitHeight

                    ColumnLayout {
                        id: sessionContent
                        width: sessionControls.availableWidth
                        spacing: 8

                        Flow {
                            objectName: "sessionToolbar"
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            SquareButton {
                                text: {
                                    if (backend.stopUnconfirmed)
                                        return qsTr("Game exit unconfirmed")
                                    if (backend.stopTimedOut && root.state.status === 3)
                                        return qsTr("Force stop game")
                                    if (backend.gameStopping)
                                        return backend.stopTimedOut
                                            ? qsTr("Waiting for game to exit…") : qsTr("Stopping…")
                                    if (backend.sessionStarting || (backend.sessionRunning && !backend.connected))
                                        return qsTr("Connecting…")
                                    if (!backend.sessionRunning || root.state.status === 0)
                                        return qsTr("Start")
                                    if (root.state.status === 1)
                                        return qsTr("Starting…")
                                    return qsTr("Stop")
                                }
                                enabled: backend.gameStopping
                                         ? backend.stopTimedOut && backend.connected && root.state.status === 3
                                         : !backend.sessionStarting && (!backend.sessionRunning
                                             || (backend.connected && (root.state.status === 0 || root.state.status === 2)))
                                highlighted: !backend.gameStopping && (!backend.sessionRunning || root.state.status === 0)
                                onClicked: {
                                    if (backend.stopTimedOut)
                                        forceStopDialog.open()
                                    else if (!backend.sessionRunning || root.state.status === 0)
                                        root.startSession("")
                                    else
                                        backend.stopGame()
                                }
                            }
                            SquareCheckBox {
                                text: qsTr("Pause")
                                checked: root.state.paused === true
                                enabled: root.activeGame
                                onToggled: backend.pause(checked)
                            }
                            SquareCheckBox {
                                text: qsTr("Fast-forward")
                                checked: root.state.fastforward === true
                                enabled: root.activeGame
                                onToggled: backend.setFastForward(checked)
                            }
                            SquareButton {
                                text: qsTr("Frame Advance")
                                enabled: root.activeGame
                                onClicked: backend.frameAdvance()
                            }
                            SquareComboBox {
                                objectName: "sessionSpeed"
                                model: [qsTr("100% (normal speed)"), qsTr("50%"), qsTr("25%"), qsTr("12%")]
                                enabled: root.activeGame
                                onActivated: backend.setSpeed([1, 2, 4, 8][index])
                            }
                            SquareButton {
                                text: root.activeGame ? qsTr("Attach with GDB") : qsTr("Launch with GDB")
                                enabled: root.canConfigureGame || (root.activeGame && root.state.debuggerAttached !== true)
                                onClicked: launchMenu.open()
                                Menu {
                                    Material.roundedScale: Material.NotRounded
                                    id: launchMenu
                                    MenuItem { text: root.activeGame ? qsTr("Attach with GDB") : qsTr("Launch with GDB"); onTriggered: root.runDebugger("gdb") }
                                    MenuItem { text: root.activeGame ? qsTr("Attach with LLDB") : qsTr("Launch with LLDB"); onTriggered: root.runDebugger("lldb") }
                                    MenuItem { text: root.activeGame ? qsTr("Attach with strace") : qsTr("Launch with strace"); onTriggered: root.runDebugger("strace") }
                                }
                            }
                            SquareButton {
                                text: qsTr("Save Movie")
                                enabled: root.hasMovie
                                onClicked: backend.saveMovie()
                            }
                            SquareButton {
                                text: qsTr("Export Movie...")
                                enabled: root.hasMovie
                                onClicked: exportDialog.open()
                            }
                            SquareButton {
                                text: qsTr("Screenshot...")
                                enabled: root.activeGame
                                onClicked: backend.takeScreenshot()
                            }
                            SquareButton {
                                text: backend.state.encodeRunning === true ? qsTr("Stop encode") : qsTr("Start encode")
                                enabled: root.activeGame
                                onClicked: backend.toggleEncode()
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: 10
                            Layout.rightMargin: 10
                            visible: backend.alertText.length > 0
                            implicitHeight: alertRow.implicitHeight + 20
                            color: Qt.alpha("#f7768e", 0.14)
                            border.width: 0

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: 3
                                color: "#f7768e"
                            }
                            RowLayout {
                                id: alertRow
                                anchors.fill: parent
                                anchors.margins: 10
                                anchors.leftMargin: 16
                                spacing: 12
                                Label {
                                    text: qsTr("Error")
                                    font.weight: Font.DemiBold
                                    color: "#f7768e"
                                }
                                Label {
                                    Layout.fillWidth: true
                                    color: theme.foreground
                                    text: backend.alertText
                                    wrapMode: Text.Wrap
                                }
                                SquareButton {
                                    text: qsTr("Close")
                                    onClicked: backend.clearAlert()
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: 10
                            Layout.rightMargin: 10
                            visible: backend.error.length > 0
                            implicitHeight: errorRow.implicitHeight + 20
                            color: Qt.alpha("#f7768e", 0.14)
                            border.width: 0

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: 3
                                color: "#f7768e"
                            }
                            RowLayout {
                                id: errorRow
                                anchors.fill: parent
                                anchors.margins: 10
                                anchors.leftMargin: 16
                                spacing: 12
                                Label {
                                    text: qsTr("Error")
                                    font.weight: Font.DemiBold
                                    color: "#f7768e"
                                }
                                Label {
                                    Layout.fillWidth: true
                                    color: theme.foreground
                                    text: backend.error
                                    wrapMode: Text.Wrap
                                }
                            }
                        }

                        GridLayout {
                            id: sessionForms
                            objectName: "sessionForms"
                            Layout.fillWidth: true
                            Layout.leftMargin: 10
                            Layout.rightMargin: 10
                            Layout.bottomMargin: 12
                            columns: width >= 1000 ? 3 : (width >= 680 ? 2 : 1)
                            columnSpacing: 16
                            rowSpacing: 12

                            ColumnLayout {
                                objectName: "gameForm"
                                Layout.fillWidth: true
                                Layout.preferredWidth: 330
                                Layout.alignment: Qt.AlignTop
                                spacing: 8

                                SectionLabel { text: qsTr("Game execution") }

                                Label {
                                    text: qsTr("Game executable")
                                    color: theme.muted
                                    font.pixelSize: theme.fontSizeCaption
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SquareTextField {
                                        Layout.fillWidth: true
                                        text: root.gamePath
                                        onTextEdited: root.gamePath = text
                                        enabled: root.canConfigureGame
                                        onEditingFinished: root.selectGame(text)
                                    }
                                    SquareButton { text: qsTr("Browse..."); enabled: root.canConfigureGame; onClicked: backend.browseGame() }
                                }

                                Label {
                                    text: qsTr("Command-line options")
                                    color: theme.muted
                                    font.pixelSize: theme.fontSizeCaption
                                }
                                SquareTextField {
                                    Layout.fillWidth: true
                                    text: root.gameArgs
                                    enabled: root.canConfigureGame
                                    onTextEdited: { root.argumentsEdited = true; root.gameArgs = text }
                                    onEditingFinished: backend.saveGameArguments(root.gameArgs)
                                }
                                Label {
                                    Layout.fillWidth: true
                                    visible: root.state.forceSoftwareRendering !== true
                                    text: qsTr("Savestates will likely not work unless you check [Video > Force software rendering]")
                                    wrapMode: Text.WordWrap
                                    color: theme.muted
                                    font.pixelSize: theme.fontSizeCaption
                                }
                                Label {
                                    Layout.fillWidth: true
                                    visible: root.state.muteAudio !== true
                                    text: qsTr("Savestates will likely not work unless you check [Sound > Mute]")
                                    wrapMode: Text.WordWrap
                                    color: theme.muted
                                    font.pixelSize: theme.fontSizeCaption
                                }
                            }

                            ColumnLayout {
                                objectName: "movieForm"
                                Layout.fillWidth: true
                                Layout.preferredWidth: 330
                                Layout.alignment: Qt.AlignTop
                                spacing: 8

                                SectionLabel { text: qsTr("Movie recording") }

                                Label {
                                    text: qsTr("Movie file:")
                                    color: theme.muted
                                    font.pixelSize: theme.fontSizeCaption
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SquareTextField {
                                        Layout.fillWidth: true
                                        text: root.moviePath
                                        onTextEdited: root.moviePath = text
                                        enabled: root.canConfigureGame
                                        onEditingFinished: backend.rememberPath("movie", text)
                                    }
                                    SquareButton { text: qsTr("Browse..."); enabled: root.canConfigureGame; onClicked: backend.browseMovie() }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SquareCheckBox {
                                        text: qsTr("Movie recording")
                                        checked: root.activeGame ? root.state.recording !== 0 : root.recordingEnabled
                                        enabled: root.canConfigureGame
                                        onToggled: root.recordingEnabled = checked
                                    }
                                    Label { text: qsTr("Movie status"); height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareRadioButton {
                                        text: qsTr("Recording")
                                        checked: root.activeGame ? root.state.recording === 1 : root.recording
                                        enabled: root.activeGame ? root.hasMovie : root.recordingEnabled && root.canConfigureGame
                                        onToggled: if (checked) {
                                            if (root.activeGame) backend.setRecording(true)
                                            else root.recording = true
                                        }
                                    }
                                    SquareRadioButton {
                                        text: qsTr("Playback")
                                        checked: root.activeGame ? root.state.recording === 2 : !root.recording
                                        enabled: root.activeGame ? root.hasMovie : root.recordingEnabled && root.canConfigureGame
                                        onToggled: if (checked) {
                                            if (root.activeGame) backend.setRecording(false)
                                            else root.recording = false
                                        }
                                    }
                                }

                                Label {
                                    text: qsTr("Authors:")
                                    color: theme.muted
                                    font.pixelSize: theme.fontSizeCaption
                                }
                                SquareTextField {
                                    Layout.fillWidth: true
                                    text: root.author
                                    onTextEdited: root.author = text
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 16
                                    Label { text: qsTr("Movie frame count: ") + (root.state.movieFrames ?? 0) }
                                    Label { text: qsTr("Movie length: ") + root.movieLength() }
                                    Label { text: qsTr("Rerecord count: ") + (root.state.rerecords ?? 0) }
                                }
                            }

                            ColumnLayout {
                                objectName: "generalForm"
                                Layout.fillWidth: true
                                Layout.preferredWidth: 330
                                Layout.alignment: Qt.AlignTop
                                spacing: 8

                                SectionLabel { text: qsTr("General options") }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Label { text: qsTr("Frames per second:"); height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 1
                                        to: 1000000
                                        editable: true
                                        enabled: root.canConfigureGame && (!root.recordingEnabled || root.recording)
                                        value: root.fpsNum
                                        onValueModified: { root.fpsNum = value; root.submitInitialOptions() }
                                    }
                                    Label { text: qsTr("/"); height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 1
                                        to: 1000000
                                        editable: true
                                        enabled: root.canConfigureGame && (!root.recordingEnabled || root.recording)
                                        value: root.fpsDen
                                        onValueModified: { root.fpsDen = value; root.submitInitialOptions() }
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Label { text: qsTr("Elapsed time:"); height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 0
                                        to: 2147483647
                                        editable: true
                                        enabled: root.canConfigureGame
                                        value: root.elapsedSec
                                        onValueModified: { root.elapsedSec = value; root.submitInitialOptions() }
                                    }
                                    Label { text: qsTr("sec"); height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 0
                                        to: 999999999
                                        editable: true
                                        enabled: root.canConfigureGame
                                        value: root.elapsedNsec
                                        onValueModified: { root.elapsedNsec = value; root.submitInitialOptions() }
                                    }
                                    Label { text: qsTr("nsec"); height: 36; verticalAlignment: Text.AlignVCenter }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Label { text: qsTr("System time:"); height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 0
                                        to: 2147483647
                                        editable: true
                                        enabled: root.canConfigureGame || root.activeGame
                                        value: root.realSec
                                        onValueModified: { root.realSec = value; root.submitInitialOptions() }
                                    }
                                    Label { text: qsTr("sec"); height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareSpinBox {
                                        from: 0
                                        to: 999999999
                                        editable: true
                                        enabled: root.canConfigureGame || root.activeGame
                                        value: root.realNsec
                                        onValueModified: { root.realNsec = value; root.submitInitialOptions() }
                                    }
                                    Label { text: qsTr("nsec"); height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareButton {
                                        text: qsTr("Set")
                                        enabled: root.activeGame
                                        onClicked: backend.setRealtime(root.realSec, root.realNsec)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: forceStopDialog
        title: qsTr("Force stop game")
        modal: true
        width: Math.min(520, root.width - 24)
        anchors.centerIn: Overlay.overlay
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                text: qsTr("The game has not exited. Force it to stop?")
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                SquareButton { text: qsTr("Cancel"); onClicked: forceStopDialog.close() }
                SquareButton {
                    text: qsTr("Force stop game")
                    enabled: backend.stopTimedOut && backend.connected && root.state.status === 3
                    onClicked: {
                        backend.forceStopGame()
                        forceStopDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: insertFramesDialog
        title: qsTr("Insert # frames")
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
                SquareButton { text: qsTr("Cancel"); onClicked: insertFramesDialog.close() }
                SquareButton {
                    text: qsTr("OK")
                    onClicked: {
                        root.editFrames("insert", insertFrameCount.value)
                        insertFramesDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: pauseMovieDialog
        title: qsTr("Pause Movie")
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
                from: -9999999
                to: 9999999
                editable: true
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                SquareButton { text: qsTr("Cancel"); onClicked: pauseMovieDialog.close() }
                SquareButton {
                    text: qsTr("OK")
                    onClicked: {
                        backend.setPauseAtFrame(pauseFrameValue.value)
                        pauseMovieDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: analogValueDialog
        title: qsTr("Edit analog input")
        modal: true
        width: 360
        height: 160
        anchors.centerIn: Overlay.overlay

        ColumnLayout {
            anchors.fill: parent
            spacing: 8
            SquareSpinBox {
                id: analogValue
                Layout.fillWidth: true
                from: -2147483647
                to: 2147483647
                editable: true
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                SquareButton { text: qsTr("Cancel"); onClicked: analogValueDialog.close() }
                SquareButton {
                    text: qsTr("OK")
                    onClicked: {
                        backend.inputModel.setData(
                            backend.inputModel.index(root.editFrame, root.editColumn),
                            analogValue.value)
                        analogValueDialog.close()
                    }
                }
            }
        }
    }

    SettingsSurfaces {
        id: settingsSurfaces
        anchors.fill: parent
        backend: root.sessionBackend
    }
    InputAuxSurfaces {
        id: inputAuxSurfaces
        anchors.fill: parent
        backend: root.sessionBackend
    }
    ControllerSurfaces {
        id: controllerSurfaces
        anchors.fill: parent
        backend: root.sessionBackend
    }
    ToolSurfaces {
        id: toolSurfaces
        anchors.fill: parent
        backend: root.sessionBackend
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: markerDialog
        property int targetFrame: -1
        property bool editing: false
        title: editing ? qsTr("Edit marker") : qsTr("Add marker")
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
                SquareButton { text: qsTr("Cancel"); onClicked: markerDialog.close() }
                SquareButton {
                    text: qsTr("OK")
                    onClicked: {
                        backend.addMarker(markerDialog.targetFrame, markerInput.text)
                        markerDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: addColumnDialog
        title: qsTr("Add boolean input column")
        modal: true
        width: Math.min(520, Overlay.overlay.width - 24)
        height: Math.min(560, Overlay.overlay.height - 24)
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
                    const matchesKind = isBoolean
                    const query = columnFilter.text.toLowerCase()
                    const matchesText = !query || backend.inputDisplayName(item).toLowerCase().includes(query)
                        || item.description.toLowerCase().includes(query)
                    return matchesKind && matchesText
                })
                delegate: ItemDelegate {
                    required property var modelData
                    width: ListView.view.width
                    implicitHeight: theme.controlHeight
                    font.pixelSize: theme.fontSizeBody
                    text: backend.inputDisplayName(modelData)
                    onClicked: {
                        backend.addColumn(modelData.type, modelData.which, modelData.description, function(result, error) {
                            if (!error) addColumnDialog.close()
                        })
                    }
                }
            }
        }
    }

    FileDialog {
        id: exportDialog
        title: qsTr("Export Movie...")
        fileMode: FileDialog.SaveFile
        nameFilters: ["libTAS movie files (*.ltm)"]
        onAccepted: backend.exportMovie(backend.localFilePath(selectedFile))
    }

    FileDialog {
        id: openMovieDialog
        title: qsTr("Open Movie...")
        fileMode: FileDialog.OpenFile
        nameFilters: ["libTAS movie files (*.ltm)"]
        onAccepted: {
            backend.ensureConfiguration(root.gamePath)
            backend.openMovie(backend.localFilePath(selectedFile))
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: movieOverwrite
        property string path
        title: qsTr("Movie overwrite")
        modal: true
        width: Math.min(520, root.width - 24)
        anchors.centerIn: Overlay.overlay
        onClosed: backend.confirmMovieOverwrite(false)
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                text: qsTr("The movie file %1 does exist. Do you want to overwrite it?").arg(movieOverwrite.path)
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                SquareButton { text: qsTr("Cancel"); onClicked: movieOverwrite.close() }
                SquareButton {
                    text: qsTr("OK")
                    onClicked: {
                        backend.confirmMovieOverwrite(true)
                        movieOverwrite.close()
                    }
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: columnEdit
        property bool factor: false
        title: factor ? qsTr("Multiply values by a factor") : qsTr("Rename label")
        modal: true
        width: Math.min(400, root.width - 24)
        anchors.centerIn: Overlay.overlay
        contentItem: ColumnLayout {
            Label { visible: columnEdit.factor; text: qsTr("Factor: ") }
            SquareTextField {
                id: columnValue
                Layout.fillWidth: true
                validator: columnEdit.factor ? factorValidator : null
                DoubleValidator { id: factorValidator; bottom: 0; top: 100; decimals: 4 }
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                SquareButton { text: qsTr("Cancel"); onClicked: columnEdit.close() }
                SquareButton {
                    text: qsTr("OK")
                    enabled: columnValue.text.trim().length > 0 && columnValue.acceptableInput
                    onClicked: {
                        if (columnEdit.factor)
                            backend.editColumn("factor", root.selectedColumn, {factor: Number.fromLocaleString(Qt.locale(), columnValue.text)})
                        else
                            backend.editColumn("rename", root.selectedColumn, {label: columnValue.text})
                        columnEdit.close()
                    }
                }
            }
        }
    }
}
