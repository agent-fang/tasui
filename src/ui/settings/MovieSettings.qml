import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../.."

Item {
    id: root
    property var backend
    function open() {
        if (!backend || !backend.connected)
            return
        if (Object.keys(backend.movieSettings).length)
            applyMovieSettings(backend.movieSettings)
        dialog.open()
    }

    function applyMovieSettings(settings) {
        authorField.text = settings.author ?? ""
        mouseSupport.currentIndex = settings.mouseSupport ? 1 : 0
        joystickSupport.currentIndex = settings.controllers ?? 0
        framerateNum.value = settings.framerateNum ?? 0
        framerateDen.value = settings.framerateDen ?? 0
        autoRestart.currentIndex = settings.autoRestart ? 1 : 0
        elapsedSec.value = settings.elapsedSec ?? 0
        elapsedNsec.value = settings.elapsedNsec ?? 0
        systemSec.value = settings.realSec ?? 0
        systemNsec.value = settings.realNsec ?? 0
        const thresholds = settings.timeTracking ?? []
        timeValues.forEach((control, index) => control.value = thresholds[index] ?? -1)
    }

    property var timeValues: [timeTime, timeGettimeofday, timeClock, timeClockReal,
                              timeClockMonotonic, timeSdlGetTicks, timeSdlGetPerformance,
                              timeGetTickCount, timeGetTickCount64, timeQueryPerformanceCounter]
    Connections {
        target: root.backend
        function onMovieSettingsChanged() {
            root.applyMovieSettings(root.backend.movieSettings)
        }
    }


    Dialog {
        Material.roundedScale: Material.NotRounded
        id: dialog
        modal: true
        title: qsTr("Movie Settings")
        width: Math.min(1080, Overlay.overlay.width - 24)
        height: Math.min(740, Overlay.overlay.height - 24)
        anchors.centerIn: Overlay.overlay
        standardButtons: Dialog.Save | Dialog.Cancel
        onOpened: root.backend.loadMovieSettings()
        onAccepted: root.backend.saveMovieSettings({
            author: authorField.text,
            mouseSupport: mouseSupport.currentIndex === 1,
            controllers: joystickSupport.currentIndex,
            framerateNum: framerateNum.value,
            framerateDen: framerateDen.value,
            autoRestart: autoRestart.currentIndex === 1,
            elapsedSec: elapsedSec.value,
            elapsedNsec: elapsedNsec.value,
            realSec: systemSec.value,
            realNsec: systemNsec.value,
            timeTracking: root.timeValues.map(control => control.value)
        })
        contentItem: ScrollView {
            id: settingsScroll
            clip: true
            contentWidth: availableWidth

            GridLayout {
                width: settingsScroll.availableWidth
                columns: width >= 760 ? 2 : 1
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                FlatGroupBox {
                    title: qsTr("Metadata")
                    Layout.fillWidth: true
                    GridLayout {
                        anchors.left: parent.left; anchors.right: parent.right; columns: 2
                        Label { text: qsTr("Author:") }
                        SquareTextField { id: authorField; Layout.fillWidth: true; selectByMouse: true }
                    }
                }
                FlatGroupBox {
                    title: qsTr("Inputs")
                    Layout.fillWidth: true
                    GridLayout {
                        anchors.left: parent.left; anchors.right: parent.right; columns: 2
                        Label { text: qsTr("Mouse support:") }
                        SquareComboBox { Material.roundedScale: Material.NotRounded; id: mouseSupport; Layout.fillWidth: true; model: [qsTr("No"), qsTr("Yes")] }
                        Label { text: qsTr("Joystick support:") }
                        SquareComboBox { Material.roundedScale: Material.NotRounded; id: joystickSupport; Layout.fillWidth: true; model: [qsTr("No"), qsTr("1"), qsTr("2"), qsTr("3"), qsTr("4")] }
                    }
                }
                FlatGroupBox {
                    title: qsTr("Time")
                    Layout.fillWidth: true
                    GridLayout {
                        anchors.left: parent.left; anchors.right: parent.right; columns: 2
                        Label { text: qsTr("Framerate numerator:") }
                        SquareSpinBox { id: framerateNum; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("Framerate denominator:") }
                        SquareSpinBox { id: framerateDen; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("Auto-restart:") }
                        SquareComboBox { Material.roundedScale: Material.NotRounded; id: autoRestart; Layout.fillWidth: true; model: [qsTr("No"), qsTr("Yes")] }
                        Label { text: qsTr("Initial elapsed time seconds:") }
                        SquareSpinBox { id: elapsedSec; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("Initial elapsed time nanoseconds:") }
                        SquareSpinBox { id: elapsedNsec; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("Initial system time seconds:") }
                        SquareSpinBox { id: systemSec; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("Initial system time nanoseconds:") }
                        SquareSpinBox { id: systemNsec; to: 1000000000; Layout.fillWidth: true }
                    }
                }
            }
            FlatGroupBox {
                title: qsTr("Time tracking")
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: true
                HoverHandler { id: timeTrackingHover }
                ToolTip.visible: timeTrackingHover.hovered
                ToolTip.text: qsTr("The value determines after how many calls of the specific function the deterministic timer is advanced.\n\nBy default, when enabled, the value is set to 100. If you are still having occasionnal non-draw frames, you can try increasing the value. It will make the game run slower but more deterministic. Set the value to -1 to disable time-tracking of the specific function.")
                ColumnLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    GridLayout {
                        columns: 2
                        Layout.fillWidth: true
                        Label { text: qsTr("time:") }
                        SquareSpinBox { id: timeTime; from: -1; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("gettimeofday:") }
                        SquareSpinBox { id: timeGettimeofday; from: -1; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("clock:") }
                        SquareSpinBox { id: timeClock; from: -1; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("clock_gettime_real:") }
                        SquareSpinBox { id: timeClockReal; from: -1; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("clock_gettime_monotonic:") }
                        SquareSpinBox { id: timeClockMonotonic; from: -1; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("sdl_getticks:") }
                        SquareSpinBox { id: timeSdlGetTicks; from: -1; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("sdl_getperformancecounter:") }
                        SquareSpinBox { id: timeSdlGetPerformance; from: -1; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("GetTickCount:") }
                        SquareSpinBox { id: timeGetTickCount; from: -1; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("GetTickCount64:") }
                        SquareSpinBox { id: timeGetTickCount64; from: -1; to: 1000000000; Layout.fillWidth: true }
                        Label { text: qsTr("QueryPerformanceCounter:") }
                        SquareSpinBox { id: timeQueryPerformanceCounter; from: -1; to: 1000000000; Layout.fillWidth: true }
                    }
                }
            }
            }
        }
    }
}
