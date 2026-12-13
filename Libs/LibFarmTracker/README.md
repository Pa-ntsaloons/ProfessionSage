# LibFarmTracker

The farming tracker of Farming Sage, to put inside any addon: counts loot, coin and skill-ups, values them, and shows it all in a window. Needs `LibAHPrices` and `LibSageWindow`, loaded before it.

When several addons include it, the newest copy runs and they share one session and one window. When Farming Sage itself is installed, its copy always runs and `LibFarmTracker.standalone` is set, so never remove or change a function other addons call. Each addon saves its own copy of the session.

```lua
-- at PLAYER_LOGIN
LibAHPrices:RegisterStorage("My Addon", MyAddonDB.auctionPrices)
LibFarmTracker:Register(MyAddonDB, MyAddonCharDB)
if not LibFarmTracker.standalone then  -- else Farming Sage has the settings
  LibFarmTracker:AddSettings(category, "MyAddon", openMySettings)  -- a vertical layout category
end
```

It keeps `farmSettings` in the first table and `session` in the second, which is per character.

| Function | What it does |
|---|---|
| `Toggle()`, `Show()`, `Hide()`, `IsShown()` | The window |
| `Start()`, `Pause()`, `Reset()`, `IsRunning()` | The session |
| `AskReset()` | Resets after a confirmation popup |
| `Elapsed()` | Seconds counted |
| `Totals()` | Coin, value of the items, number of items, and how many have no known price |
| `PerHour()` | Copper per hour; nil in the first minute |
| `Sell(itemID, link)` | What one sells for, and `"auction"` or `"vendor"` |
| `Set(key, value)` | Changes a setting (see `DEFAULTS`) |

When you change the library, raise `VERSION` at the top.
