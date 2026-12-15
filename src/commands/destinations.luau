--!strict
local cli = require("xtcli")
local json = require("@luauxtx/serde/json")
local config = require("../config")
local providers = require("../providers")

type Destination = providers.Destination

local function getDestination(data: { destinations: { [string]: Destination }? }, name: string): Destination
    local destination = data.destinations and data.destinations[name]
    if not destination then
        error("Destination '" .. name .. "' does not exist.", 0)
    end
    return destination
end

local function addDestination(args: cli.Values)
    local data = config.read()
    data.destinations = data.destinations or {}
    local current = data.destinations[args.name]
    if current and not args.force then
        error("Destination already exists. Use --force to overwrite.", 0)
    end

    local destination: Destination = { type = args.type, path = args.path }
    local _, issue = providers.get(destination.type).status(destination)
    if issue then error(issue, 0) end
    if not current or current.type ~= args.type or current.path ~= args.path then
        data.destinations[args.name] = destination
        config.write(data)
    end
    print("Destination added successfully.")
end

local function removeDestination(args: cli.Values)
    config.update(function(data)
        getDestination(data, args.name)
        data.destinations[args.name] = nil
    end)
    print("Destination removed successfully.")
end

local function details(name: string, destination: Destination)
    local kind = providers.canonicalType(destination.type)
    local provider = providers.find(kind)
    local status = if provider then provider.status(destination) else "Unsupported"
    return { name = name, type = kind, path = destination.path, status = status }
end

local function width(value: string): number
    return utf8.len(value) or #value
end

-- Luau's string.format field widths stop at 99, shorter than many paths.
local function column(value: string, size: number): string
    return value .. string.rep(" ", size - width(value) + 2)
end

local function listDestinations(args: cli.Values)
    local destinations: { [string]: Destination } = config.read().destinations or {}
    local names: {string} = {}
    for name in pairs(destinations) do table.insert(names, name) end
    table.sort(names)

    if args.quiet then
        for _, name in ipairs(names) do print(name) end
        return
    end
    if #names == 0 then
        print(if args.json then "{}" else "No destinations registered.")
        return
    end

    local rows = {}
    local nameWidth, typeWidth, pathWidth = #"NAME", #"TYPE", #"PATH"
    for _, name in ipairs(names) do
        local row = details(name, destinations[name])
        rows[name] = row
        nameWidth = math.max(nameWidth, width(name))
        typeWidth = math.max(typeWidth, width(row.type))
        pathWidth = math.max(pathWidth, width(row.path))
    end
    if args.json then
        print(json.encode(rows))
        return
    end

    local function printRow(name: string, kind: string, path: string, status: string)
        print(column(name, nameWidth) .. column(kind, typeWidth) .. column(path, pathWidth) .. status)
    end

    printRow("NAME", "TYPE", "PATH", "STATUS")
    for _, name in ipairs(names) do
        local row = rows[name]
        printRow(name, row.type, row.path, row.status)
    end
    print(string.format("\n%d %s registered", #names, if #names == 1 then "destination" else "destinations"))
end

local function destinationInfo(args: cli.Values)
    local row = details(args.name, getDestination(config.read(), args.name))
    if args.json then
        print(json.encode(row))
        return
    end
    print("Destination: " .. row.name)
    print("")
    print("  Type:    " .. row.type)
    print("  Path:    " .. row.path)
    print("  Status:  " .. row.status)
end

local function testDestination(args: cli.Values)
    local destination = getDestination(config.read(), args.name)
    providers.get(destination.type).test(destination)
    print("Destination '" .. args.name .. "' is accessible and writable.")
end

return function(app: cli.Application)
    local destinations = app:group("destinations", {
        aliases = { "dest" },
        description = "Manage backup destinations",
    })

    local nameArgument: cli.Argument = { name = "name", required = true, description = "Destination name" }

    destinations:command("add", {
        description = "Register a backup destination",
        arguments = {
            nameArgument,
            {
                name = "type", type = "enum", required = true, choices = { "local", "usb" },
                description = "Use local for folders and USB drives",
                transform = providers.canonicalType,
            },
            { name = "path", required = true, description = "Path to the backup destination" },
        },
        flags = {
            force = { alias = "f", type = "boolean", description = "Overwrite an existing destination" },
        },
        execute = addDestination,
    })

    destinations:command("remove", {
        description = "Unregister a destination without deleting any backup files",
        arguments = { nameArgument },
        execute = removeDestination,
    })

    destinations:command("list", {
        description = "List registered destinations and their status",
        flags = {
            json = { alias = "j", type = "boolean", description = "Print destinations as JSON", conflicts = { "quiet" } },
            quiet = { alias = "q", type = "boolean", description = "Print only destination names" },
        },
        execute = listDestinations,
    })

    destinations:command("info", {
        description = "Show a destination's type, path and status",
        arguments = { nameArgument },
        flags = {
            json = { alias = "j", type = "boolean", description = "Print destination details as JSON" },
        },
        execute = destinationInfo,
    })

    destinations:command("test", {
        description = "Write, read back and remove a temporary file to verify a destination",
        arguments = { nameArgument },
        execute = testDestination,
    })
end
