local json = require("@luauxtx/serde/json")
local process = require("@luauxtx/process")
local fs = require("@luauxtx/system/fs")
local path = require("@luauxtx/system/path")
local appdata = process.getenv("APPDATA") :: string -- silence, you type error

local configDir = path.join(appdata, "Rixcal")
local configJson = path.join(configDir, "config.json")

local config = {}

config.defaults = {
    sources = {},
    destinations = {},
}
config.configDir = configDir
config.configJson = configJson

function config.read()
    return json.decode(fs.read(configJson):await())
end

function config.readraw()
    return fs.read(configJson):await()
end

function config.write(data)
    fs.write(configJson, json.encode(data)):await()
end

function config.update(callback)
    local data = config.read()
    callback(data)
    config.write(data)
end

return config