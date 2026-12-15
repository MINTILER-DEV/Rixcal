local config = require("../config")
local cli = require("xtcli")
local engine = require("../backup/engine")

local supportedFormats = {
    directory = true
}

return function(app: cli.Application)
    app:command("backup", {
        arguments = {
            {
                name = "source",
                description = "Source name",
                required = false
            }
        },
        flags = {
            dest = { alias = "d", type = "string", description = "Destination name", required = true },
            format = { alias = "f", type = "string", description = "Backup format", default = "directory" },
            all = { type = "boolean", description = "Backup all registered sources" },
            ["dry-run"] = { type = "boolean", description = "Preview what would be backed up" },
        },
        execute = function(args: cli.Values)
            local data = config.read()

            if not args.source then error("Must provide source name") end
            if not args.dest then error("Must provide destination") end

            if not data.sources[args.source] then
                error("No source with this name exists.")
            end
            if not data.destinations[args.dest] then
                error("No destination with this name exists.")
            end
            if not supportedFormats[args.format] then
                error("Format is not supported.")
            end

            if args["dry-run"] or args.all then
                error("Flag(s) not implemented.")
            end

            -- pass to backup engine here
            local result = engine.backup(
                args.source,
                data.sources[args.source],
                data.destinations[args.dest],
                args.format
            )

            print("\nBackup completed successfully.\n")

            local fmt = "  %-15s %s"

            print(string.format(fmt, "Source:", args.source))
            print(string.format(fmt, "Destination:", args.dest))
            print(string.format(fmt, "Files copied:", tostring(result.filesCopied)))
            print(string.format(fmt, "Transferred:", string.format("%.2f MB", result.bytesCopied / 1e6)))
            print(string.format(fmt, "Duration:", tostring(result.duration) .. "s"))
            print(string.format(fmt, "Snapshot:", result.snapshotId))
        end
    })
end