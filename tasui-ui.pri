QT += quick quickcontrols2 network core gui
CONFIG += c++17 warn_on
INCLUDEPATH += $$PWD/src

SOURCES += \
    $$PWD/src/adapters/clipboard_archive.cpp \
    $$PWD/src/adapters/hktas_observer.cpp \
    $$PWD/src/adapters/libtas_locator.cpp \
    $$PWD/src/backend.cpp \
    $$PWD/src/hyprpreview.cpp \
    $$PWD/src/inputmodel.cpp \
    $$PWD/src/protocol/protocol_contract.cpp \
    $$PWD/src/tstranslator.cpp \
    $$PWD/src/theme.cpp \
    $$PWD/src/ui_bootstrap.cpp

HEADERS += \
    $$PWD/src/adapters/clipboard_archive.h \
    $$PWD/src/adapters/hktas_observer.h \
    $$PWD/src/adapters/libtas_locator.h \
    $$PWD/src/backend.h \
    $$PWD/src/hyprpreview.h \
    $$PWD/src/inputmodel.h \
    $$PWD/src/protocol/backend_error.h \
    $$PWD/src/protocol/protocol_contract.h \
    $$PWD/src/tstranslator.h \
    $$PWD/src/theme.h \
    $$PWD/src/ui_bootstrap.h

RESOURCES += $$PWD/src/resources.qrc
