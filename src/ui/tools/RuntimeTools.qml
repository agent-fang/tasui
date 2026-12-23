import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Dialogs
import "../.."

Item {
    id: root
    property var backend
    readonly property bool online: root.backend !== null && root.backend !== undefined && root.backend.connected
    readonly property var tools: online ? (root.backend.state.tools ?? ({})) : ({})
    property int connectionEpoch: 0
    property bool initialized: false

    onToolsChanged: if (initialized) synchronize()
    onOnlineChanged: {
        if (!initialized || online)
            return
        ++connectionEpoch
        gameInformation.resetSession()
        luaConsole.resetSession()
        timeTrace.resetSession()
    }
    Component.onCompleted: initialized = true

    function open(surfaceId) {
        if (surfaceId === "lua-console") luaConsole.open()
        else if (surfaceId === "time-trace") timeTrace.open()
        else if (surfaceId === "game-information") gameInformation.open()
    }

    function request(command, args, callback) {
        const epoch = connectionEpoch
        const parts = command.split(".")
        const domain = parts.shift() ?? ""
        root.backend.invokeTool(domain, parts.join("."), args, (result, error) => {
            if (epoch === root.connectionEpoch)
                callback(result, error)
        })
    }

    function synchronize() {
        if (gameInformation.visible) gameInformation.refresh()
        if (luaConsole.visible) luaConsole.refresh()
        if (timeTrace.visible) timeTrace.refresh()
    }

    function supportText(value) {
        const labels = {
            SDL1: qsTr("yes (SDL 1)"),
            SDL2: qsTr("yes (SDL 2)"),
            SDL3: qsTr("yes (SDL 3)"),
            OPENAL: qsTr("yes (OpenAL)"),
            PULSEAUDIO: qsTr("yes (PulseAudio)"),
            ALSA: qsTr("yes (ALSA)"),
            XCB: qsTr("yes (xcb)"),
            XEVENTS: qsTr("default (xevents)"),
            JSDEV: qsTr("yes (jsdev)")
        }
        return labels[value] ?? qsTr("unknown")
    }

    function videoText(info) {
        let text = info.available && info.video !== "unknown" ? info.video : qsTr("unknown")
        const graphics = info.graphics
        if (!graphics) return text
        if (graphics.egl) text += " (EGL)"
        if (graphics.openGL) {
            if (graphics.major > 0) {
                const profiles = { core: " Core profile", compatibility: " Compatibility profile", es: " ES profile" }
                text += " (OpenGL %1.%2%3)".arg(graphics.major).arg(graphics.minor).arg(profiles[graphics.profile] ?? "")
            } else {
                text += " (OpenGL)"
            }
        }
        return text
    }

    function timeTraceName(type) {
        const names = {
            time: qsTr("time()"),
            gettimeofday: qsTr("gettimeofday()"),
            clock: qsTr("clock()"),
            clockGettimeRealtime: qsTr("clock_gettime() realtime"),
            clockGettimeMonotonic: qsTr("clock_gettime() monotonic"),
            sdlGetTicks: qsTr("SDL_GetTicks()"),
            sdlGetPerformanceCounter: qsTr("SDL_GetPerformanceCounter()"),
            getTickCount: qsTr("GetTickCount()"),
            getTickCount64: qsTr("GetTickCount64()"),
            queryPerformanceCounter: qsTr("QueryPerformanceCounter()")
        }
        return names[type] ?? qsTr("Unknown")
    }

    component Cell: Label {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        elide: Text.ElideRight
        font.pixelSize: theme.fontSizeBody
        textFormat: Text.PlainText
    }

    component ErrorLabel: Label {
        Layout.fillWidth: true
        visible: text.length > 0
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        textFormat: Text.PlainText
    }

    component PagedRows: ListView {
        required property string command
        property bool active: false
        property int total: 0
        property string revision: ""
        property string generation: ""
        property string error: ""
        property var page: []
        property int pageOffset: 0
        property string pageRevision: ""
        property bool loading: false
        property int requestId: 0
        readonly property int first: Math.max(0, Math.floor((contentY - originY) / theme.controlHeight))
        readonly property int last: Math.min(total, first + Math.ceil(height / theme.controlHeight) + 1)
        readonly property int wantedOffset: first >= pageOffset && last <= pageOffset + page.length
                                            ? pageOffset : Math.floor(first / 64) * 64

        Layout.fillWidth: true
        Layout.fillHeight: true
        model: total
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        onWantedOffsetChanged: fetch()
        onActiveChanged: if (active) fetch()

        function entry(index) { return page[index - pageOffset] ?? null }

        function reset() {
            ++requestId
            loading = false
            page = []
            pageOffset = 0
            pageRevision = ""
            revision = ""
            generation = ""
            total = 0
            error = ""
            positionViewAtBeginning()
        }

        function setPageState(totalRows, newRevision, newGeneration) {
            if (newGeneration !== generation) {
                reset()
                generation = newGeneration
            }
            revision = newRevision
            total = totalRows
            fetch()
        }

        function fetch() {
            if (!active || loading || total === 0
                    || (pageRevision === revision && wantedOffset === pageOffset))
                return
            const offset = wantedOffset
            const id = ++requestId
            loading = true
            root.request(command, {offset: offset}, (result, failure) => {
                if (id !== requestId) return
                if (failure) {
                    error = failure
                } else if ((result.generation ?? "") === generation) {
                    pageOffset = offset
                    page = result.rows
                    pageRevision = result.revision
                    error = ""
                }
                loading = false
            })
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: luaConsole
        title: qsTr("Lua Console")
        modal: true
        width: Math.max(0, Math.min(1000, root.width - 24))
        height: Math.max(0, Math.min(650, root.height - 24))
        anchors.centerIn: parent
        onOpened: refresh()

        property var selectedPaths: []
        property bool submitting: false
        property string commandId: ""
        property bool checkingCommand: false
        property string error: ""
        readonly property bool available: root.online && root.tools.lua !== undefined
        readonly property bool editable: available && !submitting && !commandId
        property bool readingOutput: false
        property string outputSequence: "0"
        property string outputGeneration: ""

        function resetSession() {
            scripts.reset()
            outputLines.clear()
            selectedPaths = []
            submitting = false
            checkingCommand = false
            commandId = ""
            readingOutput = false
            outputSequence = "0"
            outputGeneration = ""
            error = ""
        }

        function refresh() {
            if (!available) return
            const state = root.tools.lua
            scripts.setPageState(state.scriptCount, state.scriptsRevision, "")
            if (state.outputSequence !== outputSequence || state.outputGeneration !== outputGeneration)
                loadOutput()
            const completed = state.completedCommand
            if (commandId && !checkingCommand && (completed.length > commandId.length
                    || (completed.length === commandId.length && completed >= commandId))) {
                checkingCommand = true
                root.request("lua.command", {commandId: commandId}, (result, failure) => {
                    checkingCommand = false
                    if (failure || result.done) {
                        error = failure || (result.error ?? "")
                        commandId = ""
                        if (!error && (lastAction === "remove" || lastAction === "clearScripts"))
                            selectedPaths = []
                    }
                })
            }
        }

        function loadOutput() {
            if (readingOutput) return
            readingOutput = true
            root.request("lua.output", {after: outputSequence}, (result, failure) => {
                readingOutput = false
                if (failure) {
                    error = failure
                    return
                }
                const atBottom = outputView.atYEnd || outputLines.count === 0
                if (outputGeneration !== result.generation || outputSequence !== result.start)
                    outputLines.clear()
                const discard = outputLines.count + result.lines.length - 10000
                if (discard > 0) outputLines.remove(0, discard)
                for (const line of result.lines) outputLines.append({lineText: line})
                outputSequence = result.sequence
                outputGeneration = result.generation
                if (atBottom) outputView.positionViewAtEnd()
                if (visible && result.more) loadOutput()
            })
        }

        property string lastAction: ""

        function submit(action, args) {
            if (!editable) return
            error = ""
            lastAction = action
            submitting = true
            root.request("lua." + action, args, (result, failure) => {
                submitting = false
                error = failure
                commandId = failure ? "" : result.commandId
                refresh()
            })
        }

        function toggle(path) {
            selectedPaths = selectedPaths.includes(path)
                    ? selectedPaths.filter(value => value !== path)
                    : selectedPaths.concat(path)
        }

        contentItem: ColumnLayout {
            SquareButton {
                id: scriptButton
                text: qsTr("Script")
                onClicked: scriptMenu.open()
                Menu {
                    Material.roundedScale: Material.NotRounded
                    id: scriptMenu
                    y: scriptButton.height
                    Action {
                        text: qsTr("Add script file")
                        enabled: luaConsole.editable
                        onTriggered: luaScriptDialog.open()
                    }
                    Action {
                        text: qsTr("Remove script file")
                        enabled: luaConsole.editable && luaConsole.selectedPaths.length > 0
                        onTriggered: luaConsole.submit("remove", {paths: luaConsole.selectedPaths})
                    }
                    Action {
                        text: qsTr("Clear all script files")
                        enabled: luaConsole.editable && scripts.total > 0
                        onTriggered: luaConsole.submit("clearScripts", {})
                    }
                    Action {
                        text: qsTr("Clear output window")
                        enabled: luaConsole.editable
                        onTriggered: luaConsole.submit("clearOutput", {})
                    }
                }
            }
            ErrorLabel { text: luaConsole.error || scripts.error }
            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: width >= 560 ? 2 : 1
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    RowLayout {
                        Item { Layout.preferredWidth: theme.controlHeight }
                        Cell { text: qsTr("Name"); Layout.preferredWidth: 1 }
                        Cell { text: qsTr("Path"); Layout.preferredWidth: 2 }
                    }
                    PagedRows {
                        id: scripts
                        command: "lua.scripts"
                        active: luaConsole.visible && luaConsole.available
                        delegate: ItemDelegate {
                            id: scriptRow
                            required property int index
                            readonly property var row: scripts.entry(index)
                            width: scripts.width
                            height: theme.controlHeight
                            padding: 0
                            enabled: row !== null
                            highlighted: row !== null && luaConsole.selectedPaths.includes(row.path)
                            Accessible.name: row?.path ?? ""
                            onClicked: luaConsole.toggle(row.path)
                            contentItem: RowLayout {
                                SquareCheckBox {
                                    Layout.preferredWidth: theme.controlHeight
                                    checked: scriptRow.row?.enabled ?? false
                                    enabled: luaConsole.editable && scriptRow.row !== null
                                    nextCheckState: function() { return checkState }
                                    Accessible.name: scriptRow.row?.name ?? ""
                                    onClicked: luaConsole.submit("setEnabled", {
                                        path: scriptRow.row.path, enabled: !scriptRow.row.enabled
                                    })
                                }
                                Cell { text: scriptRow.row?.name ?? ""; Layout.preferredWidth: 1 }
                                Cell { text: scriptRow.row?.path ?? ""; Layout.preferredWidth: 2 }
                            }
                        }
                    }
                }
                ListView {
                    id: outputView
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    clip: true
                    ScrollBar.vertical: ScrollBar {}
                    model: ListModel { id: outputLines }
                    delegate: SquareTextArea {
                        required property string lineText
                        width: outputView.width
                        padding: 0
                        readOnly: true
                        selectByMouse: true
                        text: lineText
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        font.family: "monospace"
                        font.pixelSize: theme.fontSizeBody
                    }
                }
            }
        }
    }

    FileDialog {
        id: luaScriptDialog
        title: qsTr("Lua script")
        fileMode: FileDialog.OpenFile
        onAccepted: luaConsole.submit("add", {path: root.backend.localFilePath(selectedFile)})
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: timeTrace
        title: qsTr("Time Trace")
        modal: true
        width: Math.max(0, Math.min(780, root.width - 24))
        height: Math.max(0, Math.min(620, root.height - 24))
        anchors.centerIn: parent
        onOpened: refresh()

        readonly property bool available: root.online && root.tools.trace !== undefined
        property bool running: false
        property bool submitting: false
        property string pickedHash: "0x0"
        property string selectedHash: ""
        property string backtrace: ""
        property string error: ""

        function clearSelection() {
            selectedHash = ""
            backtrace = ""
        }

        function resetSession() {
            calls.reset()
            clearSelection()
            submitting = false
            running = false
            pickedHash = "0x0"
            error = ""
        }

        function apply(state) {
            if (state.generation !== calls.generation) clearSelection()
            running = state.running
            pickedHash = state.hash
            calls.setPageState(state.count, state.revision, state.generation)
        }

        function refresh() {
            if (available) apply(root.tools.trace)
        }

        function select(hash) {
            selectedHash = hash
            backtrace = ""
            const generation = calls.generation
            root.request("trace.backtrace", {hash: hash}, (result, failure) => {
                if (selectedHash !== hash || calls.generation !== generation) return
                error = failure
                if (!failure) backtrace = result.backtrace
            })
        }

        function submit(action, args) {
            submitting = true
            error = ""
            root.request("trace." + action, args, (result, failure) => {
                submitting = false
                error = failure
                if (!failure) apply(result)
            })
        }

        contentItem: ColumnLayout {
            RowLayout {
                Cell { text: qsTr("Function"); Layout.preferredWidth: 2 }
                Cell { text: qsTr("Hash"); Layout.preferredWidth: 2 }
                Cell { text: qsTr("Count"); Layout.preferredWidth: 1 }
            }
            PagedRows {
                id: calls
                command: "trace.rows"
                active: timeTrace.visible && timeTrace.available
                delegate: ItemDelegate {
                    id: callRow
                    required property int index
                    readonly property var row: calls.entry(index)
                    width: calls.width
                    height: theme.controlHeight
                    padding: 0
                    enabled: row !== null
                    highlighted: row !== null && row.hash === timeTrace.selectedHash
                    Accessible.name: row?.hash ?? ""
                    onClicked: timeTrace.select(row.hash)
                    contentItem: RowLayout {
                        Cell { text: callRow.row ? root.timeTraceName(callRow.row.type) : ""; Layout.preferredWidth: 2 }
                        Cell {
                            text: callRow.row?.hash ?? ""
                            font.bold: text === timeTrace.pickedHash
                            Layout.preferredWidth: 2
                        }
                        Cell { text: callRow.row?.count ?? ""; Layout.preferredWidth: 1 }
                    }
                }
            }
            ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(140, timeTrace.height / 4)
                contentWidth: availableWidth
                clip: true
                SquareTextArea {
                    readOnly: true
                    selectByMouse: true
                    text: timeTrace.backtrace
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                }
            }
            ErrorLabel { text: timeTrace.error || calls.error }
            Flow {
                Layout.fillWidth: true
                Layout.preferredHeight: implicitHeight
                enabled: timeTrace.available && !timeTrace.submitting
                spacing: 6
                SquareButton {
                    text: qsTr("Pick Hash")
                    enabled: timeTrace.selectedHash !== ""
                    onClicked: timeTrace.submit("pickHash", {hash: timeTrace.selectedHash})
                }
                SquareButton {
                    text: qsTr("Clear Hash")
                    onClicked: timeTrace.submit("clearHash", {})
                }
                SquareButton {
                    text: timeTrace.running ? qsTr("Stop Trace") : qsTr("Start Trace")
                    onClicked: timeTrace.submit("setRunning", {running: !timeTrace.running})
                }
                SquareButton {
                    text: qsTr("Clear Trace")
                    onClicked: timeTrace.submit("clear", {})
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: gameInformation
        title: qsTr("Game information")
        modal: true
        width: Math.max(0, Math.min(500, root.width - 24))
        height: Math.max(0, Math.min(260, root.height - 24))
        anchors.centerIn: parent
        onOpened: refresh()

        property var info: ({})
        property bool loading: false
        property string error: ""

        function resetSession() {
            info = ({})
            loading = false
            error = ""
        }

        function refresh() {
            const state = root.tools.gameInfo
            if (!state || !state.available) {
                info = state ?? ({})
                error = ""
                return
            }
            if (loading || info.revision === state.revision) return
            loading = true
            root.request("gameInfo.current", {}, (result, failure) => {
                loading = false
                error = failure
                if (!failure && root.tools.gameInfo?.available !== false)
                    info = result
            })
        }

        contentItem: ScrollView {
            id: gameInfoScroll
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: gameInfoScroll.availableWidth
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    Label { text: qsTr("Video support:") }
                    Cell { text: root.videoText(gameInformation.info) }
                    Label { text: qsTr("Audio support:") }
                    Cell { text: root.supportText(gameInformation.info.audio) }
                    Label { text: qsTr("Keyboard support:") }
                    Cell { text: root.supportText(gameInformation.info.keyboard) }
                    Label { text: qsTr("Mouse support:") }
                    Cell { text: root.supportText(gameInformation.info.mouse) }
                    Label { text: qsTr("Joystick support:") }
                    Cell { text: root.supportText(gameInformation.info.joystick) }
                }
                ErrorLabel { text: gameInformation.error }
            }
        }
    }
}
