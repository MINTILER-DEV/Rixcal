--!strict
-- Run from the project root with luauxtx tests/management.luau.
local fs = require("@luauxtx/system/fs")
local process = require("@luauxtx/process")
local json = require("@luauxtx/serde/json")
local uuid = require("@luauxtx/crypto/uuid")

local temp = assert(process.getenv("TEMP") or process.getenv("TMPDIR"), "A temporary directory is required")
local root = temp .. "/rixcal-check-" .. uuid.v4()
local file = root .. "/Rixcal/config.json"
local folder = root .. "/backup folder " .. string.rep("x", 48)
local backup = folder .. "/existing.bak"
local count = 0

local function run(code: number, ...: string): string
    local argv = { "src/main.luau", "--", ... }
    local result = process.exec(process.argv[1], argv, { env = { APPDATA = root } })
    local output = result.stdout:gsub("\r\n", "\n"):gsub("\n$", "")
    assert(result.code == code, table.concat(argv, " ") .. "\n" .. output .. result.stderr)
    count += 1
    return output
end

local function contains(output: string, part: string)
    assert(output:find(part, 1, true), "Expected " .. part .. " in " .. output)
end

local function checks()
    fs.mkdir(folder):await()
    fs.write(backup, "keep this backup"):await()
    contains(run(0, "help", "dest", "test"), "test <name>")
    contains(run(1, "src", "info"), "Missing required argument")
    assert(not fs.exists(file))

    -- Emulate a configuration created before the destinations field existed.
    fs.mkdir(root .. "/Rixcal"):await()
    fs.write(file, json.encode({ sources = { Project = { path = folder } } })):await()
    local original = fs.read(file):await()
    contains(run(0, "destinations", "list"), "No destinations")
    assert(run(0, "dest", "list", "-q") == "")
    assert(run(0, "dest", "list", "--json") == "{}")
    contains(run(1, "sources", "info", "absent"), "does not exist")
    contains(run(0, "sources", "info", "Project"), "0 patterns")
    local source = json.decode(run(0, "src", "info", "Project", "-j"))
    assert(source.status == "Ready" and source.path == folder and #source.exclusions == 0)
    for _, command in ipairs({"remove", "info", "test"}) do
        contains(run(1, "dest", command, "absent"), "does not exist")
    end
    assert(fs.read(file):await() == original)

    run(0, "sources", "exclude", "Project", "node_modules/")
    run(0, "sources", "exclude", "Project", "**/*.log")
    local summary = run(0, "src", "info", "Project")
    contains(summary, "2 patterns")
    contains(summary, "node_modules/\n  **/*.log")
    assert(json.decode(run(0, "sources", "info", "Project", "--json")).exclusions[2] == "**/*.log")
    run(0, "src", "include", "Project", "**/*.log")
    contains(run(0, "src", "info", "Project"), "1 pattern")
    run(0, "src", "include", "Project", "node_modules/")
    contains(run(0, "src", "info", "Project"), "0 patterns")

    run(0, "destinations", "add", "Project", "usb", folder)
    run(0, "dest", "add", "OtherFolder", "local", root)
    local registered = fs.read(file):await()
    contains(run(1, "dest", "add", "Project", "local", root), "--force")
    contains(run(1, "dest", "add", "Bad", "local", backup), "not a directory")
    contains(run(0, "dest", "list"), "2 destinations registered")
    assert(run(0, "dest", "list", "--quiet") == "OtherFolder\nProject")
    local rows = json.decode(run(0, "destinations", "list", "-j"))
    assert(rows.Project.path == folder and rows.Project.type == "local" and rows.OtherFolder.status == "Ready")
    contains(run(0, "destinations", "info", "Project"), "Destination: Project")
    local info = json.decode(run(0, "dest", "info", "Project", "--json"))
    assert(info.name == "Project" and info.type == "local" and info.path == folder and info.status == "Ready")
    contains(run(0, "dest", "test", "Project"), "writable")
    assert(#fs.readDir(folder):await() == 1 and fs.read(backup):await() == "keep this backup")

    fs.rename(folder, root .. "/offline"):await()
    contains(run(0, "sources", "info", "Project"), "Missing")
    assert(json.decode(run(0, "dest", "info", "Project", "-j")).status == "Missing")
    contains(run(1, "destinations", "test", "Project"), "does not exist")
    assert(not fs.exists(folder) and fs.read(file):await() == registered)

    run(0, "destinations", "remove", "Project")
    local data = json.decode(fs.read(file):await())
    assert(data.sources.Project and not data.destinations.Project and data.destinations.OtherFolder)
    contains(run(0, "dest", "list"), "1 destination registered")
    run(0, "dest", "remove", "OtherFolder")
    assert(fs.read(root .. "/offline/existing.bak"):await() == "keep this backup")
end

fs.mkdir(root, false):await()
local ok, reason = pcall(checks)
fs.remove(root, true):await()
if not ok then error(reason, 0) end
print(string.format("Rixcal management: %d CLI checks passed", count))
