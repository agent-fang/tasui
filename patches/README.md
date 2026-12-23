# libTAS Backend Patches

This directory separates the clean official-base IPC bridge from the archived legacy patch bundle.

## Recommended: Modular Official-Base Bridge (`patches/v1/`)

- **Upstream baseline:** `https://github.com/clementgallet/libTAS.git` (`master`, verified at `03eabffe`, 2026-10-27).
- **Patches (apply sequentially with `git apply` or `bin/build-libTAS`):**
  1. `0001-Add-minimal-TasUI-v1-IPC-bridge-ipc.patch` (34 KB) — `protocol.hello` v1.0, `state`, `session.*`, `control.*`, `movie.*`, `markers.*`
  2. `0002-Add-modular-IPC-adapters-for-editor-config-inputs-an.patch` (86 KB) — `IpcBridgeEditor`, `IpcBridgeConfig`, `IpcBridgeInputs`, `IpcBridgeTools`
  3. `0003-Fix-headless-IPC-launch-blocking-widget-sync-and-exp.patch` — disables hidden modal dialogs (`context.interactive = false`, `allow_downloads = 0` when unset), syncs `MainWindow` widgets before launch, swaps `elapsed`/`real` mapping fix, and returns explicit errors on launch failure
  4. `0004-Avoid-SIGFPE-from-uninitialized-MemScanner-value_typ.patch` — initializes `MemScanner::value_type_size` and guards `scan_count()` against integer divide-by-zero before the first memory scan
- **Upstream touch surface:** only 2 existing files (`src/program/Makefile.am` +8 lines, `src/program/main.cpp` +20/-1 lines) plus 10 self-contained new adapter files (`IpcBridge*.{h,cpp}`).
- **Untouched subsystems:** `src/library/` (`libtas.so`), `src/shared/`, `src/program/ramsearch/`, `src/program/lua/`, `src/program/ui/`, and `configure.ac`.
- **Dependencies added:** none (uses POSIX `AF_UNIX` + `Qt5Core` `QSocketNotifier` and `QJsonDocument`).
- **Advertised `protocol.hello` v1.0 capabilities:** `core.state`, `core.control`, `core.frameStep`, `movie.lifecycle`, `movie.settings`, `movie.annotations`, `encode.config`, `executable.options`, `settings.runtime`, `settings.movie`, `settings.paths`, `inputs.editor`, `inputs.mapping`, `editor.changeLog`, `editor.events`, `markers`, `controller.inputs`, `tools.memory` (hex/ramWatch/ramSearch basics), `tools.lua`, `tools.trace`, `tools.gameInfo`.
- **Honest gaps on official base:** `tools.pointerScan.*` and `src/library/`-side encoding overwrite hooks remain unimplemented and return structured `capability_unsupported` errors instead of patching libTAS internals.

Build against any compatible official libTAS checkout:

```sh
bin/build-libTAS /path/to/libTAS
```

## Archived Legacy Bundle (`patches/libTAS-typed-ui-ipc.patch`) — DEPRECATED

- **Size:** 12,654 lines (concatenated multi-stage diff with 10 files patched multiple times).
- **Status:** deprecated read-only archive. Pinned to the unpushed local interim commit `8eef3f194c6092fc4cc7f269aed9455e82fd148b` (absent from official `clementgallet/libTAS`).
- Use `bin/build-libTAS --legacy /path/to/8eef3f1-libTAS` only when reproducing that historical build.

## Coupling Rules for Future Patches

1. Keep `libTAS` `master` tracking unmodified upstream `clementgallet/libTAS`.
2. Add external frontend capabilities behind modular `IpcBridge*` adapters using `protocol.hello` capability flags.
3. Never modify `src/library/` or `src/shared/` solely for UI convenience.
4. Keep every patch single-purpose (`git format-patch`) and verify sequential `git apply --check` on upstream `master`.
