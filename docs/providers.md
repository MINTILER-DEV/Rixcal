# Rixcal storage providers

A provider moves files and manages entries under a configured destination. It has no knowledge of backup formats. The registry in `src/providers/init.luau` exports the `Destination`, `Entry`, and `Provider` types. Both local folders and USB drives use `local`. The registry also accepts the existing `usb` alias.

From a module in `src/backup/`, use the configured destination record directly.

```luau
--!strict
local providers = require("../providers")
local config = require("../config")

local destination: providers.Destination = assert(config.read().destinations.USB)
local storage = providers.get(destination.type)
storage.upload(destination, "example/src/main.luau", "src/main.luau")

for _, entry in ipairs(storage.list(destination, "example/src")) do
    print(entry.relativePath, entry.size)
end

storage.download(destination, "example/src/main.luau", "restored/main.luau")
```

The example assumes a registered destination named `USB` and unused output paths. Calls await filesystem promises internally. Use `pcall` to handle errors. `providers.get(kind)` raises an error for unknown types. `providers.find(kind)` returns `nil` so the CLI can still display unsupported configurations.

## Contract

`destination` is a record with `type` and `path` strings. The configured directory must already exist. The local module also accepts a plain path for its original `status` and `test` calls.

| Call | Result |
| --- | --- |
| `status(destination)` | Returns a status string and optional problem description. Reads metadata only. |
| `test(destination)` | Creates a private temporary directory, writes and verifies a probe, then cleans up. |
| `mkdir(destination, relativePath)` | Creates missing directories. An existing directory is fine. |
| `upload(destination, relativePath, sourcePath)` | Copies one local file into storage, creating its parent directories. |
| `download(destination, relativePath, outputPath)` | Copies one stored file to a local path, creating its parent directories. |
| `exists(destination, relativePath)` | Returns a boolean. A missing entry returns `false`. An unavailable destination raises an error. |
| `list(destination, relativePath)` | Returns immediate children sorted by name. Each entry has `name`, `relativePath`, `isFile`, `isDirectory`, and `size` in bytes. Directory size excludes the contents of child files. |
| `remove(destination, relativePath, recursive?)` | Removes a file or empty directory. Only an explicit boolean `true` authorizes recursive deletion. |

Removing a **registration** with `rixcal destinations remove` only changes configuration. It never calls the storage deletion method.

## Local storage safety and limitations

- Storage paths accept both separators. Returned paths use `/`. Absolute paths, drive-relative paths, parent components, alternate data streams, and invalid Windows names are rejected. Only `mkdir`, `list`, and `exists` accept the root (`""` or `"."`). The caller chooses the separate local source and restore paths.
- The original `status` reports directory availability. A `Ready` result alone does not establish write access or link safety. The write probe and storage operations reject reparse points, including junctions and symbolic links. Listing checks immediate children. Recursive removal checks the whole subtree before deleting anything.
- Transfers use native `fs.copy` into a unique staging directory next to the output. The provider checks byte length and publishes via a same-volume, no-replace move. An existing output fails even if another writer creates it during the copy. Keep source files stable during copying. A length check cannot detect same-size edits.
- Cleanup after errors is best effort. A disconnect or process interruption can leave empty parents or a `.rixcal-transfer-*` directory. If cleanup fails after publication, the final file may already exist. Recursive removal can also partially complete on I/O failure.
- Rixcal targets Windows. LuauXTX's `fs.stat` follows links and `fs.rename` can replace files. The provider uses Windows PowerShell and .NET through `process.exec` for reparse checks and no-replace moves. These calls block while the helper runs and require process execution permission. If the helper cannot run, the operation fails. Windows PowerShell path-length limits may apply.
- Path checks and filesystem operations are separate. LuauXTX lacks handle-relative, no-follow operations. Use directories protected against untrusted concurrent changes. A process that swaps directories for links during an operation can race these checks.

## Tests

Run from the Rixcal root on Windows.

```powershell
luauxtx tests/providers.luau
luauxtx tests/management.luau
```

The provider suite uses a temporary destination, checks SHA-256 hashes of a binary round trip, exercises junctions, and simulates transfer failures and a competing writer. It renames the destination to simulate a missing folder and checks an unassigned drive letter when available. File symlink tests run when Windows grants permission to create them.
