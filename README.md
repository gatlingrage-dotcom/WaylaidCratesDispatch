# Waylaid Crates Dispatch

An auction house addon for **World of Warcraft: Forever** (Interface 16001). It adds a **Dispatch** tab that helps you fill Waylaid Crates and Craftsman's Writs as cheaply as possible.

## Features

- **Crates**: lists the Waylaid Crates in your bags and prices every material bundle that fills each one. The cheapest is shown in green, with a Buy button.
  - **Buy for all copies** buys enough for every copy of a crate you are holding.
- **Cheapest**: ranks every crate by gold per Merchant's Favor coin, counting both the empty crate and its materials.
  - Pick how many you want with **-** and **+**, then keep clicking the header button to buy the materials and the crates.
- **Writs**: shows the items asked for by the Craftsman's Writs in your bags or quest log, and lets you buy them.
- **Refresh prices** scans the auction house again.

Purchases arrive in your mail. The game requires a click for every purchase, so the addon never buys on its own.

## Install

1. Download this repository or a release.
2. Put the folder in `Interface\AddOns` and make sure it is named `WaylaidCratesDispatch`.
3. Restart the game, open the auction house and click the **Dispatch** tab.

## Commands

| Command      | Effect                                             |
| ------------ | -------------------------------------------------- |
| `/wcd`       | Shows a short help message.                        |
| `/wcd reset` | Forgets the items recorded as waiting in the mail. |

## Known limits

- The addon has been tested against a simulated WoW API, not thoroughly in game. Please report problems.
- Favor values for Artisan crates come from player reports and are not confirmed.
- If a crate has an item ID the addon does not know, it is matched by its English name.
- Writs are only listed when they are in your bags or quest log.

## Data sources

- Item IDs and writ items: Blizzard's game tables for build 1.60.1.71427, read through [wago.tools](https://wago.tools).
- Crate bundles and favor: the Waylaid Crate guides on [GameSteed](https://www.gamesteed.org/guide/world-of-warcraft-forever-waylaid-crates-merchants-favor) and [MetaMMO](https://metammo.com/wow-forever/waylaid-crates).
- Crafted Solid Shot writ quantity: [Wowhead](https://www.wowhead.com/forever/quest=94237/craftsmans-writ-crafted-solid-shot).

## Credits and license

Released under the [MIT License](LICENSE). Includes [LibAHTab](https://github.com/TheMouseNest/LibAHTab) by plusmouse (MIT) and LibStub (public domain).

This is a fan-made addon and is not affiliated with or endorsed by Blizzard Entertainment.
