local providers = {
    ["local"] = "../providers/local"
}

return function(pvname: string)
    local pvpath = providers[pvname]
    if not pvpath then
        error("Provider '" .. pvname .. "' does not exist")
    end
    return require(pvpath) :: any
end