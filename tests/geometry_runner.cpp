#include <QGuiApplication>
#include <QClipboard>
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
    const qreal scale = item->mapRectToScene(QRectF(0, 0, 1, 1)).width();
    for (const char *name : {"row", "column", "value", "recorded", "plusColumn", "isBoolean", "contentX", "contentY",
                             "contentWidth", "contentHeight", "originX", "originY", "atXEnd",
                             "atYEnd", "atYBeginning", "currentIndex", "checked", "columns",
                             "paintedWidth", "paintedHeight", "truncated"}) {
        const QByteArrayView key(name);
        const bool length = key.startsWith("content") || key.startsWith("origin") || key.startsWith("painted");
        const QVariant value = item->property(name);
        if (value.isValid())
            entry[QLatin1String(name)] = length ? QJsonValue(value.toDouble() * scale)
                                               : QJsonValue::fromVariant(value);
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

static bool click(QQuickItem *item, Qt::KeyboardModifiers modifiers = Qt::NoModifier)
{
    if (!item || !item->isEnabled() || visibleRect(item).isEmpty())
        return false;
    auto *window = item->window();
    const QPointF position = visibleRect(item).center();
    const QPointF global = position + QPointF(window->position());
    QMouseEvent move(QEvent::MouseMove, position, position, global, Qt::NoButton, Qt::NoButton, Qt::NoModifier);
    QMouseEvent press(QEvent::MouseButtonPress, position, position, global, Qt::LeftButton, Qt::LeftButton, modifiers);
    QMouseEvent release(QEvent::MouseButtonRelease, position, position, global, Qt::LeftButton, Qt::NoButton, modifiers);
    QCoreApplication::sendEvent(window, &move);
    QCoreApplication::sendEvent(window, &press);
    QCoreApplication::sendEvent(window, &release);
    return true;
}

static void drag(QQuickWindow *window, QPointF start, QPointF end,
                 Qt::KeyboardModifiers modifiers = Qt::NoModifier)
{
    const QPointF offset(window->position());
    QMouseEvent press(QEvent::MouseButtonPress, start, start + offset,
                      Qt::LeftButton, Qt::LeftButton, modifiers);
    QMouseEvent move(QEvent::MouseMove, end, end + offset, Qt::NoButton, Qt::LeftButton, modifiers);
    QMouseEvent release(QEvent::MouseButtonRelease, end, end + offset,
                        Qt::LeftButton, Qt::NoButton, modifiers);
    QCoreApplication::sendEvent(window, &press);
    QCoreApplication::sendEvent(window, &move);
    QCoreApplication::sendEvent(window, &release);
}

static bool dragScrollThumbToEnd(QQuickWindow *window, QLatin1String name, Qt::Orientation orientation)
{
    auto *bar = namedItem(window, name);
    auto *thumb = bar ? qobject_cast<QQuickItem *>(objectProperty(bar, "contentItem")) : nullptr;
    if (!thumb || visibleRect(thumb).isEmpty() || thumb->opacity() <= 0)
        return false;
    const auto track = visibleRect(bar);
    const auto start = visibleRect(thumb).center();
    const auto end = orientation == Qt::Horizontal ? QPointF(track.right() - 1, start.y())
                                                   : QPointF(start.x(), track.bottom() - 1);
    drag(window, start, end);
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

    auto *preview = namedItem(window, QLatin1String("gamePreviewAnchor"));
    const auto previewHasAspect = [&](qreal aspect) {
        const auto rect = preview ? sceneRect(preview) : QRectF{};
        return !rect.isEmpty() && qAbs(rect.width() - rect.height() * aspect) < 0.5;
    };
    const auto previewWithinLimits = [&] {
        if (!preview)
            return false;
        const auto rect = sceneRect(preview);
        return rect.width() <= window->width() * 2.0 / 3 + 0.5
            && rect.height() <= window->height() * 2.0 / 3 + 0.5;
    };
    const auto previewPlacementMatches = [&] {
        if (!preview)
            return false;
        const QRectF rect = sceneRect(preview);
        const QRectF sent = preview->property("windowRect").toRectF();
        return qAbs(rect.left() - sent.left()) <= 0.5 && qAbs(rect.top() - sent.top()) <= 0.5
            && qAbs(rect.right() - sent.right()) <= 0.5 && qAbs(rect.bottom() - sent.bottom()) <= 0.5;
    };
    if (!previewPlacementMatches())
        fail("preview", "game placement does not match the scaled preview");

    if (window->size() == QSize(1920, 1080) && preview) {
        auto *bar = namedItem(window, QLatin1String("editorMenuBar"));
        auto *panel = findItem(bar, [](QQuickItem *item) {
            auto *menu = objectProperty(item, "menu");
            return menu && menu->objectName() == "panelsMenu";
        });
        auto *menu = panel ? objectProperty(panel, "menu") : nullptr;
        const auto selectAspect = [&](const QString &label) {
            if (!click(panel) || !waitFor([&] { return opened(menu); }))
                return false;
            auto *button = findItem(popupItem(menu), [](QQuickItem *item) {
                auto *submenu = objectProperty(item, "subMenu");
                return submenu && submenu->objectName() == "previewAspectMenu";
            });
            auto *submenu = button ? objectProperty(button, "subMenu") : nullptr;
            if (!click(button) || !waitFor([&] { return opened(submenu); }))
                return false;
            const bool selected = click(findItem(popupItem(submenu), [&](QQuickItem *item) {
                return item->inherits("QQuickMenuItem") && item->property("text").toString() == label;
            }));
            closePopup(submenu);
            closePopup(menu);
            return selected;
        };
        if (!selectAspect("4:3") || !waitFor([&] { return previewHasAspect(4.0 / 3) && previewPlacementMatches(); })
            || !selectAspect("16:9") || !waitFor([&] { return previewHasAspect(16.0 / 9) && previewPlacementMatches(); }))
            fail("preview", "selecting a preview ratio from Panels did not change the game rectangle");
        closePopup(menu);
        auto *handle = namedItem(window, QLatin1String("gamePreviewSplitter"));
        if (!handle || visibleRect(handle).isEmpty()) {
            fail("preview", "the preview resize handle is unavailable");
        } else {
            const auto start = visibleRect(handle).center();
            const auto end = start + QPointF(0, -48);
            const qreal originalHeight = sceneRect(preview).height();
            drag(window, start, end);
            if (!waitFor([&] { return sceneRect(preview).height() < originalHeight - 12
                                     && previewHasAspect(16.0 / 9) && previewPlacementMatches(); }))
                fail("preview", "dragging the split handle did not resize the game rectangle at 16:9");
            drag(window, visibleRect(handle).center(), start + QPointF(0, 80));
            if (!settle(window) || !previewWithinLimits() || !previewHasAspect(16.0 / 9))
                fail("preview", "dragging past the default exceeded the preview limits");
            settle(window);
        }
    }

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
                    || visibleRect(last).height() < sceneRect(last).height() - 0.6)
                    fail(name, "scrolling did not reach the last session row");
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
        const QString noticeScene = "notices";
        auto *noticeButton = namedItem(window, QLatin1String("noticesButton"));
        auto *noticeDialog = window->findChild<QObject *>("noticesDialog");
        const auto sessionGeometry = [&] {
            QList<QRectF> rects;
            for (QLatin1String name : {QLatin1String("gamePreviewAnchor"), QLatin1String("inputTable"),
                                      QLatin1String("sessionControls"), QLatin1String("sessionToolbar"),
                                      QLatin1String("sessionForms")})
                rects.append(sceneRect(namedItem(window, name)));
            return rects;
        };
        const auto beforeNotice = sessionGeometry();
        backend.saveMovie();
        if (!waitFor([&] { return noticeButton && noticeButton->isEnabled(); }) || !settle(window)
            || opened(noticeDialog) || sessionGeometry() != beforeNotice
            || !click(noticeButton) || !waitFor([&] { return opened(noticeDialog); })) {
            fail(noticeScene, "an alert must enable Messages without changing the workspace or stealing focus");
        } else {
            auto *viewport = findItem(popupItem(noticeDialog), [](QQuickItem *item) {
                return item->inherits("QQuickFlickable");
            });
            auto *body = findItem(viewport, [](QQuickItem *item) {
                return item->property("text").toString().endsWith("End of diagnostic");
            });
            if (!body || sceneRect(body).height() <= sceneRect(viewport).height()
                || !scrollIntoView(viewport, body) || !settle(window)
                || !viewport->property("atYEnd").toBool() || sessionGeometry() != beforeNotice) {
                fail(noticeScene, "long message is not fully scrollable without moving the workspace");
            } else {
                capture(noticeScene, {noticeDialog});
            }
            auto *dismiss = findItem(popupItem(noticeDialog), [](QQuickItem *item) {
                return item->inherits("QQuickButton")
                    && item->property("text").toString() == QCoreApplication::translate("Main", "Dismiss");
            });
            if (!click(dismiss) || !waitFor([&] { return !opened(noticeDialog) && !noticeButton->isEnabled(); }))
                fail(noticeScene, "dismissal did not clear the alert");
        }
        closePopup(noticeDialog);

        const auto frameCell = [&](int frame, int column) {
            return findItem(table, [&](QQuickItem *item) {
                return item->property("row") == QVariant(frame)
                    && item->property("column") == QVariant(column) && !visibleRect(item).isEmpty();
            });
        };
        const auto cellValue = [&](int row, int value) {
            auto *cell = frameCell(row, 2);
            return cell && cell->property("value").toInt() == value
                && backend.inputModel()->valueAt(0, 3) == -1234;
        };
        auto *unchanged = frameCell(0, 3);
        const auto scrollX = table->property("contentX");
        const auto scrollY = table->property("contentY");
        bool lostCachedInput = false;
        const auto watch = QObject::connect(backend.inputModel(), &QAbstractItemModel::modelReset, table, [&] {
            lostCachedInput = backend.inputModel()->valueAt(0, 3) != -1234;
        });
        if (!cellValue(0, 1) || !click(frameCell(0, 2)) || !waitFor([&] { return cellValue(0, 0); }))
            fail("input paint", "click on a set boolean cell did not clear the value");
        QObject::disconnect(watch);
        if (lostCachedInput || !unchanged || frameCell(0, 3) != unchanged
            || table->property("contentX") != scrollX || table->property("contentY") != scrollY)
            fail("input paint", "editing one cell changed the viewport or discarded a neighboring input");
        if (!click(frameCell(0, 2)) || !waitFor([&] { return cellValue(0, 1); }))
            fail("input paint", "second click on an empty cell did not set the value");
        auto *startCell = frameCell(0, 2);
        auto *endCell = frameCell(1, 2);
        if (!startCell || !endCell) {
            fail("input paint", "drag endpoints are not visible");
        } else {
            drag(window, visibleRect(startCell).center(), visibleRect(endCell).center(), Qt::ControlModifier);
            if (!waitFor([&] { return cellValue(0, 1) && cellValue(1, 0)
                                     && backend.inputModel()->valueAt(2, 2) == 1; }))
                fail("input paint", "Ctrl-drag did not apply alternating inputs only within the stroke");
        }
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
            const bool dragged = dragScrollThumbToEnd(window, QLatin1String("inputHorizontalScrollBar"), Qt::Horizontal);
            if (!dragged || !waitFor(atLastColumn) || table->property("contentX").toDouble() <= before)
                fail("input-table-after", QStringLiteral("scroll failed: x=%1/%2 atEnd=%3")
                     .arg(table->property("contentX").toDouble())
                     .arg(table->property("contentWidth").toDouble())
                     .arg(table->property("atXEnd").toBool() ? 1 : 0));
            else
                capture("input-table-after");
            header->setProperty("contentX", 0.0);
            table->setProperty("contentX", 0.0);
            settle(window);
            const double beforeY = table->property("contentY").toDouble();
            if (table->property("contentHeight").toDouble() > table->height()) {
                if (!dragScrollThumbToEnd(window, QLatin1String("inputVerticalScrollBar"), Qt::Vertical)
                    || !waitFor([&] { return table->property("atYEnd").toBool(); })
                    || table->property("contentY").toDouble() <= beforeY)
                    fail("input scroll", "dragging the vertical thumb did not reveal the last row");
            } else if (auto *bar = namedItem(window, QLatin1String("inputVerticalScrollBar")); bar && bar->isVisible()) {
                fail("input scroll", "vertical scrollbar remained visible with all rows in view");
            }
            table->setProperty("contentY", 0.0);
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
            return item->property("row") == QVariant(0) && item->property("column") == QVariant(1)
                && !visibleRect(item).isEmpty();
        });
        if (wants("input-events") && (!click(cell) || !waitFor([&] {
                return window->property("selectedFrame").toInt() == 0;
            })))
            fail("input-events", "mouse click did not select fixture frame 0");

        if (window->width() >= 786) {
            const auto key = [&](int code, Qt::KeyboardModifiers mods) {
                QKeyEvent press(QEvent::KeyPress, code, mods);
                QKeyEvent release(QEvent::KeyRelease, code, mods);
                QCoreApplication::sendEvent(window, &press);
                QCoreApplication::sendEvent(window, &release);
            };
            auto *clipboard = QGuiApplication::clipboard();
            if (!click(frameCell(2, 1), Qt::ControlModifier)
                || !waitFor([&] { return window->property("selectedCount").toInt() == 2; })) {
                fail("input clipboard", "Ctrl-click did not add a nonadjacent frame");
            } else {
                key(Qt::Key_C, Qt::ControlModifier);
                if (!waitFor([&] { return clipboard->text() == "|K61|\n|K63|\n"; })) {
                    fail("input clipboard", "Copy did not write just the selected frames to the system clipboard");
                } else {
                    const QString first = QStringLiteral("First stroke");
                    const QString second = QStringLiteral("Second stroke");
                    const bool wroteFirst = backend.saveInputClip(first);
                    clipboard->setText(QStringLiteral("|K79|\n"));
                    const bool wroteSecond = backend.saveInputClip(second);
                    Backend reopened;
                    if (!wroteFirst || !wroteSecond || !reopened.copyInputClip(first)
                        || clipboard->text() != "|K61|\n|K63|\n" || !reopened.copyInputClip(second)
                        || clipboard->text() != "|K79|\n")
                        fail("input clipboard", "the two named clips did not survive reopening independently");
                    reopened.removeInputClip(first);
                    reopened.removeInputClip(second);
                }
            }
            click(frameCell(0, 1));
        }

        auto *editorBar = namedItem(window, QLatin1String("editorMenuBar"));
        auto *framesButton = findItem(editorBar, [](QQuickItem *item) {
            auto *menu = objectProperty(item, "menu");
            return item->inherits("QQuickMenuBarItem") && menu && menu->objectName() == "frameMenu";
        });
        auto *framesMenu = framesButton ? objectProperty(framesButton, "menu") : nullptr;
        const auto menuItem = [&](const char *label) {
            const QString translated = QCoreApplication::translate("Main", label);
            return findItem(popupItem(framesMenu), [&](QQuickItem *item) {
                return item->inherits("QQuickMenuItem") && item->property("text").toString() == translated;
            });
        };
        auto *truncate = window->findChild<QObject *>("truncateMovieDialog");
        if (!click(framesButton) || !waitFor([&] { return opened(framesMenu); })
            || !click(menuItem("Truncate")) || !waitFor([&] { return opened(truncate); })) {
            fail("input truncate", "action did not open a confirmation");
        } else {
            const auto *focus = window->activeFocusItem();
            if (!focus || focus->property("text").toString() != QCoreApplication::translate("Main", "Cancel"))
                fail("input truncate", "Cancel was not the default focused action");
            QKeyEvent escape(QEvent::KeyPress, Qt::Key_Escape, Qt::NoModifier);
            QCoreApplication::sendEvent(window, &escape);
            if (!waitFor([&] { return !opened(truncate); }))
                fail("input truncate", "Escape did not dismiss the confirmation");
        }
        closePopup(framesMenu);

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
                } else if (name == "input-mapping") {
                    const auto showsMapping = [&](const char *label, const QString &binding) {
                        const QString actionText = backend.translateDisplay(QString::fromLatin1(label));
                        auto *action = findItem(popupItem(dialog), [&](QQuickItem *item) {
                            return item->property("text").toString() == actionText && !visibleRect(item).isEmpty();
                        });
                        if (!action)
                            return false;
                        const auto siblings = action->parentItem()->childItems();
                        return std::any_of(siblings.begin(), siblings.end(), [&](QQuickItem *item) {
                            const QVariant text = item->property("text");
                            return item != action && text.isValid() && text.toString() == binding
                                && (binding.isEmpty() || !visibleRect(item).isEmpty());
                        });
                    };
                    if (!waitFor([&] {
                            return showsMapping("Save State 1", "Shift+F1") && showsMapping("Load State 1", "F1")
                                && showsMapping("Toggle Read/Write", {});
                        }))
                        fail(name, "mapping column did not show the save/load bindings and a blank unbound row");
                } else if (name == "input-events" || name == "executable-options" || name == "encode") {
                    const char *property = name == "executable-options" ? "ready" : "loaded";
                    if (!waitFor([&] { return dialog->property(property).toBool(); }))
                        fail(name, "dialog did not receive its configuration or input data");
                }
                if (wants(name))
                    capture(name, dialogs, evidence);
                if (name == "settings-runtime") {
                    const auto center = sceneRect(popupItem(dialog)).center();
                    if (qAbs(center.x() - window->width() / 2.0) > 1
                        || qAbs(center.y() - window->height() / 2.0) > 1)
                        fail(name, "the scaled settings dialog is not centered in the window");
                }
                if (name == "settings-runtime" && window->size() == QSize(1920, 1080)) {
                    const auto popupWidth = sceneRect(popupItem(dialog)).width();
                    window->resize(1440, 810);
                    const bool scaled = waitFor([&] {
                        const auto rect = sceneRect(popupItem(dialog));
                        auto *menu = namedItem(window, QLatin1String("mainMenuBar"));
                        return qAbs(rect.width() - popupWidth * 0.75) < 1
                            && qAbs(rect.center().x() - 720) < 1 && qAbs(rect.center().y() - 405) < 1
                            && menu && qAbs(sceneRect(menu).height() - menu->height() * 0.75) < 1
                            && previewHasAspect(16.0 / 9) && previewWithinLimits() && previewPlacementMatches();
                    });
                    if (!scaled)
                        fail(name, "resizing the window did not scale and recenter the open dialog");
                    window->resize(1920, 1080);
                    settle(window);
                }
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

        const auto playheadVisible = [&](int frame, bool recorded) {
            auto *current = frameCell(frame, 1);
            auto *past = frameCell(frame - 1, 1);
            return current && past && current->property("recorded").toBool() == recorded
                && current->property("color") != past->property("color")
                && current->property("current").toBool() && past->property("past").toBool();
        };
        table->setProperty("contentX", 0);
        table->setProperty("contentY", 0);
        settle(window);
        backend.runToFrame(47);
        if (!waitFor([&] { return playheadVisible(47, true); }))
            fail("input playhead", "recorded frame did not scroll into view with a distinct highlight");
        backend.runToFrame(48);
        if (!waitFor([&] { return playheadVisible(48, false); }))
            fail("input playhead", "advancing to the end did not highlight the next frame");
        backend.runToFrame(122);
        if (!waitFor([&] {
                return playheadVisible(122, false) && backend.inputModel()->valueAt(121, 3) == -1597
                    && backend.inputModel()->valueAt(0, 3) == -1234;
            }))
            fail("input playhead", "growing the movie did not keep the playhead visible with its input history");
        backend.runToFrame(12345);
        if (!waitFor([&] {
                auto *cell = frameCell(12345, 1);
                auto *number = findItem(cell, [](QQuickItem *item) {
                    return item->property("text").toString() == "12345";
                });
                return playheadVisible(12345, false) && number
                    && sceneRect(cell).contains(sceneRect(number)) && !number->property("truncated").toBool();
            }))
            fail("input playhead", "five-digit frame number did not fit in its visible, highlighted cell");

        const auto hasSlotMarker = [&](int frame, const QString &label) {
            auto *cell = frameCell(frame, 0);
            return findItem(cell, [&](QQuickItem *item) {
                const auto text = item->property("text");
                return text.isValid() && text.toString() == label
                    && (label.isEmpty() || sceneRect(cell).contains(sceneRect(item)));
            }) != nullptr;
        };
        if (!waitFor([&] { return hasSlotMarker(12344, "5, 10") && hasSlotMarker(12345, {}); }))
            fail("savestates", "saved slots did not appear together on the stored frame");

        const auto control = [](QQuickItem *scope, const char *type, const char *label) {
            const QString text = QCoreApplication::translate("Main", label);
            return findItem(scope, [&](QQuickItem *item) {
                return item->inherits(type) && item->property("text").toString() == text;
            });
        };
        auto *runButton = namedItem(window, QLatin1String("runToFrameButton"));
        auto *stateBar = namedItem(window, QLatin1String("editorStateMenuBar"));
        auto *previous = control(editorBar, "QQuickMenuBarItem", "Options");
        const auto follows = [](QQuickItem *item, QQuickItem *previous) {
            return item && previous && (sceneRect(item).top() >= sceneRect(previous).bottom() - 0.6
                || (qAbs(sceneRect(item).top() - sceneRect(previous).top()) <= 0.6
                    && sceneRect(item).left() >= sceneRect(previous).right() - 0.6));
        };
        if (!follows(runButton, previous))
            fail("run-to-frame", "Run was not after Options");
        previous = runButton;
        const auto selectSlot = [&](const char *title, int slot, int frame) {
            auto *button = control(stateBar, "QQuickMenuBarItem", title);
            auto *menu = button ? objectProperty(button, "menu") : nullptr;
            const auto item = [&](const QString &label) {
                return findItem(popupItem(menu), [&](QQuickItem *candidate) {
                    return candidate->inherits("QQuickMenuItem")
                        && candidate->property("text").toString() == label;
                });
            };
            if (!follows(button, previous) || !click(button) || !waitFor([&] { return opened(menu); })
                || menu->property("count").toInt() != 10
                || !item(QCoreApplication::translate("Main", "Slot %1").arg(1))
                || !click(item(QCoreApplication::translate("Main", "Slot %1 (%2)").arg(slot).arg(frame)))
                || !waitFor([&] { return !opened(menu); }))
                fail(QString::fromLatin1(title), "could not select a slot from the editor menu");
            closePopup(menu);
            previous = button;
        };
        selectSlot("Save State", 5, 12344);
        if (!waitFor([&] { return hasSlotMarker(12344, "10") && hasSlotMarker(12345, "5"); }))
            fail("savestates", "overwriting a slot did not move its marker to the playhead");
        selectSlot("Load State", 5, 12345);
        selectSlot("Load Branch", 10, 12344);

        auto *runDialog = window->findChild<QObject *>("runToFrameDialog");
        auto *target = namedItem(window, QLatin1String("runFrameInput"));
        const auto openRun = [&] {
            return click(runButton) && waitFor([&] {
                target = namedItem(window, QLatin1String("runFrameInput"));
                return opened(runDialog) && target && target->hasActiveFocus();
            });
        };
        const auto enterFrame = [&](const QString &text) {
            QKeyEvent input(QEvent::KeyPress, 0, Qt::NoModifier, text);
            QCoreApplication::sendEvent(window, &input);
            return target->property("text").toString() == text;
        };
        const auto dialogButton = [&](const char *label) {
            return control(popupItem(runDialog), "QQuickButton", label);
        };
        const auto runClosed = [&] { return runDialog && !runDialog->property("visible").toBool(); };
        if (!openRun() || !enterFrame("2147483648") || !dialogButton("Run") || dialogButton("Run")->isEnabled()
            || !click(dialogButton("Cancel")) || !waitFor(runClosed)) {
            fail("run-to-frame", "out-of-range frame was not blocked or Cancel did not close the dialog");
            closePopup(runDialog);
        }
        if (!openRun() || !enterFrame("12500")) {
            fail("run-to-frame", "could not enter a target frame in the Run dialog");
        } else {
            capture("run-to-frame", {runDialog});
            if (!click(dialogButton("Run")) || !waitFor([&] {
                    const auto state = backend.state();
                    return runClosed() && state.value("frame").toInt() == 12500
                        && state.value("paused").toBool();
                }))
                fail("run-to-frame", "the playhead did not stop at the entered frame");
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
