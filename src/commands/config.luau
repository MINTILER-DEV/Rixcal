--!strict
local cli = require("xtcli")
local fs = require("@luauxtx/system/fs")
local pretty = require("pretty")
local config = require("../config")

return function(app: cli.Application)
    local group = app:group("config", {
        description = "Manage Rixcal configuration",
    })

    group:command("show", {
        description = "Display the current configuration",
        flags = {
            raw = { alias = "r", type = "boolean", description = "Print the original JSON" },
        },
        execute = function(args)
            if args.raw then
                print(config.readraw())
            else
                pretty.print(config.read())
            end
        end,
    })

    group:command("reset", {
        description = "Restore defaults and clear registered sources",
        execute = function()
            config.write(config.defaults)
            print("Successfully reset config.")
        end,
    })

    group:command("delete", {
        description = "Delete the Rixcal configuration directory and its contents",
        execute = function()
            fs.remove(config.configDir, true):await()
            print("Successfully deleted config.")
        end,
    })
end
