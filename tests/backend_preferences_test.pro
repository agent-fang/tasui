QT += core gui network qml
QT -= quick
CONFIG += console c++17
CONFIG -= app_bundle
TEMPLATE = app
TARGET = backend_preferences_test

INCLUDEPATH += ../src

SOURCES += \
    backend_preferences_test.cpp \
    ../src/adapters/clipboard_archive.cpp \
    ../src/adapters/hktas_observer.cpp \
    ../src/adapters/libtas_locator.cpp \
    ../src/backend.cpp \
    ../src/hyprpreview.cpp \
    ../src/inputmodel.cpp \
    ../src/protocol/protocol_contract.cpp

HEADERS += \
    ../src/adapters/clipboard_archive.h \
    ../src/adapters/hktas_observer.h \
    ../src/adapters/libtas_locator.h \
    ../src/backend.h \
    ../src/hyprpreview.h \
    ../src/inputmodel.h \
    ../src/protocol/backend_error.h \
    ../src/protocol/protocol_contract.h
