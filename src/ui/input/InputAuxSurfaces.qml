import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    property var backend
    property int frameNumber: backend && backend.state ? (backend.state.frame ?? 0) : 0
    property int selectedFrameEvent: -1
    readonly property var eventTypeLabels: [
        qsTr("Key"), qsTr("Mouse Button"),
        qsTr("Joy1 Button"), qsTr("Joy1 Axis"),
        qsTr("Joy2 Button"), qsTr("Joy2 Axis"),
        qsTr("Joy3 Button"), qsTr("Joy3 Axis"),
        qsTr("Joy4 Button"), qsTr("Joy4 Axis")
    ]
    readonly property var eventTypeValues: [0, 5, 15, 16, 17, 18, 19, 20, 21, 22]

    function frameEventsTitle(frame) {
        return qsTr("Edit Frame %1 Events").replace("%1", frame)
    }

    function open(surfaceId) {
        if (surfaceId === "annotations")
            annotationsDialog.open()
        else if (surfaceId === "input-events")
            frameEventsDialog.open()
        else if (surfaceId === "analog-inputs") {
            if (backend && backend.requestAvailableInputs)
                backend.requestAvailableInputs()
            analogInputsDialog.open()
        } else if (surfaceId === "movie-change-log")
            changeLogDialog.open()
    }
    Connections {
        target: root.backend
        function onMovieAnnotationsChanged() {
            annotationEditor.text = root.backend.movieAnnotations
        }
    }


    Dialog {
        id: annotationsDialog
        parent: root
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        width: 800
        height: 400
        title: qsTr("Annotations")
        standardButtons: Dialog.Save | Dialog.Cancel

        onOpened: root.backend.loadAnnotations()
        onAccepted: root.backend.saveAnnotations(annotationEditor.text)

        contentItem: ColumnLayout {
            TextArea {
                id: annotationEditor
                Layout.fillWidth: true
                Layout.fillHeight: true
                wrapMode: TextEdit.NoWrap
            }
        }
    }

    Dialog {
        id: frameEventsDialog
        parent: root
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        width: 640
        height: 420
        title: root.frameEventsTitle(root.frameNumber)
        onOpened: {
            root.selectedFrameEvent = -1
            root.backend.loadFrameEvents(root.frameNumber)
        }
        onAccepted: root.backend.saveFrameEvents(root.frameNumber)
        standardButtons: Dialog.Save | Dialog.Cancel

        contentItem: ColumnLayout {
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    model: [qsTr("Type"), qsTr("Which"), qsTr("Value")]
                    delegate: Label {
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: frameEventsView.width / 3
                        text: modelData
                        padding: 8
                        font.bold: true
                    }
                }
            }

            ListView {
                id: frameEventsView
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: root.backend ? root.backend.frameEvents : []
                delegate: RowLayout {
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    spacing: 4
                    ComboBox {
                        Layout.fillWidth: true
                        model: root.eventTypeLabels
                        currentIndex: Math.max(0, root.eventTypeValues.indexOf(modelData.type))
                        onActivated: {
                            root.selectedFrameEvent = index
                            root.backend.setFrameEvent(index, "type", root.eventTypeValues[currentIndex])
                        }
                    }
                    SpinBox {
                        Layout.fillWidth: true
                        from: 0
                        to: 2147483647
                        value: modelData.which
                        editable: true
                        onValueModified: {
                            root.selectedFrameEvent = index
                            root.backend.setFrameEvent(index, "which", value)
                        }
                    }
                    SpinBox {
                        Layout.fillWidth: true
                        from: -2147483648
                        to: 2147483647
                        value: modelData.value
                        editable: true
                        onValueModified: {
                            root.selectedFrameEvent = index
                            root.backend.setFrameEvent(index, "value", value)
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Button {
                    text: root.selectedFrameEvent < 0 ? qsTr("New Input") : qsTr("Duplicate Inputs")
                    onClicked: root.backend.addFrameEvent(root.selectedFrameEvent)
                }
                Button {
                    text: qsTr("Remove Input")
                    enabled: root.selectedFrameEvent >= 0
                    onClicked: {
                        root.backend.removeFrameEvent(root.selectedFrameEvent)
                        root.selectedFrameEvent = -1
                    }
                }
                Button { text: qsTr("Clear Inputs"); onClicked: root.backend.clearFrameEvents() }
                Item { Layout.fillWidth: true }
            }
        }
    }

    Dialog {
        id: analogInputsDialog
        parent: root
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        width: 400
        height: 600
        title: qsTr("Analog Inputs")

        contentItem: ColumnLayout {
            spacing: 6
            Label {
                Layout.fillWidth: true
                text: qsTr("Drag and Drop into input editor to add column")
                wrapMode: Text.WordWrap
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: root.backend && root.backend.availableInputs
                       ? root.backend.availableInputs.filter(function(input) {
                             return [0, 5, 10, 15, 17, 19, 21].indexOf(input.type) < 0
                         }) : []
                delegate: ItemDelegate {
                    required property var modelData
                    width: ListView.view.width
                    text: modelData.description
                    onClicked: {
                        root.backend.addColumn(modelData.type, modelData.which, modelData.description)
                        analogInputsDialog.close()
                    }
                }
            }
        }
    }

    Dialog {
        id: changeLogDialog
        parent: root
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        width: 300
        height: 500
        title: qsTr("Movie Change Log")
        onOpened: root.backend.loadChangeLog()

        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                text: qsTr("Action")
                font.bold: true
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: root.backend ? root.backend.changeLogEntries : []
                currentIndex: root.backend ? root.backend.changeLogIndex : 0
                delegate: ItemDelegate {
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    text: modelData
                    highlighted: root.backend && index === root.backend.changeLogIndex
                    onClicked: root.backend.moveChangeLog(index)
                }
            }
        }
        Timer {
            interval: 1000
            repeat: true
            running: changeLogDialog.visible
            onTriggered: root.backend.loadChangeLog()
        }
    }
}
