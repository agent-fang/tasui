#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QVariantMap>
#include <QQuickWindow>
#include <QTimer>

#include "backend.h"
#include "inputmodel.h"
#include "theme.h"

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
        ? qEnvironmentVariableIntValue("TASUI_WIDTH") : 1440;
    const int startupHeight = qEnvironmentVariableIsSet("TASUI_HEIGHT")
        ? qEnvironmentVariableIntValue("TASUI_HEIGHT") : 960;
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
