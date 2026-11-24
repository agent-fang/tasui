#include "hyprpreview.h"

#include <QCoreApplication>

#include <utility>

namespace {
constexpr int replyTimeoutMs = 1000;
constexpr int pendingRetryMs = 150;
constexpr int pendingTimeoutMs = 10000;
constexpr qsizetype maxReplyBytes = 4096;
}

HyprPreview::HyprPreview(const QString &socketPath)
    : m_socketPath(socketPath)
    , m_hostPid(QByteArray::number(QCoreApplication::applicationPid()))
{
    m_sendTimer.setSingleShot(true);
    m_replyTimer.setSingleShot(true);
    m_socket.setReadBufferSize(maxReplyBytes);
    connect(&m_sendTimer, &QTimer::timeout, this, &HyprPreview::flush);
    connect(&m_replyTimer, &QTimer::timeout, this, [this] { finish({}); });
    connect(&m_socket, &QLocalSocket::connected, this, [this] {
        m_socket.write(m_request);
        m_socket.flush();
    });
    connect(&m_socket, &QLocalSocket::readyRead, this, [this] {
        m_reply += m_socket.readAll();
        if (m_reply.size() > maxReplyBytes)
            finish({});
    });
    connect(&m_socket, &QLocalSocket::disconnected, this, [this] {
        finish(m_reply.trimmed());
    });
    connect(&m_socket, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError error) {
        if (error != QLocalSocket::PeerClosedError)
            finish({});
    });
}

HyprPreview::~HyprPreview()
{
    disconnect(&m_socket, nullptr, this, nullptr);
}

QString HyprPreview::unavailable()
{
    return QCoreApplication::translate("tasui",
        "Game preview is unavailable. Load a compatible TasUI preview plugin in Hyprland, then try again.");
}

void HyprPreview::checkAvailable(std::function<void(bool)> done)
{
    m_check = std::move(done);
    m_placementFailed = false;
    m_clearFailed = false;
    m_error.clear();
    emit changed();
    m_sendTimer.start(0);
}

void HyprPreview::cancelCheck()
{
    m_check = {};
}

void HyprPreview::setWindowId(quint32 xid)
{
    if (m_xid == xid)
        return;
    m_xid = xid;
    ++m_targetGeneration;
    m_pendingSince.invalidate();
    m_placementFailed = false;
    m_clearFailed = false;
    if (xid)
        m_error.clear();
    emit changed();
    m_sendTimer.start(0);
}

void HyprPreview::setRect(const QRect &rect, bool controlsActive)
{
    if (m_rect == rect && m_controlsActive == controlsActive)
        return;
    const bool usableChanged = m_rect.isEmpty() != rect.isEmpty();
    m_rect = rect;
    m_controlsActive = controlsActive;
    if (usableChanged) {
        ++m_targetGeneration;
        m_pendingSince.invalidate();
        m_clearFailed = false;
        if (m_xid && !m_rect.isEmpty()) {
            m_placementFailed = false;
            m_error.clear();
        }
        emit changed();
        m_sendTimer.start(0);
    } else if (m_xid) {
        schedule();
    }
}

bool HyprPreview::paired() const
{
    return m_xid && m_xid == m_claimedXid && !m_rect.isEmpty() && !m_appliedRect.isEmpty()
        && !m_placementFailed && m_command != Command::Clear;
}

void HyprPreview::schedule()
{
    if (m_command == Command::None && !m_sendTimer.isActive())
        m_sendTimer.start(0);
}

void HyprPreview::flush()
{
    if (m_command != Command::None)
        return;
    const bool hasTarget = m_xid && !m_rect.isEmpty() && !m_placementFailed;
    // Keep release and placement ordered even if the session changes with a request in flight.
    if (m_claimedXid && (!hasTarget || m_xid != m_claimedXid)) {
        if (!m_clearFailed)
            send(Command::Clear, "/tasui-preview clear " + m_hostPid);
    } else if (m_check || (hasTarget && !m_compatible)) {
        send(Command::Version, "/tasui-preview version");
    } else if (hasTarget && (m_rect != m_appliedRect || m_controlsActive != m_appliedControlsActive)) {
        m_claimedXid = m_xid;
        m_sentRect = m_rect;
        m_sentControlsActive = m_controlsActive;
        send(Command::Place, "/tasui-preview " + m_hostPid + ' ' + QByteArray::number(m_xid)
             + ' ' + QByteArray::number(m_rect.x()) + ' ' + QByteArray::number(m_rect.y())
             + ' ' + QByteArray::number(m_rect.width()) + ' ' + QByteArray::number(m_rect.height())
             + (m_sentControlsActive ? " 1" : " 0"));
    }
}

void HyprPreview::send(Command command, QByteArray request)
{
    m_command = command;
    m_sentGeneration = m_targetGeneration;
    m_request = std::move(request);
    m_reply.clear();
    if (m_socketPath.isEmpty()) {
        finish({});
        return;
    }
    m_replyTimer.start(replyTimeoutMs);
    m_socket.connectToServer(m_socketPath);
}

void HyprPreview::finish(const QByteArray &reply)
{
    const bool wasPaired = paired();
    const Command command = std::exchange(m_command, Command::None);
    if (command == Command::None)
        return;
    m_replyTimer.stop();
    if (m_socket.state() != QLocalSocket::UnconnectedState)
        m_socket.abort();

    const QString oldError = m_error;
    std::function<void(bool)> checked;
    bool available = false;
    if (command == Command::Version) {
        checked = std::exchange(m_check, {});
        m_compatible = available = reply == "2";
        if (!available && (checked || (m_xid && m_sentGeneration == m_targetGeneration))) {
            m_placementFailed = true;
            m_error = m_socketPath.isEmpty()
                ? QCoreApplication::translate("tasui", "Game preview requires a Wayland session running Hyprland.")
                : unavailable();
        }
    } else if (command == Command::Clear) {
        m_appliedRect = {};
        if (reply == "ok") {
            m_claimedXid = 0;
        } else {
            m_clearFailed = true;
            m_placementFailed = true;
            checked = std::exchange(m_check, {});
            m_error = QCoreApplication::translate("tasui",
                "Could not release the game window. Check that the TasUI preview plugin is loaded in Hyprland.");
        }
    } else if (reply == "ok") {
        m_appliedRect = m_sentRect;
        m_appliedControlsActive = m_sentControlsActive;
        m_pendingSince.invalidate();
    } else if (m_sentGeneration == m_targetGeneration) {
        if (reply == "pending") {
            m_appliedRect = {};
            if (!m_pendingSince.isValid())
                m_pendingSince.start();
            if (!m_pendingSince.hasExpired(pendingTimeoutMs)) {
                m_sendTimer.start(pendingRetryMs);
            } else {
                m_placementFailed = true;
                m_error = QCoreApplication::translate("tasui",
                    "The game window did not become ready for preview. Stop the game and try again.");
            }
        } else {
            m_placementFailed = true;
            m_error = reply.startsWith("error: ")
                ? QCoreApplication::translate("tasui", "Could not place the game window: %1")
                      .arg(QString::fromUtf8(reply.mid(7)))
                : unavailable();
        }
    }

    if (wasPaired != paired() || oldError != m_error)
        emit changed();
    schedule();
    if (checked)
        checked(available);
}
