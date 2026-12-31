# Changelog

## 2.10.0 — 2026-12-31

### Guides of your own
- Gathering professions have guides too. A step is a zone to gather in up to a skill, with an optional note for the area or mobs to go for ("raptors near the Crossroads"). Pick zones with **Add zone**, grouped by skill range. Hover a zone step for what you'll find there; shift-click it for a waypoint.
- **Save route as guide** on a gathering profession saves the zones of the gathering guide.
- Combine a gathering profession with the one that uses its haul in one guide: Skinning with Leatherworking, Mining with Blacksmithing or Engineering, Herbalism with Alchemy, Fishing with Cooking. Choose it under **Together with** in the editor. Each step raises its own profession, and following the guide follows it in both.
- Shared guides carry the zones and the combined profession. Guides shared before still import.

### Fishing and Cooking
- Which guide to show (Fishing only, Cooking only, or Fishing + Cooking) is a dropdown now, and so is Mining's gathering guide or smelting route.
- Easier to read: each fish is **Catch 20x Rockscale Cod**, with **Cook all 20** under it, and rank steps say whose rank they are ("Cooking Artisan").
- Hover a cooking step for the dish's tooltip, with its vendor and auction prices and what selling them all would bring.

### Fixes
- Opening the profession window while dead no longer leaves the guide half drawn: it says professions can't be used while you're dead.
- **To Craft** and **Profit** under a recipe's materials no longer go missing on recipes like Runed Copper Rod. When Auctionator has no price for a material, Profession Sage shows them from its own prices, and they're moved below the materials when a second material covered them.

## 2.9.0 — 2026-12-26

### Making gold
- New **Profit** tab in the guide: the recipes of the open profession that sell for more than their materials cost, most profit first. It lists the ones you know and the ones you could learn, with where to get them (trainer, vendor, drop, auction house) and when a recipe you buy pays for itself.
- Shift-click a recipe you don't know for a waypoint to its trainer or vendor, or right-click to choose one. A normal click shows the recipe.
- Filter it to **Only recipes I know** or **Only what I can learn now**.
- Maxed professions show this list instead of only "Maxed out".
- A recipe you'd have to find or buy shows its vendor or auction price and where it drops or who sells it.

### Prices
- **Auction Sage** works as a price source: choose it under **Auction prices from** in the settings, or with `/sage source auctionsage`. Automatic uses it first when it's installed, then Auctionator, then TradeSkillMaster.
- Shopping lists go to Auction Sage when it's installed, with how many you need filled in. Otherwise they go to Auctionator, as before.
- When the price source you use has no price for an item but a Profession Sage scan does, that price is used instead of none (the newer Natural flasks, for one). The tooltip says where it came from.

### Farming tracker
- The session pauses when you go AFK and resumes when you're back. A session you paused yourself stays paused. Turn it off with **Pause while away** in the settings, under Farming tracker.

## 2.8.1 — 2026-12-13

### Leveling guide
- Enchanting routes now plan for the **runed rods**. Right before the first enchant that needs a better rod, the guide has you learn and make it, with its materials in the shopping list and its cost in the total. A rod you already have (bags or bank), or a better one, isn't listed.
- The same goes for tools in other professions, such as the Blacksmith Hammer, Arclight Spanner and Philosopher's Stone.
- The cost of a rod or tool counts when choosing between recipes. Saved routes are planned again once for this.
- Guides of your own show the rods and tools they need too.

## 2.8.0 — 2026-12-13

### Farming tracker
- New window in the bronze of the profession window. You can resize it, and the loot list scrolls.
- It's see-through until you point at it, then fades back. How much and how fast is in the settings, under Farming tracker, along with a lock and the list's order.
- Also available as an addon of its own, Farming Sage. With both installed there's one tracker, and Farming Sage runs it.
- When a profession goes up, shows its current skill and how much it gained this session.
- `/farm` shows or hides it, as well as `/sage session`.
- Reset asks for confirmation first.
- Soulbound items count at vendor price, as they can't be auctioned.
- Your current session carries over. The window starts at its first size and place.

## 2.7.0 — 2026-12-13

### Waypoints
- **Shift-click** a vendor item, a recipe to learn, a rank step or a gathering zone in the guide to set a waypoint to the closest vendor, trainer or zone. **Right-click** it to choose from a list of them all, closest first. A normal click shows the recipe. Vendor items in the materials popup work the same way.
- Herb and ore zones point at a real node you can gather, when Questie is installed. Skinning and fishing zones point at the middle of the zone.
- The waypoint is removed when you talk to who it points at, or gather there. If a vendor doesn't have the item, you get a waypoint to the next closest one.
- Vendor and node locations come from Questie. Vendors you visit are remembered, so they work without it, and what you saw a vendor sell wins over Questie's list.

### Fishing and Cooking together
- New **Fish + cook** button in the Fishing and Cooking guides: one guide that levels both, with where to fish, which fish to keep and what to cook with them.

### Prices without another addon
- Profession Sage can now scan the auction house itself. Without Auctionator or TradeSkillMaster, click **Scan prices** at the top of the auction house, or type `/sage scan`.
- TradeSkillMaster prices are supported. Choose where prices come from in the settings or with `/sage source`.
- Material tooltips list each way to get one (make it, vendor, auction), with the cheapest highlighted.

### Recipe list
- Sort recipes by **highest** or **lowest profit** inside each category, from the Filter menu.
- The "Leveling route" filter is hidden for maxed professions and for those that don't level by crafting.

### Leveling guide
- Click any recipe in the guide to show it in the profession window, even if it's in a collapsed category, filtered out or not learned yet.
- Materials you make yourself (bolts, bars) are listed right above the step that uses them.
- Attach the guide to either side of the profession window with the arrow next to the padlock. While attached, dragging it moves the profession window too.
- The guide now has the profession window's background, artwork and frame.
- "Learn" steps show the current price of a recipe, not the one from when the route was planned.
- Shorter step tooltips, without the same information twice.

### Trainers
- Every trainer recipe now has the skill it's really taught at and who teaches it, so there are no more estimates. Recipes no trainer of your faction teaches, or that need a specialization you don't have, are no longer planned as if you could train them.

### Fixes
- Item tooltips no longer show the same auction price twice, and the vendor price always shows for materials a vendor sells.
- The fishing guide no longer lists the Expert book and Artisan quest once you've learned those ranks.

## 2.6.0 — 2026-12-10

### Farming tracker
- A new small window counts what you loot while you farm: the coin, the items and what they're worth (what they'd sell for after the auction cut, or to a vendor when that's more), the total and your **gold per hour**.
- It lists the items you've looted most recently with how many and their value; hover one for how many per hour and the price of each. Skill-ups you get during the session are listed too.
- Pause, resume and reset the session with its buttons. It keeps going after a reload, and time spent logged out doesn't count. Closing the window doesn't stop it, and Escape doesn't close it.
- Open it with `/sage session` (or `/sage farm`), by shift-clicking the minimap button, or from the settings page.

## 2.5.0 — 2026-12-09

### Your own leveling guides
- New **Guides** button in the guide's title bar. Save the planned route as a guide, or start an empty one, and change it: rename it, add the recipe selected in the profession window, set the skill each step crafts up to, reorder and remove steps. Steps a recipe can't cover show in red.
- Follow a guide instead of the planned route. The guide panel shows its steps from your skill, with crafts, costs, the shopping list, and the learn and train steps worked out for you.
- Share a guide as one line of text, and import guides others share.

### Routes
- Your route stays the same as you level. Making Bolts of Silk Cloth or using up materials no longer changes it halfway; it's planned again only when you change the target, route style or "Only recipes I know", or click the new arrow button beside the route style.
- New route style, **Least spent**: spends the least on materials and recipes, ignoring what you could sell the results for.
- Recipes from a trainer no longer count as an extra trip, so learning them doesn't change the route.
- Recipes with a cooldown (transmutes, Mooncloth, Basic Campfire) are only used when nothing else gives a skill-up. No more routes asking for 16 hours of transmutes.
- Character level counts: recipes your character is too low to learn aren't planned, and rank steps show the level they need (Journeyman 10, Expert 20, Artisan 35, corrected by what trainers show).

### Make it or buy it
- Materials you can make yourself for less than buying them (Bolt of Woolen Cloth for a tailor, bars from ore) are priced at what their own materials cost. The shopping list shows a "Make" line for them and lists their materials instead, after using what you have.
- Tooltips mark these materials "(craft)" and recipe tooltips list which ones are cheaper to make.

### Recipe data
- Rebuilt from WoW Forever build 1.60.1.71346: one new Leatherworking recipe and new materials for four Engineering and Cooking recipes.
- Materials, amounts made and skill-up colors are now read from the game when you open a profession, so server-side changes are picked up.

### Settings and window
- A settings page under Options > AddOns > Profession Sage (`/sage options`).
- A minimap button: left-click opens the guide, right-click opens the settings. Turn it off in the settings or with `/sage minimap`.
- The padlock in the guide's title bar unlocks it from the profession window so you can drag it anywhere. Unlocked, it comes to the front when clicked, like your bags.
- Gathering skill tooltips on herbs, ore and creatures are now off by default (turn them on in the settings or with `/sage nodes`).

### Fixes
- With Syndicator or Auctionator, item tooltips no longer show your characters' counts or the auction price twice.

## 2.4.0 — 2026-11-21

### ClassicUI Forever
- Works with ClassicUI Forever's classic trade skill window: the guide sits right beside it, and the guide button becomes a side tab under its profession tabs instead of crowding its title bar.
- Its recipe list shows profit next to each recipe, and hovering a recipe shows the Profession Sage tooltip.
- The Plan amount, its status and the materials popup are back, in its recipe details next to "To Craft" and "Profit".
- Beside it, the guide uses its stone background and framed list, so the two windows match.

### Prices
- Materials bought from a vendor are easier to spot: the shopping list and route tooltips mark them "(vendor)", recipe tooltips list which materials use a vendor price, and the material tooltip says "Buy from a vendor" with the auction price under it for comparison.
- The price note at the bottom of the guide no longer runs past the edge of the panel.

## 2.3.1 — 2026-11-21

### Fixes
- The guide button no longer leaves its overview tooltip ("Open First Aid with the leveling guide.") showing after the profession opens; the tooltip updates for the new page, or hides if the button moved out from under the mouse.

## 2.3.0 — 2026-11-21

### Recipe learn levels
- First Aid: every recipe now uses the skill the trainer really teaches it at, instead of an estimate. Among others, Heavy Mageweave Bandage is learned at 240 (was 230), Runecloth Bandage at 260 (was 250), Silk Bandage at 150 (was 140) and Wool Bandage at 80 (was 70), so routes no longer ask for a recipe before you can learn it.
- First Aid: Crystal Infused Bandage is no longer suggested; it can't be learned in WoW Forever.
- Alchemy: every trainer recipe now uses the skill it's really taught at (45 recipes corrected; some were 30 points off, like Elixir of Minor Strength at 15, not 45).
- Cooking: 7 recipes now use the skill trainers really teach them at.
- Blacksmithing: about 90 recipes now use the skill trainers really teach them at.
- Mining: smelting now uses the skill trainers really teach each bar at; most were 5-25 points off (Tin is learned at 65, not 40).
- Opening a trainer now records the learn level of everything it teaches, even recipes its filters hide; your filters are put back straight away. Recipes the trainer lists by the item they make (smelting shows "Tin Bar", not "Smelt Tin") are recognized too.

### Leveling guide
- Route steps are easier to tell apart: training the next rank is a gold section header, learning a recipe is indented with a blue band, and crafting is indented further.
- The guide button sits in the profession window's title bar, next to the close button, on every page, so it no longer moves around.
- `/sage` with no profession open now points to the guide button (it still described the old side tab).

### Gathering
- Gathering guide works like a crafting route: pick a target skill, and it lists each skill range on the way with where to go and what to gather, with a "Train" step wherever you need the next rank (Fishing's Expert book and Artisan quest included).
- Gathering guide: hover a skill range to see what's new in it and what you need before you can go past it (the next rank, with its cost and trainer, or for Fishing the Expert book and Nat Pagle's quest). Click it to set a waypoint.
- Gathering guide: the current skill range now says "(your skill: 132)" instead of "(you are here)", which read like it was about the zones below it.
- Herbs, ore veins and skinnable creatures show the skill they need in their tooltip ("Herbalism 185 (you: 120)"), red when you can't gather them yet and otherwise colored like recipes for how likely a skill-up is. Skinning works it out from the creature's level.
- Herbalism, Fishing and Skinning recipes (Fish Bowl, Incense Candle, Camp Chair and their bigger versions) now get the same tooltip and profit as other recipes.

### Plan and materials
- "Plan to make" is now just "Plan", and has a checkbox to turn the materials popup on or off. Off, the status next to the amount still shows what you're short of, but nothing pops up.
- Plan: the status says whether everything is in your bags or some of it is in your bank, and hovering it lists each material with how many you need and who has it where (you and, with Syndicator, your other characters). It no longer runs into Blizzard's "Track Recipe" checkbox.
- With Syndicator (or Baganator) installed, materials you still need show what your other characters have: "alts" counts in the shopping list, and in the Plan and materials popup tooltips each character with where they keep it, laid out like Syndicator's own tooltips. Only characters on your realm and faction count. Without Syndicator nothing changes.

### Other
- Under the hood: the guide is split into smaller files (rows, panel, guide button) and shared code for ranks, tooltips and item lookups lives in one place. Nothing you see changes.

## 2.2.1 — 2026-11-18

### Leveling guide
- Expert and Artisan steps now name the right trainers. Only a few NPCs teach these ranks (for example, Expert Alchemy is Ainethil in Darnassus or Doctor Herbert Halsey in Undercity); the guide used to list any trainer with "Expert" or "Artisan" in their title, but a title names one rank above what the trainer teaches.
- Rank steps show what you need (skill, character level and cost) and, when one trainer teaches it for your faction, their name. Click the step to set a waypoint.
- Mining trainers count as teaching every rank, so the Mining route no longer says no trainer was found.
- The guide button now sits next to the profession's link button at the top of the window instead of under the side tabs. On the professions overview it stays visible and opens your last profession with the guide.

## 2.2.0 — 2026-11-17

### Leveling guide
- First Aid and Cooking: the Expert and Artisan steps now say how you actually get them. Expert is a book to buy and read (Expert First Aid - Under Wraps, Expert Cookbook) and Artisan is a quest (Triage, Clamlette Surprise), with where to go for your faction. These used to say "Train" and found no trainers.
- Click one of those steps to set a waypoint to the NPC (map pin, plus a TomTom arrow if you have TomTom).

## 2.1.0 — 2026-11-17

### Leveling guide
- Materials you already have now count as paid for when the guide picks recipes, so after you buy a route's materials and level up, re-planning keeps using them instead of switching to a different recipe. Turn off **Count what I have** to plan at full prices.
- Route steps show the craft count before the recipe name ("12x Minor Healing Potion"), so it's no longer cut off.

### Recipe list
- New **Leveling route** option in the profession window's Filter menu: shows only the recipes the guide uses to reach your target, in the order to craft them, with how many of each in front of the name. Follows the guide's target and route style.

## 2.0.0 — 2026-11-17

Rebuilt from GatherProfitScanner as **Profession Sage**, for WoW Forever. Everything now lives inside Blizzard's own profession window.

### Profit on every recipe
- Profit or loss next to each recipe in the profession window, with a breakdown on hover.
- Sale value is the better of the auction price (after the AH cut) and the vendor price; materials use the cheaper of auction and vendor.
- Prices from Auctionator, built-in vendor prices for common reagents, and vendor prices learned at every merchant you visit.

### Leveling guide
- A book tab under your profession tabs opens a guide beside the window.
- Type or slide a target skill; the guide plans the route from your current skill: what to craft and how many times, when to learn new recipes, and when to train the next rank.
- Three route styles: **Most profit**, **Fewest crafts** and **Balanced**. Hover the selector to compare all three.
- Counts what you'll make back by selling what you craft, so routes are ranked by net cost (or profit).
- Fail chance is shown: each step splits where the recipe changes color and shows its skill-up chance.
- Where to get each recipe: trainers (with names and zones), vendors, drops, world drops and quest rewards. Uses Questie when installed and remembers trainers and vendors you visit.
- Shopping list with what you already have subtracted; send it to Auctionator as a shopping list.

### Plan to make
- Choose how many of a recipe you want, even more than you have materials for.
- If you're short, a small popup at the side of the screen lists what you still need and ticks items off as you get them. It stays up at the auction house and after a reload.

### Gathering guide
- Herbalism, Mining, Skinning and Fishing show where to go at each skill bracket for your faction, and what you'll gather or fish there with its value.
- Zones are sorted by the nodes you've found there when GatherMate2 is installed.
- Mining can switch between the gathering guide and a smelting route.

### Data
- Recipes, skill-up colors, materials and recipe skill requirements generated from the WoW Forever client's own data (build 1.60.1.70938).
- Trainer recipe requirements are estimated until you open that trainer, then exact.
- `/sage errors` lists any errors the addon caught, for bug reports.

## 1.0.2

GatherProfitScanner for Classic Era: values of gathered materials by profession level.
