# Profession Sage (WoW Forever)

Profit on every recipe, the best route to your target skill, and where to gather — built into Blizzard's own profession window.

## Features
- **Profit on every recipe.** Each recipe shows what you'd make or lose crafting it: the better of its auction price (after the AH cut) and vendor price, minus the cost of its materials. Hover for the breakdown and its skill-up colors.
- **Leveling guide.** Click the book button in the profession window's title bar, next to the close button. Type or slide a target skill and get a route from your current skill: what to craft and how many times (fail chance included), when to learn new recipes, and when to train the next rank.
- **Route styles.** Most profit, Fewest crafts, Balanced or Least spent. Hover the selector to compare them. Once planned, your route stays the same as you level; the arrow button beside the selector plans a new one.
- **Your own guides.** Save the route as a guide and change its steps, start one from scratch, or import one someone shared. Follow it instead of the planned route; share it as one line of text. Gathering professions get guides of zones to gather in, and a guide can combine a gathering profession with the one that uses its haul (Skinning and Leatherworking).
- **Make it or buy it.** Materials you can craft yourself for less (Bolt of Woolen Cloth for a tailor) are priced and listed as their own materials. Recipes with a cooldown, like transmutes, are left out.
- **Where to learn recipes.** Trainers with names and zones, vendors, drops and quest rewards.
- **Waypoints.** Shift-click a vendor item, a recipe to learn, a rank step or a gathering zone for a waypoint to the closest place; right-click it to choose from a list sorted by distance. The waypoint goes away when you get there.
- **Make gold.** The guide's Profit tab lists the recipes that sell for more than they cost, best first: ones you know and ones you could learn, with where to get them. Maxed professions show it too.
- **Sort by profit.** In the profession window's Filter menu: highest or lowest profit first, inside each category.
- **Shopping list.** Everything the route needs, minus what's in your bags and bank. Send it to Auction Sage or Auctionator as a shopping list.
- **Plan.** Choose how many of a recipe you want. The status shows whether everything is in your bags, some is in your bank or on other characters, or what you're short of. If you're short, an optional popup at the side of your screen lists what you still need and ticks items off as you get them.
- **Gathering tooltips.** Herbs, ore veins and skinnable creatures show the skill they need and yours, colored for how likely a skill-up is. Off by default; turn them on in the settings or with `/sage nodes`.
- **Gathering guide.** Herbalism, Mining, Skinning and Fishing: pick a target skill and see where to go at each skill range, what you'll find there with values, and when to train the next rank.
- **Fish + cook.** One guide that levels Fishing and Cooking together.
- **Built-in price scanner.** Without Auction Sage, Auctionator or TradeSkillMaster, click Scan prices at the auction house.
- **Farming tracker.** A small window that counts the coin and items you loot, what they're worth, your gold per hour and your skill-ups. Open it with `/farm` or shift-click the minimap button. Also available on its own as Farming Sage; with both installed they share one tracker.
- **Settings and minimap button.** Options > AddOns > Profession Sage (or `/sage options`). The minimap button opens the guide; turn it off there or with `/sage minimap`.

## Works with (optional)
- Auction Sage: auction prices, and shopping lists with the amounts filled in.
- [Auctionator](https://www.curseforge.com/wow/addons/auctionator): auction prices and shopping lists. Recommended.
- TradeSkillMaster: auction prices.
- Questie: vendors, drops, quests and trainers for each recipe, and the locations for waypoints.
- TomTom: waypoints also get its arrow.
- GatherMate2: sorts gathering zones by the nodes you've found.
- Syndicator (or Baganator): shows which of your other characters have the materials you need.
- ClassicUI Forever: works with its classic trade skill window.

Without them the addon scans auction prices itself, and remembers trainers, vendors and prices as you visit them.

## Slash commands
- `/sage`: open or close the guide (with a profession open)
- `/sage profit`: show or hide profit next to recipes
- `/sage cut <percent>`: auction house cut used for profit (default 5)
- `/sage options`: open the settings
- `/sage minimap`: show or hide the minimap button
- `/sage nodes`: show or hide the gathering skill in herb, ore and creature tooltips
- `/sage track` / `/sage clear`: show or stop the materials popup
- `/sage scan`: scan auction prices with the built-in scanner (at the auction house)
- `/sage source <auto, builtin, auctionsage, auctionator or tsm>`: where auction prices come from
- `/farm` or `/sage session`: show or hide the farming tracker
- `/sage errors`: list errors the addon caught (for bug reports)

## Recipe data
Recipes, skill-up colors and materials are generated from the WoW Forever client's own data (`tools/build_data.py`). Who teaches each trainer recipe, and the skill it needs, isn't in the client data; that comes from the What's Training? addon by Sveng and others (MIT License, see `Trainers.lua`), plus the trainers you visit. The gathering guide follows the classic leveling zones.

## Install
1. Download the latest zip from CurseForge or from `releases/` in this repository.
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns\`, so you have `AddOns\ProfessionSage\ProfessionSage.toc`.
3. Restart the game (or `/reload` if you're updating and no files were added).

If a client patch changes the interface version, update `## Interface:` in the .toc (`/dump select(4, GetBuildInfo())` in game).

## Usage
- Open a profession. Profit shows next to every recipe; hover one for the breakdown.
- Click the book button in the title bar, next to the close button, to open the leveling guide. Set a target skill and follow the route; hover any step for details, click one to show its recipe, shift-click a trainer, rank step, gathering zone or vendor item for a waypoint to the closest, or right-click it to choose from a list.
- Under a recipe, set an amount next to **Plan** to see what you're short of. Tick the checkbox to get the materials popup.
- Hover herbs, ore veins and skinnable creatures to see the skill they need.

## Updating the recipe data
`python tools/build_data.py <build>` downloads the client tables for that build from wago.tools and rewrites `Data.lua`. `python tools/build_trainers.py <AddOns folder>` rewrites `Trainers.lua` and `tools/trainer_levels.csv` from an installed WhatsTraining; run it first when that addon's data changes.

## Building a release
1. Set `## Version:` in `ProfessionSage.toc` and add a `## <version>` section at the top of `CHANGELOG.md`.
2. Run `powershell -ExecutionPolicy Bypass -File .\build.ps1`.
3. It writes `releases\ProfessionSage-<version>.zip` (the .toc, the files it loads, and LICENSE) and copies that version's changelog to the clipboard for CurseForge. The CurseForge description and images are in `media/`.

## Bug reports
Open an issue at https://github.com/Pa-ntsaloons/ProfessionSage/issues. Type `/sage errors` in game and include what it says, plus what you were doing.

## License
MIT
