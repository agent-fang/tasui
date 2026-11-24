#ifndef TASUI_TSTRANSLATOR_H
#define TASUI_TSTRANSLATOR_H

#include <QHash>
#include <QTranslator>

class TsTranslator final : public QTranslator
{
public:
    explicit TsTranslator(QObject *parent = nullptr);

    bool loadCatalog(const QString &resourcePath, QString *error = nullptr);
    QString translate(const char *context, const char *sourceText,
                      const char *disambiguation = nullptr, int n = -1) const override;
    bool isEmpty() const override;

private:
    QHash<QString, QString> m_translations;
};

#endif
