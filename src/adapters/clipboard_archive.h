#pragma once

#include <QString>
#include <QVariantList>

namespace TasUI::Adapters {

// Persistent archive of copied input-editor frame snippets stored via QSettings.
class ClipboardArchive
{
public:
    ClipboardArchive();

    QVariantList clips() const { return m_clips; }
    void reload();

    bool save(const QString &name, const QString &text, QString *errorOut = nullptr);
    bool remove(const QString &name, QString *errorOut = nullptr);
    bool textFor(const QString &name, QString *textOut, QString *errorOut = nullptr) const;

private:
    qsizetype indexOf(const QString &name) const;
    bool persist(QVariantList clips, QString *errorOut);

    QVariantList m_clips;
};

} // namespace TasUI::Adapters
