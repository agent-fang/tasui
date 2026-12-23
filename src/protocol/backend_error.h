#pragma once

#include <QString>
#include <QVariantMap>

namespace TasUI::Protocol {

enum class BackendErrorCode {
    None = 0,
    NotConnected,
    SocketError,
    ProcessStartFailed,
    ProcessCrashed,
    ProcessExited,
    ProtocolIncompatible,
    CapabilityUnsupported,
    InvalidResponse,
    RequestRejected,
    Timeout,
    LocalIoError,
    InvalidInput,
    Unknown,
};

struct BackendError {
    BackendErrorCode code = BackendErrorCode::None;
    QString operation;
    QString message;
    QString nextAction;
    QVariantMap details;
    bool recoverable = true;

    bool isError() const { return code != BackendErrorCode::None; }

    static QString codeName(BackendErrorCode errorCode)
    {
        switch (errorCode) {
        case BackendErrorCode::None: return QStringLiteral("none");
        case BackendErrorCode::NotConnected: return QStringLiteral("not_connected");
        case BackendErrorCode::SocketError: return QStringLiteral("socket_error");
        case BackendErrorCode::ProcessStartFailed: return QStringLiteral("process_start_failed");
        case BackendErrorCode::ProcessCrashed: return QStringLiteral("process_crashed");
        case BackendErrorCode::ProcessExited: return QStringLiteral("process_exited");
        case BackendErrorCode::ProtocolIncompatible: return QStringLiteral("protocol_incompatible");
        case BackendErrorCode::CapabilityUnsupported: return QStringLiteral("capability_unsupported");
        case BackendErrorCode::InvalidResponse: return QStringLiteral("invalid_response");
        case BackendErrorCode::RequestRejected: return QStringLiteral("request_rejected");
        case BackendErrorCode::Timeout: return QStringLiteral("timeout");
        case BackendErrorCode::LocalIoError: return QStringLiteral("local_io_error");
        case BackendErrorCode::InvalidInput: return QStringLiteral("invalid_input");
        case BackendErrorCode::Unknown: return QStringLiteral("unknown");
        }
        return QStringLiteral("unknown");
    }

    QVariantMap toVariantMap() const
    {
        if (!isError())
            return {};
        QVariantMap map;
        map.insert(QStringLiteral("code"), codeName(code));
        map.insert(QStringLiteral("operation"), operation);
        map.insert(QStringLiteral("message"), message);
        map.insert(QStringLiteral("nextAction"), nextAction);
        map.insert(QStringLiteral("recoverable"), recoverable);
        if (!details.isEmpty())
            map.insert(QStringLiteral("details"), details);
        return map;
    }

    static BackendError fromCode(BackendErrorCode errorCode,
                                 const QString &operation,
                                 const QString &message,
                                 bool recoverable = true,
                                 const QString &nextAction = {},
                                 const QVariantMap &details = {})
    {
        return BackendError{errorCode, operation, message, nextAction, details, recoverable};
    }
};

} // namespace TasUI::Protocol
