import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Item {
    id: root
    property var backend
    function open(surfaceId) {
        if (surfaceId === "lua-console") luaConsole.open()
        else if (surfaceId === "time-trace") timeTrace.open()
        else if (surfaceId === "game-information") gameInformation.open()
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

    function gameInfoValue(key) {
        return root.backend && root.backend.state && root.backend.state.gameInfo
                ? root.backend.state.gameInfo[key] : null
    }

    function timeTraceName(type) {
        const names = {
            time: "time()",
            gettimeofday: "gettimeofday()",
            clock: "clock()",
            clockGettimeRealtime: "clock_gettime() realtime",
            clockGettimeMonotonic: "clock_gettime() monotonic",
            sdlGetTicks: "SDL_GetTicks()",
            sdlGetPerformanceCounter: "SDL_GetPerformanceCounter()",
            getTickCount: "GetTickCount()",
            getTickCount64: "GetTickCount64()",
            queryPerformanceCounter: "QueryPerformanceCounter()"
        }
        return names[type] ?? qsTr("Unknown")
    }

    Dialog {
        id: luaConsole
        title: qsTr("Lua Console")
        modal: true
        width: 1000; height: 650
        anchors.centerIn: parent
        contentItem: ColumnLayout {
            MenuBar {
                Menu {
                    title: qsTr("Script")
                    Action { text: qsTr("Add script file"); onTriggered: luaScriptDialog.open() }
                    Action { text: qsTr("Remove script file") }
                    Action { text: qsTr("Clear all script files") }
                    Action { text: qsTr("Clear output window") }
                }
            }
            RowLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    RowLayout {
                        Label { text: qsTr("Name"); Layout.fillWidth: true }
                        Label { text: qsTr("Path"); Layout.fillWidth: true }
                    }
                    TableView {
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                        model: root.backend && root.backend.state && root.backend.state.luaScripts ? root.backend.state.luaScripts : []
                    delegate: Rectangle {
                        implicitWidth: 180; implicitHeight: 28; color: "transparent"
                        Text { anchors.fill: parent; text: model.display ?? ""; verticalAlignment: Text.AlignVCenter }
                    }
                }
                }
                TextArea { Layout.fillWidth: true; Layout.fillHeight: true; readOnly: true }
            }
        }
    }
    FileDialog {
        id: luaScriptDialog
        title: qsTr("Lua script")
        fileMode: FileDialog.OpenFile
    }

    Dialog {
        id: timeTrace
        title: qsTr("Time Trace"); modal: true; width: 780; height: 620; anchors.centerIn: parent
        contentItem: ColumnLayout {
            RowLayout {
                Label { text: qsTr("Function"); Layout.fillWidth: true }
                Label { text: qsTr("Hash"); Layout.fillWidth: true }
                Label { text: qsTr("Count"); Layout.fillWidth: true }
            }
            TableView {
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                model: root.backend && root.backend.state && root.backend.state.timeTraceRows ? root.backend.state.timeTraceRows : []
                delegate: Rectangle {
                    Text {
                        anchors.fill: parent
                        text: model.type !== undefined ? root.timeTraceName(model.type) : (model.display ?? "")
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
            TextArea { Layout.fillWidth: true; Layout.preferredHeight: 140; readOnly: true }
            RowLayout {
                Button { text: qsTr("Pick Hash") }
                Button { text: qsTr("Clear Hash") }
                Button { text: backend && backend.state && backend.state.timeTrace ? qsTr("Stop Trace") : qsTr("Start Trace") }
                Button { text: qsTr("Clear Trace") }
            }
        }
    }

    Dialog {
        id: gameInformation
        title: qsTr("Game information"); modal: true; width: 500; height: 260; anchors.centerIn: parent
        contentItem: GridLayout {
            columns: 2
            Label { text: qsTr("Video support:") }
            Label { text: root.backend && root.backend.state && root.backend.state.gameInfo ? root.backend.state.gameInfo.video : qsTr("unknown") }
            Label { text: qsTr("Audio support:") }
            Label { text: root.supportText(root.gameInfoValue("audio")) }
            Label { text: qsTr("Keyboard support:") }
            Label { text: root.supportText(root.gameInfoValue("keyboard")) }
            Label { text: qsTr("Mouse support:") }
            Label { text: root.supportText(root.gameInfoValue("mouse")) }
            Label { text: qsTr("Joystick support:") }
            Label { text: root.supportText(root.gameInfoValue("joystick")) }
        }
    }
}
