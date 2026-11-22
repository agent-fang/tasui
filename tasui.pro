QT += quick quickcontrols2 network core gui
CONFIG += c++17 warn_on
TARGET = tasui

SOURCES += \
    src/main.cpp \
    src/backend.cpp \
    src/inputmodel.cpp \
    src/theme.cpp

HEADERS += \
    src/backend.h \
    src/inputmodel.h \
    src/theme.h

RESOURCES += src/resources.qrc
