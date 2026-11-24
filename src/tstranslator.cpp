#include "tstranslator.h"

#include <QFile>
#include <QXmlStreamReader>

TsTranslator::TsTranslator(QObject *parent)
    : QTranslator(parent)
{}

bool TsTranslator::loadCatalog(const QString &resourcePath, QString *error)
{
    QFile file(resourcePath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        if (error)
            *error = file.errorString();
        return false;
    }

    QXmlStreamReader xml(&file);
    QHash<QString, QString> translations;
    bool inMessage = false;
    bool unfinished = false;
    QString source;
    QString translation;

    while (!xml.atEnd()) {
        xml.readNext();
        if (xml.isStartElement()) {
            if (xml.name() == QStringLiteral("message")) {
                inMessage = true;
                unfinished = false;
                source.clear();
                translation.clear();
            } else if (inMessage && xml.name() == QStringLiteral("translation")) {
                unfinished = xml.attributes().value(QStringLiteral("type"))
                                 == QStringLiteral("unfinished");
                translation = xml.readElementText(QXmlStreamReader::IncludeChildElements);
            } else if (inMessage && xml.name() == QStringLiteral("source")) {
                source = xml.readElementText(QXmlStreamReader::IncludeChildElements);
            }
        } else if (xml.isEndElement() && xml.name() == QStringLiteral("message")) {
            inMessage = false;
            if (!unfinished && !source.isEmpty() && !translation.isEmpty())
                translations.insert(source, translation);
        }
    }

    if (xml.hasError()) {
        if (error) {
            *error = QStringLiteral("TS parse error at line %1: %2")
                         .arg(xml.lineNumber()).arg(xml.errorString());
        }
        return false;
    }
    if (translations.isEmpty()) {
        if (error)
            *error = QStringLiteral("TS catalog contains no completed translations");
        return false;
    }

    m_translations = std::move(translations);
    return true;
}

QString TsTranslator::translate(const char *context, const char *sourceText,
                                const char *disambiguation, int n) const
{
    Q_UNUSED(context)
    Q_UNUSED(disambiguation)
    Q_UNUSED(n)
    return m_translations.value(QString::fromUtf8(sourceText));
}

bool TsTranslator::isEmpty() const
{
    return m_translations.isEmpty();
}
