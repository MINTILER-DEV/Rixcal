local fs = require("@luauxtx/system/fs")
local pathlib = require("@luauxtx/system/path")
local xtglob = require("xtglob")
-- local pretty = require("pretty")

local scanner = {}

local function scanRecursive(path, exclusions: {xtglob.Pattern}, items, rootpath)
    for _, item in ipairs(fs.readDir(path):await()) do
        local newpath = pathlib.absolute(pathlib.join(path, item))
        local relativePath = pathlib.relative(rootpath, newpath)
        local stats = fs.stat(newpath):await()

        local matches = false
        for _, compiledPattern in pairs(exclusions) do
            if compiledPattern:match(relativePath)
                or (stats.isDirectory and compiledPattern:match(relativePath .. "/")) then
                matches = true
                break
            end
        end

        if matches then
            continue
        end

        if stats.isFile then
            table.insert(items, {
                path = newpath,
                relativePath = relativePath,
                size = stats.size
            })
        elseif stats.isDirectory then
            scanRecursive(newpath, exclusions, items, rootpath)
        end
    end
end

function scanner.scan(path: string, exclusions: {string}?)
    local rootpath = pathlib.absolute(path)
    local items = {}
    local compiled = {}

    for _, pattern in ipairs(exclusions or {}) do
        table.insert(compiled, xtglob.compile(pattern))
    end

    scanRecursive(rootpath, compiled, items, rootpath)

    return items
end

return scanner