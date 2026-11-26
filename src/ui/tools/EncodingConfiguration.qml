import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Dialogs
import "../.."

Item {
    id: root
    property var backend
    readonly property bool encoding: backend?.state.encodeRunning === true

    function open(surfaceId) {
        if (surfaceId === "encode" && !encoding)
            configuration.open()
    }

    function applyConfig(config) {
        configuration.loaded = false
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
        configuration.loaded = true
    }

    function regenerateOptions() {
        if (!configuration.loaded)
            return
        const video = backend.encodeConfig.videoOptions?.[videoCodec.currentIndex]
        const audio = backend.encodeConfig.audioOptions?.[audioCodec.currentIndex]
        if (!video || !audio)
            return
        ffmpegOptions.text = video.options + (video.bitrate ? " -b:v " + videoBitrate.value + "k" : "")
            + " " + audio.options + (audio.bitrate ? " -b:a " + audioBitrate.value + "k" : "")
    }

    Connections {
        target: root.backend
        function onEncodeConfigChanged() {
            if (configuration.visible)
                root.applyConfig(root.backend.encodeConfig)
        }
        function onConnectedChanged() {
            if (root.backend.connected && configuration.visible)
                root.backend.loadEncodeConfig()
            else if (!root.backend.connected) {
                configuration.loaded = false
                overwriteDialog.close()
            }
        }
        function onEncodeOverwriteRequested(path) {
            overwriteDialog.path = path
            overwriteDialog.open()
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: configuration
        title: qsTr("Encoding configuration")
        modal: true
        width: Math.min(860, Overlay.overlay.width - 24)
        height: Math.min(610, Overlay.overlay.height - 24)
        anchors.centerIn: Overlay.overlay
        standardButtons: Dialog.Ok | Dialog.Cancel
        property bool loaded: false
        readonly property bool editable: loaded && !root.encoding && !!root.backend?.connected

        Binding {
            target: configuration.standardButton(Dialog.Ok)
            property: "enabled"
            value: configuration.editable
        }

        onAboutToShow: {
            loaded = false
            if (root.backend?.connected)
                root.backend.loadEncodeConfig()
        }
        onAccepted: if (editable) root.backend.saveEncodeConfig({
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
        contentItem: ScrollView {
            id: viewport
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: viewport.availableWidth
                enabled: configuration.editable

                FlatGroupBox {
                    Material.roundedScale: Material.NotRounded
                    id: pathBox
                    title: qsTr("Encode file path - you must specify a valid file extension (.mkv, .mp4, etc.)")
                    label: Label {
                        width: pathBox.availableWidth
                        text: pathBox.title
                        wrapMode: Text.Wrap
                        font.pixelSize: theme.fontSizeBody
                    }
                    Layout.fillWidth: true
                    contentItem: RowLayout {
                        SquareTextField { id: encodePath; Layout.fillWidth: true }
                        SquareButton { text: qsTr("Browse..."); onClicked: encodeFileDialog.open() }
                    }
                }

                FlatGroupBox {
                    title: qsTr("Encode codec settings")
                    Layout.fillWidth: true
                    contentItem: GridLayout {
                        columns: 2
                        Label { text: qsTr("Video codec:") }
                        SquareComboBox {
                            id: videoCodec
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            model: [qsTr("H.264"), qsTr("H.265"), qsTr("FFmpeg video codec #1"), qsTr("Ut video codec"), qsTr("raw video")]
                            onCurrentIndexChanged: root.regenerateOptions()
                        }
                        Label { text: qsTr("Video bitrate (kbps):") }
                        EncodeNumber {
                            id: videoBitrate
                            enabled: root.backend?.encodeConfig.videoOptions?.[videoCodec.currentIndex]?.bitrate === true
                            onValueModified: root.regenerateOptions()
                        }
                        Label { text: qsTr("Audio codec:") }
                        SquareComboBox {
                            id: audioCodec
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            model: [qsTr("AAC (Advanced Audio Coding)"), qsTr("Vorbis"), qsTr("FLAC"), qsTr("PCM signed 16-bit little-endian")]
                            onCurrentIndexChanged: root.regenerateOptions()
                        }
                        Label { text: qsTr("Audio bitrate (kbps):") }
                        EncodeNumber {
                            id: audioBitrate
                            enabled: root.backend?.encodeConfig.audioOptions?.[audioCodec.currentIndex]?.bitrate === true
                            onValueModified: root.regenerateOptions()
                        }
                        Label { text: qsTr("ffmpeg options:") }
                        SquareTextField { id: ffmpegOptions; Layout.fillWidth: true }
                    }
                }
                SquareCheckBox {
                    id: customFramerate
                    text: qsTr("Custom framerate")
                }
                RowLayout {
                    Layout.fillWidth: true
                    enabled: customFramerate.checked
                    Label { text: qsTr("Video framerate:") }
                    EncodeNumber { id: framerateNum; from: 1; value: 1; Layout.fillWidth: true }
                    Label { text: qsTr("/") }
                    EncodeNumber { id: framerateDen; from: 1; value: 1; Layout.fillWidth: true }
                }
                SquareCheckBox {
                    id: customResolution
                    text: qsTr("Custom resolution")
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    enabled: customResolution.checked
                    Label { text: qsTr("Video width:") }
                    EncodeNumber { id: videoWidth; from: 1; value: 1 }
                    Label { text: qsTr("Video height:") }
                    EncodeNumber { id: videoHeight; from: 1; value: 1 }
                    Label { text: qsTr("Video filter:") }
                    SquareComboBox {
                        id: videoFilter
                        Layout.fillWidth: true
                        model: [qsTr("Nearest Neighbor"), qsTr("Bilinear"), qsTr("Bicubic")]
                    }
                }
                SquareButton {
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("Save as default")
                    onClicked: root.backend.saveDefaultEncodeConfig(ffmpegOptions.text)
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: overwriteDialog
        property string path
        title: qsTr("File overwrite")
        modal: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(520, Overlay.overlay.width - 24)
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentItem: Label {
            text: qsTr("The encode file %1 does exist. Do you want to overwrite it?").arg(overwriteDialog.path)
            wrapMode: Text.Wrap
        }
        onAccepted: root.backend.toggleEncode(true)
    }

    component EncodeNumber: SquareSpinBox {
        from: 0
        to: 1000000000
        editable: true
    }

    FileDialog {
        id: encodeFileDialog
        title: qsTr("Choose an encode filename")
        fileMode: FileDialog.SaveFile
        options: FileDialog.DontConfirmOverwrite
        onAccepted: encodePath.text = root.backend.localFilePath(selectedFile)
    }
}
