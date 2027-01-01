-- A single trip is owned by the sale that found the locks. Never accept a
-- movement echo as proof of arrival or a prompt as proof of a paid unlock.
local api, advance, issue, stop, say, select, noun = ...
local smith = {}
local post, stall = 1415, 5133
local roads = {
    {1394, "go door", "go door"}, {1396, "west", "east"},
    {1397, "west", "east"}, {1414, "west", "east"}, {stall, "go stall", "go exit"},
}
local lockTypes = {coffer = true, box = true, chest = true}
function smith.eligible(row)
    return lockTypes[noun(row.name)] and not row.equipped and not row.broken
        and not api.protected(row.name) and row.quantity == 1
end

local function makeJobs(c)
    local jobs, seen = {}, {}
    for _, row in ipairs(c.rows) do
        if smith.eligible(row) and (row.closed or row.locked) then
            local name = row.name
            seen[name] = (seen[name] or 0) + 1
            if seen[name] <= (c.locks[name] or 0) then
                local word = noun(name)
                local selector = select(c.rows, row, {word}, false, false)
                if selector then jobs[#jobs+1] = {name = name, selector = selector} end
            end
        end
    end
    return jobs
end

local function leaveLocked(c, reason)
    for name in pairs(c.locks) do c.left[name] = true end
    c.blocked = true
    stop(reason, true)
end

function smith.begin(c)
    if not next(c.locks) then return false end
    if c.trips >= 3 or c.noMoreTrips then
        leaveLocked(c, "Finished. Remaining locks kept for another run.")
        return true
    end
    local jobs = makeJobs(c)
    if #jobs == 0 then
        leaveLocked(c, "No safe selector for remaining locks.")
        return true
    end
    c.trip = {jobs = jobs, position = 0, index = 1}
    c.trips = c.trips + 1
    say(("Taking %d lock(s) to Skugz. The locksmith charges per item."):format(#jobs))
    advance("walk")
    return true
end

local function back(c, reason)
    if reason then
        c.noMoreTrips = true
        -- A partial batch may leave an unlocked first copy and a locked
        -- second one. Reopen both once at the post to distinguish them.
        if c.trip.index > 1 then c.locks = {} end
        say(reason .. " Returning to Rurik.")
    end
    c.trip.returning = true
    advance("walk")
end

function smith.room(c)
    local room = api.roomNumber()
    if room == c.room then return true end
    local trip = c.trip
    if trip and c.phase == "moving" and room and room == trip.expected then
        c.room, trip.position, trip.expected = room, trip.nextPosition, nil
        advance("walk")
        return true
    end
    stop("Unexpected room change. Check your location before restarting.")
    return false
end

function smith.inventory(c)
    local trip = c.trip
    if c.room ~= stall or not trip then return stop("Locksmith location changed.") end
    local fresh = makeJobs(c)
    if #fresh ~= #trip.jobs then return back(c, "Lock list changed.") end
    for i, job in ipairs(fresh) do
        if job.name ~= trip.jobs[i].name or job.selector ~= trip.jobs[i].selector then
            return back(c, "Lock order changed.")
        end
    end
    trip.jobs = fresh
    advance("next lock")
end

function smith.tick(c)
    local trip = c.trip
    if c.phase == "walk" then
        local i = trip.position
        if trip.returning and i == 0 then
            c.trip, c.contentsByBag = nil, {}
            return advance("scan")
        end
        if not trip.returning and i == #roads then
            c.rows, c.section, c.sawEquipped, c.count = {}, nil, nil, 0
            return issue("smith inventory", "inventory")
        end
        local dest = trip.returning and i - 1 or i + 1
        trip.expected, trip.nextPosition = dest == 0 and post or roads[dest][1], dest
        return issue("moving", trip.returning and roads[i][3] or roads[dest][2])
    elseif c.phase == "next lock" then
        local job = trip.jobs[trip.index]
        if not job then return back(c) end
        -- Posted hours are approximate. The first real unlock also checks
        -- availability, and a closed reply ends the trip at any point.
        trip.receipt = nil
        return issue("unlock", "shop unlock " .. job.selector)
    end
end

function smith.observe(c, line)
    local trip = c.trip
    if c.phase ~= "unlock" then return end
    local job = trip.jobs[trip.index]
    local already = line:match("^hmm%.+%s+it's not locked!") or line:match("^it's not locked[.!]")
    if line:find("shop is closed", 1, true) or line:find("shop's closed", 1, true)
        or line:match("^there is no shop here") or line:match("^the store is closed") then
        return back(c, "Skugz is closed.")
    elseif line:match("^you .- afford") or line:match("^you .- have enough")
        or line:match("^i don't see what you are referring to") or line:match("^you cannot .- while in combat") then
        return back(c, "Unlock refused. Remaining locks kept.")
    elseif line:match("^the locksmith accepts your ") or line:match('^the locksmith says, "today is your lucky day!') then
        trip.receipt = line
    elseif trip.receipt and not already then
        trip.receipt = trip.receipt .. " " .. line
    elseif not already then return end
    if not already then
        local receipt = trip.receipt:gsub("%s+", " ")
        if not receipt:find("the item is then returned to you.", 1, true)
            and not receipt:find("hands it back to you.", 1, true) then return end
        local item = receipt:match("unlocks (.-) with a small")
        local price = tonumber(receipt:match("^the locksmith accepts your (%d+)sp,"))
        if receipt:find("there is no charge.", 1, true) then price = 0 end
        if not price or not item or api.normalize(item) ~= job.name then
            return stop("Unexpected unlock receipt. Check inventory at Skugz before continuing.")
        end
        c.fees, c.unlocked = c.fees + price, c.unlocked + 1
    end
    c.locks[job.name] = c.locks[job.name] - 1
    if c.locks[job.name] == 0 then c.locks[job.name] = nil end
    -- Never pay twice for the same lock when the next open fails.
    c.visited[job.name] = true
    trip.index = trip.index + 1
    advance("next lock")
end
return smith
