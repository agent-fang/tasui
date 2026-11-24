#include "../src/backend.h"

#include <QCoreApplication>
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

static bool waitUntil(const std::function<bool()> &predicate)
{
    QElapsedTimer timer;
    timer.start();
    while (timer.elapsed() < 5000) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
        if (predicate())
            return true;
        QThread::msleep(1);
    }
    return predicate();
}

#include <cstdio>

int main(int argc, char *argv[])
{
    QTemporaryDir temporary;
    if (!temporary.isValid())
        return 1;

    qputenv("XDG_CONFIG_HOME", (temporary.path() + QStringLiteral("/config")).toUtf8());
    QCoreApplication app(argc, argv);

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
                        response.insert(QStringLiteral("result"), QJsonObject{
                            {QStringLiteral("actions"),
                             QJsonArray{QStringLiteral("--- start ---"), QStringLiteral("edit A"),
                                        QStringLiteral("edit B")}},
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
                return changeLogGetSeen && backend.changeLogEntries().size() == 3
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
    }


    return 0;
}
