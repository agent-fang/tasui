#include "compat.hpp"

#include <algorithm>
#include <array>
#include <charconv>
#include <cstdint>
#include <cstdio>
#include <iterator>
#include <optional>
#include <stdexcept>
#include <string_view>
#include <unordered_map>
#include <utility>

namespace {
namespace C = TasUI::Compat;
using Desktop::View::CWindow;
using Desktop::View::IGeometric;

constexpr std::string_view commandName = "tasui-preview";
constexpr int syncIntervalMs = 16;
#if !TASUI_HYPR_VIEW_BACKEND_API
constexpr uint64_t previewSuppressions = Desktop::View::SUPPRESS_FULLSCREEN | Desktop::View::SUPPRESS_MAXIMIZE
    | Desktop::View::SUPPRESS_ACTIVATE;
#endif

struct Request {
    uint32_t xid;
    CBox rect;
    PHLWINDOWREF host;
    PHLWINDOWREF game;
    bool controlsActive = false;
};

struct Placement {
    PHLWORKSPACEREF workspace;
    Vector2D position;
};

struct Game {
    PHLWINDOWREF window;
    pid_t hostPid;
    Vector2D nativeSize;
    C::SuppressionState suppression;
    uint16_t originalGroupRules;
    bool originalPin;
    bool originalOverFullscreen;
    bool originalNoInitialFocus;
    bool hiddenByPreview = false;
    bool clientRequestsHide = false;
    std::optional<Placement> placement;
    bool hostFloating = false;
};

HANDLE pluginHandle;
CFunctionHook *sizeHook, *configureHook, *stackHook, *renderHook, *blurHook, *blurNoArgHook, *hitTestHook, *activateHook;
wl_event_source *syncTimer;
#if TASUI_HYPR_VIEW_BACKEND_API
SP<IPC::Socket1::SCommand> commandRegistration;
#else
SP<SHyprCtlCommand> commandRegistration;
#endif
CHyprSignalListener openEarlyListener, openListener, openLateListener, closeListener, destroyListener;
std::unordered_map<pid_t, Request> requests;
std::unordered_map<CWindow *, Game> games;
std::string degradedFeatures = "ok";

uint32_t xidOf(const CWindow &window)
{
    return C::xidOf(window);
}

PHLWINDOW findHost(pid_t pid)
{
    for (const auto &window : Desktop::windowState()->windows()) {
        if (window && C::mapped(*window) && !C::isX11(*window) && C::appID(*window) == "tasui" && C::pidOf(*window) == pid)
            return window;
    }
    return nullptr;
}

PHLWINDOW findGame(uint32_t xid)
{
    for (const auto &window : Desktop::windowState()->windows()) {
        if (window && C::mapped(*window) && C::xidOf(*window) == xid)
            return window;
    }
    return nullptr;
}

const Request *pairedRequest(const PHLWINDOW &window)
{
    if (requests.empty())
        return nullptr;
    const auto request = requests.find(C::pidOf(*window));
    if (request == requests.end() || request->second.host != window)
        return nullptr;
    const auto game = games.find(request->second.game.get());
    if (game == games.end() || !game->second.placement)
        return nullptr;
    return &request->second;
}

const Request *gameRequest(const PHLWINDOW &window)
{
    if (!window || !C::isX11(*window))
        return nullptr;
    const auto game = games.find(window.get());
    if (game == games.end() || !game->second.placement)
        return nullptr;
    const auto request = requests.find(game->second.hostPid);
    return request == requests.end() ? nullptr : &request->second;
}

#if TASUI_HYPR_VIEW_BACKEND_API
void renderWindow(Render::IHyprRenderer *renderer, Render::CRenderContext &ctx, PHLWINDOW window, PHLMONITOR monitor,
                  const Render::SWindowRenderPresentation &presentation, const Time::steady_tp &time,
                  bool decorate, Render::eRenderPassMode mode, bool ignorePosition, bool standalone)
{
    const auto original = reinterpret_cast<void (*)(Render::IHyprRenderer *, Render::CRenderContext &, PHLWINDOW, PHLMONITOR,
        const Render::SWindowRenderPresentation &, const Time::steady_tp &, bool, Render::eRenderPassMode, bool, bool)>(renderHook->m_original);
    if (!standalone && !ignorePosition) {
        // A paired game is drawn once at its host's stack position, not as a floating window.
        if (gameRequest(window))
            return;
        if (mode != Render::RENDER_PASS_POPUP && !C::isX11(*window) && C::appID(*window) == "tasui") {
            if (const auto *request = pairedRequest(window); request && C::mapped(*window) && !window->isHidden() && presentation.alphaVisible) {
                const auto surface = window->getWindowMainSurfaceBox();
                auto box = CBox{surface.pos() + request->rect.pos(), request->rect.size()}.intersection(surface);
                if (!box.empty()) {
                    box.translate(presentation.workspaceOffset + presentation.floatingOffset - monitor->m_position).scale(monitor->m_scale).round();
                    CRectPassElement::SRectData matte{};
                    matte.box = box;
                    matte.color = CHyprColor(0, 0, 0, presentation.fadeAlpha);
                    Render::IHyprRenderer::addPassElement(ctx, makeUnique<CRectPassElement>(matte));
                    const auto game = request->game.lock();
                    if (game && C::mapped(*game) && !game->isHidden()) {
                        auto gamePresentation = game->presentation().renderPresentation();
                        original(renderer, ctx, game, monitor, gamePresentation, time, false, Render::RENDER_PASS_MAIN, false, false);
                    }
                }
            }
        }
    }
    original(renderer, ctx, std::move(window), std::move(monitor), presentation, time, decorate, mode, ignorePosition, standalone);
}
#else
void renderWindow(Render::IHyprRenderer *renderer, PHLWINDOW window, PHLMONITOR monitor,
                  const Time::steady_tp &time, bool decorate, Render::eRenderPassMode mode,
                  bool ignorePosition, bool standalone)
{
    const auto original = reinterpret_cast<void (*)(Render::IHyprRenderer *, PHLWINDOW, PHLMONITOR,
        const Time::steady_tp &, bool, Render::eRenderPassMode, bool, bool)>(renderHook->m_original);
    if (!standalone && !ignorePosition) {
        // A paired game is drawn once at its host's stack position, not as a floating window.
        if (gameRequest(window))
            return;
        if (mode != Render::RENDER_PASS_POPUP && !window->m_isX11 && window->m_class == "tasui") {
            if (const auto *request = pairedRequest(window); request && window->m_isMapped && !window->isHidden()
                && (window->effectiveAlpha() != 0.F || window->alpha().isBeingAnimated())) {
                const auto surface = window->getWindowMainSurfaceBox();
                auto box = CBox{surface.pos() + request->rect.pos(), request->rect.size()}.intersection(surface);
                if (!box.empty()) {
                    const auto workspaceOffset = window->m_pinned ? Vector2D{} : window->m_workspace->m_renderOffset->value();
                    box.translate(workspaceOffset + window->m_floatingOffset - monitor->m_position).scale(monitor->m_scale).round();
                    CRectPassElement::SRectData matte{};
                    matte.box = box;
                    const float workspaceAlpha = window->m_pinned ? 1.F : window->m_workspace->m_alpha->value();
                    matte.color = CHyprColor(0, 0, 0, window->alphaValue(Desktop::View::WINDOW_ALPHA_FADE) * workspaceAlpha);
                    renderer->addPassElement(makeUnique<CRectPassElement>(matte));
                    original(renderer, request->game.lock(), monitor, time, false, Render::RENDER_PASS_MAIN, false, false);
                }
            }
        }
    }
    original(renderer, std::move(window), std::move(monitor), time, decorate, mode, ignorePosition, standalone);
}
#endif

#if TASUI_HYPR_VIEW_BACKEND_API
bool shouldBlur(const CWindow *window, const Render::SWindowRenderPresentation &presentation)
{
    if (window && !C::isX11(*window) && C::appID(*window) == "tasui") {
        const auto self = window->m_self.lock();
        if (self && pairedRequest(self))
            return false;
    }
    return reinterpret_cast<bool (*)(const CWindow *, const Render::SWindowRenderPresentation &)>(blurHook->m_original)(window, presentation);
}

bool shouldBlurNoArgs(const CWindow *window)
{
    if (window && !C::isX11(*window) && C::appID(*window) == "tasui") {
        const auto self = window->m_self.lock();
        if (self && pairedRequest(self))
            return false;
    }
    return reinterpret_cast<bool (*)(const CWindow *)>(blurNoArgHook->m_original)(window);
}
#else
bool shouldBlur(Render::IHyprRenderer *renderer, PHLWINDOW window)
{
    // The transparent viewport reveals an already-composited game, not the desktop.
    if (!window->m_isX11 && window->m_class == "tasui" && pairedRequest(window))
        return false;
    return reinterpret_cast<bool (*)(Render::IHyprRenderer *, PHLWINDOW)>(blurHook->m_original)(renderer, std::move(window));
}
#endif

PHLWINDOW windowAt(const Desktop::CViewHitTester *tester, const Vector2D &pos, uint16_t properties, PHLWINDOW ignore)
{
    const auto original = reinterpret_cast<PHLWINDOW (*)(const Desktop::CViewHitTester *, const Vector2D &,
        uint16_t, PHLWINDOW)>(hitTestHook->m_original);
    auto target = original(tester, pos, properties, ignore);
    if (!target)
        return target;
    const auto *request = gameRequest(target);
    if (!request)
        return target;
    const auto host = request->host.lock();
    if (!host || host == ignore)
        return ignore ? nullptr : original(tester, pos, properties, target);
    if (!ignore) {
        auto above = original(tester, pos, properties, target);
        if (above && above != host)
            return above;
    }
    if (request->controlsActive || host->hasPopupAt(pos))
        return host;
    return target;
}

template<typename T> bool parseInt(std::string_view text, T &value)
{
    const auto [end, error] = std::from_chars(text.data(), text.data() + text.size(), value);
    return error == std::errc{} && end == text.data() + text.size();
}

bool validSize(const Vector2D &size)
{
    return size.x > 1 && size.y > 1;
}

void reportNative(CWindow &window, Game &game, bool force = false)
{
#if TASUI_HYPR_VIEW_BACKEND_API
    // Keep the X11 drawable at its native pixel size while the compositor scales it
    // down to the preview rectangle. configure() converts the logical box through the
    // backend scale, so pass nativeSize / surfaceScale as the logical extent.
    const double scale = window.backend().surfaceScale();
    if (scale <= 0.0)
        return;
    const CBox logicalBox{window.position(IGeometric::GEOMETRIC_GOAL), game.nativeSize / scale};
    window.backend().configure(logicalBox, window.m_monitor.lock(), force);
#else
    const auto surface = C::x11Surface(window);
    if (!surface)
        return;

    const auto width = window.size(IGeometric::GEOMETRIC_GOAL).x;
    if (width > 0)
        window.m_X11SurfaceScaledBy = game.nativeSize.x / width;

    const auto pos = window.realToReportPosition();
    if (!force && window.m_pendingReportedSize == game.nativeSize && window.m_reportedPosition == pos)
        return;

    window.m_pendingReportedSize = game.nativeSize;
    window.m_reportedPosition = pos;
    // Hyprland emits the ICCCM ConfigureNotify for position-only changes. Keeping the
    // X dimensions identical leaves the drawable untouched; real geometry drives rendering.
    surface->configure({pos, game.nativeSize});
#endif
}

void sendWindowSize(CWindow *window, bool force)
{
    if (C::isX11(*window) && !games.empty()) {
        if (const auto it = games.find(window); it != games.end()) {
            reportNative(*window, it->second, force);
            return;
        }
    }
    reinterpret_cast<void (*)(CWindow *, bool)>(sizeHook->m_original)(window, force);
}

void setPreviewHidden(const PHLWINDOW &window, Game &game, bool hidden)
{
    if (hidden && !window->isHidden()) {
        g_pHyprRenderer->damageWindow(window);
        window->setHidden(true);
        game.hiddenByPreview = true;
    } else if (!hidden && game.hiddenByPreview) {
        window->setHidden(false);
        game.hiddenByPreview = false;
        g_pHyprRenderer->damageWindow(window);
    }
}

bool place(const PHLWINDOW &window, const CBox &box)
{
    const auto current = window->geometricBox(IGeometric::GEOMETRIC_CURRENT);
    const auto goal = window->geometricBox(IGeometric::GEOMETRIC_GOAL);
    if (current == box && goal == box)
        return false;
    g_pHyprRenderer->damageWindow(window);
    if (current.pos() != box.pos() || goal.pos() != box.pos())
        window->positionAnimation()->setValueAndWarp(box.pos());
    if (current.size() != box.size() || goal.size() != box.size())
        window->sizeAnimation()->setValueAndWarp(box.size());
    C::updateDecorations(*window);
    g_pHyprRenderer->damageWindow(window);
    return true;
}

void stackAbove(const PHLWINDOW &host, const PHLWINDOW &game)
{
    if (!C::floating(*host) || game->isHidden() || host->isHidden() || game->m_workspace != host->m_workspace)
        return;

    auto &stack = const_cast<std::vector<PHLWINDOW> &>(Desktop::windowState()->windows());
    auto gamePos = std::find(stack.begin(), stack.end(), game);
    auto hostPos = std::find(stack.begin(), stack.end(), host);
    // Both rendering and hit testing use this order. Move only the game, without
    // raising it above unrelated windows that already covered the host.
    if (gamePos < hostPos && hostPos != stack.end()) {
        std::rotate(gamePos, std::next(gamePos), std::next(hostPos));
        g_pHyprRenderer->damageWindow(game);
    }
}

void moveToZ(Desktop::CWindowState *state, PHLWINDOW window, bool top)
{
    reinterpret_cast<void (*)(Desktop::CWindowState *, PHLWINDOW, bool)>(stackHook->m_original)(state, window, top);
    if (!window || requests.empty())
        return;
    for (const auto &[pid, request] : requests) {
        const auto host = request.host.lock();
        const auto game = request.game.lock();
        if (host && game && C::mapped(*host) && C::mapped(*game) && games.contains(game.get()))
            stackAbove(host, game);
    }
}

#if TASUI_HYPR_VIEW_BACKEND_API
void activate(CWindow *window, bool force)
{
    if (!force && window && games.contains(window))
        return;
    reinterpret_cast<void (*)(CWindow *, bool)>(activateHook->m_original)(window, force);
}
#endif

bool moveToHost(const PHLWINDOW &window, const PHLWINDOW &host)
{
    const auto target = window->layoutTarget();
    const auto hostSpace = C::workspaceSpace(host->m_workspace);
    const bool workspaceChanged = target->space() != hostSpace;
    const bool monitorChanged = window->m_monitor != host->m_monitor;
    if (workspaceChanged)
        target->assignToSpace(hostSpace);
    else if (window->m_workspace != host->m_workspace)
        window->moveToWorkspace(host->m_workspace);
    if (window->m_monitor != host->m_monitor) {
        window->m_monitor = host->m_monitor;
        window->updateSurfaceScaleTransformDetails(true);
        window->updateToplevel();
    }
    return workspaceChanged || monitorChanged;
}

void syncGeometry(const PHLWINDOW &host, const PHLWINDOW &window, Game &game, const CBox &requested,
                  bool monitorChanged = false, bool forceConfigure = false)
{
    const auto hostBox = host->getWindowMainSurfaceBox();
    const auto bounds = CBox{hostBox.pos() + requested.pos(), requested.size()}.intersection(hostBox);
    const double scale = std::min(bounds.w / game.nativeSize.x, bounds.h / game.nativeSize.y);
    const Vector2D size = game.nativeSize * scale;
    const bool hidden = host->isHidden() || bounds.empty() || size.x < 5 || size.y < 5
        || game.clientRequestsHide || C::x11Minimized(*window);
    const bool wantPinned = C::pinned(*host) && !hidden;
    if (C::pinned(*window) != wantPinned) {
        g_pHyprRenderer->damageWindow(window);
        C::setPinned(*window, wantPinned);
        g_pHyprRenderer->damageWindow(window);
    }
    setPreviewHidden(window, game, hidden);
    if (hidden) {
        if (forceConfigure)
            reportNative(*window, game, true);
        return;
    }

    const bool changed = place(window, {bounds.middle() - size / 2., size});
    if (changed || monitorChanged || forceConfigure)
        reportNative(*window, game, forceConfigure);
}

#if TASUI_HYPR_VIEW_BACKEND_API
void onConfigureRequest(CWindow *window, const CBox &box)
{
    const auto original = reinterpret_cast<void (*)(CWindow *, const CBox &)>(configureHook->m_original);
#else
void onConfigureRequest(CWindow *window, CBox box)
{
    const auto original = reinterpret_cast<void (*)(CWindow *, CBox)>(configureHook->m_original);
#endif
    const auto it = games.find(window);
    if (it == games.end() || !C::mapped(*window)) {
        original(window, box);
        return;
    }

    auto &game = it->second;
    const auto clientBox = C::configureClientBox(*window, box);
    game.clientRequestsHide = !validSize(clientBox.size());
    if (!game.clientRequestsHide)
        game.nativeSize = clientBox.size();

    const auto gameWindow = game.window.lock();
    if (game.placement) {
        const auto request = requests.find(game.hostPid);
        if (request != requests.end()) {
            if (const auto host = request->second.host.lock()) {
                syncGeometry(host, gameWindow, game, request->second.rect, false, true);
                return;
            }
        }
    } else {
        setPreviewHidden(gameWindow, game, game.clientRequestsHide);
        if (!game.clientRequestsHide) {
            const auto logicalBox = C::configureLogicalBox(*window, box, game.nativeSize);
            gameWindow->layoutTarget()->setPositionGlobal(logicalBox, Layout::TARGET_UPDATE_NO_CLIENT_CONFIGURE);
            gameWindow->finishAnimation();
        }
    }
    reportNative(*window, game, true);
}

void releaseGame(CWindow *key, bool restorePlacement)
{
    auto it = games.find(key);
    if (it == games.end())
        return;

    auto &game = it->second;
    if (auto window = game.window.lock()) {
        C::restoreSuppression(*window, game.suppression);
        C::restoreGroupRules(*window, game.originalGroupRules);
        C::setNoInitialFocus(*window, game.originalNoInitialFocus);
        if (restorePlacement && C::mapped(*window)) {
            const auto target = window->layoutTarget();
            if (game.placement) {
                if (const auto workspace = game.placement->workspace.lock())
                    target->assignToSpace(C::workspaceSpace(workspace));
            }
            // Release as an ordinary floating, native-size window. Retiling here
            // would force another drawable resize whenever the preview is cleared.
            const auto pos = game.placement ? game.placement->position : window->position(IGeometric::GEOMETRIC_GOAL);
            const CBox box{pos, C::logicalSizeForNative(*window, game.nativeSize)};
            target->setPositionGlobal(box);
            window->finishAnimation();
            if (C::pinned(*window) != game.originalPin)
                g_pHyprRenderer->damageWindow(window);
            C::setPinned(*window, game.originalPin);
            C::setAllowedOverFullscreen(*window, game.originalOverFullscreen);
            window->updateFullscreenInputState();
            C::setFullscreenAlpha(*window, window->isBlockedByFullscreen() ? 0.f : 1.f);
            setPreviewHidden(window, game, game.clientRequestsHide);
            reportNative(*window, game);
        } else {
            C::setPinned(*window, game.originalPin);
            C::setAllowedOverFullscreen(*window, game.originalOverFullscreen);
        }
        C::onReleasedSurfaceScale(*window);
    }
    games.erase(it);
}

void clear(pid_t pid)
{
    requests.erase(pid);
    for (auto it = games.begin(); it != games.end();) {
        const auto current = it++;
        if (current->second.hostPid == pid)
            releaseGame(current->first, true);
    }
}

Game &track(const PHLWINDOW &window, pid_t pid)
{
    Game game;
    game.window = window;
    game.hostPid = pid;
    game.nativeSize = C::rawClientSize(*window);
    game.suppression = C::snapshotSuppression(*window);
    game.originalGroupRules = C::groupRules(*window);
    game.originalPin = C::pinned(*window);
    game.originalOverFullscreen = C::allowedOverFullscreen(*window);
    game.originalNoInitialFocus = C::noInitialFocus(*window);
    return games.try_emplace(window.get(), std::move(game)).first->second;
}

bool syncRequest(pid_t pid, Request &request, bool resolve)
{
    auto host = request.host.lock();
    auto window = request.game.lock();
    if (resolve) {
        if (!host)
            request.host = host = findHost(pid);
        if (!window)
            request.game = window = findGame(request.xid);
    }
    if (!host || !C::mapped(*host) || !host->m_workspace || !host->m_monitor || !window || !C::mapped(*window)
        || !C::isX11(*window) || C::overrideRedirect(*window) || C::hasGroup(*window) || !window->layoutTarget()->space()
        || !validSize(C::rawClientSize(*window)))
        return false;

    const auto existing = games.find(window.get());
    if (!resolve && (existing == games.end() || !existing->second.placement))
        return false;
    auto &game = existing == games.end() ? track(window, pid) : existing->second;
    if (game.hostPid != pid)
        return false;

    const bool newPair = !game.placement;
    if (newPair) {
        game.placement = Placement{window->m_workspace, window->position(IGeometric::GEOMETRIC_GOAL)};
        C::excludeFromGroups(*window);
        C::applyPreviewSuppression(*window);
        for (auto it = games.begin(); it != games.end();) {
            const auto current = it++;
            if (current->first != window.get() && current->second.hostPid == pid)
                releaseGame(current->first, true);
        }
    }
    if (Fullscreen::controller()->getFullscreenModes(window).internal != Fullscreen::FSMODE_NONE)
        Fullscreen::controller()->setFullscreenMode(window, Fullscreen::FSMODE_NONE, Fullscreen::FSMODE_NONE);
    const bool wasFloating = C::floating(*window);
    if (!wasFloating)
        g_layoutManager->changeFloatingMode(window->layoutTarget());

    const bool moved = moveToHost(window, host);
    const bool overFullscreen = host->isAllowedOverFullscreen();
    if (C::allowedOverFullscreen(*window) != overFullscreen) {
        C::setAllowedOverFullscreen(*window, overFullscreen);
        window->updateFullscreenInputState();
        C::setFullscreenAlpha(*window, window->isBlockedByFullscreen() ? 0.f : 1.f);
    }
    const bool wasHidden = window->isHidden();
    syncGeometry(host, window, game, request.rect, moved || newPair);
    if (newPair || moved || !wasFloating || (wasHidden && !window->isHidden()) || game.hostFloating != C::floating(*host))
        stackAbove(host, window);
    game.hostFloating = C::floating(*host);
    return true;
}

int tick(void *)
{
    bool active = false;
    for (auto &[pid, request] : requests)
        active |= syncRequest(pid, request, false);
    if (active)
        wl_event_source_timer_update(syncTimer, syncIntervalMs);
    return 0;
}

void onOpenEarly(const PHLWINDOW &window)
{
    const auto xid = xidOf(*window);
    if (!xid || C::overrideRedirect(*window) || !validSize(C::rawClientSize(*window)))
        return;

    pid_t pid = 0;
    for (auto &[candidatePid, request] : requests) {
        if (request.xid == xid) {
            pid = candidatePid;
            request.game = window;
            break;
        }
    }
    if (!pid) {
        if (C::x11HasParent(*window) || !C::x11WantsFocus(*window))
            return;
        const auto env = window->getEnv();
        const auto marker = env.find("TASUI_HOST_PID");
        if (marker == env.end() || !parseInt(marker->second, pid) || pid <= 1 || requests.contains(pid))
            return;
    }
    if (!findHost(pid))
        return;

    track(window, pid);
    // openEarly runs after static rules and before the window enters the layout. Mark it
    // floating and no-focus before mapWindow() uses both flags.
    C::setFloatingInitial(*window, true);
    C::setNoInitialFocus(*window, true);
    C::excludeFromGroups(*window);
    C::applyPreviewSuppression(*window);
}

void onOpen(const PHLWINDOW &window)
{
    // A rule allowing input can clear no-initial-focus between openEarly and open.
    if (games.contains(window.get()))
        C::setNoInitialFocus(*window, true);
}

void onOpenLate(const PHLWINDOW &window)
{
    if (const auto it = games.find(window.get()); it != games.end()) {
        auto &game = it->second;
        C::setNoInitialFocus(*window, game.originalNoInitialFocus);
        if (!game.placement) {
            const auto pos = window->position(IGeometric::GEOMETRIC_GOAL);
            const auto nativeLogical = C::logicalSizeForNative(*window, game.nativeSize);
            window->layoutTarget()->setPositionGlobal(CBox{pos, nativeLogical});
            window->finishAnimation();
        }
    }
    for (auto &[pid, request] : requests) {
        if ((request.xid == xidOf(*window) || (!C::isX11(*window) && C::appID(*window) == "tasui" && C::pidOf(*window) == pid))
            && syncRequest(pid, request, true))
            wl_event_source_timer_update(syncTimer, syncIntervalMs);
    }
}

void onClose(const PHLWINDOW &window)
{
    if (C::isX11(*window)) {
        releaseGame(window.get(), false);
        return;
    }
    const auto request = std::find_if(requests.begin(), requests.end(), [&](const auto &item) { return item.second.host == window; });
    if (request != requests.end())
        clear(request->first);
    else if (C::appID(*window) == "tasui")
        clear(C::pidOf(*window));
}

void onDestroy(const PHLWINDOWREF &window)
{
    releaseGame(window.get(), false);
    const auto request = std::find_if(requests.begin(), requests.end(), [&](const auto &item) { return item.second.host == window; });
    if (request != requests.end())
        clear(request->first);
    std::erase_if(requests, [&](const auto &item) { return item.second.game == window; });
}

std::string handleCommandText(std::string_view input)
{
    constexpr std::string_view separators = " \t\r\n";
    std::array<std::string_view, 8> words;
    std::string_view remaining(input);
    size_t count = 0;
    while (true) {
        const auto start = remaining.find_first_not_of(separators);
        if (start == std::string_view::npos)
            break;
        if (count == words.size())
            return "error: too many arguments";
        remaining.remove_prefix(start);
        const auto end = remaining.find_first_of(separators);
        words[count++] = remaining.substr(0, end);
        if (end == std::string_view::npos)
            break;
        remaining.remove_prefix(end);
    }
    if (count == 0 || words[0] != commandName)
        return "error: unknown command";
    if (count == 2 && words[1] == "version")
        return "2";
    if (count == 2 && words[1] == "status")
        return degradedFeatures;

    pid_t pid = 0;
    if (count == 3 && words[1] == "clear" && parseInt(words[2], pid) && pid > 1) {
        clear(pid);
        return "ok";
    }

    uint32_t xid = 0;
    int x, y, width, height, controlsActive;
    if (count != 8 || !parseInt(words[1], pid) || pid <= 1 || !parseInt(words[2], xid) || !xid || !parseInt(words[3], x)
        || !parseInt(words[4], y) || !parseInt(words[5], width) || !parseInt(words[6], height) || width <= 0 || height <= 0
        || !parseInt(words[7], controlsActive) || (controlsActive != 0 && controlsActive != 1))
        return "error: expected <host-pid> <xid-decimal> <x> <y> <width> <height> <controls-active:0|1>";

    for (const auto &[otherPid, request] : requests) {
        if (pid != otherPid && request.xid == xid)
            return "error: X11 window belongs to another preview";
    }
    const auto window = findGame(xid);
    if (window && (C::overrideRedirect(*window) || C::hasGroup(*window)))
        return "error: game must be an independent X11 toplevel";
    if (window) {
        if (const auto it = games.find(window.get()); it != games.end() && it->second.hostPid != pid)
            return "error: X11 window belongs to another TasUI process";
    }

    if (const auto old = requests.find(pid); old != requests.end() && old->second.xid != xid) {
        if (const auto oldWindow = old->second.game.lock())
            releaseGame(oldWindow.get(), true);
        requests.erase(old);
    }
    Request fresh;
    fresh.xid = xid;
    fresh.game = window;
    auto &request = requests.try_emplace(pid, std::move(fresh)).first->second;
    request.rect = {static_cast<double>(x), static_cast<double>(y), static_cast<double>(width), static_cast<double>(height)};
    request.controlsActive = controlsActive != 0;
    if (!syncRequest(pid, request, true))
        return "pending";
    wl_event_source_timer_update(syncTimer, syncIntervalMs);
    return "ok";
}

#if TASUI_HYPR_VIEW_BACKEND_API
IPC::Socket1::SResponse handleSocket1(const IPC::Socket1::SRequest &request)
{
    return IPC::Socket1::SResponse(handleCommandText(request.command));
}
#else
std::string handleLegacyCommand(eHyprCtlOutputFormat, std::string input)
{
    return handleCommandText(input);
}
#endif

CFunctionHook *installHook(std::string_view name, std::string_view demangledFragment, const void *destination)
{
    return C::installHook(pluginHandle, name, demangledFragment, destination);
}

void recordDegraded(std::string_view feature)
{
    if (degradedFeatures == "ok")
        degradedFeatures = "missing:";
    else
        degradedFeatures += ",";
    degradedFeatures += feature;
}

void unload()
{
    if (commandRegistration) {
        HyprlandAPI::unregisterHyprCtlCommand(pluginHandle, commandRegistration);
        commandRegistration.reset();
    }
    if (syncTimer) {
        wl_event_source_remove(syncTimer);
        syncTimer = nullptr;
    }
    openEarlyListener.reset();
    openListener.reset();
    openLateListener.reset();
    closeListener.reset();
    destroyListener.reset();
    requests.clear();
    while (!games.empty())
        releaseGame(games.begin()->first, true);
    for (auto **hook : {&sizeHook, &configureHook, &stackHook, &renderHook, &blurHook, &blurNoArgHook, &hitTestHook, &activateHook}) {
        if (*hook) {
            HyprlandAPI::removeFunctionHook(pluginHandle, *hook);
            *hook = nullptr;
        }
    }
}
} // namespace

APICALL EXPORT std::string PLUGIN_API_VERSION()
{
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle)
{
    if (std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("TasUI preview: rebuild against the running Hyprland version");
    pluginHandle = handle;
    try {
        renderHook = installHook("renderWindow", "Render::IHyprRenderer::renderWindow(", reinterpret_cast<const void *>(&renderWindow));
        hitTestHook = installHook("windowAt", "Desktop::CViewHitTester::windowAt(", reinterpret_cast<const void *>(&windowAt));
        if (!renderHook || !hitTestHook)
            throw std::runtime_error("TasUI preview: required Hyprland hooks are unavailable");
#if TASUI_HYPR_VIEW_BACKEND_API
        sizeHook = installHook("sendWindowSize", "Desktop::View::CWindow::sendWindowSize(", reinterpret_cast<const void *>(&sendWindowSize));
        if (!sizeHook)
            recordDegraded("sendWindowSize");
        configureHook = installHook("onConfigureRequest", "Desktop::View::CWindow::onConfigureRequest(", reinterpret_cast<const void *>(&onConfigureRequest));
        if (!configureHook)
            recordDegraded("onConfigureRequest");
        stackHook = installHook("moveToZ", "Desktop::CWindowState::moveToZ(", reinterpret_cast<const void *>(&moveToZ));
        if (!stackHook)
            recordDegraded("moveToZ");
        blurHook = installHook("shouldBlur", "Desktop::View::CWindow::shouldBlur(Render::SWindowRenderPresentation const&)",
                               reinterpret_cast<const void *>(&shouldBlur));
        if (!blurHook)
            recordDegraded("shouldBlur");
        blurNoArgHook = installHook("shouldBlur", "Desktop::View::CWindow::shouldBlur() const", reinterpret_cast<const void *>(&shouldBlurNoArgs));
        activateHook = installHook("activate", "Desktop::View::CWindow::activate(", reinterpret_cast<const void *>(&activate));
        if (!activateHook)
            recordDegraded("activate");
#else
        sizeHook = installHook("sendWindowSize", "Desktop::View::CWindow::sendWindowSize(bool)", reinterpret_cast<const void *>(&sendWindowSize));
        configureHook = installHook("onX11ConfigureRequest", "Desktop::View::CWindow::onX11ConfigureRequest(Hyprutils::Math::CBox)",
                                    reinterpret_cast<const void *>(&onConfigureRequest));
        stackHook = installHook("moveToZ", "Desktop::CWindowState::moveToZ(Hyprutils::Memory::CSharedPointer<Desktop::View::CWindow>, bool)",
                                reinterpret_cast<const void *>(&moveToZ));
        blurHook = installHook("shouldBlur", "Render::IHyprRenderer::shouldBlur(Hyprutils::Memory::CSharedPointer<Desktop::View::CWindow>)",
                               reinterpret_cast<const void *>(&shouldBlur));
        if (!sizeHook || !configureHook || !stackHook)
            throw std::runtime_error("TasUI preview: required Hyprland hooks are unavailable");
#endif
        syncTimer = wl_event_loop_add_timer(g_pCompositor->m_wlEventLoop, &tick, nullptr);
        if (!syncTimer)
            throw std::runtime_error("TasUI preview: cannot create geometry timer");
        auto &events = Event::bus()->m_events.window;
        openEarlyListener = events.openEarly.listen(onOpenEarly);
        openListener = events.open.listen(onOpen);
        openLateListener = events.openLate.listen(onOpenLate);
        closeListener = events.close.listen(onClose);
        destroyListener = events.destroy.listen(onDestroy);
#if TASUI_HYPR_VIEW_BACKEND_API
        commandRegistration = HyprlandAPI::registerHyprCtlCommand(handle, IPC::Socket1::SCommand{
            .name = std::string(commandName),
            .match = IPC::Socket1::COMMAND_MATCH_PREFIX,
            .handler = handleSocket1,
        });
#else
        commandRegistration = HyprlandAPI::registerHyprCtlCommand(handle, SHyprCtlCommand{std::string(commandName), false, handleLegacyCommand});
#endif
        if (!commandRegistration)
            throw std::runtime_error("TasUI preview: cannot register hyprctl command");
    } catch (...) {
        unload();
        throw;
    }
    return {"tasui-preview", "Composite libTAS XWayland windows inside TasUI", "TasUI contributors", "2"};
}

APICALL EXPORT void PLUGIN_EXIT()
{
    unload();
}
