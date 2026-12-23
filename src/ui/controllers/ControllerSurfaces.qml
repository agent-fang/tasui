import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "../.."

Item {
    id: root
    property var backend

    function open(surfaceId) {
        if (surfaceId === "input-mapping") {
            if (!backend || !backend.connected)
                return
            root.selectedRow = -1
            backend.loadInputMappings()
            mappingDialog.open()
        } else if (surfaceId === "controller-inputs") {
            controllerDialog.open()
        }
    }
    property int selectedRow: -1
    readonly property int controllerCount: backend?.connected ? backend.controllerInputs.length : 0
    readonly property bool gameActive: backend?.state.statusName === "active"
    onGameActiveChanged: {
        if (!gameActive)
            controllerDialog.close()
    }
    readonly property bool canEditMapping: backend && backend.connected && backend.state.statusName === "inactive"
    readonly property bool hasMappingSelection: selectedRow >= 0 && selectedRow < mappingRows.count

    Connections {
        target: root.backend
        function onInputMappingKeyCaptured() { keyCapture.close() }
        function onConnectedChanged() {
            if (!root.backend.connected) {
                keyCapture.close()
                mappingDialog.close()
                controllerDialog.close()
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: mappingDialog
        title: qsTr("Input mapping")
        modal: true
        width: Math.min(600, Overlay.overlay.width - 24)
        height: Math.min(700, Overlay.overlay.height - 24)
        anchors.centerIn: Overlay.overlay
        padding: 12
        standardButtons: Dialog.Close

        contentItem: ColumnLayout {
            spacing: 10

            TabBar {
                Material.roundedScale: Material.NotRounded
                id: tabs
                Layout.fillWidth: true
                onCurrentIndexChanged: root.selectedRow = -1
                TabButton { text: qsTr("Hotkeys") }
                TabButton { text: qsTr("Common keys") }
                TabButton { text: qsTr("Misc keys") }
                TabButton { text: qsTr("Flags") }
                TabButton { text: qsTr("Mouse") }
                TabButton { text: qsTr("Controllers") }
            }

            RowLayout {
                Layout.fillWidth: true
                Label { text: qsTr("Hotkey"); Layout.fillWidth: true; font.bold: true }
                Label { text: qsTr("Mapping"); Layout.fillWidth: true; font.bold: true }
            }

            ListView {
                id: mappingRows
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: root.backend?.inputMappings[tabs.currentIndex] ?? []
                ScrollBar.vertical: ScrollBar {}
                delegate: Rectangle {
                    required property int index
                    required property var modelData
                    width: mappingRows.width
                    height: theme.controlHeight
                    color: root.selectedRow === index ? mappingDialog.palette.highlight
                        : (index % 2 ? mappingDialog.palette.alternateBase : mappingDialog.palette.base)
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 6
                        Label {
                            text: root.backend.translateDisplay(modelData.label)
                            color: root.selectedRow === index ? mappingDialog.palette.highlightedText : mappingDialog.palette.text
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            elide: Text.ElideRight
                        }
                        Label {
                            text: root.backend.translateDisplay(modelData.binding)
                            color: root.selectedRow === index ? mappingDialog.palette.highlightedText : mappingDialog.palette.text
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.selectedRow = index
                        onDoubleClicked: {
                            root.selectedRow = index
                            if (root.canEditMapping)
                                keyCapture.open()
                        }
                    }
                }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                visible: text.length > 0
                text: root.backend?.error || (root.canEditMapping ? "" : qsTr("Stop the game to edit input mappings."))
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                enabled: root.canEditMapping && root.hasMappingSelection
                Button { text: qsTr("Assign"); onClicked: keyCapture.open() }
                Button {
                    text: qsTr("Default")
                    onClicked: root.backend.updateInputMapping(tabs.currentIndex - 1, root.selectedRow, "default")
                }
                Button {
                    text: qsTr("Disable")
                    onClicked: root.backend.updateInputMapping(tabs.currentIndex - 1, root.selectedRow, "disable")
                }
            }
        }
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: keyCapture
        title: ""
        modal: true
        width: 240
        height: 120
        anchors.centerIn: Overlay.overlay
        closePolicy: Popup.NoAutoClose
        standardButtons: Dialog.Cancel
        contentItem: Label { text: qsTr("Press a key"); horizontalAlignment: Text.AlignHCenter }
        onOpened: root.backend.beginInputMappingCapture(tabs.currentIndex - 1, root.selectedRow)
        onClosed: root.backend.cancelInputMappingCapture()
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: controllerDialog
        title: qsTr("Controller inputs")
        width: Math.min(760, Overlay.overlay.width - 24)
        height: Math.min(680, Overlay.overlay.height - 24)
        anchors.centerIn: Overlay.overlay
        closePolicy: Popup.CloseOnEscape
        standardButtons: Dialog.Close
        padding: 12

        function connectPanel() {
            if (root.backend?.connected) {
                root.backend.setControllerPanelVisible(true)
                root.backend.loadControllerInputs()
            }
        }

        onAboutToShow: {
            controllerTabs.currentIndex = 0
            connectPanel()
        }
        onAboutToHide: {
            if (root.backend?.connected)
                root.backend.setControllerPanelVisible(false)
            for (let i = 0; i < controllerPages.count; ++i)
                controllerPages.itemAt(i).draft = null
        }

        Timer {
            interval: 100
            repeat: true
            running: controllerDialog.visible && !!root.backend?.connected
            onTriggered: root.backend.loadControllerInputs()
        }

        contentItem: ColumnLayout {
            spacing: 8

            TabBar {
                Material.roundedScale: Material.NotRounded
                id: controllerTabs
                Layout.fillWidth: true
                visible: root.controllerCount > 0
                Repeater {
                    model: root.controllerCount
                    TabButton {
                        required property int index
                        text: qsTr("Controller %1").arg(index + 1)
                    }
                }
            }

            Label {
                visible: root.controllerCount === 0
                text: qsTr("No controllers configured.")
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }

            StackLayout {
                currentIndex: controllerTabs.currentIndex
                Layout.fillWidth: true
                Layout.fillHeight: true
                Repeater {
                    id: controllerPages
                    model: root.controllerCount

                    ScrollView {
                        id: page
                        required property int index
                        readonly property var snapshot: root.backend.controllerInputs[index]
                        readonly property bool editable: !!snapshot?.editable && root.gameActive
                                                         && root.backend.state.recordingName !== "playback" && controllerDialog.visible
                        readonly property var displayed: draft ?? (editable && root.backend.state.paused
                                                                    ? snapshot?.override : null) ?? snapshot
                        property var draft: null
                        contentWidth: availableWidth
                        clip: true

                        onEditableChanged: if (!editable) draft = null
                        onSnapshotChanged: {
                            if (draft && snapshot?.override
                                    && draft.buttons === snapshot.override.buttons
                                    && draft.axes.every((value, axis) => value === snapshot.override.axes[axis]))
                                draft = null
                        }

                        Connections {
                            target: root.backend
                            function onErrorChanged() { if (root.backend.error) page.draft = null }
                        }

                        function setAxes(first, x, y) {
                            if (!editable)
                                return
                            const previous = draft ?? snapshot.override ?? snapshot
                            const axes = previous.axes.slice()
                            axes[first] = x
                            if (y !== undefined)
                                axes[first + 1] = y
                            submit(axes, previous.buttons)
                        }

                        function setButton(bit, checked) {
                            if (!editable)
                                return
                            const previous = draft ?? snapshot.override ?? snapshot
                            const mask = 1 << bit
                            submit(previous.axes, checked ? previous.buttons | mask : previous.buttons & ~mask)
                        }

                        function submit(axes, buttons) {
                            draft = {axes, buttons}
                            root.backend.setControllerInputs(index, draft)
                        }

                        GridLayout {
                            width: page.availableWidth
                            columns: width >= 600 ? 2 : 1
                            columnSpacing: 10
                            rowSpacing: 10

                            Stick {
                                title: qsTr("Left Stick")
                                interactive: page.editable
                                xAxis: page.displayed?.axes[0] ?? 0
                                yAxis: page.displayed?.axes[1] ?? 0
                                onXEdited: value => page.setAxes(0, value)
                                onYEdited: value => page.setAxes(1, value)
                                onAxesEdited: (x, y) => page.setAxes(0, x, y)
                            }

                            Stick {
                                title: qsTr("Right Stick")
                                interactive: page.editable
                                xAxis: page.displayed?.axes[2] ?? 0
                                yAxis: page.displayed?.axes[3] ?? 0
                                onXEdited: value => page.setAxes(2, value)
                                onYEdited: value => page.setAxes(3, value)
                                onAxesEdited: (x, y) => page.setAxes(2, x, y)
                            }

                            FlatGroupBox {
                                title: qsTr("Triggers")
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignTop
                                contentItem: ColumnLayout {
                                    Trigger {
                                        title: qsTr("Left Trigger")
                                        interactive: page.editable
                                        axis: page.displayed?.axes[4] ?? 0
                                        onAxisEdited: value => page.setAxes(4, value)
                                    }
                                    Trigger {
                                        title: qsTr("Right Trigger")
                                        interactive: page.editable
                                        axis: page.displayed?.axes[5] ?? 0
                                        onAxisEdited: value => page.setAxes(5, value)
                                    }
                                }
                            }

                            FlatGroupBox {
                                title: qsTr("Buttons")
                                Layout.fillWidth: true
                                contentItem: GridLayout {
                                    columns: 4
                                    Repeater {
                                        model: [
                                            {label: qsTr("A"), bit: 0, row: 0, column: 0, span: 1},
                                            {label: qsTr("B"), bit: 1, row: 0, column: 1, span: 1},
                                            {label: qsTr("X"), bit: 2, row: 0, column: 2, span: 1},
                                            {label: qsTr("Y"), bit: 3, row: 0, column: 3, span: 1},
                                            {label: qsTr("Left button"), bit: 9, row: 1, column: 0, span: 2},
                                            {label: qsTr("Right button"), bit: 10, row: 1, column: 2, span: 2},
                                            {label: qsTr("Left stick"), bit: 7, row: 2, column: 0, span: 2},
                                            {label: qsTr("Right stick"), bit: 8, row: 2, column: 2, span: 2},
                                            {label: qsTr("Back"), bit: 4, row: 3, column: 0, span: 1},
                                            {label: qsTr("Guide"), bit: 5, row: 3, column: 1, span: 2},
                                            {label: qsTr("Start"), bit: 6, row: 3, column: 3, span: 1},
                                            {label: qsTr("Up"), bit: 11, row: 4, column: 1, span: 2},
                                            {label: qsTr("Left"), bit: 13, row: 5, column: 0, span: 2},
                                            {label: qsTr("Right"), bit: 14, row: 5, column: 2, span: 2},
                                            {label: qsTr("Down"), bit: 12, row: 6, column: 1, span: 2},
                                        ]
                                        SquareCheckBox {
                                            required property var modelData
                                            Layout.row: modelData.row
                                            Layout.column: modelData.column
                                            Layout.columnSpan: modelData.span
                                            text: modelData.label
                                            checked: ((page.displayed?.buttons ?? 0) & (1 << modelData.bit)) !== 0
                                            enabled: page.editable
                                            onToggled: page.setButton(modelData.bit, checked)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component AxisValue: SquareSpinBox {
        from: -32768
        to: 32767
        editable: true
        Layout.fillWidth: true
    }

    component Stick: FlatGroupBox {
        id: stick
        required property bool interactive
        required property int xAxis
        required property int yAxis
        signal xEdited(int axis)
        signal yEdited(int axis)
        signal axesEdited(int x, int y)
        Layout.fillWidth: true
        contentItem: ColumnLayout {
            RowLayout {
                Layout.fillWidth: true
                Label { text: qsTr("X:") }
                AxisValue {
                    value: stick.xAxis
                    enabled: stick.interactive
                    onValueModified: stick.xEdited(value)
                }
                Label { text: qsTr("Y:") }
                AxisValue {
                    value: stick.yAxis
                    enabled: stick.interactive
                    onValueModified: stick.yEdited(value)
                }
            }

            Rectangle {
                id: pad
                Layout.fillWidth: true
                implicitHeight: 160
                color: "transparent"
                border.color: theme.border
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 1
                    height: parent.height
                    color: theme.border
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 1
                    color: theme.border
                }
                Rectangle {
                    width: 10
                    height: 10
                    radius: 5
                    color: theme.accent
                    x: (stick.xAxis + 32768) * (pad.width - width) / 65535
                    y: (stick.yAxis + 32768) * (pad.height - height) / 65535
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: stick.interactive
                    preventStealing: true
                    function updateAxes(mouse) {
                        const x = Math.max(-32768, Math.min(32767, Math.round(mouse.x / width * 65535) - 32768))
                        const y = Math.max(-32768, Math.min(32767, Math.round(mouse.y / height * 65535) - 32768))
                        stick.axesEdited(x, y)
                    }
                    onPressed: mouse => updateAxes(mouse)
                    onPositionChanged: mouse => { if (pressed) updateAxes(mouse) }
                }
            }
        }
    }

    component Trigger: FlatGroupBox {
        id: trigger
        required property bool interactive
        required property int axis
        signal axisEdited(int axis)
        Layout.fillWidth: true
        contentItem: RowLayout {
            Slider {
                Layout.fillWidth: true
                from: -32768
                to: 32767
                value: trigger.axis
                enabled: trigger.interactive
                onMoved: trigger.axisEdited(Math.round(value))
            }
            AxisValue {
                Layout.fillWidth: false
                value: trigger.axis
                enabled: trigger.interactive
                onValueModified: trigger.axisEdited(value)
            }
        }
    }
}
