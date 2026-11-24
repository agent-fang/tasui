import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Item {
    id: root
    property var backend
    function open(surfaceId) {
        if (surfaceId === "ram-search") ramSearch.open()
        else if (surfaceId === "ram-watch") ramWatch.open()
        else if (surfaceId === "ram-watch-edit") watchEdit.open()
        else if (surfaceId === "pointer-scan") pointerScan.open()
        else if (surfaceId === "hex-view") hexView.open()
    }

    function ramSearchSummary() {
        const state = root.backend && root.backend.state ? root.backend.state.ramSearch : null
        if (!state) return ""
        const errors = {
            interrupted: qsTr("The search was interupted by the user"),
            output: qsTr("The search results could not be written to disk"),
            input: qsTr("The previous search results could not be read correctly"),
            process: qsTr("There was an error in the search process")
        }
        if (state.error) return errors[state.error] ?? state.error
        if (state.count === undefined) return ""
        if (state.resultsHidden)
            return qsTr("%1 addresses (results are not shown above %2)").arg(state.count).arg(state.displayThreshold)
        return qsTr("%1 addresses").arg(state.count)
    }

    function pointerScanSummary() {
        const state = root.backend && root.backend.state ? root.backend.state.pointerScan : null
        if (!state) return ""
        if (state.error === "no-selection") return qsTr("You must select an address to add a watch")
        return state.count === undefined ? "" : qsTr("%1 results").arg(state.count)
    }

    function hexSelectionText() {
        const selection = root.backend && root.backend.state ? root.backend.state.hexSelection : null
        if (!selection) return ""
        switch (selection.size) {
        case 1:
            return qsTr("byte: %1, unsigned byte: %2").arg(selection.signed).arg(selection.unsigned)
        case 2:
            return qsTr("short: %1, unsigned short: %2").arg(selection.signed).arg(selection.unsigned)
        case 4:
            return qsTr("int: %1, unsigned int: %2, float: %3")
                    .arg(selection.signed).arg(selection.unsigned).arg(selection.float)
        case 8:
            return qsTr("long: %1, unsigned long: %2, double: %3")
                    .arg(selection.signed).arg(selection.unsigned).arg(selection.float)
        default:
            return ""
        }
    }

    function memorySectionLabel(section) {
        return qsTr("%1-%2 %3").arg(section.start).arg(section.end).arg(section.name)
    }

    Dialog {
        id: ramSearch
        title: qsTr("Ram Search")
        modal: true
        width: 1050; height: 650
        anchors.centerIn: parent
        contentItem: RowLayout {
            spacing: 12
            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                RowLayout {
                    Label { text: qsTr("Address"); Layout.fillWidth: true }
                    Label { text: qsTr("Value"); Layout.fillWidth: true }
                    Label { text: qsTr("Previous"); Layout.fillWidth: true }
                }
                TableView {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true
                    model: root.backend && root.backend.state && root.backend.state.ramSearchRows ? root.backend.state.ramSearchRows : []
                    delegate: Rectangle {
                        implicitWidth: 130; implicitHeight: 28
                        color: "transparent"
                        Text { anchors.fill: parent; text: model.display ?? ""; verticalAlignment: Text.AlignVCenter }
                    }
                }
                ProgressBar { Layout.fillWidth: true; value: 0 }
                Label { text: root.ramSearchSummary() }
                RowLayout {
                    Button { text: qsTr("New") }
                    Button { text: qsTr("Search") }
                    Button { text: qsTr("Force Stop") }
                    Button { text: qsTr("Add Watch") }
                    Button { text: qsTr("Hex View") }
                }
            }
            ColumnLayout {
                Layout.preferredWidth: 330
                GroupBox {
                    title: qsTr("Included Memory Flags")
                    Layout.fillWidth: true
                    ColumnLayout {
                        CheckBox { text: qsTr("Exclude special regions"); checked: true }
                        CheckBox { text: qsTr("Exclude read-only regions"); checked: true }
                        CheckBox { text: qsTr("Exclude executable regions"); checked: true }
                        RowLayout {
                            Label { text: qsTr("Start:") }
                            TextField { Layout.fillWidth: true; text: "0000000000000000"; maximumLength: 16; font.family: "monospace" }
                        }
                        RowLayout {
                            Label { text: qsTr("Stop:") }
                            TextField { Layout.fillWidth: true; text: "00007fffffffffff"; maximumLength: 16; font.family: "monospace" }
                        }
                    }
                }
                GroupBox {
                    title: qsTr("Compare To"); Layout.fillWidth: true
                    ColumnLayout {
                        RadioButton { text: qsTr("Unknown/Previous Value"); checked: true }
                        RadioButton { text: qsTr("Specific Value:") }
                        TextField { Layout.fillWidth: true; font.family: "monospace" }
                    }
                }
                GroupBox {
                    title: qsTr("Comparison Operator"); Layout.fillWidth: true
                    GridLayout {
                        columns: 2
                        RadioButton { text: qsTr("Equal To"); checked: true; Layout.columnSpan: 2 }
                        RadioButton { text: qsTr("Not Equal To"); Layout.columnSpan: 2 }
                        RadioButton { text: qsTr("Less Than"); Layout.columnSpan: 2 }
                        RadioButton { text: qsTr("Greater Than"); Layout.columnSpan: 2 }
                        RadioButton { text: qsTr("Less Than Or Equal To"); Layout.columnSpan: 2 }
                        RadioButton { text: qsTr("Greater Than Or Equal To"); Layout.columnSpan: 2 }
                        RadioButton { text: qsTr("Different By") }
                        TextField { Layout.fillWidth: true; font.family: "monospace" }
                    }
                }
                GroupBox {
                    title: qsTr("Format"); Layout.fillWidth: true
                    GridLayout {
                        columns: 2
                        Label { text: qsTr("Type:") }
                        ComboBox { Layout.fillWidth: true; model: [qsTr("unsigned char"), qsTr("char"), qsTr("unsigned short"), qsTr("short"), qsTr("unsigned int"), qsTr("int"), qsTr("unsigned int64"), qsTr("int64"), qsTr("float"), qsTr("double"), qsTr("byte array"), qsTr("string")]; currentIndex: 5 }
                        Label { text: qsTr("Display:") }
                        ComboBox { Layout.fillWidth: true; model: [qsTr("decimal"), qsTr("hexadecimal")] }
                        Label { text: qsTr("Alignment:") }
                        ComboBox { Layout.fillWidth: true; model: [qsTr("default"), "1", "2", "4"] }
                    }
                }
            }
        }
    }

    Dialog {
        id: ramWatch
        title: qsTr("Ram Watch"); modal: true; width: 800; height: 560; anchors.centerIn: parent
        contentItem: ColumnLayout {
            RowLayout {
                Label { text: qsTr("Address"); Layout.fillWidth: true }
                Label { text: qsTr("Value"); Layout.fillWidth: true }
                Label { text: qsTr("Label"); Layout.fillWidth: true }
            }
            TableView {
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                model: root.backend && root.backend.state && root.backend.state.ramWatchRows ? root.backend.state.ramWatchRows : []
                delegate: Rectangle {
                    implicitWidth: 180; implicitHeight: 28; color: "transparent"
                    Text { anchors.fill: parent; text: model.display ?? ""; verticalAlignment: Text.AlignVCenter }
                }
            }
            RowLayout {
                Button { text: qsTr("Add Watch") }
                Button { text: qsTr("Edit Watch") }
                Button { text: qsTr("Remove Watch") }
                Button { text: qsTr("Hex View") }
                Button { text: qsTr("Scan Pointer") }
            }
            RowLayout {
                Button { text: qsTr("Save Watches"); onClicked: watchSaveDialog.open() }
                Button { text: qsTr("Load Watches"); onClicked: watchLoadDialog.open() }
            }
        }
    }
    FileDialog {
        id: watchSaveDialog
        title: qsTr("Choose a watch file")
        fileMode: FileDialog.SaveFile
        nameFilters: ["watch files (*.wch)"]
    }
    FileDialog {
        id: watchLoadDialog
        title: qsTr("Choose a watch file")
        fileMode: FileDialog.OpenFile
        nameFilters: ["watch files (*.wch)"]
    }
    FileDialog {
        id: pointerSaveDialog
        title: qsTr("Save pointermap")
        fileMode: FileDialog.SaveFile
        nameFilters: ["pointermap files (*.pm)"]
    }
    FileDialog {
        id: pointerLoadDialog
        title: qsTr("Open pointermap")
        fileMode: FileDialog.OpenFile
        nameFilters: ["pointermap files (*.pm)"]
    }
    Dialog {
        id: watchEdit
        title: qsTr("Edit Watch"); modal: true; width: 500; height: 590; anchors.centerIn: parent
        contentItem: ColumnLayout {
            GridLayout {
                columns: 2; Layout.fillWidth: true
                Label { text: qsTr("Address:") }
                TextField { Layout.fillWidth: true }
                Label { text: qsTr("Value:") }
                TextField { Layout.fillWidth: true }
                Label { text: qsTr("Label:") }
                TextField { Layout.fillWidth: true }
                Label { text: qsTr("Type:") }
                ComboBox { Layout.fillWidth: true; model: [qsTr("unsigned char"), qsTr("char"), qsTr("unsigned short"), qsTr("short"), qsTr("unsigned int"), qsTr("int"), qsTr("unsigned int64"), qsTr("int64"), qsTr("float"), qsTr("double"), qsTr("array"), qsTr("string")] }
                Label { text: qsTr("Display:") }
                ComboBox { Layout.fillWidth: true; model: [qsTr("Decimal"), qsTr("Hexadecimal")] }
                Label { text: qsTr("Pointer:") }
                CheckBox { text: "" }
                Label { text: qsTr("Frozen:") }
                CheckBox { text: "" }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Repeater {
                    model: 8
                    RowLayout {
                        Layout.fillWidth: true
                        Label { text: qsTr("Offset:") }
                        TextField { Layout.fillWidth: true }
                    }
                }
                RowLayout {
                    Label { text: qsTr("Base Address:") }
                    TextField { Layout.fillWidth: true }
                }
            }
            RowLayout {
                Button { text: qsTr("Add Offset") }
                Button { text: qsTr("Remove Offset") }
                Item { Layout.fillWidth: true }
                Button { text: qsTr("Poke Value") }
                Button { text: qsTr("Save") }
                Button { text: qsTr("Cancel"); onClicked: watchEdit.close() }
            }
        }
    }

    Dialog {
        id: pointerScan
        title: qsTr("Pointer Scan"); modal: true; width: 1000; height: 620; anchors.centerIn: parent
        contentItem: ColumnLayout {
            RowLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    RowLayout {
                        Label { text: qsTr("Base Address"); Layout.preferredWidth: 240 }
                        Repeater {
                            model: 8
                            Label { text: qsTr("Offset %1").arg(index + 1); Layout.preferredWidth: 90 }
                        }
                    }
                    TableView {
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                        model: root.backend && root.backend.state && root.backend.state.pointerScanRows ? root.backend.state.pointerScanRows : []
                        delegate: Rectangle {
                            implicitWidth: 160; implicitHeight: 28; color: "transparent"
                            Text { anchors.fill: parent; text: model.display ?? ""; verticalAlignment: Text.AlignVCenter }
                        }
                    }
                }
                GridLayout {
                    columns: 2
                    Label { text: qsTr("Address:") }
                    TextField { Layout.preferredWidth: 150 }
                    Label { text: qsTr("Max level:") }
                    SpinBox { from: 0; to: 10; value: 3 }
                    Label { text: qsTr("Max offset:") }
                    SpinBox { from: 0; to: 10000; value: 1000 }
                }
            }
            ProgressBar { Layout.fillWidth: true; value: 0 }
            Label { text: root.pointerScanSummary() }
            RowLayout {
                Button { text: qsTr("Search") }
                Button { text: qsTr("Add Watch") }
                Button { text: qsTr("Save Scan"); onClicked: pointerSaveDialog.open() }
                Button { text: qsTr("Intersect with other Scan"); onClicked: pointerLoadDialog.open() }
            }
        }
    }

    Dialog {
        id: hexView
        title: qsTr("Hex View"); modal: true; width: 740; height: 600; anchors.centerIn: parent
        contentItem: ColumnLayout {
            TextArea { Layout.fillWidth: true; Layout.fillHeight: true; readOnly: true; font.family: "monospace" }
            Label { text: root.hexSelectionText(); Layout.fillWidth: true }
            ComboBox {
                Layout.fillWidth: true
                model: root.backend && root.backend.state && root.backend.state.memorySections ? root.backend.state.memorySections : []
                delegate: ItemDelegate {
                    required property var modelData
                    width: ListView.view.width
                    text: root.memorySectionLabel(modelData)
                }
            }
        }
    }
}
