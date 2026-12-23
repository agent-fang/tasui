import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "../.."

Item {
    id: root
    property var backend
    readonly property bool inactive: backend && backend.connected && backend.state.statusName === "inactive"
    property int selectedRow: -1

    function open() { dialog.open() }

    function applyConfig(config) {
        workingDirectory.text = config.workingDirectory
        libraryPath.text = config.libraryPath
        protonEnabled.checked = config.useProton
        protonPath.text = config.protonPath
        environment.clear()
        for (const entry of config.environment)
            environment.append({variable: entry.variable, value: entry.value})
        selectedRow = -1
    }

    function browse(field, title) {
        folderDialog.targetField = field
        folderDialog.title = title
        const gamePath = backend.state.gamePath ?? ""
        const directory = field.text || gamePath.slice(0, gamePath.lastIndexOf("/") + 1)
        folderDialog.currentFolder = directory ? "file:" + encodeURIComponent(directory).replace(/%2F/gi, "/") : ""
        folderDialog.open()
    }

    function selectVariable(row) {
        selectedRow = row
        variablesTable.positionViewAtIndex(row, ListView.Contain)
        Qt.callLater(() => {
            if (dialog.visible && selectedRow === row) {
                const item = variablesTable.itemAtIndex(row)
                if (item)
                    item.editName()
            }
        })
    }

    ListModel { id: environment }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: dialog
        modal: true
        title: qsTr("Executable Options")
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(720, Math.max(0, (parent?.width ?? root.width) - 24))
        height: Math.min(650, Math.max(0, (parent?.height ?? root.height) - 24))
        font.pixelSize: theme.fontSizeBody
        closePolicy: saving ? Popup.NoAutoClose : Popup.CloseOnEscape
        property bool ready: false
        property bool saving: false
        property string actionError: ""
        property int generation: 0

        function load() {
            ++generation
            ready = false
            saving = false
            if (root.backend && root.backend.connected)
                root.backend.loadExecutableOptions()
        }

        function save() {
            if (!ready || saving || !root.inactive)
                return
            actionError = ""
            const entries = []
            for (let i = 0; i < environment.count; ++i) {
                const entry = environment.get(i)
                const variable = entry.variable.trim()
                if (!variable && !entry.value)
                    continue
                if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(variable)) {
                    actionError = qsTr("Row %1 has an invalid variable name. Use [A-Za-z_][A-Za-z0-9_]*.").arg(i + 1)
                    root.selectVariable(i)
                    return
                }
                entries.push({variable: variable, value: entry.value})
            }
            saving = true
            const requestGeneration = generation
            root.backend.saveExecutableOptions({
                workingDirectory: workingDirectory.text,
                libraryPath: libraryPath.text,
                useProton: protonEnabled.checked,
                protonPath: protonPath.text,
                environment: entries
            }, (result, error) => {
                if (requestGeneration !== dialog.generation)
                    return
                dialog.saving = false
                if (error)
                    dialog.actionError = error
                else
                    dialog.accept()
            })
        }

        onAboutToShow: {
            actionError = ""
            load()
        }
        onClosed: ++generation
        Connections {
            target: root.backend
            enabled: dialog.visible
            function onConnectedChanged() { dialog.load() }
            function onExecutableOptionsChanged() {
                if (!dialog.ready && root.backend.connected) {
                    root.applyConfig(root.backend.executableOptions)
                    dialog.ready = true
                }
            }
        }

        contentItem: ScrollView {
            id: formScroll
            clip: true
            contentWidth: availableWidth
            ColumnLayout {
                width: formScroll.availableWidth
                enabled: dialog.ready && !dialog.saving && root.inactive
                FlatGroupBox {
                    title: qsTr("Working directory")
                    Layout.fillWidth: true
                    RowLayout {
                        anchors.left: parent.left; anchors.right: parent.right
                        SquareTextField { id: workingDirectory; Layout.fillWidth: true; selectByMouse: true }
                        SquareButton { text: qsTr("Browse..."); onClicked: root.browse(workingDirectory, qsTr("Choose a working directory")) }
                    }
                }
                FlatGroupBox {
                    title: qsTr("Library path")
                    Layout.fillWidth: true
                    RowLayout {
                        anchors.left: parent.left; anchors.right: parent.right
                        SquareTextField { id: libraryPath; Layout.fillWidth: true; selectByMouse: true }
                        SquareButton { text: qsTr("Browse..."); onClicked: root.browse(libraryPath, qsTr("Choose a library path")) }
                    }
                }
                FlatGroupBox {
                    title: qsTr("Environment variables (override)")
                    Layout.fillWidth: true
                    ColumnLayout {
                        anchors.left: parent.left; anchors.right: parent.right
                        Label {
                            text: qsTr("Variables defined here replace the launched game's environment values.")
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Label { text: qsTr("Variable"); Layout.preferredWidth: variablesTable.nameWidth }
                            Label { text: qsTr("Value"); Layout.fillWidth: true }
                        }
                        ListView {
                            id: variablesTable
                            readonly property real nameWidth: Math.min(220, width * 0.4)
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(216, Math.max(72, environment.count * 36))
                            clip: true
                            model: environment
                            currentIndex: root.selectedRow
                            ScrollBar.vertical: ScrollBar { }
                            delegate: Item {
                                required property int index
                                required property string variable
                                required property string value
                                width: variablesTable.width
                                height: 36
                                function editName() { nameField.forceActiveFocus() }
                                Rectangle {
                                    anchors.fill: parent
                                    color: root.selectedRow === index ? dialog.palette.highlight
                                        : index % 2 ? dialog.palette.alternateBase : dialog.palette.base
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    SquareTextField {
                                        id: nameField
                                        Layout.preferredWidth: variablesTable.nameWidth
                                        Layout.fillHeight: true
                                        text: variable
                                        onTextEdited: environment.setProperty(index, "variable", text)
                                        onActiveFocusChanged: if (activeFocus) root.selectedRow = index
                                    }
                                    SquareTextField {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        text: value
                                        onTextEdited: environment.setProperty(index, "value", text)
                                        onActiveFocusChanged: if (activeFocus) root.selectedRow = index
                                    }
                                }
                            }
                        }
                        RowLayout {
                            SquareButton {
                                text: qsTr("Add")
                                onClicked: {
                                    environment.append({variable: "", value: ""})
                                    root.selectVariable(environment.count - 1)
                                }
                            }
                            SquareButton {
                                text: qsTr("Remove")
                                enabled: root.selectedRow >= 0
                                onClicked: {
                                    environment.remove(root.selectedRow)
                                    root.selectedRow = -1
                                }
                            }
                        }
                    }
                }
                FlatGroupBox {
                    Layout.fillWidth: true
                    ColumnLayout {
                        anchors.left: parent.left; anchors.right: parent.right
                        SquareCheckBox { id: protonEnabled; text: qsTr("Proton path") }
                        RowLayout {
                            Layout.fillWidth: true
                            enabled: protonEnabled.checked
                            SquareTextField { id: protonPath; Layout.fillWidth: true; selectByMouse: true }
                            SquareButton { text: qsTr("Browse..."); onClicked: root.browse(protonPath, qsTr("Choose a Proton path")) }
                        }
                    }
                }
            }
        }
        footer: ColumnLayout {
            Label {
                Layout.fillWidth: true
                visible: text.length > 0
                text: dialog.actionError || (!dialog.ready && root.backend ? root.backend.error : "")
                wrapMode: Text.Wrap
            }
            DialogButtonBox {
                Layout.fillWidth: true
                standardButtons: DialogButtonBox.Ok | DialogButtonBox.Cancel
                Component.onCompleted: {
                    standardButton(DialogButtonBox.Ok).enabled = Qt.binding(() => dialog.ready && !dialog.saving && root.inactive)
                    standardButton(DialogButtonBox.Cancel).enabled = Qt.binding(() => !dialog.saving)
                }
                onAccepted: dialog.save()
                onRejected: dialog.reject()
            }
        }
    }
    FolderDialog {
        id: folderDialog
        property var targetField
        onAccepted: {
            if (targetField && dialog.visible && dialog.ready && root.inactive)
                targetField.text = root.backend.localFilePath(selectedFolder)
        }
    }
}
