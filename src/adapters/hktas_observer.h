#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QProcessEnvironment>
#include <QString>
#include <QStringList>
#include <QVariantMap>

namespace TasUI::Adapters {

// Optional game-specific integration for Hollow Knight HKTASv1.
// Kept outside Backend and Protocol so core libTAS control remains game-agnostic.
class HktasObserver final : public QObject
{
    Q_OBJECT

public:
    explicit HktasObserver(QObject *parent = nullptr);

    QVariantMap status() const { return m_status; }

    // Configures HKTAS-specific env vars and optional Lua HUD script if present.
    // Returns warnings that the caller may surface in the UI.
    static QStringList prepareLaunch(const QString &gamePath,
                                     QProcessEnvironment &env,
                                     QStringList &arguments);

    void reset();
    void acknowledgeResume();
    // Returns true if the line was recognized as an HKTAS protocol line.
    bool ingestLine(const QString &line);

signals:
    void statusChanged();
    void alertRaised(const QString &text);
    void pauseRequested();

private:
    QVariantMap m_status;
    QElapsedTimer m_emitTimer;
    bool m_pauseRequested = false;
};

} // namespace TasUI::Adapters
