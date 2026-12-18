local path = require("@luauxtx/system/path")
local manifest = require("../backup/manifest")
local pretty = require("pretty")
local types = require("../providers/types")
local providerget = require("../utils/providerget")
local sdutil = require("../utils/sdutil")
local cli = require("xtcli")

local function listSnapshots(args: cli.Values)
    sdutil.assertsrc(args.source)
    ---

    local destData = sdutil.assertdest(args.dest)
    local provider = providerget(destData.type) :: types.Provider

    local entries = provider.list(destData, args.source)
    
    table.sort(entries, function(a: {[string]: any}, b: {[string]: any})
        return a.name > b.name
    end)

    local fmt = "%-10s %-22s %-11s %7s %12s"

    print(string.format(fmt, "ID", "CREATED (UTC)", "FORMAT", "FILES", "SIZE"))

    for _, entry in ipairs(entries) do
        if not entry.isDirectory then continue end
        local timestamp: any, id: any = -- ik these are strings i just hate type errors
            entry.name:match("^(%d%d%d%d%-%d%d%-%d%d_%d%d%-%d%d%-%d%d)_(.+)$")

        if not timestamp or not id then continue end
        
        local ok, metadata = pcall(
            manifest.read, destData, entry.relativePath, provider
        )

        if not ok then
            print(string.format(fmt, id:sub(1, 8), timestamp, "Unverified", "-", "-"))
            continue
        end

        print(string.format(
            fmt,
            id:sub(1, 8),
            timestamp,
            metadata.format,
            tostring(metadata.fileCount),
            string.format("%.2f MB", metadata.totalBytes / 1e6)
        ))
    end
end

return function(app: cli.Application)
    local snapshots = app:group("snapshots", {
        aliases = {"snap"},
        description = "Manage backup snapshots"
    })

    snapshots:command("list", {
        description = "List snapshots in a backup destination",
        arguments = {
            {
                name = "source",
                required = true,
                description = "Backup source"
            }
        },
        flags = {
            dest = { alias = "d", type = "string", description = "Destination name", required = true }
        },
        execute = listSnapshots
    })
end