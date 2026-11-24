import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Item {
    id: root
    property var backend
    property int selectedRow: -1
    function open(surfaceId) { dialog.open() }
    function applyConfig(config) {
        if (!config || Object.keys(config).length === 0) return
        workingDirectory.text = config.workingDirectory || ""
        libraryPath.text = config.libraryPath || ""
        protonEnabled.checked = !!config.useProton
        protonPath.text = config.protonPath || ""
        environment.clear()
        for (const entry of config.environment || [])
            environment.append({variable: entry.variable, value: entry.value})
    }

    ListModel { id: environment }

    Dialog {
        id: dialog
        modal: true
        title: qsTr("Executable Options")
        width: 720
        height: 650
        anchors.centerIn: Overlay.overlay
        standardButtons: Dialog.Ok | Dialog.Cancel
        onOpened: backend.loadExecutableOptions()
        onAccepted: {
            const entries = []
            for (let i = 0; i < environment.count; ++i)
                entries.push(environment.get(i))
            backend.saveExecutableOptions({
                workingDirectory: workingDirectory.text,
                libraryPath: libraryPath.text,
                useProton: protonEnabled.checked,
                protonPath: protonPath.text,
                environment: entries
            })
        }
        Connections {
            target: root.backend
            function onExecutableOptionsChanged() { root.applyConfig(root.backend.executableOptions) }
        }
        ColumnLayout {
            anchors.fill: parent
            GroupBox {
                title: qsTr("Working directory")
                Layout.fillWidth: true
                RowLayout {
                    anchors.left: parent.left; anchors.right: parent.right
                    TextField { id: workingDirectory; Layout.fillWidth: true; selectByMouse: true }
                    Button { text: qsTr("Browse..."); onClicked: workingDirectoryDialog.open() }
                }
            }
            GroupBox {
                title: qsTr("Library path")
                Layout.fillWidth: true
                RowLayout {
                    anchors.left: parent.left; anchors.right: parent.right
                    TextField { id: libraryPath; Layout.fillWidth: true; selectByMouse: true }
                    Button { text: qsTr("Browse..."); onClicked: libraryPathDialog.open() }
                }
            }
            GroupBox {
                title: qsTr("Environment variables (override)")
                Layout.fillWidth: true
                Layout.fillHeight: true
                ColumnLayout {
                    anchors.fill: parent
                    Label {
                        text: qsTr("Variables defined here replace the launched game's environment values.")
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Label { text: qsTr("Variable"); Layout.preferredWidth: 220 }
                        Label { text: qsTr("Value"); Layout.fillWidth: true }
                    }
                    ListView {
                        id: variablesTable
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: environment
                        currentIndex: root.selectedRow
                        delegate: Item {
                            width: variablesTable.width
                            height: 32
                            Rectangle { anchors.fill: parent; color: index % 2 ? "#252525" : "#1e1e1e"; border.color: "#454545" }
                            RowLayout {
                                anchors.fill: parent
                                spacing: 0
                                TextField {
                                    Layout.preferredWidth: 220
                                    Layout.fillHeight: true
                                    text: variable
                                    onEditingFinished: environment.setProperty(index, "variable", text)
                                }
                                TextField {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    text: value
                                    onEditingFinished: environment.setProperty(index, "value", text)
                                }
                            }
                            TapHandler { onTapped: root.selectedRow = index }
                        }
                        onCurrentIndexChanged: root.selectedRow = currentIndex
                    }
                    RowLayout {
                        Button { text: qsTr("Add"); onClicked: { environment.append({variable: "", value: ""}); root.selectedRow = environment.count - 1 } }
                        Button { text: qsTr("Remove"); enabled: root.selectedRow >= 0; onClicked: { if (root.selectedRow >= 0) { environment.remove(root.selectedRow); root.selectedRow = -1 } } }
                        Item { Layout.fillWidth: true }
                    }
                }
            }
            GroupBox {
                title: ""
                Layout.fillWidth: true
                ColumnLayout {
                    anchors.left: parent.left; anchors.right: parent.right
                    CheckBox { id: protonEnabled; text: qsTr("Proton path") }
                    RowLayout {
                        anchors.left: parent.left; anchors.right: parent.right
                        enabled: protonEnabled.checked
                        TextField { id: protonPath; Layout.fillWidth: true; selectByMouse: true }
                        Button { text: qsTr("Browse..."); onClicked: protonPathDialog.open() }
                    }
                }
            }
        }
    }
    FolderDialog {
        id: workingDirectoryDialog
        title: qsTr("Choose a working directory")
        onAccepted: workingDirectory.text = selectedFolder.toLocalFile()
    }
    FolderDialog {
        id: libraryPathDialog
        title: qsTr("Choose a library path")
        onAccepted: libraryPath.text = selectedFolder.toLocalFile()
    }
    FolderDialog {
        id: protonPathDialog
        title: qsTr("Choose a Proton path")
        onAccepted: protonPath.text = selectedFolder.toLocalFile()
    }
}
