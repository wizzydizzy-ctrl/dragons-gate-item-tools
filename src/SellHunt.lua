-- Inspect actual container contents so bags packed by hand or in an earlier session work too.
local api = ...
local sellhunt = {}
local state
local containerWords = {
    basket = true, knapsack = true, bag = true, sack = true, pouch = true, beltpouch = true, chest = true, coffer = true,
    box = true, strongbox = true, satchel = true, ["carry-all"] = true,
}
local replyPace = 0.25
local inventoryCommands = {
    get = true, take = true, drop = true, put = true, give = true, throw = true,
    ready = true, unready = true, wear = true, remove = true, ["break"] = true,
    open = true, close = true, lock = true, unlock = true, pick = true,
    eat = true, drink = true, sip = true, quaff = true, steal = true, strip = true,
}
local shopCommands = {unlock = true, buy = true, sell = true, haggle = true, claim = true}
local inspectPhases = {verify = "verify empty", inspect = "inspect ready", ["bare sale"] = "inspect bare sale"}
local speechVerbs = {
    says = true, tells = true, asks = true, exclaims = true, whispers = true,
    shouts = true, yells = true, mutters = true, replies = true,
}

local function hudRefresh()
    return DGHUD and DGHUD.controller and DGHUD.controller.quiet_refresh
end

local function containerWord(name)
    local hint = api.catalog[name]
    if hint and hint.portable then return nil end
    return name:match("([a-z][a-z0-9'-]*)$")
end

-- Only a pack identified inside another loot container can be unpacked.
-- Never promote a pre-existing carried pack or a personal backpack.
local function protected(item)
    return item.unverifiedTurningItem or (not item.lootPack and api.protected(item.name))
end

local function container(item)
    return not protected(item) and (item.lootPack or containerWords[containerWord(item.name)])
end

local function inventoryRow(label, equipped, line)
    local name = api.normalize(label)
    local locked = containerWords[containerWord(name)] and name:match("^locked%s+(.+)$")
    return {
        name = locked and api.normalize(locked) or name,
        equipped = equipped, broken = api.broken(line or label), locked = locked ~= nil,
        packOpen = label:lower():match("%f[%a]open%f[%A]") ~= nil,
        quantity = api.game and api.game.quantity(label) or tonumber(label:match("^%s*(%d+)%s+")) or 1,
        closed = label:lower():match("%f[%a]closed%f[%A]") ~= nil,
    }
end

local function sameLootItem(a, b)
    return a == b or (api.coins(a) and api.coins(b) and a:gsub("s$", "") == b:gsub("s$", ""))
end

local function packCount(job, name)
    local packs = DGCore and DGCore.modules and DGCore.modules.huntPacks
    return packs and packs.count and packs.count(job.items,name) or (job.items[name] or 0)
end

local function select(rows, target, words, selling, allowEquippedOffset, uniqueCarried, unpacking)
    for _, word in ipairs(words) do
        local count, safe, targetCount = 0, true
        for _, row in ipairs(rows) do
            local equippedTarget = row.equipped and not row.broken and not api.protected(row.name) and target.name
            local knownOverlap = selling and row.equipped and not row.broken and api.verifiedSaleOverlap
                and api.verifiedSaleOverlap(target.name,row.name,word)
            if row == target or (not knownOverlap and api.matchesSelector(row.name, word, selling, unpacking, equippedTarget)) then
                if protected(row) or row.broken or (row.equipped and not allowEquippedOffset)
                    or (uniqueCarried and not row.equipped and row ~= target) then
                    safe = false
                    break
                end
                if row.equipped and not (" " .. row.name .. " "):find(" " .. word .. " ", 1, true) then
                    safe = false
                    break
                end
                if row == target then targetCount = count + 1 end
                count = count + row.quantity
            end
        end
        if safe and targetCount then return api.ordinal(targetCount, word), word end
    end
end

local function containerSelector(rows, target)
    local word = containerWord(target.name)
    local candidates = { word }
    for _, alternative in ipairs(api.selectors(target.name, false)) do
        if alternative ~= word then candidates[#candidates + 1] = alternative end
    end
    return select(rows, target, candidates, false, false)
end

local function contents(text)
    text = text:gsub(",?%s+and%s+(an?%s+)", ", %1"):gsub(",?%s+and%s+(some%s+)", ", %1")
        :gsub(",?%s+and%s+(%d+%s+)", ", %1")
    local rows = {}
    for label in text:gmatch("[^,]+") do
        local row = inventoryRow(label, false)
        if row.name == "" then return end
        local hint = api.catalog[row.name]
        if hint and hint.lootPack and row.name == "raccoonskin pack" and not row.broken then
            row.lootPack = true
        end
        rows[#rows + 1] = row
    end
    return rows
end

sellhunt.container = container
local function title(c) return c and c.sellAll and "SellAll" or "SellHunt" end
local function say(message) api.say(title(state) .. ". " .. message) end

local function report(current, reason, finished)
    local elapsed = math.max(0, math.floor(getEpoch() - current.startedAt))
    local coins = ("%d gp, %d sp"):format(current.gold, current.silver)
    if current.copper > 0 then coins = coins .. (", %d cp"):format(current.copper) end
    if current.unknownPayouts > 0 then coins = coins .. " (recorded)" end
    local rows = {
        { "Result", reason, finished and not current.blocked and not next(current.left) and "green" or "yellow" },
        { current.packed and "Sale mode" or "Items sold", current.packed and "Packed containers" or current.sold },
        { current.packed and "Outer containers sold" or "Containers sold", current.bags },
        { "Merchant proceeds", coins, "green" },
        { "Elapsed", ("%dm %02ds"):format(math.floor(elapsed / 60), elapsed % 60) },
    }
    if current.packed then
        for _, info in ipairs({ {"Handed back", current.returned}, {"Discarded by merchant", current.discarded} }) do
            if #info[2] > 0 then rows[#rows + 1] = { info[1], table.concat(info[2], ", "), "yellow" } end
        end
    end
    if current.fromBackpacks then rows[#rows + 1] = { "Retrieved from backpacks", current.fromBackpacks } end
    if current.loose > 0 then rows[#rows + 1] = { "Loose items sold first", current.loose } end
    if current.trips > 0 then
        rows[#rows + 1] = { "Locks opened", current.unlocked }
        rows[#rows + 1] = { "Locksmith fees", current.fees .. " sp" }
    end
    if current.unknownPayouts > 0 then rows[#rows + 1] = { "Unreadable payouts", current.unknownPayouts, "yellow" } end
    if current.coinsRecovered then rows[#rows + 1] = { "Coins unpacked", current.coinsRecovered } end
    if next(current.left) then
        local names = {}
        for name in pairs(current.left) do names[#names + 1] = name end
        table.sort(names)
        rows[#rows + 1] = { "Left behind", table.concat(names, ", "), "yellow" }
    end
    api.statusBox(title(current) .. " Summary", api.version, rows)
end

local function stop(reason, finished)
    if not state then return end
    local current = state
    state = nil
    if current.tripSale then current.tripSale.finished = finished == true end
    if current.timer then killTimer(current.timer) end
    if current.trigger then killTrigger(current.trigger) end
    for _, handler in ipairs(current.handlers) do killAnonymousEventHandler(handler) end
    if reason then
        if api.statusBox and not current.preview then report(current, reason, finished)
        else say(reason .. (" Sold %d item(s) and %d container(s)."):format(current.sold, current.bags)) end
    end
end

local function trackPayout(current, amount)
    local remaining = amount
    local payout = {}
    for _, unit in ipairs({ "gold", "silver", "copper" }) do
        local count = remaining:match("(%d+)%s*" .. unit:sub(1, 1) .. "p%f[%A]")
        if count then
            payout[unit] = tonumber(count)
            remaining = remaining:gsub("%d+%s*" .. unit:sub(1, 1) .. "p%f[%A]", "", 1)
        end
    end
    if next(payout) and remaining:match("^[%s+]*$") then
        for unit, count in pairs(payout) do current[unit] = current[unit] + count end
    else
        current.unknownPayouts = current.unknownPayouts + 1
    end
end

local function advance(phase)
    state.phase, state.deadline, state.nextAt = phase, nil, getEpoch() + replyPace
end

local function skipLocked(bag)
    local current = state
    if not current.left[bag.name] then say("Skipping locked " .. bag.name .. ".") end
    current.left[bag.name], current.blocked = true, true
end

local function issue(phase, command)
    state.phase, state.deadline = phase, getEpoch() + (phase == "sale" and 18 or 8)
    state.sending = true
    send(command)
    if state then state.sending = nil end
end

local smith = api.makeSmith and api.makeSmith(api, advance, issue, stop, say, select, containerWord)

-- Closed copies with identical names are separate objects. Count just the
-- confirmed locks in inventory order, independent of other open containers.
local function lockIndex(c, target)
    local n = 0
    for _, row in ipairs(c.rows) do
        if row.name == target.name and smith.eligible(row) and (row.closed or row.locked) then n = n + 1 end
        if row == target then return n end
    end
end

local function deferLock(c, bag)
    if c.atPost and smith.eligible(bag) and not c.visited[bag.name] and not c.noMoreTrips then
        c.locks[bag.name] = math.max(c.locks[bag.name] or 0, lockIndex(c, bag))
        return
    end
    c.lockedBags[bag.name] = true
    skipLocked(bag)
end

local function inspectAgain()
    state.nextBag, state.extraction, state.unpacked = 1, nil, nil
    advance("next bag")
end

local function uniqueBag(name)
    local count = 0
    for _, bag in ipairs(state.rows) do
        if bag.name == name then count = count + bag.quantity end
    end
    return count == 1
end

local onContents

local function inspectBag(bag)
    local current = state
    if bag.equipped or bag.broken or not container(bag) then return false end
    if current.packed and current.refused[bag.name] then return false end
    if current.atPost and bag.closed and current.locks[bag.name] and smith.eligible(bag)
        and lockIndex(current, bag) <= current.locks[bag.name] then return false end
    if bag.locked or (bag.closed and current.lockedBags[bag.name]) then
        deferLock(current, bag)
        return false
    end
    local selector = containerSelector(current.rows, bag)
    if not selector then
        current.blocked, current.left[bag.name] = true, true
        return false
    end
    current.bag, current.bagSelector = bag, selector
    if current.nestedNames[bag.name] and not bag.closed and uniqueBag(bag.name) then
        -- Cached knowledge is for ordering only. Recheck the current
        -- selector and contents before actually committing to a sale.
        current.nested = current.nested or {bag = bag, selector = selector, recheck = true}
        return false
    end
    local known = current.contentsByBag[bag.name]
    if bag.closed and not current.preview then issue("open", "open " .. selector)
    elseif known and uniqueBag(bag.name) then
        -- A cached, nonempty listing is local work. Do not spend a timer
        -- interval on each already checked bag before the next command.
        onContents(known)
        return current.phase ~= "next bag"
    else issue("inspect", "look in " .. selector) end
    return true
end

local function saleWords(item)
    local current = state
    local misses = current.saleMisses[item.name] or {}
    local words = api.selectors(item.name, true)
    local candidates = {}
    for _, word in ipairs(words) do
        if not misses[word] then candidates[#candidates + 1] = word end
    end
    return candidates
end

local function prepareSale(item, uniqueCarried)
    local current = state
    local selector, key = select(current.rows, item, saleWords(item), true, not container(item), uniqueCarried)
    if not selector then return false end
    current.item, current.saleSelector, current.saleWord = item, selector, key
    if container(item) and selector ~= current.bagSelector then
        current.bagSelector = selector
        advance("verify empty")
    else
        advance("sell")
    end
    return true
end

-- Search only recorded destinations. Re-read every matching copy before
-- each extraction so moving identical backpacks cannot redirect a sale.
local function backpackBook(player)
    local api = DGCore and DGCore.modules and DGCore.modules.huntPacks
    local book = api and api.load(player)
    if book and book:pending() then return book, api end
end

-- Use the same protected names in Rurik's loose pass, preview, container
-- selection, and every retry. SellAll retains its explicit inventory scope.
function sellhunt.guard()
    return state and state.huntGuard
end

function sellhunt.readGuard(player)
    local packs = DGCore and DGCore.modules and DGCore.modules.huntPacks
    local book = packs and packs.load(player)
    if not book or not book.personal then
        if player:match("^[a-zA-Z][a-zA-Z'%-]*$") then
            local path = getMudletHomeDir().."/DragonGateCoreData/hunt-backpacks-"..player:lower()..".tsv"
            local file = io.open(path,"rb")
            if file then file:close() end
            if file or (lfs and lfs.attributes(path,"mode")=="file") then
                return nil,"Cannot verify the backpack record. Run dgcore update and check your bags."
            end
        end
        return
    end
    if book:checking() then
        return nil,"Backpack check incomplete. Open and carry every backpack, then restart the hunt or training with backpack on."
    end
    local names = book:personal()
    if names then return {names=names, clean=packs.clean, turning=book.fromTurning and book:fromTurning()} end
end

function sellhunt.hasDeposits(player)
    return backpackBook(player) ~= nil
end

local function scanBackpacks(c)
    if not c.book or not c.book:pending() or c.skipPacks then return false end
    local count = 0
    for _,row in ipairs(c.rows) do count = count + row.quantity end
    if count >= 24 and not c.preview then
        say("Keeping one inventory slot free. Make room and run sellhunt again.")
        c.blocked, c.skipPacks = true,true
        return false
    end
    local available = c.packApi.list(c.rows)
    local signature = {}
    for index,job in ipairs(available) do
        signature[index] = job.selector.."/"..job.name
    end
    signature = table.concat(signature,"|")
    if c.packList and c.packsRead and c.packSignature == signature then
        advance("pack next")
        return true
    end
    c.packSignature, c.packsRead = signature, false
    c.packList = {}
    local expected = {}
    for name,info in pairs(c.book.data) do
        if next(info.loot) then expected[name] = info.copies end
    end
    for _,job in ipairs(available) do
        local info = c.book.data[job.name]
        if info and job.copies==info.copies and next(info.loot) then
            c.packList[#c.packList+1] = job
            expected[job.name] = nil
        end
    end
    if #c.packList == 0 or next(expected) then
        say("Backpack missing, closed or changed. Check your backpacks and retry.")
        c.blocked, c.skipPacks = true,true
        return false
    end
    c.packIndex = 0
    advance("pack next")
    return true
end

local function packWord(c,job,name)
    local total = 0
    for _,other in ipairs(c.packList) do
        if other.name == job.name then total = total + packCount(other,name) end
    end
    if total ~= c.book.data[job.name].loot[name] or not c.packApi.allowed(name) or c.refused[name]
        or api.broken(name) or api.protected(name) then return end
    for _,p in pairs(c.book.data) do if p.base[name] or p.base[name.."s"] then return end end
    for _,row in ipairs(c.rows) do if row.name == name then return end end
    local choices = api.unpackSelectors(name)
    local catalogRow = api.catalog[name] or {}
    for index = #(catalogRow.pack or {}), 1, -1 do
        table.insert(choices, 1, catalogRow.pack[index])
    end
    if container({name=name}) then table.insert(choices,1,containerWord(name)) end
    for _,word in ipairs(choices) do
        local safe = word:match("^[a-z][a-z0-9'-]*$") and word~="backpack"
        for other in pairs(job.items) do
            if other~=name and other~=name.."s" and api.matchesSelector(other,word,false,true) then safe=false; break end
        end
        local selected
        if safe then
            selected = word
        elseif job.ordered then
            local position, allVerified, first = 0, true, nil
            for _,row in ipairs(job.ordered) do
                local rowName = row.name
                local target = rowName == name or rowName == name.."s"
                if target or api.matchesSelector(rowName,word,false,true) then
                    local known = api.catalog[rowName] or {}
                    local confirmed = (known.pack and known.pack[1]) or (known.container and known.container[1])
                        or (known.drop and known.drop[1])
                    -- Count numbered variants only for a shared, confirmed noun.
                    if confirmed ~= word and not target then allVerified = false; break end
                    if api.protected(rowName) then allVerified = false; break end
                    if target and not first then first = position + 1 end
                    position = position + row.quantity
                end
            end
            if first and allVerified then selected = api.ordinal(first,word) end
        end
        local misses = c.packMiss[name] or {}
        if selected and not misses[job.selector.."/"..selected] then return selected end
    end
end

local function nextPack(c)
    c.packIndex = c.packIndex+1
    local job = c.packList[c.packIndex]
    if job then
        c.pack = job
        return issue("pack inspect","look in "..job.selector)
    end
    c.packsRead = true
    for _,dest in ipairs(c.packList) do
        for name in pairs(c.book.data[dest.name].loot) do
            if packCount(dest,name) > 0 then
                local word = packWord(c,dest,name)
                if word then
                    if c.preview then say("Confirmed hunt loot in "..dest.selector.." - "..name)
                    else
                        c.pack, dest.item, dest.word = dest, name, word
                        return issue("pack extract","get "..word.." from "..dest.selector)
                    end
                end
            end
        end
    end
    if not c.preview then
        c.blocked = true
        say("Some recorded loot is absent or ambiguous. Skipping those entries.")
    end
    c.skipPacks = true
    return advance("next bag")
end

local function deductPackItem(job)
    local item = job.item
    local function matches(name)
        return name == item or name == item.."s"
    end
    local name
    if job.ordered then
        for index,row in ipairs(job.ordered) do
            if matches(row.name) then
                name = row.name
                row.quantity = row.quantity - 1
                if row.quantity == 0 then table.remove(job.ordered,index) end
                break
            end
        end
    else
        name = job.items[item] and item or item.."s"
    end
    if not name or not job.items[name] then return false end
    local remaining = job.items[name]-1
    job.items[name] = remaining > 0 and remaining or nil
    return true
end

local function packReply(c,line)
    local job = c.pack
    if c.phase == "pack inspect" then
        local rows, ordered = c.packApi.contents(job,line)
        if rows==false then return stop("Could not verify backpack contents. No extraction attempted.") end
        if rows then
            job.items = rows
            job.ordered = ordered
            return advance("pack next")
        end
    elseif c.phase == "pack extract" then
        local ok = c.book:transfer(job,line,true)
        if ok==false then return stop("Unconfirmed backpack withdrawal. Check the item before selling.") end
        if ok then
            if not deductPackItem(job) then c.packsRead = false end
            local item = {name=job.item}
            if c.turningItems then c.turningItems[item.name] = true end
            if container(item) then
                c.handbacks[item.name] = (c.handbacks[item.name] or 0)+1
            else
                c.retrieved = item
            end
            c.fromBackpacks = (c.fromBackpacks or 0)+1
            c.justFromPack = item.name
            return advance("scan")
        end
        if line:match("^i don't see ") or line:match("^sorry, but ") or line:match("^you can't ") then
            local misses = c.packMiss[job.item] or {}
            misses[job.selector.."/"..job.word] = true
            c.packMiss[job.item] = misses
            job.text = nil
            c.packIndex = #c.packList
            c.packsRead = false
            return issue("pack inspect","look in "..job.selector)
        end
    end
end

local function inspectNext()
    local current = state
    if current.verifyBag then
        local name = current.verifyBag
        current.verifyBag = nil
        if uniqueBag(name) then
            for _, bag in ipairs(current.rows) do
                if bag.name == name and inspectBag(bag) then return end
            end
        end
    end
    -- Finish one verified item before opening the next chest. Still
    -- prefer freeing empty wrappers over extracting another nested bag.
    local immediately = current.atPost and current.extraction and not container(current.extraction.item)
    for index = current.nextBag, immediately and 0 or #current.rows do
        current.nextBag = index + 1
        if inspectBag(current.rows[index]) then return end
        if current.atPost and current.extraction and not container(current.extraction.item) then break end
    end
    if current.nested then
        local job = current.nested
        current.nested, current.bag, current.bagSelector = nil, job.bag, job.selector
        if job.recheck then
            current.lastBag = job.bag
            return advance("inspect ready")
        end
        current.saleKey = job.bag.name
        if prepareSale(job.bag) then return end
        current.blocked, current.left[job.bag.name] = true, true
        return advance("next bag")
    end
    if (current.preview or not current.extraction) and scanBackpacks(current) then return end
    if current.noLootContainers and not current.book and current.sold == 0 and current.bags == 0 and not current.coinsRecovered then
        return stop("No carried loot containers. Bring a loot bag, sack, or pouch to the shop.", true)
    end
    if current.preview then
        return stop("Preview complete. Closed containers were left closed.")
    end
    if current.extraction then
        local job = current.extraction
        current.extraction = nil
        if not container(job.item) and not api.coins(job.item.name) and not current.keepLoose[job.item.name] then
            for _, row in ipairs(current.rows) do
                if not row.equipped and row.name == job.item.name then
                    current.refused[job.item.name], current.blocked = true, true
                    current.left[job.item.name] = true
                    say("Left " .. job.item.name .. " in its container. An identical item is already carried loose.")
                    return advance("scan")
                end
            end
        end
        current.bag, current.bagSelector = job.bag, job.bagSelector
        current.item, current.extractWord = job.item, job.word
        return issue("extract", "get " .. job.selector .. " from " .. job.bagSelector)
    end
    if current.atPost and smith.begin(current) then return end
    for name in pairs(current.remainingBags) do current.left[name] = true end
    if current.blocked or next(current.remainingBags) then
        return stop("Finished. Some contents or containers were left behind.", true)
    end
    if next(current.keepLoose) then return stop("Finished. Refused items kept loose.", true) end
    stop("Finished.", true)
end

local function extractKey(current, item)
    return current.bag.name .. "\n" .. item.name
end

local function extractWords(current, item, rows)
    local missed = current.extractMisses[extractKey(current, item)]
    local result, seen = {}, {}
    local learned = current.extractHits[item.name]
    local function add(word, fallback)
        if not word or seen[word] or (missed and missed[word]) then return end
        if missed or fallback then
            -- A fallback adjective must not select coins or a different item.
            if word == "gold" or word == "silver" or word == "copper" then return end
            for _, row in ipairs(rows) do
                if row.name ~= item.name and api.matchesSelector(row.name, word, false, true) then return end
            end
        end
        seen[word] = true
        result[#result + 1] = word
    end
    if learned then add(learned, true) end
    local noun = container(item) and containerWord(item.name)
    if noun then add(noun) end
    for _, word in ipairs(api.unpackSelectors(item.name)) do
        if word ~= noun then add(word) end
    end
    return result
end

local function canExtractPack(current, item)
    if not item.lootPack then return true end
    -- Require a unique safe selector before adding another carried container.
    for _, row in ipairs(current.rows) do
        if api.matchesSelector(row.name, "pack", false) then return false end
    end
    return true
end

onContents = function(rows)
    local current = state
    if current.preview then
        local names = {}
        for _, row in ipairs(rows) do names[#names + 1] = row.name end
        say(current.bag.name .. " [" .. current.bagSelector .. "] contains " .. (#names > 0 and table.concat(names, ", ") or "nothing") .. ".")
        return advance("next bag")
    end
    if current.packed then
        -- Check the outer container without extracting anything or opening nested bags.
        local bag, nested = current.bag, false
        for _, row in ipairs(rows) do
            if container(row) then nested = true end
            if row.broken or api.protected(row.name) or (row.locked and not (current.atPost and smith.eligible(row)))
                or current.lockedBags[row.name] then
                current.blocked, current.left[bag.name] = true, true
                current.nestedNames[bag.name] = nil
                say("Left " .. bag.name .. " packed. It contains " .. row.name .. ".")
                return advance("next bag")
            end
        end
        if current.atPost and nested and current.lastBag ~= bag then
            if uniqueBag(bag.name) then current.nestedNames[bag.name] = true end
            -- Prefer simple containers first. After each payment scan again,
            -- since nested returns can shift all following ordinals.
            current.nested = current.nested or { bag = bag, selector = current.bagSelector }
            return advance("next bag")
        end
        current.saleKey = bag.name
        if prepareSale(bag) then return end
        current.blocked, current.left[bag.name] = true, true
        return advance("next bag")
    end
    if #rows == 0 then
        local key = "empty:" .. current.bag.name
        if not current.refused[key] then
            current.saleKey = key
            if prepareSale(current.bag) then return end
        end
        current.blocked = true
    else
        if uniqueBag(current.bag.name) then current.contentsByBag[current.bag.name] = rows end
        -- Sell any verified empty top-level wrapper first to free a slot for deeper nesting.
        for _, item in ipairs(rows) do
            if not item.broken and container(item) and (item.locked or (item.closed and current.lockedBags[item.name]))
                and not (current.atPost and smith.eligible(item)) then
                skipLocked(item)
            elseif not item.broken and not protected(item) and canExtractPack(current, item)
                and (not current.refused[item.name] or current.keepLoose[item.name])
                and (current.count < 25 or api.coins(item.name)) then
                local words = extractWords(current, item, rows)
                local selector, word = select(rows, item, words, false, false, false, true)
                if selector and (not current.extraction or container(current.extraction.item) and not container(item)) then
                    current.extraction = { bag = current.bag, bagSelector = current.bagSelector,
                        item = item, selector = selector, word = word }
                elseif not selector and #words == 0 and current.extractMisses[extractKey(current, item)] then
                    current.left[item.name] = true
                end
            end
        end
        if not current.extraction then
            current.remainingBags[current.bag.name] = true
        end
    end
    advance("next bag")
end

local function confirmedExtraction(receipt)
    local current = state
    local target = current.item
    -- The exact item and outer container have both been confirmed by the game.
    if not api.coins(target.name) then current.extractHits[target.name] = current.extractWord end
    local name = current.bag.name
    local known = current.contentsByBag[name]
    if known then
        for index, row in ipairs(known) do
            if row == target then
                if row.quantity > 1 and not api.coins(row.name) then row.quantity = row.quantity - 1
                else table.remove(known, index) end
                break
            end
        end
        -- A fresh look, using the sale selector, must confirm an empty bag.
        if #known == 0 then current.contentsByBag[name], current.verifyBag = nil, name end
    end
    if api.coins(target.name) then
        current.coinsRecovered = (current.coinsRecovered or 0) + (tonumber(receipt:match("^(%d+)%s+")) or 1)
        return inspectAgain()
    end
    if container(target) then
        current.contentsByBag[target.name] = nil
        local item = inventoryRow(receipt, false)
        if current.turningItems then current.turningItems[current.huntGuard.clean(item.name)] = true end
        if target.lootPack then
            current.lootPacks[item.name] = true
            item.lootPack = true
        end
        current.rows[#current.rows + 1] = item
        -- A nested container can change inventory order. Use the snapshot only if
        -- its normal selector identifies one object everywhere in the inventory.
        local noun = containerWord(item.name)
        local outerNoun = containerWord(name)
        if select(current.rows, item, { noun }, false, false, true) == noun
            and select(current.rows, item, { noun }, true, false, true) == noun
            and select(current.rows, current.bag, { outerNoun }, false, false, true) == outerNoun
            and select(current.rows, current.bag, { outerNoun }, true, false, true) == outerNoun then
            current.count = current.count + 1
            return inspectAgain()
        end
        return advance("scan")
    end
    local item = { name = target.name, quantity = 1 }
    current.rows[#current.rows + 1] = item
    current.count = current.count + 1
    -- A refusal applies to selling this item, not removing the next copy.
    -- Keep every rejected copy loose and recheck the emptied wrapper.
    if current.keepLoose[target.name] then return inspectAgain() end
    current.unpacked = true
    current.saleKey = item.name
    if prepareSale(item, true) then return end
    -- Extraction can reorder matching inventory entries. Scan before using a numbered selector.
    current.retrieved = target
    advance("scan")
end

local function observeInventory(line, lower)
    local current = state
    if lower == "items equipped:" then current.section, current.sawEquipped = "equipped", true; return end
    if lower == "items carried:" then current.section = "carried"; return end
    if lower:match("^your inventory totals ") and current.section == "carried" and current.sawEquipped then
        if current.turningItems then
            local counts = {}
            for _,row in ipairs(current.rows) do
                local name = current.huntGuard.clean(row.name)
                counts[name] = (counts[name] or 0) + row.quantity
            end
            for _,row in ipairs(current.rows) do
                local name = current.huntGuard.clean(row.name)
                row.unverifiedTurningItem = not row.equipped and
                    (not current.turningItems[name] or counts[name] ~= 1)
            end
        end
        if current.phase == "smith inventory" then return smith.inventory(current) end
        if current.justFromPack then
            local name = current.justFromPack
            current.justFromPack = nil
            if not uniqueBag(name) then return stop("Backpack item missing or duplicated. Check inventory.") end
            for _,row in ipairs(current.rows) do
                if row.name == name and (row.broken or row.equipped or protected(row)) then
                    return stop("The retrieved item is protected. Check inventory.")
                end
            end
        end
        if current.room == 1415 and current.preview and not current.previewReported then
            local loose = {}
            for _, row in ipairs(current.rows) do
                if not row.equipped and not row.broken and not protected(row) and not container(row) then
                    loose[#loose+1] = row.name
                end
            end
            say("With loot containers at Rurik, loose sale candidates first: " .. table.concat(loose, ", "))
            current.previewReported = true
        end
        for _, row in ipairs(current.rows) do
            if current.lootPacks[row.name] and not row.equipped and not row.broken and uniqueBag(row.name) then
                row.lootPack = true
            end
        end
        if current.packed then
            -- Only explicitly returned locks can increase the sale list.
            local counts = {}
            for _, row in ipairs(current.rows) do
                if not row.equipped and container(row) then
                    counts[row.name] = (counts[row.name] or 0) + row.quantity
                end
            end
            if current.remaining then
                for name, count in pairs(counts) do
                    local expected = (current.remaining[name] or 0) + (current.handbacks[name] or 0)
                    if count > expected and not current.refused[name] then
                        if current.soldBag == name then
                            return stop("Inventory still shows the sold container. Check it before restarting.")
                        end
                        current.refused[name], current.left[name], current.blocked = true, true, true
                    end
                end
            end
            current.remaining, current.soldBag, current.handbacks = counts, nil, {}
        end
        current.noLootContainers = true
        for _, row in ipairs(current.rows) do
            if not row.equipped and not row.broken and container(row) then
                current.noLootContainers = false
                break
            end
        end
        for name in pairs(current.contentsByBag) do
            if not uniqueBag(name) then current.contentsByBag[name] = nil end
        end
        if current.retrieved then
            local item = current.retrieved
            local chosen
            for _, row in ipairs(current.rows) do
                if not row.equipped and not row.broken and row.name == item.name then chosen = row; break end
            end
            if not chosen then return stop("The retrieved item was missing from the new inventory.") end
            current.saleKey = item.name
            current.retrieved = nil
            if prepareSale(chosen) then return end
            current.unpacked = nil
            current.refused[item.name], current.blocked = true, true
            current.left[item.name] = true
            say("Left " .. item.name .. " in inventory. No safe sale selector.")
        end
        return advance("next bag")
    end
    local label = current.section and (api.game and api.game.inventoryLabel(line) or line:match("^(.-)%s+%[[%d.]+%s+lbs?%]"))
    if label then
        local row = inventoryRow(label, current.section == "equipped", line)
        current.rows[#current.rows + 1] = row
        -- The trading post can return over 25 total slots including gear.
        -- Only carried items need temporary space for unpacking.
        if not row.equipped then current.count = current.count + row.quantity end
    end
end

local function observe(line)
    local current, lower = state, line:lower()
    local delay = tonumber(lower:match("^%[([%d.]+) sec%. delay%]$"))
    if delay then
        current.delayUntil = math.max(current.delayUntil, getEpoch() + delay + 0.25)
        if current.deadline then current.deadline = math.max(current.deadline, current.delayUntil + 6) end
        return
    end
    if lower:match("^your .+ just broke!") or lower:match("^you drop ") or lower:match("^you pick up ")
        or lower:match("^you place .+ within ") or lower:match("^you give ")
        or lower:match("^you put on ") or lower:match("^you strap ") then
        return stop("Inventory changed. Start again to rescan it.")
    end
    if lower:match("^%*%s+type%-ahead queue full[.!]") or lower == "** command queue cleared." then
        return stop(line)
    end
    if current.packed then
        -- The game prints these after payment, sometimes even after the delay line.
        local returned = lower:match("^the merchant hands back the (.+) you left inside%.$")
            or lower:match("^the merchant hands the (.+) back to you%.$")
        local discarded = lower:match("^the merchant throws away the (.+)%.$")
        if returned or discarded then
            if returned then
                local row = inventoryRow(returned, false)
                local name = row.name
                if current.atPost and (row.locked or row.closed) and smith.eligible(row) then
                    current.handbacks[name] = (current.handbacks[name] or 0) + 1
                    if current.turningItems then current.turningItems[current.huntGuard.clean(name)] = true end
                else
                    current.refused[name] = true
                end
                current.returned[#current.returned + 1] = returned
            else
                current.discarded[#current.discarded + 1] = discarded
            end
            if current.phase == "scan" then current.nextAt = getEpoch() + 0.5 end
            return
        end
    end
    if not current.deadline then return end
    local speech = lower:match("^[%a][%w'%-]* (%a+).-[,:]%s*\"")
    if speechVerbs[speech] then return end
    if current.trip and current.phase ~= "smith inventory" then return smith.observe(current, lower) end
    if current.phase == "sale" and (lower:match("^there is no shop here[!.]?$")
        or lower:find("shop is closed", 1, true)
        or lower:match("^the shop is closed[!.]?$") or lower:match("^shop is closed[!.]?$")
        or lower:match("^sorry, we don't buy things here[!.]?$")
        or lower:match("^we don't buy things here[!.]?$") or lower:match("^you cannot .- while in combat[!.]?$")) then
        return stop(line)
    end
    if current.phase == "pack inspect" or current.phase == "pack extract" then
        if current.character ~= api.character() or current.room ~= api.roomNumber() then
            return stop("Character or room changed.")
        end
        return packReply(current, lower)
    end
    if current.phase == "inventory" or current.phase == "smith inventory" then
        return observeInventory(line, lower)
    end
    local absent = lower == "i don't see what you are referring to." or lower:match('^i see no "')
        or lower:match([[^you don't have "]]) or lower:match('^you have no "')
    if (current.phase == "open" or current.phase == "inspect" or current.phase == "verify" or current.phase == "extract")
        and (lower:match("^it's locked[.!]?$") or lower:match("^it is locked[.!]?$")) then
        current.bag.locked, current.contents = true, nil
        local name = current.bag.name
        current.contentsByBag[name] = nil
        deferLock(current, current.bag)
        return advance(current.phase == "extract" and "scan" or "next bag")
    end
    if current.phase == "open" then
        local opened = lower:match("^you open (.+)%.$")
        if opened and api.normalize(opened) ~= current.bag.name then return stop("The game opened a different container.") end
        if opened or lower == "but it's already opened!" then
            current.bag.closed = false
            return advance("inspect ready")
        end
        if absent or lower:match("^you can't open ") or lower:match("^you cannot open ") then
            current.remainingBags[current.bag.name] = true
            return advance("next bag")
        end
    elseif current.phase == "inspect" or current.phase == "verify" then
        if lower == "there is nothing inside that." then
            if current.phase == "verify" then return advance("sell") end
            return onContents({})
        end
        if absent or lower:find("open it first before you can see", 1, true)
            or lower:find("can't see inside", 1, true) or lower:find("can't look in", 1, true) then
            current.remainingBags[current.bag.name] = true
            return advance("next bag")
        end
        local outer, list = lower:match("^inside (.+) you see (.+)$")
        if outer then
            if api.normalize(outer) ~= current.bag.name then return stop("The game inspected a different container.") end
            if current.phase == "verify" and not current.packed then return stop("The sale selector did not identify an empty container.") end
            current.contents = list
        elseif current.contents then
            if not lower:match("^[a-z0-9]") or lower:match("^you ") or lower:match("^%*") then
                return stop("The container listing was interrupted.")
            end
            current.contents = current.contents .. " " .. lower
        end
        if current.contents and #current.contents > 12000 then return stop("The container listing was too long.") end
        if current.contents and current.contents:sub(-1) == "." then
            local rows = contents(current.contents:sub(1, -2))
            current.contents = nil
            if not rows then return stop("Could not read the container listing.") end
            return onContents(rows)
        end
    elseif current.phase == "extract" then
        local item, outer = lower:match("^you remove (.+) from your (.+)%.$")
        if item then
            if api.normalize(outer) ~= current.bag.name or not sameLootItem(inventoryRow(item, false).name, current.item.name) then
                return stop("The game retrieved a different item. Check your inventory.")
            end
            return confirmedExtraction(item)
        end
        if lower:find("no room in your inventory", 1, true) or lower:find("too heavy", 1, true) then return stop(line) end
        if absent or lower:match([[^i don't see any "]]) then
            -- Recheck actual contents before changing keywords. Never repeat a
            -- failed word or retry an unconfirmed extraction on a timer.
            local quoted = lower:match('"([^"]+)"')
            if quoted and quoted ~= current.extractWord and quoted ~= current.bagSelector then return end
            local key = extractKey(current, current.item)
            local missed = current.extractMisses[key] or {}
            current.extractMisses[key], missed[current.extractWord] = missed, true
            current.contentsByBag[current.bag.name] = nil
            -- This exact reply confirms nothing moved. Verify just this
            -- container before the next word. Ambiguous misses still rescan.
            if quoted == current.extractWord and lower:match([[^i don't see any "[^"]+" in there[!.]$]])
                and uniqueBag(current.bag.name) then
                current.extraction, current.contents = nil, nil
                return advance("inspect ready")
            end
            return advance("scan")
        end
    elseif current.phase == "sale" then
        local amount, sold = lower:match("the merchant hands you (.-) for (.+)%.$")
        if sold then
            if api.normalize(sold) ~= current.item.name or api.broken(sold) or protected(current.item) then
                return stop("The merchant reported a different item. Check your inventory.")
            end
            if container(current.item) then current.bags = current.bags + 1 else current.sold = current.sold + 1 end
            trackPayout(current, amount)
            if api.sharedLoot then api.sharedLoot.remember("sale", current.item.name, current.saleWord) end
            if current.packed and container(current.item) then
                -- Only the outer container is quoted. Returned loot can change every ordinal.
                current.soldBag = current.item.name
                current.nestedNames[current.soldBag] = nil
                current.remaining[current.soldBag] = current.remaining[current.soldBag] - 1
                advance("scan")
                current.nextAt = getEpoch() + 0.5
                return
            end
            for index, row in ipairs(current.rows) do
                if row == current.item then
                    if row.quantity > 1 then row.quantity = row.quantity - 1 else table.remove(current.rows, index) end
                    break
                end
            end
            current.count = current.count - 1
            if container(current.item) then
                current.contentsByBag[current.item.name] = nil
                current.lootPacks[current.item.name] = nil
                current.remainingBags[current.item.name] = nil
            end
            return inspectAgain()
        end
        if absent then
            local name, word = current.item.name, current.saleWord
            current.saleMisses[name] = current.saleMisses[name] or {}
            current.saleMisses[name][word] = true
            if current.saleSelector ~= word and not container(current.item) then
                -- A numbered miss can be caused by inventory order. Check the bare word.
                current.bareSelector = word
                return advance("inspect bare sale")
            end
            if current.saleSelector == word and api.sharedLoot and api.sharedLoot.reject then
                api.sharedLoot.reject("sale", name, word)
            end
            if prepareSale(current.item) then return end
        end
        if absent or lower:find("that's not worth anything to me.", 1, true) == 1
            or lower:find("don't buy or repair that type of item", 1, true)
            or lower:find("sorry, not interested", 1, true) or lower:find("don't buy that", 1, true)
            or lower:find("won't buy that", 1, true) or lower:find("need to unready that item", 1, true) then
            if not absent and not container(current.item) and not lower:find("need to unready", 1, true) then
                current.keepLoose[current.item.name] = true
            else
                current.blocked = true
            end
            say("Left " .. current.item.name .. ". " .. line)
            current.refused[current.saleKey] = true
            current.left[current.item.name] = true
            current.unpacked = nil
            return advance("scan")
        end
    elseif current.phase == "bare sale" then
        local label = lower:match("^it looks like (.+)%.$")
        if not label and not absent then return end
        local name = current.item.name
        if label and api.normalize(label) == name and not api.broken(label) and not api.protected(name) then
            local matches = 0
            for _, row in ipairs(current.rows) do
                if row.name == name and not row.equipped and not row.broken then
                    matches = matches + row.quantity
                elseif row.name == name then
                    matches = 2
                    break
                end
            end
            if matches == 1 then
                current.saleSelector, current.bareSelector = current.saleWord, nil
                return advance("sell")
            end
        end
        current.bareSelector = nil
        if prepareSale(current.item) then return end
        current.refused[current.saleKey], current.blocked = true, true
        current.left[name], current.unpacked = true, nil
        say("Left " .. name .. ". Could not confirm a safe selector.")
        return advance("scan")
    end
end

local function tick()
    local current = state
    if not current then return end
    if current.character ~= api.character() then return stop("Character changed.") end
    if current.room ~= api.roomNumber() then
        if not current.trip then return stop("Unexpected room change.") end
        return smith.room(current)
    end
    local now = getEpoch()
    api.updateRoundtime(current, now)
    if now < math.max(current.nextAt, current.delayUntil, current.gmcpReadyAt, current.drainViewUntil or 0) then return end
    if current.deadline then
        if now >= current.deadline then stop("No confirmed reply to " .. current.phase .. ". Check your inventory.") end
        return
    end
    local refresh = hudRefresh()
    if refresh and (refresh.active or (refresh.pack and refresh.pack.request)) then return end
    if current.trip then
        if api.busy(current.tripSale) then return stop("Another activity started during the locksmith trip.") end
        return smith.tick(current)
    end
    if current.restart and not current.unpacked then
        stop("Restarting with a fresh inventory scan.")
        if not current.sellAll and current.atPost then return api.settings.command("sellhunt", "start") end
        return sellhunt.command("start", current.sellAll)
    end
    if current.phase == "scan" then
        current.nested, current.lastBag = nil, nil
        current.rows, current.section, current.sawEquipped, current.count, current.nextBag, current.extraction = {}, nil, nil, 0, 1, nil
        return issue("inventory", "inventory")
    elseif current.phase == "pack next" then return nextPack(current)
    elseif current.phase == "next bag" then return inspectNext()
    elseif current.phase == "inspect ready" then return issue("inspect", "look in " .. current.bagSelector)
    elseif current.phase == "verify empty" then return issue("verify", "look in " .. current.bagSelector)
    elseif current.phase == "inspect bare sale" then return issue("bare sale", "look at " .. current.bareSelector)
    elseif current.phase == "sell" then
        if current.packed and current.refused[current.item.name] then return advance("scan") end
        local command = current.packed and "shop sell " or "shop haggle sell "
        return issue("sale", command .. current.saleSelector .. " confirm")
    end
end

function sellhunt.isRunning() return state ~= nil end
sellhunt.stop = stop

function sellhunt.fromSellAll() return state and state.sellAll end

function sellhunt.command(action, sellAll, loose)
    local settings = api.settings
    if action == "haggle" or action == "haggle on" or action == "haggle off" then
        settings.sellHuntHaggle = action == "haggle on" or (action == "haggle" and not settings.sellHuntHaggle)
        if settings.saveHaggle then settings.saveHaggle() end
        local mode = settings.sellHuntHaggle and "Haggle ON. Unpack and haggle each item."
            or "Haggle OFF. Sell packed containers. Merchants can discard unwanted contents."
        return say(mode .. (state and " Setting applies on the next start or reset." or ""))
    end
    if action == "" then action = state and "stop" or "start" end
    if action == "reset" then
        if state then
            state.restart = true
            return say("Will start a fresh run once the current action is settled.")
        end
        action = "start"
    end
    if action == "stop" then
        if state then return stop("Stopped.") end
        return say("Stopped.")
    elseif action == "status" then
        local haggle = settings.sellHuntHaggle
        if state then haggle = not state.packed end
        local rows = {
            { "Session", state and "RUNNING" or "STOPPED", state and "green" or "red" },
            { "Haggle", haggle },
            { "Sale mode", haggle and "Unpack and haggle each item" or "Sell packed containers" },
        }
        if state then
            rows[#rows + 1] = { "Activity", state.preview and "Preview" or state.phase }
            rows[#rows + 1] = { "Containers sold", state.bags }
            if haggle then rows[#rows + 1] = { "Items sold", state.sold } end
            local nextHaggle = settings.sellHuntHaggle
            if state.sellAll then nextHaggle = settings.haggle end
            if haggle ~= nextHaggle then rows[#rows + 1] = { "Haggle next run", nextHaggle } end
            if state.trip then rows[#rows+1] = { "Locks opened", state.unlocked } end
        end
        if api.statusBox then return api.statusBox(title(state), api.version, rows) end
        return say(rows[1][2] .. ". Haggle " .. (haggle and "ON." or "OFF."))
    elseif action ~= "start" and action ~= "preview" then
        say("Use sellhunt start, stop, reset, status, preview, check, update, or rollback.")
        return say("sellhunt haggle [on|off] toggles between unpacking each item (on) and selling packed containers (off).")
    end
    if state then return say("Already running. Use sellhunt stop.") end
    if api.busy(loose and loose.tripSale) then return say("Stop other item and combat scripts first.") end
    local player, room = api.character(), api.roomNumber()
    if not player or not room then return say("Wait for character and room data to load.") end
    local guard, problem
    if not sellAll then
        guard, problem = sellhunt.readGuard(player)
        if problem then return say(problem) end
    end
    local now = getEpoch()
    state = {
        character = player, room = room, delayUntil = 0, gmcpReadyAt = 0, huntGuard = guard,
        loose = loose and loose.done or 0, sellAll = sellAll, atPost = smith and room == 1415 and action ~= "preview",
        locks = {}, visited = {}, nestedNames = {}, handbacks = {}, trips = 0, fees = 0, unlocked = 0,
        packed = not settings.sellHuntHaggle, returned = {}, discarded = {},
        startedAt = now, nextAt = now + 0.25, phase = "scan", preview = action == "preview",
        extractMisses = {}, extractHits = {}, keepLoose = {}, lootPacks = {}, remainingBags = {},
        handlers = {}, refused = {}, saleMisses = {}, contentsByBag = {}, lockedBags = {}, sold = 0, bags = 0,
        gold = 0, silver = 0, copper = 0, unknownPayouts = 0, left = {},
    }
    local current = state
    if sellAll then current.packed = not settings.haggle
    else
        current.book, current.packApi = backpackBook(player)
        current.packMiss = {}
        if guard and guard.turning then current.turningItems = {} end
    end
    if loose then
        current.tripSale = loose.tripSale
        if current.tripSale and current.tripSale.confirmedOnly then
            current.turningItems = {}
            for name in pairs(current.tripSale.pickups) do current.turningItems[name] = true end
        end
        current.startedAt, current.packed = loose.startedAt, not loose.haggle
        for _, payment in ipairs(loose.payouts) do trackPayout(current, payment) end
        if not current.packed then
            for _, item in ipairs(loose.items) do
                if item.reason == "merchant refused" then
                    current.keepLoose[item.name], current.left[item.name], current.refused[item.name] = true, true, true
                end
            end
        end
    end
    current.trigger = tempRegexTrigger([[^(.+)$]], function()
        if state == current then observe(matches[2]:match("^[%s%c]*(.-)[%s%c]*$")) end
    end)
    local function handler(event, callback)
        current.handlers[#current.handlers + 1] = registerAnonymousEventHandler(event, callback)
    end
    handler("sysDisconnectionEvent", function() stop("Disconnected.") end)
    handler("gmcp.Room.Info", function()
        if state ~= current or current.room == api.roomNumber() then return end
        if current.trip then smith.room(current) else stop("Room changed.") end
    end)
    handler("gmcp.Char.Status", function()
        if current.character ~= api.character() then stop("Character changed.") end
    end)
    handler("sysDataSendRequest", function(_, command)
        if current.sending then return end
        local text = command:lower():match("^%s*(.-)%s*$")
        local verb = text:match("^(%a+)%f[%A]")
        local looking = verb == "l" or verb == "look" or verb == "examine"
        -- A HUD inventory report cannot change already inspected pack contents.
        -- Only an overlapping container view can be mistaken for a pack reply.
        local containerView = looking and text:match("^%a+%s+in%s")
        if containerView and current.phase=="pack inspect" then
            current.drainViewUntil = getEpoch()+1
            current.packsRead = false
            return advance("scan")
        end
        local retry = looking and inspectPhases[current.phase]
        if current.deadline and retry then
            -- Ignore overlapping views and ask again after their output drains.
            current.contents, current.drainViewUntil = nil, getEpoch() + 1
            return advance(retry)
        end
        local shopAction = verb == "shop" and text:match("^shop%s+(%a+)")
        if inventoryCommands[verb] or shopCommands[shopAction] then
            return stop("An inventory command was sent (" .. verb .. "). Start again to rescan the containers.")
        end
        if verb == "logout" or verb == "quit" or verb == "exit" then return stop("Leaving the game.") end
        -- Movement stops on a confirmed room change. Chat and unrelated commands can run during a sale.
    end)
    current.timer = tempTimer(0.25, tick, true)
    say(current.preview and "Reading top-level loot containers."
        or current.packed and "Selling packed containers. Merchants can discard unwanted contents."
        or "Checking containers before haggling.")
    if loose and loose.initialInventory and current.atPost then
        current.rows, current.count, current.nextBag = {}, 0, 1
        for _, line in ipairs(loose.initialInventory) do
            observeInventory(line, line:lower())
        end
    end
end

return sellhunt
