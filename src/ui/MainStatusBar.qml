import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".."

Rectangle {
    id: statusBar

    property var sessionState
    property var hktasStatus
    property string screenshotPath
    property bool hasNotices
    signal noticesRequested()

    implicitHeight: statusRow.implicitHeight
    border.width: 0
    color: theme.background

    function currentTimeText() {
        if (sessionState.statusName === undefined || sessionState.statusName === "inactive"
                || sessionState.currentTimeSec === undefined || sessionState.currentTimeSec === null)
            return qsTr("Current time: -")
        const sec = sessionState.currentTimeSec
        return qsTr("Current time: %1m %2s").arg(Math.floor(sec / 60)).arg(sec % 60)
    }

    function movieLengthText() {
        if (sessionState.movieLoaded !== true
                || sessionState.movieLengthSec === undefined || sessionState.movieLengthSec === null)
            return qsTr("Movie length: -")
        const sec = sessionState.movieLengthSec
        return qsTr("Movie length: %1m %2s").arg(Math.floor(sec / 60)).arg(sec % 60)
    }

    function fpsText() {
        const denominator = sessionState.currentFpsDen ?? 0
        if (sessionState.statusName === undefined || sessionState.statusName === "inactive" || denominator <= 0)
            return qsTr("Current FPS: - / -")
        return qsTr("Current FPS: %1 / %2")
                .arg(sessionState.currentFpsNum ?? 0).arg(denominator)
    }

    RowLayout {
        id: statusRow
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        spacing: 8

        Flow {
            id: statusFields
            Layout.fillWidth: true
            spacing: 8

            Label {
                visible: text.length > 0
                text: statusBar.sessionState.recordingName === "recording"
                      ? qsTr("Recording")
                      : (statusBar.sessionState.recordingName === "playback" ? qsTr("Playback") : "")
                font.pixelSize: theme.fontSizeCaption
            }
            Label {
                text: qsTr("Frame: %1").arg(statusBar.sessionState.frame ?? 0)
                font.pixelSize: theme.fontSizeCaption
            }
            Label {
                text: statusBar.currentTimeText()
                font.pixelSize: theme.fontSizeCaption
            }
            Label {
                text: statusBar.fpsText()
                font.pixelSize: theme.fontSizeCaption
            }
            Label {
                text: statusBar.movieLengthText()
                font.pixelSize: theme.fontSizeCaption
            }
            Label {
                text: qsTr("Rerecord count: %1").arg(statusBar.sessionState.rerecords ?? 0)
                font.pixelSize: theme.fontSizeCaption
            }
            Label {
                objectName: "hktasStatusLabel"
                visible: text.length > 0
                text: statusBar.hktasStatus && statusBar.hktasStatus.active === true
                      ? (statusBar.hktasStatus.summaryText ?? "")
                      : ""
                color: statusBar.hktasStatus && statusBar.hktasStatus.state !== "ok"
                       ? theme.accent : theme.foreground
                font.pixelSize: theme.fontSizeCaption
            }
            Label {
                visible: text.length > 0
                text: statusBar.screenshotPath
                width: Math.min(implicitWidth, statusFields.width)
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.pixelSize: theme.fontSizeCaption
            }
        }

        SquareButton {
            objectName: "noticesButton"
            text: qsTr("Messages")
            enabled: statusBar.hasNotices
            highlighted: statusBar.hasNotices
            onClicked: statusBar.noticesRequested()
        }
    }
}
