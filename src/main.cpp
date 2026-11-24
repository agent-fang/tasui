#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QVariantMap>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QScreen>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QFile>

#include "backend.h"
#include "inputmodel.h"
#include "theme.h"
#include "tstranslator.h"

static QJsonObject describeItem(QQuickItem *item, QQuickItem *root)
{
    const QPointF pos = item->mapToItem(root, QPointF(0, 0));
    QJsonObject entry;
    entry["class"] = QString::fromLatin1(item->metaObject()->className());
    entry["x"] = pos.x();
    entry["y"] = pos.y();
    entry["w"] = item->width();
    entry["h"] = item->height();
    entry["visible"] = item->isVisible();
    entry["opacity"] = item->opacity();
    if (!item->objectName().isEmpty())
        entry["objectName"] = item->objectName();

    const QVariant radius = item->property("radius");
    if (radius.isValid())
        entry["radius"] = radius.toReal();

    const QVariant border = item->property("border");
    if (border.isValid()) {
        if (QObject *pen = border.value<QObject *>()) {
            entry["borderWidth"] = pen->property("width").toReal();
            entry["borderColor"] = pen->property("color").value<QColor>().name(QColor::HexArgb);
        }
    }

    const QVariant text = item->property("text");
    if (text.isValid())
        entry["text"] = text.toString();
    const QVariant color = item->property("color");
    if (color.isValid() && color.canConvert<QColor>())
        entry["color"] = color.value<QColor>().name(QColor::HexArgb);
    return entry;
}

static void dumpItem(QQuickItem *item, QQuickItem *root, QJsonArray &out,
                     bool inVerticalScroll = false)
{
    if (!item->isVisible() || item->width() <= 0 || item->height() <= 0)
        return;
    auto entry = describeItem(item, root);
    if (inVerticalScroll)
        entry["inVerticalScroll"] = true;
    out.append(entry);
    const bool scrolling = inVerticalScroll
        || (item->inherits("QQuickFlickable") && item->clip()
            && item->property("contentHeight").toReal() > item->height());
    for (QQuickItem *child : item->childItems())
        dumpItem(child, root, out, scrolling);
}

static void dumpGeometry(QQuickWindow *window, const QString &path)
{
    QJsonArray items;
    dumpItem(window->contentItem(), window->contentItem(), items);
    QJsonObject root;
    root["width"] = window->width();
    root["height"] = window->height();
    root["items"] = items;

    QFile file(path);
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        file.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
}

int main(int argc, char *argv[])
{
    if (qEnvironmentVariableIsEmpty("QT_QPA_PLATFORM")
        && (!qEnvironmentVariableIsEmpty("WAYLAND_DISPLAY")
            || !qEnvironmentVariableIsEmpty("WAYLAND_SOCKET"))) {
        qputenv("QT_QPA_PLATFORM", "wayland");
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName("tasui");
    app.setDesktopFileName("tasui");
    QQuickWindow::setDefaultAlphaBuffer(true);

    Theme theme;
    Backend backend;

    TsTranslator translator;
    QString translationError;
    if (!translator.loadCatalog(QStringLiteral(":/translations/tasui_zh_CN.ts"), &translationError)) {
        qCritical().noquote() << "Cannot load zh_CN translations:" << translationError;
        return 1;
    }
    app.installTranslator(&translator);
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);

    QRect availableGeometry(0, 0, 1600, 1000);
    if (QScreen *screen = app.primaryScreen())
        availableGeometry = screen->availableGeometry();
    const QSize availableSize = availableGeometry.size();
    const int minimumWindowWidth = qMin(480, availableSize.width());
    const int minimumWindowHeight = qMin(420, availableSize.height());
    const int startupWidth = qEnvironmentVariableIsSet("TASUI_WIDTH")
        ? qEnvironmentVariableIntValue("TASUI_WIDTH")
        : qMax(minimumWindowWidth, qMin(1600, availableSize.width() * 9 / 10));
    const int startupHeight = qEnvironmentVariableIsSet("TASUI_HEIGHT")
        ? qEnvironmentVariableIntValue("TASUI_HEIGHT")
        : qMax(minimumWindowHeight, qMin(1000, availableSize.height() * 9 / 10));
    engine.rootContext()->setContextProperty("minimumWindowWidth", minimumWindowWidth);
    engine.rootContext()->setContextProperty("minimumWindowHeight", minimumWindowHeight);
    engine.rootContext()->setContextProperty("startupWidth", startupWidth);
    engine.rootContext()->setContextProperty("startupHeight", startupHeight);

    const QStringList args = app.arguments();
    if (args.size() > 1)
        backend.setInitialGame(args.at(1));
    if (args.size() > 2)
        backend.setInitialMovie(args.at(2));

    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;

    const QString attach = qEnvironmentVariable("TASUI_ATTACH");
    const QString autostart = qEnvironmentVariable("TASUI_START_GAME");
    if (!attach.isEmpty()) {
        backend.attachToBackend(attach);
    } else if (!autostart.isEmpty()) {
        backend.startSession(QVariantMap{
            {QStringLiteral("game"), autostart},
            {QStringLiteral("movie"), qEnvironmentVariable("TASUI_START_MOVIE")},
        });
    }

    const QString geometry = qEnvironmentVariable("TASUI_GEOMETRY");
    if (!geometry.isEmpty()) {
        QTimer::singleShot(1200, &app, [&engine, geometry] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first()))
                dumpGeometry(window, geometry);
            QCoreApplication::quit();
        });
    }

    const QString grab = qEnvironmentVariable("TASUI_GRAB");
    if (!grab.isEmpty()) {
        QTimer::singleShot(2500, &app, [&engine, grab] {
            auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
            if (window)
                window->grabWindow().save(grab);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
