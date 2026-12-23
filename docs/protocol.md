# TasUI Backend IPC Protocol (v1)

## Transport & Framing

- Local Unix domain stream socket passed to the backend via `--ipc <socket-path>`.
- UTF-8, newline-delimited JSON objects (one message per line).
- Request envelope:
  ```json
  { "id": 1, "cmd": "<namespace.action>", "...args": "..." }
  ```
- Response envelope:
  ```json
  { "id": 1, "ok": true, "result": {} }
  ```
  Error responses may use either a legacy string or a structured object:
  ```json
  {
    "id": 1,
    "ok": false,
    "error": {
      "code": "capability_unsupported",
      "message": "Lua tools are disabled in this build",
      "recoverable": true,
      "nextAction": "Rebuild backend with Lua support.",
      "details": {}
    }
  }
  ```
- Unsolicited server events omit `id` and carry `"event"`: `screenshot`, `alert`, `paused`.

## Handshake (`protocol.hello`)

Immediately after connecting, TasUI sends:

```json
{
  "id": 1,
  "cmd": "protocol.hello",
  "client": "tasui",
  "clientVersion": "0.1.0",
  "supportedMajor": 1
}
```

A versioned backend replies:

```json
{
  "id": 1,
  "ok": true,
  "result": {
    "protocolVersion": "1.0",
    "backendName": "libTAS",
    "backendVersion": "1.4.x",
    "capabilities": ["core.state", "core.control", "core.frameStep"]
  }
}
```

Compatibility rules (implemented in `src/protocol/protocol_contract.cpp`):

| Response | TasUI behavior |
| --- | --- |
| `ok: false` (unknown command) | Falls back to legacy unversioned `0.0` profile with all v0 capabilities assumed |
| `ok: true` without `protocolVersion` | Falls back to legacy unversioned `0.0` profile |
| `protocolVersion` major `== 1` | Accepted; minor bumps are forward-compatible; omitted `capabilities` defaults to the v0 set |
| `protocolVersion` major `!= 1` or invalid syntax | Rejected with `BackendErrorCode::ProtocolIncompatible`; session launch stops and socket closes |

## Canonical State Fields

`TasUI::Protocol::normalizeState` preserves all backend fields (including unknown future extensions) and attaches canonical string names:

- `status`: `0` -> `inactive`, `1` -> `starting`, `2` -> `active`, `3` -> `quitting`, other -> `unknown` (written to `statusName`)
- `recording`: `0` -> `none`, `1` -> `recording`, `2` -> `playback`, other -> `unknown` (written to `recordingName`)

## Capabilities & Commands

Core commands (`protocol.hello`, `state`, `session.*`) require no capability flag. All other commands map to a capability in `capabilityForCommand()`:

| Capability | Commands |
| --- | --- |
| `core.control` | `control.attach`, `control.autoRestart`, `control.encode`, `control.fastforward`, `control.fastforwardMode`, `control.fastforwardRender`, `control.forceStop`, `control.load`, `control.loadBranch`, `control.pause`, `control.pauseAtFrame`, `control.save`, `control.screenshot`, `control.seek`, `control.setRealtime`, `control.speed`, `control.start`, `control.stop`, `input.mouseRelative` |
| `core.frameStep` | `control.runToFrame` |
| `movie.lifecycle` | `movie.author`, `movie.export`, `movie.initial`, `movie.open`, `movie.recording`, `movie.save`, `movie.skipSettings` |
| `movie.settings` | `movie.settings.get`, `movie.settings.set` |
| `movie.annotations` | `movie.annotations.get`, `movie.annotations.set` |
| `encode.config` | `encode.config.default`, `encode.config.get`, `encode.config.set` |
| `executable.options` | `executable.options.get`, `executable.options.set` |
| `settings.runtime` | `settings.runtime.get`, `settings.runtime.set` |
| `settings.movie` | `settings.movie.get`, `settings.movie.set` |
| `settings.paths` | `settings.paths.get`, `settings.paths.set` |
| `inputs.editor` | `inputs.available`, `inputs.addColumn`, `inputs.addKey`, `inputs.flag`, `inputs.meta`, `inputs.range`, `inputs.set`, `editor.column`, `editor.frames`, `editor.key`, `editor.options`, `editor.redo`, `editor.setVisible`, `editor.undo` |
| `inputs.mapping` | `inputs.mapping.get`, `inputs.mapping.set` |
| `editor.changeLog` | `editor.changeLog.get`, `editor.changeLog.goto` |
| `editor.events` | `editor.events.get`, `editor.events.set` |
| `markers` | `markers.add`, `markers.list`, `markers.remove` |
| `controller.inputs` | `controller.inputs.getAll`, `controller.inputs.set`, `controller.inputs.setVisible` |
| `tools.memory` | `tools.ramSearch.*`, `tools.ramWatch.*`, `tools.ramWatchEdit.*`, `tools.pointerScan.*`, `tools.hex.*` |
| `tools.lua` | `tools.lua.*` |
| `tools.trace` | `tools.trace.*` |
| `tools.gameInfo` | `tools.gameInfo` |

## Adapting a New libTAS Version

1. Implement `--ipc <socket>` and `protocol.hello` returning `"protocolVersion": "1.0"` and the exact subset of capabilities the backend build supports.
2. Add or reuse compatibility env paths via `TASUI_BACKEND` and `TASUI_LIBTAS_COMPAT_DIRS` (no TasUI rebuild required).
3. Run `tests/protocol_compat_test` against the mock or live socket to verify handshake, capability gating, and error propagation.
4. Keep any backend-specific patches in a versioned backend repo/fork rather than embedding revision-pinned SHAs in TasUI `src/`.
