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
| `test(destination)` | Atomically creates a unique probe, verifies its contents and removes it. |
| `mkdir(destination, relativePath)` | Creates missing directories. An existing directory is fine. |
| `upload(destination, relativePath, sourcePath)` | Copies one local file into storage, creating its parent directories. |
| `download(destination, relativePath, outputPath)` | Copies one stored file to a local path, creating its parent directories. |
| `write(destination, relativePath, contents)` | Creates missing parent directories and atomically publishes a string without overwriting an existing entry. |
| `read(destination, relativePath)` | Reads a stored UTF-8 text file, such as a snapshot manifest. Use `download` for binary or large files. |
| `exists(destination, relativePath)` | Returns a boolean. A missing entry returns `false`. An unavailable destination raises an error. |
| `list(destination, relativePath)` | Returns immediate children sorted by name. Each entry has `name`, `relativePath`, `isFile`, `isDirectory`, and `size` in bytes. Directory size excludes the contents of child files. |
| `remove(destination, relativePath, recursive?)` | Removes a file or empty directory. Only an explicit boolean `true` authorizes recursive deletion. |

Removing a **registration** with `rixcal destinations remove` only changes configuration. It never calls the storage deletion method.

## Local storage safety and limitations

- Storage paths accept both separators. Returned paths use `/`. Absolute paths, drive-relative paths, parent components, alternate data streams, and invalid Windows names are rejected. Only `mkdir`, `list`, and `exists` accept the root (`""` or `"."`). The caller chooses the separate local source and restore paths.
- The original `status` reports directory availability. A `Ready` result alone does not establish write access or link safety. The write probe and storage operations reject reparse points, including junctions and symbolic links. Listing checks immediate children. Recursive removal checks the whole subtree before deleting anything.
- Transfers use native `fs.copy` into a unique staging directory next to the output. The provider checks byte length and publishes via a same-volume, no-replace move. An existing output fails even if another writer creates it during the copy. Keep source files stable during copying. A length check cannot detect same-size edits.
- Cleanup after errors is best effort. A disconnect or process interruption can leave empty parents or a `.rixcal-transfer-*` directory. If cleanup fails after publication, the final file may already exist. Recursive removal can also partially complete on I/O failure.
- Rixcal requires a LuauXTX build with the native filesystem additions from commit `27bbeee`. The provider uses `fs.checkPath` for component checks, `fs.lstat` for file metadata, and one `fs.readDir` call with `metadata = true` and `followSymlinks = false` for each directory listing. Older runtimes report the provider as unavailable. The provider launches no subprocesses.
- Text writes and probes use `fs.write` with `atomic = true` and `overwrite = false`. File transfers use `fs.rename` with `overwrite = false`. These options protect against another writer creating the output after validation.
- Path checks and filesystem operations are separate. Use directories protected against untrusted concurrent changes. A process that swaps directories for links between calls can race these checks.

## Tests

Run from the Rixcal root on Windows.

```powershell
luauxtx tests/providers.luau
luauxtx tests/management.luau
```

The suite blocks process execution by the provider. Its Windows test fixtures use PowerShell to create a junction, compute reference SHA-256 hashes and find an unassigned drive letter. Tests also cover manifest reads and writes, competing writers, interrupted transfers, missing destinations and a 100-entry listing without individual child stat calls. File symlink tests run when Windows grants permission to create them.
