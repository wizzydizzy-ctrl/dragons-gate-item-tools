# Dragon’s Gate Item Tools

Pick up visible room loot with `getall`, sell eligible carried items with `sellall`, or sell packed or unpacked hunting loot with `sellhunt`.

## Requirements

- Mudlet 5.0 or later and a logged-in Dragon’s Gate profile with GMCP character and room data.
- Enough carrying space for `getall`. Stand where you can see the room.
- An open shop that buys items for `sellall` and `sellhunt`. Keep items you want to retain in your own backpack. Leave space for items the trader hands back. Unpacking requires a free slot for most items.

## Install or upgrade in Mudlet

Paste this line into the Mudlet command bar. It installs the latest release, upgrades the older local package, or checks an existing GitHub installation for updates.

```lua
lua installPackage("https://github.com/wizzydizzy-ctrl/dragons-gate-item-tools/releases/latest/download/DragonGateItemToolsInstaller.mpackage")
```

## Pick up room loot

After the script name, use a unique prefix of at least three letters or a singular or plural form. For example, try `sellall hag on`, `sellhunt pre`, or `getall upd`. Ambiguous prefixes list the available choices.

```text
getall
getall status
getall preview
getall stop
```

`getall` starts or stops pickup. It looks at the room and picks up items it can identify, including coins. It skips recognized food and drinks, leaves containers closed, and counts equipped and carried items and leaves one of the 25 slots free. It stops if you leave the room. `getall preview` lists candidates without picking them up.

## Sell carried items

```text
sellall
sellall status
sellall preview
sellall start
sellall haggle on
sellall haggle off
sellall stop
```

`sellall` starts or stops selling. Use `sellall preview` to see which carried items are eligible. Starting scans your inventory and sells eligible items the shop accepts. Broken items, equipped gear, backpacks, and their contents are protected. Haggle mode is on by default and your choice is saved in the profile. If a sale is rejected, SellAll checks matching item positions with `look at` and retries when it can confirm the intended carried item. It skips items the shop confirms it won't buy. An unexpected room change or a conflicting inventory command stops the sale.

Stay present and able to respond while using Item Tools. See the [Dragon’s Gate Rules of Conduct](https://dragons-gate.com/legal/rules/).

SellAll, GetAll and SellHunt use one loot table. DGCore supplies shared keywords and base costs in silver when installed. Conflicting prices for identical descriptions stay unknown. Pickup, drop and sale words have separate entries because the game can accept different words for the same item. Use `dgcore update` to refresh the shared table and installed scripts. Known room loot is sorted by base value after coins.

Known failed words are skipped in later sessions. Capacity, weight, and merchant refusals leave the word lists alone.

## At Rurik’s Trading Post

**Stow valuables in your personal backpack before starting.** In room 1415, both sale commands try eligible loose items before containers. Manual `sellhunt` handles eligible loose inventory even when you have no loot containers. Packed sales try simple containers first and bags containing other containers last. The trader can hand back more items than you have room for, so leave space.

When the remaining loot includes locked containers, the script walks to Skugz (5133). **Unlocks can cost silver.** The first real unlock checks availability. The script checks inventory, waits for each receipt and the returned container, and walks back to Rurik’s when done or when Skugz declines. It leaves unresolved locks alone. Unexpected rooms or uncertain replies stop the run. Newly exposed locks can trigger up to three trips in total.

Back at Rurik’s, the script scans inventory again. With haggling on it takes out coins, sells individual items and verifies the container is empty before selling it. With haggling off it sells the unlocked containers packed. Neither mode opens personal backpacks or safety deposit boxes. Other shops do not start a locksmith trip.

### Automated Wet Bar sales

A Wet Bar trip can start one SellHunt run at Rurik’s while training is paused. It uses the saved `sellhunt haggle` setting. With a starting inventory record, only unique confirmed loose pickups qualify alongside eligible loot containers and confirmed backpack deposits. Without a record, ordinary loose and container sales apply when you carry a loot container. Equipped items, broken gear and personal backpacks stay protected.

The trip waits for the sale to finish, including any locksmith visit. An item the merchant refuses can stay behind. Using `sellhunt stop` cancels the trip before banking. A manual sale still requires combat scripts to be stopped.

## Sell hunt loot

Stop hunting and visit a shop that buys loot. Use `sellhunt preview` to see the visible contents of open outer containers. Preview leaves closed bags closed and makes no sales.

| Command | Effect |
| --- | --- |
| `sellhunt` | Start selling, or stop a running sale. |
| `sellhunt haggle on` | Unpack and haggle each item, then sell each verified empty container. This is the default. |
| `sellhunt haggle off` | Sell each outer container with its contents still packed. |
| `sellhunt haggle` | Switch between the two modes. `sellhunt hag` works too. |
| `sellhunt status` | Show the active mode, progress, and any change pending for the next run. |
| `sellhunt reset` | Start a fresh inventory scan after the current action has settled. |
| `sellhunt stop` | Stop selling. |

SellHunt saves this choice in your Mudlet profile independently of SellAll. Changing the switch mid-sale takes effect on the next start or reset.

### Retrieving recorded backpack loot

After `dgcore update`, use `thehunt backpack on` or `grindturning backpack on` to record deposits for this character. Starting with storage on or enabling it during a run saves your starting inventory and checks every backpack. Keep the same backpacks open, leave at least two inventory slots free, and run `sellhunt preview` at the shop. The preview lists eligible deposits without removing anything. Then run `sellhunt start`.

After selling eligible loose items, SellHunt scans the recorded backpacks once and retrieves loot from the last pack toward the first. It uses confirmed withdrawals to keep that scan up to date and rechecks an individual pack if a withdrawal fails. Each withdrawal requires a recorded deposit, a safe keyword and an unambiguous match. SellHunt verifies the game reply and checks inventory before selling. Containers follow your haggle setting. A changed backpack count, an unreadable record or ambiguous gear prevents automatic retrieval. The backpack itself is never sold. `sellall` never uses these records.

Manual SellHunt at Rurik’s sells eligible loose inventory even when the backpack sale list is empty. It protects equipped gear, backpacks, and recorded personal items. The automatic Wet Bar trip uses confirmed loose pickups and backpack deposits. A partial scan blocks SellHunt until you open and carry every backpack and restart with storage on. Stopping or restarting keeps confirmed outstanding deposits. Turning off storage stops future deposits. Keep personal belongings out of loot bags, and avoid replacing a recorded item with an identical copy. The game provides descriptions without unique serial numbers. `sellall` keeps its separate rules for carried items.

### Sell packed containers

Use these commands at the shop when you want to sell whole bags.

```text
sellhunt haggle off
sellhunt start
```

SellHunt checks each carried outer container and sends `shop sell <container> confirm`. It leaves nested bags and loot inside, waits for payment, and checks inventory again before selling another container. At Rurik’s it checks returned locked containers for the locksmith trip. The summary lists outer containers sold, total proceeds, and any returns or discards the merchant reports.

**Check what you pack.** The merchant can hand back coins and rejected boxes. The merchant can also throw away items such as food and canteens. SellHunt skips equipped items, backpacks, broken gear and known locked containers. It also skips a bag when a protected item is visible directly inside. It cannot check deeper layers without unpacking them. Keep valuables, broken gear and personal backpacks outside every bag you plan to sell.

### Haggle each item

With haggling on, SellHunt opens carried loot containers, retrieves their contents one at a time, and waits for each merchant reply. It unpacks nested containers in turn. It sells a container only after the game confirms it is empty. At other shops, SellHunt skips locked containers and pre-existing loose inventory. The summary lists items and containers sold, payment, coins recovered, and known leftovers.

If the trader refuses an item, SellHunt keeps it loose and takes matching copies out of the remaining bags without offering them again during that run. If a retrieval keyword fails, SellHunt rechecks the bag before trying another safe word. It leaves the bag unsold if it cannot empty it.

For a quiver of painted yew arrows, the game uses the singular keyword `arrow`. With haggling on, SellHunt sends `get arrow from sack`, waits for the quiver, and sends `shop haggle sell arrow confirm`. It waits for the merchant and checks the sack again before offering the empty sack. Bolt quivers use `bolt`. The glistening pear cut gem uses `pear`.

At Rurik’s, SellHunt reuses the initial inventory when there is nothing loose to sell. A confirmed missing word in a uniquely identified container triggers a fresh look inside that container. SellHunt remembers a successful replacement word for matching loot during the run. It rescans inventory when the order of items is uncertain.

The gold music box uses `music` as its item keyword. SellHunt checks a raccoonskin pack as a nested container only when it retrieved that pack from loot during this run and can identify it uniquely. Backpacks and packs you were already carrying stay protected.

Both modes retry safe keywords after a missing-item reply and remember successful sale words. A timeout stops the run to avoid a duplicate sale. You can chat and look around during a sale. Unexpected movement or a conflicting inventory or shop transaction stops the run.

## Status and updates

All three commands support `status`, `help`, `check`, `update`, and `rollback`. They update the same package. Stop any active pickup or sale before updating. The update verifies the release archive before installing it. If a verified earlier release was saved during an update, you can restore it with `rollback`.

The standalone package keeps a fallback table. Use `getall update` to update Item Tools alone or `dgcore update core` to refresh only the shared catalogs and Core.

```text
getall check
getall update
sellall status
```

Legacy aliases `pickroom` and `sellcarried` remain available for existing triggers.

With [Dragon’s Gate Core](https://github.com/wizzydizzy-ctrl/dragons-gate-core) installed, `dgcore status` includes this package and `dgcore update` updates it along with the other installed automations.

## Build from source

```sh
python3 build.py 1.1.0
```

Attach the two `.mpackage` files and `manifest.json` from `dist/` to the GitHub release for the matching version tag.
