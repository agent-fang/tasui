QT += quick quickcontrols2 network core gui
CONFIG += c++17 warn_on
INCLUDEPATH += $$PWD/src

SOURCES += \
    $$PWD/src/backend.cpp \
    $$PWD/src/hyprpreview.cpp \
    $$PWD/src/inputmodel.cpp \
    $$PWD/src/tstranslator.cpp \
    $$PWD/src/theme.cpp \
    $$PWD/src/ui_bootstrap.cpp

HEADERS += \
    $$PWD/src/backend.h \
    $$PWD/src/hyprpreview.h \
    $$PWD/src/inputmodel.h \
    $$PWD/src/tstranslator.h \
    $$PWD/src/theme.h \
    $$PWD/src/ui_bootstrap.h

RESOURCES += $$PWD/src/resources.qrc
