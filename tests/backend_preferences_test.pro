QT += core gui network
QT -= quick
CONFIG += console c++17
LIBS += -lxcb -lxcb-composite -lxcb-damage -lxcb-render -lxcb-render-util
CONFIG -= app_bundle
TEMPLATE = app
TARGET = backend_preferences_test

SOURCES += \
    backend_preferences_test.cpp \
    ../src/backend.cpp \
    ../src/gamepreview.cpp \
    ../src/inputmodel.cpp

HEADERS += \
    ../src/backend.h \
    ../src/gamepreview.h \
    ../src/inputmodel.h
