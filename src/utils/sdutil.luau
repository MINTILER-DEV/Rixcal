local config = require("../config")

local function getdestination(destName: string)
    local data = config.read()
    local destinations = data.destinations
    if not destinations then
        error("Configuration missing destinations table")
    end
    return destinations[destName]
end
local function getsource(sourceName: string)
    local data = config.read()
    local sources = data.sources
    if not sources then
        error("Configuration missing sources table")
    end
    return sources[sourceName] ~= nil
end

local sdu = {}

function sdu.assertdest(destName: string, errMsg: string?)
    assert(destName, "assertdest requires destName")
    local dest = getdestination(destName)
    if not dest then
        error(errMsg or "Destination '" .. destName .. "' does not exist")
    end
    return dest
end

function sdu.assertsrc(srcName: string, errMsg: string?)
    assert(srcName, "assertsrc requires destName")
    local src = getsource(srcName)
    if not src then
        error(errMsg or "Source '" .. srcName .. "' does not exist")
    end
    return src
end

return sdu