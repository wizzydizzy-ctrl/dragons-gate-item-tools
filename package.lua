local config, makeUpdater, makeDigest = ...
local name = "DragonGateItemTools"
local home = getMudletHomeDir()
local directory = home .. "/DragonGateItemToolsData"
local package = {
    name = name, repository = "dragons-gate-item-tools", commandName = "getall",
    version = config.version, directory = directory,
}

function package.say(message)
    echo("\n[DG Items] " .. message .. "\n")
end

function package.current()
    local tools = DGItemTools
    return tools and tools.release and tools.package
end

function package.isRunning()
    return DGItemTools and DGItemTools.isRunning and DGItemTools.isRunning()
end

function package.ensureDirectory()
    lfs.mkdir(directory)
    return lfs.attributes(directory, "mode") == "directory"
end

local function readJSON(filename)
    local file = io.open(directory .. "/" .. filename, "rb")
    if not file then return {} end
    local data = file:read(65537)
    file:close()
    if not data or #data > 65536 then return {} end
    local ok, value = pcall(yajl.to_value, data)
    return ok and type(value) == "table" and value or {}
end

local function writeJSON(filename, value)
    if not package.ensureDirectory() then return end
    local path = directory .. "/" .. filename
    local file = io.open(path .. ".tmp", "wb")
    if not file then return end
    local written = file:write(yajl.to_string(value))
    local closed = file:close()
    return written and closed and os.rename(path .. ".tmp", path)
end

local hash
local digest = { hex = function(bytes)
    hash = hash or makeDigest()
    return hash.hex(bytes)
end }

function package.savePrevious(path, version)
    local file = io.open(path, "rb")
    if not file then return end
    local bytes = file:read(10485761)
    file:close()
    if bytes and #bytes <= 10485760 then
        return writeJSON("previous.json", { version = version, sha256 = digest.hex(bytes) })
    end
end

function package.previous()
    return readJSON("previous.json")
end

local function hasPackage()
    for _, installed in ipairs(getPackages()) do
        if installed == name then return true end
    end
    return false
end

function package.installFirst(path, version)
    local legacy = hasPackage()
    local backup
    local function apply()
        if package.current() then return package.say("Item Tools is already installed. Use getall update.") end
        if hasPackage() ~= legacy then return package.say("Installed packages changed. Run the installer again.") end
        if package.isRunning() then return package.say("Stop Item Tools and run the installer again.") end
        local oldHaggle = DGItemTools and DGItemTools.haggle
        if legacy then
            local removed, reason = uninstallPackage(name)
            if not removed then return package.say("Could not replace the local copy. " .. tostring(reason)) end
        end

        local installed, reason = installPackage(path)
        local entry = package.current()
        if not installed or reason or not entry or entry.version ~= version then
            if hasPackage() then uninstallPackage(name) end
            package.say("Item Tools did not load. " .. tostring(reason or "Package runtime unavailable."))
            if backup then package.say("The previous profile is saved at " .. backup) end
            return
        end
        if type(oldHaggle) == "boolean" then
            DGItemTools.haggle = oldHaggle
            DGItemTools.saveHaggle()
        end
        package.say((legacy and "Updated to version " or "Installed version ") .. version .. ".")
    end

    if not legacy then return apply() end
    if package.isRunning() then return package.say("Stop Item Tools and run the installer again.") end
    local filename = "before-upgrade-" .. tostring(getEpoch()):gsub("[^%d]", "")
    local saved, result = saveProfile(directory, filename)
    if not saved then return package.say("Could not back up the profile. " .. tostring(result)) end
    backup = result or directory .. "/" .. filename .. ".xml"
    local function waitForBackup(attempt)
        local file = io.open(backup, "rb")
        if file then
            local size = file:seek("end")
            if size then file:seek("set", math.max(0, size - 64)) end
            local tail = file:read("*a")
            file:close()
            if tail and tail:match("</MudletPackage>%s*$") then return apply() end
        end
        if attempt == 40 then return package.say("The profile backup did not finish. Try the installer again.") end
        tempTimer(0.25, function() waitForBackup(attempt + 1) end)
    end
    tempTimer(0.25, function() waitForBackup(1) end)
end

if not config.version then
    local current = package.current()
    if current then return DGItemTools.release.fetch("update") end
    return makeUpdater(package, digest).fetch("update")
end

local catalog = config.catalog
local localCatalog = directory .. "/LocalCatalog.lua"
if lfs.attributes(localCatalog, "mode") == "file" then
    local ok, rows = pcall(dofile, localCatalog)
    if ok and type(rows) == "table" then
        for item, row in pairs(rows) do
            if type(item) == "string" and type(row) == "table" then
                -- Published observations take precedence over older local snapshots.
                local merged = {}
                for field, value in pairs(row) do merged[field] = value end
                for field, value in pairs(catalog[item] or {}) do merged[field] = value end
                catalog[item] = merged
            end
        end
    else
        package.say("Could not load the optional local item catalog. Using the bundled catalog.")
    end
end

local lootValues = config.lootValues
local localValues = home .. "/DragonGateCombat/LocalCatalogs/DragonGateLootValues.lua"
if lfs.attributes(localValues, "mode") == "file" then
    local ok, rows = pcall(dofile, localValues)
    if ok and type(rows) == "table" then
        for item, row in pairs(rows) do lootValues[item] = row end
    end
end
if not (DGSharedLootWords and DGSharedLootWords.rejected) then DGSharedLootWords = config.sharedLoot() end
local client = config.client
catalog = client.loot("selectors", catalog)
lootValues = client.loot("values", lootValues)
config.engine(catalog, config.version, DGSharedLootWords, lootValues,
    client.call("statusBox", config.statusBox), config.sellhunt, client.call("abbreviate", config.abbreviate),
    client.fields("game", config.game), config.smith)
local tools = DGItemTools
local settings = readJSON("settings.json")
if type(settings.haggle) == "boolean" then tools.haggle = settings.haggle end
if type(settings.sellHuntHaggle) == "boolean" then tools.sellHuntHaggle = settings.sellHuntHaggle end
function tools.saveHaggle()
    settings.haggle, settings.sellHuntHaggle = tools.haggle, tools.sellHuntHaggle
    if not writeJSON("settings.json", settings) then
        package.say("Could not save the haggle setting.")
    end
end
tools.package = package
tools.release = client.updater(package, makeUpdater, digest)
