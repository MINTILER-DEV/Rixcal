--!strict
local cli = require("xtcli")
local fs = require("@luauxtx/system/fs")
local json = require("@luauxtx/serde/json")
local xtglob = require("xtglob")
local config = require("../config")

local function addSource(args: cli.Values)
    config.update(function(data)
        if data.sources[args.name] and not args.force then
            error("Source already exists. Use --force to overwrite.", 0)
        end
        data.sources[args.name] = { path = args.path, excludes = {} }
    end)
    print("Source added successfully.")
end

local function removeSource(args: cli.Values)
    config.update(function(data)
        if data.sources[args.name] then
            data.sources[args.name] = nil
        else
            error("Source to remove does not exist.")
        end
    end)
    print("Source removed successfully.")
end

local function excludeInSource(args: cli.Values)
    config.update(function(data)
        local source = data.sources[args.name]

        if not source then
            error("Source does not exist.")
        end

        source.exclusions = source.exclusions or {}

        if table.find(source.exclusions, args.pattern) then
            error("Pattern is already excluded.")
        end

        table.insert(source.exclusions, args.pattern)
    end)
    print("Source exclusions updated successfully.")
end

local function includeInSource(args: cli.Values)
    config.update(function(data)
        local source = data.sources[args.name]

        if not source then
            error("Source does not exist.")
        end

        local exclusions = source.exclusions or {}
        local index = table.find(exclusions, args.pattern)

        if not index then
            error("Exclusion pattern does not exist.")
        end

        table.remove(exclusions, index)
    end)
    print("Source exclusions updated successfully.")
end

local function sourceInfo(args: cli.Values)
    local sources = config.read().sources or {}
    local source = sources[args.name]
    if not source then
        error("Source '" .. args.name .. "' does not exist.", 0)
    end

    local status = if fs.exists(source.path) then "Ready" else "Missing"
    local exclusions: {string} = source.exclusions or {}
    if args.json then
        print(json.encode({
            name = args.name,
            path = source.path,
            status = status,
            exclusions = exclusions,
        }))
        return
    end

    print("Source: " .. args.name)
    print("")
    print("  Path:        " .. source.path)
    print("  Status:      " .. status)
    print(string.format("  Exclusions:  %d %s", #exclusions, if #exclusions == 1 then "pattern" else "patterns"))
    if #exclusions > 0 then
        print("\nExcluded patterns:")
        for _, pattern in ipairs(exclusions) do
            print("  " .. pattern)
        end
    end
end

local function listSources(args: cli.Values)
    local sources: { [string]: { path: string } } = config.read().sources
    if args.quiet then
        for name in pairs(sources) do
            print(name)
        end
    elseif args.json then
        print(json.encode(sources))
    else
        print(string.format("%-20s %-45s %s", "NAME", "PATH", "STATUS"))
        for name, source in pairs(sources) do
            local status = if fs.exists(source.path) then "Ready" else "Missing"
            print(string.format("%-20s %-45s %s", name, source.path, status))
        end
    end
end

return function(app: cli.Application)
    local sources = app:group("sources", {
        aliases = { "src" },
        description = "Manage backup sources",
    })

    sources:command("add", {
        description = "Register a backup source",
        arguments = {
            { name = "name", required = true, description = "Source name" },
            {
                name = "path",
                required = true,
                description = "Source path",
                validate = function(path)
                    return fs.exists(path), "Source path does not exist."
                end,
            },
        },
        flags = {
            force = { alias = "f", type = "boolean", description = "Overwrite an existing source" },
        },
        execute = addSource,
    })

    sources:command("list", {
        description = "List registered sources and their status",
        flags = {
            json = { alias = "j", type = "boolean", description = "Print sources as JSON" },
            quiet = { alias = "q", type = "boolean", description = "Print only source names" },
        },
        execute = listSources,
    })

    sources:command("info", {
        description = "Show a source's path, status and excluded patterns",
        arguments = {
            { name = "name", required = true, description = "Source name" },
        },
        flags = {
            json = { alias = "j", type = "boolean", description = "Print source details as JSON" },
        },
        execute = sourceInfo,
    })

    sources:command("remove", {
        description = "Remove a registered backup source",
        arguments = {
            { name = "name", required = true, description = "Source name" },
        },
        execute = removeSource,
    })

    sources:command("exclude", {
        description = "Exclude patterns from a source",
        arguments = {
            { name = "name", required = true, description = "Source name" },
            {
                name = "pattern",
                required = true,
                description = "Pattern to match",
                validate = xtglob.validate
            },
        },
        execute = excludeInSource,
    })

    sources:command("include", {
        description = "Include patterns in a source",
        arguments = {
            { name = "name", required = true, description = "Source name" },
            {
                name = "pattern",
                required = true,
                description = "Pattern to match",
                validate = xtglob.validate
            },
        },
        execute = includeInSource,
    })
end
