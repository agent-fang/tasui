QT += core gui network qml
QT -= quick
CONFIG += console c++17
CONFIG -= app_bundle
TEMPLATE = app
TARGET = backend_preferences_test

SOURCES += \
    backend_preferences_test.cpp \
    ../src/backend.cpp \
    ../src/hyprpreview.cpp \
    ../src/inputmodel.cpp

HEADERS += \
    ../src/backend.h \
    ../src/hyprpreview.h \
    ../src/inputmodel.h
