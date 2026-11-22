#include "theme.h"

#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>

#include <cmath>

Theme::Theme(QObject *parent)
    : QObject(parent)
{
    reload();

    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] {
        watchTheme();
        reload();
    });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
        watchTheme();
        reload();
    });
    watchTheme();
}

void Theme::watchTheme()
{
    const QString state = QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation);
    const QString dir = state + QStringLiteral("/omarchy/current/theme");
    const QString colors = dir + QStringLiteral("/colors.toml");

    if (!m_watcher.directories().contains(dir) && QDir(dir).exists())
        m_watcher.addPath(dir);
    if (!m_watcher.files().contains(colors) && QFile::exists(colors))
        m_watcher.addPath(colors);
}

void Theme::reload()
{
    const QString state = QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation);
    const QString colors = state + QStringLiteral("/omarchy/current/theme/colors.toml");

    QFile file(colors);
    if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QString text = QString::fromUtf8(file.readAll());
        const auto readColor = [&text](const QString &key, QString &target) {
            const QRegularExpression re(
                QStringLiteral(R"RX(^\s*%1\s*=\s*"([^"]+)")RX").arg(key),
                QRegularExpression::MultilineOption);
            const QRegularExpressionMatch match = re.match(text);
            if (match.hasMatch())
                target = match.captured(1);
        };
        readColor(QStringLiteral("accent"), m_accent);
        readColor(QStringLiteral("background"), m_background);
        readColor(QStringLiteral("foreground"), m_foreground);
        readColor(QStringLiteral("muted"), m_muted);
        readColor(QStringLiteral("selection"), m_selection);
        readColor(QStringLiteral("lighter_background"), m_surface);
        readColor(QStringLiteral("muted"), m_border);
    }

    QProcess hyprctl;
    hyprctl.start(QStringLiteral("hyprctl"),
                  {QStringLiteral("getoption"), QStringLiteral("decoration:rounding"), QStringLiteral("-j")});
    if (hyprctl.waitForFinished(500)) {
        const QJsonObject option = QJsonDocument::fromJson(hyprctl.readAllStandardOutput()).object();
        if (option.contains(QStringLiteral("int")))
            m_radius = std::max(0, option.value(QStringLiteral("int")).toInt());
    }

    emit changed();
}
