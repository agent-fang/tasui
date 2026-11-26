#include <QGuiApplication>
#include <QQmlApplicationEngine>

#include "backend.h"
#include "theme.h"
#include "tstranslator.h"
#include "ui_bootstrap.h"

int main(int argc, char *argv[])
{
    if (qEnvironmentVariableIsEmpty("QT_QPA_PLATFORM")
        && (!qEnvironmentVariableIsEmpty("WAYLAND_DISPLAY")
            || !qEnvironmentVariableIsEmpty("WAYLAND_SOCKET"))) {
        qputenv("QT_QPA_PLATFORM", "wayland");
    }

    QGuiApplication app(argc, argv);
    configureUi(app);
    Theme theme;
    TsTranslator translator;
    QQmlApplicationEngine engine;
    Backend backend;
    const auto args = app.arguments();
    if (args.size() > 1)
        backend.setInitialGame(args.at(1));
    if (args.size() > 2)
        backend.setInitialMovie(args.at(2));
    if (!loadUi(app, engine, backend, theme, translator))
        return 1;
    backend.ensureConfiguration(backend.initialGame());
    return app.exec();
}
