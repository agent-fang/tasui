import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Item {
    id: root
    property var backend
    readonly property bool inactive: !backend || !backend.sessionRunning
    function open(surfaceId) {
        if (surfaceId === "executable-options" || surfaceId === "executable") {
            executableOptions.open(surfaceId)
            return
        }
        if (surfaceId === "movie-settings" || surfaceId === "moviesettings") {
            movieSettings.open()
            return
        }
        const ids = ["settings-runtime", "settings-movie", "settings-input", "settings-audio", "settings-video", "settings-debug", "settings-game-specific", "settings-paths"]
        const aliases = ["runtime", "movie", "input", "audio", "video", "debug", "game", "path"]
        let index = ids.indexOf(surfaceId)
        if (index < 0) index = aliases.indexOf(surfaceId)
        if (index >= 0) tabs.currentIndex = index
        dialog.open()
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
        id: dialog
        modal: true
        title: qsTr("Settings")
        width: 820
        height: 700
        anchors.centerIn: Overlay.overlay
        standardButtons: Dialog.Close
        onOpened: {
            backend.loadRuntimeSettings()
            backend.loadMoviePreferences()
            backend.loadPathSettings()
        }
        onClosed: {
            runtimePage.saveSettings(inputPage, audioPage, videoPage, debugPage, gamePage)
            moviePage.saveSettings()
        }
        ColumnLayout {
            anchors.fill: parent
            TabBar {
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
                ScrollView { clip: true; RuntimePage { id: runtimePage; backend: root.backend } }
                ScrollView { clip: true; MoviePage { id: moviePage; backend: root.backend } }
                ScrollView { clip: true; InputPage { id: inputPage; backend: root.backend } }
                ScrollView { clip: true; AudioPage { id: audioPage; backend: root.backend } }
                ScrollView { clip: true; VideoPage { id: videoPage; backend: root.backend } }
                ScrollView { clip: true; DebugPage { id: debugPage; backend: root.backend } }
                ScrollView { clip: true; GameSpecificPage { id: gamePage; backend: root.backend } }
                ScrollView { clip: true; PathsPage { backend: root.backend } }
        }
    }
    }


    component RuntimePage: ColumnLayout {
        id: page
        property var backend
        property bool settingsLoaded: false
        property var timeTrackingControls: [timeTime, timeGettimeofday, timeClock, timeClockGettimeRealtime,
                                            timeClockGettimeMonotonic, timeSdlGetTicks, timeSdlGetPerformance,
                                            timeGetTickCount, timeGetTickCount64, timeQueryPerformanceCounter]
        function applySettings(config) {
            if (!config || Object.keys(config).length === 0) return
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
            const thresholds = config.timeTracking ?? []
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
        function saveSettings(inputPage, audioPage, videoPage, debugPage, gamePage) {
            if (backend && settingsLoaded) {
                var settings = {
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
                timeTracking: timeTrackingControls.map(control => control.checked ? 100 : -1),
                waitTimeout: waitTimeout.currentIndex,
                sleepHandling: sleepHandling.currentIndex,
                asyncEvents: (asyncJsdev.checked ? 1 : 0)
                    | (asyncEvdev.checked ? 2 : 0)
                    | (asyncXBegin.checked ? 4 : 0)
                    | (asyncXEnd.checked ? 8 : 0)
                    | (asyncSdlBegin.checked ? 16 : 0)
                    | (asyncSdlEnd.checked ? 32 : 0)
                }
                if (inputPage && inputPage.settingsLoaded)
                    Object.assign(settings, inputPage.settings())
                if (audioPage && audioPage.settingsLoaded)
                    Object.assign(settings, audioPage.settings())
                if (videoPage && videoPage.settingsLoaded)
                    Object.assign(settings, videoPage.settings())
                if (debugPage && debugPage.settingsLoaded)
                    Object.assign(settings, debugPage.settings())
                if (gamePage && gamePage.settingsLoaded)
                    Object.assign(settings, gamePage.settings())
                backend.saveRuntimeSettings(settings)
            }
        }
        Connections {
            target: backend
            function onRuntimeSettingsChanged() { page.applySettings(backend.runtimeSettings) }
        }
        width: 760
        GroupBox {
            title: qsTr("General"); Layout.fillWidth: true
            GridLayout {
                anchors.left: parent.left; anchors.right: parent.right; columns: 2
                Label { text: qsTr("Force locale:") }
                ComboBox { id: localeOption; Layout.fillWidth: true; model: [qsTr("English"), qsTr("Japanese"), qsTr("Korean"), qsTr("Chinese, Simplified"), qsTr("Chinese, Traditional"), qsTr("Spanish"), qsTr("German"), qsTr("French"), qsTr("Italian"), qsTr("Native")] }
                Label { text: qsTr("CPU cores:") }
                SpinBox { id: cpuCores; from: 0; to: 1024; value: 0 }
                CheckBox { id: preventSavefiles; text: qsTr("Prevent writing to disk"); Layout.columnSpan: 2 }
                CheckBox { id: virtualSteam; text: qsTr("Virtual Steam client"); Layout.columnSpan: 2 }
                CheckBox { id: allowDownloads; text: qsTr("Allow downloading missing libraries"); tristate: true; Layout.columnSpan: 2 }
            }
        }
        GroupBox {
            title: qsTr("Savestates"); Layout.fillWidth: true
            GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                CheckBox { id: incrementalSavestates; text: qsTr("Incremental savestates") }
                CheckBox { id: compressedSavestates; text: qsTr("Compressed savestates") }
                CheckBox { id: skipUnmappedPages; text: qsTr("Skip unmapped pages") }
                CheckBox { id: forkSavestates; text: qsTr("Fork to save states") }
            }
        }
        GroupBox {
            title: qsTr("Timing"); Layout.fillWidth: true; enabled: root.inactive
            ColumnLayout {
                GroupBox { title: qsTr("Time tracking"); Layout.fillWidth: true
                    GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                        CheckBox { id: timeTime; text: qsTr("time()") }
                        CheckBox { id: timeSdlGetTicks; text: qsTr("SDL_GetTicks()") }
                        CheckBox { id: timeGettimeofday; text: qsTr("gettimeofday()") }
                        CheckBox { id: timeSdlGetPerformance; text: qsTr("SDL_GetPerformanceCounter()") }
                        CheckBox { id: timeClock; text: qsTr("clock()") }
                        CheckBox { id: timeGetTickCount; text: qsTr("GetTickCount()") }
                        CheckBox { id: timeClockGettimeRealtime; text: qsTr("clock_gettime() realtime") }
                        CheckBox { id: timeGetTickCount64; text: qsTr("GetTickCount64()") }
                        CheckBox { id: timeClockGettimeMonotonic; text: qsTr("clock_gettime() monotonic") }
                        CheckBox { id: timeQueryPerformanceCounter; text: qsTr("QueryPerformanceCounter()") }
                    }
                }
                GridLayout { columns: 2; Label { text: qsTr("Wait timeout:") }
                    ComboBox { id: waitTimeout; Layout.fillWidth: true; model: [qsTr("Native waits"), qsTr("Infinite waits"), qsTr("Full infinite waits"), qsTr("Finite waits"), qsTr("Full waits"), qsTr("No waits")] }
                    Label { text: qsTr("Sleep handling:") }
                    ComboBox { id: sleepHandling; Layout.fillWidth: true; model: [qsTr("Never advance time"), qsTr("Advance time on main thread"), qsTr("Always advance time")] }
                }
                GroupBox { title: qsTr("Asynchronous events"); Layout.fillWidth: true
                    GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                        CheckBox { id: asyncJsdev; text: qsTr("jsdev") }
                        CheckBox { id: asyncEvdev; text: qsTr("evdev") }
                        CheckBox { id: asyncXBegin; text: qsTr("XEvents at frame beginning") }
                        CheckBox { id: asyncXEnd; text: qsTr("XEvents at frame end") }
                        CheckBox { id: asyncSdlBegin; text: qsTr("SDL events at frame beginning") }
                        CheckBox { id: asyncSdlEnd; text: qsTr("SDL events at frame end") }
                    }
                }
            }
        }
    }
    component MoviePage: ColumnLayout {
        id: moviePageRoot
        property var backend
        property bool settingsLoaded: false
        function applySettings(config) {
            if (!config || Object.keys(config).length === 0) return
            movieEnd.currentIndex = config.onMovieEnd
            autosaveEnabled.checked = config.autosave
            autosaveDelay.text = String(config.autosaveDelaySec)
            autosaveFrames.value = config.autosaveFrames
            autosaveCount.value = config.autosaveCount
            settingsLoaded = true
        }
        function saveSettings() {
            if (backend && settingsLoaded) backend.saveMoviePreferences({
                onMovieEnd: movieEnd.currentIndex,
                autosave: autosaveEnabled.checked,
                autosaveDelaySec: Number(autosaveDelay.text),
                autosaveFrames: autosaveFrames.value,
                autosaveCount: autosaveCount.value
            })
        }
        Connections {
            target: backend
            function onMoviePreferencesChanged() { moviePageRoot.applySettings(backend.moviePreferences) }
        }
        width: 760
        GroupBox { title: qsTr("General"); Layout.fillWidth: true
            RowLayout { anchors.left: parent.left; anchors.right: parent.right; Label { text: qsTr("On Movie End:") }
                ComboBox { id: movieEnd; Layout.fillWidth: true; model: [qsTr("Keep Reading"), qsTr("Switch to Writing")] }
            }
        }
        GroupBox { title: ""; Layout.fillWidth: true
            ColumnLayout { anchors.left: parent.left; anchors.right: parent.right
                CheckBox { id: autosaveEnabled; text: qsTr("Autosave") }
                GridLayout { columns: 2; enabled: autosaveEnabled.checked
                    Label { text: qsTr("Minimum delay between autosaves (sec):") }
                    TextField { id: autosaveDelay; validator: DoubleValidator { bottom: 0; top: 1000000000 }
                        Layout.fillWidth: true
                    }
                    Label { text: qsTr("Minimum advanced frames between autosaves:") }
                    SpinBox { id: autosaveFrames; from: 0; to: 1000000000; Layout.fillWidth: true }
                    Label { text: qsTr("Maximum autosave count:") }
                    SpinBox { id: autosaveCount; from: 0; to: 1000000000; Layout.fillWidth: true }
                }
            }
        }
        Item { Layout.fillHeight: true }
    }
    component InputPage: ColumnLayout {
        id: inputPageRoot
        property var backend
        property bool settingsLoaded: false
        function applySettings(config) {
            if (!config || Object.keys(config).length === 0) return
            mouseSupport.checked = config.mouseSupport
            warpMouse.checked = config.warpMouse
            preventMouseWarp.checked = config.preventMouseWarp
            controllerCount.currentIndex = config.controllers
            settingsLoaded = true
        }
        function settings() {
            return {
                mouseSupport: mouseSupport.checked,
                warpMouse: warpMouse.checked,
                preventMouseWarp: preventMouseWarp.checked,
                controllers: controllerCount.currentIndex
            }
        }
        Connections {
            target: backend
            function onRuntimeSettingsChanged() { inputPageRoot.applySettings(backend.runtimeSettings) }
        }
        GroupBox { title: qsTr("Mouse"); Layout.fillWidth: true
            ColumnLayout { anchors.left: parent.left
                CheckBox { id: mouseSupport; text: qsTr("Mouse support"); enabled: root.inactive }
                CheckBox { id: warpMouse; text: qsTr("Warp mouse to center") }
                CheckBox { id: preventMouseWarp; text: qsTr("Prevent mouse warping") }
            }
        }
        GroupBox { title: qsTr("Joystick"); Layout.fillWidth: true
            RowLayout { anchors.left: parent.left; anchors.right: parent.right; Label { text: qsTr("Joystick support:") }
                ComboBox { id: controllerCount; Layout.fillWidth: true; model: [qsTr("None"), "1", "2", "3", "4"]; enabled: root.inactive }
            }
        }
        Item { Layout.fillHeight: true }
    }
    component AudioPage: RowLayout {
        id: audioPageRoot
        property var backend
        property bool settingsLoaded: false
        function applySettings(config) {
            if (!config || Object.keys(config).length === 0) return
            audioFrequency.currentIndex = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000, 0].indexOf(config.audioFrequency)
            audioBitdepth.currentIndex = [8, 16, 32, 0].indexOf(config.audioBitdepth)
            audioChannels.currentIndex = [1, 2, 0].indexOf(config.audioChannels)
            audioMute.checked = config.audioMute
            audioDisabled.checked = config.audioDisabled
            openalSoft.checked = config.openalSoft
            gainSlider.value = Math.round(config.audioGain * 100)
            gainValue.value = gainSlider.value
            settingsLoaded = true
        }
        function settings() {
            return {
                audioFrequency: [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000, 0][audioFrequency.currentIndex],
                audioBitdepth: [8, 16, 32, 0][audioBitdepth.currentIndex],
                audioChannels: [1, 2, 0][audioChannels.currentIndex],
                audioMute: audioMute.checked,
                audioDisabled: audioDisabled.checked,
                openalSoft: openalSoft.checked,
                audioGain: gainSlider.value / 100
            }
        }
        Connections {
            target: backend
            function onRuntimeSettingsChanged() { audioPageRoot.applySettings(backend.runtimeSettings) }
        }
        width: 760
        ColumnLayout { Layout.fillWidth: true
            GroupBox { title: qsTr("Audio Format"); Layout.fillWidth: true
                GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                    Label { text: qsTr("Sample rate:") }
                    ComboBox { id: audioFrequency; Layout.fillWidth: true; model: ["8000 Hz", "11025 Hz", "12000 Hz", "16000 Hz", "22050 Hz", "24000 Hz", "32000 Hz", "44100 Hz", "48000 Hz", qsTr("Auto")]; enabled: root.inactive }
                    Label { text: qsTr("Bit depth:") }
                    ComboBox { id: audioBitdepth; Layout.fillWidth: true; model: ["8 bit", "16 bit", "32 bit", qsTr("Auto")]; enabled: root.inactive }
                    Label { text: qsTr("Channels:") }
                    ComboBox { id: audioChannels; Layout.fillWidth: true; model: [qsTr("Mono"), qsTr("Stereo"), qsTr("Auto")]; enabled: root.inactive }
                }
            }
            GroupBox { title: qsTr("Audio Control"); Layout.fillWidth: true
                ColumnLayout { anchors.left: parent.left
                    CheckBox { id: audioMute; text: qsTr("Mute") }
                    CheckBox { id: audioDisabled; text: qsTr("Disable"); enabled: root.inactive }
                    CheckBox { id: openalSoft; text: qsTr("Prefer OpenAL Soft"); enabled: root.inactive }
                }
            }
            Item { Layout.fillHeight: true }
        }
        GroupBox { title: qsTr("Audio Gain"); Layout.fillHeight: true
            ColumnLayout { anchors.fill: parent
                Slider { id: gainSlider; orientation: Qt.Vertical; from: 0; to: 100; stepSize: 1; Layout.fillHeight: true; Layout.alignment: Qt.AlignHCenter; onValueChanged: gainValue.value = Math.round(value) }
                SpinBox { id: gainValue; from: 0; to: 100; Layout.alignment: Qt.AlignHCenter; onValueModified: gainSlider.value = value }
            }
        }
    }
    component VideoPage: ColumnLayout {
        id: videoPageRoot
        property var backend
        property bool settingsLoaded: false
        function applySettings(config) {
            if (!config || Object.keys(config).length === 0) return
            let width = config.screenWidth
            let height = config.screenHeight
            let commonIndex = -1
            for (let i = 0; i < resolutionOptions.count; ++i) {
                if (resolutionOptions.textAt(i).startsWith(width + "x" + height + " "))
                    commonIndex = i
            }
            if (width === 0 || height === 0) {
                nativeRes.checked = true
            } else if (commonIndex >= 0) {
                commonRes.checked = true
                resolutionOptions.currentIndex = commonIndex
            } else {
                customRes.checked = true
                customWidth.value = width
                customHeight.value = height
            }
            osdEnabled.checked = config.osd
            osdEncode.checked = config.osdEncode
            softwareRendering.checked = config.openglSoft
            openglQuality.currentIndex = config.openglQuality
            settingsLoaded = true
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
        Connections {
            target: backend
            function onRuntimeSettingsChanged() { videoPageRoot.applySettings(backend.runtimeSettings) }
        }
        ButtonGroup { id: resolutionGroup; buttons: [nativeRes, commonRes, customRes] }
        width: 760
        GroupBox { title: qsTr("Screen resolution"); Layout.fillWidth: true; enabled: root.inactive
            GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 3
                RadioButton { id: nativeRes; text: qsTr("Native"); Layout.columnSpan: 3 }
                RadioButton { id: commonRes; text: qsTr("Common") }
                ComboBox { id: resolutionOptions; Layout.columnSpan: 2; Layout.fillWidth: true; model: ["640x480 (4:3)", "800x600 (4:3)", "1024x768 (4:3)", "1280x720 (16:9)", "1280x800 (16:10)", "1400x1050 (4:3)", "1440x900 (16:10)", "1600x900 (16:9)", "1680x1050 (16:10)", "1920x1080 (16:9)", "1920x1200 (16:10)", "2560x1440 (16:9)", "3840x2160 (16:9)"]; enabled: commonRes.checked; onActivated: commonRes.checked = true }
                RadioButton { id: customRes; text: qsTr("Custom") }
                SpinBox { id: customWidth; from: 1; to: 65536; enabled: customRes.checked; onValueModified: customRes.checked = true }
                SpinBox { id: customHeight; from: 1; to: 65536; enabled: customRes.checked; onValueModified: customRes.checked = true }
            }
        }
        GroupBox { title: qsTr("On-screen display"); Layout.fillWidth: true
            ColumnLayout { anchors.left: parent.left
                CheckBox { id: osdEnabled; text: qsTr("Main Menu") }
                CheckBox { id: osdEncode; text: qsTr("OSD on video encode") }
            }
        }
        GroupBox { title: qsTr("Rendering"); Layout.fillWidth: true; enabled: root.inactive
            ColumnLayout { anchors.left: parent.left
                CheckBox { id: softwareRendering; text: qsTr("Force software rendering") }
                ComboBox { id: openglQuality; Layout.fillWidth: true; model: [qsTr("Normal"), qsTr("Fast"), qsTr("Fastest")] }
            }
        }
        Item { Layout.fillHeight: true }
    }
    component DebugPage: ColumnLayout {
        id: debugPageRoot
        property var backend
        property bool settingsLoaded: false
        function applySettings(config) {
            if (!config || Object.keys(config).length === 0) return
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
            settingsLoaded = true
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
        Connections {
            target: backend
            function onRuntimeSettingsChanged() { debugPageRoot.applySettings(backend.runtimeSettings) }
        }
        width: 760
        GroupBox { title: qsTr("General"); Layout.fillWidth: true
            GridLayout { anchors.left: parent.left; columns: 2
                CheckBox { id: uncontrolledTime; text: qsTr("Uncontrolled time") }
                CheckBox { id: nativeFileIO; text: qsTr("Native file IO") }
                CheckBox { id: nativeEvents; text: qsTr("Native events") }
                CheckBox { id: nativeInternet; text: qsTr("Native internet"); checked: true }
                CheckBox { id: mainFirstThread; text: qsTr("Keep main first thread") }
            }
        }
        GroupBox { title: qsTr("Debugger"); Layout.fillWidth: true
            GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 2
                Label { text: qsTr("Raise SIGINT upon game launch:") }
                CheckBox { id: sigintUponLaunch }
                Label { text: qsTr("Strace traced events (-e):") }
                TextField { id: straceEvents; Layout.fillWidth: true }
            }
        }
        GroupBox { title: qsTr("Logging"); Layout.fillWidth: true
            ColumnLayout { anchors.left: parent.left; anchors.right: parent.right
                ComboBox { id: loggingDestination; Layout.fillWidth: true; model: [qsTr("Disabled logging"), qsTr("Log to console"), qsTr("Log to file")] }
                GroupBox { title: qsTr("Level"); Layout.fillWidth: true
                    ColumnLayout { anchors.left: parent.left; anchors.right: parent.right
                        Slider { id: loggingLevel; from: 0; to: 6; stepSize: 1; value: 0; Layout.fillWidth: true }
                        RowLayout { Layout.fillWidth: true
                            Repeater { model: [qsTr("Fatal"), qsTr("Error"), qsTr("Warn"), qsTr("Info"), qsTr("Debug"), qsTr("Trace"), qsTr("Stack")]
                                Label { text: modelData; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter }
                            }
                        }
                    }
                }
                GroupBox { title: qsTr("Print"); Layout.fillWidth: true
                    ColumnLayout { anchors.left: parent.left; anchors.right: parent.right
                        RowLayout {
                            Button { text: qsTr("All"); onClicked: debugPageRoot.setAllCategories(Qt.Checked) }
                            Button { text: qsTr("Default"); onClicked: debugPageRoot.setAllCategories(Qt.PartiallyChecked) }
                            CheckBox { id: loggingMainThread; text: qsTr("Main Thread") }
                            CheckBox { id: loggingTODO; text: qsTr("TODO") }
                        }
                        GridLayout { columns: 5
                            Repeater {
                                id: logPrintCategories
                                model: [qsTr("AV Dumping"), qsTr("Checkpoint"), qsTr("Events"), qsTr("File IO"), qsTr("Hacks"), qsTr("Hook"), qsTr("Joystick"), qsTr("Keyboard"), qsTr("Locale"), qsTr("Mouse"), qsTr("OpenGL/Vulkan"), qsTr("Random"), qsTr("SDL"), qsTr("Signals"), qsTr("Sleep"), qsTr("Socket"), qsTr("Sound"), qsTr("Steam"), qsTr("System"), qsTr("Time Get"), qsTr("Time Set"), qsTr("Timers"), qsTr("Threads"), qsTr("Wait"), qsTr("Windows"), qsTr("Wine")]
                                CheckBox {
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
    component GameSpecificPage: RowLayout {
        id: gamePageRoot
        property var backend
        property bool settingsLoaded: false
        function applySettings(config) {
            if (!config || Object.keys(config).length === 0) return
            timingCeleste.checked = !!(config.gameSpecificTiming & 1)
            timingArma.checked = !!(config.gameSpecificTiming & 2)
            syncCeleste.checked = !!(config.gameSpecificSync & 1)
            syncWitness.checked = !!(config.gameSpecificSync & 2)
            syncJobs.checked = !!(config.gameSpecificSync & 4)
            syncLoads.checked = !!(config.gameSpecificSync & 8)
            syncReads.checked = !!(config.gameSpecificSync & 16)
            syncVideo.checked = !!(config.gameSpecificSync & 32)
            settingsLoaded = true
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
        Connections {
            target: backend
            function onRuntimeSettingsChanged() { gamePageRoot.applySettings(backend.runtimeSettings) }
        }
        width: 760
        GroupBox { title: qsTr("Timing settings"); Layout.fillWidth: true; enabled: root.inactive
            ColumnLayout { anchors.left: parent.left
                CheckBox { id: timingCeleste; text: qsTr("Celeste") }
                CheckBox { id: timingArma; text: qsTr("Arma Cold War Assault") }
            }
        }
        GroupBox { title: qsTr("Sync settings"); Layout.fillWidth: true; enabled: root.inactive
            ColumnLayout { anchors.left: parent.left
                CheckBox { id: syncCeleste; text: qsTr("Celeste") }
                CheckBox { id: syncWitness; text: qsTr("The Witness") }
                CheckBox { id: syncJobs; text: qsTr("Unity Jobs") }
                CheckBox { id: syncLoads; text: qsTr("Unity Loads") }
                CheckBox { id: syncReads; text: qsTr("Unity Reads") }
                CheckBox { id: syncVideo; text: qsTr("Unity Video") }
            }
        }
    }
    component PathsPage: ColumnLayout {
        id: pathsPage
        property var backend
        property bool settingsLoaded: false
        function applySettings(settings) {
            if (!settings || Object.keys(settings).length === 0) return
            dataPath.text = settings.data ?? ""
            movieBackupPath.text = settings.movieBackup ?? ""
            savestatePath.text = settings.savestate ?? ""
            settingsLoaded = true
        }
        function saveSettings() {
            if (backend && settingsLoaded)
                backend.savePathSettings({
                    data: dataPath.text,
                    movieBackup: movieBackupPath.text,
                    savestate: savestatePath.text
                })
        }
        function browse(field, title) {
            folderDialog.targetField = field
            folderDialog.title = title
            folderDialog.currentFolder = field.text ? "file://" + field.text : ""
            folderDialog.open()
        }
        function openDirectory(field) {
            if (field.text)
                Qt.openUrlExternally("file://" + encodeURIComponent(field.text).replace(/%2F/gi, "/"))
        }
        Connections {
            target: backend
            function onPathSettingsChanged() { pathsPage.applySettings(backend.pathSettings) }
        }
        FolderDialog {
            id: folderDialog
            property var targetField
            onAccepted: {
                if (targetField) {
                    targetField.text = selectedFolder.toLocalFile()
                    pathsPage.saveSettings()
                }
            }
        }
        width: 760
        GroupBox { title: qsTr("General"); Layout.fillWidth: true
            GridLayout { anchors.left: parent.left; anchors.right: parent.right; columns: 4
                Label { text: qsTr("Data path:") }
                TextField {
                    id: dataPath; Layout.fillWidth: true
                    onEditingFinished: pathsPage.saveSettings()
                }
                Button { text: qsTr("Browse..."); onClicked: pathsPage.browse(dataPath, qsTr("Choose a data path")) }
                Button { text: qsTr("Open Dir..."); onClicked: pathsPage.openDirectory(dataPath) }
                Label { text: qsTr("Backup movie path:") }
                TextField {
                    id: movieBackupPath; Layout.fillWidth: true
                    onEditingFinished: pathsPage.saveSettings()
                }
                Button { text: qsTr("Browse..."); onClicked: pathsPage.browse(movieBackupPath, qsTr("Choose a temporary movie path")) }
                Button { text: qsTr("Open Dir..."); onClicked: pathsPage.openDirectory(movieBackupPath) }
                Label { text: qsTr("Savestates path:") }
                TextField {
                    id: savestatePath; Layout.fillWidth: true
                    onEditingFinished: pathsPage.saveSettings()
                }
                Button { text: qsTr("Browse..."); onClicked: pathsPage.browse(savestatePath, qsTr("Choose a savestates path")) }
                Button { text: qsTr("Open Dir..."); onClicked: pathsPage.openDirectory(savestatePath) }
            }
        }
        Item { Layout.fillHeight: true }
    }
}
