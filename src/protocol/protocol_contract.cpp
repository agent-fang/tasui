#include "protocol_contract.h"

#include <QJsonArray>
#include <QRegularExpression>

#include <algorithm>

namespace TasUI::Protocol {
namespace {

const QStringList &allLegacyCapabilities()
{
    static const QStringList caps = {
        QStringLiteral("core.state"),
        QStringLiteral("core.control"),
        QStringLiteral("core.frameStep"),
        QStringLiteral("movie.lifecycle"),
        QStringLiteral("movie.settings"),
        QStringLiteral("movie.annotations"),
        QStringLiteral("encode.config"),
        QStringLiteral("executable.options"),
        QStringLiteral("settings.runtime"),
        QStringLiteral("settings.movie"),
        QStringLiteral("settings.paths"),
        QStringLiteral("inputs.editor"),
        QStringLiteral("inputs.mapping"),
        QStringLiteral("editor.changeLog"),
        QStringLiteral("editor.events"),
        QStringLiteral("markers"),
        QStringLiteral("controller.inputs"),
        QStringLiteral("tools.memory"),
        QStringLiteral("tools.lua"),
        QStringLiteral("tools.trace"),
        QStringLiteral("tools.gameInfo"),
    };
    return caps;
}

} // namespace

ProtocolVersion ProtocolVersion::parse(const QString &text)
{
    static const QRegularExpression pattern(QStringLiteral("^(\\d+)\\.(\\d+)(?:\\.\\d+)?$"));
    const auto match = pattern.match(text.trimmed());
    if (!match.hasMatch())
        return {};

    bool majorOk = false;
    bool minorOk = false;
    const int major = match.captured(1).toInt(&majorOk);
    const int minor = match.captured(2).toInt(&minorOk);
    if (!majorOk || !minorOk)
        return {};

    return ProtocolVersion{major, minor, true};
}

QString ProtocolVersion::toString() const
{
    if (!valid)
        return QStringLiteral("0.0");
    return QStringLiteral("%1.%2").arg(major).arg(minor);
}

bool ProtocolVersion::isCompatibleWith(int supportedMajor) const
{
    return valid && major == supportedMajor;
}

bool BackendCapabilities::supports(const QString &capability) const
{
    if (capability.isEmpty())
        return true;
    return capabilities.contains(capability);
}

QVariantMap BackendCapabilities::toVariantMap(const QString &source) const
{
    QStringList sortedCaps = capabilities.values();
    sortedCaps.sort();

    QVariantMap map;
    map.insert(QStringLiteral("backendName"), backendName);
    map.insert(QStringLiteral("backendVersion"), backendVersion);
    map.insert(QStringLiteral("protocolVersion"), protocolVersion.toString());
    map.insert(QStringLiteral("legacy"), isLegacyUnversioned);
    map.insert(QStringLiteral("capabilities"), sortedCaps);
    if (!source.isEmpty())
        map.insert(QStringLiteral("source"), source);
    return map;
}

QString sessionStatusName(SessionStatus status)
{
    switch (status) {
    case SessionStatus::Inactive: return QStringLiteral("inactive");
    case SessionStatus::Starting: return QStringLiteral("starting");
    case SessionStatus::Active: return QStringLiteral("active");
    case SessionStatus::Quitting: return QStringLiteral("quitting");
    case SessionStatus::Unknown: return QStringLiteral("unknown");
    }
    return QStringLiteral("unknown");
}

SessionStatus sessionStatusFromInt(int value)
{
    switch (value) {
    case 0: return SessionStatus::Inactive;
    case 1: return SessionStatus::Starting;
    case 2: return SessionStatus::Active;
    case 3: return SessionStatus::Quitting;
    default: return SessionStatus::Unknown;
    }
}

QString recordingModeName(RecordingMode mode)
{
    switch (mode) {
    case RecordingMode::None: return QStringLiteral("none");
    case RecordingMode::Recording: return QStringLiteral("recording");
    case RecordingMode::Playback: return QStringLiteral("playback");
    case RecordingMode::Unknown: return QStringLiteral("unknown");
    }
    return QStringLiteral("unknown");
}

RecordingMode recordingModeFromInt(int value)
{
    switch (value) {
    case 0: return RecordingMode::None;
    case 1: return RecordingMode::Recording;
    case 2: return RecordingMode::Playback;
    default: return RecordingMode::Unknown;
    }
}

BackendCapabilities defaultLegacyCapabilities()
{
    BackendCapabilities info;
    info.protocolVersion = ProtocolVersion{0, 0, true};
    info.backendName = QStringLiteral("libTAS");
    info.backendVersion = QStringLiteral("legacy-unversioned");
    info.isLegacyUnversioned = true;
    const auto &caps = allLegacyCapabilities();
    info.capabilities = QSet<QString>(caps.cbegin(), caps.cend());
    return info;
}

HandshakeOutcome parseHandshake(const QJsonObject &response)
{
    HandshakeOutcome outcome;
    if (!response.value(QStringLiteral("ok")).toBool()) {
        // Pre-handshake legacy backends reject `protocol.hello` as an unknown command.
        outcome.compatible = true;
        outcome.info = defaultLegacyCapabilities();
        return outcome;
    }

    const QJsonObject result = response.value(QStringLiteral("result")).toObject();
    if (!result.contains(QStringLiteral("protocolVersion"))) {
        // Tolerate unversioned stubs/backends that reply with an empty `{}` object.
        outcome.compatible = true;
        outcome.info = defaultLegacyCapabilities();
        return outcome;
    }

    const QString versionText = result.value(QStringLiteral("protocolVersion")).toString();
    const ProtocolVersion version = ProtocolVersion::parse(versionText);
    if (!version.valid) {
        outcome.compatible = false;
        outcome.error = BackendError::fromCode(
            BackendErrorCode::ProtocolIncompatible,
            QStringLiteral("protocol.hello"),
            QStringLiteral("Backend declared an invalid protocolVersion: %1").arg(versionText),
            false,
            QStringLiteral("Update TasUI or the libTAS backend so both speak protocol %1.x.")
                .arg(SupportedMajorVersion),
            {{QStringLiteral("declaredVersion"), versionText},
             {QStringLiteral("supportedMajor"), SupportedMajorVersion}});
        return outcome;
    }

    if (!version.isCompatibleWith(SupportedMajorVersion)) {
        outcome.compatible = false;
        outcome.error = BackendError::fromCode(
            BackendErrorCode::ProtocolIncompatible,
            QStringLiteral("protocol.hello"),
            QStringLiteral("Backend protocol %1 is incompatible with TasUI (supports %2.x).")
                .arg(version.toString())
                .arg(SupportedMajorVersion),
            false,
            QStringLiteral("Update TasUI or switch TASUI_BACKEND to a backend implementing protocol %1.x.")
                .arg(SupportedMajorVersion),
            {{QStringLiteral("declaredVersion"), version.toString()},
             {QStringLiteral("supportedMajor"), SupportedMajorVersion}});
        return outcome;
    }

    outcome.compatible = true;
    outcome.info.protocolVersion = version;
    outcome.info.backendName = result.value(QStringLiteral("backendName")).toString(QStringLiteral("libTAS"));
    outcome.info.backendVersion = result.value(QStringLiteral("backendVersion")).toString(QStringLiteral("unknown"));
    outcome.info.isLegacyUnversioned = false;

    if (result.value(QStringLiteral("capabilities")).isArray()) {
        const QJsonArray array = result.value(QStringLiteral("capabilities")).toArray();
        for (const QJsonValue &entry : array) {
            const QString cap = entry.toString().trimmed();
            if (!cap.isEmpty())
                outcome.info.capabilities.insert(cap);
        }
        outcome.info.capabilities.insert(QStringLiteral("protocol.handshake"));
    } else {
        const auto &caps = allLegacyCapabilities();
        outcome.info.capabilities = QSet<QString>(caps.cbegin(), caps.cend());
        outcome.info.capabilities.insert(QStringLiteral("protocol.handshake"));
    }

    return outcome;
}

QVariantMap normalizeState(const QJsonObject &rawState)
{
    QVariantMap state = rawState.toVariantMap();
    if (rawState.contains(QStringLiteral("status"))) {
        const SessionStatus status = sessionStatusFromInt(rawState.value(QStringLiteral("status")).toInt(-1));
        state.insert(QStringLiteral("statusName"), sessionStatusName(status));
    }
    if (rawState.contains(QStringLiteral("recording"))) {
        const RecordingMode mode = recordingModeFromInt(rawState.value(QStringLiteral("recording")).toInt(-1));
        state.insert(QStringLiteral("recordingName"), recordingModeName(mode));
    }
    return state;
}

BackendError parseResponseError(const QString &operation, const QJsonObject &response)
{
    if (response.value(QStringLiteral("ok")).toBool())
        return {};

    const QJsonValue rawError = response.value(QStringLiteral("error"));
    if (rawError.isObject()) {
        const QJsonObject obj = rawError.toObject();
        const QString codeText = obj.value(QStringLiteral("code")).toString();
        BackendErrorCode code = BackendErrorCode::RequestRejected;
        if (codeText == QStringLiteral("capability_unsupported"))
            code = BackendErrorCode::CapabilityUnsupported;
        else if (codeText == QStringLiteral("protocol_incompatible"))
            code = BackendErrorCode::ProtocolIncompatible;
        else if (codeText == QStringLiteral("invalid_input"))
            code = BackendErrorCode::InvalidInput;
        else if (codeText == QStringLiteral("timeout"))
            code = BackendErrorCode::Timeout;
        else if (codeText == QStringLiteral("not_connected"))
            code = BackendErrorCode::NotConnected;

        return BackendError::fromCode(
            code,
            operation,
            obj.value(QStringLiteral("message")).toString(QStringLiteral("Backend rejected %1").arg(operation)),
            obj.value(QStringLiteral("recoverable")).toBool(true),
            obj.value(QStringLiteral("nextAction")).toString(),
            obj.value(QStringLiteral("details")).toObject().toVariantMap());
    }

    const QString message = rawError.toString(QStringLiteral("Backend rejected %1").arg(operation));
    return BackendError::fromCode(BackendErrorCode::RequestRejected, operation, message, true);
}

QString capabilityForCommand(const QString &command)
{
    if (command == QStringLiteral("protocol.hello")
        || command == QStringLiteral("state")
        || command.startsWith(QStringLiteral("session."))) {
        return {};
    }
    if (command == QStringLiteral("control.runToFrame"))
        return QStringLiteral("core.frameStep");
    if (command.startsWith(QStringLiteral("control.")) || command.startsWith(QStringLiteral("input.")))
        return QStringLiteral("core.control");
    if (command.startsWith(QStringLiteral("movie.settings.")))
        return QStringLiteral("movie.settings");
    if (command.startsWith(QStringLiteral("movie.annotations.")))
        return QStringLiteral("movie.annotations");
    if (command.startsWith(QStringLiteral("movie.")))
        return QStringLiteral("movie.lifecycle");
    if (command.startsWith(QStringLiteral("encode.config.")))
        return QStringLiteral("encode.config");
    if (command.startsWith(QStringLiteral("executable.options.")))
        return QStringLiteral("executable.options");
    if (command.startsWith(QStringLiteral("settings.runtime.")))
        return QStringLiteral("settings.runtime");
    if (command.startsWith(QStringLiteral("settings.movie.")))
        return QStringLiteral("settings.movie");
    if (command.startsWith(QStringLiteral("settings.paths.")))
        return QStringLiteral("settings.paths");
    if (command.startsWith(QStringLiteral("inputs.mapping.")))
        return QStringLiteral("inputs.mapping");
    if (command.startsWith(QStringLiteral("inputs.")))
        return QStringLiteral("inputs.editor");
    if (command.startsWith(QStringLiteral("editor.changeLog.")))
        return QStringLiteral("editor.changeLog");
    if (command.startsWith(QStringLiteral("editor.events.")))
        return QStringLiteral("editor.events");
    if (command.startsWith(QStringLiteral("editor.")))
        return QStringLiteral("inputs.editor");
    if (command.startsWith(QStringLiteral("markers.")))
        return QStringLiteral("markers");
    if (command.startsWith(QStringLiteral("controller.inputs.")))
        return QStringLiteral("controller.inputs");
    if (command.startsWith(QStringLiteral("tools.ramSearch."))
        || command.startsWith(QStringLiteral("tools.ramWatch."))
        || command.startsWith(QStringLiteral("tools.ramWatchEdit."))
        || command.startsWith(QStringLiteral("tools.pointerScan."))
        || command.startsWith(QStringLiteral("tools.hex."))) {
        return QStringLiteral("tools.memory");
    }
    if (command.startsWith(QStringLiteral("tools.lua.")))
        return QStringLiteral("tools.lua");
    if (command.startsWith(QStringLiteral("tools.trace.")))
        return QStringLiteral("tools.trace");
    if (command == QStringLiteral("tools.gameInfo"))
        return QStringLiteral("tools.gameInfo");
    return {};
}

} // namespace TasUI::Protocol
