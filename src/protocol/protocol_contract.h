#pragma once

#include "backend_error.h"

#include <QJsonObject>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantMap>

namespace TasUI::Protocol {

inline constexpr int SupportedMajorVersion = 1;
inline constexpr int SupportedMinorVersion = 0;

enum class SessionStatus {
    Unknown = -1,
    Inactive = 0,
    Starting = 1,
    Active = 2,
    Quitting = 3,
};

enum class RecordingMode {
    Unknown = -1,
    None = 0,
    Recording = 1,
    Playback = 2,
};

struct ProtocolVersion {
    int major = 0;
    int minor = 0;
    bool valid = false;

    static ProtocolVersion parse(const QString &text);
    QString toString() const;
    bool isCompatibleWith(int supportedMajor) const;
};

struct BackendCapabilities {
    ProtocolVersion protocolVersion;
    QString backendName;
    QString backendVersion;
    bool isLegacyUnversioned = true;
    QSet<QString> capabilities;

    bool supports(const QString &capability) const;
    QVariantMap toVariantMap(const QString &source = {}) const;
};

struct HandshakeOutcome {
    bool compatible = false;
    BackendCapabilities info;
    BackendError error;
};

QString sessionStatusName(SessionStatus status);
SessionStatus sessionStatusFromInt(int value);
QString recordingModeName(RecordingMode mode);
RecordingMode recordingModeFromInt(int value);

// Returns the full capability set expected from the legacy v0 typed-ui-ipc backend.
BackendCapabilities defaultLegacyCapabilities();

// Parses a response to `protocol.hello`.
// - If the backend rejects `protocol.hello` as unknown or omits `protocolVersion`,
//   it falls back to the unversioned legacy v0 profile.
// - If the backend declares an explicit `protocolVersion` with an incompatible major
//   version or invalid syntax, returns compatible=false with ProtocolIncompatible.
HandshakeOutcome parseHandshake(const QJsonObject &response);

// Normalizes backend state JSON into canonical fields while preserving unknown future fields.
QVariantMap normalizeState(const QJsonObject &rawState);

// Extracts a typed error from a backend reply envelope.
// Accepts both legacy string errors and structured `{code, message, recoverable, details}`.
BackendError parseResponseError(const QString &operation, const QJsonObject &response);

// Maps an IPC command name to its owning capability string (empty for core commands).
QString capabilityForCommand(const QString &command);

} // namespace TasUI::Protocol
