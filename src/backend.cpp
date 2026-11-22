#include "backend.h"

#include "inputmodel.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLocalSocket>
#include <QProcessEnvironment>
#include <QDateTime>
#include <QStandardPaths>
#include <QTimer>

#include <algorithm>

namespace {

QString prependPath(const QString &value, const QString &entry)
{
    if (value.isEmpty())
        return entry;
    return entry + QLatin1Char(':') + value;
}

} // namespace

Backend::Backend(QObject *parent)
    : QObject(parent)
    , m_inputModel(new InputModel(this))
    , m_pollTimer(new QTimer(this))
    , m_connectTimer(new QTimer(this))
    , m_previewTimer(new QTimer(this))
{
    m_pollTimer->setInterval(100);
    connect(m_pollTimer, &QTimer::timeout, this, &Backend::pollState);
    connect(m_inputModel, &InputModel::inputEdited, this, &Backend::setInput);

    m_previewTimer->setInterval(250);
    connect(m_previewTimer, &QTimer::timeout, this, &Backend::pollPreview);

    m_connectTimer->setInterval(200);
    connect(m_connectTimer, &QTimer::timeout, this, [this] {
        if (!m_socket || m_socket->state() == QLocalSocket::ConnectedState) {
            m_connectTimer->stop();
            return;
        }
        if (m_process.state() == QProcess::NotRunning) {
            m_connectTimer->stop();
            setError(QStringLiteral("libTAS backend exited before the control socket connected"));
            return;
        }
        if (++m_connectAttempts > 50) {
            m_connectTimer->stop();
            setError(QStringLiteral("libTAS backend did not expose its control socket"));
            return;
        }
        m_socket->abort();
        m_socket->connectToServer(m_socketPath);
    });

    connect(&m_process, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_pollTimer->stop();
        m_connectTimer->stop();
        m_state.clear();
        m_lastFrameCount = -1;
        m_inputModel->clear();
        emit stateChanged();
        emit sessionRunningChanged();
        if (status == QProcess::CrashExit)
            setError(QStringLiteral("libTAS backend crashed"));
        else if (code != 0)
            setError(QStringLiteral("libTAS backend exited with code %1").arg(code));
        emit connectedChanged();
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
    stopSession();
}

QString Backend::socketPath() const
{
    return m_socketPath;
}

void Backend::setError(const QString &error)
{
    m_error = error;
    emit errorChanged();
}

void Backend::startSession(const QVariantMap &options)
{
    if (m_process.state() != QProcess::NotRunning)
        stopSession();

    setError({});

    const QString game = options.value(QStringLiteral("game")).toString();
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

    const QFileInfo gameInfo(game);
    if (!gameInfo.exists() || !gameInfo.isFile()) {
        setError(QStringLiteral("game executable not found: %1").arg(game));
        return;
    }

    QString moviePath = movie;
    if (moviePath.isEmpty())
        moviePath = defaultMoviePath(game);
    const QFileInfo movieInfo(moviePath);
    QDir().mkpath(movieInfo.absolutePath());

    const QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    m_runtimeDir = (runtime.isEmpty() ? QStringLiteral("/tmp") : runtime) + QStringLiteral("/tasui");
    QDir().mkpath(m_runtimeDir);
    m_socketPath = m_runtimeDir + QStringLiteral("/session-%1.sock").arg(QCoreApplication::applicationPid());
    QFile::remove(m_socketPath);

    QString program = qEnvironmentVariable("TASUI_BACKEND");
    if (program.isEmpty()) {
        const QString local = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
                              + QStringLiteral("/libtas/usr/bin/libTAS");
        program = QFileInfo::exists(local) ? local
                                           : QStringLiteral("/opt/libtas/usr/bin/libTAS");
    }

    const bool movieEnabled = options.value(QStringLiteral("movieEnabled"), true).toBool();
    QStringList arguments{QStringLiteral("--ipc"), m_socketPath};
    if (movieEnabled)
        arguments << (recording ? QStringLiteral("-w") : QStringLiteral("-r")) << moviePath;
    arguments << game;
    if (!args.trimmed().isEmpty())
        arguments.append(QProcess::splitCommand(args));
    m_pendingAuthor = author;
    m_pendingDebug = debug;
    m_pendingSkipSettings = skipSettings;

    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("xcb"));
    env.insert(QStringLiteral("SDL_VIDEODRIVER"), QStringLiteral("x11"));
    const QString backendDir = QFileInfo(program).absolutePath();
    const QString soPath = backendDir + QStringLiteral("/libtas.so");
    if (QFileInfo::exists(soPath))
        env.insert(QStringLiteral("LIBTAS_SO_PATH"), soPath);
    const QString soPath32 = backendDir + QStringLiteral("/libtas32.so");
    if (QFileInfo::exists(soPath32))
        env.insert(QStringLiteral("LIBTAS32_SO_PATH"), soPath32);

    const QString compat = QStringLiteral("/opt/libtas/compat/sdl2");
    if (QFileInfo::exists(compat))
        env.insert(QStringLiteral("LD_LIBRARY_PATH"),
                   prependPath(env.value(QStringLiteral("LD_LIBRARY_PATH")), compat));
    env.insert(QStringLiteral("XDG_DATA_DIRS"),
               prependPath(env.value(QStringLiteral("XDG_DATA_DIRS")), QStringLiteral("/opt/libtas/usr/share")));

    m_process.setProcessEnvironment(env);
    m_process.setProgram(program);
    m_process.setArguments(arguments);
    m_process.start();

    if (!m_process.waitForStarted(3000)) {
        setError(QStringLiteral("cannot start %1: %2").arg(program, m_process.errorString()));
        return;
    }

    emit sessionRunningChanged();

    ensureSocket();
    m_connectAttempts = 0;
    m_socket->abort();
    m_socket->connectToServer(m_socketPath);
    m_connectTimer->start();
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
        emit connectedChanged();
        if (m_process.state() != QProcess::NotRunning)
            setError(QStringLiteral("control socket disconnected"));
    });
    connect(m_socket, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError) {
        /* Connection attempts are retried by the timer; only report an error
         * once a previously working channel drops. */
        if (m_connectTimer->isActive() || connected())
            return;
        if (m_socket->state() == QLocalSocket::UnconnectedState && m_process.state() != QProcess::NotRunning)
            return;
        setError(QStringLiteral("control socket error: %1").arg(m_socket->errorString()));
    });
}

void Backend::attachToBackend(const QString &path)
{
    m_socketPath = path;
    ensureSocket();
    m_socket->abort();
    m_socket->connectToServer(path);
    m_connectTimer->start();
}

void Backend::onSocketConnected()
{
    m_connectTimer->stop();
    m_connectAttempts = 0;
    setError({});
    emit connectedChanged();

    /* A fresh session starts paused on frame 0; the transport controls start
     * it. Fast-forward is off so a resumed session runs at normal speed. */
    request(QStringLiteral("hello"));
    request(QStringLiteral("movie.author"), {{QStringLiteral("value"), m_pendingAuthor}});
    request(QStringLiteral("movie.initial"),
            {{QStringLiteral("fpsNum"), m_pendingFpsNum},
             {QStringLiteral("fpsDen"), m_pendingFpsDen},
             {QStringLiteral("elapsedSec"), m_pendingElapsedSec},
             {QStringLiteral("elapsedNsec"), m_pendingElapsedNsec},
             {QStringLiteral("realSec"), m_pendingRealSec},
             {QStringLiteral("realNsec"), m_pendingRealNsec}});
    if (m_pendingSkipSettings)
        request(QStringLiteral("movie.skipSettings"), {{QStringLiteral("on"), true}});
    request(QStringLiteral("control.fastforward"), {{QStringLiteral("on"), false}});
    request(QStringLiteral("control.pause"), {{QStringLiteral("paused"), true}});
    request(QStringLiteral("control.start"), {{QStringLiteral("debug"), m_pendingDebug}});
    request(QStringLiteral("editor.setVisible"), {{QStringLiteral("visible"), true}});
    refreshInputs();
    refreshMarkers();
    m_pollTimer->start();
    m_previewTimer->start();
}

void Backend::stopSession()
{
    m_pollTimer->stop();
    m_connectTimer->stop();
    m_previewTimer->stop();

    if (m_socket && m_socket->state() == QLocalSocket::ConnectedState && m_process.state() != QProcess::NotRunning) {
        request(QStringLiteral("control.stop"));
        m_socket->flush();
    }

    if (m_process.state() != QProcess::NotRunning) {
        m_process.terminate();
        if (!m_process.waitForFinished(2000))
            m_process.kill();
    }

    if (m_socket)
        m_socket->abort();

    if (!m_socketPath.isEmpty())
        QFile::remove(m_socketPath);
}

void Backend::request(const QString &command, const QJsonObject &args, Callback callback)
{
    if (!m_socket || m_socket->state() != QLocalSocket::ConnectedState) {
        if (callback)
            callback(QJsonObject{{QStringLiteral("ok"), false},
                                 {QStringLiteral("error"), QStringLiteral("not connected")}});
        return;
    }

    const int id = m_nextId++;
    QJsonObject request{{QStringLiteral("id"), id}, {QStringLiteral("cmd"), command}};
    for (auto it = args.begin(); it != args.end(); ++it)
        request.insert(it.key(), it.value());

    if (callback)
        m_pending.insert(id, std::move(callback));

    m_socket->write(QJsonDocument(request).toJson(QJsonDocument::Compact) + '\n');
    m_socket->flush();
}

void Backend::handleLine(const QByteArray &line)
{
    const QJsonDocument document = QJsonDocument::fromJson(line);
    if (!document.isObject())
        return;

    const QJsonObject response = document.object();
    if (response.value(QStringLiteral("event")).toString() == QStringLiteral("alert")) {
        m_alertText = response.value(QStringLiteral("text")).toString();
        emit alertChanged();
        return;
    }

    const int id = response.value(QStringLiteral("id")).toInt(-1);
    const Callback callback = m_pending.take(id);
    if (!callback)
        return;

    callback(response);

    if (!response.value(QStringLiteral("ok")).toBool()) {
        const QString message = response.value(QStringLiteral("error")).toString();
        if (!message.isEmpty())
            setError(message);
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
    m_state = state.toVariantMap();
    emit stateChanged();

    const int frames = state.value(QStringLiteral("movieFrames")).toInt(-1);
    if (frames != m_lastFrameCount)
        refreshInputs();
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

void Backend::showNative(const QString &name)
{
    request(QStringLiteral("native.show"), {{QStringLiteral("window"), name}});
}

void Backend::setSpeed(int divisor)
{
    request(QStringLiteral("control.speed"), {{QStringLiteral("divisor"), divisor}});
}

void Backend::toggleEncode()
{
    request(QStringLiteral("control.encode"));
}

void Backend::setAutoRestart(bool on)
{
    request(QStringLiteral("control.autoRestart"), {{QStringLiteral("on"), on}});
}

void Backend::setPauseAtFrame(int frame)
{
    request(QStringLiteral("control.pauseAtFrame"), {{QStringLiteral("frame"), frame}});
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
            row.insert(QStringLiteral("group"), entry.value(QStringLiteral("group")).toInt());
            rows.append(row);
        }
        m_availableInputs = rows;
        emit availableInputsChanged();
    });
}

void Backend::addColumn(int type, int which, const QString &description)
{
    request(QStringLiteral("inputs.addColumn"),
            {{QStringLiteral("type"), type},
             {QStringLiteral("which"), which},
             {QStringLiteral("description"), description}},
            [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    refreshInputs();
            });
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
    request(QStringLiteral("movie.export"), {{QStringLiteral("path"), path}});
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
    QDir().mkpath(dir);
    const QString path = dir + QStringLiteral("/tasui-%1.png")
                                    .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss")));
    request(QStringLiteral("control.screenshot"), {{QStringLiteral("path"), path}});
    emit screenshotTaken(path);
}

void Backend::pollPreview()
{
    if (!connected() || m_state.value(QStringLiteral("status")).toInt() != 2)
        return;
    request(QStringLiteral("preview.frame"), {}, [this](const QJsonObject &response) {
        if (!response.value(QStringLiteral("ok")).toBool())
            return;
        const QJsonObject result = response.value(QStringLiteral("result")).toObject();
        const QString image = result.value(QStringLiteral("image")).toString();
        if (image.isEmpty())
            return;
        m_previewSource = QStringLiteral("data:image/jpeg;base64,") + image;
        emit previewChanged();
    });
}

void Backend::refreshInputs()
{
    const int generation = ++m_inputGeneration;

    request(QStringLiteral("inputs.meta"), {}, [this, generation](const QJsonObject &response) {
        if (generation != m_inputGeneration || !response.value(QStringLiteral("ok")).toBool())
            return;

        const QJsonObject result = response.value(QStringLiteral("result")).toObject();
        const int frames = result.value(QStringLiteral("frameCount")).toInt();
        const QJsonArray columns = result.value(QStringLiteral("columns")).toArray();
        m_lastFrameCount = frames;
        m_inputModel->applyMeta(frames, columns.toVariantList());
        fetchChunk(generation, 0, frames);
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
                m_inputModel->applyRows(start, result.value(QStringLiteral("rows")).toArray().toVariantList());
                fetchChunk(generation, start + count, total);
            });
}

void Backend::pause(bool paused)
{
    request(QStringLiteral("control.pause"), {{QStringLiteral("paused"), paused}});
}

void Backend::frameAdvance()
{
    request(QStringLiteral("control.frameAdvance"));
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

void Backend::setInput(int frame, int column, int value)
{
    request(QStringLiteral("inputs.set"),
            {{QStringLiteral("frame"), frame},
             {QStringLiteral("column"), column},
             {QStringLiteral("value"), value}},
            [this](const QJsonObject &response) {
                if (!response.value(QStringLiteral("ok")).toBool())
                    refreshInputs();
            });
}

void Backend::insertFrames(int frame, int count)
{
    request(QStringLiteral("inputs.insert"),
            {{QStringLiteral("frame"), frame}, {QStringLiteral("count"), count}},
            [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    refreshInputs();
            });
}

void Backend::removeFrames(int frame, int count)
{
    request(QStringLiteral("inputs.remove"),
            {{QStringLiteral("frame"), frame}, {QStringLiteral("count"), count}},
            [this](const QJsonObject &response) {
                if (response.value(QStringLiteral("ok")).toBool())
                    refreshInputs();
            });
}

void Backend::undoEditor()
{
    request(QStringLiteral("editor.undo"), {}, [this](const QJsonObject &) {
        refreshInputs();
        refreshMarkers();
    });
}

void Backend::redoEditor()
{
    request(QStringLiteral("editor.redo"), {}, [this](const QJsonObject &) {
        refreshInputs();
        refreshMarkers();
    });
}

void Backend::editFrameEvents(int frame)
{
    request(QStringLiteral("editor.editEvents"),
            {{QStringLiteral("frame"), frame}});
}

QString Backend::defaultMoviePath(const QString &game) const
{
    const QString base = QFileInfo(game).completeBaseName();
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
                        + QStringLiteral("/tasui");
    return dir + QLatin1Char('/') + (base.isEmpty() ? QStringLiteral("session") : base)
           + QStringLiteral(".ltm");
}

void Backend::browseGame()
{
    auto *process = new QProcess(this);
    connect(process, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), this,
            [this, process](int code, QProcess::ExitStatus) {
                const QString path = QString::fromUtf8(process->readAllStandardOutput()).trimmed();
                process->deleteLater();
                if (code == 0 && !path.isEmpty())
                    emit pathBrowsed(QStringLiteral("game"), path);
            });
    process->start(QStringLiteral("omarchy"),
                   {QStringLiteral("file"), QStringLiteral("select"),
                    QStringLiteral("--title"), QStringLiteral("Game executable")});
}

void Backend::browseMovie()
{
    auto *process = new QProcess(this);
    connect(process, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), this,
            [this, process](int code, QProcess::ExitStatus) {
                const QString path = QString::fromUtf8(process->readAllStandardOutput()).trimmed();
                process->deleteLater();
                if (code == 0 && !path.isEmpty())
                    emit pathBrowsed(QStringLiteral("movie"), path);
            });
    process->start(QStringLiteral("omarchy"),
                   {QStringLiteral("file"), QStringLiteral("select"),
                    QStringLiteral("--title"), QStringLiteral("Movie file"),
                    QStringLiteral("--extensions"), QStringLiteral("ltm")});
}
