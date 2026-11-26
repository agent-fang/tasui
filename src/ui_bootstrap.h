#pragma once

#include <QSize>

class Backend;
class QGuiApplication;
class QQmlApplicationEngine;
class Theme;
class TsTranslator;

void configureUi(QGuiApplication &app);
bool loadUi(QGuiApplication &app, QQmlApplicationEngine &engine, Backend &backend,
            Theme &theme, TsTranslator &translator, const QSize &initialSize = {});
