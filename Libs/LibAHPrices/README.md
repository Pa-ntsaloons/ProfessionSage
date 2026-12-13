# LibAHPrices

A small auction house price scanner to put inside any addon. It's one file with no dependencies, for game versions with the modern auction house (WoW Forever, retail).

- A scan is one search for everything, so there's no 15 minute limit between scans. It keeps the lowest price per item.
- Searches the player makes update prices too.
- When several addons include it, the newest copy runs, they share one scan button, and one scan fills them all. Each addon saves its own copy of the prices.
- Prices are kept apart per auction house: ruleset and faction in WoW Forever, realm and faction elsewhere.

## Adding it to an addon

1. Copy the `LibAHPrices` folder into the addon's `Libs` folder.
2. Load it first in the `.toc`: `Libs\LibAHPrices\LibAHPrices.lua`
3. Give it a saved table and turn on the button at `PLAYER_LOGIN`:

```lua
MyAddonDB.auctionPrices = MyAddonDB.auctionPrices or {}
LibAHPrices:RegisterStorage("My Addon", MyAddonDB.auctionPrices)
LibAHPrices:SetScanButtonShown("My Addon", true)
```

4. Read prices:

```lua
local copper, days = LibAHPrices:GetPrice(itemID)  -- nil when it was never seen
```

## Functions

| Function | What it does |
|---|---|
| `GetPrice(itemID)` | Lowest price in copper and how many days ago it was seen, or nil |
| `Scan()` | Starts a scan; returns true, or false and the reason |
| `CanScan()` | Whether a scan can start now, and why not |
| `Stop()` | Stops the scan; prices found so far are kept |
| `IsScanning()` | Whether a scan is running |
| `GetProgress()` | Percentage done (measured against the last whole scan; nil on the first one) and items read so far |
| `GetLastScan()` | Time of the last whole scan and how many items it found, or nil |
| `LastScanText()` | "3 hours ago", or nil |
| `Listen(fn)` | Calls `fn(event, ...)`: `"prices"`, `"progress", items`, `"done", items`, `"failed", reason` |
| `RegisterStorage(name, table)` | Where your addon saves the prices |
| `SetScanButtonShown(name, shown)` | The "Scan prices" button in the auction house |
| `supported` | false when this game version has no modern auction house |

When you change the library, raise `VERSION` at the top, so the newest copy is the one that runs.
