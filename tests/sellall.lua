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
expect("get arrow"); reply("You pick up a quiver of oak arrows.")
expect("get ork"); reply("You pick up some yellowed ork teeth.")
expect("get pottery"); reply("You pick up a cracked ruddy clay pottery shard.")
done("Picked up 4. Left 0.")
pickups("A bronze tinkerer's hammer is here.")
expect("get tinkerer's"); reply("You pick up a bronze tinkerer's hammer.")
done("Picked up 1. Left 0.")
print("PASS: cavern keywords, apostrophe, and singular quiver keyword")
pickups("A mining pick is here.")
expect("get mining");reply("You pick up a mining pick.")
done("Picked up 1. Left 0.")

-- Exercise both switches against the installed package and a temporary settings file.
local function hunt(command) tools.command("sellhunt",command) end
local function huntInventory(carried)
    expect("inventory")
    reply("Items equipped:")
    reply("A copper armor [8.0 lbs] (body armor)")
    reply("An open leather beltpouch [0.1 lb] (on belt)")
    reply("Items carried:")
    reply("An open large leather backpack [22.2 lbs]")
    reply("An open large leather backpack [7.5 lbs]")
    if gmcp.Room.Info.num == 10 then reply("A short iron mace [1.1 lb]") end
    for _,label in ipairs(carried) do reply(label.." [1.1 lb]") end
    reply("Your inventory totals 117.2 lbs.")
end
local function includes(text)
    assert(output:find(text,1,true),text.." missing from "..output)
end
local function startPacked(items)
    output=""
    hunt("")
    huntInventory(items)
end
assert(tools.haggle==false and tools.sellHuntHaggle==true)
hunt("hag")
assert(tools.sellHuntHaggle==false and tools.haggle==false)
hunt("haggle")
assert(tools.sellHuntHaggle==true and tools.haggle==false)
tools.command("sellall","haggle on")
hunt("haggle off")
hunt("status")
includes("Sell packed containers")
assert(tools.sellHuntHaggle==false and tools.haggle==true and #queue==0)
-- Save and restore independent flags without relying on the previous runtime.
local plainEncode,plainDecode=yajl.to_string,yajl.to_value
yajl.to_string=function(t)
    return '{"haggle":'..tostring(t.haggle)..',"sellHuntHaggle":'..tostring(t.sellHuntHaggle)..'}'
end
yajl.to_value=function(s)
    assert(s=='{"haggle":true,"sellHuntHaggle":false}',s)
    return {haggle=true,sellHuntHaggle=false}
end
tools.command("sellall","haggle on")
tools.dispose(); DGItemTools=nil
assert(loadfile(arg[1]))()
tools=DGItemTools
yajl.to_string,yajl.to_value=plainEncode,plainDecode
assert(tools.sellHuntHaggle==false and tools.haggle==true)
print("PASS: SellHunt independent switch, status and persisted modes")

local pouch,stained,box="An open handmade pouch","An open stained doeskin bag","A closed dented brass box"
startPacked({pouch,stained})
expect("look in pouch")
reply("Inside the open handmade pouch you see a closed dented brass box, an open crude bag,")
reply("and 4 silver coins.")
expect("shop sell pouch confirm")
reply(">"); wait(12); assert(#queue==0)
reply("The merchant hands you 1sp for the open handmade pouch.")
reply("[8 sec. delay]")
wait(15)
reply("The merchant hands the closed dented brass box back to you.")
reply("The merchant hands back the 4 silver coins you left inside.")
reply("The merchant throws away the small canteen.")
wait(17); assert(#queue==0)
huntInventory({box,stained})
expect("look in bag")
reply("Inside the open stained doeskin bag you see an open crude bag and a two-handed oak quarterstaff.")
expect("shop sell bag confirm")
reply("The merchant hands you 4gp+30sp for the open stained doeskin bag.")
huntInventory({box})
done("Finished.")
includes("4 gp, 31 sp"); includes("Handed back"); includes("dented brass box")
includes("4 silver"); includes("coins"); includes("Discarded by merchant"); includes("small canteen")
assert(not output:find("Items sold",1,true))
print("PASS: packed sales, no extraction, late returns, discards, subsequent bag and payout")

startPacked({"An open cloth bag",stained,"A broken box","A locked coffer","An open tiny sack"})
expect("look in bag")
reply("Inside the open cloth bag you see a broken bronze shield.")
expect("look in 2 bag")
reply("Inside the open stained doeskin bag you see an open crude bag.")
expect("shop sell 2 bag confirm")
paid("open stained doeskin bag")
huntInventory({"An open cloth bag","A broken box","A locked coffer","An open tiny sack"})
expect("look in bag")
reply("Inside the open cloth bag you see a broken bronze shield.")
expect("look in sack")
reply("Inside the open tiny sack you see an open large leather backpack.")
done("Some contents or containers")
includes("cloth bag"); includes("tiny sack")
print("PASS: duplicate selectors, broken items, locked containers, backpacks and equipped gear")

startPacked({"A closed old box",pouch,"An open steel chest"})
expect("open box"); reply("It's locked!")
expect("look in pouch"); reply("There is nothing inside that.")
expect("shop sell pouch confirm")
reply("Sorry, not interested.  We don't buy that kind of thing used.")
huntInventory({"A closed old box",pouch,"An open steel chest"})
expect("look in chest"); reply("Inside the open steel chest you see an open crude bag.")
expect("shop sell chest confirm"); paid("open steel chest")
huntInventory({"A closed old box",pouch})
done("Some contents or containers")
includes("old box"); includes("handmade pouch")
-- A returned box can arrive without its normal hand-back message.
startPacked({pouch})
expect("look in pouch"); reply("Inside the open handmade pouch you see a closed dented brass box.")
expect("shop sell pouch confirm"); paid("open handmade pouch")
huntInventory({box}); done("Some contents or containers")
includes("dented brass box")
startPacked({pouch})
expect("look in pouch"); reply("There is nothing inside that.")
expect("shop sell pouch confirm"); reply(">")
done("No confirmed reply")
startPacked({pouch})
expect("look in pouch"); reply("There is nothing inside that.")
expect("shop sell pouch confirm"); paid("open handmade pouch"); huntInventory({pouch})
done("Inventory still shows the sold")
print("PASS: refusal, locked box, timeout and stale inventory never repeat a sale")

output=""; hunt("preview"); huntInventory({pouch})
expect("look in pouch"); reply("Inside the open handmade pouch you see an open crude bag.")
done("Preview complete")
startPacked({pouch})
expect("look in pouch"); hunt("haggle on"); hunt("status"); includes("Haggle next run")
reply("Inside the open handmade pouch you see an open crude bag.")
expect("shop sell pouch confirm"); paid("open handmade pouch")
huntInventory({}); done("Finished.")
output=""; hunt("start"); huntInventory({pouch})
expect("look in pouch")
reply("Inside the open handmade pouch you see a mining pick.")
expect("get mining from pouch")
reply("You remove a mining pick from your open handmade pouch.")
sale("mining"); paid("mining pick")
expect("look in pouch"); reply("There is nothing inside that.")
sale("pouch"); paid("open handmade pouch")
done("Finished.")
print("PASS: preview, mode change during sale and original unpacking when enabled")

-- A Crystal Cavern loadout with loose gear, a nested pouch, and two closed chests.
hunt("haggle off")
local sack="An open musty doeskin sack"
local chest="A closed gilded chest"
local otherChest="A closed gilded bronze chest"
startPacked({"A mining pick",sack,chest,otherChest})
expect("look in sack")
reply("Inside the open musty doeskin sack you see an open beaded pouch and a closed old tattered vellum encyclopedia.")
expect("shop sell sack confirm"); paid("open musty doeskin sack")
huntInventory({chest,otherChest,"A mining pick"})
expect("open chest"); reply("You open the closed gilded chest.")
expect("look in chest"); reply("Inside the open gilded chest you see a polished bone.")
expect("shop sell chest confirm"); paid("open gilded chest")
huntInventory({otherChest,"A mining pick"})
expect("open chest"); reply("You open the closed gilded bronze chest.")
expect("look in chest"); reply("There is nothing inside that.")
expect("shop sell chest confirm"); paid("open gilded bronze chest")
huntInventory({"A mining pick"})
done("Finished.")
includes("Outer containers sold")
print("PASS: Crystal Cavern sack sold packed, chest selectors refreshed, loose gear untouched")

-- Simulate GMCP separately from command echoes. No movement while waiting.
local function arrive(command, room)
    expect(command)
    wait(2)
    assert(#queue==0)
    gmcp.Room.Info.num=room
    wait(1)
end
local function toSkugz()
    arrive("go door",1394)
    arrive("west",1396); arrive("west",1397); arrive("west",1414)
    arrive("go stall",5133)
end
local function toRurik()
    arrive("go exit",1414)
    arrive("east",1397); arrive("east",1396); arrive("east",1394)
    arrive("go door",1415)
end
local function closed(name) return "A closed "..name end
local function click(name,fee)
    reply("The locksmith accepts your "..fee.."sp, pulls out a set of expensive looking locksmithing tools and unlocks the closed "..name.." with a small 'click' sound. The")
    wait(2); assert(#queue==0)
    reply("item is then returned to you.")
end
local function atPost(items)
    -- No eligible loose items, so the first complete inventory suffices.
    startPacked(items)
end
local function openLock(selector)
    expect("open "..selector); reply("It's locked.")
end
local function number(n,word) return (n==1 and "" or n.." ")..word end
local locks={
    {"glossy platinum coffer",18},{"gold coffer",18},{"discolored bronze coffer",18},
    {"nicked titanium box",20},{"rusted bronze coffer",18},{"titanium chest",1},
    {"discolored steelwood coffer",18},{"gilded bronze chest",18},{"gilded chest",18},
    {"glittering titanium box",8},{"blackened brass box",18},{"titanium chest",61},
    {"old box",1},{"smooth iron chest",10},{"rusty iron box",8},{"old iron box",18},
    {"titanium coffer",20},{"bronze coffer",18},{"delicate silver box",8},{"crude gold box",24},
}
gmcp.Room.Info.num=1415
hunt("haggle off")
local carried,idx={},{}
for i,job in ipairs(locks) do
    local noun=job[1]:match("(%w+)$")
    idx[noun]=(idx[noun] or 0)+1
    job.selector=number(idx[noun],noun)
    carried[i]=closed(job[1])
end
local first={carried[1],carried[2],"An open darkened tigerskin sack"}
startPacked({first[1],first[2],first[3],"A small mottled marble mortar","A broken short iron sword"})
assert(tools.activeMode()=="sellhunt")
hunt("status"); includes("RUNNING")
expect("shop sell mortar confirm"); paid("small mottled marble mortar")
huntInventory(first)
openLock("coffer"); openLock("2 coffer")
expect("look in sack");reply("Inside the open darkened tigerskin sack you see an open spotted tigerskin pouch.")
expect("shop sell sack confirm");paid("open darkened tigerskin sack")
for i=3,#locks do reply("The merchant hands the closed "..locks[i][1].." back to you.") end
huntInventory(carried)
for i=3,#locks do openLock(locks[i].selector) end
toSkugz();huntInventory(carried)
for _,job in ipairs(locks) do
    expect("shop unlock "..job.selector)
    reply("You step forward and speak with the proprietor...")
    click(job[1],job[2])
end
toRurik();huntInventory(carried)
for _,job in ipairs(locks) do
    local word=job[1]:match("(%w+)$")
    expect("open "..word);reply("You open the closed "..job[1]..".")
    expect("look in "..word);reply("Inside the open "..job[1].." you see some gold coins, some silver coins, and a dark amulet.")
    expect("shop sell "..word.." confirm");paid("open "..job[1])
    reply("The merchant hands back the 26 silver coins you left inside.")
    table.remove(carried,1)
    huntInventory(carried)
end
done("Finished."); includes("341 sp");includes("Locks opened")
print("PASS: two loose locks and eighteen returned, identical chests, verified route, 20 receipts and packed sales")

-- SellAll sells loose gear before traveling, without inheriting SellHunt's toggle.
tools.command("sellall","haggle on")
local iron="old iron box"
inventory({helm},{snake,bag,closed(iron),"broken bronze shield"})
sale("snake"); paid(snake)
huntInventory({closed(iron),"broken bronze shield"})
assert(tools.activeMode()=="sellall")
openLock("box")
toSkugz();huntInventory({closed(iron),"broken bronze shield"})
expect("shop unlock box")
reply('The locksmith says, "Today is your lucky day!  There is no charge."  Pulling out a set of expensive looking locksmithing tools, the locksmith unlocks the closed')
reply(iron.." with a small 'click' sound and hands it back to you.")
toRurik();huntInventory({closed(iron),"broken bronze shield"})
expect("open box");reply("You open the closed old iron box.")
expect("look in box");reply("Inside the open old iron box you see some gold coins, some silver coins, and a mining pick.")
expect("get coin from box");reply("You remove 2 gold coins from your open old iron box.")
expect("get coin from box");reply("You remove 26 silver coins from your open old iron box.")
expect("get mining from box");reply("You remove a mining pick from your open old iron box.")
sale("mining");paid("mining pick")
expect("look in box");reply("There is nothing inside that.")
sale("box");paid("open old iron box")
done("Finished."); includes("SellAll Summary");includes("Coins unpacked");includes("28")
print("PASS: SellAll loose first, free unlock, both currencies, individual item and empty box haggled")

-- The server is authoritative even when the HUD says it is daytime.
DGHUD={controller={last_state={character={name="Tester"},clock={game_time="10:00 AM"}}}}
atPost({box});openLock("box")
toSkugz();huntInventory({box});expect("shop unlock box")
reply("Darn!  The shop is closed right now!")
toRurik();huntInventory({box});done("Remaining locks kept")
DGHUD=nil
atPost({box});openLock("box");arrive("go door",999);done("Unexpected room change")
startPacked({box});openLock("box");done("Some contents or containers")
gmcp.Room.Info.num=1415
atPost({box});openLock("box");toSkugz();huntInventory({box})
expect("shop unlock box");reply(">");done("No confirmed reply")
gmcp.Room.Info.num=1415
inventory({helm},{box});huntInventory({box});openLock("box")
tools.command("sellall","status"); includes("RUNNING")
tools.command("sellall",""); done("Stopped.")
print("PASS: live closed reply, unexpected room, non-Rurik, timeout, SellAll stop")

pickups("A blackened bronze full-plate mail is here.")
expect("get full-plate"); reply("You pick up a blackened bronze full-plate mail.")
done("Picked up 1. Left 0.")
print("PASS: blackened bronze full-plate selects full-plate immediately")

-- Nested bags stay last across fresh snapshots, even when returned first.
tools.command("sellall","haggle off")
local vault="A closed safety-deposit box"
inventory({helm},{pouch,stained,bag,vault,snake})
expect("shop sell snake confirm");paid(snake)
huntInventory({pouch,stained,vault})
expect("look in pouch");reply("Inside the open handmade pouch you see an open canvas sack.")
expect("look in bag");reply("There is nothing inside that.")
expect("shop sell bag confirm");paid("open stained doeskin bag")
huntInventory({pouch,vault})
expect("look in pouch");reply("Inside the open handmade pouch you see an open canvas sack.")
expect("shop sell pouch confirm");paid("open handmade pouch")
huntInventory({vault});done("Finished.")
print("PASS: SellAll packed mode sells loose first, nested last and excludes safety-deposit boxes")

local identical=closed("titanium chest")
atPost({identical,identical})
openLock("chest");openLock("2 chest");toSkugz()
huntInventory({identical,identical})
expect("shop unlock chest");click("titanium chest",1)
expect("shop unlock 2 chest");reply("Darn!  The shop is closed right now!")
toRurik();huntInventory({identical,identical})
expect("open chest");reply("You open the closed titanium chest.")
expect("look in chest");reply("There is nothing inside that.")
expect("shop sell chest confirm");paid("open titanium chest")
huntInventory({identical});openLock("chest");done("Some contents or containers")
print("PASS: partial batch sells only the unlocked duplicate and does not travel again")

hunt("haggle on")
local many={closed(iron)}
for i=1,20 do many[#many+1]="A broken helmet "..i end
atPost(many);openLock("box");toSkugz();huntInventory(many)
expect("shop unlock box");reply("Hmm...  It's not locked!")
toRurik();huntInventory(many)
expect("open box");reply("You open the closed old iron box.")
expect("look in box");reply("Inside the open old iron box you see a mining pick.")
expect("get mining from box");reply("You remove a mining pick from your open old iron box.")
sale("mining");paid("mining pick")
expect("look in box");reply("There is nothing inside that.")
sale("box");paid("open old iron box");done("Finished.")
print("PASS: already unlocked and 25 combined carried and equipped entries still allows haggling")

-- A music box is portable loot. The noun "box" addresses real boxes.
local music="delicately crafted gold music box"
local cloth="large baggy cloth bag"
local cheap="small cheap leather pouch"
local dark="darkened sack"
local stripe="small striped canvas pouch"
local fur="raccoonskin pack"
local function opened(name) return "An open "..name end
local function inside(key,name,items)
    expect("look in "..key)
    reply("Inside the open "..name.." you see "..items..".")
end
local function take(key,outer,label,name)
    expect("get "..key.." from "..outer)
    reply("You remove the "..label.." from your open "..name..".")
end
local function empty(key,name)
    expect("look in "..key);reply("There is nothing inside that.")
    sale(key);paid("open "..name)
end
local function refused()
    reply("Sorry, not interested.  We don't buy that kind of thing used.")
end
atPost({opened(cloth)})
inside("bag",cloth,"a closed "..music)
take("music","bag","closed "..music,cloth)
sale("music");paid("closed "..music)
empty("bag",cloth)
done("Finished.")
print("PASS: the gold music box uses music for removal and sale, then checks the empty bag")

-- A pair of merchant refusals must not prevent subsequent containers being emptied.
local wrappers={opened("hemp pouch"),opened("hemp bag"),opened(dark),opened(stripe)}
atPost(wrappers)
inside("pouch","hemp pouch","some stale bread")
take("bread","pouch","stale bread","hemp pouch")
sale("bread");refused()
huntInventory({"Some stale bread",(table.unpack or unpack)(wrappers)})
empty("pouch","hemp pouch")
inside("bag","hemp bag","a cold cherry tart")
take("tart","bag","cold cherry tart","hemp bag")
sale("tart");refused()
huntInventory({"Some stale bread","A cold cherry tart",opened("hemp bag"),opened(dark),opened(stripe)})
empty("bag","hemp bag")
inside("sack",dark,"some stale bread")
take("bread","sack","stale bread",dark)
empty("sack",dark)
inside("pouch",stripe,"a cold cherry tart")
take("tart","pouch","cold cherry tart",stripe)
empty("pouch",stripe)
done("Finished.");includes("stale bread");includes("cold cherry tart")
print("PASS: a second bread and tart stay loose without a repeat sale and all four wrappers are sold")

atPost({opened(cheap)})
inside("pouch",cheap,"a closed "..fur)
take("pack","pouch","closed "..fur,cheap)
empty("pouch",cheap)
expect("open pack");reply("You open the closed "..fur..".")
inside("pack",fur,"a steelwood handled iron flanged mace")
take("flanged","pack","steelwood handled iron flanged mace",fur)
sale("flanged");paid("steelwood handled iron flanged mace")
empty("pack",fur)
done("Finished.")
print("PASS: a nested raccoonskin pack is inspected, emptied and sold")

atPost({closed(fur),opened(cheap),opened(dark),opened(stripe)})
inside("pouch",cheap,"a closed "..fur)
inside("sack",dark,"an open large leather backpack")
inside("2 pouch",stripe,"a broken helm")
done("Some contents or containers"); includes("small cheap leather");includes(dark)
print("PASS: personal packs, ambiguous copies, backpacks and broken gear stay protected")

atPost({opened(cloth)})
inside("bag",cloth,"a brass keepsake")
expect("get keepsake from bag");reply([[I don't see any "keepsake" in there!]])
inside("bag",cloth,"a brass keepsake")
take("brass","bag","brass keepsake",cloth)
sale("keepsake");paid("brass keepsake")
empty("bag",cloth)
done("Finished.")
print("PASS: a failed extraction rechecks the bag and retries another keyword")

atPost({opened(cloth),opened(dark)})
inside("bag",cloth,"a trinket")
expect("get trinket from bag");reply([[I don't see any "trinket" in there!]])
inside("bag",cloth,"a trinket")
inside("sack",dark,"a small iron animal snare")
take("animal","sack","small iron animal snare",dark)
sale("animal");paid("small iron animal snare")
empty("sack",dark)
done("Some contents or containers");includes("trinket")
print("PASS: exhausted words keep a full bag safe while other sales finish")

-- Restart at Rurik with both rejected foods already loose and four leftovers.
local previous={"Some stale bread","A cold cherry tart",opened(cloth),opened(cheap),opened(dark),opened(stripe)}
startPacked(previous)
sale("bread"); refused(); expect("look at bread");reply("It looks like some stale bread.")
sale("tart"); refused(); expect("look at tart");reply("It looks like a cold cherry tart.")
huntInventory(previous)
inside("bag",cloth,"a closed "..music)
take("music","bag","closed "..music,cloth)
sale("music");paid("closed "..music)
empty("bag",cloth)
inside("pouch",cheap,"a closed "..fur)
inside("sack",dark,"some stale bread")
take("bread","sack","stale bread",dark)
empty("sack",dark)
inside("2 pouch",stripe,"a cold cherry tart")
take("tart","2 pouch","cold cherry tart",stripe)
empty("2 pouch",stripe)
take("pack","pouch","closed "..fur,cheap)
empty("pouch",cheap)
expect("open pack");reply("You open the closed "..fur..".")
empty("pack",fur)
done("Refused items kept loose.");includes("stale bread");includes("cold cherry tart")
print("PASS: restart clears all four remaining bags after two loose item refusals")

-- The original line wrapped in the middle of two weapon names.
atPost({opened(cloth)})
expect("look in bag")
reply("Inside the open large baggy cloth bag you see a closed delicately crafted gold music box, a steelwood handled iron flanged mace, a steelwood handled iron")
reply("flanged mace, a closed small iron animal snare, a steelwood handled iron flanged mace, a steelwood handled iron flanged mace, a steelwood handled iron")
reply("flanged mace, and a small canteen.")
take("music","bag","closed "..music,cloth)
sale("music");paid("closed "..music)
for i=1,5 do
    if i==3 then
        take("animal","bag","closed small iron animal snare",cloth)
        sale("animal");paid("closed small iron animal snare")
    end
    take("flanged","bag","steelwood handled iron flanged mace",cloth)
    sale("flanged");paid("steelwood handled iron flanged mace")
end
take("canteen","bag","small canteen",cloth)
sale("canteen");refused()
huntInventory({"A small canteen",opened(cloth)})
empty("bag",cloth)
done("Refused items kept loose.");includes("small canteen")
print("PASS: wrapped eight-item bag, five identical weapons, snare, music box and rejected canteen")

-- A missing noun does not make a similarly named broken object safe.
atPost({opened(cloth)})
inside("bag",cloth,"a brass keepsake and a broken brass helm")
expect("get keepsake from bag")
reply([[I don't see any "keepsake" in there!]])
inside("bag",cloth,"a brass keepsake and a broken brass helm")
done("Some contents or containers");includes("brass keepsake")
print("PASS: fallback cannot select broken gear in the same bag")

-- After five mace payments the Jan 1 sack was still holding a quiver.
-- Keep extraction and sale separate, even if somebody already checked the sack.
local hemp="crafted hemp sack"
local yew="quiver of painted yew arrows"
local flanged="steelwood handled iron flanged mace"
atPost({opened(hemp)})
inside("sack",hemp,"a "..flanged..", a "..flanged..", a "..flanged..", a "..flanged..", a "..flanged..", and a "..yew)
for i=1,5 do
    take("flanged","sack",flanged,hemp)
    sale("flanged"); paid(flanged)
    reply("[7 sec. delay]")
    wait(28); assert(#queue==0, "Did not respect the shop delay")
end
take("arrow","sack",yew,hemp)
sale("arrow"); reply(">"); wait(8); assert(#queue==0)
paid(yew)
empty("sack",hemp)
done("Finished."); includes("Items sold"); includes("Containers sold")
print("PASS: five maces, singular arrow, separate quiver payment, verify sack empty, sell sack")

atPost({opened(hemp)})
inside("sack",hemp,"a "..yew)
expect("get arrow from sack")
reply([[I don't see any "arrow" in there!]])
inside("sack",hemp,"a "..yew)
done("Some contents or containers");includes(hemp);includes("quiver of");includes("arrows")
print("PASS: failed arrow retrieval never sells a loaded sack or retries four rejected keywords")

local pear="glistening pear cut gem"
atPost({opened(cheap)})
inside("pouch",cheap,"a "..pear)
take("pear","pouch",pear,cheap)
sale("pear");paid(pear)
empty("pouch",cheap)
done("Finished.")
print("PASS: use pear first in the pouch and at the shop")

atPost({opened(hemp),opened(cloth)})
inside("sack",hemp,"a polished keepsake")
expect("get keepsake from sack");reply([[I don't see any "keepsake" in there!]])
inside("sack",hemp,"a polished keepsake")
take("polished","sack","polished keepsake",hemp)
sale("keepsake");paid("polished keepsake")
empty("sack",hemp)
inside("bag",cloth,"a polished keepsake")
take("polished","bag","polished keepsake",cloth)
sale("keepsake");paid("polished keepsake")
empty("bag",cloth)
done("Finished.")
print("PASS: only verified alternative words carry over to a second bag")

local bolts="quiver of black fletched wooden bolts"
tools.command("sellall","haggle on")
inventory({}, {yew,bolts})
sale("arrow"); paid(yew)
sale("bolt"); paid(bolts)
done("Sold 2. Left 0.")
print("PASS: SellAll uses arrow and bolt for loose quivers")

-- A clear negative reply permits another look, never a blind sale.
atPost({opened(hemp)})
inside("sack",hemp,"a "..yew.." and a broken wooden dart")
take("arrow","sack",yew,hemp)
sale("arrow");paid(yew)
done("Some contents or containers");includes(hemp)
print("PASS: ammo can be sold alone without selling a sack with broken contents")

atPost({opened(hemp)})
inside("sack",hemp,"a "..yew)
expect("get arrow from sack");reply("I don't see what you are referring to.")
huntInventory({opened(hemp)})
inside("sack",hemp,"a "..yew)
done("Some contents or containers");includes(hemp)
print("PASS: ambiguous failure still requires a full scan before inspecting the sack")

atPost({opened(hemp)})
inside("sack",hemp,"a "..yew)
take("arrow","sack",yew,hemp)
sale("arrow");reply(">");done("No confirmed reply to sale")
print("PASS: no repeat sale or sack command after an unconfirmed quiver offer")

atPost({opened(hemp)})
inside("sack",hemp,"a "..yew)
take("arrow","sack",yew,hemp)
sale("arrow");paid(yew)
inside("sack",hemp,"an open large leather backpack")
done("Some contents or containers");includes(hemp)
print("PASS: a fresh look finding a backpack overrides the cached empty sack")

atPost({opened(hemp)})
inside("sack",hemp,"a "..yew.." and a "..bolts)
take("arrow","sack",yew,hemp)
sale("arrow");paid(yew)
take("bolt","sack",bolts,hemp)
sale("bolt");paid(bolts)
empty("sack",hemp)
done("Finished.")
print("PASS: mixed arrow and bolt quivers are removed and sold independently")

-- A single SellHunt handoff is the only exception to the combat interlock.
do
    local previous=DGCombatPackages
    local owner={isRunning=function() return true end, isSelling=function() return true end}
    DGCombatPackages={entries={GrindTurning=owner}}
    gmcp.Room.Info.num=1415
    hunt("haggle on")
    hunt("start")
    done("Stop other item and combat scripts first")
    DGCombatPackages.entries.Other={isRunning=owner.isRunning}
    assert(not tools.startTurningSale(owner,{}))
    DGCombatPackages.entries.Other=nil
    gmcp.Room.Info.num=1776
    assert(not tools.startTurningSale(owner,{}))
    gmcp.Room.Info.num=1415
    local ticket=assert(tools.startTurningSale(owner,{["mining pick"]=true,["iron shield"]=true}))
    huntInventory({"A mining pick","An iron shield","An iron shield","A short iron mace"})
    sale("mining");paid("mining pick")
    done("Sold 1.")
    assert(ticket.finished)
    ticket=assert(tools.startTurningSale(owner,{}))
    huntInventory({"A mining pick",opened(cloth)})
    sale("mining");paid("mining pick")
    huntInventory({opened(cloth)})
    assert(ticket.finished==nil and tools.activeMode()=="sellhunt")
    empty("bag",cloth)
    done("Finished.")
    assert(ticket.finished)
    ticket=assert(tools.startTurningSale(owner,{}))
    huntInventory({opened(cloth)})
    expect("look in bag")
    hunt("stop")
    assert(ticket.finished==false and not tools.isRunning())
    ticket=assert(tools.startTurningSale(owner,{}))
    expect("inventory")
    reply("Items equipped:")
    reply("A closed ribbon tied satin clerical bag [0.1 lbs] (on belt)")
    reply("Items carried:")
    reply("An open large leather backpack [23.5 lbs]")
    reply("A closed raccoonskin pack [2.5 lbs]")
    reply("A closed ribbon tied satin clerical bag [0.1 lbs]")
    reply("Your inventory totals 38.2 lbs.")
    done("Left behind             ribbon tied satin clerical bag")
    assert(ticket.finished)
    DGCombatPackages=previous
    print("PASS: Wet Bar handoff, manual sale interlock, loose loot, duplicates, bags, cancellation and equipped collision")
end

if DGCore and DGCore.modules.huntPacks then
    local api, label, name = DGCore.modules.huntPacks, "large leather backpack", "mining pick"
    local book = assert(api.load("Tester"))
    assert(book:snapshot(label,{["iron shield"]=1, ["small lantern"]=1},2))
    assert(not book:canStore(label,"iron shield") and not book:canStore(label,"broken club"))
    local job = {name=label,item=name}
    assert(not book:transfer(job,"You place the iron shield within your open large leather backpack.",false))
    assert(not api.load("Tester"):pending())
    assert(book:transfer(job,"You place the mining pick within your open large leather backpack.",false))
    local function readPacks(first,second)
        expect("look in backpack")
        reply("Inside the open large leather backpack you see "..first..".")
        expect("look in 2 backpack")
        reply("Inside the open large leather backpack you see "..second..".")
    end
    gmcp.Room.Info.num=1415
    hunt("haggle on")
    hunt("preview");huntInventory({})
    readPacks("an iron shield and a small lantern","a mining pick and a wooden torch")
    done("Confirmed hunt loot in 2 backpack - mining pick")
    assert(api.load("Tester"):pending())
    startPacked({})
    readPacks("a mining pick and an iron shield","a mining pick")
    done("ambiguous")
    assert(api.load("Tester"):pending())
    startPacked({})
    readPacks("an iron shield and a small lantern","a mining pick and a wooden torch")
    expect("get mining from 2 backpack")
    reply("You remove the mining pick from your open large leather backpack.")
    huntInventory({"A mining pick"})
    sale("mining");paid(name)
    done("Finished.")
    assert(not api.load("Tester"):pending())
    print("PASS: protected gear, manual additions, multiple backpacks, preview, duplicates and exact withdrawal")
end

if DGCore and DGCore.modules.huntPacks then
    local api = DGCore.modules.huntPacks
    local function deposit(name)
        local book = assert(api.load("Tester"))
        assert(book:transfer({name=bag,item=name},"You place the "..name.." within your open "..bag..".",false))
    end
    local function packs(target)
        inside("backpack",bag,"a small lantern and an iron shield")
        inside("2 backpack",bag,target)
    end
    deposit("crafted hemp sack")
    hunt("haggle off")
    startPacked({})
    packs("an open crafted hemp sack")
    take("sack","2 backpack","open crafted hemp sack",bag)
    huntInventory({opened("crafted hemp sack")})
    inside("sack","crafted hemp sack","a mining pick")
    expect("shop sell sack confirm");paid("open crafted hemp sack")
    huntInventory({})
    done("Finished.")
    assert(not api.load("Tester"):pending())
    deposit("mining pick")
    inventory({},{"An open "..bag,"An open "..bag})
    done("Sold 0.")
    assert(api.load("Tester"):pending())
    hunt("haggle on")
    startPacked({})
    packs("a mining pick")
    expect("get mining from 2 backpack")
    hunt("stop")
    assert(api.load("Tester"):pending())
    startPacked({})
    packs("a mining pick")
    expect("get mining from 2 backpack")
    reply("You remove the iron shield from your open large leather backpack.")
    done("Unconfirmed backpack withdrawal")
    assert(api.load("Tester"):pending())
    hunt("start")
    expect("inventory")
    reply("Items equipped:");reply("Items carried:")
    reply("An open large leather backpack [8.0 lbs]")
    reply("Your inventory totals 8.0 lbs.")
    done("Backpack missing")
    assert(api.load("Tester"):pending())
    print("PASS: nested packed sale, SellAll isolation, interruption, wrong receipt and missing copy")
end

if DGCore and DGCore.modules.huntPacks then
    local api=DGCore.modules.huntPacks
    local ledger=assert(api.load("Tester"))
    if ledger.beginRun then
        local rows={{name=bag,state="open"},{name=bag,state="open"},
            {name="wooden club"},{name="personal linen bag"}}
        assert(ledger:beginCheck())
        assert(ledger:beginRun(rows,{backpack={name=bag,items={["iron shield"]=1}},
            ["2 backpack"]={name=bag,items={}}}))
        local personal=opened("personal linen bag")
        gmcp.Room.Info.num=1415
        for _,mode in ipairs({"on","off"}) do
            hunt("haggle "..mode)
            startPacked({personal,"A wooden club","An iron shield",opened(hemp),"A mining pick"})
            if mode=="on" then sale("mining") else expect("shop sell mining confirm") end
            paid("mining pick")
            huntInventory({personal,"A wooden club","An iron shield",opened(hemp)})
            expect("look in sack")
            reply("Inside the open "..hemp.." you see a wooden club.")
            done("Some contents or containers")
        end
        hunt("haggle on")
        print("PASS: personal loose items and containers excluded from both sale modes")
        if ledger.fromTurning then
            assert(ledger:beginRun(rows,{backpack={name=bag,items={["iron shield"]=1}},
                ["2 backpack"]={name=bag,items={}}}, "grindturning"))
            output=""
            startPacked({personal,"A mining pick", "A wooden club"})
            sale("mining");paid("mining pick")
            done("Sold 1.")

            local previous=DGCombatPackages
            local owner={isRunning=function() return true end, isSelling=function() return true end}
            DGCombatPackages={entries={GrindTurning=owner}}
            local fresh="open handmade pouch"
            local ticket=assert(tools.startTurningSale(owner,{[fresh]=true,["mining pick"]=true},true))
            huntInventory({personal,opened(hemp),"An "..fresh,"A mining pick","A short iron mace"})
            sale("mining");paid("mining pick")
            huntInventory({personal,opened(hemp),"An "..fresh,"A short iron mace"})
            empty("pouch","handmade pouch")
            done("Finished.")
            assert(ticket.finished)
            DGCombatPackages=previous
            print("PASS: manual SellHunt sells loose wares while the automatic trip verifies pickups")
            if api.storesStartingInventory then
                local proof = {backpack={name=bag,items={["iron shield"]=1,["personal linen bag"]=1}}, ["2 backpack"]={name=bag,items={}}}
                assert(ledger:beginRun(rows,proof,"grindturning",true))
                local item = "wooden club"
                local job = {name=bag,item=item,copies=2,starting=true}
                for _=1,2 do
                    assert(ledger:transfer(job,"You place the wooden club within your open large leather backpack.",false))
                end
                proof["2 backpack"].items["wooden clubs"]=2
                assert(api.load("Tester"):beginRun(rows,proof,"grindturning",true))
                startPacked({opened("personal linen bag")})
                for remaining=2,1,-1 do
                    if remaining==2 then
                        inside("backpack",bag,"an iron shield")
                        inside("2 backpack",bag,"2 wooden clubs")
                    end
                    expect("get club from 2 backpack")
                    reply("You remove the wooden club from your open large leather backpack.")
                    huntInventory({"A wooden club",opened("personal linen bag")})
                    sale("club");paid(item)
                end
                done("Finished.")
                assert(not api.load("Tester"):pending())
                print("PASS: duplicate starting loot is packed, restored and sold one copy at a time")
                local competing = {["sturdy reinforced leather hood"]=1,["bone studded bearskin hood"]=1}
                assert(ledger:beginRun(rows,proof,"grindturning",true))
                for name in pairs(competing) do
                    assert(ledger:transfer({name=bag,item=name,copies=2,starting=true},
                        "You place the "..name.." within your open large leather backpack.",false))
                end
                startPacked({})
                inside("backpack",bag,"an iron shield")
                inside("2 backpack",bag,"a sturdy reinforced leather hood and a bone studded bearskin hood")
                wait(2)
                local first = queue[1]
                assert(first=="get hood from 2 backpack" or first=="get 2 hood from 2 backpack",tostring(first))
                expect(first)
                local chosen = first:match("get 2 ") and "bone studded bearskin hood" or "sturdy reinforced leather hood"
                reply("You remove the "..chosen.." from your open large leather backpack.")
                huntInventory({"A "..chosen})
                sale("hood");paid(chosen)
                hunt("stop")
                print("PASS: numbered extraction resolves two verified hood matches")
                local finalProof = {backpack={name=bag,items={["iron shield"]=1}}, ["2 backpack"]={name=bag,items={}}}
                assert(ledger:beginRun(rows,finalProof,"grindturning",true))
                assert(ledger:transfer({name=bag,item="mining pick",copies=2},
                    "You place the mining pick within your open large leather backpack.",false))
                assert(ledger:transfer({name=bag,item="round applewood buckler",copies=2},
                    "You place the round applewood buckler within your open large leather backpack.",false))
                startPacked({"A short iron mace"})
                sale("mace");paid("short iron mace")
                huntInventory({})
                inside("backpack",bag,"an iron shield and a round applewood buckler")
                inside("2 backpack",bag,"a mining pick")
                expect("get mining from 2 backpack")
                reply("You remove the mining pick from your open large leather backpack.")
                huntInventory({"A mining pick"})
                sale("mining");paid("mining pick")
                expect("get buckler from backpack")
                reply("You remove the round applewood buckler from your open large leather backpack.")
                huntInventory({"A round applewood buckler"})
                sale("buckler");paid("round applewood buckler")
                done("Finished.")
                print("PASS: loose sale first, one scan, then last backpack to first")
            end
        end
    end
end
