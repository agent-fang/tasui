#include "libtas_locator.h"

#include <QFileInfo>
#include <QStandardPaths>

namespace TasUI::Adapters {
namespace {

QString prependPath(const QString &value, const QString &entry)
{
    if (entry.isEmpty())
        return value;
    if (value.isEmpty())
        return entry;
    return entry + QLatin1Char(':') + value;
}

QString resolveProgram(const LibTasLocatorOptions &options, QString *sourceOut)
{
    const QString envOverride = options.baseEnvironment.value(QStringLiteral("TASUI_BACKEND")).trimmed();
    if (!envOverride.isEmpty()) {
        if (sourceOut)
            *sourceOut = QStringLiteral("env");
        return envOverride;
    }

    const QString dataLocation = options.dataLocationOverride.isEmpty()
        ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        : options.dataLocationOverride;
    if (!dataLocation.isEmpty()) {
        const QString userLocal = dataLocation + QStringLiteral("/libtas/usr/bin/libTAS");
        if (QFileInfo::exists(userLocal)) {
            if (sourceOut)
                *sourceOut = QStringLiteral("user-local");
            return userLocal;
        }
    }

    if (!options.skipSystemFallback) {
        const QString systemOpt = QStringLiteral("/opt/libtas/usr/bin/libTAS");
        if (QFileInfo::exists(systemOpt)) {
            if (sourceOut)
                *sourceOut = QStringLiteral("system-opt");
            return systemOpt;
        }

        const QString fromPath = QStandardPaths::findExecutable(QStringLiteral("libTAS"));
        if (!fromPath.isEmpty()) {
            if (sourceOut)
                *sourceOut = QStringLiteral("path");
            return fromPath;
        }
    }

    if (sourceOut)
        sourceOut->clear();
    return {};
}

} // namespace

BackendLaunchSpec resolveLibTasLaunch(const LibTasLocatorOptions &options)
{
    BackendLaunchSpec spec;
    const QString program = resolveProgram(options, &spec.source);
    if (program.isEmpty()) {
        spec.error = Protocol::BackendError::fromCode(
            Protocol::BackendErrorCode::ProcessStartFailed,
            QStringLiteral("backend.locate"),
            QStringLiteral("No libTAS backend executable found."),
            false,
            QStringLiteral("Set TASUI_BACKEND to a compatible libTAS binary, or install one in ~/.local/share/libtas/usr/bin/libTAS, /opt/libtas/usr/bin/libTAS, or PATH."));
        return spec;
    }

    QProcessEnvironment env = options.baseEnvironment;
    env.insert(QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("xcb"));
    env.insert(QStringLiteral("SDL_VIDEODRIVER"), QStringLiteral("x11"));
    if (!options.hostPid.isEmpty())
        env.insert(QStringLiteral("TASUI_HOST_PID"), options.hostPid);

    const QString backendDir = QFileInfo(program).absolutePath();
    if (!env.contains(QStringLiteral("LIBTAS_SO_PATH"))) {
        const QString soPath = backendDir + QStringLiteral("/libtas.so");
        const QString buildTreeSo = backendDir + QStringLiteral("/../library/libtas.so");
        if (QFileInfo::exists(soPath))
            env.insert(QStringLiteral("LIBTAS_SO_PATH"), soPath);
        else if (QFileInfo::exists(buildTreeSo))
            env.insert(QStringLiteral("LIBTAS_SO_PATH"), QFileInfo(buildTreeSo).canonicalFilePath());
    }
    if (!env.contains(QStringLiteral("LIBTAS32_SO_PATH"))) {
        const QString soPath32 = backendDir + QStringLiteral("/libtas32.so");
        const QString buildTreeSo32 = backendDir + QStringLiteral("/../library/libtas32.so");
        if (QFileInfo::exists(soPath32))
            env.insert(QStringLiteral("LIBTAS32_SO_PATH"), soPath32);
        else if (QFileInfo::exists(buildTreeSo32))
            env.insert(QStringLiteral("LIBTAS32_SO_PATH"), QFileInfo(buildTreeSo32).canonicalFilePath());
    }

    const QString dataLocation = options.dataLocationOverride.isEmpty()
        ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        : options.dataLocationOverride;

    QStringList compatDirs = options.extraCompatDirs;
    const QString envCompat = env.value(QStringLiteral("TASUI_LIBTAS_COMPAT_DIRS")).trimmed();
    if (!envCompat.isEmpty())
        compatDirs.append(envCompat.split(QLatin1Char(':'), Qt::SkipEmptyParts));
    if (!options.skipSystemFallback) {
        compatDirs.append(QStringLiteral("/opt/libtas/compat/sdl2"));
        compatDirs.append(QStringLiteral("/opt/libtas/compat/lua54"));
    }
    if (!dataLocation.isEmpty())
        compatDirs.append(dataLocation + QStringLiteral("/libtas/compat"));

    for (const QString &dir : compatDirs) {
        if (QFileInfo::exists(dir)) {
            env.insert(QStringLiteral("LD_LIBRARY_PATH"),
                       prependPath(env.value(QStringLiteral("LD_LIBRARY_PATH")), dir));
        }
    }

    if (!options.skipSystemFallback) {
        const QString optShare = QStringLiteral("/opt/libtas/usr/share");
        if (QFileInfo::exists(optShare)) {
            env.insert(QStringLiteral("XDG_DATA_DIRS"),
                       prependPath(env.value(QStringLiteral("XDG_DATA_DIRS")), optShare));
        }
    }

    spec.ok = true;
    spec.program = program;
    spec.arguments = {QStringLiteral("--ipc"), options.socketPath};
    spec.environment = std::move(env);
    return spec;
}

} // namespace TasUI::Adapters
