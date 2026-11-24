QT += quick quickcontrols2 network core gui
CONFIG += c++17 warn_on
LIBS += -lxcb -lxcb-composite -lxcb-damage -lxcb-render -lxcb-render-util
TARGET = tasui

SOURCES += \
    src/main.cpp \
    src/backend.cpp \
    src/gamepreview.cpp \
    src/inputmodel.cpp \
    src/tstranslator.cpp \
    src/theme.cpp

HEADERS += \
    src/backend.h \
    src/gamepreview.h \
    src/inputmodel.h \
    src/tstranslator.h \
    src/theme.h

RESOURCES += src/resources.qrc
