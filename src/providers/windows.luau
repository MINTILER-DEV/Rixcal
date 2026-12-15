--!strict
-- LuauXTX stat follows reparse points, and rename can replace the target.
-- Use Windows' built-in .NET APIs for just those missing primitives. No user
-- path is interpolated into a command or interpreted as a wildcard.
local process = require("@luauxtx/process")
local windows = {}

local script = [=[
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

function Get-CheckedAttributes([string]$Name) {
    $attrs = [IO.File]::GetAttributes($Name)
    if ($attrs -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing symbolic link, junction or other reparse point: $Name"
    }
    return $attrs
}

# Start at the volume and stop at the first absent component. Checking
# from the leaf upward would already have followed an intermediate junction.
function Test-Components([string]$Name) {
    $full = [IO.Path]::GetFullPath($Name)
    $current = [IO.Path]::GetPathRoot($full)
    $attrs = Get-CheckedAttributes $current
    foreach ($part in $full.Substring($current.Length).Split('\')) {
        if (!$part) { continue }
        if (!($attrs -band [IO.FileAttributes]::Directory)) {
            throw "Expected a directory: $current"
        }
        $current = [IO.Path]::Combine($current, $part)
        try {
            $attrs = Get-CheckedAttributes $current
        } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
            return $false
        }
    }
    return $true
}

try {
    $target = [IO.Path]::GetFullPath($env:RIXCAL_ENTRY)
    $present = Test-Components $target
    $action = $env:RIXCAL_ACTION
    if ($env:RIXCAL_SECOND) {
        $second = [IO.Path]::GetFullPath($env:RIXCAL_SECOND)
        $secondPresent = Test-Components $second
        if ($action -eq 'inspect' -and !$secondPresent) {
            throw "Source file does not exist: $second"
        }
    }
    if ($action -eq 'publish') {
        if (!$present) { throw "Staged file is missing: $target" }
        # The two-argument overload fails if another writer won the race.
        [IO.File]::Move($target, $second)
    } elseif ($present -and ($action -eq 'children' -or $action -eq 'tree')) {
        $pending = [Collections.Generic.Stack[string]]::new()
        if ((Get-CheckedAttributes $target) -band [IO.FileAttributes]::Directory) {
            $pending.Push($target)
        }
        while ($pending.Count) {
            foreach ($item in [IO.Directory]::EnumerateFileSystemEntries($pending.Pop())) {
                $attrs = Get-CheckedAttributes $item
                if ($action -eq 'tree' -and ($attrs -band [IO.FileAttributes]::Directory)) {
                    $pending.Push($item)
                }
            }
        }
    }
    if ($present) { [Console]::Write('present') } else { [Console]::Write('missing') }
} catch {
    [Console]::Error.WriteLine($_.Exception.GetBaseException().Message)
    exit 1
}
]=]

local function run(action: string, entry: string, second: string?): boolean
    local systemRoot = process.getenv("SystemRoot")
    if not systemRoot then error("Local provider safety checks require Windows PowerShell.", 0) end
    local exe = systemRoot .. "/System32/WindowsPowerShell/v1.0/powershell.exe"
    local result = process.exec(exe, { "-NoProfile", "-NonInteractive", "-Command", script }, {
        env = { RIXCAL_ACTION = action, RIXCAL_ENTRY = entry, RIXCAL_SECOND = second or "" },
    })
    if result.code ~= 0 or (result.stdout ~= "present" and result.stdout ~= "missing") then
        local detail = result.stderr:gsub("%s+$", "")
        error("Cannot " .. action .. " " .. entry .. ": " .. (if detail ~= "" then detail else "safety check failed"), 0)
    end
    return result.stdout == "present"
end

function windows.check(entry: string, scope: ("children" | "tree")?, requiredSource: string?): boolean
    return run(scope or "inspect", entry, requiredSource)
end

function windows.publish(staged: string, final: string)
    run("publish", staged, final)
end

return windows
