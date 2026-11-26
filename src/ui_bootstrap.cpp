#include "ui_bootstrap.h"

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QScreen>

#include "backend.h"
#include "theme.h"
#include "tstranslator.h"

void configureUi(QGuiApplication &app)
{
    app.setApplicationName("tasui");
    app.setDesktopFileName("tasui");
    QQuickWindow::setDefaultAlphaBuffer(true);
    QQuickStyle::setStyle(QStringLiteral("Material"));
}

bool loadUi(QGuiApplication &app, QQmlApplicationEngine &engine, Backend &backend,
            Theme &theme, TsTranslator &translator, const QSize &initialSize)
{
    QString translationError;
    if (!translator.loadCatalog(QStringLiteral(":/translations/tasui_zh_CN.ts"), &translationError)) {
        qCritical().noquote() << "Cannot load zh_CN translations:" << translationError;
        return false;
    }
    app.installTranslator(&translator);
    backend.setScriptEngine(&engine);
    auto *context = engine.rootContext();
    context->setContextProperty("theme", &theme);
    context->setContextProperty("backend", &backend);

    const auto *screen = app.primaryScreen();
    const QSize available = screen ? screen->availableGeometry().size() : QSize(1600, 1000);
    const int minimumWidth = qMin(480, available.width());
    const int minimumHeight = qMin(420, available.height());
    context->setContextProperty("minimumWindowWidth", minimumWidth);
    context->setContextProperty("minimumWindowHeight", minimumHeight);
    context->setContextProperty("startupWidth", !initialSize.isEmpty() ? initialSize.width()
        : qMax(minimumWidth, qMin(1600, available.width() * 9 / 10)));
    context->setContextProperty("startupHeight", !initialSize.isEmpty() ? initialSize.height()
        : qMax(minimumHeight, qMin(1000, available.height() * 9 / 10)));
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    return !engine.rootObjects().isEmpty();
}
