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
    // The compositor assigns the window bounds; scale only the content inside them.
    readonly property real uiScale: Math.min(width / 1920, height / 1080)
    readonly property real layoutWidth: width / uiScale
    readonly property real layoutHeight: height / uiScale
    property real previewAspect: 16 / 9
    readonly property real previewWidthLimit: 2 * layoutWidth / 3
    readonly property real previewHeightLimit: 2 * layoutHeight / 3
    readonly property real defaultPreviewWidth: Math.min(previewWidthLimit, previewHeightLimit * previewAspect)

    Overlay.overlay.transform: Scale { xScale: root.uiScale; yScale: root.uiScale }
    // Qt also writes the overlay size during window relayout. Restore its design-space bounds afterward.
    function sizeOverlay() {
        const overlay = Overlay.overlay
        if (overlay) {
            overlay.width = layoutWidth
            overlay.height = layoutHeight
        }
    }
    Component.onCompleted: Qt.callLater(sizeOverlay)
    onLayoutWidthChanged: Qt.callLater(sizeOverlay)
    onLayoutHeightChanged: Qt.callLater(sizeOverlay)
    Connections {
        target: root.Overlay.overlay
        function onWidthChanged() {
            if (target.width !== root.layoutWidth)
                Qt.callLater(root.sizeOverlay)
        }
        function onHeightChanged() {
            if (target.height !== root.layoutHeight)
                Qt.callLater(root.sizeOverlay)
        }
    }
    title: qsTr("libTAS modified")
    color: backend.previewPaired ? "transparent" : Material.background
    font.pixelSize: theme.fontSizeBody
    readonly property string noticeText: [backend.alertText, backend.error]
        .filter((text, index, messages) => text && messages.indexOf(text) === index).join("\n\n")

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
    property bool recording: backend.initialMovie === ""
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
    property var selectedRanges: []
    readonly property int selectionFirst: selectedRanges.length ? selectedRanges[0].first : -1
    readonly property int selectedCount: selectedRanges.reduce((sum, range) => sum + range.count, 0)
    property int selectedColumn: -1
    property int editFrame: -1
    property int editColumn: -1
    property bool selLocked: false
    property bool selAutohold: false
    property bool selAutofire: false
    property string lastScreenshot: ""
    property bool markersPanelVisible: false
    property bool disableAutoScroll: false
    readonly property int playheadFrame: root.activeGame ? (root.state.frame ?? -1) : -1
    onPlayheadFrameChanged: Qt.callLater(table.followPlayhead)
    onDisableAutoScrollChanged: {
        if (!disableAutoScroll) {
            table.following = true
            Qt.callLater(table.followPlayhead)
        }
    }
    property string launchProfile: ""
    property bool argumentsEdited: false
    property bool mappingRequested: false

    readonly property var sessionBackend: backend
    readonly property var state: backend.state
    readonly property bool connected: backend.connected
    readonly property bool activeGame: root.state.statusName === "active"
    readonly property bool canConfigureGame: !backend.sessionStarting && (!backend.sessionRunning || root.state.statusName === "inactive")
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
            if (!root.connected || (root.state.statusName === "inactive" && root.state.gamePath !== root.gamePath)) {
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

    function selectFrame(frame, extend, toggle) {
        if (frame < 0) {
            selectedRanges = []
        } else if (extend && selectionAnchor >= 0) {
            selectedRanges = [{first: Math.min(selectionAnchor, frame), count: Math.abs(frame - selectionAnchor) + 1}]
        } else if (toggle) {
            const ranges = []
            let found = false
            for (const range of selectedRanges) {
                const end = range.first + range.count
                if (frame < range.first || frame >= end) {
                    ranges.push(range)
                    continue
                }
                found = true
                if (frame > range.first)
                    ranges.push({first: range.first, count: frame - range.first})
                if (frame + 1 < end)
                    ranges.push({first: frame + 1, count: end - frame - 1})
            }
            if (!found)
                ranges.push({first: frame, count: 1})
            ranges.sort((a, b) => a.first - b.first)
            const merged = []
            for (const range of ranges) {
                const previous = merged[merged.length - 1]
                if (previous && previous.first + previous.count === range.first)
                    previous.count += range.count
                else
                    merged.push({first: range.first, count: range.count})
            }
            selectedRanges = merged
        } else {
            selectedRanges = [{first: frame, count: 1}]
        }
        if (!extend || selectionAnchor < 0)
            selectionAnchor = frame
        selectedFrame = frameIsSelected(frame) ? frame : selectionFirst
    }

    function frameIsSelected(frame) {
        return selectedRanges.some(range => frame >= range.first && frame < range.first + range.count)
    }

    function selectColumn(column) {
        selectedColumn = column
        selLocked = backend.inputModel.columnFlag(column, "locked")
        selAutohold = backend.inputModel.columnFlag(column, "autohold")
        selAutofire = backend.inputModel.columnFlag(column, "autofire")
    }

    function editFrames(operation, count, clip) {
        if (selectionFirst < 0)
            return
        const ranges = count === undefined ? selectedRanges : []
        backend.editFrames(operation, selectionFirst, count ?? selectedRanges[0].count, clip ?? "",
                           function(result, error) {
            if (!error && operation === "paste")
                root.selectFrame(-1, false)
        }, ranges)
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
        if (root.state.statusName !== "inactive" || root.launchProfile !== root.gamePath)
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
        enabled: root.activeGame && !table.activeFocus && !addKeyDialog.visible && !runToFrameDialog.visible
        onActivated: backend.pause(!root.state.paused)
    }
    Shortcut {
        sequence: "."
        enabled: root.activeGame && !table.activeFocus && !addKeyDialog.visible && !runToFrameDialog.visible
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
            if (root.state.movieLoaded && root.state.recordingName === "playback")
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

    footer: Item {
        implicitHeight: statusBar.implicitHeight * root.uiScale
        MainStatusBar {
            id: statusBar
            objectName: "mainStatusBar"
            width: root.layoutWidth
            scale: root.uiScale
            transformOrigin: Item.TopLeft
            sessionState: root.state
            hktasStatus: backend.hktasStatus
            screenshotPath: root.lastScreenshot
            hasNotices: root.noticeText.length > 0
            onNoticesRequested: noticesDialog.open()
        }
    }

    Item {
        id: workspace
        width: root.layoutWidth
        height: parent.height / root.uiScale
        scale: root.uiScale
        transformOrigin: Item.TopLeft
    }

    component EditorMenuBar: MenuBar {
        font.pixelSize: theme.fontSizeBody
        background: Rectangle { color: theme.background }
        delegate: MenuBarItem {
            id: editorBarItem
            implicitHeight: theme.controlHeight
            horizontalPadding: 10
            font.pixelSize: theme.fontSizeBody
            background: Rectangle {
                color: editorBarItem.highlighted ? Qt.alpha(theme.accent, 0.18) : "transparent"
            }
        }
    }

    component StateSlotMenu: Menu {
        id: slotMenu
        required property var selectSlot
        Material.roundedScale: Material.NotRounded
        font.pixelSize: theme.fontSizeBody

        Instantiator {
            model: 10
            delegate: MenuItem {
                required property int index
                readonly property int slot: index + 1
                readonly property int frame: backend.inputModel.savestateFrames[index] ?? -1
                text: frame < 0 ? qsTr("Slot %1").arg(slot)
                                : qsTr("Slot %1 (%2)").arg(slot).arg(frame)
                onTriggered: slotMenu.selectSlot(slot)
            }
            onObjectAdded: (index, item) => slotMenu.insertItem(index, item)
            onObjectRemoved: (index, item) => slotMenu.removeItem(item)
        }
    }

    SplitView {
        parent: workspace
        anchors.fill: parent

        handle: Rectangle {
            implicitWidth: 6
            implicitHeight: 6
            border.width: 0
            color: hover.hovered ? theme.accent : (backend.previewPaired ? theme.background : "transparent")
            HoverHandler { id: hover }
        }

        /* 输入区：整列 */
        Rectangle {
            SplitView.preferredWidth: Math.max(SplitView.minimumWidth, root.layoutWidth - root.defaultPreviewWidth - 6)
            SplitView.minimumWidth: 300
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

                Flow {
                    Layout.fillWidth: true
                    EditorMenuBar {
                        objectName: "editorMenuBar"

                        Menu {
                            Material.roundedScale: Material.NotRounded
                            title: qsTr("Inputs")
                            font.pixelSize: theme.fontSizeBody
                            MenuItem {
                                text: qsTr("Add boolean input column")
                                enabled: root.hasMovie
                                onTriggered: addKeyDialog.open()
                            }
                            MenuItem {
                                text: qsTr("Add analog input column")
                                onTriggered: root.openSurface("analog-inputs")
                            }
                        }

                        Menu {
                            id: frameMenu
                            background: Rectangle {
                                implicitWidth: 240
                                color: theme.surface
                            }
                            Material.roundedScale: Material.NotRounded
                            title: qsTr("Frames")
                            objectName: "frameMenu"
                            font.pixelSize: theme.fontSizeBody

                            MenuItem {
                                action: Action {
                                    text: qsTr("Edit frame events")
                                    enabled: root.connected && root.selectedCount === 1 && root.selectedFrame >= (root.state.frame ?? 0)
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
                                    onTriggered: {
                                        truncateMovieDialog.frame = root.selectionFirst
                                        truncateMovieDialog.open()
                                    }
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
                                            && backend.inputClipboardAvailable
                                    onTriggered: root.editFrames("paste")
                                }
                            }
                            MenuItem {
                                action: Action {
                                    text: qsTr("Paste Insert")
                                    shortcut: "Ctrl+Shift+V"
                                    enabled: root.connected && root.selectedFrame >= 0
                                            && backend.inputClipboardAvailable
                                    onTriggered: root.editFrames("pasteInsert")
                                }
                            }
                            MenuItem {
                                text: qsTr("Input clipboard archive")
                                onTriggered: inputClipboardDialog.open()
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
                            objectName: "panelsMenu"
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
                            Menu {
                                id: previewAspectMenu
                                objectName: "previewAspectMenu"
                                title: qsTr("Preview aspect ratio")

                                MenuItem {
                                    text: "16:9"
                                    checkable: true
                                    checked: root.previewAspect === 16 / 9
                                    onTriggered: root.previewAspect = 16 / 9
                                }
                                MenuItem {
                                    text: "16:10"
                                    checkable: true
                                    checked: root.previewAspect === 16 / 10
                                    onTriggered: root.previewAspect = 16 / 10
                                }
                                MenuItem {
                                    text: "4:3"
                                    checkable: true
                                    checked: root.previewAspect === 4 / 3
                                    onTriggered: root.previewAspect = 4 / 3
                                }
                            }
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

                    SquareButton {
                        objectName: "runToFrameButton"
                        text: qsTr("Run")
                        enabled: root.activeGame && root.hasMovie
                        onClicked: {
                            runFrameInput.text = String(root.selectedFrame >= 0 ? root.selectedFrame
                                                                             : root.playheadFrame)
                            runToFrameDialog.open()
                        }
                    }

                    EditorMenuBar {
                        objectName: "editorStateMenuBar"
                        enabled: root.activeGame
                        StateSlotMenu {
                            title: qsTr("Save State")
                            selectSlot: slot => backend.saveState(slot)
                        }
                        StateSlotMenu {
                            title: qsTr("Load State")
                            selectSlot: slot => backend.loadState(slot)
                        }
                        StateSlotMenu {
                            title: qsTr("Load Branch")
                            selectSlot: slot => backend.loadBranch(slot)
                        }
                    }
                }

                Connections {
                    target: backend.inputModel
                    function onModelReset() {
                        table.resetContentWidths()
                        table.strokeColumn = -1
                        Qt.callLater(table.followPlayhead)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                    GridLayout {
                        id: inputGrid
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        columnSpacing: 0
                        rowSpacing: 0

                        HorizontalHeaderView {
                            id: header
                            objectName: "inputHeader"
                            Layout.row: 0
                            Layout.column: 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 26
                            syncView: table
                            contentWidth: table.contentWidth
                            clip: true
                            delegate: Label {
                                id: headerCell
                                required property int column
                                required property var display
                                textFormat: Text.PlainText
                                leftPadding: inputColumn ? 2 : 0
                                rightPadding: leftPadding
                                readonly property bool inputColumn: column >= 2 && column < backend.inputModel.plusColumn()
                                readonly property bool analog: inputColumn && !table.booleanColumn(column)
                                text: display ?? ""
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideNone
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
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: headerCell.inputColumn
                                    preventStealing: true
                                    property real startX
                                    onPressed: function(mouse) { startX = mouse.x }
                                    onReleased: function(mouse) {
                                        if (Math.abs(mouse.x - startX) < Qt.styleHints.startDragDistance)
                                            return
                                        const point = mapToItem(header.contentItem, mouse.x, height / 2)
                                        const to = header.cellAtPosition(point, true).x
                                        if (to !== headerCell.column && to >= 2 && to < backend.inputModel.plusColumn())
                                            backend.editColumn("move", headerCell.column, {to: to - 2})
                                    }
                                }
                                MouseArea {
                                    id: columnSize
                                    width: 6
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    enabled: headerCell.analog
                                    cursorShape: Qt.SplitHCursor
                                    preventStealing: true
                                    property real startX
                                    property real startWidth
                                    onPressed: function(mouse) {
                                        startX = mapToItem(header, mouse.x, mouse.y).x
                                        startWidth = headerCell.width
                                    }
                                    onPositionChanged: function(mouse) {
                                        if (!pressed)
                                            return
                                        const delta = mapToItem(header, mouse.x, mouse.y).x - startX
                                        const widths = Object.assign({}, table.columnWidths)
                                        widths[table.columnKey(headerCell.column)] = startWidth + delta
                                        table.columnWidths = widths
                                        table.updateColumnLayout()
                                    }
                                }
                            }
                        }

                TableView {
                    id: table
                    objectName: "inputTable"
                    Layout.row: 1
                    Layout.column: 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: backend.inputModel
                    clip: true
                    reuseItems: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.horizontal: ScrollBar {
                        id: inputHorizontalScrollBar
                        objectName: "inputHorizontalScrollBar"
                        parent: inputGrid
                        Layout.row: 2
                        Layout.column: 0
                        Layout.fillWidth: true
                        policy: size < 1 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    }
                    ScrollBar.vertical: ScrollBar {
                        objectName: "inputVerticalScrollBar"
                        parent: inputGrid
                        Layout.row: 1
                        Layout.column: 1
                        Layout.fillHeight: true
                        policy: size < 1 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                        onPressedChanged: if (pressed) table.following = false
                    }
                    Component.onCompleted: resetContentWidths()
                    property bool following: true
                    property bool seeking: false
                    onMovementStarted: following = false
                    property bool rightActionTaken: false
                    property var columnWidths: ({})
                    property var contentWidths: ({})
                    FontMetrics {
                        id: inputMetrics
                        font.family: root.font.family
                        font.pixelSize: theme.fontSizeBody
                    }
                    readonly property real frameWidth: Math.max(33.6,
                        Math.ceil(inputMetrics.advanceWidth("8".repeat(String(Math.max(0, rows - 1)).length)) + 4))
                    onFrameWidthChanged: Qt.callLater(updateColumnLayout)

                    function resetContentWidths() {
                        contentWidths = ({})
                        const last = backend.inputModel.plusColumn()
                        for (let column = 1; column <= last; ++column) {
                            const label = backend.inputModel.headerData(column, Qt.Horizontal, Qt.DisplayRole) ?? ""
                            fitColumn(column, inputMetrics.advanceWidth(label) + (column >= 2 && column < last ? 4 : 0))
                        }
                        Qt.callLater(updateColumnLayout)
                    }

                    function updateColumnLayout() {
                        let width = 0
                        const last = backend.inputModel.plusColumn()
                        for (let column = 0; column <= last; ++column)
                            width += columnWidthProvider(column)
                        contentWidth = width
                        forceLayout()
                    }

                    function fitColumn(column, width) {
                        if (column < 0 || width <= 0)
                            return
                        const key = column === 0 || column === 1 || column === backend.inputModel.plusColumn()
                            ? column : columnKey(column)
                        const measured = Math.ceil(width)
                        if (measured <= (contentWidths[key] ?? 0))
                            return
                        contentWidths[key] = measured
                        Qt.callLater(updateColumnLayout)
                    }

                    function columnKey(column) {
                        return backend.inputModel.columnType(column) + ":" + backend.inputModel.columnWhich(column)
                    }

                    function booleanColumn(column) {
                        const type = backend.inputModel.columnType(column)
                        return type === 0 || type === 5 || type === 10 || type === 15
                            || type === 17 || type === 19 || type === 21
                    }

                    Keys.onPressed: function(event) {
                        if (rows > 0 && (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0) {
                            let row = root.selectedFrame
                            if (event.key === Qt.Key_Home)
                                row = 0
                            else if (event.key === Qt.Key_End)
                                row = rows - 1
                            else if (event.key === Qt.Key_Up)
                                row = Math.max(0, row - 1)
                            else if (event.key === Qt.Key_Down)
                                row = Math.min(rows - 1, row + 1)
                            else if (event.key === Qt.Key_PageUp)
                                row = Math.max(0, row - Math.max(1, Math.floor(height / 26)))
                            else if (event.key === Qt.Key_PageDown)
                                row = Math.min(rows - 1, row + Math.max(1, Math.floor(height / 26)))
                            else
                                row = -1
                            if (row >= 0) {
                                root.selectFrame(row, (event.modifiers & Qt.ShiftModifier) !== 0)
                                following = false
                                positionViewAtRow(row, TableView.Contain)
                                event.accepted = true
                                return
                            }
                        }
                        if (!event.isAutoRepeat && root.activeGame)
                            event.accepted = backend.editorKey(event.key, 0, event.modifiers, event.text, true)
                    }
                    Keys.onReleased: function(event) {
                        if (!event.isAutoRepeat && root.activeGame)
                            backend.editorKey(event.key, 0, event.modifiers, event.text, false)
                    }
                    onRowsChanged: Qt.callLater(followPlayhead)
                    property int strokeColumn: -1
                    property int strokeFirst: -1
                    property int strokeLast: -1
                    property int strokeValue: 0
                    property int alternateFrom: -1

                    function beginStroke(row, column, value, alternate) {
                        strokeFirst = row
                        strokeLast = row
                        strokeValue = value
                        alternateFrom = alternate ? row : -1
                        strokeColumn = column
                    }

                    function extendStroke(point) {
                        const row = cellAtPosition(point, true).y
                        if (row >= 0) {
                            strokeFirst = Math.min(strokeFirst, row)
                            strokeLast = Math.max(strokeLast, row)
                        }
                    }

                    function finishStroke() {
                        if (strokeColumn >= 0)
                            backend.paintInput(strokeFirst, strokeLast, strokeColumn, strokeValue, alternateFrom)
                        strokeColumn = -1
                    }

                    function previewValue(row) {
                        return alternateFrom >= 0 && (row - alternateFrom) % 2 !== 0
                            ? 1 - strokeValue : strokeValue
                    }

                    function followPlayhead() {
                        const frame = root.playheadFrame
                        if (frame < 0) {
                            following = true
                            return
                        }
                        if (root.disableAutoScroll || moving || strokeColumn >= 0 || frame >= rows
                            || (root.state.seekFrame ?? 0) > 0 || root.state.loadingSavestate)
                            return
                        if (!following && frame >= topRow && frame <= bottomRow)
                            return
                        following = true
                        const lead = Math.floor(height / 26 / 4) + 1
                        positionViewAtRow(Math.max(0, frame - lead), TableView.AlignTop)
                    }

                    columnWidthProvider: function(column) {
                        if (column === 0 || column === backend.inputModel.plusColumn())
                            return Math.max(14.4, contentWidths[column] ?? 0)
                        if (column === 1)
                            return Math.max(frameWidth, contentWidths[column] ?? 0)
                        const key = columnKey(column)
                        return Math.max(booleanColumn(column) ? 27.6 : 38.4,
                                        columnWidths[key] ?? 0, contentWidths[key] ?? 0)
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
                        id: inputCellDelegate
                        TableView.onReused: cellText.measureWidth()
                        required property int row
                        required property int column
                        required property int value
                        required property bool recorded
                        required property var display
                        readonly property bool current: row === root.playheadFrame
                        readonly property bool past: recorded && row < root.playheadFrame
                        readonly property bool canRewind: past && (root.state.rootFrame ?? 0) > 0 && row >= root.state.rootFrame

                        readonly property bool selected: root.frameIsSelected(row)
                        readonly property bool plusColumn: column === backend.inputModel.plusColumn()
                        readonly property bool isBoolean: table.booleanColumn(column)
                        readonly property bool painting: column === table.strokeColumn
                            && row >= table.strokeFirst && row <= table.strokeLast
                        readonly property int shownValue: painting ? table.previewValue(row) : value
                        readonly property bool inputCell: column >= 2 && !plusColumn

                        color: current ? Qt.tint(selected ? theme.selection : theme.background, Qt.alpha(theme.accent, 0.45))
                                       : selected ? theme.selection
                                                  : past ? Qt.tint(theme.background, canRewind ? Qt.rgba(0.24, 0.72, 0.43, 0.22)
                                                                                               : Qt.rgba(0.72, 0.26, 0.24, 0.12))
                                                         : "transparent"
                        border.width: 0

                        Text {
                            id: cellText
                            anchors.centerIn: parent
                            function measureWidth() {
                                if (text.length)
                                    table.fitColumn(inputCellDelegate.column, implicitWidth + 4)
                            }
                            Component.onCompleted: measureWidth()
                            onImplicitWidthChanged: measureWidth()
                            text: plusColumn
                                  ? ""
                                  : (column === 0
                                     ? display
                                     : (column === 1 ? String(row)
                                                     : (!recorded && !painting ? "" : (isBoolean ? (shownValue ? "●" : "") : String(shownValue)))))
                            color: current ? theme.foreground
                                           : column < 2 ? Material.hintTextColor : Material.foreground
                            font.pixelSize: theme.fontSizeBody
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            preventStealing: table.strokeColumn >= 0 || analogDrag
                            property bool analogDrag: false
                            scrollGestureEnabled: false
                            onWheel: function(wheel) {
                                if (!root.activeGame || !(wheel.buttons & Qt.RightButton) || wheel.angleDelta.y === 0) {
                                    wheel.accepted = false
                                    return
                                }
                                table.rightActionTaken = true
                                if (wheel.angleDelta.y < 0)
                                    backend.frameAdvance()
                                else if (root.state.paused && root.playheadFrame > 0)
                                    root.seekToFrame(root.playheadFrame - 1)
                            }

                            onPositionChanged: function(mouse) {
                                if (!(mouse.buttons & Qt.LeftButton) || !inputCell)
                                    return
                                const point = mapToItem(table.contentItem, mouse.x, mouse.y)
                                const targetRow = table.cellAtPosition(point, true).y
                                if (analogDrag && table.strokeColumn < 0 && targetRow >= 0 && targetRow !== row)
                                    table.beginStroke(row, column, value, false)
                                if (table.strokeColumn >= 0)
                                    table.extendStroke(point)
                            }
                            onReleased: function(mouse) {
                                if (mouse.button === Qt.RightButton && recorded && !plusColumn && !table.rightActionTaken) {
                                    frameMenu.popup()
                                    return
                                }
                                analogDrag = false
                                table.finishStroke()
                            }
                            onCanceled: {
                                analogDrag = false
                                table.strokeColumn = -1
                            }

                            function selectCell(mouse) {
                                root.selectFrame(row, (mouse.modifiers & Qt.ShiftModifier) !== 0,
                                                 (mouse.modifiers & Qt.ControlModifier) !== 0)
                                root.selectColumn(column)
                            }

                            onClicked: function(mouse) {
                                if (mouse.button !== Qt.LeftButton)
                                    return
                                if (plusColumn) {
                                    addColumnMenu.popup()
                                    return
                                }
                                if (inputCell)
                                    return
                                selectCell(mouse)
                                if (column === 0 && root.activeGame)
                                    root.seekToFrame(row)
                            }
                            onPressed: function(mouse) {
                                table.forceActiveFocus()
                                if (mouse.button === Qt.RightButton) {
                                    if (recorded && !plusColumn) {
                                        if (!root.frameIsSelected(row))
                                            root.selectFrame(row, false)
                                        table.rightActionTaken = false
                                    }
                                } else if (inputCell && root.hasMovie && !backend.inputModel.columnFlag(column, "locked")) {
                                    root.selectFrame(-1, false)
                                    if (isBoolean) {
                                        const alternate = (mouse.modifiers & Qt.ControlModifier) !== 0
                                        table.beginStroke(row, column, alternate || !value ? 1 : 0, alternate)
                                    } else {
                                        analogDrag = true
                                    }
                                }
                            }
                            onDoubleClicked: {
                                if (column === 1 && recorded) {
                                    root.openMarker(row)
                                    return
                                }
                                if (!inputCell || isBoolean || !root.hasMovie || backend.inputModel.columnFlag(column, "locked"))
                                    return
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
                        const seeking = (root.state.seekFrame ?? 0) > 0 || root.state.loadingSavestate === true
                        if (table.seeking && !seeking)
                            table.following = false
                        table.seeking = seeking
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.margins: 8
                    spacing: 8
                    Label {
                        height: 36
                        verticalAlignment: Text.AlignVCenter
                        text: root.state.loadingSavestate ? qsTr("Loading savestate")
                            : (root.state.seekFrame ?? 0) > 0 ? qsTr("Seeking to frame %1").arg(root.state.seekFrame)
                            : root.selectedCount === 0 ? qsTr("No frame selected")
                            : root.selectedCount === 1 ? qsTr("1 frame selected")
                            : qsTr("%1 frames selected").arg(root.selectedCount)
                    }
                    ProgressBar {
                        Layout.fillWidth: true
                        visible: table.seeking
                        indeterminate: root.state.loadingSavestate === true
                        from: root.state.seekStartFrame ?? 0
                        to: Math.max(from + 1, root.state.seekFrame ?? 0)
                        value: Math.max(from, Math.min(to, root.playheadFrame))
                    }
                    Item { Layout.fillWidth: true }
                }

                Menu {
                    Material.roundedScale: Material.NotRounded
                    id: addColumnMenu
                    MenuItem {
                        text: qsTr("Add boolean input column")
                        enabled: root.hasMovie
                        onTriggered: addKeyDialog.open()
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
            SplitView.minimumWidth: 480
            SplitView.fillHeight: true
            handle: Rectangle {
                objectName: "gamePreviewSplitter"
                implicitHeight: 6
                border.width: 0
                color: hover2.hovered ? theme.accent : (backend.previewPaired ? theme.background : "transparent")
                HoverHandler { id: hover2 }
            }

            Item {
                objectName: "gamePreviewPane"
                SplitView.preferredHeight: heightLimit
                SplitView.maximumHeight: heightLimit
                SplitView.minimumHeight: Math.min(220, heightLimit)
                readonly property real heightLimit: Math.max(0, Math.min(
                    root.defaultPreviewWidth / root.previewAspect, parent.width / root.previewAspect,
                    parent.height - sessionPane.SplitView.minimumHeight - 6))
                // Hyprland draws the game beneath TasUI; paint only outside the preview opening.
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    width: gamePreviewAnchor.x
                    height: parent.height
                    color: theme.background
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    width: parent.width - gamePreviewAnchor.x - gamePreviewAnchor.width
                    height: parent.height
                    color: theme.background
                }
                Rectangle {
                    anchors.top: parent.top
                    width: parent.width
                    height: gamePreviewAnchor.y
                    color: theme.background
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: parent.height - gamePreviewAnchor.y - gamePreviewAnchor.height
                    color: theme.background
                }

                Rectangle {
                    id: gamePreviewAnchor
                    objectName: "gamePreviewAnchor"
                    anchors.centerIn: parent
                    width: Math.min(root.defaultPreviewWidth, parent.width, parent.height * root.previewAspect)
                    anchors.alignWhenCentered: false
                    height: width / root.previewAspect
                    color: backend.previewPaired ? "transparent" : "#000000"
                    border.width: 0
                    clip: true

                    // SplitView can move the anchor's ancestors without changing its local position.
                    readonly property rect windowRect: {
                        if (!visible || !root.visible)
                            return Qt.rect(0, 0, 0, 0)

                        let x = 0
                        let y = 0
                        for (let item = gamePreviewAnchor; item && item !== workspace; item = item.parent) {
                            x += item.x
                            y += item.y
                        }
                        const factor = root.uiScale
                        const left = Math.round(x * factor)
                        const top = Math.round(y * factor)
                        return Qt.rect(left, top, Math.round((x + width) * factor) - left,
                                       Math.round((y + height) * factor) - top)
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
            }

            Rectangle {
                id: sessionPane
                SplitView.minimumHeight: Math.min(240, parent.height / 3)
                color: theme.background
                border.width: 0

                ScrollView {
                    id: sessionControls
                    objectName: "sessionControls"
                    anchors.fill: parent
                    clip: true
                    contentWidth: availableWidth
                    contentHeight: sessionContent.implicitHeight
                    ScrollBar.vertical.policy: contentHeight > availableHeight ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff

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
                                    if (backend.stopTimedOut && root.state.statusName === "quitting")
                                        return qsTr("Force stop game")
                                    if (backend.gameStopping)
                                        return backend.stopTimedOut
                                            ? qsTr("Waiting for game to exit…") : qsTr("Stopping…")
                                    if (backend.sessionStarting || (backend.sessionRunning && !backend.connected))
                                        return qsTr("Connecting…")
                                    if (!backend.sessionRunning || root.state.statusName === "inactive")
                                        return qsTr("Start")
                                    if (root.state.statusName === "starting")
                                        return qsTr("Starting…")
                                    return qsTr("Stop")
                                }
                                enabled: backend.gameStopping
                                         ? backend.stopTimedOut && backend.connected && root.state.statusName === "quitting"
                                         : !backend.sessionStarting && (!backend.sessionRunning
                                             || (backend.connected && (root.state.statusName === "inactive" || root.state.statusName === "active")))
                                highlighted: !backend.gameStopping && (!backend.sessionRunning || root.state.statusName === "inactive")
                                onClicked: {
                                    if (backend.stopTimedOut)
                                        forceStopDialog.open()
                                    else if (!backend.sessionRunning || root.state.statusName === "inactive")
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
                                readonly property var divisors: [1, 2, 4, 8]
                                readonly property int divisor: root.state.speedDivisor ?? 1
                                model: [qsTr("100% (normal speed)"), qsTr("50%"), qsTr("25%"), qsTr("12%")]
                                currentIndex: divisors.indexOf(divisor)
                                displayText: currentIndex < 0 ? (100 / divisor).toFixed(2) + "%" : currentText
                                enabled: root.activeGame
                                onActivated: backend.setSpeed(divisors[index])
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

                        GridLayout {
                            id: sessionForms
                            objectName: "sessionForms"
                            Layout.fillWidth: true
                            Layout.leftMargin: 10
                            Layout.rightMargin: 10
                            Layout.bottomMargin: 12
                            columns: width >= 960 ? 3 : (width >= 640 ? 2 : 1)
                            columnSpacing: 16
                            rowSpacing: 12

                            ColumnLayout {
                                objectName: "gameForm"
                                Layout.fillWidth: true
                                Layout.preferredWidth: 330
                                Layout.alignment: Qt.AlignTop
                                spacing: 6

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

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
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
                                spacing: 6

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
                                        checked: root.activeGame ? root.state.recordingName !== "none" : root.recordingEnabled
                                        enabled: root.canConfigureGame
                                        onToggled: root.recordingEnabled = checked
                                    }
                                    Label { text: qsTr("Movie status"); height: 36; verticalAlignment: Text.AlignVCenter }
                                    SquareRadioButton {
                                        text: qsTr("Recording")
                                        checked: root.activeGame ? root.state.recordingName === "recording" : root.recording
                                        enabled: root.activeGame ? root.hasMovie : root.recordingEnabled && root.canConfigureGame
                                        onToggled: if (checked) {
                                            if (root.activeGame) backend.setRecording(true)
                                            else root.recording = true
                                        }
                                    }
                                    SquareRadioButton {
                                        text: qsTr("Playback")
                                        checked: root.activeGame ? root.state.recordingName === "playback" : !root.recording
                                        enabled: root.activeGame ? root.hasMovie : root.recordingEnabled && root.canConfigureGame
                                        onToggled: if (checked) {
                                            if (root.activeGame) backend.setRecording(false)
                                            else root.recording = false
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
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
                                spacing: 6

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
        id: noticesDialog
        objectName: "noticesDialog"
        Material.roundedScale: Material.NotRounded
        title: qsTr("Messages")
        modal: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(560, root.layoutWidth - 24)
        height: Math.min(implicitHeight, root.layoutHeight - 24)

        contentItem: ScrollView {
            id: noticeScroll
            clip: true
            implicitHeight: Math.min(320, noticeBody.implicitHeight)
            contentWidth: availableWidth
            contentHeight: noticeBody.implicitHeight
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

            Label {
                id: noticeBody
                width: noticeScroll.availableWidth
                text: root.noticeText
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
        }

        footer: RowLayout {
            Item { Layout.fillWidth: true }
            SquareButton {
                text: qsTr("Dismiss")
                visible: backend.alertText.length > 0
                onClicked: {
                    backend.clearAlert()
                    if (!root.noticeText)
                        noticesDialog.close()
                }
            }
            SquareButton {
                text: qsTr("Close")
                onClicked: noticesDialog.close()
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: forceStopDialog
        title: qsTr("Force stop game")
        modal: true
        width: Math.min(520, root.layoutWidth - 24)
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
                    enabled: backend.stopTimedOut && backend.connected && root.state.statusName === "quitting"
                    onClicked: {
                        backend.forceStopGame()
                        forceStopDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        id: truncateMovieDialog
        Material.roundedScale: Material.NotRounded
        background: Rectangle { color: theme.surface }
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.50) }
        objectName: "truncateMovieDialog"
        title: qsTr("Truncate movie?")
        modal: true
        width: Math.min(480, root.layoutWidth - 24)
        anchors.centerIn: Overlay.overlay
        property int frame: -1
        property string targetMovie: ""
        onOpened: {
            targetMovie = root.state.moviePath ?? ""
            truncateCancel.forceActiveFocus()
        }
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Delete all inputs after frame %1?").arg(truncateMovieDialog.frame)
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                SquareButton {
                    id: truncateCancel
                    text: qsTr("Cancel")
                    onClicked: truncateMovieDialog.close()
                }
                SquareButton {
                    text: qsTr("Truncate")
                    enabled: root.hasMovie && (root.state.moviePath ?? "") === truncateMovieDialog.targetMovie
                    onClicked: {
                        backend.editFrames("truncate", truncateMovieDialog.frame, 1, "", undefined, [])
                        truncateMovieDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        id: inputClipboardDialog
        Material.roundedScale: Material.NotRounded
        background: Rectangle { color: theme.surface }
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.50) }
        objectName: "inputClipboardDialog"
        title: qsTr("Input clipboard archive")
        modal: true
        width: Math.min(520, root.layoutWidth - 24)
        height: Math.min(400, root.layoutHeight - 24)
        anchors.centerIn: Overlay.overlay
        property string selectedName: ""
        readonly property var selectedClip: backend.inputClips.find(clip => clip.name === selectedName)
        onOpened: {
            selectedName = ""
            archiveName.clear()
        }

        contentItem: ColumnLayout {
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: backend.inputClips
                ScrollBar.vertical: ScrollBar {}
                delegate: ItemDelegate {
                    required property var modelData
                    width: ListView.view.width
                    implicitHeight: theme.controlHeight
                    highlighted: inputClipboardDialog.selectedName === modelData.name
                    text: modelData.name
                    onClicked: inputClipboardDialog.selectedName = modelData.name
                }
                Label {
                    anchors.centerIn: parent
                    visible: parent.count === 0
                    text: qsTr("No saved inputs")
                }
            }
            RowLayout {
                Layout.fillWidth: true
                SquareTextField {
                    id: archiveName
                    Layout.fillWidth: true
                    placeholderText: qsTr("Archive name")
                    Accessible.name: placeholderText
                }
                SquareButton {
                    text: qsTr("Save clipboard as…")
                    enabled: backend.inputClipboardAvailable && archiveName.text.trim().length > 0
                    onClicked: {
                        const name = archiveName.text.trim()
                        if (backend.inputClips.some(clip => clip.name === name))
                            archiveConfirm.ask(name, false)
                        else if (backend.saveInputClip(name)) {
                            inputClipboardDialog.selectedName = name
                            archiveName.clear()
                        }
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 8
                SquareButton {
                    text: qsTr("Copy to clipboard")
                    enabled: !!inputClipboardDialog.selectedClip
                    onClicked: backend.copyInputClip(inputClipboardDialog.selectedName)
                }
                SquareButton {
                    text: qsTr("Paste saved input")
                    enabled: !!inputClipboardDialog.selectedClip && root.hasMovie && root.selectedCount > 0
                    onClicked: {
                        root.editFrames("paste", undefined, inputClipboardDialog.selectedClip.text)
                        inputClipboardDialog.close()
                    }
                }
                SquareButton {
                    text: qsTr("Paste saved input and insert")
                    enabled: !!inputClipboardDialog.selectedClip && root.hasMovie && root.selectedCount > 0
                    onClicked: {
                        root.editFrames("pasteInsert", undefined, inputClipboardDialog.selectedClip.text)
                        inputClipboardDialog.close()
                    }
                }
                SquareButton {
                    text: qsTr("Remove")
                    enabled: !!inputClipboardDialog.selectedClip
                    onClicked: archiveConfirm.ask(inputClipboardDialog.selectedName, true)
                }
                SquareButton {
                    text: qsTr("Close")
                    onClicked: inputClipboardDialog.close()
                }
            }
        }
    }

    Dialog {
        id: archiveConfirm
        Material.roundedScale: Material.NotRounded
        background: Rectangle { color: theme.surface }
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.50) }
        title: removing ? qsTr("Remove saved input?") : qsTr("Replace saved input?")
        modal: true
        width: Math.min(480, root.layoutWidth - 24)
        anchors.centerIn: Overlay.overlay
        property bool removing: false
        property string clipName: ""
        function ask(name, remove) {
            clipName = name
            removing = remove
            open()
        }
        onOpened: archiveCancel.forceActiveFocus()
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: archiveConfirm.removing ? qsTr("Remove the saved input “%1”?").arg(archiveConfirm.clipName)
                                               : qsTr("Replace the saved input “%1”?").arg(archiveConfirm.clipName)
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                SquareButton {
                    id: archiveCancel
                    text: qsTr("Cancel")
                    onClicked: archiveConfirm.close()
                }
                SquareButton {
                    text: qsTr("OK")
                    enabled: archiveConfirm.removing || backend.inputClipboardAvailable
                    onClicked: {
                        const name = archiveConfirm.clipName
                        const done = archiveConfirm.removing ? backend.removeInputClip(name) : backend.saveInputClip(name)
                        if (done) {
                            inputClipboardDialog.selectedName = archiveConfirm.removing ? "" : name
                            archiveName.clear()
                        }
                        archiveConfirm.close()
                    }
                }
            }
        }
    }

    Dialog {
        id: addKeyDialog
        Material.roundedScale: Material.NotRounded
        background: Rectangle { color: theme.surface }
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.50) }
        objectName: "addKeyDialog"
        title: qsTr("Add boolean input column")
        modal: true
        width: Math.min(480, root.layoutWidth - 24)
        anchors.centerIn: Overlay.overlay
        onOpened: keyCapture.forceActiveFocus()
        contentItem: ColumnLayout {
            Label {
                id: keyCapture
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Press a key to add an input column")
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Escape)
                        return
                    event.accepted = true
                    if (!event.isAutoRepeat && backend.addInputKey(event.key, 0, event.text))
                        addKeyDialog.close()
                }
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                SquareButton {
                    text: qsTr("Inputs")
                    onClicked: {
                        addKeyDialog.close()
                        backend.requestAvailableInputs()
                        addColumnDialog.open()
                    }
                }
                SquareButton {
                    text: qsTr("Cancel")
                    onClicked: addKeyDialog.close()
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
        id: runToFrameDialog
        objectName: "runToFrameDialog"
        title: qsTr("Run to frame")
        modal: true
        width: 360
        height: 160
        anchors.centerIn: Overlay.overlay
        readonly property double targetFrame: Number(runFrameInput.text)

        function run() {
            if (!runFrameConfirm.enabled)
                return
            backend.runToFrame(targetFrame)
            close()
        }

        onOpened: {
            runFrameInput.forceActiveFocus()
            runFrameInput.selectAll()
        }

        contentItem: ColumnLayout {
            spacing: 8
            SquareTextField {
                id: runFrameInput
                objectName: "runFrameInput"
                Layout.fillWidth: true
                placeholderText: qsTr("Frame")
                Accessible.name: placeholderText
                inputMethodHints: Qt.ImhDigitsOnly
                validator: RegularExpressionValidator { regularExpression: /[0-9]+/ }
                onAccepted: runToFrameDialog.run()
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                SquareButton { text: qsTr("Cancel"); onClicked: runToFrameDialog.close() }
                SquareButton {
                    id: runFrameConfirm
                    text: qsTr("Run")
                    enabled: root.activeGame && root.hasMovie && runFrameInput.acceptableInput
                             && runToFrameDialog.targetFrame <= 2147483647
                    onClicked: runToFrameDialog.run()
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
                        backend.paintInput(root.editFrame, root.editFrame, root.editColumn, analogValue.value)
                        analogValueDialog.close()
                    }
                }
            }
        }
    }

    SettingsSurfaces {
        id: settingsSurfaces
        parent: workspace
        anchors.fill: parent
        backend: root.sessionBackend
    }
    InputAuxSurfaces {
        id: inputAuxSurfaces
        parent: workspace
        anchors.fill: parent
        backend: root.sessionBackend
    }
    ControllerSurfaces {
        id: controllerSurfaces
        parent: workspace
        anchors.fill: parent
        backend: root.sessionBackend
    }
    ToolSurfaces {
        id: toolSurfaces
        parent: workspace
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
        width: Math.min(520, root.layoutWidth - 24)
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
        width: Math.min(400, root.layoutWidth - 24)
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
