import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: statusBar

    property var sessionState
    property string screenshotPath

    implicitHeight: 28
    border.width: 0
    color: theme.background

    function currentTimeText() {
        if (sessionState.status === undefined || sessionState.status === 0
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
        if (sessionState.status === undefined || sessionState.status === 0 || denominator <= 0)
            return qsTr("Current FPS: - / -")
        return qsTr("Current FPS: %1 / %2")
                .arg(sessionState.currentFpsNum ?? 0).arg(denominator)
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        spacing: 16

        Label {
            text: statusBar.sessionState.recording === 1
                  ? qsTr("Recording")
                  : (statusBar.sessionState.recording === 2 ? qsTr("Playback") : "")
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
        Item { Layout.fillWidth: true }
        Label {
            text: statusBar.screenshotPath
            elide: Text.ElideMiddle
            Layout.maximumWidth: 500
            font.pixelSize: theme.fontSizeCaption
        }
    }
}
