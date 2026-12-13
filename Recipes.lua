local _, ns = ...

local Recipes = {}
ns.Recipes = Recipes

--------------------------------------------------------------------------------
-- Recipe data (Data.lua), unpacked on first use
--------------------------------------------------------------------------------

local byProfession = {}
local bySpell = {}

local function playerRaceBit()
  local raceID = select(3, UnitRace("player"))
  return raceID and 2 ^ (raceID - 1) or 0
end

local function parseReagents(text)
  local reagents = {}
  for item, count in text:gmatch("(%d+):(%d+)") do
    table.insert(reagents, { item = tonumber(item), count = tonumber(count) })
  end
  return reagents
end

-- Tools a recipe needs (a runed rod, a hammer), or nil when it needs none.
local function parseTools(text)
  local tools
  for item in (text or ""):gmatch("%d+") do
    tools = tools or {}
    table.insert(tools, tonumber(item))
  end
  return tools
end

-- What the game itself shows for a recipe, where it differs from Data.lua
-- (patches and server-side changes): materials, how many it makes, and when it
-- turns yellow and grey. Saved account-wide in ns.db.live.
local function applyLive(recipe)
  local live = ns.db and ns.db.live[recipe.spell]
  local base = recipe.base
  recipe.reagents = live and live.mats and parseReagents(live.mats) or base.reagents
  recipe.count = live and live.count or base.count
  recipe.yellow = live and live.yellow or base.yellow
  recipe.grey = live and live.grey or base.grey
  recipe.yellow = math.min(recipe.yellow, recipe.grey)
  recipe.green = math.floor((recipe.yellow + recipe.grey) / 2)
end

-- Recipes of one profession this character's race can learn, lowest first.
function Recipes.For(skillLine)
  local list = byProfession[skillLine]
  if list then
    return list
  end
  list = {}
  local raceBit = playerRaceBit()
  for _, row in ipairs(ns.RECIPES[skillLine] or {}) do
    local spell, learn, yellow, grey, item, count, mats, source, race, ups, exact, recipeCost, tools = unpack(row)
    if race == 0 or raceBit == 0 or bit.band(race, raceBit) ~= 0 then
      local fromTrainer = ns.db and ns.db.learnAt[spell]
      local recipe = {
        spell = spell,
        skillLine = skillLine,
        learn = fromTrainer or learn,
        learnExact = fromTrainer ~= nil or exact == 1,
        yellow = yellow,
        green = math.floor((yellow + grey) / 2),
        grey = grey,
        item = item ~= 0 and item or nil,
        count = count > 0 and count or 1,
        reagents = parseReagents(mats),
        recipeItem = source ~= 0 and source or nil,
        recipeVendorPrice = recipeCost and recipeCost > 0 and recipeCost or nil,
        skillUps = ups or 1,
        tools = parseTools(tools),
        -- Character level needed to learn it (from a trainer, else the data).
        level = (ns.db and ns.db.levelAt[spell]) or (ns.RECIPE_LEVELS and ns.RECIPE_LEVELS[spell]) or nil,
        cooldown = ns.RECIPE_COOLDOWNS and ns.RECIPE_COOLDOWNS[spell] or nil,
      }
      recipe.base = { reagents = recipe.reagents, count = recipe.count, yellow = yellow, grey = grey }
      applyLive(recipe)
      table.insert(list, recipe)
      bySpell[spell] = recipe
    end
  end
  byProfession[skillLine] = list
  return list
end

function Recipes.Get(spell)
  if not bySpell[spell] then
    for skillLine in pairs(ns.RECIPES) do
      if not byProfession[skillLine] then
        Recipes.For(skillLine)
        if bySpell[spell] then
          break
        end
      end
    end
  end
  return bySpell[spell]
end

-- Items the recipe data uses: reagents (to learn their vendor prices) and
-- recipe items (to remember vendors that sell them). Built on first use.
local reagentItems, recipeItems

local function indexItems()
  reagentItems, recipeItems = {}, {}
  for _, rows in pairs(ns.RECIPES) do
    for _, row in ipairs(rows) do
      for id in row[7]:gmatch("(%d+):") do
        reagentItems[tonumber(id)] = true
      end
      if row[8] ~= 0 then
        recipeItems[row[8]] = true
      end
    end
  end
end

-- Recipes (any profession) that make an item. Built on first use.
local makers
local NONE = {}

function Recipes.MakersOf(item)
  if not makers then
    makers = {}
    for skillLine in pairs(ns.RECIPES) do
      for _, recipe in ipairs(Recipes.For(skillLine)) do
        if recipe.item and #recipe.reagents > 0 then
          makers[recipe.item] = makers[recipe.item] or {}
          table.insert(makers[recipe.item], recipe)
        end
      end
    end
  end
  return makers[item] or NONE
end

-- Whether you have a tool, or a better one that works as it (bags and bank,
-- whatever the "count what I have" setting: you only ever need one).
-- made = { [item] = true } for tools a route has made by then.
function Recipes.HasTool(tool, made)
  for _, item in ipairs(ns.TOOLS[tool] or { tool }) do
    if (made and made[item]) or (ns.GetItemCount(item, true) or 0) > 0 then
      return true
    end
  end
  return false
end

function Recipes.IsReagent(item)
  if not reagentItems then
    indexItems()
  end
  return reagentItems[item]
end

function Recipes.IsRecipeItem(item)
  if not recipeItems then
    indexItems()
  end
  return recipeItems[item]
end

function Recipes.Name(recipe)
  local name = ns.GetSpellName(recipe.spell)
  if name and name ~= "" then
    return name
  end
  return recipe.item and ns.ItemName(recipe.item) or ("Recipe " .. recipe.spell)
end

function Recipes.Icon(recipe)
  if recipe.item then
    return ns.GetItemIcon(recipe.item)
  end
  return ns.GetSpellIcon(recipe.spell)
end

--------------------------------------------------------------------------------
-- Skill-ups
--------------------------------------------------------------------------------

ns.DIFFICULTY_COLORS = {
  orange = CreateColor(1, 0.5, 0.25),
  yellow = CreateColor(1, 1, 0),
  green = CreateColor(0.25, 0.75, 0.25),
  grey = CreateColor(0.5, 0.5, 0.5),
}

function Recipes.Difficulty(recipe, skill)
  if skill < recipe.yellow then
    return "orange"
  elseif skill < recipe.green then
    return "yellow"
  elseif skill < recipe.grey then
    return "green"
  end
  return "grey"
end

-- Seconds you have to wait between crafts (transmutes, Mooncloth, Basic
-- Campfire), or nil when there's no cooldown.
function Recipes.Cooldown(recipe)
  if recipe.cooldown then
    return recipe.cooldown
  end
  if GetSpellBaseCooldown then
    local ok, ms = pcall(GetSpellBaseCooldown, recipe.spell)
    if ok and type(ms) == "number" and ms >= 60000 then
      return ms / 1000
    end
  end
end

-- "1 hour", "4 days", "5 minutes".
function Recipes.FormatDuration(seconds)
  local function unit(count, name)
    count = math.floor(count + 0.5)
    return count .. " " .. name .. (count == 1 and "" or "s")
  end
  if seconds >= 86400 * 1.5 then
    return unit(seconds / 86400, "day")
  elseif seconds >= 3600 then
    return unit(seconds / 3600, "hour")
  end
  return unit(math.max(1, seconds / 60), "minute")
end

-- Whether your character is high enough level to learn this recipe.
function Recipes.LevelOK(recipe)
  return not recipe.level or (UnitLevel("player") or 0) >= recipe.level
end

-- Whether you could have this recipe at this skill: you know it, or your skill
-- (and character level) is high enough to learn it.
function Recipes.Usable(recipe, skill)
  return Recipes.IsKnown(recipe) or (skill >= recipe.learn and Recipes.LevelOK(recipe))
end

-- Chance that one craft gives a skill-up at this skill: certain while orange,
-- then falling evenly to nothing at grey (the classic formula).
function Recipes.Chance(recipe, skill)
  if skill >= recipe.grey or not Recipes.Usable(recipe, skill) then
    return 0
  end
  if skill < recipe.yellow then
    return 1
  end
  return (recipe.grey - skill) / (recipe.grey - recipe.yellow)
end

-- Points a successful craft gives (some recipes give more while orange).
function Recipes.Gain(recipe, skill)
  if skill < recipe.yellow then
    return recipe.skillUps
  end
  return 1
end

--------------------------------------------------------------------------------
-- What you know (read from Blizzard's profession window, kept per character)
--------------------------------------------------------------------------------

function Recipes.IsKnown(recipe)
  local known = ns.char and ns.char.known[recipe.skillLine]
  return known ~= nil and known[recipe.spell] == true
end

function Recipes.HasScanned(skillLine)
  return ns.char ~= nil and ns.char.known[skillLine] ~= nil
end

-- Saves one live value, or clears it when it matches Data.lua again.
-- Returns true when something changed.
local function setLive(recipe, key, value)
  local all = ns.db.live
  local entry = all[recipe.spell]
  local baseValue = recipe.base[key]
  if key == "mats" then
    baseValue = nil  -- compared by the caller
  end
  if value == baseValue then
    value = nil
  end
  if (entry and entry[key]) == value then
    return false
  end
  entry = entry or {}
  entry[key] = value
  all[recipe.spell] = next(entry) and entry or nil
  applyLive(recipe)
  return true
end

local function reagentText(reagents)
  local parts = {}
  for _, reagent in ipairs(reagents) do
    table.insert(parts, reagent.item .. ":" .. reagent.count)
  end
  return table.concat(parts, ",")
end

-- The color the game shows for a recipe you know tells where its thresholds
-- really are: grey means grey is at or below your skill, orange means yellow
-- is above it, and so on. Returns true when a threshold moved.
local DIFFICULTY_OPTIMAL, DIFFICULTY_TRIVIAL = 0, 3
local function readDifficulty(recipe, info, skill)
  local difficulty = info.relativeDifficulty
  if type(difficulty) ~= "number" then
    return false
  end
  local grey, yellow = recipe.grey, recipe.yellow
  if difficulty == DIFFICULTY_TRIVIAL then
    grey = math.min(grey, skill)
  else
    grey = math.max(grey, skill + 1)
  end
  if difficulty == DIFFICULTY_OPTIMAL then
    yellow = math.max(yellow, skill + 1)
  else
    yellow = math.min(yellow, skill)
  end
  local changed = false
  if grey ~= recipe.grey then
    changed = setLive(recipe, "grey", grey) or changed
  end
  if yellow ~= recipe.yellow then
    changed = setLive(recipe, "yellow", math.min(yellow, recipe.grey)) or changed
  end
  return changed
end

-- Materials and amount made, as the game shows them in the profession window.
-- Read once per profession each session. Returns true when anything changed.
local schematicsRead = {}
local function readSchematics(skillLine)
  if schematicsRead[skillLine] or not C_TradeSkillUI.GetRecipeSchematic then
    return false
  end
  schematicsRead[skillLine] = true
  local changed = false
  for _, recipe in ipairs(Recipes.For(skillLine)) do
    local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipe.spell, false)
    if ok and type(schematic) == "table" and type(schematic.reagentSlotSchematics) == "table" then
      local reagents, complete = {}, true
      for _, slot in ipairs(schematic.reagentSlotSchematics) do
        -- Basic materials only (not optional or finishing reagents).
        if slot.reagentType == nil or slot.reagentType == 1 then
          local first = slot.reagents and slot.reagents[1]
          local item, count = first and first.itemID, slot.quantityRequired
          if type(item) == "number" and type(count) == "number" and count > 0 then
            table.insert(reagents, { item = item, count = count })
          else
            complete = false
          end
        end
      end
      if complete and #reagents > 0 then
        local text = reagentText(reagents)
        changed = setLive(recipe, "mats", text ~= reagentText(recipe.base.reagents) and text or nil) or changed
      end
      local made = schematic.quantityMin
      if type(made) == "number" and made > 0 and recipe.item then
        changed = setLive(recipe, "count", made) or changed
      end
    end
  end
  return changed
end

local function scanOpenProfession()
  local skillLine = ns.GetOpenProfession()
  if not skillLine or not C_TradeSkillUI.GetRecipeInfo then
    return
  end
  -- Another player's linked profession isn't yours.
  if C_TradeSkillUI.IsTradeSkillLinked and C_TradeSkillUI.IsTradeSkillLinked() then
    return
  end
  if C_TradeSkillUI.IsNPCCrafting and C_TradeSkillUI.IsNPCCrafting() then
    return
  end
  local _, profession = ns.GetOpenProfession()
  local skill = profession and profession.skillLevel
  local known = {}
  local changed = false
  for _, recipe in ipairs(Recipes.For(skillLine)) do
    local info = C_TradeSkillUI.GetRecipeInfo(recipe.spell)
    if info and info.learned then
      known[recipe.spell] = true
      if skill and readDifficulty(recipe, info, skill) then
        changed = true
      end
    end
  end
  if readSchematics(skillLine) then
    changed = true
  end
  ns.char.known[skillLine] = known
  if changed then
    ns.Fire("PRICES_CHANGED")  -- costs and profit follow the new materials
  end
  ns.Fire("KNOWN_CHANGED", skillLine)
end

local queueScan = ns.Debounce(scanOpenProfession, 0.3)
ns.On("TRADE_SKILL_SHOW", queueScan)
ns.On("TRADE_SKILL_LIST_UPDATE", queueScan)
ns.On("NEW_RECIPE_LEARNED", queueScan)

--------------------------------------------------------------------------------
-- Exact learn levels from trainers (the client data only has estimates for
-- trainer recipes). Kept account-wide: they're the same for every character.
--------------------------------------------------------------------------------

local function scanTrainer(wholeList)
  if not (GetNumTrainerServices and GetTrainerServiceInfo and GetTrainerServiceSkillReq) or not ns.db then
    return
  end
  -- Trainers list some recipes by the item they make ("Tin Bar" for Smelt
  -- Tin), so recipes are matched by the item's link, then by either name.
  local lookups = {}
  local function lookupFor(skillLine)
    if not lookups[skillLine] then
      local byName, byItem = {}, {}
      for _, recipe in ipairs(Recipes.For(skillLine)) do
        byName[Recipes.Name(recipe)] = recipe
        if recipe.item then
          byItem[recipe.item] = byItem[recipe.item] or recipe
          local itemName = ns.ItemName(recipe.item)
          if itemName and not byName[itemName] then
            byName[itemName] = recipe
          end
        end
      end
      lookups[skillLine] = { byName = byName, byItem = byItem }
    end
    return lookups[skillLine]
  end

  local learned = 0
  local taught = {}  -- [skill line] = { [recipe spell] = true }
  for index = 1, GetNumTrainerServices() do
    local serviceName, subText = GetTrainerServiceInfo(index)
    local skillName, skillRank = GetTrainerServiceSkillReq(index)
    local level = GetTrainerServiceLevelReq and GetTrainerServiceLevelReq(index)
    level = type(level) == "number" and level > 1 and level or nil
    -- Profession ranks ("Expert" Tailoring) and the character level they need.
    for _, step in ipairs(ns.RANK_STEPS) do
      if level and (serviceName == step.name or subText == step.name) and ns.db.rankLevels[step.name] ~= level then
        ns.db.rankLevels[step.name] = level
        learned = learned + 1
      end
    end
    local skillLine = serviceName and skillRank and skillName and ns.SkillLineByName(skillName)
    if skillLine then
      local lookup = lookupFor(skillLine)
      local link = GetTrainerServiceItemLink and GetTrainerServiceItemLink(index)
      local itemID = link and tonumber(link:match("item:(%d+)"))
      local recipe = (itemID and lookup.byItem[itemID]) or lookup.byName[serviceName]
      if recipe then
        taught[skillLine] = taught[skillLine] or {}
        taught[skillLine][recipe.spell] = true
      end
      if recipe and ns.db.learnAt[recipe.spell] ~= skillRank then
        ns.db.learnAt[recipe.spell] = skillRank
        recipe.learn, recipe.learnExact = skillRank, true
        learned = learned + 1
      end
      if recipe and ns.db.levelAt[recipe.spell] ~= level then
        ns.db.levelAt[recipe.spell] = level
        recipe.level = level or (ns.RECIPE_LEVELS and ns.RECIPE_LEVELS[recipe.spell]) or nil
        learned = learned + 1
      end
    end
  end
  for skillLine, spells in pairs(taught) do
    ns.Sources.RememberTaught(skillLine, spells, wholeList)
  end
  if learned > 0 then
    ns.Fire("KNOWN_CHANGED")
  end
end

-- The trainer list only holds what its filters show, so the first scan at each
-- trainer turns every filter on (available, unavailable, already known), reads
-- the whole list, and puts your filters back. Later updates scan what's shown.
local TRAINER_FILTERS = { "available", "unavailable", "used" }
local fullScanDone = false

local function scanWholeTrainer()
  if fullScanDone then
    return scanTrainer()
  end
  fullScanDone = true
  if not (GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter) then
    return scanTrainer()
  end
  local saved = {}
  for _, filter in ipairs(TRAINER_FILTERS) do
    local shown = GetTrainerServiceTypeFilter(filter)
    saved[filter] = shown and shown ~= 0
    if not saved[filter] then
      SetTrainerServiceTypeFilter(filter, true, false)
    end
  end
  local ok, problem = pcall(scanTrainer, true)
  for _, filter in ipairs(TRAINER_FILTERS) do
    if not saved[filter] then
      SetTrainerServiceTypeFilter(filter, false, false)
    end
  end
  if not ok then
    error(problem, 0)
  end
end

local queueTrainer = ns.Debounce(function()
  ns.SafeCall("trainer scan", scanWholeTrainer)
end, 0.3)
ns.On("TRAINER_SHOW", function()
  fullScanDone = false
  queueTrainer()
end)
ns.On("TRAINER_UPDATE", queueTrainer)

local skillChanged = ns.Debounce(function() ns.Fire("SKILL_CHANGED") end, 0.3)
ns.On("SKILL_LINES_CHANGED", skillChanged)
ns.On("TRADE_SKILL_LIST_UPDATE", skillChanged)

-- A new character level can open up recipes and ranks.
ns.On("PLAYER_LEVEL_UP", ns.Debounce(function() ns.Fire("KNOWN_CHANGED") end, 0.5))
