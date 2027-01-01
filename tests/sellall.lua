-- Run the built package in a temporary profile. No client or shop connection.
local now, tick, observe, queue, output = 1000, nil, nil, {}, ""
gmcp={Char={Status={name="Tester"},Vitals={roundtime=0}},Room={Info={num=10}}}
lfs={mkdir=function() end, attributes=function(path) if path:match("Data$") then return "directory" end end}
yajl={to_string=function() return "{}" end, to_value=function() return {} end}
function getEpoch() return now end
function getMudletHomeDir() return arg[2] end
function echo(s) output=output..s end
function send(cmd) queue[#queue+1]=cmd end
function tempTimer(_,fn) tick=fn; return 1 end
function killTimer() tick=nil end
function tempRegexTrigger(_,fn) observe=fn; return 1 end
function killTrigger() observe=nil end
function registerAnonymousEventHandler() return 1 end
function killAnonymousEventHandler() end
assert(loadfile(arg[1]))()
local tools=DGItemTools
local function reply(line)
    assert(observe, "Stopped before "..line..output)
    matches={"",line}; observe()
end
local function wait(n)
    for i=1,n do now=now+0.25; if tick then tick() end end
end
local function expect(cmd)
    for i=1,80 do if queue[1] then break end; wait(1) end
    local got=table.remove(queue,1)
    assert(got==cmd,"expected "..cmd..", got "..tostring(got)..output)
end
local function done(text)
    wait(80)
    assert(not tools.isRunning() and output:find(text,1,true) and #queue==0,
        output.." Unexpected sends: "..table.concat(queue,", "))
end
local function inventory(equipped,carried)
    output=""
    tools.command("sellall","start")
    expect("inventory")
    reply("Items equipped:")
    for _,item in ipairs(equipped) do reply(item.." [1.0 lb] (on head)") end
    reply("Items carried:")
    for _,item in ipairs(carried) do reply(item.." [1.0 lb]") end
    reply("Your inventory totals 20.0 lbs.")
end
local snake="crude hand-carved ebony snake figurine"
local helm="slick hardened snakeskin helm"
local bag="large leather backpack"
local missing="I don't see what you are referring to."
local function sale(key) expect("shop haggle sell "..key.." confirm") end
local function paid(name) reply("The merchant hands you 38sp for the "..name..".") end
inventory({helm,"light leather buckler"},{bag,snake,helm,"round applewood buckler","broken bronze shield"})
sale("snake")
reply(">")
wait(24)
assert(#queue==0)
paid(snake)
reply("[8 sec. delay]")
wait(32)
assert(#queue==0)
sale("2 helm"); paid(helm)
sale("2 buckler"); paid("round applewood buckler")
done("Sold 3. Left 2.")
assert(DGSharedLootWords.sale[snake]=="snake")
inventory({"snakeskin cap"},{snake})
done("Sold 0. Left 1.")
inventory({helm},{snake,"broken "..helm})
done("Sold 0. Left 2.")
inventory({helm},{snake,"snake backpack"})
done("Sold 0. Left 2.")

-- Misses at every matching position should not repeat after an unrelated sale.
inventory({},{"orb","silver orb","gold coinage"})
sale("orb"); reply(missing)
expect("look at orb"); reply(missing)
expect("look at 2 orb"); reply(missing)
sale("2 orb"); reply(missing)
expect("look at 2 orb"); reply(missing)
sale("silver"); paid("silver orb")
sale("coinage"); paid("gold coinage")
done("Sold 2. Left 1.")
assert(not DGSharedLootWords.rejected("sale","orb","orb"))

-- Check the same table used by hunt packages, and the no-haggle path.
local catalog=tools.lootCatalog.selectors
assert(tools.lootCatalog.values["large jagged crystal"].cost==56)
assert(catalog["thin lacquered cherry bo staff"].ground[1]=="bo")
assert(catalog["heavily tarnished wall sconce"].drop[1]=="wall")
catalog["quartz tablet"]={shop={"quartz"},ground={"quartz"}}
tools.command("sellall","haggle off")
inventory({},{"quartz tablet","wooden torch","large jagged crystal"})
expect("shop sell quartz confirm"); paid("quartz tablet")
expect("shop sell torch confirm"); reply("That's not worth anything to me.  If you don't want it, perhaps you should give it away.")
expect("shop sell crystal confirm"); paid("large jagged crystal")
done("Sold 2. Left 1.")
tools.command("getall","preview"); expect("look")
reply("[Testing Ground]")
reply("A quartz tablet and a large red pewter tankard of hithual ale are here.")
reply("Obvious exits: north.")
assert(output:find("Pickup candidates (1): quartz tablet [quartz]",1,true),output)
inventory({},{"large jagged crystal"})
expect("shop sell crystal confirm"); reply(">")
done("Sale timed out.")
print("PASS: shared lookup, confirmed prefix, duplicate equipment, protected gear, refusals, misses, delays and timeout")

-- SellHunt uses the same word after extracting the figurine from a loot bag.
tools.command("sellhunt","start"); expect("inventory")
reply("Items equipped:"); reply("A "..helm.." [1.0 lb] (on head)")
reply("Items carried:"); reply("An open cloth bag [2.0 lbs]")
reply("Your inventory totals 3.0 lbs.")
expect("look in bag"); reply("Inside the open cloth bag you see a "..snake..".")
expect("get snake from bag"); reply("You remove a "..snake.." from your cloth bag.")
sale("snake"); paid(snake)
tools.command("sellhunt","stop")
print("PASS: SellHunt extraction and sale with equipped helm")

local function pickups(items)
    output=""
    tools.command("getall","start")
    expect("inventory")
    reply("Items equipped:")
    reply("Items carried:")
    reply("Your inventory totals 5.0 lbs.")
    expect("look")
    reply("[Crystal Cavern]")
    reply(items)
    reply("Obvious paths: west north.")
end
pickups("An embroidered lupine hide cloak, a cracked ruddy clay pottery shard, some yellowed ork teeth, and a quiver of oak arrows are here.")
expect("get lupine"); reply("You pick up an embroidered lupine hide cloak.")
expect("get ork"); reply("You pick up some yellowed ork teeth.")
expect("get pottery"); reply("You pick up a cracked ruddy clay pottery shard.")
done("Picked up 3. Left 1.")
pickups("A bronze tinkerer's hammer is here.")
expect("get tinkerer's"); reply("You pick up a bronze tinkerer's hammer.")
done("Picked up 1. Left 0.")
print("PASS: cavern keywords, apostrophe, and rejected quiver words")
pickups("A mining pick is here.")
expect("get mining");reply("You pick up a mining pick.")
done("Picked up 1. Left 0.")
