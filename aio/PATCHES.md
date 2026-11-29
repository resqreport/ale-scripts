# Local patches to AIO

AIO is third-party code by Rochet2: https://github.com/Rochet2/AIO, licence GPL-2.0 (see `LICENSE` in this folder).
Installed from commit `087e279` (2025-07-15), folder `AIO_Server/`.

Re-apply these patches whenever AIO is updated.

## 1. `.aio` commands GM-only (2026-11-29)

**Why:** the server-side `.aio` sub-commands `trace`, `debug`, `pcall` and `printio` toggle **server-wide** AIO
settings, and upstream has no permission check. Any player could switch off AIO's error protection (`pcall`) or
flood the log (`printio`).

**Change** in `AIO.lua`, in the server `OnCommand` handler, directly after the `'aio'` prefix check:

```lua
if player and player:GetGMRank() < 2 then
    return
end
```

Players below GM rank 2 then get the core's normal "no such command" reply. The console (`player == nil`) keeps working.
