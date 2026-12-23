#include "hktas_observer.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QHash>

namespace TasUI::Adapters {
namespace {

QHash<QString, QString> parseKv(const QString &line)
{
    QHash<QString, QString> kv;
    const QStringList parts = line.trimmed().split(QLatin1Char(' '), Qt::SkipEmptyParts);
    for (qsizetype i = 1; i < parts.size(); ++i) {
        const qsizetype eq = parts.at(i).indexOf(QLatin1Char('='));
        if (eq > 0)
            kv.insert(parts.at(i).left(eq), parts.at(i).mid(eq + 1));
    }
    return kv;
}

} // namespace

HktasObserver::HktasObserver(QObject *parent)
    : QObject(parent)
{
}

QStringList HktasObserver::prepareLaunch(const QString &gamePath,
                                         QProcessEnvironment &env,
                                         QStringList &arguments)
{
    QStringList warnings;
    const auto gameDir = QFileInfo(gamePath).absoluteDir();
    if (!QFileInfo::exists(gameDir.filePath(QStringLiteral("hollow_knight_Data/Managed/HKTASv1.dll"))))
        return warnings;

    if (!env.contains(QStringLiteral("LP_NUM_THREADS")))
        env.insert(QStringLiteral("LP_NUM_THREADS"), QStringLiteral("1"));
    if (!env.contains(QStringLiteral("HKTAS_OUTPUT")))
        env.insert(QStringLiteral("HKTAS_OUTPUT"), QStringLiteral("stderr"));

    const QFileInfo renderer(gameDir, QStringLiteral("hktas-tasinfo.lua"));
    if (renderer.isFile() && renderer.isReadable()) {
        arguments << QStringLiteral("--lua") << renderer.filePath();
    } else {
        warnings.append(QCoreApplication::translate("Backend", "TasInfo HUD script is missing or unreadable: %1")
                            .arg(renderer.filePath()));
    }
    return warnings;
}

void HktasObserver::reset()
{
    m_pauseRequested = false;
    if (m_status.isEmpty())
        return;
    m_status.clear();
    emit statusChanged();
}

void HktasObserver::acknowledgeResume()
{
    m_pauseRequested = false;
}

bool HktasObserver::ingestLine(const QString &line)
{
    if (!line.startsWith(QStringLiteral("[HKTAS:")))
        return false;

    const QHash<QString, QString> kv = parseKv(line);
    if (line.startsWith(QStringLiteral("[HKTAS:INIT]"))) {
        m_pauseRequested = false;
        m_status.insert(QStringLiteral("active"), true);
        m_status.insert(QStringLiteral("state"), QStringLiteral("ok"));
        m_status.insert(QStringLiteral("barrierK"), kv.value(QStringLiteral("k")).toInt());
        m_status.insert(QStringLiteral("sentinel"), kv.value(QStringLiteral("sentinel")));
        m_status.insert(QStringLiteral("errorCount"), 0);
        m_status.insert(QStringLiteral("desyncCount"), 0);
        m_status.insert(QStringLiteral("summaryText"),
                        QCoreApplication::translate("Backend", "HKTAS active (K=%1)")
                            .arg(kv.value(QStringLiteral("k"), QStringLiteral("15"))));
        m_emitTimer.restart();
        emit statusChanged();
        return true;
    }

    if (line.startsWith(QStringLiteral("[HKTAS:SCENE]"))) {
        const QString ev = kv.value(QStringLiteral("event"));
        if (ev == QStringLiteral("ACTIVATED")) {
            m_status.insert(QStringLiteral("active"), true);
            m_status.insert(QStringLiteral("lastScene"), kv.value(QStringLiteral("scene")));
            m_status.insert(QStringLiteral("lastFetchFrames"), kv.value(QStringLiteral("fetchFrames")).toInt());
            m_status.insert(QStringLiteral("lastActivateFrames"), kv.value(QStringLiteral("activateFrames")).toInt());
            emit statusChanged();
        }
        return true;
    }

    if (line.startsWith(QStringLiteral("[HKTAS:ERROR]"))) {
        // Late scene activation does not restore the Unity clock after a timeout.
        if (line.startsWith(QStringLiteral("[HKTAS:ERROR] BARRIER_OVERRUN_RECOVERED ")))
            return true;

        const bool overrun = line.startsWith(QStringLiteral("[HKTAS:ERROR] BARRIER_OVERRUN "));
        m_status.insert(QStringLiteral("active"), true);
        m_status.insert(QStringLiteral("state"), overrun ? QStringLiteral("overrun") : QStringLiteral("error"));
        const int errs = m_status.value(QStringLiteral("errorCount")).toInt() + 1;
        m_status.insert(QStringLiteral("errorCount"), errs);
        if (overrun) {
            const QString scene = kv.value(QStringLiteral("scene"), QStringLiteral("-"));
            const QString frame = kv.value(QStringLiteral("currentFrame"), QStringLiteral("-"));
            m_status.insert(QStringLiteral("summaryText"),
                            QCoreApplication::translate("Backend", "HKTAS load timeout: %1 (F%2)").arg(scene, frame));
            emit alertRaised(
                QCoreApplication::translate("Backend",
                    "HKTAS scene load did not become ready within the barrier wait. Check disk and thread load, or raise LoadWaitTimeoutMs, then reload a state from before the transition if needed. %1")
                    .arg(line));
        } else {
            m_status.insert(QStringLiteral("summaryText"), QCoreApplication::translate("Backend", "HKTAS error"));
            emit alertRaised(line);
        }
        emit statusChanged();
        return true;
    }

    if (line.startsWith(QStringLiteral("[HKTAS:DESYNC]"))) {
        m_status.insert(QStringLiteral("active"), true);
        m_status.insert(QStringLiteral("state"), QStringLiteral("desync"));
        const int desyncs = m_status.value(QStringLiteral("desyncCount")).toInt() + 1;
        m_status.insert(QStringLiteral("desyncCount"), desyncs);
        const QString frame = kv.value(QStringLiteral("f"), QStringLiteral("-"));
        const QString diff = kv.value(QStringLiteral("firstDiff"), QStringLiteral("hash"));
        const QString exp = kv.value(QStringLiteral("expected"), QStringLiteral("-"));
        const QString act = kv.value(QStringLiteral("actual"), QStringLiteral("-"));
        m_status.insert(QStringLiteral("firstDiff"), diff);
        m_status.insert(QStringLiteral("summaryText"),
                        QCoreApplication::translate("Backend", "HKTAS desync: F%1 (%2)").arg(frame, diff));
        emit statusChanged();
        emit alertRaised(
            QCoreApplication::translate("Backend", "HKTAS desync at frame %1 (%2): expected %3, actual %4")
                .arg(frame, diff, exp, act));
        return true;
    }

    if (line.startsWith(QStringLiteral("[HKTAS:PAUSE]"))) {
        if (!m_pauseRequested) {
            m_pauseRequested = true;
            emit pauseRequested();
        }
        return true;
    }

    if (line.startsWith(QStringLiteral("[HKTAS:FRAME]"))) {
        const QString prevScene = m_status.value(QStringLiteral("scene")).toString();
        const QString scene = kv.value(QStringLiteral("sc"), QStringLiteral("-"));
        const QString frame = kv.value(QStringLiteral("f"), QStringLiteral("0"));
        const QString hash = kv.value(QStringLiteral("h"));
        const QString state = m_status.value(QStringLiteral("state"), QStringLiteral("ok")).toString();

        m_status.insert(QStringLiteral("active"), true);
        m_status.insert(QStringLiteral("frame"), frame.toInt());
        m_status.insert(QStringLiteral("scene"), scene);
        m_status.insert(QStringLiteral("hash"), hash);
        m_status.insert(QStringLiteral("rngCalls"), kv.value(QStringLiteral("rc")).toLongLong());
        if (state == QStringLiteral("ok")) {
            m_status.insert(QStringLiteral("summaryText"),
                            QCoreApplication::translate("Backend", "HKTAS: %1 | F%2 | #%3")
                                .arg(scene, frame, hash.left(8)));
        }
        if (prevScene != scene || !m_emitTimer.isValid() || m_emitTimer.elapsed() >= 50) {
            m_emitTimer.restart();
            emit statusChanged();
        }
    }
    return true;
}

} // namespace TasUI::Adapters
