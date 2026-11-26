import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Dialogs
import "../.."

Item {
    id: root
    property var backend
    readonly property var tools: backend ? (backend.state.tools ?? {}) : ({})
    readonly property bool online: backend && backend.connected
    readonly property bool active: online && tools.memory?.active === true
    readonly property int session: online ? (tools.memory?.epoch ?? -1) : -1
    readonly property int rowsPerPage: 128
    readonly property var scalarTypes: [
        qsTr("unsigned char"), qsTr("char"), qsTr("unsigned short"), qsTr("short"),
        qsTr("unsigned int"), qsTr("int"), qsTr("unsigned int64"), qsTr("int64"),
        qsTr("float"), qsTr("double")
    ]
    readonly property var typeSizes: [1, 1, 2, 2, 4, 4, 8, 8, 4, 8]

    function open(surfaceId) {
        if (surfaceId === "ram-search") ramSearch.open()
        else if (surfaceId === "ram-watch") ramWatch.open()
        else if (surfaceId === "ram-watch-edit") watchEdit.stage({}, -1)
        else if (surfaceId === "pointer-scan") pointerScan.open()
        else if (surfaceId === "hex-view") hexView.follow("", 1)
    }

    function request(tool, action, args, callback) {
        const payload = session >= 0 ? Object.assign({epoch: session}, args) : args
        backend.toolRequest("tools." + tool + "." + action, payload, callback)
    }

    function valueSize(row) {
        return typeSizes[row.type] ?? row.length ?? 1
    }

    function scannerError(code) {
        switch (code) {
        case "interrupted": return qsTr("The search was interupted by the user")
        case "scan-output": return qsTr("The search results could not be written to disk")
        case "scan-input": return qsTr("The previous search results could not be read correctly")
        case "scan-memory":
        case "scan-failed":
        case "pointer-memory":
        case "pointer-failed": return qsTr("There was an error in the search process")
        case "pointer-input": return qsTr("The pointermap could not be read correctly")
        case "pointer-output": return qsTr("The pointermap could not be written to disk")
        default: return code ?? ""
        }
    }

    function addressKey(raw) {
        const digits = String(raw ?? "").trim().replace(/^0x/i, "").toLowerCase()
        return /^[0-9a-f]{1,16}$/.test(digits) ? digits.padStart(16, "0") : ""
    }

    // Each half remains an exact JS integer, including the carry or borrow.
    function stepAddress(key, delta) {
        if (!key) return ""
        const word = 4294967296
        let low = parseInt(key.slice(8), 16) + delta
        const high = parseInt(key.slice(0, 8), 16) + Math.floor(low / word)
        if (high < 0 || high >= word) return ""
        low = (low + word) % word
        return high.toString(16).padStart(8, "0") + low.toString(16).padStart(8, "0")
    }

    function decimalBytes(bytes, negate) {
        const digits = [0]
        for (let i = bytes.length - 1; i >= 0; --i) {
            let carry = negate ? 255 - bytes[i] : bytes[i]
            for (let j = 0; j < digits.length; ++j) {
                const n = 256 * digits[j] + carry
                digits[j] = n % 10
                carry = Math.floor(n / 10)
            }
            while (carry) {
                digits.push(carry % 10)
                carry = Math.floor(carry / 10)
            }
        }
        if (negate) {
            let i = 0
            while (digits[i] === 9) digits[i++] = 0
            digits[i] = (digits[i] ?? 0) + 1
        }
        return (negate ? "-" : "") + digits.reverse().join("")
    }

    function hexSelectionText(cells) {
        const size = cells.length
        if (size !== 1 && size !== 2 && size !== 4 && size !== 8) return ""
        const bytes = cells.map(cell => parseInt(cell, 16))
        const unsignedValue = decimalBytes(bytes, false)
        const signedValue = bytes[size - 1] >= 128 ? decimalBytes(bytes, true) : unsignedValue
        if (size === 1)
            return qsTr("byte: %1, unsigned byte: %2").arg(signedValue).arg(unsignedValue)
        if (size === 2)
            return qsTr("short: %1, unsigned short: %2").arg(signedValue).arg(unsignedValue)
        const view = new DataView(new ArrayBuffer(size))
        bytes.forEach((byte, i) => view.setUint8(i, byte))
        if (size === 4)
            return qsTr("int: %1, unsigned int: %2, float: %3")
                .arg(signedValue).arg(unsignedValue).arg(String(view.getFloat32(0, true)))
        return qsTr("long: %1, unsigned long: %2, double: %3")
            .arg(signedValue).arg(unsignedValue).arg(String(view.getFloat64(0, true)))
    }

    component MemoryLabel: Label {
        font.pixelSize: theme.fontSizeBody
    }

    component MemoryDialog: Dialog {
        Material.roundedScale: Material.NotRounded
        id: popup
        property int preferredWidth
        property int preferredHeight
        property string tool
        property string actionError
        property string notice
        property bool busy: false
        property alias actions: actionFlow.data
        readonly property var toolState: root.tools[tool] ?? ({})
        readonly property string stamp: [toolState.revision, toolState.running, toolState.error].join(":")
        property bool awaitingState: false
        readonly property bool scanning: toolState.running === true || awaitingState

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: Math.min(preferredWidth, Math.max(0, (parent?.width ?? root.width) - 24))
        height: Math.min(preferredHeight, Math.max(0, (parent?.height ?? root.height) - 24))
        closePolicy: busy ? Popup.NoAutoClose : Popup.CloseOnEscape
        font.pixelSize: theme.fontSizeBody

        onStampChanged: awaitingState = false

        function run(action, args, done) {
            if (busy) return
            actionError = ""
            notice = ""
            busy = true
            root.request(tool, action, args, (result, error) => {
                busy = false
                if (error) actionError = error
                if (done) done(result, error)
            })
        }

        function scan(action, args, done) {
            const before = stamp
            run(action, args, (result, error) => {
                if (!error && stamp === before && (result.running || result.revision !== toolState.revision))
                    awaitingState = true
                if (done) done(result, error)
            })
        }

        function stopScan() {
            run("cancel", {}, (result, error) => {
                awaitingState = false
                if (!error) notice = qsTr("The search was interupted by the user")
            })
        }

        Timer {
            interval: 300
            running: popup.awaitingState
            onTriggered: popup.awaitingState = false
        }

        footer: ColumnLayout {
            spacing: 6
            MemoryLabel {
                Layout.fillWidth: true
                Layout.leftMargin: 12; Layout.rightMargin: 12
                visible: text.length > 0
                text: popup.actionError || root.scannerError(popup.toolState.error) || popup.notice
                wrapMode: Text.Wrap
            }
            Flow {
                id: actionFlow
                Layout.fillWidth: true
                Layout.leftMargin: 12; Layout.rightMargin: 12; Layout.bottomMargin: 12
                spacing: 6

                SquareButton {
                    text: qsTr("Close")
                    visible: popup.tool !== "ramWatchEdit"
                    enabled: !popup.busy
                    onClicked: popup.close()
                }
            }
        }
    }

    component MemoryScroll: ScrollView {
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    }

    component PageRows: ColumnLayout {
        id: page
        property string tool
        property bool canFetch: false
        property var headings: []
        property var widths: []
        property var cells
        property var rows: []
        property int start: 0
        property int selected: -1
        property int wantedRow: -1
        property int wantedRevision: -1
        property int generation: 0
        property bool loading: false
        property string error
        readonly property var toolState: root.tools[tool] ?? ({})
        readonly property int revision: toolState.revision ?? -1
        readonly property int count: toolState.resultsHidden ? 0 : (toolState.count ?? 0)
        readonly property var current: selected < 0 ? null : (rows[selected] ?? null)
        readonly property int lastPage: Math.floor(Math.max(0, count - 1) / root.rowsPerPage) * root.rowsPerPage
        readonly property int minimumContentWidth: widths.reduce((sum, width) => sum + width, 0)
        signal activated()

        onCanFetchChanged: {
            invalidate(false)
            Qt.callLater(refresh)
        }
        onCountChanged: {
            if (start > lastPage) start = lastPage
            else if (!rows.length) Qt.callLater(refresh)
        }
        onRevisionChanged: {
            if (start > lastPage) start = lastPage
            else {
                invalidate(false)
                Qt.callLater(refresh)
            }
        }
        onStartChanged: {
            invalidate(true)
            Qt.callLater(refresh)
        }

        function invalidate(scrollToTop) {
            ++generation
            loading = false
            rows = []
            selected = -1
            error = ""
            if (scrollToTop && list) list.positionViewAtBeginning()
        }

        function selectRow(index, targetRevision) {
            wantedRow = index
            wantedRevision = targetRevision
            start = Math.floor(index / root.rowsPerPage) * root.rowsPerPage
            showSelection()
        }

        function showSelection() {
            if (revision === wantedRevision && wantedRow >= start && wantedRow < start + rows.length) {
                selected = wantedRow - start
                wantedRow = -1
                list.positionViewAtIndex(selected, ListView.Contain)
            }
        }

        function refresh() {
            if (!canFetch || revision < 0 || start >= count || loading) return
            const ticket = generation
            const rev = revision
            loading = true
            root.request(tool, "results", {start: start, revision: rev}, (result, failure) => {
                if (ticket !== generation) return
                loading = false
                error = failure || ""
                if (failure || result.revision !== rev) return
                rows = result.rows
                showSelection()
            })
        }

        function cellWidth(index) {
            return widths[index] + (index === 0 ? Math.max(0, table.contentWidth - minimumContentWidth) : 0)
        }

        RowLayout {
            visible: page.count > root.rowsPerPage
            Layout.fillWidth: true
            SquareButton {
                text: qsTr("Previous Page")
                enabled: page.start > 0 && !page.loading
                onClicked: page.start -= root.rowsPerPage
            }
            MemoryLabel {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("%1–%2 of %3").arg(page.start + 1)
                    .arg(Math.min(page.start + root.rowsPerPage, page.count)).arg(page.count)
            }
            SquareButton {
                text: qsTr("Next Page")
                enabled: page.start < page.lastPage && !page.loading
                onClicked: page.start += root.rowsPerPage
            }
        }

        Flickable {
            id: table
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true
            contentWidth: Math.max(width, page.minimumContentWidth)
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                width: table.contentWidth
                height: table.height
                spacing: 0

                Row {
                    Layout.fillWidth: true
                    Repeater {
                        model: page.headings.length
                        MemoryLabel {
                            required property int index
                            width: page.cellWidth(index)
                            height: theme.controlHeight
                            leftPadding: 6
                            rightPadding: 6
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: page.headings[index]
                        }
                    }
                }
                ListView {
                    id: list
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true
                    keyNavigationEnabled: true
                    currentIndex: page.selected
                    model: page.rows.length
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {}
                    Keys.onUpPressed: if (page.selected > 0) --page.selected
                    Keys.onDownPressed: if (page.selected < count - 1) ++page.selected
                    Keys.onReturnPressed: if (page.current) page.activated()
                    delegate: ItemDelegate {
                        id: entry
                        required property int index
                        readonly property var row: page.rows[index]
                        readonly property var values: row ? page.cells(row) : []
                        width: list.width; height: theme.controlHeight
                        padding: 0
                        highlighted: index === page.selected
                        contentItem: Row {
                            Repeater {
                                model: page.headings.length
                                MemoryLabel {
                                    required property int index
                                    width: page.cellWidth(index)
                                    height: entry.height
                                    leftPadding: 6
                                    rightPadding: 6
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                    font.family: "monospace"
                                    text: entry.values[index] ?? ""
                                }
                            }
                        }
                        onClicked: {
                            page.selected = index
                            list.forceActiveFocus()
                        }
                        onDoubleClicked: page.activated()
                    }
                }
            }
        }
        MemoryLabel {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            visible: text.length > 0
            text: page.error
        }
    }

    MemoryDialog {
        id: ramSearch
        tool: "ramSearch"
        title: qsTr("Ram Search")
        preferredWidth: 1050
        preferredHeight: 710
        readonly property bool hasScan: toolState.hasScan === true
        readonly property bool isArray: searchType.currentIndex >= 10

        function parameters() {
            return {
                start: scanStart.text.trim(), stop: scanStop.text.trim(),
                type: searchType.currentIndex, hex: searchDisplay.currentIndex === 1,
                alignment: [0, 1, 2, 4][searchAlignment.currentIndex],
                excludeSpecial: excludeSpecial.checked, excludeReadonly: excludeReadonly.checked,
                excludeExecutable: excludeExecutable.checked, specific: compareMode.currentIndex === 1,
                value: compareValue.text, comparison: compareOperator.currentIndex,
                difference: compareDifference.text, length: isArray ? scanLength.value : 0
            }
        }

        function addSelected() {
            if (searchRows.current) watchEdit.stage(searchRows.current, -1)
        }

        actions: [
            SquareButton {
                text: ramSearch.hasScan ? qsTr("Stop") : qsTr("New")
                enabled: root.active && !ramSearch.busy && !ramSearch.scanning
                onClicked: {
                    if (ramSearch.hasScan) ramSearch.scan("clear", {})
                    else ramSearch.scan("new", ramSearch.parameters())
                }
            },
            SquareButton {
                text: qsTr("Search")
                enabled: root.active && ramSearch.hasScan && !ramSearch.busy && !ramSearch.scanning
                onClicked: ramSearch.scan("refine", ramSearch.parameters())
            },
            SquareButton {
                text: qsTr("Force Stop")
                enabled: root.active && ramSearch.scanning && !ramSearch.busy
                onClicked: ramSearch.stopScan()
            },
            SquareButton { text: qsTr("Add Watch"); enabled: !!searchRows.current; onClicked: ramSearch.addSelected() },
            SquareButton {
                text: qsTr("Hex View")
                enabled: !!searchRows.current
                onClicked: hexView.follow(searchRows.current.address, root.valueSize(searchRows.current))
            }
        ]

        contentItem: MemoryScroll {
            id: searchScroll
            GridLayout {
                width: searchScroll.availableWidth
                columns: width >= 740 ? 2 : 1
                columnSpacing: 14
                rowSpacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop

                    PageRows {
                        id: searchRows
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(160, Math.min(500, searchScroll.height - 74))
                        tool: ramSearch.tool
                        canFetch: ramSearch.visible && root.active && !ramSearch.scanning
                        headings: [qsTr("Address"), qsTr("Value"), qsTr("Previous")]
                        widths: [160, 98, 98]
                        cells: row => [row.address, row.value, row.previous]
                        onActivated: ramSearch.addSelected()
                    }
                    ProgressBar {
                        Layout.fillWidth: true
                        visible: ramSearch.scanning
                        to: 100
                        value: ramSearch.toolState.progress ?? 0
                    }
                    MemoryLabel {
                        Layout.fillWidth: true
                        visible: ramSearch.hasScan || ramSearch.scanning
                        wrapMode: Text.Wrap
                        text: {
                            const state = ramSearch.toolState
                            if (state.resultsHidden)
                                return qsTr("%1 addresses (results are not shown above %2)")
                                    .arg(state.count).arg(state.displayThreshold)
                            return qsTr("%1 addresses").arg(state.count ?? 0)
                        }
                    }
                }

                ColumnLayout {
                    Layout.preferredWidth: 338
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop

                    SectionLabel { text: qsTr("Included Memory Flags") }
                    ColumnLayout {
                        Layout.fillWidth: true
                        enabled: !ramSearch.hasScan && !ramSearch.scanning && !ramSearch.busy
                        SquareCheckBox { id: excludeSpecial; text: qsTr("Exclude special regions"); checked: true }
                        SquareCheckBox { id: excludeReadonly; text: qsTr("Exclude read-only regions"); checked: true }
                        SquareCheckBox { id: excludeExecutable; text: qsTr("Exclude executable regions"); checked: true }
                        GridLayout {
                            columns: 2
                            Layout.fillWidth: true
                            MemoryLabel { text: qsTr("Start:") }
                            SquareTextField { id: scanStart; Layout.fillWidth: true; font.family: "monospace"; text: "0000000000000000" }
                            MemoryLabel { text: qsTr("Stop:") }
                            SquareTextField { id: scanStop; Layout.fillWidth: true; font.family: "monospace"; text: "00007fffffffffff" }
                        }
                    }
                    SectionLabel { text: qsTr("Compare To") }
                    SquareComboBox {
                        id: compareMode
                        Layout.fillWidth: true
                        model: [qsTr("Unknown/Previous Value"), qsTr("Specific Value:")]
                        enabled: !ramSearch.isArray && !ramSearch.scanning
                    }
                    SquareTextField {
                        id: compareValue
                        Layout.fillWidth: true
                        font.family: "monospace"
                        enabled: compareMode.currentIndex === 1 && !ramSearch.scanning
                    }
                    SectionLabel { text: qsTr("Comparison Operator") }
                    SquareComboBox {
                        id: compareOperator
                        Layout.fillWidth: true
                        enabled: !ramSearch.isArray && !ramSearch.scanning
                        model: [qsTr("Equal To"), qsTr("Not Equal To"), qsTr("Less Than"), qsTr("Greater Than"),
                            qsTr("Less Than Or Equal To"), qsTr("Greater Than Or Equal To"), qsTr("Different By")]
                    }
                    SquareTextField {
                        id: compareDifference
                        Layout.fillWidth: true
                        font.family: "monospace"
                        visible: compareOperator.currentIndex === 6
                        enabled: !ramSearch.scanning
                    }
                    SectionLabel { text: qsTr("Format") }
                    GridLayout {
                        columns: 2
                        Layout.fillWidth: true
                        enabled: !ramSearch.hasScan && !ramSearch.scanning && !ramSearch.busy
                        MemoryLabel { text: qsTr("Type:") }
                        SquareComboBox {
                            id: searchType
                            Layout.fillWidth: true
                            model: root.scalarTypes.concat([qsTr("byte array"), qsTr("string")])
                            currentIndex: 5
                            onActivated: {
                                if (ramSearch.isArray) {
                                    compareMode.currentIndex = 1
                                    compareOperator.currentIndex = 0
                                }
                            }
                        }
                        MemoryLabel { text: qsTr("Display:") }
                        SquareComboBox { id: searchDisplay; Layout.fillWidth: true; model: [qsTr("decimal"), qsTr("hexadecimal")] }
                        MemoryLabel { text: qsTr("Alignment:") }
                        SquareComboBox { id: searchAlignment; Layout.fillWidth: true; model: [qsTr("default"), "1", "2", "4"] }
                        MemoryLabel { text: qsTr("Length:"); visible: ramSearch.isArray }
                        SquareSpinBox { id: scanLength; from: 1; to: 15; editable: true; visible: ramSearch.isArray }
                    }
                }
            }
        }
    }

    MemoryDialog {
        id: ramWatch
        tool: "ramWatch"
        title: qsTr("Ram Watch")
        preferredWidth: 900
        preferredHeight: 580

        function editSelected() {
            if (!busy && watchRows.current) watchEdit.stage(watchRows.current, watchRows.current.index)
        }

        function moveSelected(delta) {
            const from = watchRows.current.index
            const to = from + delta
            run("move", {from: from, to: to}, (result, error) => {
                if (!error) watchRows.selectRow(to, result.revision)
                else watchRows.refresh()
            })
        }

        actions: [
            SquareButton {
                text: qsTr("Add Watch")
                enabled: root.online && !ramWatch.busy
                onClicked: watchEdit.stage({}, -1)
            },
            SquareButton { text: qsTr("Edit Watch"); enabled: !!watchRows.current && !ramWatch.busy; onClicked: ramWatch.editSelected() },
            SquareButton {
                text: qsTr("Remove Watch")
                enabled: !!watchRows.current && !ramWatch.busy
                onClicked: ramWatch.run("remove", {indices: [watchRows.current.index]})
            },
            SquareButton {
                text: qsTr("Move Up")
                enabled: !!watchRows.current && watchRows.current.index > 0 && !ramWatch.busy
                onClicked: ramWatch.moveSelected(-1)
            },
            SquareButton {
                text: qsTr("Move Down")
                enabled: !!watchRows.current && watchRows.current.index + 1 < watchRows.count && !ramWatch.busy
                onClicked: ramWatch.moveSelected(1)
            },
            SquareButton {
                text: qsTr("Hex View")
                enabled: root.active && !!watchRows.current?.address && !ramWatch.busy
                onClicked: hexView.follow(watchRows.current.address, root.valueSize(watchRows.current))
            },
            SquareButton {
                text: qsTr("Scan Pointer")
                enabled: root.active && !!watchRows.current?.address && !ramWatch.busy
                onClicked: pointerScan.follow(watchRows.current)
            },
            SquareButton { text: qsTr("Save Watches"); enabled: root.online && !ramWatch.busy; onClicked: watchSaveDialog.open() },
            SquareButton { text: qsTr("Load Watches"); enabled: root.online && !ramWatch.busy; onClicked: watchLoadDialog.open() }
        ]

        contentItem: PageRows {
            id: watchRows
            tool: ramWatch.tool
            canFetch: ramWatch.visible && root.online
            headings: [qsTr("Address"), qsTr("Value"), qsTr("Label")]
            widths: [155, 100, 100]
            cells: row => [row.address, row.value, row.label]
            onActivated: ramWatch.editSelected()
        }
    }
    FileDialog {
        id: watchSaveDialog
        title: qsTr("Choose a watch file")
        fileMode: FileDialog.SaveFile
        defaultSuffix: "wch"
        nameFilters: [qsTr("watch files (*.wch)")]
        onAccepted: ramWatch.run("save", {path: root.backend.localFilePath(selectedFile)})
    }
    FileDialog {
        id: watchLoadDialog
        title: qsTr("Choose a watch file")
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("watch files (*.wch)")]
        onAccepted: ramWatch.run("load", {path: root.backend.localFilePath(selectedFile)}, (result, error) => {
            if (error) watchRows.refresh()
        })
    }
    FileDialog {
        id: pointerSaveDialog
        title: qsTr("Save pointermap")
        fileMode: FileDialog.SaveFile
        defaultSuffix: "pm"
        nameFilters: [qsTr("pointermap files (*.pm)")]
        onAccepted: pointerScan.run("save", {path: root.backend.localFilePath(selectedFile)})
    }
    FileDialog {
        id: pointerLoadDialog
        title: qsTr("Open pointermap")
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("pointermap files (*.pm)")]
        onAccepted: {
            pointerScan.pendingFormat = null
            pointerScan.scan("intersect", {path: root.backend.localFilePath(selectedFile)})
        }
    }
    MemoryDialog {
        id: watchEdit
        tool: "ramWatchEdit"
        title: qsTr("Edit Watch")
        preferredWidth: 610
        preferredHeight: 650
        property int draftIndex: -1
        property int draftSession: -1
        property int inspectGeneration: 0
        property bool inspecting: false
        property bool editedValue: false
        property string directAddress
        property string resolvedAddress
        property var offsets: []
        property var hops: []
        property string inspectError
        readonly property bool stale: root.session !== draftSession
        readonly property bool ready: root.online && !stale
            && (watchPointer.checked ? !!watchBase.text.trim() : !!watchAddress.text.trim())
        readonly property bool isArray: watchType.currentIndex === 10

        onOpened: inspect()
        onClosed: ++inspectGeneration

        function stage(row, index) {
            ++inspectGeneration
            actionError = ""
            inspectError = ""
            draftIndex = index
            draftSession = root.session
            directAddress = row.address ?? ""
            resolvedAddress = directAddress
            offsets = row.offsets?.slice() ?? []
            hops = row.hops ?? []
            watchBase.text = row.base ?? ""
            watchPointer.checked = watchBase.text.length > 0
            watchAddress.text = directAddress
            watchLabel.text = row.label ?? ""
            watchType.currentIndex = row.type ?? 0
            watchDisplay.currentIndex = row.hex ? 1 : 0
            watchLength.value = row.length > 0 ? row.length : 1
            watchFrozen.checked = row.frozen === true
            watchValue.text = row.frozen ? (row.freezeValue ?? row.value ?? "") : (row.value ?? "")
            editedValue = watchFrozen.checked
            open()
        }

        function draft() {
            return {
                index: draftIndex,
                address: watchAddress.text.trim(),
                base: watchPointer.checked ? watchBase.text.trim() : "",
                offsets: watchPointer.checked ? offsets : [],
                type: watchType.currentIndex, hex: watchDisplay.currentIndex === 1,
                length: isArray ? watchLength.value : 0, label: watchLabel.text,
                frozen: watchFrozen.checked, freezeValue: watchValue.text, value: watchValue.text
            }
        }

        function retarget() {
            ++inspectGeneration
            inspectError = ""
            hops = []
            resolvedAddress = ""
            if (watchPointer.checked) watchAddress.text = ""
            inspectDelay.restart()
        }

        function inspect() {
            if (!visible || !root.active || !ready || inspecting || busy) return
            const ticket = inspectGeneration
            inspecting = true
            root.request(tool, "inspect", draft(), (result, error) => {
                inspecting = false
                if (ticket !== inspectGeneration || stale || busy) return
                inspectError = error || ""
                if (error) return
                hops = result.hops ?? []
                resolvedAddress = result.address ?? ""
                if (watchPointer.checked) watchAddress.text = resolvedAddress
                if (!editedValue) watchValue.text = result.value ?? ""
            })
        }

        function commit(poke) {
            ++inspectGeneration
            const changes = draft()
            // Keep the saved index even when the subsequent write fails.
            run("save", changes, (saved, error) => {
                if (error) {
                    watchRows.refresh()
                    return
                }
                draftIndex = saved.index
                if (!poke) {
                    close()
                    return
                }
                if (stale || !root.active) {
                    actionError = qsTr("Watch saved. The game is no longer running.")
                    return
                }
                changes.index = saved.index
                run("poke", changes, (result, writeError) => {
                    if (writeError) {
                        watchRows.refresh()
                        return
                    }
                    close()
                    pokeSuccess.open()
                })
            })
        }

        actions: [
            SquareButton {
                text: qsTr("Poke Value")
                enabled: watchEdit.ready && root.active && !watchEdit.busy
                onClicked: watchEdit.commit(true)
            },
            SquareButton { text: qsTr("Save"); enabled: watchEdit.ready && !watchEdit.busy; onClicked: watchEdit.commit(false) },
            SquareButton { text: qsTr("Cancel"); enabled: !watchEdit.busy; onClicked: watchEdit.close() }
        ]

        Timer {
            id: inspectDelay
            interval: 180
            onTriggered: watchEdit.inspect()
        }

        contentItem: MemoryScroll {
            id: watchEditScroll
            ColumnLayout {
                width: watchEditScroll.availableWidth
                enabled: !watchEdit.busy

                GridLayout {
                    columns: 2
                    Layout.fillWidth: true
                    MemoryLabel { text: qsTr("Address:") }
                    SquareTextField {
                        id: watchAddress
                        Layout.fillWidth: true
                        readOnly: watchPointer.checked
                        font.family: "monospace"
                        onTextEdited: {
                            watchEdit.directAddress = text
                            watchEdit.retarget()
                        }
                    }
                    MemoryLabel { text: qsTr("Value:") }
                    SquareTextField {
                        id: watchValue
                        Layout.fillWidth: true
                        font.family: "monospace"
                        onTextEdited: watchEdit.editedValue = true
                    }
                    MemoryLabel { text: qsTr("Label:") }
                    SquareTextField { id: watchLabel; Layout.fillWidth: true }
                    MemoryLabel { text: qsTr("Type:") }
                    SquareComboBox {
                        id: watchType
                        Layout.fillWidth: true
                        model: root.scalarTypes.concat([qsTr("array"), qsTr("string")])
                        onActivated: watchEdit.retarget()
                    }
                    MemoryLabel { text: qsTr("Display:") }
                    SquareComboBox {
                        id: watchDisplay
                        Layout.fillWidth: true
                        model: [qsTr("Decimal"), qsTr("Hexadecimal")]
                        onActivated: watchEdit.retarget()
                    }
                    MemoryLabel { text: qsTr("Length:"); visible: watchEdit.isArray }
                    SquareSpinBox {
                        id: watchLength
                        from: 1; to: 15; editable: true
                        visible: watchEdit.isArray
                        onValueModified: watchEdit.retarget()
                    }
                    MemoryLabel { text: qsTr("Pointer:") }
                    SquareCheckBox {
                        id: watchPointer
                        onToggled: {
                            if (checked) {
                                if (!watchBase.text) watchBase.text = watchEdit.directAddress
                                if (!watchEdit.offsets.length) watchEdit.offsets = ["0x0"]
                            } else {
                                watchAddress.text = watchEdit.directAddress || watchEdit.resolvedAddress
                            }
                            watchEdit.retarget()
                        }
                    }
                    MemoryLabel { text: qsTr("Frozen:") }
                    SquareCheckBox {
                        id: watchFrozen
                        onToggled: watchEdit.editedValue = true
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: watchPointer.checked
                    RowLayout {
                        Layout.fillWidth: true
                        MemoryLabel { text: qsTr("Base Address:") }
                        SquareTextField {
                            id: watchBase
                            Layout.fillWidth: true
                            font.family: "monospace"
                            onTextEdited: watchEdit.retarget()
                        }
                    }
                    Repeater {
                        model: watchEdit.offsets.length
                        RowLayout {
                            id: hop
                            required property int index
                            Layout.fillWidth: true
                            MemoryLabel { text: qsTr("Offset:") }
                            SquareTextField {
                                Layout.fillWidth: true
                                font.family: "monospace"
                                text: watchEdit.offsets[hop.index]
                                onTextEdited: {
                                    const next = watchEdit.offsets.slice()
                                    next[hop.index] = text.trim()
                                    watchEdit.offsets = next
                                    watchEdit.retarget()
                                }
                            }
                            MemoryLabel {
                                Layout.preferredWidth: 155
                                elide: Text.ElideRight
                                font.family: "monospace"
                                text: watchEdit.hops[hop.index] ?? ""
                            }
                        }
                    }
                    RowLayout {
                        SquareButton {
                            text: qsTr("Add Offset")
                            enabled: watchEdit.offsets.length < 10
                            onClicked: {
                                watchEdit.offsets = watchEdit.offsets.concat(["0x0"])
                                watchEdit.retarget()
                            }
                        }
                        SquareButton {
                            text: qsTr("Remove Offset")
                            enabled: watchEdit.offsets.length > 0
                            onClicked: {
                                watchEdit.offsets = watchEdit.offsets.slice(0, -1)
                                watchEdit.retarget()
                            }
                        }
                    }
                }
                MemoryLabel {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    visible: text.length > 0
                    text: watchEdit.stale ? qsTr("The game session changed. Reopen Edit Watch.") : watchEdit.inspectError
                }
            }
        }
    }

    MessageDialog {
        id: pokeSuccess
        title: qsTr("Success")
        text: qsTr("Poking succeeded.")
        buttons: MessageDialog.Ok
    }

    MemoryDialog {
        id: pointerScan
        tool: "pointerScan"
        title: qsTr("Pointer Scan")
        preferredWidth: 1000
        preferredHeight: 620
        property var sourceFormat: ({type: 0, hex: false, length: 0})
        property var resultFormat: ({type: 0, hex: false, length: 0})
        property var pendingFormat: null
        property int pendingSession: -1
        readonly property int resultRevision: toolState.revision ?? -1
        readonly property bool idle: root.active && !busy && !scanning

        onResultRevisionChanged: {
            if (pendingFormat && pendingSession === root.session && toolState.hasScan)
                resultFormat = pendingFormat
            pendingFormat = null
        }

        function follow(watch) {
            targetAddress.text = watch.address
            sourceFormat = {type: watch.type, hex: watch.hex, length: watch.length}
            open()
        }

        function find() {
            pendingFormat = sourceFormat
            pendingSession = root.session
            scan("start", {
                address: targetAddress.text.trim(), depth: pointerDepth.value,
                maxOffset: "0x" + pointerOffset.value.toString(16)
            }, (result, error) => {
                if (error || (!result.running && result.revision === resultRevision))
                    pendingFormat = null
            })
        }

        function addSelected() {
            if (pointerRows.current)
                watchEdit.stage(Object.assign({}, pointerRows.current, resultFormat), -1)
        }

        actions: [
            SquareButton {
                text: qsTr("Search")
                enabled: pointerScan.idle && targetAddress.text.trim().length > 0
                onClicked: pointerScan.find()
            },
            SquareButton {
                text: qsTr("Force Stop")
                enabled: root.active && pointerScan.scanning && !pointerScan.busy
                onClicked: pointerScan.stopScan()
            },
            SquareButton {
                text: qsTr("Clear")
                enabled: pointerScan.idle && pointerScan.toolState.hasScan === true
                onClicked: {
                    pointerScan.pendingFormat = null
                    pointerScan.scan("clear", {})
                }
            },
            SquareButton { text: qsTr("Add Watch"); enabled: !!pointerRows.current; onClicked: pointerScan.addSelected() },
            SquareButton {
                text: qsTr("Save Scan")
                enabled: pointerScan.idle && pointerRows.count > 0
                onClicked: pointerSaveDialog.open()
            },
            SquareButton {
                text: qsTr("Intersect with other Scan")
                enabled: pointerScan.idle && pointerRows.count > 0
                onClicked: pointerLoadDialog.open()
            }
        ]

        contentItem: MemoryScroll {
            id: pointerScroll
            ColumnLayout {
                width: pointerScroll.availableWidth
                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= 740 ? 6 : 2
                    enabled: !pointerScan.busy && !pointerScan.scanning
                    MemoryLabel { text: qsTr("Address:") }
                    SquareTextField {
                        id: targetAddress
                        Layout.fillWidth: true
                        font.family: "monospace"
                        onTextEdited: pointerScan.sourceFormat = {type: 0, hex: false, length: 0}
                    }
                    MemoryLabel { text: qsTr("Max level:") }
                    SquareSpinBox { id: pointerDepth; from: 1; to: 10; value: 3; editable: true }
                    MemoryLabel { text: qsTr("Max offset:") }
                    SquareSpinBox { id: pointerOffset; from: 0; to: 10000; value: 1000; editable: true }
                }
                PageRows {
                    id: pointerRows
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(160, Math.min(470, pointerScroll.height - 126))
                    tool: pointerScan.tool
                    canFetch: pointerScan.visible && root.active && !pointerScan.scanning
                    headings: {
                        const labels = [qsTr("Base Address")]
                        for (let i = 1; i <= 10; ++i) labels.push(qsTr("Offset %1").arg(i))
                        return labels
                    }
                    widths: [270, 84, 84, 84, 84, 84, 84, 84, 84, 84, 84]
                    cells: row => [row.base].concat(row.offsets)
                    onActivated: pointerScan.addSelected()
                }
                ProgressBar {
                    Layout.fillWidth: true
                    visible: pointerScan.scanning
                    to: 100
                    value: pointerScan.toolState.progress ?? 0
                }
                MemoryLabel { text: qsTr("%1 results").arg(pointerRows.count) }
            }
        }
    }

    MemoryDialog {
        id: hexView
        tool: "hex"
        title: qsTr("Hex View")
        preferredWidth: 800
        preferredHeight: 670
        readonly property int pageSize: 256
        readonly property int lineSize: 16
        property var sections: []
        property var bytes: []
        property string ascii
        property string pageKey
        property int sectionIndex: -1
        property int pageGeneration: 0
        property int sectionGeneration: 0
        property bool reading: false
        property bool findingSections: false
        property bool canUndo: false
        property bool canRedo: false
        property string pageError
        property string followAddress
        property int followLength: 1
        property int initialSelection: 1
        property int selectionAnchor: -1
        property int selectionFocus: -1
        readonly property int selectionFirst: Math.min(selectionAnchor, selectionFocus)
        readonly property int selectionLast: Math.max(selectionAnchor, selectionFocus)
        readonly property int memoryRevision: toolState.revision ?? -1
        readonly property var section: sections[sectionIndex] ?? null
        readonly property string sectionStart: section ? section.startKey : ""
        readonly property string sectionEnd: section ? section.endKey : ""
        readonly property string nextPage: pageKey ? root.stepAddress(pageKey, pageSize) : ""
        readonly property bool usable: root.active && !busy && !findingSections

        onOpened: loadSections()
        onMemoryRevisionChanged: readPage()

        Connections {
            target: root
            function onSessionChanged() {
                hexView.resetPage()
                ++hexView.sectionGeneration
                hexView.sections = []
                hexView.sectionIndex = -1
                hexView.findingSections = false
                hexView.canUndo = false
                hexView.canRedo = false
                hexView.followAddress = ""
                if (hexView.visible) Qt.callLater(hexView.loadSections)
            }
        }

        function follow(address, length) {
            followAddress = address
            followLength = length
            overwriteInput.text = ""
            ++sectionGeneration
            findingSections = false
            canUndo = canRedo = false
            actionError = ""
            resetPage()
            open()
        }

        function resetPage() {
            ++pageGeneration
            pageKey = ""
            bytes = []
            ascii = ""
            reading = false
            pageError = ""
            selectionAnchor = -1
            selectionFocus = -1
        }

        function loadSections() {
            if (!visible || !root.active || findingSections || busy) return
            const ticket = ++sectionGeneration
            const address = followAddress || (pageKey ? "0x" + pageKey : "")
            const length = followAddress ? followLength : 1
            findingSections = true
            root.request(tool, "sections", {}, (result, error) => {
                if (ticket !== sectionGeneration) return
                findingSections = false
                actionError = error || ""
                if (error) return
                sections = result.rows.map(region => ({
                    startKey: root.addressKey(region.start), endKey: root.addressKey(region.end),
                    label: qsTr("%1-%2 %3").arg(region.start).arg(region.end).arg(region.name)
                }))
                followAddress = ""
                if (sections.length) {
                    if (!go(address || "0x" + sections[0].startKey, length)) {
                        const targetError = actionError
                        go("0x" + sections[0].startKey, 1)
                        actionError = targetError
                    }
                } else {
                    resetPage()
                    sectionIndex = -1
                }
            })
        }

        function go(address, length) {
            const key = root.addressKey(address)
            if (!key) {
                actionError = qsTr("Enter a hexadecimal address.")
                return false
            }
            const index = sections.findIndex(region => key >= region.startKey && key < region.endKey)
            if (index < 0) {
                actionError = qsTr("The address is outside the mapped memory regions.")
                return false
            }
            actionError = ""
            resetPage()
            sectionIndex = index
            sectionChoice.currentIndex = index
            pageKey = key
            hexAddress.text = "0x" + key
            initialSelection = Math.max(1, length)
            readPage()
            return true
        }

        function previousPage() {
            const previous = root.stepAddress(pageKey, -pageSize)
            go("0x" + (previous && previous >= sectionStart ? previous : sectionStart), 1)
        }

        function readPage() {
            if (!visible || !usable || !pageKey || reading) return
            const ticket = pageGeneration
            reading = true
            root.request(tool, "read", {address: "0x" + pageKey, size: pageSize}, (result, error) => {
                if (ticket !== pageGeneration) return
                reading = false
                pageError = error || ""
                if (error) {
                    bytes = []
                    ascii = ""
                    selectionAnchor = selectionFocus = -1
                    canUndo = canRedo = false
                    return
                }
                bytes = result.bytes ? result.bytes.trim().split(/\s+/) : []
                ascii = result.ascii
                canUndo = result.canUndo
                canRedo = result.canRedo
                if (bytes.length) {
                    if (selectionAnchor < 0) {
                        selectionAnchor = 0
                        selectionFocus = initialSelection - 1
                    }
                    selectionAnchor = Math.min(selectionAnchor, bytes.length - 1)
                    selectionFocus = Math.min(selectionFocus, bytes.length - 1)
                }
            })
        }

        function select(index, extend) {
            if (index < 0 || index >= bytes.length) return
            if (!extend || selectionAnchor < 0) selectionAnchor = index
            selectionFocus = index
        }

        function selectedBytes() {
            return selectionFirst < 0 ? [] : bytes.slice(selectionFirst, selectionLast + 1)
        }

        function overwrite() {
            const input = overwriteInput.text.trim()
            const size = selectionLast - selectionFirst + 1
            if (!/^([a-f0-9]{2}\s+)*[a-f0-9]{2}$/i.test(input) || input.split(/\s+/).length !== size) {
                actionError = qsTr("Enter %1 hexadecimal byte(s), separated by spaces.").arg(size)
                return
            }
            const address = "0x" + root.stepAddress(pageKey, selectionFirst)
            run("overwrite", {address: address, bytes: input}, (result, error) => {
                if (!error) overwriteInput.text = ""
                readPage()
            })
        }

        function editHistory(action) {
            run(action, {}, (result, error) => {
                if (!error) {
                    const key = root.addressKey(result.address)
                    if (key && key >= pageKey && (!nextPage || key < nextPage)) {
                        const word = 4294967296
                        const index = (parseInt(key.slice(8), 16) - parseInt(pageKey.slice(8), 16) + word) % word
                        select(index, false)
                    } else if (key && go(result.address, 1)) {
                        return
                    }
                }
                readPage()
            })
        }

        actions: [
            SquareButton { text: qsTr("Refresh"); enabled: hexView.usable; onClicked: hexView.loadSections() },
            SquareButton {
                text: qsTr("Overwrite")
                enabled: hexView.usable && hexView.selectionFirst >= 0 && overwriteInput.text.trim().length > 0
                onClicked: hexView.overwrite()
            },
            SquareButton {
                text: qsTr("Undo")
                enabled: hexView.usable && hexView.canUndo
                onClicked: hexView.editHistory("undo")
            },
            SquareButton {
                text: qsTr("Redo")
                enabled: hexView.usable && hexView.canRedo
                onClicked: hexView.editHistory("redo")
            }
        ]

        contentItem: MemoryScroll {
            id: hexScroll
            ColumnLayout {
                width: hexScroll.availableWidth
                SquareComboBox {
                    id: sectionChoice
                    Layout.fillWidth: true
                    enabled: hexView.usable && hexView.sections.length > 0
                    textRole: "label"
                    model: hexView.sections
                    onActivated: index => hexView.go("0x" + hexView.sections[index].startKey, 1)
                }
                RowLayout {
                    Layout.fillWidth: true
                    MemoryLabel { text: qsTr("Address:") }
                    SquareTextField {
                        id: hexAddress
                        Layout.fillWidth: true
                        font.family: "monospace"
                        enabled: hexView.usable
                        onAccepted: hexView.go(text, 1)
                    }
                    SquareButton {
                        text: qsTr("Go to Address")
                        enabled: hexView.usable && hexAddress.text.length > 0
                        onClicked: hexView.go(hexAddress.text, 1)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    SquareButton {
                        text: qsTr("Previous Page")
                        enabled: hexView.usable && !!hexView.pageKey && hexView.pageKey > hexView.sectionStart
                        onClicked: hexView.previousPage()
                    }
                    SquareButton {
                        text: qsTr("Next Page")
                        enabled: hexView.usable && !!hexView.nextPage && hexView.nextPage < hexView.sectionEnd
                        onClicked: hexView.go("0x" + hexView.nextPage, 1)
                    }
                }
                Flickable {
                    id: hexGrid
                    Layout.fillWidth: true
                    Layout.preferredHeight: hexLines.height + 12
                    contentWidth: hexLines.width
                    contentHeight: height
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }
                    readonly property int addressWidth: 164
                    readonly property int byteWidth: 24
                    readonly property int asciiWidth: 10
                    readonly property int asciiStart: addressWidth + hexView.lineSize * byteWidth + 10
                    readonly property int rowHeight: 23

                    function byteIndex(x, y) {
                        const line = Math.floor(y / rowHeight)
                        let column = -1
                        if (x >= addressWidth && x < addressWidth + hexView.lineSize * byteWidth)
                            column = Math.floor((x - addressWidth) / byteWidth)
                        else if (x >= asciiStart && x < asciiStart + hexView.lineSize * asciiWidth)
                            column = Math.floor((x - asciiStart) / asciiWidth)
                        return column < 0 || line < 0 ? -1 : line * hexView.lineSize + column
                    }

                    Column {
                        id: hexLines
                        width: hexGrid.asciiStart + hexView.lineSize * hexGrid.asciiWidth
                        Repeater {
                            model: Math.ceil(hexView.bytes.length / hexView.lineSize)
                            Item {
                                id: hexLine
                                required property int index
                                readonly property int first: index * hexView.lineSize
                                readonly property int cellCount: Math.min(hexView.lineSize, hexView.bytes.length - first)
                                width: hexLines.width
                                height: hexGrid.rowHeight
                                MemoryLabel {
                                    width: hexGrid.addressWidth; height: parent.height
                                    font.family: "monospace"; verticalAlignment: Text.AlignVCenter
                                    text: "0x" + root.stepAddress(hexView.pageKey, hexLine.first)
                                }
                                Repeater {
                                    model: 2
                                    Row {
                                        id: encoding
                                        required property int index
                                        readonly property bool isAscii: index === 1
                                        x: isAscii ? hexGrid.asciiStart : hexGrid.addressWidth
                                        height: hexLine.height

                                        Repeater {
                                            model: hexLine.cellCount
                                            MemoryLabel {
                                                id: cell
                                                required property int index
                                                readonly property int position: hexLine.first + index
                                                readonly property bool chosen: position >= hexView.selectionFirst
                                                    && position <= hexView.selectionLast
                                                width: encoding.isAscii ? hexGrid.asciiWidth : hexGrid.byteWidth
                                                height: hexLine.height
                                                font.family: "monospace"
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                                text: encoding.isAscii ? hexView.ascii.charAt(position)
                                                    : (hexView.bytes[position] ?? "")
                                                background: Rectangle { color: cell.chosen ? theme.selection : "transparent" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: hexLines
                        preventStealing: true
                        enabled: !hexView.busy
                        onPressed: mouse => {
                            const position = hexGrid.byteIndex(mouse.x, mouse.y)
                            mouse.accepted = position >= 0 && position < hexView.bytes.length
                            if (mouse.accepted) hexView.select(position, (mouse.modifiers & Qt.ShiftModifier) !== 0)
                        }
                        onPositionChanged: mouse => {
                            if (pressed) hexView.select(hexGrid.byteIndex(mouse.x, mouse.y), true)
                        }
                    }
                }
                MemoryLabel {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    wrapMode: Text.Wrap
                    text: hexView.pageError || root.hexSelectionText(hexView.selectedBytes())
                }
                RowLayout {
                    Layout.fillWidth: true
                    MemoryLabel { text: qsTr("Value:") }
                    SquareTextField {
                        id: overwriteInput
                        Layout.fillWidth: true
                        enabled: hexView.usable && hexView.selectionFirst >= 0
                        font.family: "monospace"
                        onAccepted: if (text.trim()) hexView.overwrite()
                    }
                }
            }
        }
    }

    Timer {
        interval: 500
        repeat: true
        running: root.online && (ramSearch.visible || ramWatch.visible || watchEdit.visible || hexView.visible)
        onTriggered: {
            if (watchEdit.visible) watchEdit.inspect()
            else if (hexView.visible) {
                if (!hexView.pageError) hexView.readPage()
            } else if (!pointerScan.visible) {
                if (ramWatch.visible) watchRows.refresh()
                else if (ramSearch.visible) searchRows.refresh()
            }
        }
    }
}
