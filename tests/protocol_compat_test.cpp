#include "../src/adapters/clipboard_archive.h"
#include "../src/adapters/hktas_observer.h"
#include "../src/adapters/libtas_locator.h"
#include "../src/backend.h"
#include "../src/protocol/backend_error.h"
#include "../src/protocol/protocol_contract.h"

#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlEngine>
#include <QTemporaryDir>
#include <QThread>

#include <cstdio>
#include <functional>

using namespace TasUI::Protocol;
using namespace TasUI::Adapters;

namespace {

bool waitUntil(const std::function<bool()> &predicate, int timeoutMs = 4000)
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

int fail(const char *message)
{
    std::fprintf(stderr, "FAIL: %s\n", message);
    return 1;
}

int testProtocolVersion()
{
    const auto v10 = ProtocolVersion::parse(QStringLiteral("1.0"));
    if (!v10.valid || v10.major != 1 || v10.minor != 0 || !v10.isCompatibleWith(1) || v10.isCompatibleWith(2))
        return fail("ProtocolVersion 1.0 parse/compatibility");

    const auto v123 = ProtocolVersion::parse(QStringLiteral("1.2.3"));
    if (!v123.valid || v123.major != 1 || v123.minor != 2 || !v123.isCompatibleWith(1))
        return fail("ProtocolVersion 1.2.3 parse/compatibility");

    if (ProtocolVersion::parse(QStringLiteral("not-a-version")).valid)
        return fail("invalid ProtocolVersion unexpectedly parsed");

    return 0;
}

int testHandshakeAndErrors()
{
    const auto legacyErr = parseHandshake({{QStringLiteral("ok"), false},
                                           {QStringLiteral("error"), QStringLiteral("unknown command: protocol.hello")}});
    if (!legacyErr.compatible || !legacyErr.info.isLegacyUnversioned || legacyErr.info.protocolVersion.major != 0)
        return fail("legacy unknown-command handshake fallback");

    const auto legacyEmpty = parseHandshake({{QStringLiteral("ok"), true}, {QStringLiteral("result"), QJsonObject{}}});
    if (!legacyEmpty.compatible || !legacyEmpty.info.isLegacyUnversioned)
        return fail("legacy empty-result handshake fallback");

    const auto v12 = parseHandshake({
        {QStringLiteral("ok"), true},
        {QStringLiteral("result"), QJsonObject{
            {QStringLiteral("protocolVersion"), QStringLiteral("1.2")},
            {QStringLiteral("backendName"), QStringLiteral("libTAS-next")},
            {QStringLiteral("backendVersion"), QStringLiteral("1.5.0")},
            {QStringLiteral("capabilities"), QJsonArray{QStringLiteral("core.state"), QStringLiteral("core.control")}},
        }},
    });
    if (!v12.compatible || v12.info.isLegacyUnversioned
        || v12.info.protocolVersion.toString() != QStringLiteral("1.2")
        || v12.info.backendName != QStringLiteral("libTAS-next")
        || !v12.info.supports(QStringLiteral("core.control"))
        || v12.info.supports(QStringLiteral("tools.lua"))) {
        return fail("versioned 1.2 handshake negotiation");
    }

    const auto v2 = parseHandshake({
        {QStringLiteral("ok"), true},
        {QStringLiteral("result"), QJsonObject{
            {QStringLiteral("protocolVersion"), QStringLiteral("2.0")},
        }},
    });
    if (v2.compatible || v2.error.code != BackendErrorCode::ProtocolIncompatible)
        return fail("incompatible major version must fail with ProtocolIncompatible");

    const auto malformed = parseHandshake({
        {QStringLiteral("ok"), true},
        {QStringLiteral("result"), QJsonObject{
            {QStringLiteral("protocolVersion"), QStringLiteral("abc")},
        }},
    });
    if (malformed.compatible || malformed.error.code != BackendErrorCode::ProtocolIncompatible)
        return fail("malformed protocolVersion must fail with ProtocolIncompatible");

    const auto state = normalizeState({
        {QStringLiteral("status"), 2},
        {QStringLiteral("recording"), 1},
        {QStringLiteral("futureExtensionField"), QStringLiteral("keep-me")},
    });
    if (state.value(QStringLiteral("statusName")).toString() != QStringLiteral("active")
        || state.value(QStringLiteral("recordingName")).toString() != QStringLiteral("recording")
        || state.value(QStringLiteral("futureExtensionField")).toString() != QStringLiteral("keep-me")) {
        return fail("normalizeState canonical enums or future-field passthrough");
    }

    const auto unknownState = normalizeState({{QStringLiteral("status"), 99}, {QStringLiteral("recording"), 7}});
    if (unknownState.value(QStringLiteral("statusName")).toString() != QStringLiteral("unknown")
        || unknownState.value(QStringLiteral("recordingName")).toString() != QStringLiteral("unknown")) {
        return fail("normalizeState unknown enum mapping");
    }

    const auto structuredErr = parseResponseError(QStringLiteral("tools.lua.run"), {
        {QStringLiteral("ok"), false},
        {QStringLiteral("error"), QJsonObject{
            {QStringLiteral("code"), QStringLiteral("capability_unsupported")},
            {QStringLiteral("message"), QStringLiteral("lua disabled")},
            {QStringLiteral("recoverable"), true},
        }},
    });
    if (structuredErr.code != BackendErrorCode::CapabilityUnsupported
        || structuredErr.operation != QStringLiteral("tools.lua.run")
        || structuredErr.message != QStringLiteral("lua disabled")) {
        return fail("structured error parsing");
    }

    if (capabilityForCommand(QStringLiteral("tools.ramSearch.reset")) != QStringLiteral("tools.memory")
        || capabilityForCommand(QStringLiteral("control.runToFrame")) != QStringLiteral("core.frameStep")
        || !capabilityForCommand(QStringLiteral("protocol.hello")).isEmpty()) {
        return fail("capabilityForCommand mapping");
    }

    return 0;
}

int testLocator(const QString &tmp)
{
    const QString binDir = tmp + QStringLiteral("/custom/bin");
    const QString compatDir = tmp + QStringLiteral("/compat");
    const QString localBinDir = tmp + QStringLiteral("/data/libtas/usr/bin");
    if (!QDir().mkpath(binDir) || !QDir().mkpath(compatDir) || !QDir().mkpath(localBinDir))
        return fail("creating locator test dirs");

    const QString customExe = binDir + QStringLiteral("/libTAS");
    const QString customSo = binDir + QStringLiteral("/libtas.so");
    const QString localExe = localBinDir + QStringLiteral("/libTAS");
    for (const QString &path : {customExe, customSo, localExe}) {
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly))
            return fail("creating locator stub files");
        f.close();
    }

    // Missing backend
    {
        LibTasLocatorOptions opts;
        opts.socketPath = tmp + QStringLiteral("/a.sock");
        opts.dataLocationOverride = tmp + QStringLiteral("/empty-data");
        opts.skipSystemFallback = true;
        const auto spec = resolveLibTasLaunch(opts);
        if (spec.ok || spec.error.code != BackendErrorCode::ProcessStartFailed || spec.error.nextAction.isEmpty())
            return fail("locator missing binary must return structured ProcessStartFailed");
    }

    // User-local resolution
    {
        LibTasLocatorOptions opts;
        opts.socketPath = tmp + QStringLiteral("/b.sock");
        opts.dataLocationOverride = tmp + QStringLiteral("/data");
        opts.skipSystemFallback = true;
        const auto spec = resolveLibTasLaunch(opts);
        if (!spec.ok || spec.source != QStringLiteral("user-local") || spec.program != localExe)
            return fail("locator user-local resolution");
    }

    // Env override beats user-local and sets LIBTAS_SO_PATH + compat dirs
    {
        QProcessEnvironment env;
        env.insert(QStringLiteral("TASUI_BACKEND"), customExe);
        env.insert(QStringLiteral("TASUI_LIBTAS_COMPAT_DIRS"), compatDir);
        LibTasLocatorOptions opts;
        opts.socketPath = tmp + QStringLiteral("/c.sock");
        opts.hostPid = QStringLiteral("12345");
        opts.baseEnvironment = env;
        opts.dataLocationOverride = tmp + QStringLiteral("/data");
        opts.skipSystemFallback = true;
        const auto spec = resolveLibTasLaunch(opts);
        if (!spec.ok || spec.source != QStringLiteral("env")
            || spec.program != customExe
            || spec.environment.value(QStringLiteral("LIBTAS_SO_PATH")) != customSo
            || !spec.environment.value(QStringLiteral("LD_LIBRARY_PATH")).contains(compatDir)
            || spec.environment.value(QStringLiteral("TASUI_HOST_PID")) != QStringLiteral("12345")) {
            return fail("locator env override and compat dir assembly");
        }
    }

    // Build-tree fallback resolves ../library/libtas.so when adjacent libtas.so is absent
    {
        const QString progDir = tmp + QStringLiteral("/tree/build/src/program");
        const QString libDir = tmp + QStringLiteral("/tree/build/src/library");
        if (!QDir().mkpath(progDir) || !QDir().mkpath(libDir))
            return fail("creating build-tree locator dirs");
        const QString treeExe = progDir + QStringLiteral("/libTAS");
        const QString treeSo = libDir + QStringLiteral("/libtas.so");
        for (const QString &path : {treeExe, treeSo}) {
            QFile f(path);
            if (!f.open(QIODevice::WriteOnly))
                return fail("creating build-tree locator stubs");
            f.close();
        }
        QProcessEnvironment env;
        env.insert(QStringLiteral("TASUI_BACKEND"), treeExe);
        LibTasLocatorOptions opts;
        opts.socketPath = tmp + QStringLiteral("/tree.sock");
        opts.baseEnvironment = env;
        opts.skipSystemFallback = true;
        const auto spec = resolveLibTasLaunch(opts);
        if (!spec.ok || spec.environment.value(QStringLiteral("LIBTAS_SO_PATH")) != QFileInfo(treeSo).canonicalFilePath())
            return fail("locator build-tree ../library/libtas.so fallback");
    }

    return 0;
}

int testClipboardArchive()
{
    ClipboardArchive archive;
    QString error;
    if (archive.save(QStringLiteral("  "), QStringLiteral("frames"), &error) || error.isEmpty())
        return fail("clipboard archive must reject blank name");
    error.clear();
    if (archive.save(QStringLiteral("clip-a"), QString(), &error) || error.isEmpty())
        return fail("clipboard archive must reject empty text");
    error.clear();
    if (!archive.save(QStringLiteral("clip-a"), QStringLiteral("frame0"), &error))
        return fail("clipboard archive save");
    if (!archive.save(QStringLiteral("clip-a"), QStringLiteral("frame1"), &error))
        return fail("clipboard archive overwrite");
    QString text;
    if (!archive.textFor(QStringLiteral("clip-a"), &text, &error) || text != QStringLiteral("frame1"))
        return fail("clipboard archive textFor after overwrite");
    if (!archive.remove(QStringLiteral("clip-a"), &error))
        return fail("clipboard archive remove");
    if (archive.textFor(QStringLiteral("clip-a"), &text, &error) || error.isEmpty())
        return fail("clipboard archive must report missing clip");
    return 0;
}

int testHktasObserver(const QString &tmp)
{
    const QString gameDir = tmp + QStringLiteral("/hk");
    if (!QDir().mkpath(gameDir + QStringLiteral("/hollow_knight_Data/Managed")))
        return fail("creating HKTAS fixture dir");

    const QString gameExe = gameDir + QStringLiteral("/hollow_knight.x86_64");
    QFile dll(gameDir + QStringLiteral("/hollow_knight_Data/Managed/HKTASv1.dll"));
    if (!dll.open(QIODevice::WriteOnly))
        return fail("creating HKTAS stub dll");
    dll.close();

    // Missing lua HUD produces warning without throwing
    {
        QProcessEnvironment env;
        QStringList args;
        const QStringList warnings = HktasObserver::prepareLaunch(gameExe, env, args);
        if (warnings.isEmpty() || env.value(QStringLiteral("LP_NUM_THREADS")) != QStringLiteral("1")
            || env.value(QStringLiteral("HKTAS_OUTPUT")) != QStringLiteral("stderr")
            || args.contains(QStringLiteral("--lua"))) {
            return fail("HKTAS prepareLaunch missing lua warning/env");
        }
    }

    // With lua HUD present, passes --lua
    QFile lua(gameDir + QStringLiteral("/hktas-tasinfo.lua"));
    if (!lua.open(QIODevice::WriteOnly))
        return fail("creating HKTAS stub lua");
    lua.close();
    {
        QProcessEnvironment env;
        QStringList args;
        const QStringList warnings = HktasObserver::prepareLaunch(gameExe, env, args);
        if (!warnings.isEmpty() || !args.contains(QStringLiteral("--lua")))
            return fail("HKTAS prepareLaunch with lua script");
    }

    HktasObserver obs;
    int pauseCount = 0;
    QStringList alerts;
    QObject::connect(&obs, &HktasObserver::pauseRequested, &obs, [&] { ++pauseCount; });
    QObject::connect(&obs, &HktasObserver::alertRaised, &obs, [&](const QString &t) { alerts.append(t); });

    obs.ingestLine(QStringLiteral("[HKTAS:INIT] k=15 sentinel=Verify"));
    obs.ingestLine(QStringLiteral("[HKTAS:PAUSE] f=10"));
    obs.ingestLine(QStringLiteral("[HKTAS:PAUSE] f=11"));
    if (pauseCount != 1)
        return fail("HKTAS pause deduplication");
    obs.acknowledgeResume();
    obs.ingestLine(QStringLiteral("[HKTAS:PAUSE] f=12"));
    if (pauseCount != 2)
        return fail("HKTAS pause re-arm after resume");

    obs.ingestLine(QStringLiteral("[HKTAS:ERROR] BARRIER_OVERRUN scene=Town currentFrame=42 k=15"));
    const auto overrunStatus = obs.status();
    obs.ingestLine(QStringLiteral("[HKTAS:ERROR] BARRIER_OVERRUN_RECOVERED scene=Town actualElapsed=20 k=15"));
    if (obs.status() != overrunStatus || overrunStatus.value(QStringLiteral("state")) != QStringLiteral("overrun")
        || alerts.isEmpty()) {
        return fail("HKTAS overrun persistence and recovered suppression");
    }

    obs.reset();
    if (!obs.status().isEmpty())
        return fail("HKTAS reset");

    return 0;
}

int testLiveHandshakes(const QString &tmp)
{
    QQmlEngine engine;

    // 1. Versioned v1.2 backend without tools.lua capability
    {
        const QString sock = tmp + QStringLiteral("/v12.sock");
        QLocalServer::removeServer(sock);
        QLocalServer server;
        if (!server.listen(sock))
            return fail("listen v12 server");
        bool sawLuaCommand = false;
        QObject::connect(&server, &QLocalServer::newConnection, &server, [&] {
            auto *peer = server.nextPendingConnection();
            QObject::connect(peer, &QLocalSocket::readyRead, peer, [peer, &sawLuaCommand] {
                while (peer->canReadLine()) {
                    const auto req = QJsonDocument::fromJson(peer->readLine()).object();
                    const auto cmd = req.value(QStringLiteral("cmd")).toString();
                    QJsonObject reply{{QStringLiteral("id"), req.value(QStringLiteral("id"))},
                                      {QStringLiteral("ok"), true}};
                    if (cmd == QStringLiteral("protocol.hello")) {
                        reply.insert(QStringLiteral("result"), QJsonObject{
                            {QStringLiteral("protocolVersion"), QStringLiteral("1.2")},
                            {QStringLiteral("backendName"), QStringLiteral("mock-libtas")},
                            {QStringLiteral("backendVersion"), QStringLiteral("2.0.0-alpha")},
                            {QStringLiteral("capabilities"), QJsonArray{
                                QStringLiteral("core.state"), QStringLiteral("core.control")}},
                        });
                    } else if (cmd == QStringLiteral("state")) {
                        reply.insert(QStringLiteral("result"), QJsonObject{
                            {QStringLiteral("status"), 2},
                            {QStringLiteral("recording"), 2},
                        });
                    } else if (cmd.startsWith(QStringLiteral("tools.lua."))) {
                        sawLuaCommand = true;
                    }
                    peer->write(QJsonDocument(reply).toJson(QJsonDocument::Compact) + '\n');
                    peer->flush();
                }
            });
        });

        Backend backend;
        backend.setScriptEngine(&engine);
        backend.attachToBackend(sock);
        if (!waitUntil([&] {
                return !backend.backendInfo().value(QStringLiteral("legacy"), true).toBool()
                    && backend.backendInfo().value(QStringLiteral("protocolVersion")).toString() == QStringLiteral("1.2")
                    && backend.state().value(QStringLiteral("statusName")).toString() == QStringLiteral("active");
            })) {
            return fail("v1.2 handshake and normalized state");
        }
        if (!backend.hasCapability(QStringLiteral("core.control"))
            || backend.hasCapability(QStringLiteral("tools.lua"))) {
            return fail("v1.2 capability flags");
        }

        // Verify capability-gated command fails client-side without hitting the wire.
        QJSValue holder = engine.newObject();
        engine.globalObject().setProperty(QStringLiteral("__capResult"), holder);
        QJSValue cb = engine.evaluate(QStringLiteral("(function(res, err) { __capResult.err = err; })"));
        backend.invokeTool(QStringLiteral("lua"), QStringLiteral("run"), {}, cb);
        const QString capError = holder.property(QStringLiteral("err")).toString();
        if (sawLuaCommand || !capError.contains(QStringLiteral("tools.lua")))
            return fail("missing capability must fail client-side before sending command");
    }

    // 2. Incompatible v2.0 backend preserves ProtocolIncompatible across disconnect
    {
        const QString sock = tmp + QStringLiteral("/v20.sock");
        QLocalServer::removeServer(sock);
        QLocalServer server;
        if (!server.listen(sock))
            return fail("listen v20 server");
        QObject::connect(&server, &QLocalServer::newConnection, &server, [&] {
            auto *peer = server.nextPendingConnection();
            QObject::connect(peer, &QLocalSocket::readyRead, peer, [peer] {
                while (peer->canReadLine()) {
                    const auto req = QJsonDocument::fromJson(peer->readLine()).object();
                    QJsonObject reply{
                        {QStringLiteral("id"), req.value(QStringLiteral("id"))},
                        {QStringLiteral("ok"), true},
                        {QStringLiteral("result"), QJsonObject{
                            {QStringLiteral("protocolVersion"), QStringLiteral("2.0")},
                        }},
                    };
                    peer->write(QJsonDocument(reply).toJson(QJsonDocument::Compact) + '\n');
                    peer->flush();
                }
            });
        });

        Backend backend;
        backend.attachToBackend(sock);
        if (!waitUntil([&] {
                return !backend.connected()
                    && backend.lastError().value(QStringLiteral("code")).toString()
                        == QStringLiteral("protocol_incompatible");
            })) {
            return fail("v2.0 incompatible backend must disconnect and preserve protocol_incompatible error");
        }
        if (backend.hasCapability(QStringLiteral("core.control")))
            return fail("rejected backend must not advertise capabilities");
    }

    // 3. Legacy v0 backend that rejects protocol.hello
    {
        const QString sock = tmp + QStringLiteral("/v0.sock");
        QLocalServer::removeServer(sock);
        QLocalServer server;
        if (!server.listen(sock))
            return fail("listen v0 server");
        QObject::connect(&server, &QLocalServer::newConnection, &server, [&] {
            auto *peer = server.nextPendingConnection();
            QObject::connect(peer, &QLocalSocket::readyRead, peer, [peer] {
                while (peer->canReadLine()) {
                    const auto req = QJsonDocument::fromJson(peer->readLine()).object();
                    const auto cmd = req.value(QStringLiteral("cmd")).toString();
                    QJsonObject reply{{QStringLiteral("id"), req.value(QStringLiteral("id"))}};
                    if (cmd == QStringLiteral("protocol.hello")) {
                        reply.insert(QStringLiteral("ok"), false);
                        reply.insert(QStringLiteral("error"), QStringLiteral("unknown command: protocol.hello"));
                    } else if (cmd == QStringLiteral("state")) {
                        reply.insert(QStringLiteral("ok"), true);
                        reply.insert(QStringLiteral("result"), QJsonObject{{QStringLiteral("status"), 0}});
                    } else {
                        reply.insert(QStringLiteral("ok"), true);
                        reply.insert(QStringLiteral("result"), QJsonObject{});
                    }
                    peer->write(QJsonDocument(reply).toJson(QJsonDocument::Compact) + '\n');
                    peer->flush();
                }
            });
        });

        Backend backend;
        backend.attachToBackend(sock);
        if (!waitUntil([&] {
                return backend.backendInfo().value(QStringLiteral("legacy")).toBool()
                    && backend.hasCapability(QStringLiteral("tools.lua"))
                    && backend.state().value(QStringLiteral("statusName")).toString() == QStringLiteral("inactive");
            })) {
            return fail("legacy v0 backend fallback");
        }
    }

    return 0;
}

} // namespace

int main(int argc, char *argv[])
{
    QTemporaryDir temporary;
    if (!temporary.isValid())
        return 1;
    qputenv("XDG_CONFIG_HOME", (temporary.path() + QStringLiteral("/config")).toUtf8());
    qputenv("XDG_RUNTIME_DIR", temporary.path().toUtf8());

    QGuiApplication app(argc, argv);

    if (int rc = testProtocolVersion(); rc != 0)
        return rc;
    if (int rc = testHandshakeAndErrors(); rc != 0)
        return rc;
    if (int rc = testLocator(temporary.path()); rc != 0)
        return rc;
    if (int rc = testClipboardArchive(); rc != 0)
        return rc;
    if (int rc = testHktasObserver(temporary.path()); rc != 0)
        return rc;
    if (int rc = testLiveHandshakes(temporary.path()); rc != 0)
        return rc;

    std::printf("protocol_compat_test: PASS\n");
    return 0;
}
