#include "clipboard_archive.h"

#include <QCoreApplication>
#include <QSettings>
#include <QVariantMap>

#include <utility>

namespace TasUI::Adapters {
namespace {

constexpr auto kInputClipsKey = "inputEditor/clipboardArchives";

} // namespace

ClipboardArchive::ClipboardArchive()
{
    reload();
}

void ClipboardArchive::reload()
{
    const QSettings settings(QStringLiteral("tasui"), QStringLiteral("tasui"));
    m_clips = settings.value(QLatin1String(kInputClipsKey)).toList();
}

qsizetype ClipboardArchive::indexOf(const QString &name) const
{
    for (qsizetype i = 0; i < m_clips.size(); ++i) {
        if (m_clips.at(i).toMap().value(QStringLiteral("name")).toString() == name)
            return i;
    }
    return -1;
}

bool ClipboardArchive::persist(QVariantList clips, QString *errorOut)
{
    QSettings settings(QStringLiteral("tasui"), QStringLiteral("tasui"));
    settings.setAtomicSyncRequired(true);
    settings.setValue(QLatin1String(kInputClipsKey), clips);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        if (errorOut) {
            *errorOut = QCoreApplication::translate("Backend", "Could not save the input clipboard archive to %1.")
                            .arg(settings.fileName());
        }
        return false;
    }
    m_clips = std::move(clips);
    return true;
}

bool ClipboardArchive::save(const QString &name, const QString &text, QString *errorOut)
{
    const QString clipName = name.trimmed();
    if (clipName.isEmpty()) {
        if (errorOut)
            *errorOut = QCoreApplication::translate("Backend", "Enter a name for the saved input.");
        return false;
    }
    if (text.isEmpty()) {
        if (errorOut)
            *errorOut = QCoreApplication::translate("Backend", "The system clipboard has no text to save.");
        return false;
    }

    QVariantList clips = m_clips;
    const qsizetype index = indexOf(clipName);
    QVariantMap entry{{QStringLiteral("name"), clipName}, {QStringLiteral("text"), text}};
    if (index < 0)
        clips.append(std::move(entry));
    else
        clips[index] = std::move(entry);
    return persist(std::move(clips), errorOut);
}

bool ClipboardArchive::remove(const QString &name, QString *errorOut)
{
    const qsizetype index = indexOf(name.trimmed());
    if (index < 0) {
        if (errorOut) {
            *errorOut = QCoreApplication::translate("Backend", "Saved input “%1” was not found.").arg(name);
        }
        return false;
    }
    QVariantList clips = m_clips;
    clips.removeAt(index);
    return persist(std::move(clips), errorOut);
}

bool ClipboardArchive::textFor(const QString &name, QString *textOut, QString *errorOut) const
{
    const qsizetype index = indexOf(name.trimmed());
    if (index < 0) {
        if (errorOut) {
            *errorOut = QCoreApplication::translate("Backend", "Saved input “%1” was not found.").arg(name);
        }
        return false;
    }
    if (textOut)
        *textOut = m_clips.at(index).toMap().value(QStringLiteral("text")).toString();
    return true;
}

} // namespace TasUI::Adapters
