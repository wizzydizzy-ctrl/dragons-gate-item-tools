-- getall [start|preview|stop|status|help|check|update|rollback]
-- The bare command toggles pickup or sale. Use sellall preview to review eligible items.
-- sellall and sellhunt each save their own haggle [on|off] switch.
-- A trigger can call expandAlias("getall") or expandAlias("sellall start").
-- Room pickup leaves food on the ground.
-- At Rurik's, sell eligible loose items first. Locked containers may trigger a paid trip to Skugz.
-- Personal backpacks, safety deposit boxes, equipped gear and broken items are protected.
local catalog, version, sharedLoot, lootValues, statusBox, makeSellHunt, abbreviate, game, makeSmith = ...
if not catalog then
    local directory = assert(debug.getinfo(1, "S").source:match("^@(.*/)"))
    catalog = assert(loadfile(directory .. "DragonGateItemSelectors.lua"))()
end

local tools = {
    protectsStartingInventory = true,
    verifiesTurningLoot = true,
    version = version or "1.1.0", haggle = not DGItemTools or DGItemTools.haggle ~= false,
    sellHuntHaggle = not DGItemTools or DGItemTools.sellHuntHaggle ~= false,
    -- Export the same references used by GetAll, SellAll and SellHunt.
    lootCatalog = { selectors = catalog, values = lootValues },
}
local running, sellhunt
local notBefore = 0
local preposition = { of = true, ["in"] = true, ["for"] = true, with = true, from = true, on = true, ["and"] = true }
local generic = { all = true, any = true, confirm = true, everything = true, up = true }

local function say(message)
    echo("\n[DG Items] " .. message .. "\n")
end

local function normalize(value)
    local name = value:lower():gsub("%s+", " "):match("^%s*(.-)%s*$")
    name = name:gsub("^a pair of ", ""):gsub("^a set of ", "")
    name = name:gsub("^an? ", ""):gsub("^some ", ""):gsub("^the ", ""):gsub("^%d+ ", "")
    return (name:gsub("^closed ", ""):gsub("^open ", ""))
end

local function protected(name)
    local guard = running and running.huntGuard or (sellhunt and sellhunt.guard())
    if guard and guard.names[guard.clean(name)] then return true end
    return name:match("%f[%a]backpacks?%f[%A]") or name:match("%f[%a]packs?%f[%A]$")
        or name:match("%f[%a]knapsacks?%f[%A]$")
        or name:match("%f[%a]safety[%s%-]+deposit%s+box%f[%A]")
end

local function verifiedSaleOverlap(target, other, word)
    local row = catalog[target]
    local exceptions = row and row.shopPrefixExceptions and row.shopPrefixExceptions[word]
    return exceptions and exceptions[other] == true
        and not (" "..other.." "):find(" "..word.." ",1,true)
end

local function broken(name)
    return name:lower():match("%f[%a]broken%f[%A]") ~= nil
end

local function coins(name)
    return name:match("^silver coins?$") or name:match("^gold coins?$") or name:match("^copper coins?$")
end

local function wordsIn(name)
    local words = {}
    for word in name:gmatch("[a-z][a-z0-9'-]*") do words[#words + 1] = word end
    return words
end

local function itemValue(name)
    return lootValues and (lootValues[name] or lootValues[name:gsub("^light ", "")]) or nil
end

local function food(name)
    local base = name:gsub("^half%-eaten ", ""):gsub("^partially eaten ", "")
    local row = catalog[base]
    local value = itemValue(base)
    return (row and (row.food or row.drink)) or (value and (value.kind == 17 or value.kind == 18))
        or name:match("%f[%a]waterskins?$")
        or name:match("%f[%a]canteens?$") or name:match("%f[%a]potions?$")
end

local function selectors(name, selling, includeRejected, unpacking)
    if coins(name) then return { "coin" } end
    local row, words = catalog[name] or {}, wordsIn(name)
    local candidates, seen = {}, {}
    local rejected = selling and row.shopMisses or (unpacking and row.containerMisses)
        or (not selling and not unpacking and row.groundMisses)
    local function add(word)
        local recheck = selling and row.shopRecheck and row.shopRecheck[word]
        if word and not includeRejected and ((rejected and rejected[word])
            or (not recheck and not unpacking and sharedLoot and sharedLoot.rejected
            and sharedLoot.rejected(selling and "sale" or "pickup", name, word))) then return end
        if word and not seen[word] and not preposition[word] and not generic[word] then
            candidates[#candidates + 1] = word
            seen[word] = true
        end
    end
    local function addEvidence(selectorsForAction)
        for _, observed in ipairs(selectorsForAction or {}) do
            if observed:match("^[a-z][a-z0-9'-]*$") then
                -- Expand a logged abbreviation only when one full word matches it.
                local full
                for _, word in ipairs(words) do
                    if word == observed then full = word; break end
                    if word:sub(1, #observed) == observed then
                        if full and full ~= word then full = false; break end
                        full = word
                    end
                end
                add(full)
            end
        end
    end
    if sharedLoot and not unpacking then
        local learned = (selling and sharedLoot.sale or sharedLoot.pickup)[name]
        if type(learned) == "string" and learned:match("^[a-z][a-z0-9'-]+$") then add(learned) end
    end
    if selling then
        addEvidence(row.shop)
        -- Keep exact merchant selectors that were confirmed in game.
        for _, exact in ipairs(row.shopExact or {}) do
            if exact:match("^[a-z][a-z0-9'-]+$") then add(exact) end
        end
    elseif unpacking then
        for _, word in ipairs(row.containerExact or {}) do add(word) end
        addEvidence(row.container)
    else
        for _, word in ipairs(row.groundExact or {}) do add(word) end
    end
    addEvidence(row.ground)
    addEvidence(row.container)
    if not selling then addEvidence(row.shop) end
    -- The object name can start well before the last word of the label.
    if row.word then add(row.word) end
    -- "barrel of water" and "quiver of arrows" need both kinds of noun candidates.
    for index, word in ipairs(words) do
        if preposition[word] and word ~= "and" then add(words[index - 1]); break end
    end
    addEvidence(row.candidate)
    add(words[#words])
    for index = #words - 1, 1, -1 do add(words[index]) end
    return candidates
end

local function roomNumber()
    return tonumber(gmcp and gmcp.Room and gmcp.Room.Info and gmcp.Room.Info.num)
end

local function character()
    return gmcp and gmcp.Char and gmcp.Char.Status and gmcp.Char.Status.name
end

local function updateRoundtime(state, now)
    local char = gmcp and gmcp.Char
    local remaining = tonumber(char and char.Vitals and char.Vitals.roundtime)
    if remaining and remaining >= 0 and remaining ~= state.lastRoundtime then
        state.lastRoundtime, state.gmcpReadyAt = remaining, now + remaining
    end
end

local function readyAt(state)
    return math.max(notBefore, state.delayUntil, state.gmcpReadyAt)
end

local function status(selling)
    if statusBox then
        local state = running and running.selling == selling and running
        local rows = { { "Session", state and "RUNNING" or "STOPPED", state and "green" or "red" } }
        if state then
            local now = getEpoch()
            updateRoundtime(state, now)
            local remaining = math.ceil(readyAt(state) - now)
            local activity = state.preview and "Preview" or selling and "Selling" or "Picking up"
            rows[#rows + 1] = { "Activity", activity }
            rows[#rows + 1] = { "Completed", state.done }
            if remaining > 0 then
                rows[#rows + 1] = { "Next command", ("%d seconds"):format(remaining), "yellow" }
            elseif state.target then
                rows[#rows + 1] = { "Current item", state.target.name }
            elseif state.phase == "scan" or state.phase == "count" then
                local report = (selling or state.phase == "count") and "Inventory" or "Room view"
                rows[#rows + 1] = { "Waiting for", report, "yellow" }
            end
        end
        if selling then
            local mode = tools.haggle
            if state then mode = state.haggle end
            rows[#rows + 1] = { "Haggle", mode }
        end
        if state and state.huntSale then return statusBox("SellHunt", tools.version, rows) end
        return statusBox(selling and "SellAll" or "GetAll", tools.version, rows)
    end
    local text = selling and "Selling stopped." or "Pickup stopped."
    if running and running.selling == selling then
        local state, now = running, getEpoch()
        updateRoundtime(state, now)
        local remaining = math.ceil(readyAt(state) - now)
        local activity = state.selling and "Selling" or "Picking up"
        if state.preview then activity = state.selling and "Previewing sales" or "Previewing pickups" end
        text = activity .. ". Completed " .. state.done .. "."
        if remaining > 0 then
            text = text .. (" Next command in %ds."):format(remaining)
        elseif state.target then
            text = text .. " Current item: " .. state.target.name .. "."
        elseif state.phase == "scan" or state.phase == "count" then
            text = text .. ((state.selling or state.phase == "count") and " Reading inventory." or " Reading the room.")
        end
    end
    say("v" .. tools.version .. ". " .. text .. " Haggle " .. (tools.haggle and "on." or "off."))
end

local function stop(reason, finished)
    local state = running
    if not state then return end
    running = nil
    if state.tripSale and finished ~= "handoff" then state.tripSale.finished = finished == true end
    if state.timer then killTimer(state.timer) end
    if state.trigger then killTrigger(state.trigger) end
    for _, handler in ipairs(state.handlers) do killAnonymousEventHandler(handler) end
    if reason then say(reason) end
end

local function finish()
    local state = running
    local verb = state.selling and "Sold" or "Picked up"
    if state.deferred then
        for i = #state.items, 1, -1 do
            if state.items[i].deferred then table.remove(state.items, i) end
        end
    end
    local skipped = #state.items
    stop(nil, state.deferred and "handoff" or true)
    say(("%s %d. Left %d."):format(verb, state.done, skipped))
    if skipped > 0 then
        local names = {}
        for _, item in ipairs(state.items) do
            names[#names + 1] = item.name .. (item.reason and " (" .. item.reason .. ")" or "")
        end
        say(table.concat(names, ", "))
    end
    if state.deferred then
        say("Checking the remaining loot containers.")
        local ticket = state.tripSale
        sellhunt.command("start", not state.huntSale, state)
        if ticket and not sellhunt.isRunning() and ticket.finished == nil then ticket.finished = false end
    end
end

local function removeItem(state, name)
    for index, item in ipairs(state.items) do
        if item.name == name or (coins(item.name) and coins(name)
            and item.name:gsub("s$", "") == name:gsub("s$", "")) then
            table.remove(state.items, index)
            if state.pickOrder then
                for position, entry in ipairs(state.pickOrder) do
                    if entry == item then table.remove(state.pickOrder, position); break end
                end
            end
            return true
        end
    end
end

local function cleanupSelection(state, reason)
    if state.target then state.target.reason = reason or state.target.reason end
    state.phase, state.target, state.deadline = "next", nil, nil
    state.selector, state.saleRecovery = nil, nil
end

local function acknowledgeItem(state, name)
    if sharedLoot and state.target and state.target.name == name and state.word and not state.interleaved then
        sharedLoot.remember(state.selling and "sale" or "pickup", name, state.word)
    end
    if not state.selling and not coins(name) then state.inventoryCount = state.inventoryCount + 1 end
    if removeItem(state, name) then state.done = state.done + 1 end
    -- Successful removals can change every selector's ordinal.
    state.tried = {}
    for _, item in ipairs(state.items) do
        item.next, item.skip, item.reason = 1, item.fixed, item.fixed and item.reason or nil
    end
    cleanupSelection(state)
end

local function ordinal(number, key)
    if game then return game.numbered(key, number) end
    if number == 1 then return key end
    return number .. " " .. key
end

local function selectNext(state)
    for _, item in ipairs(state.pickOrder or state.items) do
        if not item.skip then
            if not state.selling and state.inventoryCount >= 24 and not coins(item.name) then
                item.skip, item.fixed, item.reason = true, true, "one inventory slot reserved"
            elseif #item.candidates == 0 or item.next > #item.candidates then
                item.skip = true
                item.reason = item.reason or (state.selling and "no safe or accepted selector" or "no accepted selector")
            else
                local key = item.candidates[item.next]
                item.next = item.next + 1
                if item.missingWords and item.missingWords[key] then
                    item.reason = item.missingWords[key]
                    return
                end
                local row = catalog[item.name]
                local recheck = state.selling and row and row.shopRecheck and row.shopRecheck[key]
                if not recheck and sharedLoot and sharedLoot.rejected
                    and sharedLoot.rejected(state.selling and "sale" or "pickup", item.name, key) then return end
                local number = state.selling and (state.equippedOffsets[key] or 0) or 0
                for _, entry in ipairs(state.items) do
                    local row = catalog[entry.name] or {}
                    local rejected = state.selling and row.shopMisses or (not state.selling and row.groundMisses)
                    local matchesWord = (" " .. entry.name .. " "):find(" " .. key .. " ", 1, true)
                    if entry == item or (key == "coin" and coins(entry.name))
                        or (entry.candidates and entry.candidates[1] == key)
                        or (matchesWord and (state.selling or not (rejected and rejected[key]))) then
                        number = number + 1
                    end
                    if entry == item then break end
                end
                local selector = ordinal(number, key)
                if not state.tried[selector] then
                    state.tried[selector] = true
                    state.target, state.word, state.interleaved = item, key, false
                    return selector
                end
                -- Try the next candidate for this same item on the next tick.
                return
            end
        end
    end
    finish()
end

local function addItems(state, text)
    local conjunctions = { "a", "an", "some", "the" }
    for _, article in ipairs(conjunctions) do
        text = text:gsub(",?%s+and%s+" .. article .. "%s+", ", " .. article .. " ")
    end
    text = text:gsub(",?%s+and%s+(%d+%s+)", ", %1")
    for label in text:gmatch("[^,]+") do
        local name = normalize(label)
        if name:match("^[a-z0-9][a-z0-9'’()%- ]*$") then
            state.items[#state.items + 1] = {name = name, next = 1}
        end
    end
end

local function matchesSelector(name, key, selling, unpacking, saleTarget)
    -- Only confirmed item pairs can rule out a prefix on ordinary equipped gear.
    -- Callers never pass a target for checks against broken items or backpacks.
    local row = selling and saleTarget and catalog[saleTarget]
    local exceptions = row and row.shopPrefixExceptions and row.shopPrefixExceptions[key]
    if exceptions and exceptions[name] and not (" " .. name .. " "):find(" " .. key .. " ", 1, true) then
        return false
    end
    -- The game can also treat a whole word as an abbreviation for another item.
    for _, word in ipairs(wordsIn(name)) do
        if word:sub(1, #key) == key then return true end
    end
    local base = name:gsub("^broken%s+", ""):gsub("%s+%(broken%)$", "")
    for _, selector in ipairs(selectors(base, selling, true, unpacking)) do
        if selector:sub(1, #key) == key then return true end
    end
    return false
end

local function inWetBar(state)
    return not state.selling and (state.room == 1776 or state.roomTitle == "[Haunted House, Wet Bar]")
end

local function safeSelector(state, key, targetName)
    if inWetBar(state) and (("bar"):sub(1, #key) == key or ("wet"):sub(1, #key) == key) then return false end
    for name in pairs(state.protectedNames) do
        if matchesSelector(name, key, state.selling) then return false end
    end
    if not state.selling then return true end

    local offset = 0
    for _, name in ipairs(state.equipped) do
        if matchesSelector(name, key, true, false, targetName) then
            -- Only skip equipped matches with a whole matching word.
            if not (" " .. name .. " "):find(" " .. key .. " ", 1, true) then return false end
            offset = offset + 1
        end
    end
    state.equippedOffsets[key] = offset
    return true
end

local function recoverSale(state, reason, missing)
    local recovery = state.saleRecovery
    if recovery then
        recovery.reason = reason
    else
        local count = state.equippedOffsets[state.word] or 0
        for _, item in ipairs(state.items) do
            if item == state.target or matchesSelector(item.name, state.word, true) then count = count + 1 end
        end
        recovery = {
            failed = state.selector, first = state.selector, next = 1, count = count,
            reason = reason, declined = reason == "merchant refused", missing = missing,
        }
        state.saleRecovery = recovery
    end
    state.phase, state.deadline = "recoverSale", nil
end

local function nextSaleInspection(state)
    local recovery = state.saleRecovery
    if recovery.first then
        local selector = recovery.first
        recovery.first = nil
        return selector
    end
    while recovery.next <= recovery.count do
        local selector = ordinal(recovery.next, state.word)
        recovery.next = recovery.next + 1
        if not state.tried[selector] then return selector end
    end
    -- A sale elsewhere in the list resets ordinals. It cannot make a word appear
    -- if every inspected position was missing. Keep ambiguous misses local to this run.
    if recovery.missing and not recovery.sawItem and not state.interleaved then
        local item = state.target
        item.missingWords = item.missingWords or {}
        item.missingWords[state.word] = recovery.reason
        if recovery.count == 1 and sharedLoot and sharedLoot.reject then
            sharedLoot.reject("sale", item.name, state.word)
        end
    end
    cleanupSelection(state, recovery.reason)
end

local function declineSale(state)
    say("Skipped " .. state.target.name .. ". The merchant won't buy it here.")
    state.target.skip, state.target.fixed = true, true
    cleanupSelection(state, "merchant refused")
end

local function observeSaleInspection(state, lower, missing)
    local label = lower:match("^it looks like (.+)%.$")
    if not label and not missing then return end
    local recovery = state.saleRecovery
    state.phase, state.deadline = "recoverSale", nil
    if not label then return end
    recovery.sawItem = true
    if normalize(label) ~= state.target.name then return end
    if broken(label) or protected(state.target.name) or state.protectedNames[state.target.name] then return end
    -- An identical display name does not identify which copy is equipped.
    for _, equipped in ipairs(state.equipped) do
        if equipped == state.target.name then return end
    end
    if state.selector == recovery.failed and recovery.declined then return declineSale(state) end
    if state.tried[state.selector] then return end
    state.phase = "retrySale"
end

local function plan(state)
    local verifiedLoot = state.verifiedLoot
    local counts = {}
    if verifiedLoot then
        for _, item in ipairs(state.items) do
            local name = state.huntGuard.clean(item.name)
            counts[name] = (counts[name] or 0) + item.quantity
        end
    end
    for _, item in ipairs(state.items) do
        local name = verifiedLoot and state.huntGuard.clean(item.name)
        local verified = not verifiedLoot or (verifiedLoot[name] and counts[name] == 1)
        if not verified then
            state.protectedNames[item.name], item.reason = true, "unverified or duplicate pickup"
        end
        item.roomFixture = inWetBar(state) and (item.name == "bar" or item.name == "wet bar")
        if state.selling and state.room == 1415 and not state.preview and sellhunt
            and verified and not item.broken and not protected(item.name) and sellhunt.container(item) then
            state.deferred, item.deferred = true, true
        end
        if item.deferred or item.roomFixture or protected(item.name) or (state.selling and item.broken)
            or (not state.selling and food(item.name)) then
            state.protectedNames[item.name] = true
        end
    end
    -- A Wet Bar trip can have loose drops and no loot bag. In that case
    -- only unique, confirmed pickups qualify. Ordinary SellHunt still requires
    -- a container or a recorded deposit before starting at the post.
    if state.tripSale then
        if not state.sawEquipped or state.section ~= "carried" then
            return stop("Incomplete inventory at the trading post.")
        end
        if verifiedLoot then
            if sellhunt.hasDeposits(state.character) then state.deferred = true end
        elseif not state.deferred or state.huntGuard then
            local seen = {}
            for _, item in ipairs(state.items) do
                local name = item.name
                if seen[name] or not state.tripSale.pickups[name] or item.quantity > 1 then
                    state.protectedNames[name] = true
                    item.reason = "unverified or duplicate pickup"
                    if seen[name] then seen[name].reason = item.reason end
                end
                seen[name] = item
            end
            if sellhunt.hasDeposits(state.character) then state.deferred = true end
        end
    elseif state.huntSale and not state.deferred and sellhunt.hasDeposits(state.character) then
        -- A ledger alone never authorizes selling unrelated loose gear.
        state.deferred, state.items = true, {}
        if state.section == "carried" and state.sawEquipped and not state.inventoryDirty then
            state.initialInventory = state.inventoryLines
        end
        return finish()
    end
    if state.huntSale and not state.tripSale and not state.deferred then
        return stop("SellHunt. No carried loot containers. Loose inventory left alone.")
    end
    local list = {}
    for _, item in ipairs(state.items) do
        if state.protectedNames[item.name] then
            item.skip, item.fixed = true, true
            if item.roomFixture then item.reason = "room fixture"
            elseif protected(item.name) then item.reason = "protected container"
            elseif not state.selling then item.reason = "food"
            elseif item.broken then item.reason = "broken"
            else item.reason = item.reason or "same name as equipped or broken gear" end
        else
            item.candidates = {}
            for _, key in ipairs(selectors(item.name, state.selling)) do
                if safeSelector(state, key, item.name) then
                    item.candidates[#item.candidates + 1] = key
                end
            end
            if #item.candidates == 0 then
                item.skip, item.fixed = true, true
                item.reason = state.selling and "selector overlaps protected gear" or "selector overlaps protected loot"
            else
                list[#list + 1] = item.name .. " [" .. (item.candidates[1] or "unknown") .. "]"
            end
        end
    end
    -- Only hand off an untouched, complete scan. A loose sale or attempted
    -- sale still requires a new inventory so ordinals and handbacks are fresh.
    if state.huntSale and state.deferred and #list == 0 and state.section == "carried"
        and state.sawEquipped and not state.inventoryDirty then
        state.initialInventory = state.inventoryLines
    end
    state.inventoryLines = nil
    if not state.selling and lootValues then
        state.pickOrder = {}
        for index, item in ipairs(state.items) do
            item.roomOrder = index
            local value = itemValue(item.name)
            item.cost = coins(item.name) and math.huge or (value and value.cost or -1)
            state.pickOrder[#state.pickOrder + 1] = item
        end
        table.sort(state.pickOrder, function(a, b)
            if a.cost == b.cost then return a.roomOrder < b.roomOrder end
            return a.cost > b.cost
        end)
    end
    if state.preview then
        local label = state.selling and "Carried sale candidates" or "Pickup candidates"
        stop()
        say(label .. " (" .. #list .. "): " .. (#list > 0 and table.concat(list, ", ") or "none"))
    else
        state.phase, state.deadline = "next", nil
    end
end

local function observeRoom(state, line)
    local lower = line:lower()
    if lower:match("^it's too dark to see anything") or lower:match("^it is too dark to see anything") then
        if DGAutoLight and DGAutoLight.waitForLocalLight(state, line) then
            state.phase, state.deadline, state.roomTitle, state.text = "scan", nil, nil, ""
            return
        end
        return stop("The room is too dark to scan. Enable AutoLight or ready a light and retry.")
    end
    if line:match("^%[[^%[%]]+%]$") and not line:match("^%[%d") then
        state.roomTitle, state.text = line, ""
        return
    end
    if not state.roomTitle then return end
    if line:match("^Obvious exits:") or line:match("^Obvious paths:") or line == ">"
        or line:match("^%[%d+%].*>$") then return plan(state) end
    if line == "" or line:match("^%*") or line:match("^In the area ") or line:match("^In the room ") then return end
    local text = (state.text .. " " .. line:lower()):gsub("%s+", " "):match("^%s*(.-)%s*$")
    text = text:gsub("^.*[.!?]%s+", "")
    local description = text:match("^(.-)%s+is here[.!]$") or text:match("^(.-)%s+are here[.!]$")
    if description and (description:match("^an? ") or description:match("^some ")
        or description:match("^%d+ ") or description:match("^the ") or catalog[normalize(description)]) then
        addItems(state, description)
    end
    state.text = #text < 16000 and not text:match("[.!?]$") and text or ""
end

local function observeInventory(state, line)
    if state.huntSale then
        if line == "Items equipped:" then state.inventoryLines = {} end
        local lines = state.inventoryLines
        if lines and #lines < 120 then lines[#lines + 1] = line else state.inventoryLines = nil end
    end
    if line:match("^Items equipped:$") then state.section, state.sawEquipped = "equipped", true; return end
    if line:match("^Items carried:$") then state.section = "carried"; return end
    if state.section and line:match("^Your inventory totals ") then
        if state.selling then return plan(state) end
        if state.sawEquipped and state.section == "carried" then
            state.phase, state.deadline, state.section = "scan", nil, nil
        end
        return
    end
    if not state.section then return end
    local label = game and game.inventoryLabel(line) or line:match("^(.-)%s+%[[%d.]+%s+lbs?%]")
    if not label then return end
    local name = normalize(label)
    if not state.selling then
        state.inventoryCount = state.inventoryCount + (game and game.quantity(label) or tonumber(label:match("^%s*(%d+)%s+")) or 1)
        return
    end
    if state.section == "equipped" then
        if broken(line) or protected(name) then state.protectedNames[name] = true end
        state.equipped[#state.equipped + 1] = name
    elseif name ~= "" then
        state.items[#state.items + 1] = {name = name, next = 1, broken = broken(line),
            quantity = game and game.quantity(label) or tonumber(label:match("^%s*(%d+)%s+")) or 1}
    end
end

local function observeResult(state, line)
    local lower = line:lower()
    if state.phase == "get" and lower:find("no room in your inventory", 1, true) then
        return stop(("Inventory is full. Picked up %d."):format(state.done))
    end
    if lower:find("there is no shop here", 1, true) or lower:find("shop is closed", 1, true)
        or lower:find("we don't buy things here", 1, true) then return stop(line) end
    if lower == "you must stand up first!" or lower:find("command queue cleared", 1, true)
        or lower:find("type-ahead queue full", 1, true) then return stop(line) end
    local missing = lower:match('^i see no "([^"]+)"')
        or lower:match('^you have no "([^"]+)" in your inventory!')
        or lower:match([[^you don't have "([^"]+)" in your inventory!]])
    local notFound = missing or lower == "i don't see what you are referring to."
    local missingWord = missing and missing:gsub("^%d+%s+", "")
    if state.phase == "inspectSale" then
        return observeSaleInspection(state, lower, notFound and (not missing or missingWord == state.word))
    end
    if state.phase == "get" then
        local item = lower:match("^you pick up (.+)[.!]$")
        if item then return acknowledgeItem(state, normalize(item)) end
        if lower:find("too heavy to lift", 1, true) or lower:match("^you can[n']?t pick .+")
            or lower:match("^you cannot pick .+") then
            state.target.skip, state.target.fixed = true, true
            return cleanupSelection(state, line)
        end
    elseif state.phase == "sale" then
        local sold = lower:match("the merchant hands you .- for (.+)%.$")
        if sold then
            local name = normalize(sold)
            if broken(name) or protected(name) or state.protectedNames[name] then
                return stop("The merchant reported a protected item. Check your inventory.")
            end
            local listed
            for _, item in ipairs(state.items) do
                if item.name == name then listed = true; break end
            end
            if not listed then return stop("The merchant reported an item outside the sale list. Check your inventory.") end
            if state.room == 1415 then
                state.payouts[#state.payouts+1] = lower:match("the merchant hands you (.-) for ")
            end
            return acknowledgeItem(state, name)
        end
        if lower == "you need to unready that item so i can look at it." then
            return recoverSale(state, "merchant selected readied gear")
        end
        if lower:find("that's not worth anything to me.", 1, true) == 1 then return declineSale(state) end
        if lower:find("sorry, not interested", 1, true) or lower:find("don't buy that", 1, true)
            or lower:find("won't buy that", 1, true) then
            if state.saleRecovery then return declineSale(state) end
            return recoverSale(state, "merchant refused")
        end
        if notFound and (not missing or missingWord == state.word) then
            return recoverSale(state, line, true)
        end
    end
    if state.phase == "get" and notFound then
        if sharedLoot and sharedLoot.reject and state.target and state.word and not state.interleaved
            and (not missing or missingWord == state.word) then
            sharedLoot.reject("pickup", state.target.name, state.word)
        end
        cleanupSelection(state, line)
    elseif state.phase == "get" and (line == ">" or line:match("^%[%d+%].*>$")) then
        -- A prompt can arrive while a shop sale is still queued. Sales wait for the merchant or the deadline.
        cleanupSelection(state, "no matching reply")
    end
end

local function tick()
    local state = running
    if not state then return end
    if DGAutoLight then
        local waiting, finished = DGAutoLight.waiting(state)
        if waiting then return end
        if finished then
            local _, success = DGAutoLight.result()
            if not success then return stop("AutoLight could not confirm a light. Ready one and retry.") end
            state.phase, state.deadline, state.roomTitle, state.text =
                not state.selling and not state.preview and "count" or "scan", nil, nil, ""
            state.inventoryCount, state.items, state.equipped = 0, {}, {}
            state.section, state.sawEquipped, state.pickOrder = nil, nil, nil
            state.protectedNames, state.equippedOffsets, state.tried = {}, {}, {}
            state.target, state.selector, state.saleRecovery = nil, nil, nil
        end
    end
    if state.room ~= roomNumber() or state.character ~= character() then return stop("Room or character changed.") end
    local now = getEpoch()
    updateRoundtime(state, now)
    if now < readyAt(state) then return end
    if state.resetLoose and not state.deadline then
        stop()
        return tools.command("sellhunt", "start")
    end
    if state.deadline and now >= state.deadline then
        if state.phase == "scan" or state.phase == "count" then
            return stop("The game did not return a complete " .. ((state.selling or state.phase == "count") and "inventory." or "room view."))
        end
        if state.phase == "sale" then return stop("Sale timed out. Check your inventory.") end
        if state.phase == "inspectSale" then return stop("Item inspection timed out. Start a new sale when ready.") end
        cleanupSelection(state, "no matching reply")
    end
    if (state.phase == "scan" or state.phase == "count") and state.deadline then return end
    local command
    if state.phase == "scan" or state.phase == "count" then
        command = (state.selling or state.phase == "count") and "inventory" or "look"
    elseif state.phase == "recoverSale" then
        state.selector = nextSaleInspection(state)
        if not state.selector then return end
        state.phase, command = "inspectSale", "look at " .. state.selector
    elseif state.phase == "retrySale" then
        state.tried[state.selector] = true
        state.phase = "sale"
    elseif state.phase == "next" then
        local selector = selectNext(state)
        if not selector then return end
        state.phase = state.selling and "sale" or "get"
        state.selector = selector
        if not state.selling then command = "get " .. selector end
    else
        return
    end
    if state.phase == "sale" then
        command = (state.haggle and "shop haggle sell " or "shop sell ") .. state.selector .. " confirm"
    end
    state.deadline = now + (state.phase == "sale" and 15 or 6)
    notBefore = now + 0.4
    state.sending = true
    send(command)
    state.sending = false
end

local function activeCombat(ticket)
    if OldCemeteryHunt and OldCemeteryHunt.running then return true end
    if GrindShield and GrindShield.isRunning and GrindShield.isRunning() then return true end
    for _, entry in pairs(DGCombatPackages and DGCombatPackages.entries or {}) do
        if entry.isRunning() and not (ticket and entry == ticket.owner and entry.isSelling()) then return true end
    end
    return false
end

sellhunt = makeSellHunt and makeSellHunt({
    game = game, settings = tools, makeSmith = makeSmith,
    say = say, normalize = normalize, broken = broken, protected = protected, coins = coins,
    catalog = catalog, selectors = selectors, matchesSelector = matchesSelector, ordinal = ordinal, sharedLoot = sharedLoot,
    unpackSelectors = function(name) return selectors(name, false, false, true) end,
    character = character, roomNumber = roomNumber, updateRoundtime = updateRoundtime,
    verifiedSaleOverlap = verifiedSaleOverlap,
    statusBox = statusBox, version = tools.version,
    busy = function(ticket) return running ~= nil or activeCombat(ticket) end,
})

local function start(selling, preview, huntSale, ticket)
    if sellhunt and sellhunt.isRunning() then return say("SellHunt is active. Use sellhunt stop first.") end
    if running then
        if running.selling == selling then return status(selling) end
        return say(running.selling and "SellAll is active. Use sellall stop first."
            or "GetAll is active. Use getall stop first.")
    end
    local name, room = character(), roomNumber()
    if not name or not room then return say("Wait for character and room data to load, then retry.") end
    if huntSale and activeCombat(ticket) then return say("Stop other item and combat scripts first.") end
    local state = { selling = selling, preview = preview, room = room, character = name,
        huntSale = huntSale, tripSale = ticket, haggle = tools.haggle, startedAt = getEpoch(), payouts = {},
        phase = (selling or preview) and "scan" or "count", inventoryCount = 0,
        items = {}, protectedNames = {}, equipped = {}, equippedOffsets = {},
        tried = {}, handlers = {}, done = 0,
        delayUntil = 0, gmcpReadyAt = 0 }
    if huntSale then
        local guard, problem = sellhunt.readGuard(name)
        if problem then return say(problem) end
        if ticket and ticket.confirmedOnly and not guard then
            return say("No verified starting inventory for this GrindTurning sale.")
        end
        if (ticket and ticket.confirmedOnly) or (guard and guard.turning) then
            local names = {}
            if ticket then
                ticket.confirmedOnly = true
                for item in pairs(ticket.pickups) do names[guard.clean(item)] = true end
                ticket.pickups = names
            end
            state.verifiedLoot = names
        end
        state.huntGuard = guard
        state.haggle = tools.sellHuntHaggle
        say("SellHunt at Rurik. Selling eligible loose items first, then loot containers.")
    end
    running = state
    state.trigger = tempRegexTrigger([[^(.+)$]], function()
        if running ~= state then return end
        local line = matches[2]:match("^[%s%c]*(.-)[%s%c]*$")
        if DGAutoLight and DGAutoLight.waitForLocalLight(state, line) then
            state.phase, state.deadline, state.roomTitle, state.text = "scan", nil, nil, ""
            return
        end
        if DGAutoLight and DGAutoLight.isRunning() and not DGAutoLight.isDark(line) then return end
        if selling and (line:match("^Your .+ just broke!$") or line:match("^You break .+[.!]$")) then
            return stop("An item broke. Start a new sale to refresh inventory.")
        end
        local delay = tonumber(line:match("^%[([%d.]+) sec%. delay%]$"))
        if delay then
            state.delayUntil = math.max(state.delayUntil, getEpoch() + delay + 0.25)
            if state.deadline then state.deadline = math.max(state.deadline, state.delayUntil + 5) end
        elseif (state.phase == "scan" or state.phase == "count") and state.deadline then
            if selling or state.phase == "count" then observeInventory(state, line) else observeRoom(state, line) end
        else
            if selling and not state.preview and (line:match("^You pick up ") or line:match("^You drop ")
                or line:match("^You put on ") or line:match("^You remove ") or line:match("^You strap ")
                or line:match("^You give ") or line:match("^You place .+ within ")) then
                return stop("Inventory changed. Start a new sale when ready.")
            end
            if state.phase == "sale" or state.phase == "inspectSale" or state.phase == "get" then
                observeResult(state, line)
            end
        end
    end)
    local function register(event, handler)
        state.handlers[#state.handlers + 1] = registerAnonymousEventHandler(event, handler)
    end
    register("gmcp.Room.Info", function()
        if roomNumber() ~= state.room then stop("Room changed.") end
    end)
    register("gmcp.Char.Vitals", function() updateRoundtime(state, getEpoch()) end)
    register("sysDisconnectionEvent", function() stop("Disconnected.") end)
    register("sysDataSendRequest", function(_, command)
        -- Another item command can change the inventory order used by the sale.
        if state.sending or state.preview or (DGAutoLight and DGAutoLight.isRunning()) then return end
        if state.phase == "inspectSale" and command:lower():match("^%s*l%a*%s+at%s+") then
            return stop("Another item inspection was sent. Start a new sale when ready.")
        end
        local verb = command:lower():match("^%s*(%a+)")
        if state.huntSale and (verb == "open" or verb == "close" or verb == "unlock" or verb == "lock") then
            state.inventoryDirty, state.initialInventory = true, nil
        end
        if verb == "shop" or verb == "get" or verb == "take" or verb == "drop" or verb == "put"
            or verb == "wear" or verb == "ready" or verb == "remove" or verb == "unready" or verb == "give"
            or verb == "break" or verb == "throw" then
            stop("Another inventory command was sent. Start a new " .. (state.selling and "sale" or "pickup") .. " when ready.")
        end
    end)
    state.timer = tempTimer(0.25, tick, true)
    tick()
end

-- Keep the normal combat interlock for manual sales and every other
-- script. Grant one sale to the suspended Wet Bar run, including Skugz.
function tools.startTurningSale(owner, pickups, confirmedOnly)
    local entries = DGCombatPackages and DGCombatPackages.entries
    if not owner or not entries or entries.GrindTurning ~= owner or not owner.isSelling
        or not owner.isSelling() or not owner.isRunning() or not sellhunt
        or tools.isRunning() or roomNumber() ~= 1415 then return end
    local ticket = {owner = owner, pickups = pickups or {}, confirmedOnly = confirmedOnly == true}
    start(true, false, true, ticket)
    if running and running.tripSale == ticket then return ticket end
end

local itemCommands = "start stop status/stats help check update rollback preview"
local saleArguments = { haggle = "on off" }

function tools.command(mode, action)
    local selling = mode == "sellall" or mode == "sellcarried"
    if abbreviate then
        local problem
        local commands = itemCommands
        if selling or mode == "sellhunt" then commands = commands .. " haggle/haggling" end
        if mode == "sellhunt" then commands = commands .. " reset/restart/new" end
        action, problem = abbreviate(action, commands, saleArguments)
        if problem then return say(problem) end
    else
        action = (action or ""):lower():match("^%s*(.-)%s*$")
    end
    if mode == "sellhunt" and sellhunt then
        if action == "restart" or action == "new" then action = "reset" end
        if tools.release then
            if action == "check" or action == "update" then return tools.release.fetch(action) end
            if action == "rollback" then return tools.release.rollback() end
        end
        if running and running.huntSale then
            if action == "" or action == "stop" then return stop("SellHunt stopped.") end
            if action == "status" then return status(true) end
            if action == "reset" then
                running.resetLoose = true
                return say("SellHunt will rescan after the current action.")
            end
        end
        if roomNumber() == 1415 and not sellhunt.isRunning() and (action == "start" or action == "" or action == "reset") then
            return start(true, false, true)
        end
        return sellhunt.command(action)
    end
    if selling and sellhunt and sellhunt.fromSellAll() and (action == "" or action == "stop" or action == "status") then
        return sellhunt.command(action, true)
    end
    if selling and running and running.huntSale and (action == "" or action == "stop" or action == "status") then
        return say("SellHunt is active. Use sellhunt stop or sellhunt status.")
    end
    if action == "" then action = running and running.selling == selling and "stop" or "start" end
    if action == "stop" then
        if running and running.selling == selling then return stop("Stopped.") end
        return status(selling)
    end
    if action == "status" then return status(selling) end
    if tools.release then
        if action == "check" or action == "update" then return tools.release.fetch(action) end
        if action == "rollback" then return tools.release.rollback() end
    end
    if selling then
        local value = action:match("^haggle%s+(%a+)$")
        if action == "haggle" or value == "on" or value == "off" then
            tools.haggle = value == "on" or (not value and not tools.haggle)
            if tools.saveHaggle then tools.saveHaggle() end
            return say("Haggle " .. (tools.haggle and "on." or "off."))
        end
    end
    if action == "start" or action == "preview" then
        return start(selling, action == "preview")
    end
    say("Type getall or sellall to start or stop. Use status to check progress, or preview to review items."
        .. " SellAll also supports haggle [on|off].")
    if tools.release then say("Use check, update, or rollback with either command.") end
end

function tools.isRunning()
    return running ~= nil or sellhunt and sellhunt.isRunning() or false
end

function tools.activeMode()
    if running then return running.huntSale and "sellhunt" or running.selling and "sellall" or "getall" end
    if sellhunt and sellhunt.isRunning() then return sellhunt.fromSellAll() and "sellall" or "sellhunt" end
end

function tools.dispose()
    stop()
    if sellhunt then sellhunt.stop() end
    if tools.release then tools.release.cancel() end
    if tools.uninstall then killAnonymousEventHandler(tools.uninstall) end
end

if DGItemTools then DGItemTools.dispose() end
DGItemTools = tools
tools.uninstall = registerAnonymousEventHandler("sysUninstallPackage", function(_, name)
    if name == "DragonGateItemTools" and DGItemTools == tools then
        tools.dispose()
        DGItemTools = nil
    end
end)
