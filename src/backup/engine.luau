
local pretty = require("pretty")
local types = require("../providers/types")
local scanner = require("./scanner")
local engine = {}

local providers = {
    ["local"] = "../providers/local"
}
local formats = {
    directory = "./formats/directory"
}

function engine.backup(sourceName, sourceData, destData, format)
    --[[
    target return structure:
    {
        snapshotId = "...",
        filesCopied = 124,
        bytesCopied = 524288,
        duration = 1.25
    }
    ]]

    local modulePath = providers[destData.type]

    if not modulePath then
        error("Unsupported provider: " .. tostring(destData.type))
    end

    local providerMod = require(modulePath) :: types.Provider
    local status, msg = providerMod.status(destData)
    if status == "Ready" then
        local files = scanner.scan(sourceData.path, sourceData.excludes)
        
        local formatMod = require(formats[format]) :: any -- tryna silence the 'unsupported path' err

        local result = formatMod.backup(
            sourceName,
            files,
            destData,
            providerMod
        )
        
        return result
    else
        error("Provider is not ready")
    end
end

return engine