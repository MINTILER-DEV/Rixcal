--!strict
-- From the Rixcal root: luauxtx tests/providers.luau
local fs = require("@luauxtx/system/fs")
local process = require("@luauxtx/process")
local uuid = require("@luauxtx/crypto/uuid")
local paths = require("@luauxtx/system/path")
local providers = require("../src/providers")
local direct = require("../src/providers/local")

local root = paths.join(assert(process.getenv("TEMP")), "rixcal-provider-" .. uuid.v4())
local destination: providers.Destination = { type = "local", path = paths.join(root, "storage") }
local storage = providers.get(destination.type)
local outside = paths.join(root, "other")
local input = paths.join(outside, "existing.txt")
local output = paths.join(root, "restore", "file.bin")
local powershell = assert(process.getenv("SystemRoot")) .. "/System32/WindowsPowerShell/v1.0/powershell.exe"
local failures = 0

local function rejects(callback: () -> ...any, fragment: string?)
    local ok, reason = pcall(callback)
    assert(not ok, "Unexpected success")
    if fragment then
        assert(string.find(tostring(reason), fragment, 1, true), tostring(reason))
    end
    failures += 1
end

local function shell(script: string, env: {[string]: string}): string
    local result = process.exec(powershell, {
        "-NoProfile", "-NonInteractive", "-Command", "$ErrorActionPreference = 'Stop'; " .. script,
    }, { env = env })
    assert(result.code == 0, result.stderr)
    return result.stdout
end

local function checkLinks()
    storage.mkdir(destination, "branch")
    local junction = paths.join(destination.path, "branch", "escape")
    local env = { LINK = junction:gsub("/", "\\"), OTHER = outside:gsub("/", "\\") }
    shell([=[
        New-Item -ItemType Junction -Path $env:LINK -Target $env:OTHER | Out-Null
    ]=], env)
    local linked: providers.Destination = { type = "local", path = junction }
    rejects(function() storage.test(linked) end, "reparse point")
    rejects(function() storage.mkdir(destination, "branch/escape/new") end, "reparse point")
    rejects(function() storage.exists(destination, "branch/escape/existing.txt") end, "reparse point")
    rejects(function() storage.list(destination, "branch") end, "reparse point")
    rejects(function() storage.upload(destination, "branch/escape/new.txt", input) end, "reparse point")
    rejects(function() storage.download(destination, "branch/escape/existing.txt", root .. "/leak") end, "reparse point")
    rejects(function() storage.remove(destination, "branch/escape/existing.txt") end, "reparse point")
    rejects(function() storage.remove(destination, "branch", true) end, "reparse point")
    assert(#fs.readDir(outside):await() == 1 and not fs.exists(root .. "/leak"))
    fs.rename(outside, root .. "/moved"):await()
    rejects(function() storage.exists(destination, "branch/escape") end, "reparse point")
    fs.rename(root .. "/moved", outside):await()
    shell([=[
        if (!([IO.File]::GetAttributes($env:LINK) -band [IO.FileAttributes]::ReparsePoint)) { throw 'Expected junction' }
        [IO.Directory]::Delete($env:LINK, $false)
    ]=], env)
    storage.remove(destination, "branch")

    local link = paths.join(destination.path, "link.txt")
    local linkedFile, issue = pcall(function() fs.symlink(input, link):await() end)
    if linkedFile then
        rejects(function() storage.download(destination, "link.txt", root .. "/leak") end, "reparse point")
        rejects(function() storage.upload(destination, "alias.txt", link) end, "reparse point")
        rejects(function() storage.remove(destination, "link.txt") end, "reparse point")
        shell([=[
            if (!([IO.File]::GetAttributes($env:LINK) -band [IO.FileAttributes]::ReparsePoint)) { throw 'Expected link' }
            [IO.File]::Delete($env:LINK)
        ]=], { LINK = link })
    elseif tostring(issue):find("os error 1314", 1, true) then
        print("File symlink checks skipped (Windows symlink privilege unavailable)")
    else
        error(tostring(issue))
    end
    assert(fs.read(input):await() == "existing bytes")
end

local function checkTransfers()
    local copy = fs.copy
    local mutable = fs :: any
    -- Simulate a short copy, then a competing writer just before publication.
    mutable.copy = function(_: string, file: string)
        return fs.write(file, "short")
    end
    local ok, reason = pcall(storage.upload, destination, "incomplete", input)
    mutable.copy = copy
    assert(not ok and tostring(reason):find("Incomplete file transfer", 1, true), tostring(reason))
    assert(#fs.readDir(destination.path):await() == 0)

    local raced = paths.join(destination.path, "raced")
    mutable.copy = function(source: string, file: string)
        copy(source, file):await()
        return fs.write(raced, "winner")
    end
    ok, reason = pcall(storage.upload, destination, "raced", input)
    mutable.copy = copy
    assert(not ok and tostring(reason):find("Transfer failed", 1, true), tostring(reason))
    assert(#fs.readDir(destination.path):await() == 1 and fs.read(raced):await() == "winner")

    -- Exercise a failed download after creating a partial staging file.
    mutable.copy = function(_: string, file: string)
        fs.write(file, "partial"):await()
        error("simulated device failure")
    end
    local restore = paths.join(root, "interrupted")
    ok, reason = pcall(storage.download, destination, "raced", restore .. "/file")
    mutable.copy = copy
    assert(not ok and tostring(reason):find("simulated device failure", 1, true), tostring(reason))
    assert(#fs.readDir(restore):await() == 0)
    storage.remove(destination, "raced")
end

local function checks()
    assert(providers.get("usb") == storage)
    rejects(function() providers.get("unsupported") end, "Unsupported destination type")
    assert(storage.status(destination) == "Missing")
    rejects(function() storage.mkdir(destination, "nested") end, "does not exist")
    assert(not fs.exists(destination.path))

    fs.mkdir(destination.path):await()
    fs.mkdir(outside):await()
    fs.write(input, "existing bytes"):await()
    assert(direct.status(destination.path) == "Ready")
    assert(storage.status(destination) == "Ready")
    direct.test(destination.path)
    storage.test(destination)
    assert(storage.exists(destination, "") and #storage.list(destination, ".") == 0)

    for _, bad in ipairs({
        "/absolute", "\\absolute", [[\\host\share]], [[\\?\C:\Windows]], "C:relative", "d:/drive",
        "foo/C:relative", "..", "../escape", "a/b/../../c", [[a\..\b]], ".. /escape",
        "file:stream", "trail.", "NUL.txt", "a/CON", "com¹.txt", "file\0name",
    }) do
        rejects(function() storage.exists(destination, bad) end, "path")
    end
    for _, bad in ipairs({"", ".", "./.", [[.\./.]]}) do
        rejects(function() storage.remove(destination, bad, true) end, "root")
    end
    rejects(function() storage.upload(destination, "../escape", input) end, "traversal")
    rejects(function() storage.download(destination, ".", output) end, "root")
    rejects(function() storage.mkdir(destination, "nested/../leak") end, "traversal")
    rejects(function() storage.list(destination, "/") end, "relative")
    assert(#fs.readDir(destination.path):await() == 0)

    storage.mkdir(destination, [[a\b//./c]])
    storage.mkdir(destination, "a/b/c")
    assert(storage.exists(destination, "a/b/c"))
    assert(not storage.exists(destination, "a/missing/file"))
    storage.upload(destination, [[a\b\hello.txt]], input)
    local entries = storage.list(destination, "a/b")
    assert(#entries == 2)
    assert(entries[1].name == "c" and entries[1].isDirectory and not entries[1].isFile)
    assert(entries[2].relativePath == "a/b/hello.txt" and entries[2].isFile and entries[2].size == 14)
    assert(storage.list(destination, "")[1].relativePath == "a")
    rejects(function() storage.mkdir(destination, "a/b/hello.txt") end, "directory")
    rejects(function() storage.list(destination, "a/b/hello.txt") end, "directory")
    rejects(function() storage.remove(destination, "a") end)
    rejects(function() storage.remove(destination, "a", false) end)
    assert(storage.exists(destination, "a/b/hello.txt"))
    storage.remove(destination, "a/b/c")
    storage.remove(destination, "a/b/hello.txt")
    assert(#storage.list(destination, "a/b") == 0)
    storage.remove(destination, "a", true)
    assert(not storage.exists(destination, "a"))
    rejects(function() storage.remove(destination, "a", true) end, "does not exist")

    -- Use the installed native executable as a non-UTF-8, multi-megabyte
    -- fixture. Hash files as streams rather than reading them into Luau.
    local binary = process.argv[1]
    local entry = "nested/group [1]/file.bin"
    storage.upload(destination, entry, binary)
    storage.download(destination, entry, output)
    rejects(function() storage.upload(destination, entry, input) end, "overwrite")
    rejects(function() storage.download(destination, entry, input) end, "overwrite")
    assert(fs.read(input):await() == "existing bytes")
    shell([=[
        $hash = (Get-FileHash -LiteralPath $env:SOURCE).Hash
        foreach ($name in @($env:STORED, $env:RESTORED)) {
            if ((Get-FileHash -LiteralPath $name).Hash -ne $hash) { throw 'Binary hash mismatch' }
        }
    ]=], { SOURCE = binary, STORED = paths.join(destination.path, entry), RESTORED = output })
    rejects(function() storage.upload(destination, "new/sub/file", root .. "/missing") end, "Source file does not exist")
    rejects(function() storage.upload(destination, "new/sub/file", outside) end, "regular file")
    rejects(function() storage.download(destination, "missing", root .. "/missing-out") end, "Source file does not exist")
    assert(not fs.exists(destination.path .. "/new") and not fs.exists(root .. "/missing-out"))
    storage.remove(destination, "nested", true)

    checkTransfers()
    checkLinks()

    fs.rename(destination.path, root .. "/offline"):await()
    assert(storage.status(destination) == "Missing")
    rejects(function() storage.exists(destination, "unavailable") end, "does not exist")
    rejects(function() storage.upload(destination, "unavailable", input) end, "does not exist")
    assert(not fs.exists(destination.path))

    -- Query only an unassigned drive letter. Never write to a real drive.
    local drive = shell([=[
        $assigned = [IO.Directory]::GetLogicalDrives()
        foreach ($code in 90..68) {
            $letter = [string][char]$code
            if ($assigned -notcontains ($letter + ':\')) {
                [Console]::Write($letter)
                break
            }
        }
    ]=], {})
    if drive:match("^%u$") then
        local offline: providers.Destination = { type = "local", path = drive .. ":/rixcal-" .. uuid.v4() }
        assert(storage.status(offline) == "Disconnected")
        rejects(function() storage.exists(offline, "entry") end, "disconnected")
    else
        print("Disconnected drive check skipped (no free drive letter)")
    end
end

fs.mkdir(root, false):await()
local ok, reason = pcall(checks)
if not ok then error("Fixture retained at " .. root .. "\n" .. tostring(reason), 0) end
fs.remove(root, true):await()
print(string.format("Provider operations passed, including %d rejection checks", failures))
