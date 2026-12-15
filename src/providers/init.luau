--!strict
local types = require("./types")
local localProvider = require("./local")

export type Destination = types.Destination
export type Entry = types.Entry
export type Provider = types.Provider

local providers = {}
local registry: { [string]: Provider } = { ["local"] = localProvider }

function providers.canonicalType(kind: string): string
    return if kind == "usb" then "local" else kind
end

function providers.find(kind: string): Provider?
    return registry[providers.canonicalType(kind)]
end

function providers.get(kind: string): Provider
    local provider = providers.find(kind)
    if not provider then
        error("Unsupported destination type: " .. tostring(kind), 0)
    end
    return provider
end

return providers
