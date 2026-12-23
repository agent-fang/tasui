#include "../src/backend.h"

#include <QGuiApplication>
#include <QJsonArray>
#include <QDir>
#include <QFile>
#include <QTemporaryDir>

#include <QElapsedTimer>
#include <QEventLoop>
#include <QJsonDocument>
#include <QLocalServer>
#include <QLocalSocket>
#include <QThread>

#include <functional>

static bool waitUntil(const std::function<bool()> &predicate, int timeoutMs = 5000)
{
    QElapsedTimer timer;
    timer.start();
    while (timer.elapsed() < timeoutMs) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
        if (predicate())
            return true;
        QThread::msleep(1);
    }
    return predicate();
}

#include <cstdio>

static int launchPeer(const QString &path)
{
    QLocalServer server;
    if (!server.listen(path))
        return 1;
    QObject::connect(&server, &QLocalServer::newConnection, &server, [&] {
        auto *peer = server.nextPendingConnection();
        QObject::connect(peer, &QLocalSocket::readyRead, peer,
                         [peer, ready = false, status = 0, window = 0, frame = 0]() mutable {
            while (peer->canReadLine()) {
                const auto request = QJsonDocument::fromJson(peer->readLine()).object();
                const auto command = request.value("cmd").toString();
                QJsonObject reply{{"id", request.value("id")}, {"ok", true}};
                if (command == "session.prepare") {
                    ready = false;
                } else if (command == "movie.initial" && request.value("fpsNum").toInt() == 0) {
                    reply["ok"] = false;
                    reply["error"] = "fixture rejected initial frame rate";
                } else if (command == "control.pause") {
                    ready = request.value("paused").toBool();
                } else if (command == "control.start") {
                    status = 2;
                    window = 42;
                    reply["result"] = QJsonObject{{"started", ready}};
                } else if (command == "control.runToFrame") {
                    if (!ready || request.value("frame").toInt() != frame + 1) {
                        reply["ok"] = false;
                        reply["error"] = "frame step must leave the game paused on the next frame";
                    } else {
                        ++frame;
                    }
                } else if (command == "control.stop") {
                    status = 3;
                } else if (command == "control.forceStop") {
                    status = 0;
                } else if (command == "state") {
                    reply["result"] = QJsonObject{{"status", status}, {"gameWindowId", window},
                                                  {"paused", ready}, {"frame", frame}};
                    if (status == 0)
                        window = 0;
                } else if (command == "session.shutdown") {
                    QCoreApplication::quit();
                }
                peer->write(QJsonDocument(reply).toJson(QJsonDocument::Compact) + '\n');
                peer->flush();
            }
        });
    });
    return QCoreApplication::exec();
}

static bool checkLaunchSettings(const QString &runtime, const QString &game)
{
    const auto directory = runtime + "/hypr/test";
    if (!QDir().mkpath(directory))
        return false;
    QLocalServer preview;
    if (!preview.listen(directory + "/.socket.sock"))
        return false;
    QObject::connect(&preview, &QLocalServer::newConnection, &preview, [&] {
        auto *peer = preview.nextPendingConnection();
        QObject::connect(peer, &QLocalSocket::readyRead, peer, [peer] {
            const bool version = peer->readAll() == "/tasui-preview version";
            peer->write(version ? "2" : "error");
            peer->disconnectFromServer();
        });
    });
    qputenv("HYPRLAND_INSTANCE_SIGNATURE", "test");
    qputenv("TASUI_BACKEND", QCoreApplication::applicationFilePath().toUtf8());
    Backend backend;
    backend.startSession({{"game", game}, {"fpsNum", 0}, {"movieEnabled", false}});
    if (!waitUntil([&] { return !backend.sessionStarting() && backend.error().contains("movie.initial"); }))
        return false;
    bool refreshed = false;
    QObject::connect(&backend, &Backend::stateChanged, &backend, [&] { refreshed = true; });
    if (!waitUntil([&] { return refreshed; }) || backend.state().value("status").toInt() != 0)
        return false;
    backend.startSession({{"game", game}, {"fpsNum", 60}, {"movieEnabled", false}});
    if (!waitUntil([&] { return !backend.sessionStarting() && backend.state().value("status").toInt() == 2; }))
        return false;

    backend.frameAdvance();
    if (!waitUntil([&] { return backend.state().value("paused").toBool()
                               && backend.state().value("frame").toInt() == 1; }))
        return false;
    backend.pause(false);
    if (!waitUntil([&] { return !backend.state().value("paused").toBool(); }))
        return false;
    backend.frameAdvance();
    if (!waitUntil([&] { return backend.state().value("paused").toBool()
                               && backend.state().value("frame").toInt() == 2; }))
        return false;

    backend.stopGame();
    backend.forceStopGame();
    if (!backend.gameStopping() || !waitUntil([&] { return backend.state().value("status").toInt() == 3; })
        || !backend.gameStopping() || backend.stopTimedOut())
        return false;
    if (!waitUntil([&] { return backend.stopTimedOut(); }, 7000))
        return false;
    if (backend.state().value("status").toInt() != 3)
        return false;
    backend.forceStopGame();
    if (!waitUntil([&] { return backend.state().value("status").toInt() == 0; })
        || backend.state().value("gameWindowId").toInt() != 42 || !backend.gameStopping())
        return false;
    return waitUntil([&] { return !backend.gameStopping() && backend.state().value("gameWindowId").toInt() == 0; });
}

int main(int argc, char *argv[])
{
    if (argc == 4 && QByteArray(argv[1]) == "--ipc") {
        QCoreApplication app(argc, argv);
        return launchPeer(QString::fromLocal8Bit(argv[2]));
    }
    QTemporaryDir temporary;
    if (!temporary.isValid())
        return 1;

    qputenv("XDG_CONFIG_HOME", (temporary.path() + QStringLiteral("/config")).toUtf8());
    const bool launchCheck = argc == 2 && QByteArray(argv[1]) == "--check-launch";
    const auto display = qEnvironmentVariable("WAYLAND_DISPLAY");
    if (launchCheck && !display.startsWith('/'))
        qputenv("WAYLAND_DISPLAY", (qEnvironmentVariable("XDG_RUNTIME_DIR") + '/' + display).toUtf8());
    qputenv("XDG_RUNTIME_DIR", temporary.path().toUtf8());
    QGuiApplication app(argc, argv);
    if (launchCheck) {
        if (checkLaunchSettings(temporary.path(), QCoreApplication::applicationFilePath()))
            return 0;
        std::fprintf(stderr, "required launch setting failure or corrected launch was not observed\n");
        return 1;
    }

    QStringList expectedGames;
    const QString gameDirectory = temporary.path() + QStringLiteral("/games");
    if (!QDir().mkpath(gameDirectory))
        return 1;

    {
        Backend backend;
        backend.stopGame();
        if (!backend.error().contains(QStringLiteral("not connected"))) {
            std::fprintf(stderr, "a disconnected Stop action did not report its failure\n");
            return 1;
        }
        for (int index = 0; index < 11; ++index) {
            const QString path = gameDirectory + QStringLiteral("/game-%1").arg(index);
            QFile game(path);
            if (!game.open(QIODevice::WriteOnly))
                return 1;
            game.close();
            backend.rememberPath(QStringLiteral("game"), path);
            expectedGames.prepend(path);
        }
        backend.rememberPath(QStringLiteral("game"), gameDirectory + QStringLiteral("/missing"));
        backend.rememberPath(QStringLiteral("movie"), QStringLiteral("/tmp/movies/session.ltm"));
    }

    {
        Backend backend;
        expectedGames = expectedGames.mid(0, 10);
        if (backend.recentGamePaths() != expectedGames) {
            std::fprintf(stderr, "game history did not persist in most-recent-first order\n");
            return 1;
        }
        if (backend.recentMoviePaths() != QStringList{QStringLiteral("/tmp/movies/session.ltm")}) {
            std::fprintf(stderr, "movie history did not persist\n");
            return 1;
        }
    }
    {
        const QString socketPath = temporary.path() + QStringLiteral("/settings-socket");
        QLocalServer::removeServer(socketPath);
        QLocalServer server;
        if (!server.listen(socketPath))
            return 1;

        QVariantList loggingCategories;
        for (int i = 0; i < 26; ++i)
            loggingCategories.append(i % 3);
        const QVariantMap runtimeSettings{
            {QStringLiteral("locale"), 3},
            {QStringLiteral("cpuCores"), 4},
            {QStringLiteral("preventSavefiles"), true},
            {QStringLiteral("virtualSteam"), false},
            {QStringLiteral("allowDownloads"), -1},
            {QStringLiteral("savestateSettings"), 9},
            {QStringLiteral("waitTimeout"), 2},
            {QStringLiteral("sleepHandling"), 1},
            {QStringLiteral("asyncEvents"), 17},
            {QStringLiteral("timeTracking"), QVariantList{100, -1, 100, -1, 100, -1, 100, -1, 100, -1}},
            {QStringLiteral("mouseSupport"), true},
            {QStringLiteral("warpMouse"), false},
            {QStringLiteral("preventMouseWarp"), true},
            {QStringLiteral("controllers"), 2},
            {QStringLiteral("audioFrequency"), 44100},
            {QStringLiteral("audioBitdepth"), 16},
            {QStringLiteral("audioChannels"), 2},
            {QStringLiteral("audioGain"), 0.75},
            {QStringLiteral("audioMute"), false},
            {QStringLiteral("audioDisabled"), false},
            {QStringLiteral("openalSoft"), true},
            {QStringLiteral("screenWidth"), 1280},
            {QStringLiteral("screenHeight"), 720},
            {QStringLiteral("osd"), true},
            {QStringLiteral("osdEncode"), false},
            {QStringLiteral("openglSoft"), false},
            {QStringLiteral("openglQuality"), 1},
            {QStringLiteral("uncontrolledTime"), false},
            {QStringLiteral("nativeEvents"), true},
            {QStringLiteral("mainFirstThread"), false},
            {QStringLiteral("nativeFileIO"), true},
            {QStringLiteral("nativeInternet"), true},
            {QStringLiteral("sigintUponLaunch"), false},
            {QStringLiteral("loggingStatus"), 1},
            {QStringLiteral("loggingLevel"), 4},
            {QStringLiteral("loggingMainThread"), true},
            {QStringLiteral("loggingTODO"), false},
            {QStringLiteral("loggingCategories"), loggingCategories},
            {QStringLiteral("straceEvents"), QStringLiteral("open,read")},
            {QStringLiteral("gameSpecificTiming"), 1},
            {QStringLiteral("gameSpecificSync"), 17},
        };

        QLocalSocket *peer = nullptr;
        QJsonObject savedSettings;
        bool setSeen = false;
        bool getSeen = false;
        bool stopSeen = false;
        int changeLogIndex = 1;
        bool changeLogGetSeen = false;
        bool changeLogGotoSeen = false;
        QJsonArray controllerStates;
        for (int i = 0; i < 4; ++i)
            controllerStates.append(QJsonObject{
                {QStringLiteral("axes"), QJsonArray{0, 0, 0, 0, 0, 0}},
                {QStringLiteral("buttons"), 0},
            });
        bool controllerSetSeen = false;
        int hktasPauseCount = 0;
        QObject::connect(&server, &QLocalServer::newConnection, &server, [&] {
            peer = server.nextPendingConnection();
            QObject::connect(peer, &QLocalSocket::readyRead, &server, [&] {
                while (peer && peer->canReadLine()) {
                    const QJsonObject request =
                        QJsonDocument::fromJson(peer->readLine().trimmed()).object();
                    const QString command = request.value(QStringLiteral("cmd")).toString();
                    const int id = request.value(QStringLiteral("id")).toInt();
                    QJsonObject response{{QStringLiteral("id"), id},
                                         {QStringLiteral("ok"), true}};
                    if (command == QStringLiteral("settings.runtime.set")) {
                        savedSettings = request.value(QStringLiteral("settings")).toObject();
                        setSeen = true;
                    } else if (command == QStringLiteral("control.pause")) {
                        if (request.value(QStringLiteral("paused")).toBool())
                            ++hktasPauseCount;
                    } else if (command == QStringLiteral("settings.runtime.get")) {
                        getSeen = true;
                        response.insert(QStringLiteral("result"), savedSettings);
                    } else if (command == QStringLiteral("controller.inputs.getAll")) {
                        response.insert(QStringLiteral("result"),
                                        QJsonObject{{QStringLiteral("controllers"), controllerStates}});
                    } else if (command == QStringLiteral("controller.inputs.set")) {
                        const int controller = request.value(QStringLiteral("controller")).toInt();
                        controllerStates.replace(controller, QJsonObject{
                            {QStringLiteral("axes"), request.value(QStringLiteral("axes")).toArray()},
                            {QStringLiteral("buttons"), request.value(QStringLiteral("buttons")).toInt()},
                        });
                        controllerSetSeen = true;
                    } else if (command == QStringLiteral("editor.changeLog.get")) {
                        changeLogGetSeen = true;
                        const auto action = [](const QString &source, QJsonArray args = {}) {
                            return QJsonObject{{QStringLiteral("source"), source}, {QStringLiteral("args"), args}};
                        };
                        response.insert(QStringLiteral("result"), QJsonObject{
                            {QStringLiteral("actions"), QJsonArray{
                                action(QStringLiteral("--- start ---")),
                                action(QStringLiteral("Edit frame %1"), {QStringLiteral("4")}),
                                action(QStringLiteral("Edit frames %1 - %2"), {QStringLiteral("4"), QStringLiteral("7")})}},
                            {QStringLiteral("index"), changeLogIndex},
                        });
                    } else if (command == QStringLiteral("editor.changeLog.goto")) {
                        changeLogGotoSeen = true;
                        changeLogIndex = request.value(QStringLiteral("index")).toInt();
                        response.insert(QStringLiteral("result"),
                                        QJsonObject{{QStringLiteral("index"), changeLogIndex}});
                    } else if (command == QStringLiteral("control.stop")) {
                        stopSeen = true;
                        response.insert(QStringLiteral("ok"), false);
                        response.insert(QStringLiteral("error"),
                                         QStringLiteral("fixture stop rejection"));
                    } else {
                        response.insert(QStringLiteral("result"), QJsonObject{});
                    }
                    peer->write(QJsonDocument(response).toJson(QJsonDocument::Compact) + '\n');
                    peer->flush();
                }
            });
        });

        Backend backend;
        backend.attachToBackend(socketPath);
        if (!waitUntil([&] { return backend.connected(); })) {
            std::fprintf(stderr, "backend did not connect to the settings fixture\n");
            return 1;
        }
        backend.saveRuntimeSettings(runtimeSettings);
        if (!waitUntil([&] {
                return setSeen && getSeen
                    && QJsonObject::fromVariantMap(backend.runtimeSettings())
                        == QJsonObject::fromVariantMap(runtimeSettings);
            })) {
            std::fprintf(stderr, "runtime settings did not read back after save\n");
            return 1;
        }
        backend.stopGame();
        if (!waitUntil([&] {
                return stopSeen && backend.error().contains(QStringLiteral("fixture stop rejection"));
            })) {
            std::fprintf(stderr, "connected Stop failure was not reported\n");
            return 1;
        }
        backend.loadChangeLog();
        if (!waitUntil([&] {
                return changeLogGetSeen && backend.changeLogEntries() == QVariantList{
                           QStringLiteral("--- start ---"), QStringLiteral("Edit frame 4"), QStringLiteral("Edit frames 4 - 7")}
                    && backend.changeLogIndex() == 1;
            })) {
            std::fprintf(stderr, "change log did not load from the backend\n");
            return 1;
        }
        backend.moveChangeLog(0);
        if (!waitUntil([&] { return changeLogGotoSeen && backend.changeLogIndex() == 0; })) {
            std::fprintf(stderr, "change log selection did not navigate history\n");
            return 1;
        }
        backend.loadControllerInputs();
        if (!waitUntil([&] { return backend.controllerInputs().size() == 4; })) {
            std::fprintf(stderr, "controller inputs did not load from the backend\n");
            return 1;
        }
        const QVariantList axes{32767, -32768, 120, -120, 300, -300};
        backend.setControllerInputs(2, {
            {QStringLiteral("axes"), axes},
            {QStringLiteral("buttons"), 16385},
        });
        if (!waitUntil([&] {
                if (!controllerSetSeen || backend.controllerInputs().size() != 4)
                    return false;
                const QVariantMap state = backend.controllerInputs().at(2).toMap();
                return state.value(QStringLiteral("axes")).toList() == axes
                    && state.value(QStringLiteral("buttons")).toInt() == 16385;
            })) {
            std::fprintf(stderr, "controller input edits did not round-trip\n");
            return 1;
        }
        backend.ingestHktasLine(QStringLiteral("[HKTAS:INIT] version=1.0.0 game=1.4.3.2 enabled=1 k=15 sentinel=Verify"));
        backend.ingestHktasLine(QStringLiteral("[HKTAS:FRAME] f=1895 h=43DF91AFF7F49984 sc=Tutorial_01 rc=257"));
        if (!backend.hktasStatus().value(QStringLiteral("active")).toBool()
            || backend.hktasStatus().value(QStringLiteral("scene")).toString() != QStringLiteral("Tutorial_01")
            || backend.hktasStatus().value(QStringLiteral("state")).toString() != QStringLiteral("ok")) {
            std::fprintf(stderr, "HKTAS status did not update on init/frame\n");
            return 1;
        }
        backend.ingestHktasLine(QStringLiteral("[HKTAS:DESYNC] f=1896 firstDiff=heroPos expected=1 actual=2"));
        backend.ingestHktasLine(QStringLiteral("[HKTAS:PAUSE] f=1896 reason=SENTINEL_DESYNC detail=heroPos"));
        if (!waitUntil([&] {
                return hktasPauseCount == 1
                    && backend.hktasStatus().value(QStringLiteral("state")).toString() == QStringLiteral("desync")
                    && backend.alertText().contains(QStringLiteral("heroPos"));
            })) {
            std::fprintf(stderr, "HKTAS desync alert or IPC pause did not fire\n");
            return 1;
        }
        backend.ingestHktasLine(QStringLiteral("[HKTAS:INIT] game=1.4.3.2 enabled=1 k=15 sentinel=Record"));
        backend.ingestHktasLine(QStringLiteral("[HKTAS:ERROR] BARRIER_OVERRUN scene=Fungus2_26 currentFrame=1968 k=15"));
        backend.ingestHktasLine(QStringLiteral("[HKTAS:PAUSE] f=1968 reason=BARRIER_OVERRUN detail=Fungus2_26"));
        const auto failure = backend.hktasStatus();
        backend.ingestHktasLine(QStringLiteral("[HKTAS:ERROR] BARRIER_OVERRUN_RECOVERED scene=Fungus2_26 actualElapsed=24 k=15"));
        if (!waitUntil([&] { return hktasPauseCount == 2; })
            || failure.value(QStringLiteral("state")) != QStringLiteral("overrun")
            || backend.hktasStatus() != failure
            || !backend.alertText().contains(QStringLiteral("Fungus2_26"))) {
            std::fprintf(stderr, "HKTAS loading failure was lost or did not pause the next game\n");
            return 1;
        }
    }


    return 0;
}
