import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    property var backend

    function open(surfaceId) {
        if (surfaceId === "inputmapping" || surfaceId === "input-mapping") {
            if (!backend || !backend.connected)
                return
            root.selectedRow = -1
            backend.loadInputMappings()
            mappingDialog.open()
        } else if (surfaceId === "controller" || surfaceId === "controller-inputs") {
            if (backend && backend.connected)
                backend.loadControllerInputs()
            controllerDialog.open()
        }
    }
    property int selectedRow: -1
    readonly property bool canEditMapping: backend && backend.connected && backend.state.status === 0
    readonly property bool hasMappingSelection: selectedRow >= 0 && selectedRow < mappingRows.count

    Connections {
        target: root.backend
        function onInputMappingKeyCaptured() { keyCapture.close() }
        function onConnectedChanged() {
            if (!root.backend.connected) {
                keyCapture.close()
                mappingDialog.close()
            }
        }
    }

    Dialog {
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
                    height: 28
                    color: root.selectedRow === index ? mappingDialog.palette.highlight
                        : (index % 2 ? mappingDialog.palette.alternateBase : mappingDialog.palette.base)
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 6
                        Label {
                            text: qsTranslate("tasui", modelData.label)
                            color: root.selectedRow === index ? mappingDialog.palette.highlightedText : mappingDialog.palette.text
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            elide: Text.ElideRight
                        }
                        Label {
                            text: modelData.binding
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
        id: controllerDialog
        title: qsTr("Controller inputs")
        modal: true
        width: 760
        height: 680
        anchors.centerIn: Overlay.overlay
        padding: 12

        contentItem: ColumnLayout {
            spacing: 8
            TabBar {
                id: controllerTabs
                Layout.fillWidth: true
                Repeater {
                    model: 4
                    TabButton { required property int index; text: qsTr("Controller %1").arg(index + 1) }
                }
            }
            StackLayout {
                currentIndex: controllerTabs.currentIndex
                Layout.fillWidth: true
                Layout.fillHeight: true
                Repeater { id: controllerPages
                    model: 4
                    Item {
                        id: controllerPage
                        required property int index
                        property int leftX: 0
                        property int leftY: 0
                        property int rightX: 0
                        property int rightY: 0
                        property int leftTrigger: 0
                        property int buttonMask: 0
                        function loadFromBackend() {
                            if (!root.backend || root.backend.controllerInputs.length <= index)
                                return
                            var state = root.backend.controllerInputs[index]
                            if (!state || !state.axes || state.axes.length !== 6)
                                return
                            leftX = state.axes[0]
                            leftY = state.axes[1]
                            rightX = state.axes[2]
                            rightY = state.axes[3]
                            leftTrigger = state.axes[4]
                            rightTrigger = state.axes[5]
                            buttonMask = state.buttons
                        }
                        function setButton(bit, pressed) {
                            buttonMask = pressed ? (buttonMask | (1 << bit)) : (buttonMask & ~(1 << bit))
                        }
                        Component.onCompleted: loadFromBackend()
                        Connections {
                            target: root.backend
                            function onControllerInputsChanged() { controllerPage.loadFromBackend() }
                        }
                        property int rightTrigger: 0

                        GridLayout {
                            anchors.fill: parent
                            columns: 2
                            columnSpacing: 10
                            rowSpacing: 10

                            GroupBox {
                                title: qsTr("Left Stick")
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                ColumnLayout {
                                    anchors.fill: parent
                                    RowLayout {
                                        Label { text: qsTr("X:") }
                                        SpinBox {
                                            from: -32768; to: 32767
                                            value: controllerPage.leftX
                                            onValueChanged: controllerPage.leftX = value
                                        }
                                        Label { text: qsTr("Y:") }
                                        SpinBox {
                                            from: -32768; to: 32767
                                            value: controllerPage.leftY
                                            onValueChanged: controllerPage.leftY = value
                                        }
                                    }
                                    AxisPad {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        xAxis: controllerPage.leftX
                                        yAxis: controllerPage.leftY
                                        onAxesChanged: {
                                            controllerPage.leftX = xAxis
                                            controllerPage.leftY = yAxis
                                        }
                                    }
                                }
                            }
                            GroupBox {
                                title: qsTr("Right Stick")
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                ColumnLayout {
                                    anchors.fill: parent
                                    RowLayout {
                                        Label { text: qsTr("X:") }
                                        SpinBox {
                                            from: -32768; to: 32767
                                            value: controllerPage.rightX
                                            onValueChanged: controllerPage.rightX = value
                                        }
                                        Label { text: qsTr("Y:") }
                                        SpinBox {
                                            from: -32768; to: 32767
                                            value: controllerPage.rightY
                                            onValueChanged: controllerPage.rightY = value
                                        }
                                    }
                                    AxisPad {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        xAxis: controllerPage.rightX
                                        yAxis: controllerPage.rightY
                                        onAxesChanged: {
                                            controllerPage.rightX = xAxis
                                            controllerPage.rightY = yAxis
                                        }
                                    }
                                }
                            }
                            GroupBox {
                                title: qsTr("Triggers")
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                ColumnLayout {
                                    anchors.fill: parent
                                    GroupBox {
                                        title: qsTr("Left Trigger")
                                        Layout.fillWidth: true
                                        Slider {
                                            anchors.left: parent.left; anchors.right: parent.right
                                            from: -32768; to: 32767
                                            value: controllerPage.leftTrigger
                                            onValueChanged: controllerPage.leftTrigger = Math.round(value)
                                        }
                                        SpinBox {
                                            anchors.bottom: parent.bottom
                                            from: -32768; to: 32767
                                            value: controllerPage.leftTrigger
                                            onValueChanged: controllerPage.leftTrigger = value
                                        }
                                    }
                                    GroupBox {
                                        title: qsTr("Right Trigger")
                                        Layout.fillWidth: true
                                        Slider {
                                            anchors.left: parent.left; anchors.right: parent.right
                                            from: -32768; to: 32767
                                            value: controllerPage.rightTrigger
                                            onValueChanged: controllerPage.rightTrigger = Math.round(value)
                                        }
                                        SpinBox {
                                            anchors.bottom: parent.bottom
                                            from: -32768; to: 32767
                                            value: controllerPage.rightTrigger
                                            onValueChanged: controllerPage.rightTrigger = value
                                        }
                                    }
                                }
                            }
                            GroupBox {
                                title: qsTr("Buttons")
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                GridLayout {
                                    anchors.fill: parent
                                    columns: 4
                                    CheckBox { text: qsTr("A"); checked: (controllerPage.buttonMask & (1 << 0)) !== 0; onToggled: controllerPage.setButton(0, checked); Layout.row: 0; Layout.column: 0 }
                                    CheckBox { text: qsTr("B"); checked: (controllerPage.buttonMask & (1 << 1)) !== 0; onToggled: controllerPage.setButton(1, checked); Layout.row: 0; Layout.column: 1 }
                                    CheckBox { text: qsTr("X"); checked: (controllerPage.buttonMask & (1 << 2)) !== 0; onToggled: controllerPage.setButton(2, checked); Layout.row: 0; Layout.column: 2 }
                                    CheckBox { text: qsTr("Y"); checked: (controllerPage.buttonMask & (1 << 3)) !== 0; onToggled: controllerPage.setButton(3, checked); Layout.row: 0; Layout.column: 3 }
                                    CheckBox { text: qsTr("Left button"); checked: (controllerPage.buttonMask & (1 << 9)) !== 0; onToggled: controllerPage.setButton(9, checked); Layout.row: 1; Layout.column: 0; Layout.columnSpan: 2 }
                                    CheckBox { text: qsTr("Right button"); checked: (controllerPage.buttonMask & (1 << 10)) !== 0; onToggled: controllerPage.setButton(10, checked); Layout.row: 1; Layout.column: 2; Layout.columnSpan: 2 }
                                    CheckBox { text: qsTr("Left stick"); checked: (controllerPage.buttonMask & (1 << 7)) !== 0; onToggled: controllerPage.setButton(7, checked); Layout.row: 2; Layout.column: 0; Layout.columnSpan: 2 }
                                    CheckBox { text: qsTr("Right stick"); checked: (controllerPage.buttonMask & (1 << 8)) !== 0; onToggled: controllerPage.setButton(8, checked); Layout.row: 2; Layout.column: 2; Layout.columnSpan: 2 }
                                    CheckBox { text: qsTr("Back"); checked: (controllerPage.buttonMask & (1 << 4)) !== 0; onToggled: controllerPage.setButton(4, checked); Layout.row: 3; Layout.column: 0 }
                                    CheckBox { text: qsTr("Guide"); checked: (controllerPage.buttonMask & (1 << 5)) !== 0; onToggled: controllerPage.setButton(5, checked); Layout.row: 3; Layout.column: 1; Layout.columnSpan: 2 }
                                    CheckBox { text: qsTr("Start"); checked: (controllerPage.buttonMask & (1 << 6)) !== 0; onToggled: controllerPage.setButton(6, checked); Layout.row: 3; Layout.column: 3 }
                                    CheckBox { text: qsTr("Up"); checked: (controllerPage.buttonMask & (1 << 11)) !== 0; onToggled: controllerPage.setButton(11, checked); Layout.row: 4; Layout.column: 1; Layout.columnSpan: 2 }
                                    CheckBox { text: qsTr("Left"); checked: (controllerPage.buttonMask & (1 << 13)) !== 0; onToggled: controllerPage.setButton(13, checked); Layout.row: 5; Layout.column: 0; Layout.columnSpan: 2 }
                                    CheckBox { text: qsTr("Right"); checked: (controllerPage.buttonMask & (1 << 14)) !== 0; onToggled: controllerPage.setButton(14, checked); Layout.row: 5; Layout.column: 2; Layout.columnSpan: 2 }
                                    CheckBox { text: qsTr("Down"); checked: (controllerPage.buttonMask & (1 << 12)) !== 0; onToggled: controllerPage.setButton(12, checked); Layout.row: 6; Layout.column: 1; Layout.columnSpan: 2 }
                                }
                            }
                        }
                    }
                }
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                Button {
                    text: qsTr("Refresh")
                    enabled: root.backend && root.backend.connected
                    onClicked: root.backend.loadControllerInputs()
                }
                Button {
                    text: qsTr("Apply")
                    enabled: root.backend && root.backend.connected
                    onClicked: {
                        var page = controllerTabs.currentIndex
                        var item = controllerPages.itemAt(page)
                        if (item)
                            root.backend.setControllerInputs(page, {
                                axes: [item.leftX, item.leftY, item.rightX, item.rightY, item.leftTrigger, item.rightTrigger],
                                buttons: item.buttonMask
                            })
                    }
                }
            }
        }
    }

    component AxisPad: Item {
        id: axisPad
        property int xAxis: 0
        property int yAxis: 0
        signal axesChanged()
        implicitWidth: 200
        implicitHeight: 200

        onXAxisChanged: axisCanvas.requestPaint()
        onYAxisChanged: axisCanvas.requestPaint()

        function setAxes(mouse) {
            xAxis = Math.max(-32768, Math.min(32767, Math.round((mouse.x / width - 0.5) * 65536)))
            yAxis = Math.max(-32768, Math.min(32767, Math.round((mouse.y / height - 0.5) * 65536)))
            axesChanged()
        }

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.color: "#808080"
            Canvas {
                id: axisCanvas
                anchors.fill: parent
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = "#808080"
                    ctx.beginPath()
                    ctx.moveTo(width / 2, 0); ctx.lineTo(width / 2, height)
                    ctx.moveTo(0, height / 2); ctx.lineTo(width, height / 2)
                    ctx.stroke()
                    ctx.fillStyle = "#e0e0e0"
                    ctx.beginPath()
                    ctx.arc(width / 2 + axisPad.xAxis * width / 65536,
                            height / 2 + axisPad.yAxis * height / 65536, 5, 0, Math.PI * 2)
                    ctx.fill()
                }
            }
            MouseArea {
                anchors.fill: parent
                onPressed: function(mouse) { axisPad.setAxes(mouse) }
                onPositionChanged: function(mouse) {
                    if (pressed)
                        axisPad.setAxes(mouse)
                }
            }
        }
    }
}
