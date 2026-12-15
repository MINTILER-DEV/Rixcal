return function()
    local process = require("@luauxtx/process")
    -- local json = require("@luauxtx/serde/json")
    local fs = require("@luauxtx/system/fs")
    local path = require("@luauxtx/system/path")
    local appdata = process.getenv("APPDATA") :: string -- silence the type error!!!
    local config = require("./config")

    local configDir = path.join(appdata, "Rixcal")
    local configJson = path.join(configDir, "config.json")

    if not fs.exists(configDir) then
        fs.mkdir(configDir):await()
    end

    if not fs.exists(configJson) then
        config.write(config.defaults)
    end
end