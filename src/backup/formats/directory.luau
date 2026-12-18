local uuid = require("@luauxtx/crypto/uuid")
local manifest = require("../manifest")
local types = require("../../providers/types")
local os = require("@luauxtx/system/os")
local path = require("@luauxtx/system/path")
local directory = {}

function directory.backup(sourceName, files, destData, providerMod: types.Provider)
    local timestamp = os.date("!%Y-%m-%d_%H-%M-%S", os.time())
    local snapshotId = timestamp .. "_" .. uuid.v4()

    local snapPath = path.join(sourceName, snapshotId)

    providerMod.mkdir(destData, snapPath)

    local filesCopied = 0
    local bytesCopied = 0
    
    local t = os.time()

    for _, file: any in ipairs(files) do
        local targetPath = path.join(snapPath, "files", file.relativePath)

        providerMod.upload(destData, targetPath, file.path)
        filesCopied += 1
        bytesCopied += file.size
    end

    local duration = os.time() - t

    manifest.write(destData, snapPath, providerMod, {
        snapshotId = snapshotId,
        source = sourceName,
        format = "directory",
        createdAt = os.time(),
        fileCount = filesCopied,
        totalBytes = bytesCopied,
        duration = duration
    })

    return {
        snapshotId = snapshotId,
        filesCopied = filesCopied,
        bytesCopied = bytesCopied,
        duration = duration
    }
end

return directory