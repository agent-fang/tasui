import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Item {
    id: root
    property var backend
    function open(surfaceId) {
        if (surfaceId === "encode") configuration.open()
    }

    function applyConfig(config) {
        encodePath.text = config.path ?? ""
        videoCodec.currentIndex = config.videoCodec ?? 0
        videoBitrate.value = config.videoBitrate ?? 0
        audioCodec.currentIndex = config.audioCodec ?? 0
        audioBitrate.value = config.audioBitrate ?? 0
        ffmpegOptions.text = config.ffmpegOptions ?? ""
        customFramerate.checked = config.customFramerate ?? false
        framerateNum.value = config.framerateNum || 0
        framerateDen.value = config.framerateDen || 1
        customResolution.checked = config.customResolution ?? false
        videoWidth.value = config.width || 1
        videoHeight.value = config.height || 1
        videoFilter.currentIndex = config.videoFilter ?? 0
    }

    Connections {
        target: root.backend
        function onEncodeConfigChanged() {
            root.applyConfig(root.backend.encodeConfig)
        }
    }

    Dialog {
        id: configuration
        title: qsTr("Encoding configuration")
        modal: true
        width: 860; height: 610
        anchors.centerIn: parent
        standardButtons: Dialog.Ok | Dialog.Cancel
        onOpened: root.backend.loadEncodeConfig()
        onAccepted: root.backend.saveEncodeConfig({
            path: encodePath.text,
            videoCodec: videoCodec.currentIndex,
            videoBitrate: videoBitrate.value,
            audioCodec: audioCodec.currentIndex,
            audioBitrate: audioBitrate.value,
            ffmpegOptions: ffmpegOptions.text,
            customFramerate: customFramerate.checked,
            framerateNum: framerateNum.value,
            framerateDen: framerateDen.value,
            customResolution: customResolution.checked,
            width: videoWidth.value,
            height: videoHeight.value,
            videoFilter: videoFilter.currentIndex
        })
        contentItem: ColumnLayout {
            GroupBox {
                title: qsTr("Encode file path - you must specify a valid file extension (.mkv, .mp4, etc.)")
                Layout.fillWidth: true
                RowLayout {
                    TextField { id: encodePath; Layout.fillWidth: true; text: "" }
                    Button { text: qsTr("Browse..."); onClicked: encodeFileDialog.open() }
                }
            }
            GroupBox {
                title: qsTr("Encode codec settings")
                Layout.fillWidth: true
                GridLayout {
                    columns: 4
                    Label { text: qsTr("Video codec:") }
                    ComboBox { id: videoCodec; Layout.fillWidth: true; model: [qsTr("H.264"), qsTr("H.265"), qsTr("FFmpeg video codec #1"), qsTr("Ut video codec"), qsTr("raw video")] }
                    Label { text: qsTr("Video bitrate (kbps):") }
                    SpinBox { id: videoBitrate; from: 0; to: 1000000000 }
                    Label { text: qsTr("Audio codec:") }
                    ComboBox { id: audioCodec; Layout.fillWidth: true; model: [qsTr("AAC (Advanced Audio Coding)"), qsTr("Vorbis"), qsTr("FLAC"), qsTr("PCM signed 16-bit little-endian")] }
                    Label { text: qsTr("Audio bitrate (kbps):") }
                    SpinBox { id: audioBitrate; from: 0; to: 1000000000 }
                    Label { text: qsTr("ffmpeg options:") }
                    TextField { id: ffmpegOptions; Layout.columnSpan: 3; Layout.fillWidth: true }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                CheckBox {
                    id: customFramerate
                    text: qsTr("Custom framerate")
                }
                RowLayout {
                    Layout.fillWidth: true
                    enabled: customFramerate.checked
                    Label { text: qsTr("Video framerate:") }
                    SpinBox { id: framerateNum; from: 0; to: 1000000000 }
                    Label { text: qsTr("/") }
                    SpinBox { id: framerateDen; from: 1; to: 1000000000; value: 1 }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                CheckBox {
                    id: customResolution
                    text: qsTr("Custom resolution")
                }
                GridLayout {
                    columns: 4
                    enabled: customResolution.checked
                    Label { text: qsTr("Video width:") }
                    SpinBox { id: videoWidth; from: 1; to: 1000000000; value: 1 }
                    Label { text: qsTr("Video height:") }
                    SpinBox { id: videoHeight; from: 1; to: 1000000000; value: 1 }
                    Label { text: qsTr("Video filter:") }
                    ComboBox { id: videoFilter; Layout.columnSpan: 3; Layout.fillWidth: true; model: [qsTr("Nearest Neighbor"), qsTr("Bilinear"), qsTr("Bicubic")] }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                Button { text: qsTr("Save as default"); onClicked: root.backend.saveDefaultEncodeConfig(ffmpegOptions.text) }
            }
        }
    }

    FileDialog {
        id: encodeFileDialog
        title: qsTr("Choose an encode filename")
        fileMode: FileDialog.SaveFile
        currentFile: encodePath.text
        onAccepted: encodePath.text = selectedFile.toLocalFile()
    }
}
