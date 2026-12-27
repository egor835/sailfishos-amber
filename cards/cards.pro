TARGET = amber-cards
QT += quick dbus compositor
CONFIG += c++14
DEFINES += QT_COMPOSITOR_QUICK
SOURCES += main.cpp xdg.cpp xdg-protocol.c
INCLUDEPATH += wayland-headers
LIBS += -l:libwayland-server.so.0
