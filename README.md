# Dragon’s Gate Item Tools

Pick up visible room loot with `getall` and sell eligible carried items with `sellall`.

## Requirements

- Mudlet 5.0 or later and a logged-in Dragon’s Gate profile with GMCP character and room data.
- Enough carrying space for `getall`. Stand where you can see the room.
- An open shop that buys items for `sellall`. Use `sellall preview` to review the sale before you start and keep items you want to retain in your backpack.

## Install or upgrade in Mudlet

Paste this line into the Mudlet command bar. It installs the latest release, upgrades the older local package, or checks an existing GitHub installation for updates.

```lua
lua installPackage("https://github.com/wizzydizzy-ctrl/dragons-gate-item-tools/releases/latest/download/DragonGateItemToolsInstaller.mpackage")
```

## Pick up room loot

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

`sellall` starts or stops selling. Use `sellall preview` to see which carried items are eligible. Starting scans your inventory and sells eligible items the shop accepts. Broken items, equipped gear, backpacks, and their contents are protected. Haggle mode is on by default and your choice is saved in the profile. Items refused by the shop are skipped. A room change or another inventory command stops the sale.

Stay present and able to respond while using Item Tools. See the [Dragon’s Gate Rules of Conduct](https://dragons-gate.com/legal/rules/).

Pickup words are shared with compatible packages in this Mudlet profile. Merchant sale words are remembered separately. Known room loot is sorted by base value after coins.

Known failed words are skipped in later sessions. Capacity, weight, and merchant refusals leave the word lists alone.

## Status and updates

Either command supports `status`, `help`, `check`, `update`, and `rollback`. Both update the same package. Stop any active pickup or sale before updating. The update verifies the release archive before installing it. If a verified earlier release was saved during an update, you can restore it with `rollback`.

```text
getall check
getall update
sellall status
```

Legacy aliases `pickroom` and `sellcarried` remain available for existing triggers.

## Build from source

```sh
python3 build.py 1.1.0
```

Attach the two `.mpackage` files and `manifest.json` from `dist/` to the GitHub release for the matching version tag.
