#include "backend.h"

#include "adapters/libtas_locator.h"
#include "inputmodel.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QKeyEvent>
#include <QLocalSocket>
#include <QProcessEnvironment>
#include <QDateTime>
#include <QStandardPaths>
#include <QSettings>
#include <QTimer>
#include <QUrl>

#include <algorithm>
#include <utility>

#include <xkbcommon/xkbcommon-keysyms.h>

namespace {

int qtKeyToKeysym(int key, const QString &text)
{
    if (key >= Qt::Key_F1 && key <= Qt::Key_F35)
        return XKB_KEY_F1 + key - Qt::Key_F1;

    switch (key) {
    case Qt::Key_Escape: return XKB_KEY_Escape;
    case Qt::Key_Backtab: return XKB_KEY_Tab;
    case Qt::Key_Backspace: return XKB_KEY_BackSpace;
    case Qt::Key_Return: return XKB_KEY_Return;
    case Qt::Key_Enter: return XKB_KEY_KP_Enter;
    case Qt::Key_Insert: return XKB_KEY_Insert;
    case Qt::Key_Delete: return XKB_KEY_Delete;
    case Qt::Key_Pause: return XKB_KEY_Pause;
    case Qt::Key_Print: return XKB_KEY_Print;
    case Qt::Key_SysReq: return XKB_KEY_Sys_Req;
    case Qt::Key_Clear: return XKB_KEY_Clear;
    case Qt::Key_Home: return XKB_KEY_Home;
    case Qt::Key_End: return XKB_KEY_End;
    case Qt::Key_Left: return XKB_KEY_Left;
    case Qt::Key_Up: return XKB_KEY_Up;
    case Qt::Key_Right: return XKB_KEY_Right;
    case Qt::Key_Down: return XKB_KEY_Down;
    case Qt::Key_PageUp: return XKB_KEY_Page_Up;
    case Qt::Key_PageDown: return XKB_KEY_Page_Down;
    case Qt::Key_Shift: return XKB_KEY_Shift_L;
    case Qt::Key_Control: return XKB_KEY_Control_L;
    case Qt::Key_Meta:
    case Qt::Key_Super_L: return XKB_KEY_Super_L;
    case Qt::Key_Super_R: return XKB_KEY_Super_R;
    case Qt::Key_Alt: return XKB_KEY_Alt_L;
    case Qt::Key_AltGr: return XKB_KEY_ISO_Level3_Shift;
    case Qt::Key_CapsLock: return XKB_KEY_Caps_Lock;
    case Qt::Key_NumLock: return XKB_KEY_Num_Lock;
    case Qt::Key_ScrollLock: return XKB_KEY_Scroll_Lock;
    case Qt::Key_Menu: return XKB_KEY_Menu;
    case Qt::Key_Help: return XKB_KEY_Help;
    default: break;
    }

    char32_t character = key > 0 && key <= 0x10ffff ? static_cast<char32_t>(key) : 0;
    if (!character && text.size() == 1)
        character = text.at(0).unicode();
    else if (!character && text.size() == 2 && text.at(0).isHighSurrogate() && text.at(1).isLowSurrogate())
        character = QChar::surrogateToUcs4(text.at(0), text.at(1));
    if (!QChar::isPrint(character))
        return 0;
    character = QChar::toLower(character);
    return static_cast<int>(character <= 0xff ? character : (character | 0x01000000));
}

int editorModifierMask(int modifiers)
{
    // libTAS convertQtModifiers uses its Meta flag for Qt Alt, and vice versa.
    int mask = 0;
    if (modifiers & Qt::ShiftModifier)
        mask |= 0x010000;
    if (modifiers & Qt::ControlModifier)
        mask |= 0x040000;
    if (modifiers & Qt::AltModifier)
        mask |= 0x100000;
    if (modifiers & Qt::MetaModifier)
        mask |= 0x400000;
    return mask;
}

QString hyprlandSocketPath()
{
    if (!qobject_cast<QGuiApplication *>(QCoreApplication::instance())
        || !QGuiApplication::platformName().startsWith(QStringLiteral("wayland"))) {
        return {};
    }
    const QString signature = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    const QString runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (signature.isEmpty() || runtime.isEmpty())
        return {};
    return runtime + QStringLiteral("/hypr/") + signature + QStringLiteral("/.socket.sock");
}
} // namespace

Backend::Backend(QObject *parent)
    : QObject(parent)
    , m_inputModel(new InputModel(this))
    , m_preview(hyprlandSocketPath())
    , m_pollTimer(new QTimer(this))
    , m_connectTimer(new QTimer(this))
    , m_stopTimer(new QTimer(this))
{
    const QSettings settings(QStringLiteral("tasui"), QStringLiteral("tasui"));
    m_recentGamePaths = settings.value(QStringLiteral("history/gamePaths")).toStringList();
    m_recentMoviePaths = settings.value(QStringLiteral("history/moviePaths")).toStringList();
    if (auto *application = QCoreApplication::instance()) {
        application->installEventFilter(this);
        if (qobject_cast<QGuiApplication *>(application)) {
            m_clipboard = QGuiApplication::clipboard();
            if (m_clipboard)
                connect(m_clipboard, &QClipboard::dataChanged, this, &Backend::inputClipboardChanged);
        }
    }
    if (!m_recentGamePaths.isEmpty())
        m_initialGame = m_recentGamePaths.constFirst();
    if (!m_recentMoviePaths.isEmpty())
        m_initialMovie = m_recentMoviePaths.constFirst();
    m_pollTimer->setInterval(100);
    connect(m_pollTimer, &QTimer::timeout, this, &Backend::pollState);
    m_stopTimer->setSingleShot(true);
    m_stopTimer->setInterval(5000);
    connect(m_stopTimer, &QTimer::timeout, this, [this] {
        setStopProgress(StopProgress::TimedOut);
    });
    connect(&m_preview, &HyprPreview::changed, this, &Backend::previewChanged);
    connect(&m_hktasObserver, &TasUI::Adapters::HktasObserver::statusChanged,
            this, &Backend::hktasStatusChanged);
    connect(&m_hktasObserver, &TasUI::Adapters::HktasObserver::alertRaised,
            this, &Backend::appendAlert);
    connect(&m_hktasObserver, &TasUI::Adapters::HktasObserver::pauseRequested, this, [this] {
        if (connected())
            pause(true);
        else
            m_hktasObserver.acknowledgeResume();
    });

    m_connectTimer->setInterval(200);
    connect(m_connectTimer, &QTimer::timeout, this, [this] {
        if (!m_socket || m_socket->state() == QLocalSocket::ConnectedState) {
            m_connectTimer->stop();
            return;
        }
        if (!m_attached && m_process.state() == QProcess::NotRunning) {
            m_connectTimer->stop();
            setStructuredError(TasUI::Protocol::BackendError::fromCode(
                TasUI::Protocol::BackendErrorCode::ProcessExited,
                QStringLiteral("backend.connect"),
                QStringLiteral("libTAS backend exited before the control socket connected"),
                true));
            return;
        }
        if (++m_connectAttempts > 50) {
            m_connectTimer->stop();
            setStructuredError(TasUI::Protocol::BackendError::fromCode(
                TasUI::Protocol::BackendErrorCode::Timeout,
                QStringLiteral("backend.connect"),
                m_attached ? QStringLiteral("could not attach to the libTAS control socket")
                           : QStringLiteral("libTAS backend did not expose its control socket"),
                true));
            return;
        }
        m_socket->abort();
        m_socket->connectToServer(m_socketPath);
    });

    connect(&m_process, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_preview.setWindowId(0);
        m_pollTimer->stop();
        m_connectTimer->stop();
        m_pendingMovieOverwrite.clear();
        setGameStartPending(false);
        m_state.clear();
        m_lastFrameCount = -1;
        m_inputModel->clear();
        if (!m_movieSettings.isEmpty()) {
            m_movieSettings.clear();
            emit movieSettingsChanged();
        }
        if (!m_encodeConfig.isEmpty()) {
            m_encodeConfig.clear();
            emit encodeConfigChanged();
        }
        if (!m_executableOptions.isEmpty()) {
            m_executableOptions.clear();
            emit executableOptionsChanged();
        }
        if (!m_runtimeSettings.isEmpty()) {
            m_runtimeSettings.clear();
            emit runtimeSettingsChanged();
        }
        if (!m_moviePreferences.isEmpty()) {
            m_moviePreferences.clear();
            emit moviePreferencesChanged();
        }
        emit stateChanged();
        emit sessionRunningChanged();
        if (stopUnconfirmed())
            return;
        if (status == QProcess::CrashExit) {
            setStructuredError(TasUI::Protocol::BackendError::fromCode(
                TasUI::Protocol::BackendErrorCode::ProcessCrashed,
                QStringLiteral("backend.process"),
                QStringLiteral("libTAS backend crashed"),
                true));
        } else if (code != 0) {
            const QString detail = m_recentProcessErrors.isEmpty()
                ? QString()
                : QStringLiteral(": %1").arg(m_recentProcessErrors.constLast());
            setStructuredError(TasUI::Protocol::BackendError::fromCode(
                TasUI::Protocol::BackendErrorCode::ProcessExited,
                QStringLiteral("backend.process"),
                QStringLiteral("libTAS backend exited with code %1%2").arg(code).arg(detail),
                true,
                {},
                {{QStringLiteral("exitCode"), code}}));
        }
        resetHktasStatus();
        emit connectedChanged();
    });
    m_process.setProcessChannelMode(QProcess::MergedChannels);
    connect(&m_process, &QProcess::readyReadStandardOutput, this, [this] {
        handleProcessOutput(m_process.readAllStandardOutput());
    });
    connect(&m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError) {
        setError(QStringLiteral("cannot start libTAS backend: %1").arg(m_process.errorString()));
    });
}

bool Backend::connected() const
{
    return m_socket && m_socket->state() == QLocalSocket::ConnectedState;
}

Backend::~Backend()
{
    m_pending.clear();
    stopSession();
}

QString Backend::socketPath() const
{
    return m_socketPath;
}

void Backend::setError(const QString &error)
{
    if (error.isEmpty()) {
        const bool hadError = m_lastError.isError();
        m_error.clear();
        m_lastError = {};
        emit errorChanged();
        if (hadError)
            emit lastErrorChanged();
        return;
    }
    setStructuredError(TasUI::Protocol::BackendError::fromCode(
        TasUI::Protocol::BackendErrorCode::Unknown,
        QStringLiteral("backend"),
        error,
        true));
}

void Backend::setStructuredError(const TasUI::Protocol::BackendError &error)
{
    m_lastError = error;
    m_error = error.message;
    emit errorChanged();
    emit lastErrorChanged();
}

bool Backend::hasCapability(const QString &capability) const
{
    return m_handshakeComplete && m_backendCapabilities.supports(capability);
}

void Backend::appendAlert(const QString &text)
{
    const QString trimmed = text.trimmed();
    if (trimmed.isEmpty())
        return;
    if (m_alertText.isEmpty())
        m_alertText = trimmed;
    else if (!m_alertText.contains(trimmed))
        m_alertText += QStringLiteral("\n") + trimmed;
    emit alertChanged();
}

void Backend::resetHktasStatus()
{
    m_hktasObserver.reset();
}

void Backend::handleProcessOutput(const QByteArray &chunk)
{
    if (chunk.isEmpty())
        return;
    m_processLogBuffer.append(chunk);
    for (;;) {
        const qsizetype nl = m_processLogBuffer.indexOf('\n');
        if (nl < 0)
            break;
        QByteArray raw = m_processLogBuffer.left(nl);
        m_processLogBuffer.remove(0, nl + 1);
        if (raw.endsWith('\r'))
            raw.chop(1);
        const QString line = QString::fromUtf8(raw);
        if (!m_hktasObserver.ingestLine(line) && !line.trimmed().isEmpty()) {
            m_recentProcessErrors.append(line.trimmed());
            while (m_recentProcessErrors.size() > 8)
                m_recentProcessErrors.removeFirst();
        }
    }
}

void Backend::handleHktasLine(const QString &line)
{
    m_hktasObserver.ingestLine(line);
}

void Backend::setScriptEngine(QJSEngine *engine)
{
    m_scriptEngine = engine;
}

QString Backend::localFilePath(const QUrl &url) const
{
    return url.toLocalFile();
}

void Backend::invokeTool(const QString &domain, const QString &action,
                         const QVariantMap &args, const QJSValue &callback)
{
    const QString cleanDomain = domain.trimmed();
    const QString cleanAction = action.trimmed();
    if (cleanDomain.isEmpty() || !callback.isCallable())
        return;
    const QString command = cleanAction.isEmpty()
        ? QStringLiteral("tools.%1").arg(cleanDomain)
        : QStringLiteral("tools.%1.%2").arg(cleanDomain, cleanAction);
    request(command, QJsonObject::fromVariantMap(args), replyForScript(callback), false);
}

Backend::Callback Backend::replyForScript(const QJSValue &callback, Callback before)
{
    if (!callback.isCallable())
        return before;
    return [this, callback, before = std::move(before)](const QJsonObject &response) {
        if (before)
            before(response);
        if (!m_scriptEngine)
            return;
        const QString error = response.value(QStringLiteral("error")).toString();
        const QVariantMap result = response.value(QStringLiteral("result")).toObject().toVariantMap();
        const QJSValue outcome = callback.call({m_scriptEngine->toScriptValue(result), QJSValue(error)});
        if (outcome.isError())
            qWarning().noquote() << outcome.toString();
    };
}

void Backend::ensureConfiguration(const QString &game)
{
    const QString path = QFileInfo(game).canonicalFilePath();
    if (path.isEmpty() || (connected() && m_state.value(QStringLiteral("status")).toInt() != 0))
        return;
    if ((sessionRunning() && m_ownedGame == path)
        || (connected() && m_state.value(QStringLiteral("gamePath")).toString() == path))
        return;
    startSession({{QStringLiteral("game"), path}, {QStringLiteral("configureOnly"), true}});
}

void Backend::startSession(const QVariantMap &options)
{
    if (sessionStarting() || gameStopping())
        return;

    setError({});
    const QString game = options.value(QStringLiteral("game")).toString();
    const QFileInfo gameInfo(game);
    if (!gameInfo.isFile()) {
        setError(QStringLiteral("game executable not found: %1").arg(game));
        return;
    }
    if (options.value(QStringLiteral("configureOnly")).toBool()) {
        launchSession(options);
        return;
    }

    m_sessionStarting = true;
    emit sessionStartingChanged();
    m_preview.checkAvailable([this, options](bool available) {
        m_sessionStarting = false;
        if (available)
            launchSession(options);
        emit sessionStartingChanged();
    });
}

void Backend::launchSession(const QVariantMap &options)
{
    const QString game = QFileInfo(options.value(QStringLiteral("game")).toString()).canonicalFilePath();
    const bool reuse = connected() && !m_attached && m_ownedGame == game
        && m_state.value(QStringLiteral("status"), -1).toInt() == 0;
    if (!reuse && (m_process.state() != QProcess::NotRunning || m_attached))
        stopSession();

    const QString args = options.value(QStringLiteral("args")).toString();
    const QString movie = options.value(QStringLiteral("movie")).toString();
    const bool recording = options.value(QStringLiteral("recording"), true).toBool();
    const QString author = options.value(QStringLiteral("author")).toString();
    const QString debug = options.value(QStringLiteral("debug")).toString();
    const bool skipSettings = options.value(QStringLiteral("skipSettings")).toBool();
    m_pendingFpsNum = options.value(QStringLiteral("fpsNum"), 60).toInt();
    m_pendingFpsDen = options.value(QStringLiteral("fpsDen"), 1).toInt();
    m_pendingElapsedSec = options.value(QStringLiteral("elapsedSec"), 0).toInt();
    m_pendingElapsedNsec = options.value(QStringLiteral("elapsedNsec"), 0).toInt();
    m_pendingRealSec = options.value(QStringLiteral("realSec"), 0).toInt();
    m_pendingRealNsec = options.value(QStringLiteral("realNsec"), 0).toInt();

    rememberPath(QStringLiteral("game"), game);

    m_configureOnly = options.value(QStringLiteral("configureOnly")).toBool();

    const bool movieEnabled = !m_configureOnly && options.value(QStringLiteral("movieEnabled"), true).toBool();
    const QString moviePath = movieEnabled ? (movie.isEmpty() ? defaultMoviePath(game) : movie) : QString();
    if (movieEnabled && !QDir().mkpath(QFileInfo(moviePath).absolutePath())) {
        setError(QStringLiteral("cannot create the movie directory: %1").arg(moviePath));
        return;
    }
    if (movieEnabled)
        rememberPath(QStringLiteral("movie"), moviePath);
    m_playback = movieEnabled && !recording;
    m_pendingAuthor = author;
    m_pendingDebug = debug;
    m_pendingSkipSettings = skipSettings;
    m_launchSettings = {{QStringLiteral("args"), args}, {QStringLiteral("movie"), moviePath},
                        {QStringLiteral("movieEnabled"), movieEnabled}, {QStringLiteral("recording"), recording}};
    if (reuse) {
        if (!m_configureOnly)
            startConnectedGame();
        return;
    }

    m_ownedGame = game;
    const QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    m_runtimeDir = (runtime.isEmpty() ? QStringLiteral("/tmp") : runtime) + QStringLiteral("/tasui");
    QDir().mkpath(m_runtimeDir);
    m_socketPath = m_runtimeDir + QStringLiteral("/session-%1.sock").arg(QCoreApplication::applicationPid());
    QFile::remove(m_socketPath);

    TasUI::Adapters::LibTasLocatorOptions locatorOptions;
    locatorOptions.socketPath = m_socketPath;
    locatorOptions.gamePath = game;
    locatorOptions.hostPid = QString::number(QCoreApplication::applicationPid());
    locatorOptions.baseEnvironment = QProcessEnvironment::systemEnvironment();

    TasUI::Adapters::BackendLaunchSpec spec = TasUI::Adapters::resolveLibTasLaunch(locatorOptions);
    if (!spec.ok) {
        setStructuredError(spec.error);
        return;
    }
    m_backendSource = spec.source;
    emit backendInfoChanged();

    const QStringList hktasWarnings =
        TasUI::Adapters::HktasObserver::prepareLaunch(game, spec.environment, spec.arguments);
    for (const QString &warning : hktasWarnings)
        appendAlert(warning);
    spec.arguments << game;

    m_processLogBuffer.clear();
    m_recentProcessErrors.clear();
    resetHktasStatus();

    m_process.setProcessEnvironment(spec.environment);
    m_process.setProgram(spec.program);
    m_process.setArguments(spec.arguments);
    m_process.start();

    if (!m_process.waitForStarted(3000)) {
        setStructuredError(TasUI::Protocol::BackendError::fromCode(
            TasUI::Protocol::BackendErrorCode::ProcessStartFailed,
            QStringLiteral("backend.start"),
            QStringLiteral("cannot start %1: %2").arg(spec.program, m_process.errorString()),
            true));
        return;
    }

    emit sessionRunningChanged();

    ensureSocket();
    m_connectAttempts = 0;
    m_socket->abort();
    m_connectTimer->start();
    m_socket->connectToServer(m_socketPath);
}

void Backend::ensureSocket()
{
    if (m_socket)
        return;

    m_socket = new QLocalSocket(this);
    connect(m_socket, &QLocalSocket::connected, this, &Backend::onSocketConnected);
    connect(m_socket, &QLocalSocket::readyRead, this, [this] {
        while (m_socket->canReadLine()) {
            const QByteArray line = m_socket->readLine().trimmed();
            if (!line.isEmpty())
                handleLine(line);
        }
    });
    connect(m_socket, &QLocalSocket::disconnected, this, [this] {
        m_preview.setWindowId(0);
        m_pollTimer->stop();
        m_stepTarget = -1;
        m_pendingMovieOverwrite.clear();
        setGameStartPending(false);
        if (gameStopping())
            setStopProgress(StopProgress::Unconfirmed);
        const auto requests = std::exchange(m_pending, {});
        const QJsonObject failure{{QStringLiteral("ok"), false},
                                  {QStringLiteral("error"), tr("Control socket disconnected")}};
        for (const auto &pending : requests) {
            if (!pending.reportError)
                pending.callback(failure);
        }
        cancelInputMappingCapture();
        m_inputModel->setSavestateFrames({});
        if (!m_inputMappings.isEmpty()) {
            m_inputMappings.clear();
            emit inputMappingsChanged();
        }
        emit connectedChanged();
        if (m_attached) {
            m_state.clear();
            m_lastFrameCount = -1;
            emit stateChanged();
            emit sessionRunningChanged();
        }
        m_handshakeComplete = false;
        if (!m_protocolRejected) {
            m_backendCapabilities = {};
            emit backendInfoChanged();
        }
        if (gameStopping()) {
            setStructuredError(TasUI::Protocol::BackendError::fromCode(
                TasUI::Protocol::BackendErrorCode::SocketError,
                QStringLiteral("backend.stop"),
                QCoreApplication::translate("tasui", "Control connection lost before the game exit was confirmed."),
                false));
        } else if (!m_protocolRejected && m_process.state() != QProcess::NotRunning) {
            setStructuredError(TasUI::Protocol::BackendError::fromCode(
                TasUI::Protocol::BackendErrorCode::SocketError,
                QStringLiteral("backend.socket"),
                QStringLiteral("control socket disconnected"),
                true));
        }
    });
    connect(m_socket, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError) {
        /* Connection attempts are retried by the timer; only report an error
         * once a previously working channel drops. */
        if (m_connectTimer->isActive() || connected())
            return;
        if (m_socket->state() == QLocalSocket::UnconnectedState && m_process.state() != QProcess::NotRunning)
            return;
        if (m_protocolRejected)
            return;
        setStructuredError(TasUI::Protocol::BackendError::fromCode(
            TasUI::Protocol::BackendErrorCode::SocketError,
            QStringLiteral("backend.socket"),
            QStringLiteral("control socket error: %1").arg(m_socket->errorString()),
            true));
    });
}

void Backend::attachToBackend(const QString &path)
{
    stopSession();
    m_attached = true;
    m_handshakeComplete = false;
    m_protocolRejected = false;
    m_backendCapabilities = {};
    emit backendInfoChanged();
    m_configureOnly = false;
    m_socketPath = path;
    ensureSocket();
    m_connectAttempts = 0;
    m_connectTimer->start();
    m_socket->connectToServer(path);
}

void Backend::onSocketConnected()
{
    m_connectTimer->stop();
    m_connectAttempts = 0;
    m_handshakeComplete = false;
    m_protocolRejected = false;
    m_backendCapabilities = {};
    setError({});
    emit backendInfoChanged();
    emit connectedChanged();
    if (m_attached)
        emit sessionRunningChanged();
    beginHandshake();
}

void Backend::beginHandshake()
{
    request(QStringLiteral("protocol.hello"),
            {{QStringLiteral("client"), QStringLiteral("tasui")},
             {QStringLiteral("clientVersion"), QStringLiteral("0.1.0")},
             {QStringLiteral("supportedMajor"), TasUI::Protocol::SupportedMajorVersion}},
            [this](const QJsonObject &response) {
        const auto outcome = TasUI::Protocol::parseHandshake(response);
        if (!outcome.compatible) {
            m_protocolRejected = true;
            m_handshakeComplete = false;
            setGameStartPending(false);
            setStructuredError(outcome.error);
            if (m_socket)
                m_socket->disconnectFromServer();
            return;
        }
        m_backendCapabilities = outcome.info;
        m_handshakeComplete = true;
        emit backendInfoChanged();
        continueAfterHandshake();
    }, false);
}

void Backend::continueAfterHandshake()
{
    if (m_attached) {
        pollState();
        refreshMarkers();
        m_pollTimer->start();
        return;
    }
    if (m_configureOnly) {
        if (!m_pendingMovieOpen.isEmpty())
            openMovie(std::exchange(m_pendingMovieOpen, {}));
        pollState();
        m_pollTimer->start();
        return;
    }

    startConnectedGame();
}

void Backend::startConnectedGame()
{
    setGameStartPending(true);
    QList<QPair<QString, QJsonObject>> steps{{QStringLiteral("session.prepare"), m_launchSettings}};
    if (!m_playback) {
        steps.append({QStringLiteral("movie.author"), {{QStringLiteral("value"), m_pendingAuthor}}});
        steps.append({QStringLiteral("movie.initial"),
                      {{QStringLiteral("fpsNum"), m_pendingFpsNum},
                       {QStringLiteral("fpsDen"), m_pendingFpsDen},
                       {QStringLiteral("elapsedSec"), m_pendingElapsedSec},
                       {QStringLiteral("elapsedNsec"), m_pendingElapsedNsec},
                       {QStringLiteral("realSec"), m_pendingRealSec},
                       {QStringLiteral("realNsec"), m_pendingRealNsec}}});
    }
    steps.append({QStringLiteral("movie.skipSettings"), {{QStringLiteral("on"), m_pendingSkipSettings}}});
    steps.append({QStringLiteral("control.fastforward"), {{QStringLiteral("on"), false}}});
    steps.append({QStringLiteral("control.pause"), {{QStringLiteral("paused"), true}}});
    applyStartSettings(std::move(steps), 0);
    m_pollTimer->start();
}

void Backend::applyStartSettings(QList<QPair<QString, QJsonObject>> steps, qsizetype index)
{
    if (index == steps.size()) {
        sendStartGame();
        return;
    }

    const auto [command, arguments] = steps.at(index);
    request(command, arguments, [this, command, steps = std::move(steps), index](const QJsonObject &response) mutable {
        if (!response.value(QStringLiteral("ok")).toBool()) {
            setGameStartPending(false);
            setError(QCoreApplication::translate("tasui", "Could not apply launch setting %1: %2")
                         .arg(command, response.value(QStringLiteral("error")).toString()));
            return;
        }
        applyStartSettings(std::move(steps), index + 1);
    }, false);
}

void Backend::setGameStartPending(bool pending)
{
    if (m_gameStartPending == pending)
        return;
    m_gameStartPending = pending;
    emit sessionStartingChanged();
}

void Backend::sendStartGame(const QString &overwritePath)
{
    request(QStringLiteral("control.start"),
            {{QStringLiteral("debug"), m_pendingDebug},
             {QStringLiteral("overwritePath"), overwritePath}},
            [this](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool()) {
            setGameStartPending(false);
            return;
        }
        const auto result = response.value(QStringLiteral("result")).toObject();
        const QString confirmation = result.value(QStringLiteral("confirmOverwrite")).toString();
        if (!confirmation.isEmpty()) {
            m_pendingMovieOverwrite = confirmation;
            emit movieOverwriteRequested(confirmation);
            return;
        }
        setGameStartPending(false);
        request(QStringLiteral("editor.setVisible"), {{QStringLiteral("visible"), true}});
        refreshInputs();
        refreshMarkers();
        pollState();
    });
}

void Backend::confirmMovieOverwrite(bool accepted)
{
    const QString path = std::exchange(m_pendingMovieOverwrite, {});
    if (path.isEmpty())
        return;
    if (accepted)
        sendStartGame(path);
    else
        setGameStartPending(false);
}

void Backend::attachDebugger(const QString &mode)
{
    request(QStringLiteral("control.attach"), {{QStringLiteral("debug"), mode}});
}

void Backend::setStopProgress(StopProgress progress)
{
    if (m_stopProgress == progress)
        return;
    m_stopProgress = progress;
    if (progress == StopProgress::Waiting)
        m_stopTimer->start();
    else
        m_stopTimer->stop();
    emit stopProgressChanged();
}

void Backend::stopGame()
{
    if (!gameStopping())
        sendStopRequest(false);
}

void Backend::forceStopGame()
{
    const auto status = TasUI::Protocol::sessionStatusFromInt(m_state.value(QStringLiteral("status"), -1).toInt());
    if (stopTimedOut() && connected() && status == TasUI::Protocol::SessionStatus::Quitting)
        sendStopRequest(true);
}

void Backend::sendStopRequest(bool force)
{
    setStopProgress(StopProgress::Waiting);
    request(force ? QStringLiteral("control.forceStop") : QStringLiteral("control.stop"), {},
            [this, force](const QJsonObject &response) {
        if (!stopUnconfirmed() && !response.value(QStringLiteral("ok")).toBool()) {
            setStopProgress(force ? StopProgress::TimedOut : StopProgress::Idle);
            const QString detail = response.value(QStringLiteral("error")).toString();
            setError(QCoreApplication::translate("tasui", "Could not stop the game: %1").arg(detail));
        }
    }, false);
}

void Backend::stopSession()
{
    if (m_sessionStarting) {
        m_preview.cancelCheck();
        m_sessionStarting = false;
        emit sessionStartingChanged();
    }
    m_pendingMovieOverwrite.clear();
    setGameStartPending(false);
    m_preview.setWindowId(0);
    m_pollTimer->stop();
    m_connectTimer->stop();

    if (connected() && m_process.state() != QProcess::NotRunning)
        request(QStringLiteral("session.shutdown"));

    if (m_process.state() != QProcess::NotRunning && !m_process.waitForFinished(3000)) {
        m_process.terminate();
        if (!m_process.waitForFinished(500)) {
            m_process.kill();
            m_process.waitForFinished(500);
        }
    }

    if (m_socket)
        m_socket->abort();

    if (!m_attached && !m_socketPath.isEmpty())
        QFile::remove(m_socketPath);
    m_attached = false;
    m_handshakeComplete = false;
    m_protocolRejected = false;
    m_backendCapabilities = {};
    m_backendSource.clear();
    emit backendInfoChanged();
    m_socketPath.clear();
    m_ownedGame.clear();
    m_pendingMovieOpen.clear();
    m_stepTarget = -1;
    m_pending.clear();
}

void Backend::request(const QString &command, const QJsonObject &args, Callback callback, bool reportError)
{
    if (!m_socket || m_socket->state() != QLocalSocket::ConnectedState) {
        const auto error = TasUI::Protocol::BackendError::fromCode(
            TasUI::Protocol::BackendErrorCode::NotConnected,
            command,
            QStringLiteral("not connected"),
            true);
        if (callback)
            callback(QJsonObject{{QStringLiteral("ok"), false},
                                 {QStringLiteral("error"), error.message}});
        else if (reportError)
            setStructuredError(error);
        return;
    }

    if (m_handshakeComplete && !m_backendCapabilities.isLegacyUnversioned) {
        const QString requiredCapability = TasUI::Protocol::capabilityForCommand(command);
        if (!requiredCapability.isEmpty() && !m_backendCapabilities.supports(requiredCapability)) {
            const auto error = TasUI::Protocol::BackendError::fromCode(
                TasUI::Protocol::BackendErrorCode::CapabilityUnsupported,
                command,
                QStringLiteral("Backend %1 (%2) does not support capability %3 required by %4.")
                    .arg(m_backendCapabilities.backendName,
                         m_backendCapabilities.backendVersion,
                         requiredCapability,
                         command),
                true,
                QStringLiteral("Upgrade the libTAS backend or switch TASUI_BACKEND to a build that advertises %1.")
                    .arg(requiredCapability),
                {{QStringLiteral("capability"), requiredCapability},
                 {QStringLiteral("command"), command}});
            if (callback) {
                callback(QJsonObject{
                    {QStringLiteral("ok"), false},
                    {QStringLiteral("error"), error.message},
                    {QStringLiteral("errorCode"), TasUI::Protocol::BackendError::codeName(error.code)}});
            } else if (reportError) {
                setStructuredError(error);
            }
            return;
        }
    }

    const int id = m_nextId++;
    QJsonObject request{{QStringLiteral("id"), id}, {QStringLiteral("cmd"), command}};
    for (auto it = args.begin(); it != args.end(); ++it)
        request.insert(it.key(), it.value());

    if (callback)
        m_pending.insert(id, {command, std::move(callback), reportError});

    m_socket->write(QJsonDocument(request).toJson(QJsonDocument::Compact) + '\n');
    m_socket->flush();
}

void Backend::handleLine(const QByteArray &line)
{
    const QJsonDocument document = QJsonDocument::fromJson(line);
    if (!document.isObject())
        return;

    const QJsonObject response = document.object();
    const auto event = response.value(QStringLiteral("event")).toString();
    if (event == QStringLiteral("screenshot")) {
        if (response.value(QStringLiteral("ok")).toBool())
            emit screenshotTaken(response.value(QStringLiteral("path")).toString());
        else
            setError(tr("Could not save screenshot"));
        return;
    }
    if (event == QStringLiteral("alert")) {
        const QString text = response.value(QStringLiteral("text")).toString();
        if (text.trimmed().isEmpty())
            return;
        m_alertText = text;
        emit alertChanged();
        return;
    }
    if (event == QStringLiteral("paused")) {
        const auto paused = response.value(QStringLiteral("paused"));
        const auto key = QStringLiteral("paused");
        if (paused.isBool() && m_state.value(key) != paused.toBool()) {
            m_state.insert(key, paused.toBool());
            emit stateChanged();
        }
        return;
    }

    const int id = response.value(QStringLiteral("id")).toInt(-1);
    if (id <= 0)
        return;
    const PendingRequest pending = m_pending.take(id);
    if (pending.callback)
        pending.callback(response);

    if (pending.reportError && !response.value(QStringLiteral("ok")).toBool()) {
        const auto error = TasUI::Protocol::parseResponseError(pending.operation, response);
        if (!error.message.isEmpty())
            setStructuredError(error);
    }
}

void Backend::pollState()
{
    request(QStringLiteral("state"), {}, [this](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool())
            return;
        setState(response.value(QStringLiteral("result")).toObject());
    });
}

void Backend::setState(const QJsonObject &state)
{
    const auto revision = state.value(QStringLiteral("editorRevision")).toInteger();
    const bool editorChanged = m_state.value(QStringLiteral("editorRevision")).toLongLong() != revision;
    m_state = TasUI::Protocol::normalizeState(state);
    const auto status = TasUI::Protocol::sessionStatusFromInt(state.value(QStringLiteral("status")).toInt(-1));
    if (m_stepTarget >= 0) {
        if (status != TasUI::Protocol::SessionStatus::Active || gameStopping()
            || state.value(QStringLiteral("loadingSavestate")).toBool()) {
            m_stepTarget = -1;
        } else if (state.value(QStringLiteral("paused")).toBool()) {
            const qint64 frame = state.value(QStringLiteral("frame")).toInteger();
            if (m_stepTarget == 0) {
                m_stepTarget = frame + 1;
                request(QStringLiteral("control.runToFrame"), {{QStringLiteral("frame"), m_stepTarget}},
                        [this](const QJsonObject &reply) {
                    if (!reply.value(QStringLiteral("ok")).toBool())
                        m_stepTarget = -1;
                });
            } else if (frame >= m_stepTarget) {
                m_stepTarget = -1;
            }
        }
    }
    m_inputModel->setSavestateFrames(m_state.value(QStringLiteral("savestateFrames")).toList());
    if (gameStopping() && status == TasUI::Protocol::SessionStatus::Inactive
        && state.value(QStringLiteral("gameWindowId")).toInteger(-1) == 0) {
        setStopProgress(StopProgress::Idle);
    }
    emit stateChanged();

    const int frames = state.value(QStringLiteral("movieFrames")).toInt(-1);
    if (editorChanged)
        refreshEditorData();
    else if (frames != m_lastFrameCount)
        syncInputs(frames > m_lastFrameCount && status == TasUI::Protocol::SessionStatus::Active);
    const bool gameActive = !m_configureOnly && static_cast<int>(status) > 0;
    m_preview.setWindowId(gameActive
        ? static_cast<quint32>(state.value(QStringLiteral("gameWindowId")).toInteger())
        : 0);
}

void Backend::refreshMarkers()
{
    request(QStringLiteral("markers.list"), {}, [this](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool())
            return;
        const QJsonArray markers = response.value(QStringLiteral("result")).toObject()
                                       .value(QStringLiteral("markers")).toArray();
        QVariantList list;
        for (const QJsonValue &value : markers) {
            const QJsonObject marker = value.toObject();
            QVariantMap entry;
            entry.insert(QStringLiteral("frame"), marker.value(QStringLiteral("frame")).toInt());
            entry.insert(QStringLiteral("text"), marker.value(QStringLiteral("text")).toString());
            entry.insert(QStringLiteral("label"),
                         QStringLiteral("%1  %2").arg(marker.value(QStringLiteral("frame")).toInt())
                             .arg(marker.value(QStringLiteral("text")).toString()));
            list.append(entry);
        }
        m_markers = list;
        emit markersChanged();
    });
}

void Backend::loadChangeLog()
{
    request(QStringLiteral("editor.changeLog.get"), {}, [this](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool()) {
            setError(response.value(QStringLiteral("error")).toString());
            return;
        }
        const QJsonObject result = response.value(QStringLiteral("result")).toObject();
        const QJsonArray actions = result.value(QStringLiteral("actions")).toArray();
        QVariantList entries;
        entries.reserve(actions.size());
        for (const QJsonValue &value : actions) {
            const QJsonObject action = value.toObject();
            const QString source = translateDisplay(action.value(QStringLiteral("source")).toString());
            const QJsonArray args = action.value(QStringLiteral("args")).toArray();
            if (args.size() == 2)
                entries.append(source.arg(args.at(0).toString(), args.at(1).toString()));
            else if (args.size() == 1)
                entries.append(source.arg(args.at(0).toString()));
            else
                entries.append(source);
        }
        const int index = result.value(QStringLiteral("index")).toInt();
        if (m_changeLogEntries == entries && m_changeLogIndex == index)
            return;
        m_changeLogEntries = entries;
        m_changeLogIndex = index;
        emit changeLogChanged();
    });
}

void Backend::moveChangeLog(int index)
{
    request(QStringLiteral("editor.changeLog.goto"), {{QStringLiteral("index"), index}},
            [this](const QJsonObject &response) {
                if (!response.value(QStringLiteral("ok")).toBool()) {
                    setError(response.value(QStringLiteral("error")).toString());
                    return;
                }
                refreshEditorData();
            });
}

void Backend::setControllerPanelVisible(bool visible)
{
    if (connected())
        request(QStringLiteral("controller.inputs.setVisible"), {{QStringLiteral("visible"), visible}});
}

void Backend::loadControllerInputs()
{
    request(QStringLiteral("controller.inputs.getAll"), {}, [this](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool()) {
            setError(response.value(QStringLiteral("error")).toString());
            return;
        }
        const QVariantList inputs = response.value(QStringLiteral("result")).toObject()
                                        .value(QStringLiteral("controllers")).toArray()
                                        .toVariantList();
        if (m_controllerInputs == inputs)
            return;
        m_controllerInputs = inputs;
        emit controllerInputsChanged();
    });
}

void Backend::setControllerInputs(int controller, const QVariantMap &inputs)
{
    request(QStringLiteral("controller.inputs.set"),
            {{QStringLiteral("controller"), controller},
             {QStringLiteral("axes"),
              QJsonArray::fromVariantList(inputs.value(QStringLiteral("axes")).toList())},
             {QStringLiteral("buttons"), inputs.value(QStringLiteral("buttons")).toInt()}},
            [this](const QJsonObject &response) {
                if (!response.value(QStringLiteral("ok")).toBool()) {
                    setError(response.value(QStringLiteral("error")).toString());
                    return;
                }
                loadControllerInputs();
            });
}

void Backend::addMarker(int frame, const QString &text)
{
    request(QStringLiteral("markers.add"),
            {{QStringLiteral("frame"), frame}, {QStringLiteral("text"), text}},
            [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    refreshMarkers();
            });
}

void Backend::removeMarker(int frame)
{
    request(QStringLiteral("markers.remove"), {{QStringLiteral("frame"), frame}},
            [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    refreshMarkers();
            });
}


void Backend::setSpeed(int divisor)
{
    request(QStringLiteral("control.speed"), {{QStringLiteral("divisor"), divisor}});
}

void Backend::toggleEncode(bool overwrite)
{
    request(QStringLiteral("control.encode"), {{QStringLiteral("overwrite"), overwrite}},
            [this](const QJsonObject &response) {
        const QString existing = response.value(QStringLiteral("result")).toObject()
                                    .value(QStringLiteral("confirmOverwrite")).toString();
        if (!existing.isEmpty())
            emit encodeOverwriteRequested(existing);
        else if (response.value(QStringLiteral("ok")).toBool())
            pollState();
    });
}

void Backend::setAutoRestart(bool on)
{
    request(QStringLiteral("control.autoRestart"), {{QStringLiteral("on"), on}});
}

void Backend::setPauseAtFrame(int frame)
{
    request(QStringLiteral("control.pauseAtFrame"), {{QStringLiteral("frame"), frame}});
}

void Backend::setMovieSkipSettings(bool on)
{
    request(QStringLiteral("movie.skipSettings"), {{QStringLiteral("on"), on}});
}

void Backend::setRecording(bool recording)
{
    request(QStringLiteral("movie.recording"), {{QStringLiteral("recording"), recording}});
}

void Backend::setInitialMovieOptions(const QVariantMap &options)
{
    if (connected())
        request(QStringLiteral("movie.initial"), QJsonObject::fromVariantMap(options));
}

void Backend::saveGameArguments(const QString &arguments)
{
    if (connected())
        request(QStringLiteral("session.arguments"), {{QStringLiteral("arguments"), arguments}});
}

void Backend::openMovie(const QString &path)
{
    if (!connected()) {
        if (m_configureOnly && sessionRunning())
            m_pendingMovieOpen = path;
        else
            setError(tr("Control socket disconnected"));
        return;
    }
    request(QStringLiteral("movie.open"), {{QStringLiteral("path"), path}},
            [this, path](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool())
            return;
        rememberPath(QStringLiteral("movie"), path);
        m_inputModel->clear();
        emit movieOpened(path);
        refreshEditorData();
        pollState();
    });
}

void Backend::setFastForwardMode(int mode)
{
    request(QStringLiteral("control.fastforwardMode"), {{QStringLiteral("mode"), mode}});
}

void Backend::setFastForwardRender(int render)
{
    request(QStringLiteral("control.fastforwardRender"), {{QStringLiteral("render"), render}});
}

void Backend::seek(int frame)
{
    if (frame < 0)
        return;
    request(QStringLiteral("control.seek"), {{QStringLiteral("frame"), frame}});
}

void Backend::runToFrame(int frame)
{
    request(QStringLiteral("control.runToFrame"), {{QStringLiteral("frame"), frame}});
}

QString Backend::translateDisplay(const QString &source) const
{
    return source.isEmpty() ? source : QCoreApplication::translate("tasui", source.toUtf8().constData());
}

QString Backend::inputDisplayName(const QVariantMap &input) const
{
    const QString description = input.value(QStringLiteral("description")).toString();
    return description == input.value(QStringLiteral("defaultDescription")).toString()
        ? translateDisplay(description) : description;
}

void Backend::requestAvailableInputs()
{
    request(QStringLiteral("inputs.available"), {}, [this](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool())
            return;
        const QJsonArray list = response.value(QStringLiteral("result")).toObject()
                                    .value(QStringLiteral("inputs")).toArray();
        QVariantList rows;
        for (const QJsonValue &value : list) {
            const QJsonObject entry = value.toObject();
            QVariantMap row;
            row.insert(QStringLiteral("type"), entry.value(QStringLiteral("type")).toInt());
            row.insert(QStringLiteral("which"), entry.value(QStringLiteral("which")).toInt());
            row.insert(QStringLiteral("description"), entry.value(QStringLiteral("description")).toString());
            row.insert(QStringLiteral("defaultDescription"),
                       entry.value(QStringLiteral("defaultDescription")).toString());
            row.insert(QStringLiteral("group"), entry.value(QStringLiteral("group")).toInt());
            rows.append(row);
        }
        m_availableInputs = rows;
        emit availableInputsChanged();
    });
}

int Backend::editorKeysym(int qtKey, int nativeVirtualKey, const QString &text, bool pressed) const
{
    if (qtKey == Qt::Key_Tab)
        return XKB_KEY_Tab;
    if (nativeVirtualKey > 0)
        return nativeVirtualKey;
    if (m_lastNativeVirtualKey > 0 && m_lastQtKey == qtKey && m_lastKeyPressed == pressed
        && m_lastKeyText == text)
        return m_lastNativeVirtualKey;
    return qtKeyToKeysym(qtKey, text);
}

bool Backend::addInputKey(int qtKey, int nativeVirtualKey, const QString &text)
{
    const int keysym = editorKeysym(qtKey, nativeVirtualKey, text, true);
    if (!keysym)
        return false;
    if (!connected()) {
        setError(tr("Control socket disconnected"));
        return false;
    }
    request(QStringLiteral("inputs.addKey"), {{QStringLiteral("keysym"), keysym}},
            [this](const QJsonObject &response) {
        if (response.value(QStringLiteral("ok")).toBool())
            refreshEditorData();
    });
    return true;
}

bool Backend::editorKey(int qtKey, int nativeVirtualKey, int modifiers, const QString &text, bool pressed)
{
    const int keysym = editorKeysym(qtKey, nativeVirtualKey, text, pressed);
    if (!keysym || !connected())
        return false;
    request(QStringLiteral("editor.key"),
            {{QStringLiteral("keysym"), keysym}, {QStringLiteral("modifiers"), editorModifierMask(modifiers)},
             {QStringLiteral("pressed"), pressed}});
    return true;
}

void Backend::addColumn(int type, int which, const QString &description, const QJSValue &callback)
{
    request(QStringLiteral("inputs.addColumn"),
            {{QStringLiteral("type"), type}, {QStringLiteral("which"), which},
             {QStringLiteral("description"), description}},
            replyForScript(callback, [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    refreshEditorData();
            }), !callback.isCallable());
}

void Backend::loadFrameEvents(int frame, const QJSValue &callback)
{
    request(QStringLiteral("editor.events.get"), {{QStringLiteral("frame"), frame}},
            replyForScript(callback), !callback.isCallable());
}

void Backend::saveFrameEvents(int frame, const QVariantList &events, const QJSValue &callback)
{
    request(QStringLiteral("editor.events.set"),
            {{QStringLiteral("frame"), frame}, {QStringLiteral("events"), QJsonArray::fromVariantList(events)}},
            replyForScript(callback, [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    refreshEditorData();
            }), !callback.isCallable());
}

void Backend::loadMovieSettings()
{
    loadPreference(QStringLiteral("movie.settings.get"), &m_movieSettings,
                   &Backend::movieSettingsChanged, true);
}

void Backend::saveMovieSettings(const QVariantMap &settings)
{
    request(QStringLiteral("movie.settings.set"),
            {{QStringLiteral("settings"), QJsonObject::fromVariantMap(settings)}},
            [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    loadMovieSettings();
            });
}

void Backend::loadAnnotations(const QJSValue &callback)
{
    request(QStringLiteral("movie.annotations.get"), {}, replyForScript(callback), !callback.isCallable());
}

void Backend::saveAnnotations(const QString &text, const QJSValue &callback)
{
    request(QStringLiteral("movie.annotations.set"), {{QStringLiteral("text"), text}},
            replyForScript(callback), !callback.isCallable());
}

void Backend::loadEncodeConfig()
{
    loadPreference(QStringLiteral("encode.config.get"), &m_encodeConfig, &Backend::encodeConfigChanged);
}

void Backend::saveEncodeConfig(const QVariantMap &settings)
{
    request(QStringLiteral("encode.config.set"),
            {{QStringLiteral("settings"), QJsonObject::fromVariantMap(settings)}},
            [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    loadEncodeConfig();
            });
}

void Backend::saveDefaultEncodeConfig(const QString &options)
{
    request(QStringLiteral("encode.config.default"),
            {{QStringLiteral("ffmpegOptions"), options}});
}

void Backend::loadExecutableOptions()
{
    loadPreference(QStringLiteral("executable.options.get"), &m_executableOptions,
                   &Backend::executableOptionsChanged);
}

void Backend::saveExecutableOptions(const QVariantMap &settings, const QJSValue &callback)
{
    savePreference(QStringLiteral("executable.options.set"), settings, callback, &Backend::loadExecutableOptions);
}

void Backend::loadRuntimeSettings()
{
    loadPreference(QStringLiteral("settings.runtime.get"), &m_runtimeSettings,
                   &Backend::runtimeSettingsChanged);
}

void Backend::saveRuntimeSettings(const QVariantMap &settings, const QJSValue &callback)
{
    savePreference(QStringLiteral("settings.runtime.set"), settings, callback, &Backend::loadRuntimeSettings);
}

void Backend::loadMoviePreferences()
{
    loadPreference(QStringLiteral("settings.movie.get"), &m_moviePreferences,
                   &Backend::moviePreferencesChanged);
}

void Backend::saveMoviePreferences(const QVariantMap &settings, const QJSValue &callback)
{
    savePreference(QStringLiteral("settings.movie.set"), settings, callback, &Backend::loadMoviePreferences);
}

void Backend::loadPathSettings()
{
    loadPreference(QStringLiteral("settings.paths.get"), &m_pathSettings,
                   &Backend::pathSettingsChanged);
}

void Backend::savePathSettings(const QVariantMap &settings, const QJSValue &callback)
{
    savePreference(QStringLiteral("settings.paths.set"), settings, callback, &Backend::loadPathSettings);
}

void Backend::loadPreference(const QString &command, QVariantMap *target,
                             void (Backend::*changed)(), bool onlyWhenChanged)
{
    request(command, {}, [this, target, changed, onlyWhenChanged](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool())
            return;
        const QVariantMap values = response.value(QStringLiteral("result")).toObject().toVariantMap();
        if (onlyWhenChanged && *target == values)
            return;
        *target = values;
        emit (this->*changed)();
    });
}

void Backend::savePreference(const QString &command, const QVariantMap &settings,
                             const QJSValue &callback, void (Backend::*readBack)())
{
    request(command, {{QStringLiteral("settings"), QJsonObject::fromVariantMap(settings)}},
            replyForScript(callback, [this, readBack](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    (this->*readBack)();
            }), !callback.isCallable());
}

void Backend::setInputFlag(int column, const QString &flag, bool on)
{
    m_inputModel->setColumnFlag(column, flag, on);
    request(QStringLiteral("inputs.flag"),
            {{QStringLiteral("column"), column},
             {QStringLiteral("flag"), flag},
             {QStringLiteral("on"), on}},
            [this](const QJsonObject &response) {
                if (!response.value(QStringLiteral("ok")).toBool())
                    refreshInputs();
            });
}

void Backend::setRealtime(int sec, int nsec)
{
    request(QStringLiteral("control.setRealtime"),
            {{QStringLiteral("sec"), sec}, {QStringLiteral("nsec"), nsec}});
}

void Backend::exportMovie(const QString &path)
{
    request(QStringLiteral("movie.export"),
            {{QStringLiteral("path"), path}, {QStringLiteral("overwrite"), true}});
}

void Backend::loadBranch(int slot)
{
    request(QStringLiteral("control.loadBranch"), {{QStringLiteral("slot"), slot}});
}

void Backend::setMouseRelative(bool on)
{
    request(QStringLiteral("input.mouseRelative"), {{QStringLiteral("on"), on}});
}

void Backend::takeScreenshot()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation)
                        + QStringLiteral("/tasui");
    if (!QDir().mkpath(dir)) {
        setError(tr("Could not open directory: %1").arg(dir));
        return;
    }
    const QString path = dir + QStringLiteral("/tasui-%1.png")
                                    .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz")));
    request(QStringLiteral("control.screenshot"), {{QStringLiteral("path"), path}});
}


void Backend::refreshInputs()
{
    syncInputs(false);
}

void Backend::syncInputs(bool growing)
{
    m_inputMetaDirty = m_inputMetaDirty || !growing;
    const int generation = ++m_inputGeneration;

    request(QStringLiteral("inputs.meta"), {}, [this, generation](const QJsonObject &response) {
        if (generation != m_inputGeneration || !response.value(QStringLiteral("ok")).toBool())
            return;

        const QJsonObject result = response.value(QStringLiteral("result")).toObject();
        const int frames = result.value(QStringLiteral("frameCount")).toInt();
        const QJsonArray columns = result.value(QStringLiteral("columns")).toArray();
        m_lastFrameCount = frames;
        const bool preservedRows = m_inputModel->applyMeta(frames, columns.toVariantList());
        if (m_inputMetaDirty || !preservedRows)
            m_loadedInputFrames = 0;
        m_inputMetaDirty = false;
        fetchChunk(generation, m_loadedInputFrames, frames);
    });
}

void Backend::fetchChunk(int generation, int start, int total)
{
    if (generation != m_inputGeneration || start >= total)
        return;

    const int count = std::min(2000, total - start);
    request(QStringLiteral("inputs.range"),
            {{QStringLiteral("start"), start}, {QStringLiteral("count"), count}},
            [this, generation, start, count, total](const QJsonObject &response) {
                if (generation != m_inputGeneration || !response.value(QStringLiteral("ok")).toBool())
                    return;
                const QJsonObject result = response.value(QStringLiteral("result")).toObject();
                const QVariantList rows = result.value(QStringLiteral("rows")).toArray().toVariantList();
                m_inputModel->applyRows(start, rows);
                m_loadedInputFrames = start + qMin(count, static_cast<int>(rows.size()));
                if (rows.size() == count)
                    fetchChunk(generation, m_loadedInputFrames, total);
            });
}

void Backend::pause(bool paused)
{
    if (!paused) {
        m_hktasObserver.acknowledgeResume();
        m_stepTarget = -1;
    }
    request(QStringLiteral("control.pause"), {{QStringLiteral("paused"), paused}});
}

void Backend::frameAdvance()
{
    const auto status = TasUI::Protocol::sessionStatusFromInt(m_state.value(QStringLiteral("status"), -1).toInt());
    if (m_stepTarget >= 0 || gameStopping() || status != TasUI::Protocol::SessionStatus::Active)
        return;
    // The backend's frame-advance hotkey repeats. Bound this action by the paused cursor instead.
    m_stepTarget = 0;
    request(QStringLiteral("control.pause"), {{QStringLiteral("paused"), true}}, [this](const QJsonObject &reply) {
        if (!reply.value(QStringLiteral("ok")).toBool())
            m_stepTarget = -1;
        else
            pollState();
    });
}

void Backend::setFastForward(bool on)
{
    request(QStringLiteral("control.fastforward"), {{QStringLiteral("on"), on}});
}

void Backend::saveState(int slot)
{
    request(QStringLiteral("control.save"), {{QStringLiteral("slot"), slot}});
}

void Backend::loadState(int slot)
{
    request(QStringLiteral("control.load"), {{QStringLiteral("slot"), slot}});
}

void Backend::saveMovie()
{
    request(QStringLiteral("movie.save"));
}

void Backend::paintInput(int first, int last, int column, int value, int alternateFrom)
{
    if (m_inputModel->columnLocked(column))
        return;
    request(QStringLiteral("inputs.set"),
            {{QStringLiteral("frame"), first}, {QStringLiteral("last"), last},
             {QStringLiteral("column"), column - 2}, {QStringLiteral("value"), value},
             {QStringLiteral("type"), m_inputModel->columnType(column)},
             {QStringLiteral("which"), m_inputModel->columnWhich(column)},
             {QStringLiteral("alternateFrom"), alternateFrom}},
            [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    pollState();
            });
}

void Backend::editFrames(const QString &operation, int first, int count,
                         const QString &clipboard, const QJSValue &callback, const QVariantList &ranges)
{
    QJsonObject args{{QStringLiteral("op"), operation}, {QStringLiteral("first"), first},
                     {QStringLiteral("count"), count}};
    const bool paste = operation == QStringLiteral("paste") || operation == QStringLiteral("pasteInsert");
    if (!clipboard.isEmpty())
        args.insert(QStringLiteral("clipboard"), clipboard);
    else if (paste && m_clipboard)
        args.insert(QStringLiteral("clipboard"), m_clipboard->text());
    if (!ranges.isEmpty())
        args.insert(QStringLiteral("ranges"), QJsonArray::fromVariantList(ranges));

    const bool copy = operation == QStringLiteral("copy");
    const bool cut = operation == QStringLiteral("cut");
    request(QStringLiteral("editor.frames"), args,
            replyForScript(callback, [this, copy, cut](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool())
            return;
        const QJsonObject result = response.value(QStringLiteral("result")).toObject();
        if ((copy || cut) && m_clipboard) {
            const QJsonValue text = result.value(QStringLiteral("clipboard"));
            if (text.isString())
                m_clipboard->setText(text.toString());
        }
        if (!copy && !result.value(QStringLiteral("pending")).toBool())
            refreshEditorData();
    }));
}

bool Backend::inputClipboardAvailable() const
{
    return m_clipboard && !m_clipboard->text().isEmpty();
}

bool Backend::saveInputClip(const QString &name)
{
    const QString text = m_clipboard ? m_clipboard->text() : QString();
    QString error;
    if (!m_clipboardArchive.save(name, text, &error)) {
        setStructuredError(TasUI::Protocol::BackendError::fromCode(
            TasUI::Protocol::BackendErrorCode::LocalIoError,
            QStringLiteral("clipboard.save"), error, true));
        return false;
    }
    emit inputClipsChanged();
    return true;
}

bool Backend::removeInputClip(const QString &name)
{
    QString error;
    if (!m_clipboardArchive.remove(name, &error)) {
        setStructuredError(TasUI::Protocol::BackendError::fromCode(
            TasUI::Protocol::BackendErrorCode::LocalIoError,
            QStringLiteral("clipboard.remove"), error, true));
        return false;
    }
    emit inputClipsChanged();
    return true;
}

bool Backend::copyInputClip(const QString &name)
{
    QString text;
    QString error;
    if (!m_clipboardArchive.textFor(name, &text, &error)) {
        setStructuredError(TasUI::Protocol::BackendError::fromCode(
            TasUI::Protocol::BackendErrorCode::InvalidInput,
            QStringLiteral("clipboard.copy"), error, true));
        return false;
    }
    if (!m_clipboard) {
        setStructuredError(TasUI::Protocol::BackendError::fromCode(
            TasUI::Protocol::BackendErrorCode::LocalIoError,
            QStringLiteral("clipboard.copy"),
            tr("The system clipboard is unavailable."), true));
        return false;
    }
    m_clipboard->setText(text);
    return true;
}

void Backend::editColumn(const QString &operation, int column, const QVariantMap &values)
{
    QJsonObject args = QJsonObject::fromVariantMap(values);
    args.insert(QStringLiteral("op"), operation);
    args.insert(QStringLiteral("type"), m_inputModel->columnType(column));
    args.insert(QStringLiteral("which"), m_inputModel->columnWhich(column));
    request(QStringLiteral("editor.column"), args, [this](const QJsonObject &response) {
        if (response.value(QStringLiteral("ok")).toBool())
            refreshEditorData();
    });
}

void Backend::setEditorOptions(const QVariantMap &options)
{
    request(QStringLiteral("editor.options"), QJsonObject::fromVariantMap(options), [this](const QJsonObject &response) {
        if (response.value(QStringLiteral("ok")).toBool())
            pollState();
    });
}

void Backend::refreshEditorData()
{
    refreshInputs();
    refreshMarkers();
    loadChangeLog();
}

void Backend::undoEditor()
{
    request(QStringLiteral("editor.undo"), {}, [this](const QJsonObject &response) {
        if (response.value(QStringLiteral("ok")).toBool())
            refreshEditorData();
    });
}

void Backend::redoEditor()
{
    request(QStringLiteral("editor.redo"), {}, [this](const QJsonObject &response) {
        if (response.value(QStringLiteral("ok")).toBool())
            refreshEditorData();
    });
}


QString Backend::defaultMoviePath(const QString &game) const
{
    const QString base = QFileInfo(game).completeBaseName();
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
                        + QStringLiteral("/tasui");
    return dir + QLatin1Char('/') + (base.isEmpty() ? QStringLiteral("session") : base)
           + QStringLiteral(".ltm");
}

void Backend::browsePath(const QString &kind, const QString &title, const QString &extension)
{
    auto *process = new QProcess(this);
    connect(process, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), this,
            [this, process, kind](int code, QProcess::ExitStatus) {
                const QString path = QString::fromUtf8(process->readAllStandardOutput()).trimmed();
                process->deleteLater();
                if (code == 0 && !path.isEmpty())
                    emit pathBrowsed(kind, path);
            });
    QStringList arguments{QStringLiteral("file"), QStringLiteral("select"),
                          QStringLiteral("--title"), title};
    if (!extension.isEmpty())
        arguments << QStringLiteral("--extensions") << extension;
    process->start(QStringLiteral("omarchy"), arguments);
}

void Backend::browseGame()
{
    browsePath(QStringLiteral("game"), QStringLiteral("Game executable"));
}

void Backend::browseMovie()
{
    browsePath(QStringLiteral("movie"), QStringLiteral("Movie file"), QStringLiteral("ltm"));
}

void Backend::requestInputMapping(const QString &command, const QJsonObject &args)
{
    setError({});
    request(command, args, [this](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool())
            return;
        m_inputMappings = response.value(QStringLiteral("result")).toObject()
                              .value(QStringLiteral("groups")).toArray().toVariantList();
        emit inputMappingsChanged();
    });
}

void Backend::loadInputMappings()
{
    requestInputMapping(QStringLiteral("inputs.mapping.get"));
}

void Backend::updateInputMapping(int group, int row, const QString &action)
{
    requestInputMapping(QStringLiteral("inputs.mapping.set"),
                        {{QStringLiteral("group"), group}, {QStringLiteral("row"), row},
                         {QStringLiteral("action"), action}});
}

void Backend::beginInputMappingCapture(int group, int row)
{
    if (row < 0 || !connected())
        return;
    m_mappingCaptureGroup = group;
    m_mappingCaptureRow = row;
}

void Backend::cancelInputMappingCapture()
{
    if (m_mappingCaptureRow < 0)
        return;
    m_mappingCaptureRow = -1;
}

bool Backend::eventFilter(QObject *object, QEvent *event)
{
    const QEvent::Type type = event->type();
    if (type == QEvent::KeyPress || type == QEvent::KeyRelease) {
        // Qt Quick exposes the scan code, but only QKeyEvent retains the native keysym.
        const auto *key = static_cast<const QKeyEvent *>(event);
        m_lastQtKey = key->key();
        m_lastNativeVirtualKey = static_cast<int>(key->nativeVirtualKey());
        m_lastKeyText = key->text();
        m_lastKeyPressed = type == QEvent::KeyPress;
    }
    if (m_mappingCaptureRow < 0)
        return QObject::eventFilter(object, event);
    if (type == QEvent::ShortcutOverride) {
        event->accept();
        return true;
    }
    if (type != QEvent::KeyPress)
        return QObject::eventFilter(object, event);

    const auto *key = static_cast<QKeyEvent *>(event);
    const int row = m_mappingCaptureRow;
    const int group = m_mappingCaptureGroup;
    const auto modifiers = key->modifiers() & (Qt::ShiftModifier | Qt::ControlModifier
                                               | Qt::AltModifier | Qt::MetaModifier);
    const bool modifierKey = key->key() == Qt::Key_Shift || key->key() == Qt::Key_Control
        || key->key() == Qt::Key_Alt || key->key() == Qt::Key_Meta || key->key() == Qt::Key_AltGr;
    if (key->isAutoRepeat() || !key->nativeVirtualKey() || (group == -1 && modifierKey))
        return true;

    cancelInputMappingCapture();
    requestInputMapping(QStringLiteral("inputs.mapping.set"),
                        {{QStringLiteral("group"), group}, {QStringLiteral("row"), row},
                         {QStringLiteral("action"), QStringLiteral("assign")},
                         {QStringLiteral("nativeKey"), static_cast<int>(key->nativeVirtualKey())},
                         {QStringLiteral("modifiers"), static_cast<int>(modifiers)}});
    emit inputMappingKeyCaptured();
    return true;
}

void Backend::rememberPath(const QString &kind, const QString &path)
{
    const QString normalized = QDir::cleanPath(path.trimmed());
    if (normalized.isEmpty() || normalized == QStringLiteral("."))
        return;

    QStringList *history = nullptr;
    QString settingsKey;
    if (kind == QStringLiteral("game")) {
        if (!QFileInfo(normalized).isFile())
            return;
        history = &m_recentGamePaths;
        settingsKey = QStringLiteral("history/gamePaths");
    } else if (kind == QStringLiteral("movie")) {
        history = &m_recentMoviePaths;
        settingsKey = QStringLiteral("history/moviePaths");
    } else {
        return;
    }

    history->removeAll(normalized);
    history->prepend(normalized);
    while (history->size() > 10)
        history->removeLast();

    QSettings settings(QStringLiteral("tasui"), QStringLiteral("tasui"));
    settings.setValue(settingsKey, *history);
    emit recentPathsChanged();
}
