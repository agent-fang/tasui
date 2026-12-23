#pragma once

// Centralizes every Hyprland internal API difference the preview plugin touches.
// Feature detection is header-based instead of pinning a Hyprland version string, so
// a rebuilt plugin can follow Hyprland without edits outside this file.

#include <hyprland/src/plugins/PluginAPI.hpp>

#if __has_include(<hyprland/src/desktop/view/window/Window.hpp>)
    // Hyprland 0.57+: window backends, presentation state and the split workspace API.
    #define TASUI_HYPR_VIEW_BACKEND_API 1
    #include <hyprland/src/Compositor.hpp>
    #include <hyprland/src/workspace/HLWorkspace.hpp>
    #include <hyprland/src/desktop/state/WindowState.hpp>
    #include <hyprland/src/desktop/state/ViewHitTester.hpp>
    #include <hyprland/src/desktop/view/window/Window.hpp>
    #include <hyprland/src/desktop/view/window/WindowFullscreenPolicy.hpp>
    #include <hyprland/src/desktop/view/window/WindowGroupMembership.hpp>
    #include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
    #include <hyprland/src/layout/LayoutManager.hpp>
    #include <hyprland/src/layout/target/Target.hpp>
    #include <hyprland/src/layout/target/WindowTarget.hpp>
    #include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
    #include <hyprland/src/render/Renderer.hpp>
    #include <hyprland/src/render/pass/RectPassElement.hpp>
    #include <hyprland/src/xwayland/XWayland.hpp>
    #include <hyprland/src/xwayland/XSurface.hpp>
#else
    // Legacy window/workspace layout (Hyprland <= 0.56.x)
    #define TASUI_HYPR_VIEW_BACKEND_API 0
    #include <hyprland/src/Compositor.hpp>
    #include <hyprland/src/desktop/Workspace.hpp>
    #include <hyprland/src/desktop/state/WindowState.hpp>
    #include <hyprland/src/desktop/state/ViewHitTester.hpp>
    #include <hyprland/src/desktop/view/Window.hpp>
    #include <hyprland/src/layout/LayoutManager.hpp>
    #include <hyprland/src/layout/target/Target.hpp>
    #include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
    #include <hyprland/src/render/Renderer.hpp>
    #include <hyprland/src/render/pass/RectPassElement.hpp>
    #include <hyprland/src/xwayland/XSurface.hpp>
#endif

#include <wayland-server-core.h>

#include <string>
#include <string_view>

namespace TasUI::Compat {
using Desktop::View::CWindow;
using Desktop::View::IGeometric;

#if TASUI_HYPR_VIEW_BACKEND_API
using SuppressionState = Desktop::View::SFullscreenRequestSuppression;
#else
struct SuppressionState {
    uint32_t events = 0;
};
#endif

inline bool isX11(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.backend().isX11();
#else
    return window.m_isX11;
#endif
}

inline pid_t pidOf(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.backend().pid();
#else
    return window.getPID();
#endif
}

inline bool mapped(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.mapped();
#else
    return window.m_isMapped;
#endif
}

inline bool overrideRedirect(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.backend().traits().overrideRedirect;
#else
    return window.isX11OverrideRedirect();
#endif
}

inline const std::string &appID(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.metadata().appID();
#else
    return window.m_class;
#endif
}

inline bool pinned(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return static_cast<bool>(window.m_state & Desktop::View::WINDOW_STATE_PINNED);
#else
    return window.m_pinned;
#endif
}

inline void setPinned(CWindow &window, bool value) {
#if TASUI_HYPR_VIEW_BACKEND_API
    if (value)
        window.m_state |= Desktop::View::WINDOW_STATE_PINNED;
    else
        window.m_state &= ~Desktop::View::WINDOW_STATE_PINNED;
#else
    window.m_pinned = value;
#endif
}

inline bool noInitialFocus(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return static_cast<bool>(window.m_state & Desktop::View::WINDOW_STATE_NO_INITIAL_FOCUS);
#else
    return window.m_noInitialFocus;
#endif
}

inline void setNoInitialFocus(CWindow &window, bool value) {
#if TASUI_HYPR_VIEW_BACKEND_API
    if (value)
        window.m_state |= Desktop::View::WINDOW_STATE_NO_INITIAL_FOCUS;
    else
        window.m_state &= ~Desktop::View::WINDOW_STATE_NO_INITIAL_FOCUS;
#else
    window.m_noInitialFocus = value;
#endif
}

inline bool allowedOverFullscreen(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.fullscreenPolicy().allowedOverFullscreen();
#else
    return window.m_allowedOverFullscreen;
#endif
}

inline void setAllowedOverFullscreen(CWindow &window, bool value) {
#if TASUI_HYPR_VIEW_BACKEND_API
    window.fullscreenPolicy().setAllowedOverFullscreen(value);
#else
    window.m_allowedOverFullscreen = value;
#endif
}

inline bool floating(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.isFloating();
#else
    return window.m_isFloating;
#endif
}

inline void setFloatingInitial(CWindow &window, bool value) {
#if TASUI_HYPR_VIEW_BACKEND_API
    if (auto target = window.windowTarget())
        target->setFloatingInitial(value);
#else
    window.m_isFloating = value;
#endif
}

inline bool hasGroup(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.grouping().group() != nullptr;
#else
    return window.m_group != nullptr;
#endif
}

inline uint16_t groupRules(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.grouping().rules();
#else
    return window.m_groupRules;
#endif
}

inline void excludeFromGroups(CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    // GROUP_DENY blocks joining a group; GROUP_BARRED blocks new groups on first map.
    window.grouping().applyRule("barred deny");
#else
    window.m_groupRules = (window.m_groupRules & ~Desktop::View::GROUP_SET) | Desktop::View::GROUP_BARRED | Desktop::View::GROUP_DENY;
#endif
}

inline void restoreGroupRules(CWindow &window, uint16_t rules) {
#if TASUI_HYPR_VIEW_BACKEND_API
    // Current Hyprland exposes only an additive rule setter. The restriction stays
    // for the remaining lifetime of a released window; a new window starts clean.
    (void)window;
    (void)rules;
#else
    window.m_groupRules = rules;
#endif
}

inline SuppressionState snapshotSuppression(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.fullscreenPolicy().requestSuppression();
#else
    return SuppressionState{.events = window.m_suppressedEvents};
#endif
}

inline void applyPreviewSuppression(CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    auto suppression = window.fullscreenPolicy().requestSuppression();
    suppression.fullscreen = true;
    suppression.maximize = true;
    window.fullscreenPolicy().setRequestSuppression(suppression);
    // Request activation is suppressed by the activate() hook while the window is paired.
#else
    window.m_suppressedEvents |= Desktop::View::SUPPRESS_FULLSCREEN | Desktop::View::SUPPRESS_MAXIMIZE | Desktop::View::SUPPRESS_ACTIVATE;
#endif
}

inline void restoreSuppression(CWindow &window, const SuppressionState &saved) {
#if TASUI_HYPR_VIEW_BACKEND_API
    window.fullscreenPolicy().setRequestSuppression(saved);
#else
    constexpr uint32_t mask = Desktop::View::SUPPRESS_FULLSCREEN | Desktop::View::SUPPRESS_MAXIMIZE | Desktop::View::SUPPRESS_ACTIVATE;
    window.m_suppressedEvents = (window.m_suppressedEvents & ~mask) | (saved.events & mask);
#endif
}

#if !TASUI_HYPR_VIEW_BACKEND_API
inline SP<CXWaylandSurface> x11Surface(const CWindow &window) {
    return window.m_xwaylandSurface.lock();
}
#endif

inline uint32_t xidOf(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    if (!isX11(window))
        return 0;
    return static_cast<uint32_t>(window.backend().clientID().id);
#else
    if (!window.m_isX11 || !window.m_xwaylandSurface)
        return 0;
    return window.m_xwaylandSurface->m_xID;
#endif
}

inline bool x11Minimized(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    // Hyprland 0.57 no longer exposes the XWayland surface through CWindow.
    // Iconified clients also send a hidden configure request, which we observe.
    (void)window;
    return false;
#else
    if (auto surface = window.m_xwaylandSurface.lock())
        return surface->m_minimized;
    return false;
#endif
}

inline bool x11HasParent(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.backend().parent() != nullptr || window.backend().traits().transient;
#else
    if (auto surface = window.m_xwaylandSurface.lock())
        return surface->m_parent != nullptr;
    return false;
#endif
}

inline bool x11WantsFocus(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.backend().traits().wantsFocus;
#else
    if (auto surface = window.m_xwaylandSurface.lock())
        return surface->wantsFocus();
    return false;
#endif
}

inline Vector2D rawClientSize(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.backend().reportedSize();
#else
    if (auto surface = window.m_xwaylandSurface.lock())
        return surface->m_geometry.size();
    return {};
#endif
}

inline Vector2D logicalSizeForNative(const CWindow &window, const Vector2D &nativeSize) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.backend().clientToLogical(CBox{{}, nativeSize}, window.m_monitor.lock()).size();
#else
    return window.xwaylandSizeToReal(nativeSize);
#endif
}

inline CBox configureClientBox(const CWindow &window, const CBox &logicalBox) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.backend().logicalToClient(logicalBox, window.m_monitor.lock());
#else
    (void)window;
    return logicalBox;
#endif
}

inline CBox configureLogicalBox(const CWindow &window, const CBox &hookBox, const Vector2D &nativeSize) {
#if TASUI_HYPR_VIEW_BACKEND_API
    (void)window;
    (void)nativeSize;
    return hookBox;
#else
    return CBox{window.xwaylandPositionToReal(hookBox.pos()), window.xwaylandSizeToReal(nativeSize)};
#endif
}

inline Vector2D workspaceRenderOffset(const CWindow &window) {
    if (!window.m_workspace)
        return {};
    return window.m_workspace->m_renderOffset ? window.m_workspace->m_renderOffset->value() : Vector2D{};
}

inline float workspaceAlpha(const CWindow &window) {
    if (!window.m_workspace || !window.m_workspace->m_alpha)
        return 1.F;
    return window.m_workspace->m_alpha->value();
}

inline Vector2D floatingOffset(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.presentation().floatingOffset();
#else
    return window.m_floatingOffset;
#endif
}

inline void updateDecorations(CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    window.presentation().updateDecorations();
#else
    window.updateWindowDecos();
#endif
}

inline float fadeAlpha(const CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    return window.presentation().alphaValue(Desktop::View::WINDOW_ALPHA_FADE);
#else
    return window.alphaValue(Desktop::View::WINDOW_ALPHA_FADE);
#endif
}

inline void setFullscreenAlpha(CWindow &window, float value) {
#if TASUI_HYPR_VIEW_BACKEND_API
    window.presentation().alpha(Desktop::View::WINDOW_ALPHA_FULLSCREEN)->setValueAndWarp(value);
#else
    window.alpha(Desktop::View::WINDOW_ALPHA_FULLSCREEN)->setValueAndWarp(value);
#endif
}

inline void onReleasedSurfaceScale(CWindow &window) {
#if TASUI_HYPR_VIEW_BACKEND_API
    window.updateSurfaceScaleTransformDetails(true);
#else
    window.updateX11SurfaceScale();
#endif
}

inline SP<Layout::CSpace> workspaceSpace(const PHLWORKSPACE &workspace) {
    if (!workspace)
        return nullptr;
#if TASUI_HYPR_VIEW_BACKEND_API
    return workspace->space();
#else
    return workspace->m_space;
#endif
}

// Finds a Hyprland internal function by symbol name and a stable demangled fragment.
// Matching a fragment keeps the lookup independent of typedef spellings and of the
// exact std::chrono demangling that changes between compiler/library revisions.
inline CFunctionHook *installHook(HANDLE handle, std::string_view name, std::string_view demangledFragment, const void *destination) {
    for (const auto &match : HyprlandAPI::findFunctionsByName(handle, std::string{name})) {
        if (match.demangled.find(demangledFragment) == std::string::npos)
            continue;
        auto *hook = HyprlandAPI::createFunctionHook(handle, match.address, destination);
        if (hook && hook->hook())
            return hook;
        if (hook)
            HyprlandAPI::removeFunctionHook(handle, hook);
    }
    return nullptr;
}
} // namespace TasUI::Compat
