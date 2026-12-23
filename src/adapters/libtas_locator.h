#pragma once

#include "../protocol/backend_error.h"

#include <QProcessEnvironment>
#include <QString>
#include <QStringList>

namespace TasUI::Adapters {

struct BackendLaunchSpec {
    bool ok = false;
    QString program;
    QString source; // "env", "user-local", "system-opt", or "path"
    QStringList arguments;
    QProcessEnvironment environment;
    Protocol::BackendError error;
};

struct LibTasLocatorOptions {
    QString socketPath;
    QString gamePath;
    QString hostPid;
    QProcessEnvironment baseEnvironment;
    QString dataLocationOverride;
    QStringList extraCompatDirs;
    bool skipSystemFallback = false;
};

// Resolves the libTAS backend binary and builds its launch environment without
// hardcoding installation paths inside the UI/session facade.
//
// Resolution order:
//   1. TASUI_BACKEND environment variable
//   2. <GenericDataLocation>/libtas/usr/bin/libTAS
//   3. /opt/libtas/usr/bin/libTAS
//   4. libTAS found in PATH
BackendLaunchSpec resolveLibTasLaunch(const LibTasLocatorOptions &options);

} // namespace TasUI::Adapters
