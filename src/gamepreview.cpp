#include "gamepreview.h"

#include <QAbstractNativeEventFilter>
#include <QGuiApplication>
#include <QPlatformSurfaceEvent>
#include <QWindow>

#include <xcb/composite.h>
#include <xcb/damage.h>
#include <xcb/xcb_renderutil.h>

#include <cstdlib>
#include <memory>

template<typename T> using XcbReply = std::unique_ptr<T, decltype(&std::free)>;
template<typename T> static XcbReply<T> reply(T *value)
{
    return XcbReply<T>(value, &std::free);
}

namespace {
constexpr char pointerRectAtom[] = "_TASUI_PREVIEW_RECT";

class GamePreview final : public QWindow, private QAbstractNativeEventFilter
{
public:
    ~GamePreview() override { detach(); }

    bool attach(xcb_window_t game)
    {
        auto *app = qobject_cast<QGuiApplication *>(QCoreApplication::instance());
        auto *x11 = app ? app->nativeInterface<QNativeInterface::QX11Application>() : nullptr;
        if (!x11)
            return false;
        connection = x11->connection();
        const auto *composite = xcb_get_extension_data(connection, &xcb_composite_id);
        const auto *damageExtension = xcb_get_extension_data(connection, &xcb_damage_id);
        if (!composite->present || !damageExtension->present)
            return false;
        damageEvent = damageExtension->first_event + XCB_DAMAGE_NOTIFY;
        const auto compositeCookie = xcb_composite_query_version(connection, 0, 4);
        const auto damageCookie = xcb_damage_query_version(connection, 1, 1);
        const auto compositeVersion = reply(xcb_composite_query_version_reply(connection, compositeCookie, nullptr));
        const auto damageVersion = reply(xcb_damage_query_version_reply(connection, damageCookie, nullptr));
        if (!compositeVersion || (compositeVersion->major_version == 0 && compositeVersion->minor_version < 2)
            || !damageVersion)
            return false;

        host = static_cast<xcb_window_t>(winId());
        const auto gameGeometry = xcb_get_geometry(connection, game);
        const auto gameAttributes = xcb_get_window_attributes(connection, game);
        const auto hostAttributes = xcb_get_window_attributes(connection, host);
        const auto formatsCookie = xcb_render_query_pict_formats(connection);
        const auto pointerRectCookie = xcb_intern_atom(connection, false, sizeof(pointerRectAtom) - 1, pointerRectAtom);
        const auto geometry = reply(xcb_get_geometry_reply(connection, gameGeometry, nullptr));
        const auto gameAttrs = reply(xcb_get_window_attributes_reply(connection, gameAttributes, nullptr));
        const auto hostAttrs = reply(xcb_get_window_attributes_reply(connection, hostAttributes, nullptr));
        const auto formats = reply(xcb_render_query_pict_formats_reply(connection, formatsCookie, nullptr));
        const auto pointerRect = reply(xcb_intern_atom_reply(connection, pointerRectCookie, nullptr));
        if (!geometry || !gameAttrs || !hostAttrs || !formats || !pointerRect)
            return false;
        const auto *srcFormat = xcb_render_util_find_visual_format(formats.get(), gameAttrs->visual);
        const auto *dstFormat = xcb_render_util_find_visual_format(formats.get(), hostAttrs->visual);
        if (!srcFormat || !dstFormat)
            return false;
        sourceFormat = srcFormat->format;
        pointerRectProperty = pointerRect->atom;
        root = geometry->root;
        const auto positionCookie = xcb_translate_coordinates(connection, game, root, 0, 0);
        const auto position = reply(xcb_translate_coordinates_reply(connection, positionCookie, nullptr));
        if (!position)
            return false;
        originalX = position->dst_x;
        originalY = position->dst_y;

        const uint32_t mask = hostAttrs->your_event_mask | XCB_EVENT_MASK_SUBSTRUCTURE_NOTIFY;
        if (!checked(xcb_change_window_attributes_checked(connection, host, XCB_CW_EVENT_MASK, &mask))
            || !checked(xcb_change_save_set_checked(connection, XCB_SET_MODE_INSERT, game)))
            return false;
        if (!checked(xcb_reparent_window_checked(connection, game, host, 0, 0))) {
            checked(xcb_change_save_set_checked(connection, XCB_SET_MODE_DELETE, game));
            return false;
        }
        child = game;
        // Keep the game drawable in its own pixel space; only the preview scales.
        if (!checked(xcb_composite_redirect_window_checked(connection, child, XCB_COMPOSITE_REDIRECT_MANUAL)))
            return false;
        redirected = true;
        const xcb_render_picture_t picture = xcb_generate_id(connection);
        if (!checked(xcb_render_create_picture_checked(connection, picture, host, dstFormat->format, 0, nullptr)))
            return false;
        destination = picture;
        const xcb_damage_damage_t id = xcb_generate_id(connection);
        if (!checked(xcb_damage_create_checked(connection, id, child, XCB_DAMAGE_REPORT_LEVEL_NON_EMPTY)))
            return false;
        damage = id;
        const xcb_window_t input = xcb_generate_id(connection);
        const uint32_t inputMask = XCB_EVENT_MASK_BUTTON_PRESS;
        if (!checked(xcb_create_window_checked(connection, 0, input, host, 0, 0, 1, 1, 0,
                                                XCB_WINDOW_CLASS_INPUT_ONLY, XCB_COPY_FROM_PARENT,
                                                XCB_CW_EVENT_MASK, &inputMask)))
            return false;
        inputRegion = input;
        xcb_map_window(connection, child);
        xcb_flush(connection);
        app->installNativeEventFilter(this);
        app->installEventFilter(this);
        return true;
    }

protected:
    bool event(QEvent *event) override
    {
        if (event->type() == QEvent::PlatformSurface
            && static_cast<QPlatformSurfaceEvent *>(event)->surfaceEventType()
                   == QPlatformSurfaceEvent::SurfaceAboutToBeDestroyed)
            detach();
        return QWindow::event(event);
    }

    void exposeEvent(QExposeEvent *) override
    {
        if (!isExposed()) {
            releaseSource();
            return;
        }
        updateDestination();
    }

    void resizeEvent(QResizeEvent *) override { updateDestination(); }

private:
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if (childFocused && watched == parent() && event->type() == QEvent::MouseButtonPress) {
            childFocused = false;
            xcb_set_input_focus(connection, XCB_INPUT_FOCUS_PARENT, static_cast<xcb_window_t>(parent()->winId()),
                                XCB_CURRENT_TIME);
            xcb_flush(connection);
        }
        return false;
    }

    bool checked(xcb_void_cookie_t cookie)
    {
        return !reply(xcb_request_check(connection, cookie));
    }

    void releaseSource()
    {
        if (source) {
            xcb_render_free_picture(connection, source);
            xcb_free_pixmap(connection, pixmap);
            source = XCB_NONE;
            pixmap = XCB_NONE;
        }
    }

    void detach()
    {
        if (!child)
            return;
        QCoreApplication::instance()->removeNativeEventFilter(this);
        QCoreApplication::instance()->removeEventFilter(this);
        releaseSource();
        if (inputRegion) {
            xcb_destroy_window(connection, inputRegion);
            inputRegion = XCB_WINDOW_NONE;
        }
        if (childFocused) {
            childFocused = false;
            xcb_set_input_focus(connection, XCB_INPUT_FOCUS_PARENT, host, XCB_CURRENT_TIME);
        }
        if (destination)
            xcb_render_free_picture(connection, destination);
        if (damage)
            checked(xcb_damage_destroy_checked(connection, damage));
        // The save set also preserves the foreign window if the X connection dies.
        const auto cookie = xcb_query_tree(connection, child);
        const auto tree = reply(xcb_query_tree_reply(connection, cookie, nullptr));
        if (tree) {
            xcb_delete_property(connection, child, pointerRectProperty);
            if (redirected)
                checked(xcb_composite_unredirect_window_checked(connection, child, XCB_COMPOSITE_REDIRECT_MANUAL));
            if (tree->parent == host)
                checked(xcb_reparent_window_checked(connection, child, root, originalX, originalY));
            checked(xcb_change_save_set_checked(connection, XCB_SET_MODE_DELETE, child));
        }
        child = XCB_WINDOW_NONE;
    }

    bool acquireSource()
    {
        const xcb_pixmap_t id = xcb_generate_id(connection);
        if (!checked(xcb_composite_name_window_pixmap_checked(connection, child, id)))
            return false;
        const auto cookie = xcb_get_geometry(connection, id);
        const auto geometry = reply(xcb_get_geometry_reply(connection, cookie, nullptr));
        const auto picture = xcb_generate_id(connection);
        if (!geometry || !checked(xcb_render_create_picture_checked(connection, picture, id, sourceFormat, 0, nullptr))) {
            xcb_free_pixmap(connection, id);
            return false;
        }
        pixmap = id;
        source = picture;
        sourceWidth = geometry->width;
        sourceHeight = geometry->height;
        xcb_render_set_picture_filter(connection, source, 8, "bilinear", 0, nullptr);
        updateTransform();
        return true;
    }

    void updateDestination()
    {
        if (!child || !isExposed())
            return;
        const auto cookie = xcb_get_geometry(connection, host);
        const auto geometry = reply(xcb_get_geometry_reply(connection, cookie, nullptr));
        if (!geometry)
            return;
        viewWidth = geometry->width;
        viewHeight = geometry->height;
        repaintBars = true;
        if (source)
            updateTransform();
        paint();
    }

    void updateTransform()
    {
        const QSize fitted = QSize(sourceWidth, sourceHeight).scaled(viewWidth, viewHeight, Qt::KeepAspectRatio);
        targetWidth = qMax(1, fitted.width());
        targetHeight = qMax(1, fitted.height());
        const auto fixed = [](int n, int d) { return static_cast<xcb_render_fixed_t>((static_cast<int64_t>(n) << 16) / d); };
        xcb_render_set_picture_transform(connection, source, xcb_render_transform_t{
            fixed(sourceWidth, targetWidth), 0, 0,
            0, fixed(sourceHeight, targetHeight), 0,
            0, 0, 1 << 16
        });
        repaintBars = true;
        updateInputRegion();
    }

    void updateInputRegion()
    {
        if (!inputRegion)
            return;
        const int32_t x = (viewWidth - targetWidth) / 2;
        const int32_t y = (viewHeight - targetHeight) / 2;
        const uint32_t values[] = {static_cast<uint32_t>(x), static_cast<uint32_t>(y),
                                  targetWidth, targetHeight, XCB_STACK_MODE_ABOVE};
        xcb_configure_window(connection, inputRegion,
                             XCB_CONFIG_WINDOW_X | XCB_CONFIG_WINDOW_Y | XCB_CONFIG_WINDOW_WIDTH
                                 | XCB_CONFIG_WINDOW_HEIGHT | XCB_CONFIG_WINDOW_STACK_MODE, values);
        xcb_map_window(connection, inputRegion);
        // libTAS polls the pointer in game-local pixels. Publish the inverse
        // transform so recording still sees the original game coordinates.
        const int32_t rect[] = {x - childX, y - childY, targetWidth, targetHeight, sourceWidth, sourceHeight};
        xcb_change_property(connection, XCB_PROP_MODE_REPLACE, child, pointerRectProperty,
                            XCB_ATOM_INTEGER, 32, 6, rect);
    }

    void paint()
    {
        if (!isExposed() || !viewWidth || !viewHeight || (!source && !acquireSource()))
            return;
        xcb_damage_subtract(connection, damage, XCB_NONE, XCB_NONE);
        const int16_t x = (viewWidth - targetWidth) / 2;
        const int16_t y = (viewHeight - targetHeight) / 2;
        if (repaintBars) {
            const uint16_t horizontal = static_cast<uint16_t>(viewWidth - x - targetWidth);
            const uint16_t vertical = static_cast<uint16_t>(viewHeight - y - targetHeight);
            const xcb_rectangle_t bars[] = {
                {0, 0, static_cast<uint16_t>(x), viewHeight},
                {static_cast<int16_t>(x + targetWidth), 0, horizontal, viewHeight},
                {x, 0, targetWidth, static_cast<uint16_t>(y)},
                {x, static_cast<int16_t>(y + targetHeight), targetWidth, vertical}
            };
            xcb_render_fill_rectangles(connection, XCB_RENDER_PICT_OP_SRC, destination, {0, 0, 0, 0xffff}, 4, bars);
            repaintBars = false;
        }
        xcb_render_composite(connection, XCB_RENDER_PICT_OP_SRC, source, XCB_NONE, destination,
                             0, 0, 0, 0, x, y, targetWidth, targetHeight);
        xcb_flush(connection);
    }

    bool nativeEventFilter(const QByteArray &type, void *message, qintptr *) override
    {
        if (type != "xcb_generic_event_t")
            return false;
        const auto *event = static_cast<const xcb_generic_event_t *>(message);
        const int response = event->response_type & 0x7f;
        if (response == damageEvent) {
            const auto *notification = reinterpret_cast<const xcb_damage_notify_event_t *>(event);
            if (notification->damage == damage) {
                paint();
                return true;
            }
        } else if (response == XCB_CONFIGURE_NOTIFY) {
            const auto *notification = reinterpret_cast<const xcb_configure_notify_event_t *>(event);
            if (notification->window == child) {
                const bool moved = childX != notification->x || childY != notification->y;
                childX = notification->x;
                childY = notification->y;
                if (notification->width != sourceWidth || notification->height != sourceHeight) {
                    releaseSource();
                    paint();
                } else if (source && moved) {
                    updateInputRegion();
                    xcb_flush(connection);
                }
            }
        } else if (response == XCB_MAP_NOTIFY) {
            const auto *notification = reinterpret_cast<const xcb_map_notify_event_t *>(event);
            if (notification->window == child)
                paint();
        } else if (response == XCB_BUTTON_PRESS) {
            const auto *button = reinterpret_cast<const xcb_button_press_event_t *>(event);
            if (button->event == inputRegion) {
                xcb_set_input_focus(connection, XCB_INPUT_FOCUS_PARENT, child, button->time);
                xcb_flush(connection);
                childFocused = true;
                return true;
            }
        }
        return false;
    }

    xcb_connection_t *connection = nullptr;
    xcb_window_t host = XCB_WINDOW_NONE;
    xcb_window_t child = XCB_WINDOW_NONE;
    xcb_window_t root = XCB_WINDOW_NONE;
    xcb_window_t inputRegion = XCB_WINDOW_NONE;
    xcb_atom_t pointerRectProperty = XCB_ATOM_NONE;
    xcb_render_pictformat_t sourceFormat = XCB_NONE;
    xcb_render_picture_t source = XCB_NONE;
    xcb_render_picture_t destination = XCB_NONE;
    xcb_pixmap_t pixmap = XCB_NONE;
    xcb_damage_damage_t damage = XCB_NONE;
    int damageEvent = 0;
    bool redirected = false;
    bool childFocused = false;
    bool repaintBars = true;
    int16_t childX = 0;
    int16_t childY = 0;
    int16_t originalX = 0;
    int16_t originalY = 0;
    uint16_t sourceWidth = 0;
    uint16_t sourceHeight = 0;
    uint16_t viewWidth = 0;
    uint16_t viewHeight = 0;
    uint16_t targetWidth = 0;
    uint16_t targetHeight = 0;
};
}

QWindow *createGamePreview(quint32 id)
{
    auto preview = std::make_unique<GamePreview>();
    return preview->attach(id) ? preview.release() : nullptr;
}
