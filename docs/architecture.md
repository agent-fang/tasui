# TasUI Architecture

## Summary

TasUI is a standalone Qt6/QML frontend for libTAS that communicates solely over a local Unix socket using newline-delimited JSON. Separating protocol contracts, backend discovery, optional game integrations, and compositor adapters keeps TasUI independently testable and able to support multiple libTAS versions.

## Layer Model

Dependencies flow strictly downward from `entry` to `core`:

```mermaid
flowchart TD
    entry["entry: main.cpp, ui_bootstrap.*"] --> facade["facade: backend.*"]
    facade --> adapters["adapters: libtas_locator.*, hktas_observer.*, hyprpreview.*"]
    facade --> protocol["protocol: backend_error.h, protocol_contract.*, inputmodel.*"]
    adapters --> protocol
    entry --> core["core: theme.*, tstranslator.*"]
```

`./bin/arch-check` (implemented in [arch-check.ts](../scripts/arch-check.ts)) enforces this order, rejects circular `#include` graphs, rejects unresolvable local headers, and blocks layer-leaking constants.

| Layer | Files | Responsibility |
| --- | --- | --- |
| `entry` | `src/main.cpp`, `src/ui_bootstrap.*` | Qt/Wayland startup, translator loading, QML root context wiring |
| `facade` | `src/backend.*` | QML-facing session controller, socket lifecycle, `protocol.hello` handshake, capability gating, state polling |
| `adapters` | `src/adapters/libtas_locator.*` | Resolves libTAS binary and runtime library paths (`TASUI_BACKEND`, user-local, `/opt/libtas`, `PATH`) |
| `adapters` | `src/adapters/hktas_observer.*` | Optional Hollow Knight HKTASv1 launch hook and `[HKTAS:*]` stderr observer |
| `adapters` | `src/hyprpreview.*` | Client for the Hyprland `tasui-preview` plugin (`hyprland/compat.hpp` isolates Hyprland API versions) |
| `protocol` | `src/protocol/backend_error.h` | Structured error codes, discriminants, recoverability, and QML-serializable error payload |
| `protocol` | `src/protocol/protocol_contract.*` | Protocol version parsing, `protocol.hello` negotiation, legacy v0 fallback, canonical state normalization, command-to-capability map |
| `protocol` | `src/inputmodel.*` | Frame-by-frame input table model mirrored from backend IPC |
| `core` | `src/theme.*`, `src/tstranslator.*` | Live Omarchy theme watcher and source-keyed `.ts` translator |

## Error Ownership

Expected failures produce `TasUI::Protocol::BackendError` values with a stable machine discriminant (`code`), failing `operation`, human-readable `message`, `recoverable` flag, optional `nextAction`, and structured `details`. `Backend` exposes both `lastError` (structured `QVariantMap`) and `error` (string compatibility mirror).

- Protocol major-version mismatch raises `protocol_incompatible`, halts startup, and preserves that error across the subsequent socket disconnect.
- Commands missing from a versioned backend's advertised capability set fail client-side with `capability_unsupported` before touching the socket.
- Missing libTAS executables raise `process_start_failed` with explicit resolution guidance in `nextAction`.
- Handlers never route error recovery by parsing translated UI strings.

## Multi-Version Strategy

1. **Backend binary discovery:** `resolveLibTasLaunch` resolves `TASUI_BACKEND`, then `<GenericDataLocation>/libtas/usr/bin/libTAS`, then `/opt/libtas/usr/bin/libTAS`, then `libTAS` on `PATH`. Extra compatibility library directories can be passed via `TASUI_LIBTAS_COMPAT_DIRS` (colon-separated).
2. **Runtime protocol negotiation:** On socket connect, `Backend` sends `protocol.hello` (see [protocol.md](protocol.md)). Versioned `1.x` backends advertise exact capabilities; legacy pre-handshake backends fall back cleanly to the v0 profile; incompatible major versions fail explicitly.
3. **Compositor version isolation:** `hyprland/compat.hpp` uses header-based feature detection (`__has_include`) rather than pinning a Hyprland version string.
4. **Independent verification:** `./bin/test` runs architecture checks, translation catalog checks, build, `protocol_compat_test`, `backend_preferences_test`, and QML geometry checks without needing a libTAS source tree.

## Current Deployment & Remaining Scope

- **Official-base patch series (`patches/v1/`):** 4 sequential patches (`0001`–`0004`) against official `clementgallet/libTAS` (`03eabffe`), modifying only `src/program/Makefile.am` (+8 lines) and `src/program/main.cpp` (+22/-1 lines) plus 10 self-contained `IpcBridge*.{h,cpp}` files. `src/library/`, `src/shared/`, `src/program/ramsearch/`, `src/program/lua/`, and `src/program/ui/*.cpp` remain untouched.
- **Default local deployment:** `~/.local/share/libtas/usr/bin/{libTAS,libtas.so}` (with `*.legacy-8eef3f1` backups) and `~/.local/bin/tasui` / `~/.local/opt/tasui-0.1.0/usr/bin/tasui` (with `*.legacy-pre-v1` backups) run the official-base build and decoupled TasUI by default.
- **Unimplemented optional sub-capabilities:** `tools.pointerScan.*` and `src/library/`-side encoding overwrite hooks remain unimplemented on official base and return structured `capability_unsupported` errors. The old 12,654-line `patches/libTAS-typed-ui-ipc.patch` is retained as a deprecated read-only archive (see [patches/README.md](../patches/README.md)).
- **Enforced QML coupling rules:** All 25 `qml-raw-backend-enum` and 2 `qml-raw-tool-rpc` sites have been removed, `Backend::toolRequest()` has been deleted in favor of `Backend::invokeTool()`, and both QML rules are blocking `error` checks in `scripts/arch-check.ts`.
