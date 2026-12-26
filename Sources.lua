local _, ns = ...

--------------------------------------------------------------------------------
-- Where to get a recipe item: vendors, drops, objects and quests.
--
-- Two sources for recipe items, neither copied into this addon:
--  * Questie's database (LibQuestieDB), read at runtime when Questie is installed.
--  * Vendors you've visited yourself, remembered account-wide.
-- Who teaches trainer recipes is in Trainers.lua, plus the trainers you've visited.
--------------------------------------------------------------------------------

local Sources = {}
ns.Sources = Sources

local WORLD_DROP_CREATURES = 8  -- more droppers than this reads as "world drop"
local SHOW_EACH = 3              -- how many vendors / creatures to name

local cache = {}

local function questieDB()
  local lib = _G.LibQuestieDB
  if type(lib) == "table" and lib.Item and lib.Npc and type(lib.Item.Get) == "function" then
    return lib
  end
end

function Sources.HasQuestie()
  return questieDB() ~= nil
end

local function zoneName(areaID)
  if type(areaID) ~= "number" or areaID == 0 then
    return nil
  end
  if C_Map and C_Map.GetAreaInfo then
    return C_Map.GetAreaInfo(areaID)
  end
end

local function friendlyToMe(friendly)
  -- Questie: "A", "H", "AH" (or nil when anyone can use them).
  if type(friendly) ~= "string" or friendly == "" or friendly == "AH" then
    return true
  end
  local faction = ns.PlayerFaction()
  return (friendly == "A" and faction == "Alliance") or (friendly == "H" and faction == "Horde")
end

local function npcInfo(lib, npc)
  local ok, name = pcall(lib.Npc.Get, npc, "name")
  if not ok or not name then
    return nil
  end
  local _, zone = pcall(lib.Npc.Get, npc, "zoneID")
  local _, friendly = pcall(lib.Npc.Get, npc, "friendlyToFaction")
  return { name = name, zone = zoneName(zone), friendly = friendly }
end

local function fromQuestie(item, result)
  local lib = questieDB()
  if not lib then
    return
  end
  local function field(key)
    local ok, value = pcall(lib.Item.Get, item, key)
    return ok and type(value) == "table" and value or nil
  end

  for _, npc in ipairs(field("vendors") or {}) do
    local info = npcInfo(lib, npc)
    if info and friendlyToMe(info.friendly) then
      table.insert(result.vendors, info)
    end
  end

  local drops = field("npcDrops") or {}
  if #drops > WORLD_DROP_CREATURES then
    result.worldDrop = true
  end
  for _, npc in ipairs(drops) do
    local info = npcInfo(lib, npc)
    if info then
      table.insert(result.drops, info)
    end
    if #result.drops >= SHOW_EACH then
      break
    end
  end
  result.dropCount = #drops

  if lib.Object and type(lib.Object.Get) == "function" then
    for _, object in ipairs(field("objectDrops") or {}) do
      local ok, name = pcall(lib.Object.Get, object, "name")
      if ok and name then
        table.insert(result.objects, name)
      end
    end
  end

  if lib.Quest and type(lib.Quest.Get) == "function" then
    for _, quest in ipairs(field("questRewards") or {}) do
      local ok, name = pcall(lib.Quest.Get, quest, "name")
      if ok and name then
        table.insert(result.quests, name)
      end
    end
  end
end

local function fromVisits(item, result)
  local seen = ns.db and ns.db.recipeVendors[item]
  if not seen then
    return
  end
  for name, zone in pairs(seen) do
    local duplicate = false
    for _, vendor in ipairs(result.vendors) do
      if vendor.name == name then
        duplicate = true
      end
    end
    if not duplicate then
      table.insert(result.vendors, 1, { name = name, zone = zone ~= "" and zone or nil, visited = true })
    end
  end
end

-- { vendors = { {name, zone}... }, drops = {...}, dropCount, worldDrop,
--   objects = { name... }, quests = { name... } }
function Sources.Get(item)
  if not item then
    return nil
  end
  local result = cache[item]
  if result then
    return result
  end
  result = { vendors = {}, drops = {}, dropCount = 0, objects = {}, quests = {} }
  fromQuestie(item, result)
  fromVisits(item, result)
  cache[item] = result
  return result
end

function Sources.IsVendorSold(item)
  local result = Sources.Get(item)
  return result ~= nil and #result.vendors > 0
end

-- One word for a list row: "Vendor", "Drop", "Quest", ...
function Sources.Kind(item)
  local s = Sources.Get(item)
  if not s then
    return nil
  end
  if #s.vendors > 0 then
    return "Vendor"
  elseif s.worldDrop then
    return "World drop"
  elseif s.dropCount > 0 then
    return "Drop"
  elseif #s.quests > 0 then
    return "Quest"
  elseif #s.objects > 0 then
    return "Container"
  end
end

local function place(entry)
  if entry.zone then
    return string.format("%s |cffa0a0a0(%s)|r", entry.name, entry.zone)
  end
  return entry.name
end

-- Adds "where to get it" lines to a tooltip. noAuction: the caller shows the
-- auction price itself; heading: in place of "Where to get it".
function Sources.AddTooltip(tooltip, item, noAuction, heading)
  local s = Sources.Get(item)
  ns.TooltipHeading(tooltip, heading or "Where to get it")
  local any = false

  for index, vendor in ipairs(s.vendors) do
    if index > SHOW_EACH then
      tooltip:AddLine(string.format("  ...and %d more vendors", #s.vendors - SHOW_EACH), 0.7, 0.7, 0.7)
      break
    end
    tooltip:AddLine("Sold by " .. place(vendor), 1, 1, 1)
    any = true
  end

  if s.worldDrop then
    tooltip:AddLine(string.format("World drop |cffa0a0a0(%d creatures)|r", s.dropCount), 1, 1, 1)
    any = true
  elseif s.dropCount > 0 then
    for _, npc in ipairs(s.drops) do
      tooltip:AddLine("Drops from " .. place(npc), 1, 1, 1)
    end
    if s.dropCount > #s.drops then
      tooltip:AddLine(string.format("  ...and %d more creatures", s.dropCount - #s.drops), 0.7, 0.7, 0.7)
    end
    any = true
  end

  for _, quest in ipairs(s.quests) do
    tooltip:AddLine("Quest reward: " .. quest, 1, 1, 1)
    any = true
  end
  for _, object in ipairs(s.objects) do
    tooltip:AddLine("Found in " .. object, 1, 1, 1)
    any = true
  end

  local auction = not noAuction and ns.Prices.Auction(item)
  if auction then
    tooltip:AddLine("On the auction house for " .. ns.Money(auction), 1, 1, 1)
    any = true
  end

  if not any then
    if Sources.HasQuestie() then
      tooltip:AddLine("Not in Questie's database.", 0.6, 0.6, 0.6, true)
    else
      tooltip:AddLine("Unknown. Install Questie to see vendors and drops, or visit a vendor that sells it.", 0.6, 0.6, 0.6, true)
    end
  end
end

--------------------------------------------------------------------------------
-- Trainers: from Questie's NPCs (trainer flag + a title like "Artisan
-- Alchemist") and from trainers you've visited.
--------------------------------------------------------------------------------

local NPC_FLAG_TRAINER = 16
local ALL_RANKS  -- set below

-- Words in a trainer's title for each profession.
local TRAINER_WORDS = {
  [171] = { "Alchem" }, [164] = { "Blacksmith", "Armorsmith", "Weaponsmith" }, [333] = { "Enchant" },
  [202] = { "Engineer" }, [165] = { "Leatherwork" }, [197] = { "Tailor" }, [185] = { "Cook", "Chef" },
  [129] = { "First Aid", "Surgeon", "Physician" }, [186] = { "Mining", "Miner" }, [182] = { "Herbalis" },
  [393] = { "Skinn" }, [356] = { "Fishing", "Fisherman" },
}

-- Rank names to numbers (Apprentice counts as the first, like Journeyman).
local RANK_ORDER = { Apprentice = 1 }
for _, step in ipairs(ns.RANK_STEPS) do
  RANK_ORDER[step.name] = step.rank
end

local trainerCache = {}

local function titleMatches(title, skillLine)
  if type(title) ~= "string" or title:find("Suppl") or title:find("Vendor") then
    return false
  end
  for _, word in ipairs(TRAINER_WORDS[skillLine] or {}) do
    if title:find(word) then
      return true
    end
  end
  return false
end

-- A trainer's title names one rank above the highest they teach:
-- "Journeyman X" teaches Apprentice (0), "Expert X" up to Journeyman (1),
-- "Artisan X" up to Expert (2), "Master X" up to Artisan (3).
local function rankOf(title)
  if title:find("Master") then
    return 3
  elseif title:find("Artisan") then
    return 2
  elseif title:find("Journeyman") then
    return 0
  end
  return 1
end

-- All trainers of a profession for your faction: { name, zone, title, rank }.
local function allTrainers(skillLine)
  if trainerCache[skillLine] then
    return trainerCache[skillLine]
  end
  local list, seen = {}, {}
  local lib = questieDB()
  if lib and type(lib.Npc.GetAllIds) == "function" then
    local ok, ids = pcall(lib.Npc.GetAllIds)
    for _, npc in ipairs(ok and ids or {}) do
      local okFlags, flags = pcall(lib.Npc.Get, npc, "npcFlags")
      if okFlags and type(flags) == "number" and bit.band(flags, NPC_FLAG_TRAINER) ~= 0 then
        local _, title = pcall(lib.Npc.Get, npc, "subName")
        if titleMatches(title, skillLine) then
          local info = npcInfo(lib, npc)
          if info and friendlyToMe(info.friendly) and not seen[info.name] then
            seen[info.name] = true
            table.insert(list, { name = info.name, zone = info.zone, title = title, rank = rankOf(title), npc = npc })
          end
        end
      end
    end
  end
  for name, visit in pairs(ns.db and ns.db.trainers[skillLine] or {}) do
    if not seen[name] and (not visit.faction or visit.faction == ns.PlayerFaction()) then
      seen[name] = true
      table.insert(list, { name = name, zone = visit.zone, title = visit.title, rank = rankOf(visit.title or "") })
    end
  end
  trainerCache[skillLine] = list
  return list
end

-- Trainers who can teach at least `minRank` (1 any, 2 Expert, 3 Artisan),
-- the ones in your current zone first.
function Sources.Trainers(skillLine, minRank)
  local curated = Sources.RankTrainers(skillLine, minRank)
  if curated then
    return curated
  end
  local here = GetRealZoneText and GetRealZoneText()
  local result = {}
  local anyRank = ALL_RANKS[skillLine]
  for _, trainer in ipairs(allTrainers(skillLine)) do
    if anyRank or trainer.rank >= (minRank or 1) then
      table.insert(result, trainer)
    end
  end
  table.sort(result, function(a, b)
    local aHere, bHere = a.zone == here, b.zone == here
    if aHere ~= bHere then
      return aHere
    end
    if a.rank ~= b.rank then
      return a.rank < b.rank
    end
    return (a.zone or "") < (b.zone or "")
  end)
  return result
end

-- The trainer rank a recipe or training step needs (0 Apprentice ... 3 Artisan).
function Sources.RankForSkill(skill)
  local rank = 0
  for _, step in ipairs(ns.RANK_STEPS) do
    if skill >= step.at then
      rank = step.rank
    end
  end
  return rank
end

local POISONS = 40  -- taught by class trainers, which Trainers.lua doesn't cover

local function forMyFaction(faction)
  return not faction or faction == ns.PlayerFaction()
end

-- The trainers in Trainers.lua who teach a recipe, for your faction.
local function listedTrainers(recipe)
  local result = {}
  for _, index in ipairs(ns.TRAINER_LISTS[ns.TAUGHT_BY[recipe.spell]] or {}) do
    local name, faction, area = unpack(ns.TRAINERS[index], 1, 3)
    if forMyFaction(faction) then
      table.insert(result, { name = name, zone = zoneName(area) })
    end
  end
  return result
end

-- The trainers you've seen teaching a recipe.
local function visitedTrainers(recipe)
  local result = {}
  for name, visit in pairs(ns.db.trainers[recipe.skillLine] or {}) do
    if visit.teaches and visit.teaches[recipe.spell] and forMyFaction(visit.faction) then
      table.insert(result, { name = name, zone = visit.zone, title = visit.title })
    end
  end
  table.sort(result, function(a, b) return a.name < b.name end)
  return result
end

-- Who teaches a recipe: the trainers you've seen it at, then the others known
-- to teach it, without any whose whole list you've seen and doesn't have it.
-- The ones in your zone come first. Empty when no trainer of your faction does.
function Sources.RecipeTrainers(recipe)
  local visits = ns.db.trainers[recipe.skillLine] or {}
  local result, seen = visitedTrainers(recipe), {}
  for _, trainer in ipairs(result) do
    seen[trainer.name] = true
  end
  local others = listedTrainers(recipe)
  if #others == 0 and recipe.skillLine == POISONS then
    others = Sources.Trainers(recipe.skillLine, Sources.RankForSkill(recipe.learn))
  end
  for _, trainer in ipairs(others) do
    local visit = visits[trainer.name]
    if not seen[trainer.name] and not (visit and visit.complete) then
      table.insert(result, trainer)
    end
  end
  local here, sorted = GetRealZoneText and GetRealZoneText(), {}
  for _, wanted in ipairs({ true, false }) do
    for _, trainer in ipairs(result) do
      if (trainer.zone == here) == wanted then
        table.insert(sorted, trainer)
      end
    end
  end
  return sorted
end

-- The specialization (Goblin Engineer, Armorsmith, ...) a recipe needs and you
-- don't have, or nil.
function Sources.MissingSpec(recipe)
  local spec = ns.RECIPE_SPECS[recipe.spell]
  if spec and not (IsPlayerSpell and IsPlayerSpell(spec)) then
    return C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spec) or "another"
  end
end

-- Can a trainer of your faction teach you this recipe? Skill-1 recipes without
-- a recipe item come with the profession.
function Sources.IsTrainerTaught(recipe)
  if ns.TAUGHT_BY[recipe.spell] and #listedTrainers(recipe) > 0 then
    return true
  end
  if #visitedTrainers(recipe) > 0 then
    return true
  end
  return not recipe.recipeItem and (recipe.learn <= 1 or recipe.skillLine == POISONS)
end

-- For a recipe with no trainer or recipe item: how to get it, as far as known.
function Sources.OtherSource(recipe)
  local spec = Sources.MissingSpec(recipe)
  if spec then
    return string.format("Needs the %s specialization, which you don't have.", spec)
  elseif ns.RECIPE_QUESTS[recipe.spell] then
    return string.format("Taught by the quest \"%s\".", ns.RECIPE_QUESTS[recipe.spell])
  elseif ns.TAUGHT_BY[recipe.spell] then
    return "Only taught by trainers of the other faction."
  end
  return "Not taught by trainers. It comes from a quest or another special source."
end

-- Remembers a recipe the open trainer teaches; complete = their whole list was read.
function Sources.RememberTaught(skillLine, spells, complete)
  local name = UnitName("npc")
  if not name then
    return
  end
  ns.db.trainers[skillLine] = ns.db.trainers[skillLine] or {}
  local visit = ns.db.trainers[skillLine][name] or { zone = GetRealZoneText and GetRealZoneText() or "", title = "" }
  ns.db.trainers[skillLine][name] = visit
  visit.teaches = visit.teaches or {}
  for spell in pairs(spells) do
    visit.teaches[spell] = true
  end
  visit.complete = visit.complete or complete or nil
end

function Sources.RankNumber(rankName)
  return RANK_ORDER[rankName] or 1
end

--------------------------------------------------------------------------------
-- Who teaches each rank. Questie's titles are a guide for Apprentice and
-- Journeyman, but Expert and Artisan are only taught by a few NPCs, listed
-- here (WoW Forever, checked against warcrafttavern.com and
-- wow-professions.com). Positions are uiMapID and x, y in percent, for
-- waypoints; no map means no fixed spot.
--------------------------------------------------------------------------------

local STORMWIND, ORGRIMMAR, IRONFORGE, THUNDER_BLUFF, DARNASSUS, UNDERCITY = 1453, 1454, 1455, 1456, 1457, 1458
local ELWYNN, STONETALON, FERALAS, SWAMP, STRANGLETHORN, TANARIS = 1429, 1442, 1444, 1435, 1434, 1446
local HINTERLANDS, DUSTWALLOW, HILLSBRAD, ARATHI, ASHENVALE, DESOLACE = 1425, 1445, 1424, 1417, 1440, 1443

-- Mining, Herbalism and Skinning trainers teach every rank.
ALL_RANKS = { [186] = true, [182] = true, [393] = true }

local function npc(name, placeText, faction, map, x, y)
  return { name = name, place = placeText, faction = faction, map = map, x = x, y = y }
end

-- [skill line][rank] = list of trainers (faction nil = both).
local RANK_TRAINERS = {
  [171] = { -- Alchemy
    [2] = { npc("Ainethil", "Craftsmen's Terrace, Darnassus", "Alliance", DARNASSUS, 55.5, 23.1),
            npc("Doctor Herbert Halsey", "The Apothecarium, Undercity", "Horde", UNDERCITY, 48.3, 72.3) },
    [3] = { npc("Kylanna Windwhisper", "Feathermoon Stronghold, Feralas", "Alliance", FERALAS, 32.6, 43.7),
            npc("Rogvar", "Stonard, Swamp of Sorrows", "Horde", SWAMP, 48.3, 55.5) },
  },
  [164] = { -- Blacksmithing
    [2] = { npc("Bengus Deepforge", "The Great Forge, Ironforge", "Alliance", IRONFORGE, 51.6, 42.4),
            npc("Saru Steelfury", "Valley of Honor, Orgrimmar", "Horde", ORGRIMMAR, 82.4, 23.5) },
    [3] = { npc("Brikk Keencraft", "Booty Bay, Stranglethorn Vale", nil, STRANGLETHORN, 29.0, 75.5) },
  },
  [333] = { -- Enchanting
    [2] = { npc("Kitta Firewind", "Tower of Azora, Elwynn Forest", "Alliance", ELWYNN, 64.9, 70.7),
            npc("Hgarth", "Sun Rock Retreat, Stonetalon Mountains", "Horde", STONETALON, 49.2, 57.2) },
    [3] = { npc("Annora", "inside Uldaman, Badlands", nil) },
  },
  [202] = { -- Engineering
    [2] = { npc("Springspindle Fizzlegear", "Tinker Town, Ironforge", "Alliance", IRONFORGE, 68.8, 45.2),
            npc("Roxxik", "Valley of Honor, Orgrimmar", "Horde", ORGRIMMAR, 76.0, 25.0) },
    [3] = { npc("Buzzek Bracketswing", "Gadgetzan, Tanaris", nil, TANARIS, 52.2, 27.6) },
  },
  [165] = { -- Leatherworking
    [2] = { npc("Telonis", "Craftsmen's Terrace, Darnassus", "Alliance", DARNASSUS, 64.6, 21.5),
            npc("Una", "Middle Rise, Thunder Bluff", "Horde", THUNDER_BLUFF, 41.7, 42.7) },
    [3] = { npc("Drakk Stonehand", "Aerie Peak, The Hinterlands", "Alliance", HINTERLANDS, 13.4, 43.4),
            npc("Hahrana Ironhide", "Camp Mojache, Feralas", "Horde", FERALAS, 74.4, 43.1) },
  },
  [197] = { -- Tailoring
    [2] = { npc("Georgio Bolero", "Mage Quarter, Stormwind", "Alliance", STORMWIND, 53.3, 81.7),
            npc("Josef Gregorian", "Magic Quarter, Undercity", "Horde", UNDERCITY, 70.8, 30.6) },
    [3] = { npc("Timothy Worthington", "Theramore Isle, Dustwallow Marsh", "Alliance", DUSTWALLOW, 66.2, 51.6),
            npc("Daryl Stack", "Tarren Mill, Hillsbrad Foothills", "Horde", HILLSBRAD, 63.6, 20.8) },
  },
}

-- First Aid and Cooking don't train Expert and Artisan: Expert is a book you
-- buy and read, Artisan is a quest. `at` is who to visit, by faction or `any`.
local SPECIAL_RANKS = {
  [129] = {
    [2] = { book = 16084, name = "Expert First Aid - Under Wraps", needs = 125, cost = 10000, at = {
      Alliance = npc("Deneb Walker", "Stromgarde Keep, Arathi Highlands", nil, ARATHI, 27.0, 58.8),
      Horde = npc("Balai Lok'Wein", "Brackenwall Village, Dustwallow Marsh", nil, DUSTWALLOW, 36.5, 30.5) } },
    [3] = { quest = "Triage", needs = 225, level = 35, at = {
      Alliance = npc("Doctor Gustaf VanHowzen", "Theramore Isle, Dustwallow Marsh", nil, DUSTWALLOW, 67.5, 48.8),
      Horde = npc("Doctor Gregory Victor", "Hammerfall, Arathi Highlands", nil, ARATHI, 73.5, 36.9) },
      note = "Bandage the wounded soldiers in the doctor's triage area before they die." },
  },
  [185] = {
    [2] = { book = 16072, name = "Expert Cookbook", needs = 125, cost = 10000, at = {
      Alliance = npc("Shandrina", "Silverwind Refuge, Ashenvale", nil, ASHENVALE, 49.5, 67.0),
      Horde = npc("Wulan", "Shadowprey Village, Desolace", nil, DESOLACE, 26.1, 69.7) } },
    [3] = { quest = "Clamlette Surprise", needs = 225, level = 35, at = {
      any = npc("Dirge Quikcleave", "Gadgetzan, Tanaris", nil, TANARIS, 52.6, 27.9) },
      note = "Bring 12 Giant Egg, 10 Zesty Clam Meat and 20 Alterac Swiss." },
  },
  [356] = {
    [2] = { book = 16083, name = "Expert Fishing - The Bass and You", needs = 125, level = 20, cost = 10000, at = {
      any = npc("Old Man Heming", "Booty Bay, Stranglethorn Vale", nil, STRANGLETHORN, 27.6, 77.4) } },
    [3] = { quest = "Nat Pagle, Angler Extreme", needs = 225, at = {
      any = npc("Nat Pagle", "Dustwallow Marsh", nil, DUSTWALLOW, 58.4, 60.0) },
      note = "Nat Pagle asks for rare fish caught around Azeroth." },
  },
}

-- What a trainer rank needs: skill, character level, cost in copper.
local RANK_NEEDS = {
  [1] = { skill = 50, level = 10, cost = 500 },
  [2] = { skill = 125, level = 20, cost = 5000 },
  [3] = { skill = 200, level = 35, cost = 50000 },
}

-- The listed Expert/Artisan trainers for your faction, or nil when this rank
-- isn't in the list (Questie's trainers are used then).
function Sources.RankTrainers(skillLine, rank)
  local list = RANK_TRAINERS[skillLine] and RANK_TRAINERS[skillLine][rank]
  if not list then
    return nil
  end
  local result = {}
  for _, entry in ipairs(list) do
    if not entry.faction or entry.faction == ns.PlayerFaction() then
      table.insert(result, { name = entry.name, zone = entry.place, spot = entry })
    end
  end
  return result
end

-- How to reach a rank (2 Expert, 3 Artisan) when it isn't a trainer, or nil.
function Sources.SpecialRank(skillLine, rank)
  local ranks = SPECIAL_RANKS[skillLine]
  return ranks and ranks[rank]
end

-- Who to visit for it, for your faction.
function Sources.SpecialRankNPC(special)
  return special.at[ns.PlayerFaction()] or special.at.any
end

local tomtomWaypoint

-- Removes the waypoint this addon set, unless you've put your own since.
function Sources.ClearWaypoint()
  local spot = ns.char.waypoint
  ns.char.waypoint = nil
  if tomtomWaypoint and TomTom and type(TomTom.RemoveWaypoint) == "function" then
    pcall(TomTom.RemoveWaypoint, TomTom, tomtomWaypoint)
  end
  tomtomWaypoint = nil
  if spot and C_Map and C_Map.GetUserWaypoint and C_Map.ClearUserWaypoint then
    local pin = C_Map.GetUserWaypoint()
    if pin and pin.position and pin.uiMapID == spot.map and math.abs(pin.position.x * 100 - spot.x) < 0.1
      and math.abs(pin.position.y * 100 - spot.y) < 0.1 then
      C_Map.ClearUserWaypoint()
    end
  end
end

-- Puts a waypoint on someone: the map pin (and TomTom's arrow when installed).
-- Returns true when one was set.
function Sources.SetWaypoint(spot)
  if not spot or not spot.map then
    return false
  end
  Sources.ClearWaypoint()  -- the previous one
  local x, y = spot.x / 100, spot.y / 100
  local set = false
  if TomTom and type(TomTom.AddWaypoint) == "function" then
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, spot.map, x, y, { title = spot.name, from = ns.TITLE, persistent = false })
    tomtomWaypoint = ok and uid or nil
    set = ok or set
  end
  if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates
    and (not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(spot.map)) then
    local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(spot.map, x, y))
    if ok and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
      pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    set = ok or set
  end
  if set then
    ns.char.waypoint = { name = spot.name, map = spot.map, x = spot.x, y = spot.y, kind = spot.kind }
    ns.Print(string.format("Waypoint set: %s, %s (%.1f, %.1f).", spot.name, spot.place, spot.x, spot.y))
  end
  return set
end

--------------------------------------------------------------------------------
-- Places to set a waypoint to: vendors, trainers and gathering zones, closest
-- first. Vendors are Questie's and the ones you've visited (ns.db.vendorSpots). What you saw a vendor sell
-- wins: Questie lists some items on vendors who don't have them in Forever.
--------------------------------------------------------------------------------

-- Questie gives general trade goods vendors (and poison sellers) long lists
-- they may not have in Forever: Shadi Mistrunner in Thunder Bluff has no vials.
-- Until you've visited one, they count as this many yards further away than
-- specialists ("Tailoring Supplies", "Alchemy Supplies", "Cooking Supplier").
local DOUBTFUL = 1000
local DOUBTFUL_TITLES = { "Trade", "Poison", "Shady" }

local function isDoubtful(title)
  for _, word in ipairs(DOUBTFUL_TITLES) do
    if type(title) == "string" and title:find(word) then
      return true
    end
  end
  return false
end

local MENU_HEIGHT = 340  -- of the list to choose from; longer ones scroll
local ZONE_MAP = 3  -- Enum.UIMapType.Zone; cities are too, dungeons aren't

local areaMaps

-- Questie's zone numbers to map numbers. Its support data is Lua source or a table.
local function mapOfArea(lib, area)
  if not areaMaps then
    areaMaps = {}
    local ok, zones = pcall(function() return lib.Support.Get("ZoneDB").private end)
    for _, key in ipairs({ "areaIdToUiMapId", "areaIdToUiMapIdOverride" }) do
      local data = ok and zones and zones[key]
      if type(data) == "string" then
        local chunk = loadstring(data)
        data = chunk and chunk()
      end
      for id, map in pairs(type(data) == "table" and data or {}) do
        areaMaps[id] = map
      end
    end
  end
  return areaMaps[area]
end

-- Continent and position there, in yards.
local function worldPosition(map, x, y)
  if C_Map.GetWorldPosFromMapPos and CreateVector2D then
    local ok, continent, position = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if ok and continent and position then
      return continent, position.x, position.y
    end
  end
end

local function playerSpot()
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local position = map and C_Map.GetPlayerMapPosition(map, "player")
  if position then
    return map, position.x, position.y
  end
end

local vendorCache = {}
local sentTo  -- { name, item }: who the last vendor waypoint was for

-- Every place an item is sold, for your faction: spots for SetWaypoint, plus
-- their continent and position there.
local function vendorSpots(item)
  if vendorCache[item] then
    return vendorCache[item]
  end
  local result, named = {}, {}
  local function add(name, map, x, y, placeText, doubtful)
    local info = map and map > 0 and C_Map.GetMapInfo(map)
    if info and info.mapType == ZONE_MAP then
      local continent, worldX, worldY = worldPosition(map, x / 100, y / 100)
      named[name] = true
      table.insert(result, { name = name, place = placeText or info.name, map = map, x = x, y = y,
        continent = continent, worldX = worldX, worldY = worldY, doubtful = doubtful })
    end
  end
  local lib = questieDB()
  if lib then
    local ok, vendors = pcall(lib.Item.Get, item, "vendors")
    for _, npc in ipairs(ok and type(vendors) == "table" and vendors or {}) do
      local info = npcInfo(lib, npc)
      local okSpawns, spawns = pcall(lib.Npc.Get, npc, "spawns")
      local visit = info and ns.db.vendorSpots[info.name]
      local sells = not visit or visit.items[item]
      if info and sells and friendlyToMe(info.friendly) and okSpawns and type(spawns) == "table" then
        local doubtful = false
        if not visit then
          local _, title = pcall(lib.Npc.Get, npc, "subName")
          doubtful = isDoubtful(title)
        end
        for area, points in pairs(spawns) do
          for _, point in ipairs(points) do
            if point[1] > 0 and point[2] > 0 then
              add(info.name, mapOfArea(lib, area), point[1], point[2], nil, doubtful)
            end
          end
        end
      end
    end
  end
  for name, visit in pairs(ns.db.vendorSpots) do
    if visit.items[item] == true and not named[name] and (not visit.faction or visit.faction == ns.PlayerFaction()) then
      add(name, visit.map, visit.x, visit.y, visit.place)
    end
  end
  table.sort(result, function(a, b)
    if a.place ~= b.place then
      return a.place < b.place
    end
    return a.name < b.name
  end)
  vendorCache[item] = result
  return result
end

-- Some spots, closest first; each gets its `distance` in yards (nil when it's on
-- the other continent, or where you are isn't known; those come last).
local function byDistance(spots)
  local map, x, y = playerSpot()
  local continent, worldX, worldY
  if map then
    continent, worldX, worldY = worldPosition(map, x, y)
  end
  local sorted = {}
  for _, spot in ipairs(spots) do
    if not spot.worldX then
      spot.continent, spot.worldX, spot.worldY = worldPosition(spot.map, spot.x / 100, spot.y / 100)
    end
    spot.distance = continent and spot.continent == continent
      and math.sqrt((spot.worldX - worldX) ^ 2 + (spot.worldY - worldY) ^ 2) or nil
    spot.score = spot.distance and spot.distance + (spot.doubtful and DOUBTFUL or 0) or math.huge
    table.insert(sorted, spot)
  end
  table.sort(sorted, function(a, b)
    if a.score ~= b.score then
      return a.score < b.score
    elseif a.place ~= b.place then
      return (a.place or "") < (b.place or "")
    end
    return a.name < b.name
  end)
  return sorted
end

-- A step's places: { title, spots = function giving them closest first,
-- none = what to say when there aren't any, item = what's bought there }.
-- The spots are only worked out when you hover or click.

function Sources.VendorPlaces(item)
  return {
    title = "Who sells " .. (ns.ItemLabel(item)),
    label = "Closest vendor",
    item = item,
    spots = function() return C_Map and byDistance(vendorSpots(item)) or {} end,
    none = Sources.HasQuestie() and "No vendor location known yet. Visit one that sells it and it will be remembered."
      or "Install Questie to get waypoints to vendors, or visit one that sells it and it will be remembered.",
  }
end

local trainerSpots  -- [name] = spot, from Trainers.lua

-- Where trainers are: listed ones, then Questie's position for the NPC.
local function spotsOfTrainers(trainers)
  if not trainerSpots then
    trainerSpots = {}
    for _, trainer in ipairs(ns.TRAINERS) do
      local name, _, area, map, x, y = unpack(trainer, 1, 6)
      if map and x and y then
        trainerSpots[name] = { name = name, place = zoneName(area) or "", map = map, x = x, y = y }
      end
    end
  end
  local lib, result = questieDB(), {}
  for _, trainer in ipairs(trainers) do
    local spot = trainer.spot or trainerSpots[trainer.name]
    if not spot and lib and trainer.npc then
      local ok, spawns = pcall(lib.Npc.Get, trainer.npc, "spawns")
      for area, points in pairs(ok and type(spawns) == "table" and spawns or {}) do
        local map, point = mapOfArea(lib, area), points[1]
        local info = map and map > 0 and C_Map.GetMapInfo(map)
        if point and point[1] > 0 and info and info.mapType == ZONE_MAP then
          spot = { name = trainer.name, place = info.name, map = map, x = point[1], y = point[2] }
        end
      end
      trainerSpots[trainer.name] = spot
    end
    if spot and spot.map then
      table.insert(result, spot)
    end
  end
  return result
end

local NO_TRAINER = "No trainer location known."

function Sources.TrainerPlaces(recipe)
  return {
    title = "Who teaches " .. ns.Recipes.Name(recipe),
    label = "Closest trainer",
    spots = function() return C_Map and byDistance(spotsOfTrainers(Sources.RecipeTrainers(recipe))) or {} end,
    none = NO_TRAINER,
  }
end

-- Who to visit to learn a rank: a trainer, or who has its book or quest.
function Sources.RankPlaces(skillLine, rank, rankName)
  local special = Sources.SpecialRank(skillLine, rank)
  return {
    title = string.format("%s %s", rankName, ns.PROFESSION_NAMES[skillLine] or ""),
    label = special and "Who to visit" or "Closest trainer",
    spots = function()
      if not C_Map then
        return {}
      elseif special then
        return byDistance(spotsOfTrainers({ { spot = Sources.SpecialRankNPC(special) } }))
      end
      return byDistance(spotsOfTrainers(Sources.Trainers(skillLine, rank)))
    end,
    none = NO_TRAINER,
  }
end

--------------------------------------------------------------------------------
-- Gathering zones: the closest herb or ore node in each (Questie's positions),
-- or the middle of the zone for skins and fish.
--------------------------------------------------------------------------------

local zoneMaps  -- [zone name] = map

local function mapOfZone(name)
  if not zoneMaps then
    zoneMaps = {}
    for _, continent in ipairs({ 1414, 1415 }) do  -- Kalimdor, Eastern Kingdoms
      for _, info in ipairs(C_Map.GetMapChildrenInfo and C_Map.GetMapChildrenInfo(continent, ZONE_MAP, true) or {}) do
        zoneMaps[info.name] = zoneMaps[info.name] or info.mapID
      end
    end
  end
  return zoneMaps[name]
end

local nodeCache = {}

-- [map] = list of spots where an item's herb or ore grows.
local function nodesOf(skillLine, item)
  if nodeCache[item] then
    return nodeCache[item]
  end
  local lib = questieDB()
  local keyword = ns.NodeKeyword(skillLine, item)  -- nil until the item's name has loaded
  if not (lib and lib.Object and keyword) then
    return {}
  end
  local result = {}
  local ok, objects = pcall(lib.Item.Get, item, "objectDrops")
  for _, object in ipairs(ok and type(objects) == "table" and objects or {}) do
    local okName, name = pcall(lib.Object.Get, object, "name")
    -- Not the chests that can have some in them.
    if okName and type(name) == "string" and name:find(keyword, 1, true) then
      local okSpawns, spawns = pcall(lib.Object.Get, object, "spawns")
      for area, points in pairs(okSpawns and type(spawns) == "table" and spawns or {}) do
        local map = mapOfArea(lib, area)
        local info = map and map > 0 and C_Map.GetMapInfo(map)
        if info and info.mapType == ZONE_MAP then
          result[map] = result[map] or {}
          for _, point in ipairs(points) do
            if point[1] > 0 and point[2] > 0 then
              table.insert(result[map], { name = name, place = info.name, map = map, x = point[1], y = point[2], kind = "node" })
            end
          end
        end
      end
    end
  end
  nodeCache[item] = result
  return result
end

-- One place per zone. items = { { item, need }... }: only what your skill can
-- gather counts, unless that's nothing.
function Sources.ZonePlaces(skillLine, zones, items, skill)
  local function spots()
    local wanted = {}
    for _, entry in ipairs(items) do
      if entry.need <= (skill or 0) then
        table.insert(wanted, entry.item)
      end
    end
    if #wanted == 0 then
      for _, entry in ipairs(items) do
        table.insert(wanted, entry.item)
      end
    end
    local result, empty = {}, {}
    for _, zone in ipairs(zones) do
      local map = C_Map and mapOfZone(zone.name)
      if map then
        local nodes = {}
        for _, item in ipairs(wanted) do
          for _, node in ipairs(nodesOf(skillLine, item)[map] or {}) do
            table.insert(nodes, node)
          end
        end
        if #nodes > 0 then
          table.insert(result, byDistance(nodes)[1])
        else
          table.insert(empty, { name = zone.name, place = "middle of the zone", map = map, x = 50, y = 50, kind = "zone" })
        end
      end
    end
    -- Zones without a known node come after the ones that have some.
    result = byDistance(result)
    for _, spot in ipairs(byDistance(empty)) do
      table.insert(result, spot)
    end
    return result
  end
  return { title = "Where to go", label = "Closest", spots = spots, none = "No location known for these zones." }
end

--------------------------------------------------------------------------------
-- Going there. Everywhere in the addon: click shows a recipe, shift-click sets
-- a waypoint to the closest place, right-click lists them all to choose from.
--------------------------------------------------------------------------------

local function goTo(places, spot)
  sentTo = places.item and { name = spot.name, item = places.item } or nil
  if not Sources.SetWaypoint(spot) then
    ns.Print(string.format("%s is in %s (%.1f, %.1f), but the game didn't allow a waypoint there.",
      spot.name, spot.place, spot.x, spot.y))
  end
end

function Sources.GoToClosest(places)
  local spot = places.spots()[1]
  if spot then
    goTo(places, spot)
  else
    ns.Print(places.none)
  end
end

-- Got there: talking to whoever it points at removes the waypoint, and so does
-- gathering: near the node it points at, or anywhere in the zone.
local ARRIVED = 60  -- yards

local function metNPC()
  local waypoint = ns.char and ns.char.waypoint
  local name = waypoint and not waypoint.kind and UnitName("npc")
  if name and not (issecretvalue and issecretvalue(name)) and name == waypoint.name then
    Sources.ClearWaypoint()
  end
end
for _, event in ipairs({ "MERCHANT_SHOW", "TRAINER_SHOW", "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS" }) do
  ns.On(event, metNPC)
end

ns.On("LOOT_OPENED", function()
  local waypoint = ns.char and ns.char.waypoint
  if not (waypoint and waypoint.kind) then
    return
  end
  local map, x, y = playerSpot()
  if not map then
    return
  elseif waypoint.kind == "zone" then
    if map == waypoint.map then
      Sources.ClearWaypoint()
    end
    return
  end
  local spot = { name = waypoint.name, map = waypoint.map, x = waypoint.x, y = waypoint.y }
  local distance = byDistance({ spot })[1].distance
  if distance and distance <= ARRIVED then
    Sources.ClearWaypoint()
  end
end)

local function distanceText(spot)
  return spot.distance and string.format("%d yards", math.floor(spot.distance + 0.5)) or "other continent"
end

function Sources.ChoosePlace(owner, places)
  local spots = places.spots()
  if #spots == 0 or not (MenuUtil and MenuUtil.CreateContextMenu) then
    Sources.GoToClosest(places)
    return
  end
  GameTooltip:Hide()
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:SetScrollMode(MENU_HEIGHT)
    root:CreateTitle(places.title)
    for _, spot in ipairs(spots) do
      root:CreateButton(string.format("%s |cffa0a0a0(%s)|r  |cffffd100%s|r%s", spot.name, spot.place, distanceText(spot),
        spot.doubtful and " |cff808080may not have it|r" or ""), function() goTo(places, spot) end)
    end
  end)
end

-- Tooltip lines: the closest place, and what to click.
function Sources.AddPlaceLines(tooltip, places)
  local spots = places.spots()
  local spot = spots[1]
  if not spot then
    tooltip:AddLine(places.none, 0.6, 0.6, 0.6, true)
    return
  end
  tooltip:AddLine(string.format("%s: %s |cffa0a0a0(%s, %s)|r", places.label, spot.name, spot.place, distanceText(spot)), 1, 1, 1, true)
  tooltip:AddLine("Shift-click to set a waypoint.", 0.4, 0.8, 1)
  if #spots > 1 then
    tooltip:AddLine(string.format("Right-click to choose another (%d).", #spots - 1), 0.4, 0.8, 1)
  end
end

local function addSpecialRankLines(tooltip, special)
  local where = Sources.SpecialRankNPC(special)
  local whereText = where and string.format("%s |cffa0a0a0(%s)|r", where.name, where.place)
  local levelText = special.level and string.format(" and character level %d", special.level) or ""
  if special.book then
    tooltip:AddLine(string.format("Buy and read the book %s (%s, readable from skill %d%s). It isn't taught by trainers.",
      special.name, ns.Money(special.cost), special.needs, levelText), 1, 1, 1, true)
    ns.TooltipHeading(tooltip, "Where to get it")
    if whereText then
      tooltip:AddLine("Sold by " .. whereText, 1, 1, 1, true)
    end
    local auction = ns.Prices.Auction(special.book)
    if auction then
      tooltip:AddLine("On the auction house for " .. ns.Money(auction), 1, 1, 1)
    end
  else
    tooltip:AddLine(string.format("Complete the quest \"%s\" (needs skill %d%s). It isn't taught by trainers.",
      special.quest, special.needs, levelText), 1, 1, 1, true)
    if whereText then
      ns.TooltipHeading(tooltip, "Quest from")
      tooltip:AddLine(whereText, 1, 1, 1, true)
    end
    if special.note then
      tooltip:AddLine(special.note, 0.8, 0.8, 0.8, true)
    end
  end
end

local function addTrainers(tooltip, trainers)
  ns.TooltipHeading(tooltip, "Trainers")
  if #trainers == 0 then
    tooltip:AddLine(Sources.HasQuestie() and "None found in Questie's database." or
      "Install Questie to see trainers here, or visit one and it will be remembered.", 0.6, 0.6, 0.6, true)
    return
  end
  local here = GetRealZoneText and GetRealZoneText()
  for index, trainer in ipairs(trainers) do
    if index > 5 then
      tooltip:AddLine(string.format("  ...and %d more", #trainers - 5), 0.7, 0.7, 0.7)
      break
    end
    local label = place(trainer)
    if trainer.title and trainer.title ~= "" then
      label = label .. " |cff808080<" .. trainer.title .. ">|r"
    end
    tooltip:AddLine(label, trainer.zone == here and 0.4 or 1, 1, trainer.zone == here and 0.4 or 1)
  end
end

-- The trainers who teach a recipe.
function Sources.AddTrainerTooltip(tooltip, recipe)
  addTrainers(tooltip, Sources.RecipeTrainers(recipe))
end

-- Tooltip for a "learn the next rank" step: rank 1 Journeyman, 2 Expert,
-- 3 Artisan; `at` is the skill the route stops at.
function Sources.AddRankTooltip(tooltip, skillLine, rank, rankName, at)
  tooltip:SetText(string.format("%s %s", rankName, ns.PROFESSION_NAMES[skillLine] or ""))
  Sources.AddRankLines(tooltip, skillLine, rank, rankName, at)
end

-- The body of a rank tooltip (what it takes and where), for any tooltip.
function Sources.AddRankLines(tooltip, skillLine, rank, rankName, at)
  tooltip:AddLine(string.format("Your skill stops at %d until you learn %s.", at, rankName), 1, 1, 1, true)
  local special = Sources.SpecialRank(skillLine, rank)
  if special then
    addSpecialRankLines(tooltip, special)
  else
    local needs = RANK_NEEDS[rank]
    if needs then
      local level = (needs.level and not ALL_RANKS[skillLine] and not SPECIAL_RANKS[skillLine]) and string.format(", character level %d", needs.level) or ""
      tooltip:AddLine(string.format("Needs skill %d%s. Costs %s.", needs.skill, level, ns.Money(needs.cost)),
        0.8, 0.8, 0.8, true)
    end
    addTrainers(tooltip, Sources.Trainers(skillLine, rank))
  end
  tooltip:AddLine(" ")
  Sources.AddPlaceLines(tooltip, Sources.RankPlaces(skillLine, rank, rankName))
end

local function rememberTrainer()
  if not ns.db or not GetTrainerServiceSkillReq or not GetNumTrainerServices then
    return
  end
  local name = UnitName("npc")
  if not name or GetNumTrainerServices() == 0 then
    return
  end
  local skillLine = ns.SkillLineByName(GetTrainerServiceSkillReq(1))
  if not skillLine then
    return
  end
  ns.db.trainers[skillLine] = ns.db.trainers[skillLine] or {}
  local title = ""
  if C_TooltipInfo and C_TooltipInfo.GetUnit then
    local data = C_TooltipInfo.GetUnit("npc")
    local line = data and data.lines and data.lines[2]
    title = line and line.leftText or ""
  end
  local visit = ns.db.trainers[skillLine][name] or {}
  visit.zone, visit.title, visit.faction = GetRealZoneText and GetRealZoneText() or "", title, ns.PlayerFaction()
  ns.db.trainers[skillLine][name] = visit
  trainerCache[skillLine] = nil
end

ns.On("TRAINER_SHOW", ns.Debounce(rememberTrainer, 0.3))

--------------------------------------------------------------------------------
-- Remember vendors you visit that sell recipes.
--------------------------------------------------------------------------------

local function rememberVendor()
  if not ns.db or not GetMerchantNumItems or not GetMerchantItemID then
    return
  end
  local vendor = UnitName("npc")
  if not vendor then
    return
  end
  local zone = (GetRealZoneText and GetRealZoneText()) or ""
  local learned = false
  -- You're standing next to them, so your position will do as theirs.
  local map, x, y = playerSpot()
  local visit = { map = map, x = map and x * 100, y = map and y * 100, place = zone ~= "" and zone or nil,
    faction = UnitFactionGroup("npc"), items = {} }
  local complete = GetMerchantNumItems() > 0  -- false while some items are still loading
  for index = 1, GetMerchantNumItems() do
    local item = GetMerchantItemID(index)
    if not item then
      complete = false
    elseif ns.Recipes.IsRecipeItem(item) then
      visit.items[item] = true
    elseif ns.Recipes.IsReagent(item) then
      local _, _, available = ns.Prices.MerchantItem(index)
      visit.items[item] = available == -1 or "few"
    end
    if item and ns.Recipes.IsRecipeItem(item) then
      ns.db.recipeVendors[item] = ns.db.recipeVendors[item] or {}
      if ns.db.recipeVendors[item][vendor] ~= zone then
        ns.db.recipeVendors[item][vendor] = zone
        cache[item] = nil
        learned = true
      end
    end
  end
  if complete then
    ns.db.vendorSpots[vendor] = visit
    wipe(vendorCache)
    -- Sent here for something they don't sell: on to the next closest.
    if sentTo and sentTo.name == vendor then
      local item = sentTo.item
      sentTo = nil
      if not visit.items[item] then
        ns.Print(string.format("%s doesn't sell %s. Looking for the next closest vendor.", vendor, (ns.ItemLabel(item))))
        Sources.GoToClosest(Sources.VendorPlaces(item))
      end
    end
  end
  if learned then
    ns.Fire("KNOWN_CHANGED")
  end
end

local queueRemember = ns.Debounce(rememberVendor, 0.5)
ns.On("MERCHANT_SHOW", queueRemember)
ns.On("MERCHANT_UPDATE", queueRemember)
