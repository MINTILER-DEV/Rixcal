--!strict
local fs = require("@luauxtx/system/fs")
local paths = require("@luauxtx/system/path")
local uuid = require("@luauxtx/crypto/uuid")
local types = require("./types")

type Destination = types.Destination
type Entry = types.Entry

local provider = {}

local function permissionDenied(reason: any): boolean
    return type(reason) == "table"
        and (reason.code == "EACCES" or reason.code == "EPERM" or reason.osCode == 19)
end

-- Missing entries are allowed here so callers can distinguish them from
-- inaccessible paths. A link anywhere along the path always rejects.
local function check(path: string, recursive: boolean?): boolean
    return fs.checkPath(path, {
        rejectSymlinks = true,
        rejectReparsePoints = true,
        allowMissing = true,
        recursive = recursive == true,
    }):await()
end

-- Listing and inspecting destinations must never create a file on a drive.
function provider.status(destination: Destination | string): (string, string?)
    -- Earlier runtimes silently ignore overwrite=false. Refuse storage
    -- operations there without preventing unrelated commands from loading.
    if type(fs.checkPath) ~= "function" or type(fs.lstat) ~= "function" then
        return "Unavailable", "Update LuauXTX to a build with fs.checkPath and atomic filesystem writes."
    end
    local path: string = if type(destination) == "string" then destination else destination.path
    local ok, result: any = pcall(function()
        return fs.stat(path):await()
    end)
    if ok then
        if result.isDirectory then return "Ready", nil end
        return "Not a directory", "Destination is not a directory: " .. path
    end

    if permissionDenied(result) then
        return "Access denied", "Insufficient permissions to access " .. path
    end
    local drive = path:match("^(%a:[/\\])")
    if drive and not fs.exists(drive) then
        return "Disconnected", "Drive " .. drive .. " is disconnected or unavailable."
    end
    if type(result) == "table" and result.code == "ENOENT" then
        return "Missing", "Destination directory does not exist: " .. path
    end
    return "Unavailable", "Cannot access " .. path .. ": " .. tostring(result)
end

local function absolute(path: string): string
    if path == "" or path:find("%z") or path:match("^[/\\][/\\][?.][/\\]") then
        error("Expected a nonempty local filesystem path", 0)
    end
    return paths.absolute(path)
end

local function cleanup(path: string): string?
    local ok, reason = pcall(function()
        if check(path) then fs.remove(path):await() end
    end)
    if not ok then
        return "Failed to clean up " .. path .. ": " .. tostring(reason)
    end
    return nil
end

function provider.test(destination: Destination | string)
    local path = if type(destination) == "string" then destination else destination.path
    local _, issue = provider.status(path)
    if issue then error(issue, 0) end
    path = absolute(path)
    local file = paths.join(path, ".rixcal-test-" .. uuid.v4() .. ".tmp")
    local payload = "Rixcal write test " .. uuid.v4()
    local created = false
    local stage = "write the test file"
    local ok, reason = pcall(function()
        check(file)
        fs.write(file, payload, {overwrite = false, atomic = true}):await()
        created = true
        stage = "verify the test file"
        check(file)
        if fs.read(file):await() ~= payload then
            error("The contents read back did not match the data written.", 0)
        end
    end)

    -- The runtime cleans up failed atomic writes. Only remove our own probe.
    local errors: {string} = {}
    if not ok then
        local message = if permissionDenied(reason) then "Insufficient permissions" else "Failed"
        table.insert(errors, message .. " to " .. stage .. " in " .. path .. ": " .. tostring(reason))
    end
    if created then
        local fileError = cleanup(file)
        if fileError then table.insert(errors, fileError) end
    end
    if #errors > 0 then error(table.concat(errors, "\n"), 0) end
end

local function validateName(name: string)
    local stem = (name:match("^[^.]*") or ""):upper():gsub(" +$", "")
    -- Windows also recognizes superscript digits in DOS device names.
    stem = stem:gsub("¹", "1"):gsub("²", "2"):gsub("³", "3")
    if name:find('[%c<>:"|?*]') or name:match("[. ]$") or stem == "CON" or stem == "PRN"
        or stem == "AUX" or stem == "NUL" or stem == "CONIN$" or stem == "CONOUT$"
        or stem:match("^COM%d$") or stem:match("^LPT%d$") then
        error("Invalid storage path component: " .. name, 0)
    end
end

-- Check the raw input first. Normalization would erase attempted traversal.
-- A root reference is only meaningful for list, exists and mkdir.
local function resolve(destination: Destination, relativePath: string, allowRoot: boolean): (string, string)
    if relativePath:match("^[/\\]") or relativePath:match("^%a:") then
        error("Expected a destination-relative path: " .. relativePath, 0)
    end
    local parts: {string} = {}
    for part in relativePath:gmatch("[^/\\]+") do
        if part == ".." then error("Parent traversal is not allowed in a storage path", 0) end
        if part ~= "." then
            validateName(part)
            table.insert(parts, part)
        end
    end
    if #parts == 0 and not allowRoot then
        error("Cannot target the destination root with this operation", 0)
    end
    local root = absolute(destination.path)
    local _, issue = provider.status(root)
    if issue then error(issue, 0) end
    local relative = table.concat(parts, "/")
    return paths.join(root, relative), relative
end

local function requireDirectory(path: string)
    if not fs.lstat(path):await().isDirectory then
        error("Expected a directory: " .. path, 0)
    end
end

function provider.mkdir(destination: Destination, relativePath: string)
    local target = resolve(destination, relativePath, true)
    if not check(target) then
        fs.mkdir(target, true):await()
    end
    requireDirectory(target)
end

function provider.exists(destination: Destination, relativePath: string): boolean
    local target = resolve(destination, relativePath, true)
    return check(target)
end

function provider.list(destination: Destination, relativePath: string): {Entry}
    local directory, relative = resolve(destination, relativePath, true)
    if not check(directory) then
        error("Directory does not exist: " .. directory, 0)
    end
    requireDirectory(directory)
    local children = fs.readDir(directory, {metadata = true, followSymlinks = false}):await()
    local entries: {Entry} = {}
    for _, stat in ipairs(children) do
        local name = stat.name
        validateName(name)
        if stat.isSymlink or stat.isReparsePoint then
            error("Refusing symbolic link or reparse point: " .. paths.join(directory, name), 0)
        end
        table.insert(entries, {
            name = name,
            relativePath = paths.join(relative, name),
            isFile = stat.isFile,
            isDirectory = stat.isDirectory,
            size = stat.size,
        })
    end
    table.sort(entries, function(a: Entry, b: Entry) return a.name < b.name end)
    return entries
end

-- Both directions use a fresh sibling directory on the output volume.
-- Copy the bytes natively, then publish with a no-replace move.
local function transfer(source: string, output: string)
    if not check(source) then
        error("Source file does not exist: " .. source, 0)
    end
    if check(output) then
        error("Refusing to overwrite an existing entry: " .. output, 0)
    end
    local info = fs.lstat(source):await()
    if not info.isFile then error("Expected a regular file: " .. source, 0) end

    local parent = paths.dirname(output)
    fs.mkdir(parent, true):await()
    local staging = paths.join(parent, ".rixcal-transfer-" .. uuid.v4())
    fs.mkdir(staging, false):await()
    local file = paths.join(staging, "data")
    local ok, reason = pcall(function()
        fs.copy(source, file):await()
        check(file)
        local copied = fs.lstat(file):await()
        if not copied.isFile or copied.size ~= info.size then
            error("Incomplete file transfer: " .. source, 0)
        end
        -- Recheck the destination after a possibly long copy. The rename
        -- itself must still refuse a concurrent writer at publication time.
        check(output)
        fs.rename(file, output, {overwrite = false}):await()
    end)

    local errors: {string} = {}
    if not ok then
        table.insert(errors, "Transfer failed: " .. tostring(reason))
        local fileError = cleanup(file)
        if fileError then table.insert(errors, fileError) end
    end
    local directoryError = cleanup(staging)
    if directoryError then table.insert(errors, directoryError) end
    if #errors > 0 then error(table.concat(errors, "\n"), 0) end
end

function provider.upload(destination: Destination, relativePath: string, sourcePath: string)
    local target = resolve(destination, relativePath, false)
    transfer(absolute(sourcePath), target)
end

function provider.download(destination: Destination, relativePath: string, outputPath: string)
    local source = resolve(destination, relativePath, false)
    transfer(source, absolute(outputPath))
end

function provider.remove(destination: Destination, relativePath: string, recursive: boolean?)
    local target = resolve(destination, relativePath, false)
    if not check(target, recursive) then
        error("Storage entry does not exist: " .. relativePath, 0)
    end
    fs.remove(target, recursive == true):await()
end

function provider.write(destination: Destination, relativePath: string, contents: string)
    local target = resolve(destination, relativePath, false)
    if check(target) then
        error("File already exists: " .. relativePath, 0)
    end
    fs.mkdir(paths.dirname(target), true):await()
    fs.write(target, contents, {overwrite = false, atomic = true}):await()
end

function provider.read(destination: Destination, relativePath: string): string
    local target = resolve(destination, relativePath, false)
    if not check(target) then
        error("Storage entry does not exist: " .. relativePath, 0)
    end
    return fs.read(target):await()
end

return provider
