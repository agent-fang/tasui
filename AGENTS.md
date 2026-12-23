# TasUI Agent Instructions

## Language Choice
- Runtime GUI (`src/`) uses **C++17 / Qt6 / QML** because Qt Quick, Wayland client integration, and the existing `.pro` build require native Qt/C++.
- The Hyprland preview plugin (`hyprland/`) uses **C++23** because Hyprland plugin ABI headers require it.
- Repository tooling and architecture gates (`scripts/*.ts`) use **zero-dependency TypeScript** executed directly by Node (`>=22.18`).

## Architecture Boundary Gate
- Layer order (top -> bottom, strictly unidirectional): `entry -> facade -> adapters -> protocol -> core`
  - `entry`: `src/main.cpp`, `src/ui_bootstrap.*`
  - `facade`: `src/backend.*`
  - `adapters`: `src/adapters/*`, `src/hyprpreview.*`
  - `protocol`: `src/protocol/*`, `src/inputmodel.*`
  - `core`: `src/theme.*`, `src/tstranslator.*`
- Run `./bin/arch-check` after modifying code under `src/` or adding source files.
- Never weaken `scripts/arch-check.ts` to bypass a violation; refactor the dependency instead.
- Never put hardcoded libTAS install paths, pinned commit SHAs, raw `SessionStatus` integer literals, or game-specific HKTAS logic into `src/protocol/` or `src/backend.*`.

## libTAS Independence
- Keep TasUI independent of any single libTAS revision.
- Protocol contracts live in `docs/protocol.md` and `src/protocol/`.
- Compatibility across libTAS versions uses `protocol.hello` version/capability negotiation with explicit fallback to the legacy unversioned v0 profile (`patches/libTAS-typed-ui-ipc.patch`).
- Keep backend changes minimal and isolated in `patches/v1/` against official upstream `clementgallet/libTAS` (see `patches/README.md`); never modify `src/library/` or `src/shared/` solely for UI convenience.
- Run `./bin/test` without requiring `LIBTAS_SOURCE` for routine changes. Use `LIBTAS_SOURCE=/path/to/libTAS ./bin/test --require-libtas` only when auditing the legacy pinned patch.
