import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../.."

Item {
    id: root

    property var backend
    property int frameNumber: -1
    readonly property bool online: !!backend && backend.connected
    readonly property real dialogWidth: Math.max(0, width - 24)
    readonly property real dialogHeight: Math.max(0, height - 24)
    readonly property string analogMime: "application/x-tasui-input-column"
    readonly property var analogTypes: [1, 2, 3, 11, 12, 13, 14, 16, 18, 20, 22]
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

    function canEditEvents(frame) {
        if (!online)
            return false
        const state = backend.state
        return frame >= (state.frame ?? 0) && frame < (state.movieFrames ?? 0)
    }

    function addDraggedColumn(event) {
        const source = event.source
        if (source && source.analogColumn && analogInputsDialog.visible) {
            analogInputsDialog.add(source.analogColumn)
            event.acceptProposedAction()
        }
    }

    function open(surfaceId) {
        if (surfaceId === "annotations")
            annotationsDialog.open()
        else if (surfaceId === "input-events")
            frameEventsDialog.showFrame(frameNumber)
        else if (surfaceId === "analog-inputs") {
            backend.requestAvailableInputs()
            analogInputsDialog.open()
        } else if (surfaceId === "movie-change-log")
            changeLogDialog.open()
    }

    Connections {
        target: root.backend
        function onConnectedChanged() {
            if (!root.online) {
                annotationsDialog.close()
                frameEventsDialog.close()
                analogInputsDialog.close()
                changeLogDialog.close()
            }
        }
    }

    component DraftDialog: Dialog {
        Material.roundedScale: Material.NotRounded
        id: draft
        property int generation: 0
        property bool loaded: false
        property bool saving: false
        property bool writable: root.online
        property string errorText: ""

        signal saveRequested()

        parent: root
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        modal: true
        closePolicy: saving ? Popup.NoAutoClose : Popup.CloseOnEscape
        onClosed: ++generation

        function begin() {
            ++generation
            loaded = false
            saving = false
            errorText = ""
            return generation
        }

        footer: ColumnLayout {
            Label {
                Layout.fillWidth: true
                Layout.leftMargin: draft.padding
                Layout.rightMargin: draft.padding
                visible: draft.errorText.length > 0
                text: draft.errorText
                wrapMode: Text.Wrap
                font.pixelSize: theme.fontSizeBody
            }
            DialogButtonBox {
                id: buttons
                Layout.fillWidth: true
                standardButtons: DialogButtonBox.Save | DialogButtonBox.Cancel
                onAccepted: draft.saveRequested()
                onRejected: draft.reject()

                Binding {
                    target: buttons.standardButton(DialogButtonBox.Save)
                    property: "enabled"
                    value: draft.loaded && draft.writable && !draft.saving
                }
                Binding {
                    target: buttons.standardButton(DialogButtonBox.Cancel)
                    property: "enabled"
                    value: !draft.saving
                }
            }
        }
    }


    DraftDialog {
        id: annotationsDialog
        width: Math.min(800, root.dialogWidth)
        height: Math.min(400, root.dialogHeight)
        title: qsTr("Annotations")

        onOpened: {
            const generation = begin()
            annotationEditor.clear()
            root.backend.loadAnnotations(function(result, error) {
                if (generation !== annotationsDialog.generation)
                    return
                annotationsDialog.errorText = error || ""
                if (!error) {
                    annotationEditor.text = result.text ?? ""
                    annotationsDialog.loaded = true
                }
            })
        }
        onSaveRequested: {
            if (!loaded || !writable || saving)
                return
            const generation = annotationsDialog.generation
            saving = true
            errorText = ""
            root.backend.saveAnnotations(annotationEditor.text, function(result, error) {
                if (generation !== annotationsDialog.generation)
                    return
                annotationsDialog.saving = false
                annotationsDialog.errorText = error || ""
                if (!error)
                    annotationsDialog.accept()
            })
        }

        contentItem: ScrollView {
            SquareTextArea {
                id: annotationEditor
                Accessible.name: annotationsDialog.title
                enabled: annotationsDialog.loaded && !annotationsDialog.saving
                wrapMode: TextEdit.NoWrap
                font.pixelSize: theme.fontSizeBody
            }
        }
    }

    DraftDialog {
        id: frameEventsDialog
        property int targetFrame: -1
        property int selectionStart: -1
        property int selectionEnd: -1
        property var choices: ({})
        property var draftEvents: []
        readonly property bool editable: loaded && writable && !saving

        width: Math.min(640, root.dialogWidth)
        height: Math.min(420, root.dialogHeight)
        title: root.frameEventsTitle(targetFrame)
        writable: root.canEditEvents(targetFrame)

        function resetSelection() {
            selectionStart = -1
            selectionEnd = -1
        }

        function selectRow(index, extend) {
            if (!extend || selectionStart < 0)
                selectionStart = index
            selectionEnd = index
            frameEventsView.currentIndex = index
            frameEventsView.forceActiveFocus()
        }

        function firstSelected() { return Math.min(selectionStart, selectionEnd) }
        function lastSelected() { return Math.max(selectionStart, selectionEnd) }

        function showFrame(frame) {
            if (!root.canEditEvents(frame))
                return
            targetFrame = frame
            const generation = begin()
            resetSelection()
            draftEvents = []
            choices = ({})
            open()
            root.backend.loadFrameEvents(frame, function(result, error) {
                if (generation !== frameEventsDialog.generation)
                    return
                frameEventsDialog.errorText = error || ""
                if (!error && result.frame === frameEventsDialog.targetFrame) {
                    frameEventsDialog.choices = result.choices
                    frameEventsDialog.draftEvents = result.events
                    frameEventsDialog.loaded = true
                }
            })
        }

        function setEvent(index, patch) {
            const rows = draftEvents.slice()
            rows[index] = Object.assign({}, rows[index], patch)
            draftEvents = rows
        }

        function labeledChoices(type) {
            const rows = choices[type] ?? []
            return rows.map(input => ({which: input.which, text: root.backend.inputDisplayName(input)}))
        }

        onSaveRequested: {
            if (!editable)
                return
            const generation = frameEventsDialog.generation
            saving = true
            errorText = ""
            root.backend.saveFrameEvents(targetFrame, draftEvents, function(result, error) {
                if (generation !== frameEventsDialog.generation)
                    return
                frameEventsDialog.saving = false
                frameEventsDialog.errorText = error || ""
                if (!error)
                    frameEventsDialog.accept()
            })
        }

        contentItem: ColumnLayout {
            spacing: 8
            enabled: frameEventsDialog.editable

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: [qsTr("Type"), qsTr("Which"), qsTr("Value")]
                    delegate: Label {
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        text: modelData
                        font.pixelSize: theme.fontSizeBody
                        font.bold: true
                    }
                }
            }

            ListView {
                id: frameEventsView
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                activeFocusOnTab: true
                Keys.onUpPressed: event => {
                    if (count)
                        frameEventsDialog.selectRow(Math.max(0, currentIndex - 1), event.modifiers & Qt.ShiftModifier)
                }
                Keys.onDownPressed: event => {
                    if (count)
                        frameEventsDialog.selectRow(Math.min(count - 1, currentIndex + 1), event.modifiers & Qt.ShiftModifier)
                }
                model: frameEventsDialog.draftEvents
                delegate: Rectangle {
                    id: eventRow
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    implicitHeight: theme.controlHeight
                    readonly property bool selected: index >= frameEventsDialog.firstSelected()
                                                     && index <= frameEventsDialog.lastSelected()
                    color: selected ? theme.selection : "transparent"
                    TapHandler {
                        acceptedModifiers: Qt.NoModifier
                        onTapped: frameEventsDialog.selectRow(eventRow.index, false)
                    }
                    TapHandler {
                        acceptedModifiers: Qt.ShiftModifier
                        onTapped: frameEventsDialog.selectRow(eventRow.index, true)
                    }

                    RowLayout {
                        anchors.fill: parent
                        spacing: 4
                        SquareComboBox {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            model: root.eventTypeLabels
                            currentIndex: root.eventTypeValues.indexOf(eventRow.modelData.type)
                            onActivated: {
                                const type = root.eventTypeValues[currentIndex]
                                const candidates = frameEventsDialog.choices[type] ?? []
                                const same = candidates.some(input => input.which === eventRow.modelData.which)
                                frameEventsDialog.selectRow(eventRow.index, false)
                                frameEventsDialog.setEvent(eventRow.index,
                                    {type: type, which: same ? eventRow.modelData.which : (candidates[0]?.which ?? 0)})
                            }
                        }
                        SquareComboBox {
                            id: whichChoice
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            model: frameEventsDialog.labeledChoices(eventRow.modelData.type)
                            textRole: "text"
                            valueRole: "which"
                            currentIndex: indexOfValue(eventRow.modelData.which)
                            Binding {
                                target: whichChoice.contentItem
                                property: "textFormat"
                                value: Text.PlainText
                            }
                            onActivated: {
                                frameEventsDialog.selectRow(eventRow.index, false)
                                frameEventsDialog.setEvent(eventRow.index, {which: currentValue})
                            }
                        }
                        SquareSpinBox {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            from: -2147483648
                            to: 2147483647
                            value: eventRow.modelData.value
                            editable: true
                            onValueModified: {
                                frameEventsDialog.selectRow(eventRow.index, false)
                                frameEventsDialog.setEvent(eventRow.index, {value: value})
                            }
                        }
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 4
                SquareButton {
                    text: frameEventsDialog.selectionStart < 0 ? qsTr("New Input") : qsTr("Duplicate Inputs")
                    onClicked: {
                        const rows = frameEventsDialog.draftEvents
                        const key = frameEventsDialog.choices[0]?.[0]?.which ?? 0
                        frameEventsDialog.draftEvents = frameEventsDialog.selectionStart < 0
                            ? rows.concat([{type: 0, which: key, value: 0}])
                            : rows.concat(rows.slice(frameEventsDialog.firstSelected(), frameEventsDialog.lastSelected() + 1))
                    }
                }
                SquareButton {
                    text: qsTr("Remove Input")
                    enabled: frameEventsDialog.selectionStart >= 0
                    onClicked: {
                        const rows = frameEventsDialog.draftEvents.slice()
                        const first = frameEventsDialog.firstSelected()
                        rows.splice(first, frameEventsDialog.lastSelected() - first + 1)
                        frameEventsDialog.draftEvents = rows
                        frameEventsDialog.resetSelection()
                    }
                }
                SquareButton {
                    text: qsTr("Clear Inputs")
                    enabled: frameEventsView.count > 0
                    onClicked: {
                        frameEventsDialog.draftEvents = []
                        frameEventsDialog.resetSelection()
                    }
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: analogInputsDialog
        property bool saving: false
        property int generation: 0
        property string errorText: ""
        readonly property var items: {
            const entries = root.backend ? (root.backend.availableInputs ?? []) : []
            const seen = new Set()
            return entries.filter(function(input) {
                const key = input.type + ":" + input.which
                if (!root.analogTypes.includes(input.type) || seen.has(key))
                    return false
                seen.add(key)
                return true
            })
        }

        function add(input) {
            if (saving || !root.online)
                return
            const generation = analogInputsDialog.generation
            saving = true
            errorText = ""
            root.backend.addColumn(input.type, input.which, input.description, function(result, error) {
                if (generation !== analogInputsDialog.generation)
                    return
                analogInputsDialog.saving = false
                analogInputsDialog.errorText = error || ""
                if (!error)
                    analogInputsDialog.close()
            })
        }

        onOpened: {
            ++generation
            saving = false
            errorText = ""
        }
        onClosed: ++generation
        parent: root
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        width: Math.min(400, root.dialogWidth)
        height: Math.min(600, root.dialogHeight)
        title: qsTr("Analog Inputs")

        contentItem: ColumnLayout {
            spacing: 6
            Label {
                Layout.fillWidth: true
                text: qsTr("Drag and Drop into input editor to add column")
                wrapMode: Text.WordWrap
                font.pixelSize: theme.fontSizeBody
            }
            Label {
                Layout.fillWidth: true
                visible: analogInputsDialog.errorText.length > 0
                text: analogInputsDialog.errorText
                wrapMode: Text.Wrap
                font.pixelSize: theme.fontSizeBody
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: analogInputsDialog.items
                delegate: ItemDelegate {
                    id: analogRow
                    required property var modelData
                    readonly property var analogColumn: modelData
                    width: ListView.view.width
                    enabled: !analogInputsDialog.saving && root.online
                    text: root.backend.inputDisplayName(modelData)
                    font.pixelSize: theme.fontSizeBody
                    onClicked: analogInputsDialog.add(modelData)

                    Drag.keys: [root.analogMime]
                    Drag.supportedActions: Qt.CopyAction
                    Drag.proposedAction: Qt.CopyAction
                    Drag.hotSpot.x: analogDrag.centroid.position.x
                    Drag.hotSpot.y: analogDrag.centroid.position.y
                    DragHandler {
                        id: analogDrag
                        target: null
                        onActiveChanged: {
                            if (active)
                                analogRow.Drag.active = true
                            else if (analogRow.Drag.active)
                                analogRow.Drag.drop()
                        }
                    }
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: changeLogDialog
        parent: root
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        width: Math.min(300, root.dialogWidth)
        height: Math.min(500, root.dialogHeight)
        title: qsTr("Movie Change Log")
        onOpened: root.backend.loadChangeLog()

        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                text: qsTr("Action")
                font.pixelSize: theme.fontSizeBody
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
                    font.pixelSize: theme.fontSizeBody
                    highlighted: root.backend && index === root.backend.changeLogIndex
                    onClicked: root.backend.moveChangeLog(index)
                }
            }
        }
        Timer {
            interval: 1000
            repeat: true
            running: changeLogDialog.visible && root.online
            onTriggered: root.backend.loadChangeLog()
        }
    }
}
