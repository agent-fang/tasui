#ifndef TASUI_BACKEND_H
#define TASUI_BACKEND_H

#include <QHash>
#include <QJSValue>
#include <QJsonObject>
#include <QPointer>
#include <QObject>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QVariantMap>

#include <functional>

#include "adapters/clipboard_archive.h"
#include "adapters/hktas_observer.h"
#include "hyprpreview.h"
#include "inputmodel.h"
#include "protocol/backend_error.h"
#include "protocol/protocol_contract.h"
class QClipboard;
class QLocalSocket;
class QJSEngine;
class QTimer;

/* Owns the headless libTAS process, the control socket and the input data
 * mirror. Requests are newline-delimited JSON over a Unix stream socket. */
class Backend : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap state READ state NOTIFY stateChanged)
    Q_PROPERTY(bool sessionRunning READ sessionRunning NOTIFY sessionRunningChanged)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    Q_PROPERTY(InputModel *inputModel READ inputModel CONSTANT)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(QVariantMap lastError READ lastError NOTIFY lastErrorChanged)
    Q_PROPERTY(QVariantMap backendInfo READ backendInfo NOTIFY backendInfoChanged)
    Q_PROPERTY(QString alertText READ alertText NOTIFY alertChanged)
    Q_PROPERTY(QString initialGame READ initialGame CONSTANT)
    Q_PROPERTY(QString initialMovie READ initialMovie CONSTANT)
    Q_PROPERTY(QVariantList markers READ markers NOTIFY markersChanged)
    Q_PROPERTY(QVariantList availableInputs READ availableInputs NOTIFY availableInputsChanged)
    Q_PROPERTY(QVariantMap movieSettings READ movieSettings NOTIFY movieSettingsChanged)
    Q_PROPERTY(QVariantMap encodeConfig READ encodeConfig NOTIFY encodeConfigChanged)
    Q_PROPERTY(QVariantMap executableOptions READ executableOptions NOTIFY executableOptionsChanged)
    Q_PROPERTY(QVariantMap runtimeSettings READ runtimeSettings NOTIFY runtimeSettingsChanged)
    Q_PROPERTY(QVariantMap moviePreferences READ moviePreferences NOTIFY moviePreferencesChanged)
    Q_PROPERTY(QVariantMap pathSettings READ pathSettings NOTIFY pathSettingsChanged)
    Q_PROPERTY(bool sessionStarting READ sessionStarting NOTIFY sessionStartingChanged)
    Q_PROPERTY(bool gameStopping READ gameStopping NOTIFY stopProgressChanged)
    Q_PROPERTY(bool stopTimedOut READ stopTimedOut NOTIFY stopProgressChanged)
    Q_PROPERTY(bool stopUnconfirmed READ stopUnconfirmed NOTIFY stopProgressChanged)
    Q_PROPERTY(bool previewPaired READ previewPaired NOTIFY previewChanged)
    Q_PROPERTY(QString previewError READ previewError NOTIFY previewChanged)
    Q_PROPERTY(QStringList recentGamePaths READ recentGamePaths NOTIFY recentPathsChanged)
    Q_PROPERTY(QStringList recentMoviePaths READ recentMoviePaths NOTIFY recentPathsChanged)
    Q_PROPERTY(QVariantList changeLogEntries READ changeLogEntries NOTIFY changeLogChanged)
    Q_PROPERTY(int changeLogIndex READ changeLogIndex NOTIFY changeLogChanged)
    Q_PROPERTY(QVariantList controllerInputs READ controllerInputs NOTIFY controllerInputsChanged)
    Q_PROPERTY(QVariantList inputMappings READ inputMappings NOTIFY inputMappingsChanged)
    Q_PROPERTY(bool inputClipboardAvailable READ inputClipboardAvailable NOTIFY inputClipboardChanged)
    Q_PROPERTY(QVariantList inputClips READ inputClips NOTIFY inputClipsChanged)
    Q_PROPERTY(QVariantMap hktasStatus READ hktasStatus NOTIFY hktasStatusChanged)

public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;

    QVariantMap state() const { return m_state; }
    bool sessionRunning() const
    {
        return m_process.state() != QProcess::NotRunning || (m_attached && connected());
    }
    bool connected() const;
    InputModel *inputModel() const { return m_inputModel; }
    QString error() const { return m_error; }
    QVariantMap lastError() const { return m_lastError.toVariantMap(); }
    QVariantMap backendInfo() const { return m_backendCapabilities.toVariantMap(m_backendSource); }
    Q_INVOKABLE bool hasCapability(const QString &capability) const;
    QString initialGame() const { return m_initialGame; }
    QString initialMovie() const { return m_initialMovie; }
    QVariantList markers() const { return m_markers; }
    QVariantList availableInputs() const { return m_availableInputs; }
    bool sessionStarting() const { return m_sessionStarting || m_gameStartPending; }
    bool gameStopping() const { return m_stopProgress != StopProgress::Idle; }
    bool stopTimedOut() const { return m_stopProgress == StopProgress::TimedOut; }
    bool stopUnconfirmed() const { return m_stopProgress == StopProgress::Unconfirmed; }
    bool previewPaired() const { return m_preview.paired(); }
    QString previewError() const { return m_preview.error(); }
    QString alertText() const { return m_alertText; }
    QVariantMap movieSettings() const { return m_movieSettings; }
    QVariantMap encodeConfig() const { return m_encodeConfig; }
    QVariantMap executableOptions() const { return m_executableOptions; }
    QVariantMap runtimeSettings() const { return m_runtimeSettings; }
    QVariantMap moviePreferences() const { return m_moviePreferences; }
    QVariantMap pathSettings() const { return m_pathSettings; }
    QStringList recentGamePaths() const { return m_recentGamePaths; }
    QStringList recentMoviePaths() const { return m_recentMoviePaths; }
    QVariantList changeLogEntries() const { return m_changeLogEntries; }
    int changeLogIndex() const { return m_changeLogIndex; }
    QVariantList controllerInputs() const { return m_controllerInputs; }
    QVariantList inputMappings() const { return m_inputMappings; }
    bool inputClipboardAvailable() const;
    QVariantList inputClips() const { return m_clipboardArchive.clips(); }
    QVariantMap hktasStatus() const { return m_hktasObserver.status(); }

    void setInitialGame(const QString &path) { m_initialGame = path; }
    void setInitialMovie(const QString &path) { m_initialMovie = path; }
    void setScriptEngine(QJSEngine *engine);
    Q_INVOKABLE void invokeTool(const QString &domain, const QString &action,
                                const QVariantMap &args, const QJSValue &callback);
    Q_INVOKABLE QString localFilePath(const QUrl &url) const;

    Q_INVOKABLE void setPreviewRect(const QRect &rect, bool controlsActive) { m_preview.setRect(rect, controlsActive); }
    Q_INVOKABLE void startSession(const QVariantMap &options);
    Q_INVOKABLE void ensureConfiguration(const QString &game);
    Q_INVOKABLE void confirmMovieOverwrite(bool accepted);
    Q_INVOKABLE void attachDebugger(const QString &mode);
    void attachToBackend(const QString &path);
    Q_INVOKABLE void stopSession();
    Q_INVOKABLE void stopGame();
    Q_INVOKABLE void forceStopGame();
    Q_INVOKABLE void pause(bool paused);
    Q_INVOKABLE void frameAdvance();
    Q_INVOKABLE void setFastForward(bool on);
    Q_INVOKABLE void saveState(int slot);
    Q_INVOKABLE void loadState(int slot);
    Q_INVOKABLE void saveMovie();
    Q_INVOKABLE void refreshInputs();
    Q_INVOKABLE void paintInput(int first, int last, int column, int value, int alternateFrom = -1);
    Q_INVOKABLE void editFrames(const QString &operation, int first, int count,
                                const QString &clipboard, const QJSValue &callback,
                                const QVariantList &ranges = {});
    Q_INVOKABLE bool saveInputClip(const QString &name);
    Q_INVOKABLE bool removeInputClip(const QString &name);
    Q_INVOKABLE bool copyInputClip(const QString &name);
    Q_INVOKABLE bool addInputKey(int qtKey, int nativeVirtualKey, const QString &text);
    Q_INVOKABLE bool editorKey(int qtKey, int nativeVirtualKey, int modifiers,
                               const QString &text, bool pressed);
    Q_INVOKABLE void editColumn(const QString &operation, int column, const QVariantMap &values);
    Q_INVOKABLE void setEditorOptions(const QVariantMap &options);
    Q_INVOKABLE void undoEditor();
    Q_INVOKABLE void redoEditor();
    Q_INVOKABLE void browseGame();
    Q_INVOKABLE void browseMovie();
    Q_INVOKABLE QString defaultMoviePath(const QString &game) const;
    Q_INVOKABLE void setSpeed(int divisor);
    Q_INVOKABLE void takeScreenshot();
    Q_INVOKABLE void addMarker(int frame, const QString &text);
    Q_INVOKABLE void removeMarker(int frame);
    Q_INVOKABLE void refreshMarkers();
    Q_INVOKABLE void toggleEncode(bool overwrite = false);
    Q_INVOKABLE void setAutoRestart(bool on);
    Q_INVOKABLE void setPauseAtFrame(int frame);
    Q_INVOKABLE void setMovieSkipSettings(bool on);
    Q_INVOKABLE void setRecording(bool recording);
    Q_INVOKABLE void setInitialMovieOptions(const QVariantMap &options);
    Q_INVOKABLE void saveGameArguments(const QString &arguments);
    Q_INVOKABLE void openMovie(const QString &path);
    Q_INVOKABLE void setFastForwardMode(int mode);
    Q_INVOKABLE void setFastForwardRender(int render);
    Q_INVOKABLE void exportMovie(const QString &path);
    Q_INVOKABLE void loadBranch(int slot);
    Q_INVOKABLE void setMouseRelative(bool on);
    Q_INVOKABLE void setInputFlag(int column, const QString &flag, bool on);
    Q_INVOKABLE void setRealtime(int sec, int nsec);
    Q_INVOKABLE void seek(int frame);
    Q_INVOKABLE void runToFrame(int frame);
    Q_INVOKABLE void clearAlert() { m_alertText.clear(); emit alertChanged(); }
    Q_INVOKABLE void ingestHktasLine(const QString &line) { handleHktasLine(line); }
    Q_INVOKABLE QString translateDisplay(const QString &source) const;
    Q_INVOKABLE QString inputDisplayName(const QVariantMap &input) const;
    Q_INVOKABLE void requestAvailableInputs();
    Q_INVOKABLE void addColumn(int type, int which, const QString &description, const QJSValue &callback = {});
    Q_INVOKABLE void loadFrameEvents(int frame, const QJSValue &callback);
    Q_INVOKABLE void saveFrameEvents(int frame, const QVariantList &events, const QJSValue &callback);
    Q_INVOKABLE void loadMovieSettings();
    Q_INVOKABLE void saveMovieSettings(const QVariantMap &settings);
    Q_INVOKABLE void saveAnnotations(const QString &text, const QJSValue &callback);
    Q_INVOKABLE void loadAnnotations(const QJSValue &callback);
    Q_INVOKABLE void loadEncodeConfig();
    Q_INVOKABLE void saveEncodeConfig(const QVariantMap &settings);
    Q_INVOKABLE void saveDefaultEncodeConfig(const QString &options);
    Q_INVOKABLE void loadExecutableOptions();
    Q_INVOKABLE void saveExecutableOptions(const QVariantMap &settings, const QJSValue &callback = {});
    Q_INVOKABLE void loadRuntimeSettings();
    Q_INVOKABLE void saveRuntimeSettings(const QVariantMap &settings, const QJSValue &callback = {});
    Q_INVOKABLE void loadMoviePreferences();
    Q_INVOKABLE void saveMoviePreferences(const QVariantMap &settings, const QJSValue &callback = {});
    Q_INVOKABLE void loadPathSettings();
    Q_INVOKABLE void savePathSettings(const QVariantMap &settings, const QJSValue &callback = {});
    Q_INVOKABLE void loadChangeLog();
    Q_INVOKABLE void moveChangeLog(int index);
    Q_INVOKABLE void loadControllerInputs();
    Q_INVOKABLE void setControllerPanelVisible(bool visible);
    Q_INVOKABLE void setControllerInputs(int controller, const QVariantMap &inputs);
    Q_INVOKABLE void loadInputMappings();
    Q_INVOKABLE void updateInputMapping(int group, int row, const QString &action);
    Q_INVOKABLE void beginInputMappingCapture(int group, int row);
    Q_INVOKABLE void cancelInputMappingCapture();
    Q_INVOKABLE void rememberPath(const QString &kind, const QString &path);

signals:
    void stateChanged();
    void sessionRunningChanged();
    void connectedChanged();
    void errorChanged();
    void lastErrorChanged();
    void backendInfoChanged();
    void pathBrowsed(const QString &kind, const QString &path);
    void markersChanged();
    void availableInputsChanged();
    void sessionStartingChanged();
    void stopProgressChanged();
    void previewChanged();
    void recentPathsChanged();
    void movieSettingsChanged();
    void encodeConfigChanged();
    void executableOptionsChanged();
    void runtimeSettingsChanged();
    void moviePreferencesChanged();
    void pathSettingsChanged();
    void changeLogChanged();
    void controllerInputsChanged();
    void inputMappingsChanged();
    void inputClipboardChanged();
    void inputClipsChanged();
    void inputMappingKeyCaptured();
    void alertChanged();
    void screenshotTaken(const QString &path);
    void movieOverwriteRequested(const QString &path);
    void encodeOverwriteRequested(const QString &path);
    void movieOpened(const QString &path);
    void hktasStatusChanged();

private:
    using Callback = std::function<void(const QJsonObject &)>;
    enum class StopProgress { Idle, Waiting, TimedOut, Unconfirmed };
    void setStopProgress(StopProgress progress);
    void sendStopRequest(bool force);

    void ensureSocket();
    void request(const QString &command, const QJsonObject &args = {}, Callback callback = {},
                 bool reportError = true);
    void handleLine(const QByteArray &line);
    void handleProcessOutput(const QByteArray &chunk);
    void handleHktasLine(const QString &line);
    void resetHktasStatus();
    void appendAlert(const QString &text);
    void onSocketConnected();
    void beginHandshake();
    void continueAfterHandshake();
    void startConnectedGame();
    void applyStartSettings(QList<QPair<QString, QJsonObject>> steps, qsizetype index);
    void sendStartGame(const QString &overwritePath = {});
    void setGameStartPending(bool pending);
    Callback replyForScript(const QJSValue &callback, Callback before = {});
    void loadPreference(const QString &command, QVariantMap *target,
                        void (Backend::*changed)(), bool onlyWhenChanged = false);
    void savePreference(const QString &command, const QVariantMap &settings,
                        const QJSValue &callback, void (Backend::*readBack)());
    void browsePath(const QString &kind, const QString &title, const QString &extension = {});
    void refreshEditorData();
    void setError(const QString &error);
    void setStructuredError(const TasUI::Protocol::BackendError &error);
    void pollState();
    void syncInputs(bool growing);
    void fetchChunk(int generation, int start, int total);
    void setState(const QJsonObject &state);
    QString socketPath() const;
    void launchSession(const QVariantMap &options);
    bool eventFilter(QObject *object, QEvent *event) override;
    void requestInputMapping(const QString &command, const QJsonObject &args = {});
    int editorKeysym(int qtKey, int nativeVirtualKey, const QString &text, bool pressed) const;

    InputModel *m_inputModel;
    HyprPreview m_preview;
    QProcess m_process;
    QLocalSocket *m_socket = nullptr;
    QTimer *m_pollTimer;
    QTimer *m_connectTimer;
    QTimer *m_stopTimer;
    StopProgress m_stopProgress = StopProgress::Idle;
    struct PendingRequest {
        QString operation;
        Callback callback;
        bool reportError = true;
    };
    QHash<int, PendingRequest> m_pending;
    QPointer<QJSEngine> m_scriptEngine;
    int m_nextId = 1;
    int m_connectAttempts = 0;
    int m_inputGeneration = 0;
    int m_lastFrameCount = -1;
    int m_loadedInputFrames = 0;
    bool m_inputMetaDirty = true;
    // -1: idle; 0: waiting for pause; >0: the one-frame destination.
    qint64 m_stepTarget = -1;
    QVariantMap m_state;
    QString m_error;
    TasUI::Protocol::BackendError m_lastError;
    TasUI::Protocol::BackendCapabilities m_backendCapabilities;
    QString m_backendSource;
    bool m_handshakeComplete = false;
    bool m_protocolRejected = false;
    QString m_initialGame;
    QString m_initialMovie;
    QString m_runtimeDir;
    QString m_socketPath;
    QString m_ownedGame;
    QJsonObject m_launchSettings;
    QString m_pendingAuthor;
    QString m_pendingDebug;
    QString m_pendingMovieOverwrite;
    QString m_pendingMovieOpen;
    bool m_pendingSkipSettings = false;
    bool m_sessionStarting = false;
    bool m_gameStartPending = false;
    bool m_attached = false;
    bool m_configureOnly = false;
    bool m_playback = false;
    int m_pendingFpsNum = 60;
    int m_pendingFpsDen = 1;
    int m_pendingElapsedSec = 0;
    int m_pendingElapsedNsec = 0;
    int m_pendingRealSec = 0;
    int m_pendingRealNsec = 0;
    QVariantList m_markers;
    QVariantList m_availableInputs;
    QVariantMap m_movieSettings;
    QVariantMap m_encodeConfig;
    QVariantMap m_executableOptions;
    QVariantMap m_runtimeSettings;
    QVariantMap m_moviePreferences;
    QVariantMap m_pathSettings;
    QStringList m_recentGamePaths;
    QStringList m_recentMoviePaths;
    QVariantList m_changeLogEntries;
    int m_changeLogIndex = 0;
    QVariantList m_controllerInputs;
    QVariantList m_inputMappings;
    QClipboard *m_clipboard = nullptr;
    TasUI::Adapters::HktasObserver m_hktasObserver;
    QByteArray m_processLogBuffer;
    QStringList m_recentProcessErrors;
    TasUI::Adapters::ClipboardArchive m_clipboardArchive;
    int m_lastQtKey = 0;
    int m_lastNativeVirtualKey = 0;
    QString m_lastKeyText;
    bool m_lastKeyPressed = false;
    int m_mappingCaptureGroup = -1;
    int m_mappingCaptureRow = -1;
    QString m_alertText;
};

#endif
