import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Dialogs
import QtQuick.Layouts
import "../.."

Item {
    id: root
    property var backend
    readonly property bool inactive: backend && backend.connected && backend.state.statusName === "inactive"
    function open(surfaceId) {
        if (surfaceId === "executable-options") {
            executableOptions.open()
            return
        }
        if (surfaceId === "movie-settings") {
            movieSettings.open()
            return
        }
        const ids = ["settings-runtime", "settings-movie", "settings-input", "settings-audio", "settings-video", "settings-debug", "settings-game-specific", "settings-paths"]
        const index = ids.indexOf(surfaceId)
        if (index >= 0) {
            tabs.currentIndex = index
            dialog.open()
        }
    }
    ExecutableOptions {
        id: executableOptions
        backend: root.backend
    }
    MovieSettings {
        id: movieSettings
        backend: root.backend
    }

    Dialog {
        Material.roundedScale: Material.NotRounded
        id: dialog
        modal: true
        title: qsTr("Settings")
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(820, Math.max(0, (parent?.width ?? root.width) - 24))
        height: Math.min(700, Math.max(0, (parent?.height ?? root.height) - 24))
        font.pixelSize: theme.fontSizeBody
        closePolicy: saving ? Popup.NoAutoClose : Popup.CloseOnEscape

        property var runtimeOriginal: null
        property var movieOriginal: null
        property var pathsOriginal: null
        readonly property bool ready: runtimeOriginal !== null && movieOriginal !== null && pathsOriginal !== null
        property bool saving: false
        property string actionError: ""
        property int generation: 0

        function readSettings() {
            ++generation
            runtimeOriginal = null
            movieOriginal = null
            pathsOriginal = null
            saving = false
            if (!root.backend || !root.backend.connected)
                return
            root.backend.loadRuntimeSettings()
            root.backend.loadMoviePreferences()
            root.backend.loadPathSettings()
        }

        function runtimeDraft() {
            return Object.assign(runtimePage.settings(), inputPage.settings(), audioPage.settings(),
                                 videoPage.settings(), debugPage.settings(), gamePage.settings())
        }

        function apply() {
            if (!ready || saving || !moviePage.valid)
                return
            const drafts = [
                ["runtimeOriginal", runtimeDraft(), (draft, done) => root.backend.saveRuntimeSettings(draft, done)],
                ["movieOriginal", moviePage.settings(), (draft, done) => root.backend.saveMoviePreferences(draft, done)],
                ["pathsOriginal", pathsPage.settings(), (draft, done) => root.backend.savePathSettings(draft, done)]
            ].filter(entry => JSON.stringify(dialog[entry[0]]) !== JSON.stringify(entry[1]))
            actionError = ""
            if (!drafts.length)
                return
            saving = true
            const requestGeneration = generation
            function next(index) {
                if (index === drafts.length) {
                    dialog.saving = false
                    return
                }
                const [original, draft, send] = drafts[index]
                send(draft, (result, error) => {
                    if (requestGeneration !== dialog.generation)
                        return
                    if (error) {
                        dialog.actionError = error
                        dialog.saving = false
                        return
                    }
                    dialog[original] = draft
                    if (original === "runtimeOriginal") {
                        runtimePage.thresholds = draft.timeTracking
                        audioPage.configuredGain = draft.audioGain
                    }
                    next(index + 1)
                })
            }
            next(0)
        }

        onAboutToShow: {
            actionError = ""
            readSettings()
        }
        onClosed: ++generation

        Connections {
            target: root.backend
            enabled: dialog.visible
            function onConnectedChanged() { dialog.readSettings() }
            function onRuntimeSettingsChanged() {
                if (dialog.runtimeOriginal !== null || !root.backend.connected)
                    return
                const settings = root.backend.runtimeSettings
                runtimePage.applySettings(settings)
                inputPage.applySettings(settings)
                audioPage.applySettings(settings)
                videoPage.applySettings(settings)
                debugPage.applySettings(settings)
                gamePage.applySettings(settings)
                dialog.runtimeOriginal = dialog.runtimeDraft()
            }
            function onMoviePreferencesChanged() {
                if (dialog.movieOriginal !== null || !root.backend.connected)
                    return
                moviePage.applySettings(root.backend.moviePreferences)
                dialog.movieOriginal = moviePage.settings()
            }
            function onPathSettingsChanged() {
                if (dialog.pathsOriginal !== null || !root.backend.connected)
                    return
                pathsPage.applySettings(root.backend.pathSettings)
                dialog.pathsOriginal = pathsPage.settings()
            }
        }

        contentItem: ColumnLayout {
            TabBar {
                Material.roundedScale: Material.NotRounded
                id: tabs
                Layout.fillWidth: true
                Repeater {
                    model: [qsTr("Runtime"), qsTr("Movie"), qsTr("Input"), qsTr("Audio"), qsTr("Video"), qsTr("Debug"), qsTr("Game-specific"), qsTr("Paths")]
                    TabButton { text: modelData }
                }
            }
            StackLayout {
                currentIndex: tabs.currentIndex
                Layout.fillWidth: true
                Layout.fillHeight: true
                enabled: dialog.ready && !dialog.saving
                SettingsScroll { RuntimePage { id: runtimePage; width: parent.width } }
                SettingsScroll { MoviePage { id: moviePage; width: parent.width } }
                SettingsScroll { InputPage { id: inputPage; width: parent.width } }
                SettingsScroll { AudioPage { id: audioPage; width: parent.width } }
                SettingsScroll { VideoPage { id: videoPage; width: parent.width } }
                SettingsScroll { DebugPage { id: debugPage; width: parent.width } }
                SettingsScroll { GameSpecificPage { id: gamePage; width: parent.width } }
                SettingsScroll { PathsPage { id: pathsPage; width: parent.width } }
            }
            Label {
                Layout.fillWidth: true
                visible: text.length > 0
                text: dialog.actionError || (!dialog.ready && root.backend ? root.backend.error : "")
                wrapMode: Text.Wrap
            }
        }
        footer: RowLayout {
            Item { Layout.fillWidth: true }
            SquareButton {
                text: qsTr("Apply")
                enabled: dialog.ready && !dialog.saving && moviePage.valid
                onClicked: dialog.apply()
            }
            SquareButton {
                text: qsTr("Close")
                enabled: !dialog.saving
                onClicked: dialog.close()
            }
        }
    }

    component SettingsScroll: ScrollView {
        clip: true
        contentWidth: availableWidth
    }

    component RuntimePage: ColumnLayout {
        property var thresholds: []
        property var timeTrackingControls: [timeTime, timeGettimeofday, timeClock, timeClockGettimeRealtime,
                                            timeClockGettimeMonotonic, timeSdlGetTicks, timeSdlGetPerformance,
                                            timeGetTickCount, timeGetTickCount64, timeQueryPerformanceCounter]
        function applySettings(config) {
            localeOption.currentIndex = config.locale
            cpuCores.value = config.cpuCores
            preventSavefiles.checked = config.preventSavefiles
            virtualSteam.checked = config.virtualSteam
            allowDownloads.checkState = config.allowDownloads < 0 ? Qt.PartiallyChecked
                : (config.allowDownloads === 1 ? Qt.Checked : Qt.Unchecked)
            incrementalSavestates.checked = !!(config.savestateSettings & 1)
            compressedSavestates.checked = !!(config.savestateSettings & 8)
            skipUnmappedPages.checked = !!(config.savestateSettings & 16)
            forkSavestates.checked = !!(config.savestateSettings & 32)
            thresholds = config.timeTracking
            timeTrackingControls.forEach((control, index) => control.checked = thresholds[index] !== -1)
            waitTimeout.currentIndex = config.waitTimeout
            sleepHandling.currentIndex = config.sleepHandling
            asyncJsdev.checked = !!(config.asyncEvents & 1)
            asyncEvdev.checked = !!(config.asyncEvents & 2)
            asyncXBegin.checked = !!(config.asyncEvents & 4)
            asyncXEnd.checked = !!(config.asyncEvents & 8)
            asyncSdlBegin.checked = !!(config.asyncEvents & 16)
            asyncSdlEnd.checked = !!(config.asyncEvents & 32)
        }
        function settings() {
            return {
                locale: localeOption.currentIndex,
                cpuCores: cpuCores.value,
                preventSavefiles: preventSavefiles.checked,
                virtualSteam: virtualSteam.checked,
                allowDownloads: allowDownloads.checkState === Qt.PartiallyChecked ? -1
                    : (allowDownloads.checkState === Qt.Checked ? 1 : 0),
                savestateSettings: (incrementalSavestates.checked ? 1 : 0)
                    | (compressedSavestates.checked ? 8 : 0)
                    | (skipUnmappedPages.checked ? 16 : 0)
                    | (forkSavestates.checked ? 32 : 0),
                timeTracking: timeTrackingControls.map((control, index) =>
                    !control.checked ? -1 : (thresholds[index] === -1 ? 100 : thresholds[index])),
                waitTimeout: waitTimeout.currentIndex,
                sleepHandling: sleepHandling.currentIndex,
                asyncEvents: (asyncJsdev.checked ? 1 : 0)
                    | (asyncEvdev.checked ? 2 : 0)
                    | (asyncXBegin.checked ? 4 : 0)
                    | (asyncXEnd.checked ? 8 : 0)
                    | (asyncSdlBegin.checked ? 16 : 0)
                    | (asyncSdlEnd.checked ? 32 : 0)
            }
        }
        FlatGroupBox {
            Material.roundedScale: Material.NotRounded
            title: qsTr("General"); Layout.fillWidth: true
            GridLayout {
                anchors.left: parent.left; anchors.right: parent.right; columns: 2
                Label { text: qsTr("Force locale:") }
                SquareComboBox { Material.roundedScale: Material.NotRounded; id: localeOption; Layout.fillWidth: true; model: [qsTr("English"), qsTr("Japanese"), qsTr("Korean"), qsTr("Chinese, Simplified"), qsTr("Chinese, Traditional"), qsTr("Spanish"), qsTr("German"), qsTr("French"), qsTr("Italian"), qsTr("Native")] }
                Label { text: qsTr("CPU cores:") }
                SquareSpinBox { id: cpuCores; from: 0; to: 1024; editable: true; live: true }
                SquareCheckBox { id: preventSavefiles; text: qsTr("Prevent writing to disk"); Layout.columnSpan: 2 }
                SquareCheckBox { id: virtualSteam; text: qsTr("Virtual Steam client"); Layout.columnSpan: 2 }
                SquareCheckBox { id: allowDownloads; text: qsTr("Allow downloading missing libraries"); tristate: true; Layout.columnSpan: 2 }
            }
        }
        FlatGroupBox {
            Material.roundedScale: Material.NotRounded
            title: qsTr("Savestates"); Layout.fillWidth: true
            GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                SquareCheckBox { id: incrementalSavestates; text: qsTr("Incremental savestates") }
                SquareCheckBox { id: compressedSavestates; text: qsTr("Compressed savestates") }
                SquareCheckBox { id: skipUnmappedPages; text: qsTr("Skip unmapped pages") }
                SquareCheckBox { id: forkSavestates; text: qsTr("Fork to save states") }
            }
        }
        FlatGroupBox {
            Material.roundedScale: Material.NotRounded
            title: qsTr("Timing"); Layout.fillWidth: true; enabled: root.inactive
            ColumnLayout {
                FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Time tracking"); Layout.fillWidth: true
                    GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                        SquareCheckBox { id: timeTime; text: qsTr("time()") }
                        SquareCheckBox { id: timeSdlGetTicks; text: qsTr("SDL_GetTicks()") }
                        SquareCheckBox { id: timeGettimeofday; text: qsTr("gettimeofday()") }
                        SquareCheckBox { id: timeSdlGetPerformance; text: qsTr("SDL_GetPerformanceCounter()") }
                        SquareCheckBox { id: timeClock; text: qsTr("clock()") }
                        SquareCheckBox { id: timeGetTickCount; text: qsTr("GetTickCount()") }
                        SquareCheckBox { id: timeClockGettimeRealtime; text: qsTr("clock_gettime() realtime") }
                        SquareCheckBox { id: timeGetTickCount64; text: qsTr("GetTickCount64()") }
                        SquareCheckBox { id: timeClockGettimeMonotonic; text: qsTr("clock_gettime() monotonic") }
                        SquareCheckBox { id: timeQueryPerformanceCounter; text: qsTr("QueryPerformanceCounter()") }
                    }
                }
                GridLayout { columns: 2; Label { text: qsTr("Wait timeout:") }
                    SquareComboBox { Material.roundedScale: Material.NotRounded; id: waitTimeout; Layout.fillWidth: true; model: [qsTr("Native waits"), qsTr("Infinite waits"), qsTr("Full infinite waits"), qsTr("Finite waits"), qsTr("Full waits"), qsTr("No waits")] }
                    Label { text: qsTr("Sleep handling:") }
                    SquareComboBox { Material.roundedScale: Material.NotRounded; id: sleepHandling; Layout.fillWidth: true; model: [qsTr("Never advance time"), qsTr("Advance time on main thread"), qsTr("Always advance time")] }
                }
                FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Asynchronous events"); Layout.fillWidth: true
                    GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                        SquareCheckBox { id: asyncJsdev; text: qsTr("jsdev") }
                        SquareCheckBox { id: asyncEvdev; text: qsTr("evdev") }
                        SquareCheckBox { id: asyncXBegin; text: qsTr("XEvents at frame beginning") }
                        SquareCheckBox { id: asyncXEnd; text: qsTr("XEvents at frame end") }
                        SquareCheckBox { id: asyncSdlBegin; text: qsTr("SDL events at frame beginning") }
                        SquareCheckBox { id: asyncSdlEnd; text: qsTr("SDL events at frame end") }
                    }
                }
            }
        }
    }
    component MoviePage: ColumnLayout {
        readonly property bool valid: autosaveDelay.acceptableInput
        function applySettings(config) {
            movieEnd.currentIndex = config.onMovieEnd
            autosaveEnabled.checked = config.autosave
            autosaveDelay.text = String(config.autosaveDelaySec)
            autosaveFrames.value = config.autosaveFrames
            autosaveCount.value = config.autosaveCount
        }
        function settings() {
            return {
                onMovieEnd: movieEnd.currentIndex,
                autosave: autosaveEnabled.checked,
                autosaveDelaySec: Number(autosaveDelay.text),
                autosaveFrames: autosaveFrames.value,
                autosaveCount: autosaveCount.value
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("General"); Layout.fillWidth: true
            RowLayout { anchors.left: parent.left; anchors.right: parent.right; Label { text: qsTr("On Movie End:") }
                SquareComboBox { Material.roundedScale: Material.NotRounded; id: movieEnd; Layout.fillWidth: true; model: [qsTr("Keep Reading"), qsTr("Switch to Writing")] }
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: ""; Layout.fillWidth: true
            ColumnLayout { anchors.left: parent.left; anchors.right: parent.right
                SquareCheckBox { id: autosaveEnabled; text: qsTr("Autosave") }
                GridLayout { columns: 2; Layout.fillWidth: true; enabled: autosaveEnabled.checked
                    Label { text: qsTr("Minimum delay between autosaves (sec):"); Layout.fillWidth: true; wrapMode: Text.Wrap }
                    SquareTextField {
                        id: autosaveDelay
                        Layout.fillWidth: true
                        validator: DoubleValidator { bottom: 0; top: 1000000000; locale: "C" }
                    }
                    Label { text: qsTr("Minimum advanced frames between autosaves:"); Layout.fillWidth: true; wrapMode: Text.Wrap }
                    SquareSpinBox { id: autosaveFrames; from: 0; to: 1000000000; editable: true; live: true; Layout.fillWidth: true }
                    Label { text: qsTr("Maximum autosave count:"); Layout.fillWidth: true; wrapMode: Text.Wrap }
                    SquareSpinBox { id: autosaveCount; from: 0; to: 1000000000; editable: true; live: true; Layout.fillWidth: true }
                }
            }
        }
        Item { Layout.fillHeight: true }
    }
    component InputPage: ColumnLayout {
        function applySettings(config) {
            mouseSupport.checked = config.mouseSupport
            warpMouse.checked = config.warpMouse
            preventMouseWarp.checked = config.preventMouseWarp
            controllerCount.currentIndex = config.controllers
        }
        function settings() {
            return {
                mouseSupport: mouseSupport.checked,
                warpMouse: warpMouse.checked,
                preventMouseWarp: preventMouseWarp.checked,
                controllers: controllerCount.currentIndex
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Mouse"); Layout.fillWidth: true
            ColumnLayout { anchors.left: parent.left
                SquareCheckBox { id: mouseSupport; text: qsTr("Mouse support"); enabled: root.inactive }
                SquareCheckBox { id: warpMouse; text: qsTr("Warp mouse to center") }
                SquareCheckBox { id: preventMouseWarp; text: qsTr("Prevent mouse warping") }
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Joystick"); Layout.fillWidth: true
            RowLayout { anchors.left: parent.left; anchors.right: parent.right; Label { text: qsTr("Joystick support:") }
                SquareComboBox { Material.roundedScale: Material.NotRounded; id: controllerCount; Layout.fillWidth: true; model: [qsTr("None"), "1", "2", "3", "4"]; enabled: root.inactive }
            }
        }
        Item { Layout.fillHeight: true }
    }
    component AudioPage: GridLayout {
        id: audioPageRoot
        columns: width >= 580 ? 2 : 1
        property real configuredGain: 0
        function applySettings(config) {
            audioFrequency.currentIndex = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000, 0].indexOf(config.audioFrequency)
            audioBitdepth.currentIndex = [8, 16, 32, 0].indexOf(config.audioBitdepth)
            audioChannels.currentIndex = [1, 2, 0].indexOf(config.audioChannels)
            audioMute.checked = config.audioMute
            audioDisabled.checked = config.audioDisabled
            openalSoft.checked = config.openalSoft
            configuredGain = config.audioGain
            gainSlider.value = Math.round(configuredGain * 100)
        }
        function settings() {
            return {
                audioFrequency: [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000, 0][audioFrequency.currentIndex],
                audioBitdepth: [8, 16, 32, 0][audioBitdepth.currentIndex],
                audioChannels: [1, 2, 0][audioChannels.currentIndex],
                audioMute: audioMute.checked,
                audioDisabled: audioDisabled.checked,
                openalSoft: openalSoft.checked,
                audioGain: gainSlider.value === Math.round(configuredGain * 100) ? configuredGain : gainSlider.value / 100
            }
        }
        ColumnLayout { Layout.fillWidth: true
            FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Audio Format"); Layout.fillWidth: true
                GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                    Label { text: qsTr("Sample rate:") }
                    SquareComboBox { Material.roundedScale: Material.NotRounded; id: audioFrequency; Layout.fillWidth: true; model: ["8000 Hz", "11025 Hz", "12000 Hz", "16000 Hz", "22050 Hz", "24000 Hz", "32000 Hz", "44100 Hz", "48000 Hz", qsTr("Auto")]; enabled: root.inactive }
                    Label { text: qsTr("Bit depth:") }
                    SquareComboBox { Material.roundedScale: Material.NotRounded; id: audioBitdepth; Layout.fillWidth: true; model: ["8 bit", "16 bit", "32 bit", qsTr("Auto")]; enabled: root.inactive }
                    Label { text: qsTr("Channels:") }
                    SquareComboBox { Material.roundedScale: Material.NotRounded; id: audioChannels; Layout.fillWidth: true; model: [qsTr("Mono"), qsTr("Stereo"), qsTr("Auto")]; enabled: root.inactive }
                }
            }
            FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Audio Control"); Layout.fillWidth: true
                ColumnLayout { anchors.left: parent.left
                    SquareCheckBox { id: audioMute; text: qsTr("Mute") }
                    SquareCheckBox { id: audioDisabled; text: qsTr("Disable"); enabled: root.inactive }
                    SquareCheckBox { id: openalSoft; text: qsTr("Prefer OpenAL Soft"); enabled: root.inactive }
                }
            }
            Item { Layout.fillHeight: true }
        }
        FlatGroupBox {
            Material.roundedScale: Material.NotRounded
            title: qsTr("Audio Gain")
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            RowLayout {
                anchors.left: parent.left; anchors.right: parent.right
                Slider { id: gainSlider; from: 0; to: 100; stepSize: 1; Layout.fillWidth: true; onValueChanged: gainValue.value = value }
                SquareSpinBox { id: gainValue; from: 0; to: 100; editable: true; live: true; onValueModified: gainSlider.value = value }
            }
        }
    }
    component VideoPage: ColumnLayout {
        function applySettings(config) {
            const width = config.screenWidth
            const height = config.screenHeight
            let commonIndex = -1
            for (let i = 0; i < resolutionOptions.count; ++i) {
                if (resolutionOptions.textAt(i).startsWith(width + "x" + height + " "))
                    commonIndex = i
            }
            resolutionOptions.currentIndex = Math.max(0, commonIndex)
            customWidth.value = width || 640
            customHeight.value = height || 480
            if (width === 0 || height === 0) {
                nativeRes.checked = true
            } else if (commonIndex >= 0) {
                commonRes.checked = true
            } else {
                customRes.checked = true
            }
            osdEnabled.checked = config.osd
            osdEncode.checked = config.osdEncode
            softwareRendering.checked = config.openglSoft
            openglQuality.currentIndex = config.openglQuality
        }
        function settings() {
            let width = 0
            let height = 0
            if (commonRes.checked) {
                const dimensions = resolutionOptions.currentText.split(" ")[0].split("x")
                width = Number(dimensions[0])
                height = Number(dimensions[1])
            } else if (customRes.checked) {
                width = customWidth.value
                height = customHeight.value
            }
            return {
                screenWidth: width,
                screenHeight: height,
                osd: osdEnabled.checked,
                osdEncode: osdEncode.checked,
                openglSoft: softwareRendering.checked,
                openglQuality: openglQuality.currentIndex
            }
        }
        ButtonGroup { id: resolutionGroup }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Screen resolution"); Layout.fillWidth: true; enabled: root.inactive
            GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 3
                SquareRadioButton { id: nativeRes; text: qsTr("Native"); ButtonGroup.group: resolutionGroup; Layout.columnSpan: 3 }
                SquareRadioButton { id: commonRes; text: qsTr("Common"); ButtonGroup.group: resolutionGroup }
                SquareComboBox { Material.roundedScale: Material.NotRounded; id: resolutionOptions; Layout.columnSpan: 2; Layout.fillWidth: true; model: ["640x480 (4:3)", "800x600 (4:3)", "1024x768 (4:3)", "1280x720 (16:9)", "1280x800 (16:10)", "1400x1050 (4:3)", "1440x900 (16:10)", "1600x900 (16:9)", "1680x1050 (16:10)", "1920x1080 (16:9)", "1920x1200 (16:10)", "2560x1440 (16:9)", "3840x2160 (16:9)"]; enabled: commonRes.checked; onActivated: commonRes.checked = true }
                SquareRadioButton { id: customRes; text: qsTr("Custom"); ButtonGroup.group: resolutionGroup }
                SquareSpinBox { id: customWidth; from: 1; to: 65536; editable: true; live: true; enabled: customRes.checked }
                SquareSpinBox { id: customHeight; from: 1; to: 65536; editable: true; live: true; enabled: customRes.checked }
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("On-screen display"); Layout.fillWidth: true
            ColumnLayout { anchors.left: parent.left
                SquareCheckBox { id: osdEnabled; text: qsTr("Main Menu") }
                SquareCheckBox { id: osdEncode; text: qsTr("OSD on video encode") }
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Rendering"); Layout.fillWidth: true; enabled: root.inactive
            ColumnLayout { anchors.left: parent.left
                SquareCheckBox { id: softwareRendering; text: qsTr("Force software rendering") }
                SquareComboBox { Material.roundedScale: Material.NotRounded; id: openglQuality; Layout.fillWidth: true; model: [qsTr("Normal"), qsTr("Fast"), qsTr("Fastest")] }
            }
        }
        Item { Layout.fillHeight: true }
    }
    component DebugPage: ColumnLayout {
        id: debugPageRoot
        function applySettings(config) {
            uncontrolledTime.checked = config.uncontrolledTime
            nativeFileIO.checked = config.nativeFileIO
            nativeEvents.checked = config.nativeEvents
            nativeInternet.checked = config.nativeInternet
            mainFirstThread.checked = config.mainFirstThread
            sigintUponLaunch.checked = config.sigintUponLaunch
            loggingDestination.currentIndex = config.loggingStatus
            loggingLevel.value = config.loggingLevel
            straceEvents.text = config.straceEvents
            loggingMainThread.checked = !!config.loggingMainThread
            loggingTODO.checked = !!config.loggingTODO
            const states = config.loggingCategories || []
            for (let i = 0; i < logPrintCategories.count; ++i) {
                const control = logPrintCategories.itemAt(i)
                if (control && i < states.length)
                    control.checkState = states[i]
            }
        }
        function categoryStates() {
            const states = []
            for (let i = 0; i < logPrintCategories.count; ++i)
                states.push(logPrintCategories.itemAt(i).checkState)
            return states
        }
        function setAllCategories(state) {
            for (let i = 0; i < logPrintCategories.count; ++i)
                logPrintCategories.itemAt(i).checkState = state
        }
        function settings() {
            return {
                uncontrolledTime: uncontrolledTime.checked,
                nativeFileIO: nativeFileIO.checked,
                nativeEvents: nativeEvents.checked,
                nativeInternet: nativeInternet.checked,
                mainFirstThread: mainFirstThread.checked,
                straceEvents: straceEvents.text,
                sigintUponLaunch: sigintUponLaunch.checked,
                loggingStatus: loggingDestination.currentIndex,
                loggingLevel: loggingLevel.value,
                loggingMainThread: loggingMainThread.checked,
                loggingTODO: loggingTODO.checked,
                loggingCategories: categoryStates()
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("General"); Layout.fillWidth: true; enabled: root.inactive
            GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                SquareCheckBox { id: uncontrolledTime; text: qsTr("Uncontrolled time") }
                SquareCheckBox { id: nativeFileIO; text: qsTr("Native file IO") }
                SquareCheckBox { id: nativeEvents; text: qsTr("Native events") }
                SquareCheckBox { id: nativeInternet; text: qsTr("Native internet"); checked: true }
                SquareCheckBox { id: mainFirstThread; text: qsTr("Keep main first thread") }
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Debugger"); Layout.fillWidth: true
            GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                Label { text: qsTr("Raise SIGINT upon game launch:") }
                SquareCheckBox { id: sigintUponLaunch }
                Label { text: qsTr("Strace traced events (-e):") }
                SquareTextField { id: straceEvents; Layout.fillWidth: true }
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Logging"); Layout.fillWidth: true
            ColumnLayout { anchors.left: parent.left; anchors.right: parent.right
                SquareComboBox { Material.roundedScale: Material.NotRounded; id: loggingDestination; Layout.fillWidth: true; model: [qsTr("Disabled logging"), qsTr("Log to console"), qsTr("Log to file")] }
                FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Level"); Layout.fillWidth: true
                    ColumnLayout { anchors.left: parent.left; anchors.right: parent.right
                        Slider { id: loggingLevel; from: 0; to: 6; stepSize: 1; value: 0; Layout.fillWidth: true }
                        RowLayout { Layout.fillWidth: true
                            Repeater { model: [qsTr("Fatal"), qsTr("Error"), qsTr("Warn"), qsTr("Info"), qsTr("Debug"), qsTr("Trace"), qsTr("Stack")]
                                Label { text: modelData; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter }
                            }
                        }
                    }
                }
                FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Print"); Layout.fillWidth: true
                    ColumnLayout { anchors.left: parent.left; anchors.right: parent.right
                        RowLayout {
                            SquareButton { text: qsTr("All"); onClicked: debugPageRoot.setAllCategories(Qt.Checked) }
                            SquareButton { text: qsTr("Default"); onClicked: debugPageRoot.setAllCategories(Qt.PartiallyChecked) }
                            SquareCheckBox { id: loggingMainThread; text: qsTr("Main Thread") }
                            SquareCheckBox { id: loggingTODO; text: qsTr("TODO") }
                        }
                        GridLayout { Layout.fillWidth: true; columns: width >= 650 ? 5 : width >= 440 ? 4 : width >= 340 ? 3 : 2
                            Repeater {
                                id: logPrintCategories
                                model: [qsTr("AV Dumping"), qsTr("Checkpoint"), qsTr("Events"), qsTr("File IO"), qsTr("Hacks"), qsTr("Hook"), qsTr("Joystick"), qsTr("Keyboard"), qsTr("Locale"), qsTr("Mouse"), qsTr("OpenGL/Vulkan"), qsTr("Random"), qsTr("SDL"), qsTr("Signals"), qsTr("Sleep"), qsTr("Socket"), qsTr("Sound"), qsTr("Steam"), qsTr("System"), qsTr("Time Get"), qsTr("Time Set"), qsTr("Timers"), qsTr("Threads"), qsTr("Wait"), qsTr("Windows"), qsTr("Wine")]
                                SquareCheckBox {
                                    required property string modelData
                                    text: modelData
                                    tristate: true
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    component GameSpecificPage: GridLayout {
        columns: width >= 540 ? 2 : 1
        function applySettings(config) {
            timingCeleste.checked = !!(config.gameSpecificTiming & 1)
            timingArma.checked = !!(config.gameSpecificTiming & 2)
            syncCeleste.checked = !!(config.gameSpecificSync & 1)
            syncWitness.checked = !!(config.gameSpecificSync & 2)
            syncJobs.checked = !!(config.gameSpecificSync & 4)
            syncLoads.checked = !!(config.gameSpecificSync & 8)
            syncReads.checked = !!(config.gameSpecificSync & 16)
            syncVideo.checked = !!(config.gameSpecificSync & 32)
        }
        function settings() {
            return {
                gameSpecificTiming: (timingCeleste.checked ? 1 : 0)
                    | (timingArma.checked ? 2 : 0),
                gameSpecificSync: (syncCeleste.checked ? 1 : 0)
                    | (syncWitness.checked ? 2 : 0)
                    | (syncJobs.checked ? 4 : 0)
                    | (syncLoads.checked ? 8 : 0)
                    | (syncReads.checked ? 16 : 0)
                    | (syncVideo.checked ? 32 : 0)
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Timing settings"); Layout.fillWidth: true; Layout.alignment: Qt.AlignTop; enabled: root.inactive
            ColumnLayout { anchors.left: parent.left
                SquareCheckBox { id: timingCeleste; text: qsTr("Celeste") }
                SquareCheckBox { id: timingArma; text: qsTr("Arma Cold War Assault") }
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("Sync settings"); Layout.fillWidth: true; enabled: root.inactive
            ColumnLayout { anchors.left: parent.left
                SquareCheckBox { id: syncCeleste; text: qsTr("Celeste") }
                SquareCheckBox { id: syncWitness; text: qsTr("The Witness") }
                SquareCheckBox { id: syncJobs; text: qsTr("Unity Jobs") }
                SquareCheckBox { id: syncLoads; text: qsTr("Unity Loads") }
                SquareCheckBox { id: syncReads; text: qsTr("Unity Reads") }
                SquareCheckBox { id: syncVideo; text: qsTr("Unity Video") }
            }
        }
    }
    component PathsPage: ColumnLayout {
        id: pathsPage
        function applySettings(settings) {
            dataPath.text = settings.data ?? ""
            movieBackupPath.text = settings.movieBackup ?? ""
            savestatePath.text = settings.savestate ?? ""
        }
        function settings() {
            return {
                data: dataPath.text,
                movieBackup: movieBackupPath.text,
                savestate: savestatePath.text
            }
        }
        function directoryUrl(path) {
            return path ? "file:" + encodeURIComponent(path).replace(/%2F/gi, "/") : ""
        }
        function browse(field, title) {
            folderDialog.targetField = field
            folderDialog.title = title
            folderDialog.currentFolder = directoryUrl(field.text)
            folderDialog.open()
        }
        function openDirectory(field) {
            if (field.text && !Qt.openUrlExternally(directoryUrl(field.text)))
                dialog.actionError = qsTr("Could not open directory: %1").arg(field.text)
        }
        FolderDialog {
            id: folderDialog
            property var targetField
            onAccepted: {
                if (targetField && dialog.visible && dialog.ready)
                    targetField.text = root.backend.localFilePath(selectedFolder)
            }
        }
        FlatGroupBox { Material.roundedScale: Material.NotRounded; title: qsTr("General"); Layout.fillWidth: true
            GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 3
                Label { text: qsTr("Data path:"); Layout.columnSpan: 3 }
                SquareTextField { id: dataPath; Layout.fillWidth: true }
                SquareButton { text: qsTr("Browse..."); onClicked: pathsPage.browse(dataPath, qsTr("Choose a data path")) }
                SquareButton { text: qsTr("Open Dir..."); enabled: !!dataPath.text; onClicked: pathsPage.openDirectory(dataPath) }
                Label { text: qsTr("Backup movie path:"); Layout.columnSpan: 3 }
                SquareTextField { id: movieBackupPath; Layout.fillWidth: true }
                SquareButton { text: qsTr("Browse..."); onClicked: pathsPage.browse(movieBackupPath, qsTr("Choose a temporary movie path")) }
                SquareButton { text: qsTr("Open Dir..."); enabled: !!movieBackupPath.text; onClicked: pathsPage.openDirectory(movieBackupPath) }
                Label { text: qsTr("Savestates path:"); Layout.columnSpan: 3 }
                SquareTextField { id: savestatePath; Layout.fillWidth: true }
                SquareButton { text: qsTr("Browse..."); onClicked: pathsPage.browse(savestatePath, qsTr("Choose a savestates path")) }
                SquareButton { text: qsTr("Open Dir..."); enabled: !!savestatePath.text; onClicked: pathsPage.openDirectory(savestatePath) }
            }
        }
        Item { Layout.fillHeight: true }
    }
}
