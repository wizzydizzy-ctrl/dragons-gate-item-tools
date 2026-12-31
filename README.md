# Dragon’s Gate Item Tools

Pick up visible room loot with `getall`, sell eligible carried items with `sellall`, or unpack and haggle hunt loot with `sellhunt`.

## Requirements

- Mudlet 5.0 or later and a logged-in Dragon’s Gate profile with GMCP character and room data.
- Enough carrying space for `getall`. Stand where you can see the room.
- An open shop that buys items for `sellall` and `sellhunt`. Keep items you want to retain in your backpack. `sellhunt` needs a free inventory slot to unpack most items.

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

`sellall` starts or stops selling. Use `sellall preview` to see which carried items are eligible. Starting scans your inventory and sells eligible items the shop accepts. Broken items, equipped gear, backpacks, and their contents are protected. Haggle mode is on by default and your choice is saved in the profile. If a sale is rejected, SellAll checks matching item positions with `look at` and retries when it can confirm the intended carried item. It skips items the shop confirms it won't buy. A room change or another inventory command stops the sale.

Stay present and able to respond while using Item Tools. See the [Dragon’s Gate Rules of Conduct](https://dragons-gate.com/legal/rules/).

SellAll, GetAll and SellHunt use one loot table. TheHunt and GrindTurning read the same table when Item Tools is installed. Pickup, drop and sale words have separate entries because the game can accept different words for the same item. Run `sellall update` once to update the shared table. Known room loot is sorted by base value after coins.

Known failed words are skipped in later sessions. Capacity, weight, and merchant refusals leave the word lists alone.

## Unpack and haggle hunt loot

```text
sellhunt
sellhunt preview
sellhunt status
sellhunt reset
sellhunt stop
```

Stop TheHunt and go to a shop that buys loot. `sellhunt` reads your carried containers as they are now, including reed baskets, knapsacks, and bags packed in an earlier session. It opens loot containers, retrieves their contents one at a time, and waits for each merchant reply. As it brings nested containers out, it reads and empties them too. It haggles a container only after the game reports that it is empty. It leaves backpacks, equipped gear, broken items, and containers it cannot safely empty. Loose items that were already in your inventory are outside this sale. If a merchant refuses an item after it has been unpacked, it stays in your inventory. `sellhunt preview` lists the visible contents of open, top-level containers without unpacking them.

If a container is locked, SellHunt skips it, continues with the remaining loot, and lists the locked container in its summary. A locked container that was already unpacked stays in your inventory.

SellHunt tries another safe keyword when the game cannot find the item, and saves sale keywords after a merchant confirms them. It refreshes inventory after unpacking a nested container if the move can change a numbered selector.

When the run ends, the SellHunt summary shows merchant proceeds, items and containers sold, elapsed time, and known items left behind. Coins unpacked from bags are reported separately from sales.

`sellhunt` toggles the session. `sellhunt reset` starts a fresh inventory scan once any in-progress sale or container action has been confirmed. SellHunt reports when there are no eligible loot containers in your carried inventory.

Chat, emotes, and read-only commands can run during a sale. SellHunt stops if you leave the room or send a command that can change inventory or start another transaction.

## Status and updates

All three commands support `status`, `help`, `check`, `update`, and `rollback`. They update the same package. Stop any active pickup or sale before updating. The update verifies the release archive before installing it. If a verified earlier release was saved during an update, you can restore it with `rollback`.

Item Tools also publishes its loot keywords and values to compatible packages in the same Mudlet profile. Use `getall update` to refresh the catalog for all of them.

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
