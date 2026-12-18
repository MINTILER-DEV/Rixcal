local json = require("@luauxtx/serde/json")
local fs = require("@luauxtx/system/fs")
local path = require("@luauxtx/system/path")
local types = require("../providers/types")
local manifest = {}

local SCHEMA_VERSION = 1

function manifest.write(destData: types.Destination, snapPath, provider: types.Provider, metadata)
    provider.write(destData, path.join(snapPath, "manifest.json"), json.encode({
        version = SCHEMA_VERSION,
        snapshotId = metadata.snapshotId,
        source = metadata.sourceName,
        format = metadata.format,
        createdAt = metadata.createdAt,
        fileCount = metadata.fileCount,
        totalBytes = metadata.totalBytes,
        duration = metadata.duration
    }))
end

function manifest.read(destData: types.Destination, snapPath: string, provider: types.Provider)
    local manifestPath = path.join(snapPath, "manifest.json")
    local metadata = json.decode(provider.read(destData, manifestPath))

    if type(metadata) ~= "table" or metadata.version ~= SCHEMA_VERSION then
        error("Invalid or unsupported manifest.")
    end

    return metadata
end

return manifest