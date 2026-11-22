#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QVariantMap>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QFile>

#include "backend.h"
#include "inputmodel.h"
#include "theme.h"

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

    const QVariant color = item->property("color");
    if (color.isValid() && color.canConvert<QColor>())
        entry["color"] = color.value<QColor>().name(QColor::HexArgb);
    return entry;
}

static void dumpItem(QQuickItem *item, QQuickItem *root, QJsonArray &out)
{
    if (!item->isVisible() || item->width() <= 0 || item->height() <= 0)
        return;
    out.append(describeItem(item, root));
    for (QQuickItem *child : item->childItems())
        dumpItem(child, root, out);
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
    QGuiApplication app(argc, argv);
    app.setApplicationName("tasui");
    app.setDesktopFileName("tasui");

    Theme theme;
    Backend backend;

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);

    const int startupWidth = qEnvironmentVariableIsSet("TASUI_WIDTH")
        ? qEnvironmentVariableIntValue("TASUI_WIDTH") : 1920;
    const int startupHeight = qEnvironmentVariableIsSet("TASUI_HEIGHT")
        ? qEnvironmentVariableIntValue("TASUI_HEIGHT") : 1080;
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

    const QString autostart = qEnvironmentVariable("TASUI_START_GAME");
    if (!autostart.isEmpty())
        backend.startSession(QVariantMap{
            {QStringLiteral("game"), autostart},
            {QStringLiteral("movie"), qEnvironmentVariable("TASUI_START_MOVIE")},
        });

    const QString attach = qEnvironmentVariable("TASUI_ATTACH");
    if (!attach.isEmpty())
        backend.attachToBackend(attach);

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
