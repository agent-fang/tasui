#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QVariantMap>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QScreen>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QFile>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFont>
#include <QMouseEvent>
#include <QQuickStyle>
#include <QThread>
#include <QWheelEvent>

#include <algorithm>
#include <functional>

#include "backend.h"
#include "inputmodel.h"
#include "theme.h"
#include "tstranslator.h"
#include "ui_bootstrap.h"

static QRectF sceneRect(QQuickItem *item)
{
    return item->mapRectToScene(item->boundingRect());
}

static QJsonObject coordinates(const QRectF &rect)
{
    return {{"x", rect.x()}, {"y", rect.y()}, {"w", rect.width()}, {"h", rect.height()}};
}

static QRectF visibleRect(QQuickItem *item)
{
    if (!item->isVisible() || !item->window())
        return {};
    QRectF rect = sceneRect(item).intersected(QRectF(0, 0, item->window()->width(), item->window()->height()));
    for (auto *parent = item->parentItem(); parent; parent = parent->parentItem()) {
        if (parent->clip())
            rect = rect.intersected(sceneRect(parent));
    }
    return rect;
}

static QObject *objectProperty(QObject *object, const char *name)
{
    return object->property(name).value<QObject *>();
}

static QJsonObject describeItem(QQuickItem *item)
{
    QJsonObject entry = coordinates(sceneRect(item));
    QJsonArray types;
    for (auto *type = item->metaObject(); type; type = type->superClass())
        types.append(QString::fromLatin1(type->className()));
    entry["types"] = types;
    entry["class"] = types.first();
    entry["visible"] = item->isVisible();
    entry["enabled"] = item->isEnabled();
    entry["opacity"] = item->opacity();
    entry["clip"] = item->clip();
    entry["visibleRect"] = coordinates(visibleRect(item));
    if (!item->objectName().isEmpty())
        entry["objectName"] = item->objectName();
    const QVariant font = item->property("font");
    if (font.canConvert<QFont>()) {
        const QFont value = font.value<QFont>();
        entry["font"] = QJsonObject{{"family", value.family()}, {"pixelSize", value.pixelSize()},
                                   {"pointSize", value.pointSizeF()}, {"weight", value.weight()}};
    }
    for (const char *name : {"row", "column", "value", "plusColumn", "isBoolean", "contentX", "contentY",
                             "contentWidth", "contentHeight", "originX", "originY", "atXEnd",
                             "atYEnd", "atYBeginning", "currentIndex", "checked", "columns",
                             "paintedWidth", "paintedHeight", "truncated"}) {
        const QVariant value = item->property(name);
        if (value.isValid())
            entry[QLatin1String(name)] = QJsonValue::fromVariant(value);
    }

    const QVariant radius = item->property("radius");
    if (radius.isValid())
        entry["radius"] = radius.toReal();

    const QVariant border = item->property("border");
    if (border.isValid()) {
        if (QObject *pen = border.value<QObject *>()) {
            entry["borderWidth"] = pen->property("width").toReal();
            entry["borderColor"] = pen->property("color").value<QColor>().name(QColor::HexArgb);
        }
    }

    const QVariant text = item->property("text");
    if (text.isValid())
        entry["text"] = text.toString();
    const QVariant color = item->property("color");
    if (color.isValid() && color.canConvert<QColor>())
        entry["color"] = color.value<QColor>().name(QColor::HexArgb);
    return entry;
}

static void dumpItem(QQuickItem *item, int parent, QJsonArray &out)
{
    if (!item->isVisible())
        return;
    auto entry = describeItem(item);
    const int id = out.size();
    entry["id"] = id;
    entry["parent"] = parent;
    if (auto *background = qobject_cast<QQuickItem *>(objectProperty(item, "background"));
        background && background->isVisible())
        entry["background"] = describeItem(background);
    out.append(entry);
    for (QQuickItem *child : item->childItems())
        dumpItem(child, id, out);
}

static QQuickItem *findItem(QQuickItem *root, const std::function<bool(QQuickItem *)> &matches)
{
    if (!root || !root->isVisible())
        return nullptr;
    if (matches(root))
        return root;
    for (auto *child : root->childItems()) {
        if (auto *found = findItem(child, matches))
            return found;
    }
    return nullptr;
}

static QQuickItem *namedItem(QQuickWindow *window, QLatin1String name)
{
    return findItem(window->contentItem(), [name](QQuickItem *item) { return item->objectName() == name; });
}

static QQuickItem *popupItem(QObject *popup)
{
    // Popup geometry belongs to its overlay item, not its logical QObject parent.
    auto *content = qobject_cast<QQuickItem *>(objectProperty(popup, "contentItem"));
    for (auto *item = content; item; item = item->parentItem()) {
        if (item->inherits("QQuickPopupItem"))
            return item;
    }
    return nullptr;
}

static QList<QObject *> openDialogs(QQuickWindow *window)
{
    QList<QObject *> result;
    for (auto *obj : window->findChildren<QObject *>()) {
        if (obj->inherits("QQuickDialog") && obj->property("visible").toBool())
            result.append(obj);
    }
    return result;
}

static bool opened(QObject *popup)
{
    if (!popup || !popup->property("opened").toBool())
        return false;
    auto *item = popupItem(popup);
    return item && !visibleRect(item).isEmpty();
}

static bool waitFor(const std::function<bool()> &ready, int timeout = 2500)
{
    QElapsedTimer timer;
    timer.start();
    do {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 16);
        if (ready())
            return true;
        QThread::msleep(8);
    } while (timer.elapsed() < timeout);
    return false;
}

static bool settle(QQuickWindow *window)
{
    int frames = 0;
    const auto connection = QObject::connect(window, &QQuickWindow::afterAnimating, window, [&] {
        if (++frames == 1)
            QTimer::singleShot(0, window, [window] { window->update(); });
    });
    window->update();
    const bool ready = waitFor([&] { return frames >= 2; });
    QObject::disconnect(connection);
    return ready;
}

static bool click(QQuickItem *item)
{
    if (!item || !item->isEnabled() || visibleRect(item).isEmpty())
        return false;
    auto *window = item->window();
    const QPointF position = visibleRect(item).center();
    const QPointF global = position + QPointF(window->position());
    QMouseEvent move(QEvent::MouseMove, position, position, global, Qt::NoButton, Qt::NoButton, Qt::NoModifier);
    QMouseEvent press(QEvent::MouseButtonPress, position, position, global, Qt::LeftButton, Qt::LeftButton, Qt::NoModifier);
    QMouseEvent release(QEvent::MouseButtonRelease, position, position, global, Qt::LeftButton, Qt::NoButton, Qt::NoModifier);
    QCoreApplication::sendEvent(window, &move);
    QCoreApplication::sendEvent(window, &press);
    QCoreApplication::sendEvent(window, &release);
    return true;
}

static bool scrollIntoView(QQuickItem *viewport, QQuickItem *target)
{
    if (!viewport || !target)
        return false;
    const QRectF rect = target->mapRectToItem(viewport, target->boundingRect());
    const double current = viewport->property("contentY").toDouble();
    const double top = rect.top() + current;
    const double bottom = rect.bottom() + current;
    const double maxY = qMax(0.0, viewport->property("contentHeight").toDouble() - viewport->height());
    double targetY = current;
    if (top < current)
        targetY = top;
    else if (bottom > current + viewport->height())
        targetY = bottom - viewport->height();
    viewport->setProperty("contentY", qBound(0.0, targetY, maxY));
    return true;
}

static void closePopup(QObject *popup)
{
    if (!popup)
        return;
    QMetaObject::invokeMethod(popup, "close");
    waitFor([popup] {
        auto *item = popupItem(popup);
        return !popup->property("visible").toBool() && (!item || !item->isVisible());
    });
}

static QJsonObject snapshot(const QString &name, QQuickWindow *main, const QList<QObject *> &popups,
                            const QJsonObject &evidence)
{
    QJsonArray windows;
    QList<QWindow *> visibleWindows;
    for (auto *window : QGuiApplication::allWindows()) {
        if (!window->isVisible())
            continue;
        QJsonArray items;
        if (auto *quick = qobject_cast<QQuickWindow *>(window))
            dumpItem(quick->contentItem(), -1, items);
        const int index = visibleWindows.size();
        visibleWindows.append(window);
        windows.append(QJsonObject{{"id", index}, {"main", window == main}, {"title", window->title()},
                                   {"globalX", window->x()}, {"globalY", window->y()},
                                   {"width", window->width()}, {"height", window->height()}, {"items", items}});
    }
    QJsonArray popupEntries;
    for (auto *popup : popups) {
        if (!opened(popup))
            continue;
        auto *item = popupItem(popup);
        auto entry = describeItem(item);
        entry["window"] = int(visibleWindows.indexOf(item->window()));
        entry["popupName"] = popup->objectName();
        entry["title"] = popup->property("title").toString();
        entry["dialog"] = popup->inherits("QQuickDialog");
        popupEntries.append(entry);
    }
    return {{"scene", name}, {"windows", windows}, {"popups", popupEntries}, {"evidence", evidence}};
}

static int dumpGeometry(QQuickWindow *window, Backend &backend, const QString &path, const QString &peer)
{
    const auto wants = [](const QString &) { return true; };
    QJsonArray scenes, errors;
    const auto fail = [&](const QString &name, const QString &reason) { errors.append(name + ": " + reason); };
    const auto capture = [&](const QString &name, const QList<QObject *> &popups = {},
                             const QJsonObject &evidence = {}) {
        if (!settle(window)) {
            fail(name, "window did not complete layout");
        } else if (!std::all_of(popups.cbegin(), popups.cend(), opened)) {
            fail(name, "popup closed before the snapshot");
        } else {
            scenes.append(snapshot(name, window, popups, evidence));
        }
    };
    if (wants("main-window"))
        capture("main-window");

    if (wants("lower-controls")) {
        const QString name = "lower-controls";
        auto *scope = namedItem(window, QLatin1String("sessionControls"));
        auto *viewport = findItem(scope, [](QQuickItem *item) { return item->inherits("QQuickFlickable"); });
        const QString label = QCoreApplication::translate("Main", "Movie recording");
        auto *toggle = findItem(scope, [&](QQuickItem *item) {
            return item->inherits("QQuickCheckBox") && item->property("text").toString() == label;
        });
        if (!viewport || !toggle) {
            fail(name, "session viewport or Movie recording checkbox is missing");
        } else {
            scrollIntoView(viewport, toggle);
            settle(window);
            const bool before = toggle->property("checked").toBool();
            if (!click(toggle) || !waitFor([&] { return toggle->property("checked").toBool() != before; })) {
                fail(name, "mouse click did not toggle Movie recording");
            } else {
                click(toggle);
                auto *general = namedItem(window, QLatin1String("generalForm"));
                auto *last = findItem(general, [](QQuickItem *item) {
                    return item->inherits("QQuickButton")
                        && item->property("text").toString() == QCoreApplication::translate("Main", "Set");
                });
                scrollIntoView(viewport, last);
                const double maxY = qMax(0.0, viewport->property("contentHeight").toDouble() - viewport->height());
                viewport->setProperty("contentY", maxY);
                settle(window);
                if (!viewport->property("atYEnd").toBool() || !last
                    || visibleRect(last).height() < last->height() - 0.6)
                    fail(name, "mouse drag did not reach the last session row");
                else
                    capture(name, {}, {{"checkboxToggled", true}, {"atBottom", true}});
            }
        }
    }

    backend.attachToBackend(peer);
    auto *table = namedItem(window, QLatin1String("inputTable"));
    const auto readyTable = [&] {
        return backend.connected() && backend.inputModel()->frameCount() > 0
            && backend.inputModel()->valueAt(0, 2) == 1 && backend.inputModel()->valueAt(0, 3) == -1234
            && findItem(table, [](QQuickItem *item) {
                return item->property("row") == QVariant(0) && item->property("column") == QVariant(3)
                    && item->property("value") == QVariant(-1234) && !visibleRect(item).isEmpty();
            });
    };
    if (!waitFor(readyTable) || !settle(window)) {
        fail("fixture", "did not receive typed input data and render its delegates");
    } else {
        if (wants("input-table-before"))
            capture("input-table-before");
        if (wants("input-table-after")) {
            const double before = table->property("contentX").toDouble();
            auto *header = namedItem(window, QLatin1String("inputHeader"));
            const auto atLastColumn = [&] {
                return table->property("atXEnd").toBool() && findItem(header, [](QQuickItem *item) {
                    return item->property("text").toString() == "+" && !visibleRect(item).isEmpty();
                });
            };
            const double maxX = qMax(0.0, header->property("contentWidth").toDouble() - header->width());
            header->setProperty("contentX", maxX);
            table->setProperty("contentX", maxX);
            settle(window);
            if (!atLastColumn() || table->property("contentX").toDouble() <= before)
                fail("input-table-after", QStringLiteral("scroll failed: x=%1/%2 atEnd=%3")
                     .arg(table->property("contentX").toDouble())
                     .arg(table->property("contentWidth").toDouble())
                     .arg(table->property("atXEnd").toBool() ? 1 : 0));
            else
                capture("input-table-after");
            header->setProperty("contentX", 0.0);
            table->setProperty("contentX", 0.0);
            settle(window);
        }

        if (wants("main-menu") || wants("fast-forward-submenu")) {
            auto *bar = namedItem(window, QLatin1String("mainMenuBar"));
            auto *menuButton = findItem(bar, [](QQuickItem *item) {
                auto *menu = objectProperty(item, "menu");
                return item->inherits("QQuickMenuBarItem") && menu && menu->objectName() == "toolsMenu";
            });
            auto *menu = menuButton ? objectProperty(menuButton, "menu") : nullptr;
            if (!click(menuButton) || !waitFor([&] { return opened(menu); })) {
                fail("main-menu", "mouse click did not open Tools");
            } else {
                if (wants("main-menu"))
                    capture("main-menu", {menu});
                if (wants("fast-forward-submenu")) {
                    auto *button = findItem(popupItem(menu), [](QQuickItem *item) {
                        auto *submenu = objectProperty(item, "subMenu");
                        return submenu && submenu->objectName() == "fastForwardMenu";
                    });
                    auto *submenu = button ? objectProperty(button, "subMenu") : nullptr;
                    if (click(button) && waitFor([&] { return opened(menu) && opened(submenu); }))
                        capture("fast-forward-submenu", {menu, submenu});
                    else
                        fail("fast-forward-submenu", "mouse click did not open the Fast-forward mode submenu");
                    closePopup(submenu);
                }
            }
            closePopup(menu);
        }
        if (wants("editor-menu")) {
            auto *bar = namedItem(window, QLatin1String("editorMenuBar"));
            auto *button = findItem(bar, [](QQuickItem *item) { return item->inherits("QQuickMenuBarItem"); });
            auto *menu = button ? objectProperty(button, "menu") : nullptr;
            if (click(button) && waitFor([&] { return opened(menu); }))
                capture("editor-menu", {menu});
            else
                fail("editor-menu", "mouse click did not open the editor menu");
            closePopup(menu);
        }
        // Frame Events is available only after a displayed frame has been selected.
        auto *cell = findItem(table, [](QQuickItem *item) {
            return item->property("row") == QVariant(0) && item->property("column").toInt() >= 2
                && item->property("isBoolean").isValid() && !item->property("plusColumn").toBool()
                && !visibleRect(item).isEmpty();
        });
        if (wants("input-events") && (!click(cell) || !waitFor([&] {
                return window->property("selectedFrame").toInt() == 0;
            })))
            fail("input-events", "mouse click did not select fixture frame 0");

        const QStringList settings{"runtime", "movie", "input", "audio", "video", "debug", "game-specific", "paths"};
        QStringList surfaces{"executable-options", "movie-settings", "annotations", "input-editor", "input-events",
                             "analog-inputs", "movie-change-log", "encode", "game-information", "input-mapping",
                             "controller-inputs", "ram-search", "ram-watch", "ram-watch-edit", "pointer-scan",
                             "hex-view", "lua-console", "time-trace"};
        for (const auto &page : settings)
            surfaces.append("settings-" + page);
        for (const auto &name : surfaces) {
            if (!wants(name) && !(name == "encode" && wants("expanded-dropdown")))
                continue;
            if (!QMetaObject::invokeMethod(window, "openSurface", Q_ARG(QVariant, name))) {
                fail(name, "could not invoke openSurface");
                continue;
            }
            if (name == "input-editor") {
                if (waitFor([&] { return table->hasActiveFocus(); }))
                    capture(name, {}, {{"focused", true}});
                else
                    fail(name, "input table did not receive focus");
                continue;
            }
            QList<QObject *> dialogs;
            if (!waitFor([&] {
                    dialogs = openDialogs(window);
                    return dialogs.size() == 1 && opened(dialogs.first());
                })) {
                fail(name, "expected one opened, visible dialog");
            } else {
                auto *dialog = dialogs.first();
                QJsonObject evidence;
                if (name.startsWith("settings-")) {
                    const int page = settings.indexOf(name.mid(9));
                    auto *tabs = findItem(popupItem(dialog), [](QQuickItem *item) { return item->inherits("QQuickTabBar"); });
                    if (!tabs || !waitFor([&] {
                            return tabs->property("currentIndex").toInt() == page && dialog->property("ready").toBool();
                        })) {
                        fail(name, "requested tab or settings responses were not ready");
                    } else {
                        evidence["settingsTab"] = page;
                    }
                } else if (name == "input-events" || name == "executable-options" || name == "encode") {
                    const char *property = name == "executable-options" ? "ready" : "loaded";
                    if (!waitFor([&] { return dialog->property(property).toBool(); }))
                        fail(name, "dialog did not receive its configuration or input data");
                }
                if (wants(name))
                    capture(name, dialogs, evidence);
                if (name == "encode" && wants("expanded-dropdown")) {
                    QQuickItem *combo = nullptr;
                    const bool usable = waitFor([&] {
                        combo = findItem(popupItem(dialog), [](QQuickItem *item) {
                            return item->inherits("QQuickComboBox") && item->isEnabled() && !visibleRect(item).isEmpty();
                        });
                        return combo;
                    });
                    auto *popup = usable ? objectProperty(combo, "popup") : nullptr;
                    if (click(combo) && waitFor([&] {
                            return opened(popup) && findItem(popupItem(popup), [](QQuickItem *item) {
                                return (item->inherits("QQuickMenuItem") || item->inherits("QQuickItemDelegate"))
                                    && !item->property("text").toString().isEmpty() && !visibleRect(item).isEmpty();
                            });
                        }))
                        capture("expanded-dropdown", {dialog, popup}, {{"options", combo->property("count").toInt()}});
                    else
                        fail("expanded-dropdown", "mouse click did not open an enabled encoding combo box");
                    closePopup(popup);
                }
            }
            for (auto *dialog : dialogs)
                closePopup(dialog);
        }
    }

    const QJsonObject data{{"width", window->width()}, {"height", window->height()},
                           {"scenes", scenes}, {"errors", errors}};
    QFile file(path);
    const QByteArray json = QJsonDocument(data).toJson(QJsonDocument::Compact);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate) || file.write(json) != json.size()) {
        qCritical().noquote() << "Cannot write geometry snapshot:" << path << file.errorString();
        return 1;
    }
    for (const auto &error : errors)
        qWarning().noquote() << error.toString();
    return errors.isEmpty() ? 0 : 1;
}

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    const auto args = app.arguments();
    bool validWidth = false, validHeight = false;
    const int width = args.value(1).toInt(&validWidth);
    const int height = args.value(2).toInt(&validHeight);
    if (args.size() != 6 || !validWidth || !validHeight || width <= 0 || height <= 0
        || args.at(3).isEmpty() || args.at(4).isEmpty() || args.at(5).isEmpty()) {
        qCritical("Usage: tasui_geometry_runner <width> <height> <snapshot> <peer> <fixture-game>");
        return 2;
    }

    configureUi(app);
    Theme theme;
    TsTranslator translator;
    QQmlApplicationEngine engine;
    Backend backend;
    backend.setInitialGame(args.at(5));
    if (!loadUi(app, engine, backend, theme, translator, QSize(width, height)))
        return 1;
    QTimer::singleShot(0, &app, [&] {
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        app.exit(window ? dumpGeometry(window, backend, args.at(3), args.at(4)) : 1);
    });
    return app.exec();
}
