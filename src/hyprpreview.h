#ifndef TASUI_HYPRPREVIEW_H
#define TASUI_HYPRPREVIEW_H

#include <QElapsedTimer>
#include <QLocalSocket>
#include <QRect>
#include <QTimer>

#include <functional>

class HyprPreview final : public QObject
{
    Q_OBJECT

public:
    explicit HyprPreview(const QString &socketPath);
    ~HyprPreview() override;

    void checkAvailable(std::function<void(bool)> done);
    void cancelCheck();
    void setWindowId(quint32 xid);
    void setRect(const QRect &rect, bool controlsActive);
    bool paired() const;
    QString error() const { return m_error; }

signals:
    void changed();

private:
    enum class Command { None, Version, Place, Clear };

    void schedule();
    void flush();
    void send(Command command, QByteArray request);
    void finish(const QByteArray &reply);
    static QString unavailable();

    const QString m_socketPath;
    const QByteArray m_hostPid;
    QLocalSocket m_socket;
    QTimer m_sendTimer;
    QTimer m_replyTimer;
    QElapsedTimer m_pendingSince;
    std::function<void(bool)> m_check;
    QByteArray m_request;
    QByteArray m_reply;
    QString m_error;
    QRect m_rect;
    QRect m_sentRect;
    QRect m_appliedRect;
    quint32 m_xid = 0;
    quint32 m_claimedXid = 0;
    quint64 m_targetGeneration = 0;
    quint64 m_sentGeneration = 0;
    Command m_command = Command::None;
    bool m_compatible = false;
    bool m_placementFailed = false;
    bool m_clearFailed = false;
    bool m_controlsActive = false;
    bool m_sentControlsActive = false;
    bool m_appliedControlsActive = false;
};

#endif
