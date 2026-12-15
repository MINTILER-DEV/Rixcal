--!strict
local fs = require("@luauxtx/system/fs")
local paths = require("@luauxtx/system/path")
local uuid = require("@luauxtx/crypto/uuid")
local types = require("./types")
local windows = require("./windows")

type Destination = types.Destination
type Entry = types.Entry

local provider = {}

local function reasonText(reason: any): string
    -- Promise:await adds the Luau call site to filesystem errors.
    local message = tostring(reason)
    return message:match('^%[string ".-"%]:%d+: (.*)$') or message
end

local function permissionDenied(reason: string): boolean
    local code = reason:match("os error (%d+)")
    if code then return code == "5" or code == "13" or code == "19" end
    return reason:lower():find("denied", 1, true) ~= nil
end

-- Listing and inspecting destinations must never create a file on a drive.
function provider.status(destination: Destination | string): (string, string?)
    local path = if type(destination) == "string" then destination else destination.path
    local ok, result = pcall(function()
        return fs.stat(path):await()
    end)
    if ok then
        if result.isDirectory then return "Ready", nil end
        return "Not a directory", "Destination is not a directory: " .. path
    end

    local reason = reasonText(result)
    if permissionDenied(reason) then
        return "Access denied", "Insufficient permissions to access " .. path
    end
    local drive = path:match("^(%a:[/\\])")
    if drive and not fs.exists(drive) then
        return "Disconnected", "Drive " .. drive .. " is disconnected or unavailable."
    end
    local code = reason:match("os error (%d+)")
    if code == "2" or code == "3" then
        return "Missing", "Destination directory does not exist: " .. path
    end
    return "Unavailable", "Cannot access " .. path .. ": " .. reason
end

local function absolute(path: string): string
    if path == "" or path:find("%z") or path:match("^[/\\][/\\][?.][/\\]") then
        error("Expected a nonempty local filesystem path", 0)
    end
    return paths.absolute(path)
end

local function cleanup(path: string): string?
    local ok, reason = pcall(function()
        fs.remove(path):await()
    end)
    if not ok then
        return "Failed to clean up " .. path .. ": " .. reasonText(reason)
    end
    return nil
end

function provider.test(destination: Destination | string)
    local path = if type(destination) == "string" then destination else destination.path
    local _, issue = provider.status(path)
    if issue then error(issue, 0) end
    path = absolute(path)
    windows.check(path)

    -- fs.write can replace a file. Reserve an empty directory atomically
    -- with non-recursive mkdir before writing anything inside it.
    local directory = paths.join(path, ".rixcal-test-" .. uuid.v4())
    local file = paths.join(directory, uuid.v4() .. ".tmp")
    local payload = "Rixcal write test " .. uuid.v4()
    local reserved, attempted = false, false
    local stage = "create a temporary directory"
    local ok, reason = pcall(function()
        fs.mkdir(directory, false):await()
        reserved = true
        if fs.exists(file) then error("Test file already exists.", 0) end

        stage = "write the test file"
        attempted = true
        fs.write(file, payload):await()
        stage = "verify the test file"
        if fs.read(file):await() ~= payload then
            error("The contents read back did not match the data written.", 0)
        end
    end)

    -- A failed write can still leave a partial file. Never remove a directory
    -- recursively or clean up a name whose reservation failed.
    local errors: {string} = {}
    if not ok then
        local detail = reasonText(reason)
        local message = if permissionDenied(detail) then "Insufficient permissions" else "Failed"
        table.insert(errors, message .. " to " .. stage .. " in " .. path .. ": " .. detail)
    end
    if attempted and fs.exists(file) then
        local fileError = cleanup(file)
        if fileError then table.insert(errors, fileError) end
    end
    if reserved then
        local directoryError = cleanup(directory)
        if directoryError then table.insert(errors, directoryError) end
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
    if not fs.stat(path):await().isDirectory then
        error("Expected a directory: " .. path, 0)
    end
end

function provider.mkdir(destination: Destination, relativePath: string)
    local target = resolve(destination, relativePath, true)
    if not windows.check(target) then
        fs.mkdir(target, true):await()
    end
    requireDirectory(target)
end

function provider.exists(destination: Destination, relativePath: string): boolean
    local target = resolve(destination, relativePath, true)
    return windows.check(target)
end

function provider.list(destination: Destination, relativePath: string): {Entry}
    local directory, relative = resolve(destination, relativePath, true)
    if not windows.check(directory, "children") then
        error("Directory does not exist: " .. directory, 0)
    end
    requireDirectory(directory)
    local names = fs.readDir(directory):await()
    table.sort(names)
    local entries: {Entry} = {}
    for _, name in ipairs(names) do
        validateName(name)
        local stat = fs.stat(paths.join(directory, name)):await()
        table.insert(entries, {
            name = name,
            relativePath = paths.join(relative, name),
            isFile = stat.isFile,
            isDirectory = stat.isDirectory,
            size = stat.size,
        })
    end
    return entries
end

-- Both directions use a fresh sibling directory on the output volume.
-- Copy the bytes natively, then publish with a no-replace move.
local function transfer(source: string, output: string)
    if windows.check(output, nil, source) then
        error("Refusing to overwrite an existing entry: " .. output, 0)
    end
    local info = fs.stat(source):await()
    if not info.isFile then error("Expected a regular file: " .. source, 0) end

    local parent = paths.dirname(output)
    fs.mkdir(parent, true):await()
    local staging = paths.join(parent, ".rixcal-transfer-" .. uuid.v4())
    fs.mkdir(staging, false):await()
    local file = paths.join(staging, "data")
    local ok, reason = pcall(function()
        fs.copy(source, file):await()
        local copied = fs.stat(file):await()
        if not copied.isFile or copied.size ~= info.size then
            error("Incomplete file transfer: " .. source, 0)
        end
        windows.publish(file, output)
    end)

    local errors: {string} = {}
    if not ok then
        table.insert(errors, "Transfer failed: " .. reasonText(reason))
        local checked, present = pcall(windows.check, file, nil, nil)
        if not checked then
            table.insert(errors, "Could not safely clean up " .. staging .. ": " .. reasonText(present))
            error(table.concat(errors, "\n"), 0)
        elseif present then
            local fileError = cleanup(file)
            if fileError then table.insert(errors, fileError) end
        end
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
    if not windows.check(target, if recursive == true then "tree" else nil) then
        error("Storage entry does not exist: " .. relativePath, 0)
    end
    fs.remove(target, recursive == true):await()
end

return provider
