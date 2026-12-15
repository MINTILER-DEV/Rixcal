--!strict
local cli = require("xtcli")
local process = require("@luauxtx/process")
local initialize = require("./init")
local registerConfig = require("./commands/config")
local registerSources = require("./commands/sources")
local registerDestinations = require("./commands/destinations")
local registerBackup = require("./commands/backup")

local app = cli.new({
    name = "rixcal",
    version = "0.1.0",
    description = "Automated backup manager",
})

registerSources(app)
registerConfig(app)
registerDestinations(app)
registerBackup(app)

app:before(initialize)

if not app:run({...}) then
    process.exit(1)
end
