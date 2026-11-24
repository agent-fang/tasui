QT += quick quickcontrols2 network core gui
CONFIG += c++17 warn_on
TARGET = tasui

SOURCES += \
    src/main.cpp \
    src/backend.cpp \
    src/hyprpreview.cpp \
    src/inputmodel.cpp \
    src/tstranslator.cpp \
    src/theme.cpp

HEADERS += \
    src/backend.h \
    src/hyprpreview.h \
    src/inputmodel.h \
    src/tstranslator.h \
    src/theme.h

RESOURCES += src/resources.qrc
