local _, ns = ...

local Recipes, Prices = ns.Recipes, ns.Prices

--------------------------------------------------------------------------------
-- Rows of the leveling guide: one drawing function per kind of entry.
--
--   craft, learn, train, stuck      crafting route steps (from the Planner)
--   tool                            a tool the recipes below it need (a runed rod)
--   prep                            a material to make for the step below it
--   bracket, zones, gather, note    gathering guide
--   zone                            a zone to gather in (a guide of your own)
--   catch, cook                     fish + cook guide
--   item                            shopping list
--   profit                          a recipe that makes money
--------------------------------------------------------------------------------

local PanelRows = {}
ns.PanelRows = PanelRows

local ICON_LEARN = "Interface\\Icons\\INV_Scroll_03"
local ICON_TRAIN = "Interface\\Icons\\INV_Misc_Book_11"
local ICON_STUCK = "Interface\\Icons\\INV_Misc_QuestionMark"
local ICON_UNKNOWN = 134400
local MINING, HERBALISM = 186, 182

--------------------------------------------------------------------------------
-- Tooltips
--------------------------------------------------------------------------------

local function craftTooltip(row, step)
  local recipe = step.recipe
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetText(Recipes.Name(recipe))
  GameTooltip:AddLine(string.format("Craft about %d time%s to go from %d to %d.",
    step.crafts, step.crafts == 1 and "" or "s", step.from, step.to), 1, 1, 1, true)
  if step.unsure then
    GameTooltip:AddLine("This recipe can't take you all the way: it turns grey first, or you can't learn it yet at this skill or character level. The craft count is a guess.",
      1, 0.38, 0.38, true)
  end
  local cooldown = Recipes.Cooldown(recipe)
  if cooldown then
    GameTooltip:AddLine(string.format("Cooldown: %s between crafts, so about %s of waiting. Nothing else gives a skill-up here.",
      Recipes.FormatDuration(cooldown), Recipes.FormatDuration(cooldown * math.max(0, step.crafts - 1))),
      1, 0.38, 0.38, true)
  end
  GameTooltip:AddLine(" ")
  for _, reagent in ipairs(recipe.reagents) do
    local name, icon = ns.ItemLabel(reagent.item)
    local price, source = Prices.Buy(reagent.item)
    GameTooltip:AddDoubleLine(
      string.format("|T%s:0|t %s x%d", icon or ICON_UNKNOWN, name, reagent.count * step.crafts) .. Prices.BuyTag(source),
      price and ns.Money(price * reagent.count * step.crafts) or "|cff808080no price|r", 1, 1, 1, 1, 1, 1)
  end
  for _, tool in ipairs(recipe.tools or {}) do
    GameTooltip:AddLine("Needs: " .. (ns.ItemLabel(tool)) .. " (not used up)", 0.7, 0.7, 0.7, true)
  end
  GameTooltip:AddLine(" ")
  ns.TooltipPair(GameTooltip, "Materials", ns.Money(step.cost))
  if step.resale > 0 then
    local _, source = Prices.Sell(recipe.item)
    ns.TooltipPair(GameTooltip, source == "vendor" and "Sell back (vendor)" or "Sell back (AH, after cut)",
      ns.Money(step.resale))
  end
  GameTooltip:AddDoubleLine(step.net >= 0 and "Net cost" or "Net profit", ns.Money(math.abs(step.net)), 1, 0.82, 0,
    step.net >= 0 and 1 or 0.25, 1, step.net >= 0 and 1 or 0.25)
  -- Costs are above, for the whole step, so not the usual recipe lines.
  GameTooltip:AddLine(" ")
  ns.AddSkillColors(GameTooltip, recipe)
  GameTooltip:AddLine("Click to show this recipe.", 0.4, 0.8, 1)
  GameTooltip:Show()
end

-- Gathering guide header: the rank steps inside a skill range that you
-- haven't trained past yet.
local function bracketCaps(entry)
  local caps = {}
  for _, step in ipairs(ns.RANK_STEPS) do
    if step.at > entry.from and step.at <= entry.to and (entry.maxRank or 0) <= step.at then
      table.insert(caps, step)
    end
  end
  return caps
end

-- The same everywhere: click shows the recipe, shift-click sets a waypoint to
-- the closest place, right-click lists the places. Either can be nil.
local function setClicks(row, recipe, places)
  if not (recipe or places) then
    return
  end
  row:SetScript("OnClick", function(self, button)
    if places and button == "RightButton" then
      ns.Sources.ChoosePlace(self, places)
    elseif places and IsShiftKeyDown() then
      ns.Sources.GoToClosest(places)
    elseif recipe and button ~= "RightButton" then
      ns.ShowRecipe(recipe)
    end
  end)
end

local function bracketTooltip(owner, entry, caps)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(string.format("Skill %d - %d", entry.from, entry.to))
  GameTooltip:AddLine(string.format("Gather in the zones below until your skill reaches %d.", entry.to), 1, 1, 1, true)
  if entry.current then
    GameTooltip:AddLine(string.format("Your skill: %d (this rank goes up to %d).", entry.skill, entry.maxRank or entry.skill),
      0.25, 0.75, 0.25, true)
  end

  local newItems = {}
  for _, item in ipairs(entry.items or {}) do
    if item.need > entry.from then
      table.insert(newItems, string.format("%s (%d)", ns.ItemName(item.item) or ("item " .. item.item), item.need))
    end
  end
  if #newItems > 0 then
    GameTooltip:AddLine("New in this range: " .. table.concat(newItems, ", "), 0.8, 0.8, 0.8, true)
  end

  for _, cap in ipairs(caps) do
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(string.format("At %d: learn %s", cap.at, cap.name), 1, 0.82, 0)
    ns.Sources.AddRankLines(GameTooltip, entry.skillLine, cap.rank, cap.name, cap.at)
  end

  if #caps == 0 then
    GameTooltip:AddLine(" ")
    local nextBracket = entry.nextBracket
    if entry.to >= ns.MAX_SKILL then
      GameTooltip:AddLine("300 is the highest skill.", 0.8, 0.8, 0.8, true)
    elseif nextBracket then
      local zones = {}
      for index = 1, math.min(3, #nextBracket.zones) do
        table.insert(zones, nextBracket.zones[index].name)
      end
      GameTooltip:AddLine(string.format("Nothing to train here. At %d, move on to %s.", entry.to,
        table.concat(zones, ", ")), 0.8, 0.8, 0.8, true)
    else
      GameTooltip:AddLine("Nothing to train in this range.", 0.8, 0.8, 0.8, true)
    end
  end
  GameTooltip:Show()
end

-- Shows a tooltip built by fill(tooltip) when the row is hovered.
local function onHover(row, fill)
  row:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    fill(GameTooltip)
    GameTooltip:Show()
  end)
end

--------------------------------------------------------------------------------
-- Drawing each kind of row
--------------------------------------------------------------------------------

local draw = {}

function draw.craft(row, entry)
  local recipe = entry.recipe
  local color = ns.DIFFICULTY_COLORS[entry.difficulty] or ns.DIFFICULTY_COLORS.yellow
  row.icon:SetTexture(Recipes.Icon(recipe) or ICON_UNKNOWN)
  -- Share of crafts that give a point on this step (orange is always 100%).
  local rate = (entry.to - entry.from) / math.max(1, entry.crafts)
  local rateText = rate < 0.995 and string.format(" |cffa0a0a0%d%%|r", math.floor(rate * 100 + 0.5)) or ""
  row.left:SetText(string.format("|cffffffff%dx|r ", entry.crafts) .. color:WrapTextInColorCode(Recipes.Name(recipe)) .. rateText
    .. (entry.unsure and " |cffff6060(?)|r" or ""))
  local net = entry.net >= 0 and ns.Money(entry.net) or ("|cff40c040+|r" .. ns.Money(-entry.net))
  row.right:SetText(string.format("|cffa0a0a0%d-%d|r  %s", entry.from, entry.to, net))
  row:SetScript("OnEnter", function(self) craftTooltip(self, entry) end)
  setClicks(row, recipe)
end

function draw.learn(row, entry)
  local recipe = entry.recipe
  local places
  if entry.how == "vendor" then
    places = ns.Sources.VendorPlaces(recipe.recipeItem)
  elseif entry.how == "trainer" then
    places = ns.Sources.TrainerPlaces(recipe)
  end
  row.icon:SetTexture(ICON_LEARN)
  row.left:SetText((entry.showProfession and "|cff66bbffLearn recipe:|r " or "|cff66bbffLearn:|r ") .. Recipes.Name(recipe))
  if entry.how == "trainer" then
    row.right:SetText("|cffa0a0a0Trainer|r")
  elseif entry.how == "unpriced" then
    row.right:SetText("|cffa0a0a0No price|r")
  elseif entry.how == "other" then
    row.right:SetText("|cffa0a0a0" .. (ns.Sources.MissingSpec(recipe) and "Specialization" or "Special") .. "|r")
  else
    local kind = entry.how == "vendor" and "Vendor" or "AH"
    row.right:SetText(string.format("|cffa0a0a0%s|r  %s", kind, ns.Money(entry.cost)))
  end
  onHover(row, function(tooltip)
    if entry.how == "trainer" then
      tooltip:SetText("Learn " .. Recipes.Name(recipe))
      tooltip:AddLine(string.format("Taught by %s trainers from skill %d%s.",
        ns.PROFESSION_NAMES[recipe.skillLine] or "profession", recipe.learn,
        recipe.learnExact and "" or " (about; exact once you've seen it at a trainer)"), 1, 1, 1, true)
      ns.Sources.AddTrainerTooltip(tooltip, recipe)
    elseif entry.how == "other" then
      tooltip:SetText("Learn " .. Recipes.Name(recipe))
      tooltip:AddLine(ns.Sources.OtherSource(recipe), 1, 1, 1, true)
    else
      tooltip:SetItemByID(recipe.recipeItem)
      tooltip:AddLine(" ")
      if entry.how == "unpriced" then
        tooltip:AddLine("No vendor or auction price seen yet.", 0.7, 0.7, 0.7, true)
      elseif entry.how == "vendor" then  -- an auction price is under "Where to get it"
        ns.TooltipPair(tooltip, "Vendor price", ns.Coins(entry.cost))
      end
      ns.Sources.AddTooltip(tooltip, recipe.recipeItem)
    end
    if places then
      ns.Sources.AddPlaceLines(tooltip, places)
    end
    tooltip:AddLine("Click to show this recipe.", 0.4, 0.8, 1)
  end)
  setClicks(row, recipe, places)
end

-- A tool the recipes below need and you don't have: make it or buy it, once.
function draw.tool(row, entry)
  local name, icon = ns.ItemLabel(entry.item)
  local make = entry.how == "make"
  local places = entry.how == "vendor" and ns.Sources.VendorPlaces(entry.item) or nil
  row.icon:SetTexture(icon or ICON_UNKNOWN)
  row.left:SetText(string.format("|cff66bbff%s:|r %s", make and "Make" or "Get", name))
  if make then
    row.right:SetText("|cffa0a0a0Tool|r  " .. ns.Money(entry.cost))
  elseif entry.how == "later" then
    row.right:SetText(string.format("|cffff6060at skill %d|r", entry.recipe.learn))
  elseif entry.how == "unpriced" then
    row.right:SetText("|cffa0a0a0No price|r")
  else
    row.right:SetText(string.format("|cffa0a0a0%s|r  %s", entry.how == "vendor" and "Vendor" or "AH", ns.Money(entry.cost)))
  end
  onHover(row, function(tooltip)
    tooltip:SetItemByID(entry.item)
    tooltip:AddLine(" ")
    tooltip:AddLine(string.format("You need this to craft %s. It isn't used up, so you only need one: keep it.",
      Recipes.Name(entry.usedBy)), 1, 1, 1, true)
    if make then
      tooltip:AddLine(" ")
      for _, reagent in ipairs(entry.recipe.reagents) do
        local reagentName, reagentIcon = ns.ItemLabel(reagent.item)
        local price, source = Prices.Buy(reagent.item)
        tooltip:AddDoubleLine(string.format("|T%s:0|t %s x%d", reagentIcon or ICON_UNKNOWN, reagentName, reagent.count)
          .. Prices.BuyTag(source), price and ns.Money(price * reagent.count) or "|cff808080no price|r", 1, 1, 1, 1, 1, 1)
      end
    elseif entry.how == "later" then
      tooltip:AddLine(string.format("You can make it from skill %d.", entry.recipe.learn), 1, 0.38, 0.38, true)
    elseif entry.how == "unpriced" then
      tooltip:AddLine("No vendor or auction price seen yet.", 0.7, 0.7, 0.7, true)
    end
    if places then
      ns.Sources.AddPlaceLines(tooltip, places)
    end
    if entry.recipe then
      tooltip:AddLine("Click to show this recipe.", 0.4, 0.8, 1)
    end
  end)
  setClicks(row, entry.recipe, places)
end

-- Learning the next rank: from a trainer, or a book or quest for the
-- secondary professions. Shift-click for a waypoint.
function draw.train(row, entry)
  local Sources = ns.Sources
  row.icon:SetTexture(ICON_TRAIN)
  local skillLine = entry.skillLine
  local rankNumber = Sources.RankNumber(entry.rank)
  local special = skillLine and Sources.SpecialRank(skillLine, rankNumber)
  local trainers = skillLine and Sources.RankTrainers(skillLine, rankNumber)
  -- With two professions in one guide, say whose rank it is first ("Cooking Artisan").
  local rank = entry.rank
  if entry.showProfession and ns.PROFESSION_NAMES[skillLine] then
    rank = ns.PROFESSION_NAMES[skillLine] .. " " .. rank
  end
  if special then
    row.left:SetText(special.book and string.format("|cffffd100%s:|r read %s", rank, special.name)
      or string.format("|cffffd100%s:|r quest \"%s\"", rank, special.quest))
  elseif trainers and #trainers == 1 then
    row.left:SetText(string.format("|cffffd100Train %s:|r %s", rank, trainers[1].name))
  else
    row.left:SetText(string.format("|cffffd100Train %s|r", rank))
  end
  -- The character level the rank needs, in red while you're below it.
  local level = ns.RankLevel(entry.rank)
  local tooLow = level and (UnitLevel("player") or 0) < level
  row.right:SetText(string.format("|cffa0a0a0at %d|r", entry.at)
    .. (tooLow and string.format("  |cffff6060level %d|r", level) or ""))
  setClicks(row, nil, skillLine and Sources.RankPlaces(skillLine, rankNumber, entry.rank))
  onHover(row, function(tooltip)
    if skillLine then
      Sources.AddRankTooltip(tooltip, skillLine, rankNumber, entry.rank, entry.at)
    else
      tooltip:SetText("Train " .. entry.rank)
    end
    if tooLow then
      tooltip:AddLine(" ")
      tooltip:AddLine(string.format("Needs character level %d (you're %d). Until then your skill stops at %d.",
        level, UnitLevel("player") or 0, entry.at), 1, 0.38, 0.38, true)
    end
  end)
end

function draw.stuck(row, entry)
  local mining = entry.skillLine == MINING
  row.icon:SetTexture(ICON_STUCK)
  row.icon:SetDesaturated(true)
  row.left:SetText(string.format(mining and "|cff909090Mine ore from skill %d|r" or "|cff909090No priced recipe from skill %d|r",
    entry.at))
  row.right:SetText("")
  onHover(row, function(tooltip)
    tooltip:SetText("Route stops here")
    if mining then
      tooltip:AddLine("Smelting can't take you further at this skill. Mine ore nodes to keep leveling; smelting picks up again at higher skill.", 1, 1, 1, true)
    else
      tooltip:AddLine("None of the recipes that still give skill-ups here have prices for all their materials, or your character level is too low to learn them. Scan the auction house, or turn off \"Only recipes I know\".", 1, 1, 1, true)
    end
  end)
end

function draw.bracket(row, entry)
  row.icon:SetTexture(nil)
  row.left:SetText(string.format("|cffffd100%s|r%s", entry.title or string.format("Skill %d - %d", entry.from, entry.to),
    entry.current and string.format("  |cff40c040(your skill: %d)|r", entry.skill or 0) or ""))
  row.right:SetText("")
  if entry.forCooking then
    onHover(row, function(tooltip)
      tooltip:SetText(entry.title)
      tooltip:AddLine("Your Fishing is past these waters, but your Cooking still needs their fish.", 1, 1, 1, true)
    end)
    return
  end
  local caps = bracketCaps(entry)
  setClicks(row, nil, caps[1] and ns.Sources.RankPlaces(entry.skillLine, caps[1].rank, caps[1].name))
  row:SetScript("OnEnter", function(self)
    bracketTooltip(self, entry, caps)
  end)
end

function draw.zones(row, entry)
  row.icon:SetTexture(nil)
  local names = {}
  for _, zone in ipairs(entry.zones) do
    table.insert(names, zone.nodes > 0 and string.format("%s |cff40c040(%d)|r", zone.name, zone.nodes) or zone.name)
  end
  row.left:SetText("|cffc8c8c8" .. table.concat(names, ", ") .. "|r")
  row.right:SetText("")
  local places = ns.Sources.ZonePlaces(entry.skillLine, entry.zones, entry.items, entry.skill)
  setClicks(row, nil, places)
  onHover(row, function(tooltip)
    tooltip:SetText(string.format("Where to go at %d - %d", entry.from, entry.to))
    for _, zone in ipairs(entry.zones) do
      if zone.nodes > 0 then
        tooltip:AddDoubleLine(zone.name, string.format("%d nodes found", zone.nodes), 1, 1, 1, 0.25, 0.75, 0.25)
      else
        tooltip:AddLine(zone.name, 1, 1, 1)
      end
    end
    tooltip:AddLine(" ")
    if entry.hasCounts then
      tooltip:AddLine("Sorted by the nodes for this bracket you've found there (GatherMate2).", 0.7, 0.7, 0.7, true)
    elseif ns.HasGatherMate() then
      tooltip:AddLine("Zones will sort by the nodes you find as GatherMate2 records them.", 0.7, 0.7, 0.7, true)
    else
      tooltip:AddLine("Install GatherMate2 to sort zones by the nodes you've found.", 0.7, 0.7, 0.7, true)
    end
    tooltip:AddLine(" ")
    ns.Sources.AddPlaceLines(tooltip, places)
  end)
end

-- A guide of your own: gather in a zone up to a skill. Shift-click for a
-- waypoint to a node there (or the middle of the zone).
local ZONE_VERBS = { [182] = "Herbs in", [186] = "Mine in", [393] = "Skin in", [356] = "Fish in" }
function draw.zone(row, entry)
  local profession = ns.PROFESSION_NAMES[entry.skillLine] or ""
  row.icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
  row.left:SetText(string.format("|cff4fd1c5%s|r %s", ZONE_VERBS[entry.skillLine] or "Gather in", entry.zone)
    .. (entry.area and string.format(" |cffa0a0a0(%s)|r", entry.area) or ""))
  row.right:SetText(string.format("|cffa0a0a0%s%d-%d|r", entry.showProfession and (profession .. " ") or "", entry.from, entry.to))
  local places = ns.Sources.ZonePlaces(entry.skillLine, { { name = entry.zone, nodes = 0 } }, entry.items, entry.skill)
  setClicks(row, nil, places)
  onHover(row, function(tooltip)
    tooltip:SetText(entry.zone)
    if entry.area then
      tooltip:AddLine(entry.area, 0.4, 0.8, 1, true)
    end
    tooltip:AddLine(string.format("%s here from %d to %d.", profession, entry.from, entry.to), 1, 1, 1, true)
    if #entry.items > 0 then
      ns.TooltipHeading(tooltip, "What you'll find")
      for _, item in ipairs(entry.items) do
        local name, icon = ns.ItemLabel(item.item)
        local locked = item.need > entry.skill
        local price = Prices.Sell(item.item)
        tooltip:AddDoubleLine(string.format("|T%s:0|t %s", icon or ICON_UNKNOWN, name)
          .. (locked and string.format(" |cffff6060(%d)|r", item.need) or ""),
          price and ns.Money(price) or "", 1, 1, 1, 1, 1, 1)
      end
    end
    local note = ns.GATHERING[entry.skillLine] and ns.GATHERING[entry.skillLine].note
    if note then
      tooltip:AddLine(" ")
      tooltip:AddLine(note, 0.7, 0.7, 0.7, true)
    end
    tooltip:AddLine(" ")
    ns.Sources.AddPlaceLines(tooltip, places)
  end)
end

function draw.gather(row, entry)
  local name, icon = ns.ItemLabel(entry.item)
  row.icon:SetTexture(icon or ICON_UNKNOWN)
  local locked = entry.skill and entry.need > entry.skill
  row.icon:SetDesaturated(locked)
  row.left:SetText(name .. (locked and string.format(" |cff808080(needs %d)|r", entry.need) or ""))
  local price, source = Prices.Sell(entry.item)
  row.right:SetText(price and (ns.Money(price) .. (source == "vendor" and " |cffa0a0a0vendor|r" or "")) or "|cff808080-|r")
  -- Herbs and ores have known places; a stone, skin or fish is wherever the zone row goes.
  local places = ns.NodeKeyword(entry.skillLine, entry.item) and (entry.skillLine == MINING or entry.skillLine == HERBALISM)
    and ns.Sources.ZonePlaces(entry.skillLine, entry.zones, { { item = entry.item, need = entry.need } }, entry.skill)
  setClicks(row, nil, places)
  onHover(row, function(tooltip)
    tooltip:SetItemByID(entry.item)
    tooltip:AddLine(" ")
    ns.TooltipPair(tooltip, "Skill needed", tostring(entry.need))
    local auction = Prices.Auction(entry.item)
    local label = auction and Prices.AuctionLabel(entry.item)
    if label then
      ns.TooltipPair(tooltip, label, ns.Coins(auction))
    end
    local vendor = select(11, ns.GetItemInfo(entry.item))
    if vendor and vendor > 0 then
      ns.TooltipPair(tooltip, "Vendor price", ns.Coins(vendor))
    end
    if places then
      tooltip:AddLine(" ")
      ns.Sources.AddPlaceLines(tooltip, places)
    end
  end)
end

-- Fish + cook: a fish to keep, and what to cook with it under it.
-- "Rockscale Cod" for Raw Rockscale Cod: the row says it's a catch.
local function fishName(item)
  local name, icon = ns.ItemLabel(item)
  return (name:gsub("Raw ", "", 1)), icon
end

function draw.catch(row, entry)
  local name, icon = fishName(entry.item)
  local missing = entry.count - entry.have
  row.icon:SetTexture(icon or ICON_UNKNOWN)
  row.left:SetText(string.format("|cff4fd1c5Catch|r |cffffffff%dx|r %s", missing > 0 and missing or entry.count, name))
  row.right:SetText(missing <= 0 and string.format("|cff40c040%d/%d|r", entry.count, entry.count)
    or (entry.have > 0 and string.format("|cffa0a0a0have %d|r  ", entry.have) or "")
      .. "|cffa0a0a0" .. ns.FishCook.WATER[entry.fish.water] .. "|r")
  onHover(row, function(tooltip)
    tooltip:SetItemByID(entry.item)
    tooltip:AddLine(" ")
    ns.TooltipPair(tooltip, "Fishing skill needed", tostring(entry.fish.need))
    ns.TooltipPair(tooltip, "Where", ns.FishCook.WATER[entry.fish.water])
    if entry.fish.time then
      tooltip:AddLine(entry.fish.time, 1, 1, 1, true)
    end
    tooltip:AddLine("You'll catch other fish along the way, and those raise Fishing too.", 0.7, 0.7, 0.7, true)
  end)
end

function draw.cook(row, entry)
  local recipe = entry.recipe
  local color = ns.DIFFICULTY_COLORS[Recipes.Difficulty(recipe, entry.from)] or ns.DIFFICULTY_COLORS.yellow
  row.icon:SetTexture(Recipes.Icon(recipe) or ICON_UNKNOWN)
  -- Under its catch: "Cook all 20" when the dish is named after the fish.
  local dish = Recipes.Name(recipe)
  local fish = entry.fish and fishName(entry.fish):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  if fish == dish then
    row.left:SetText(string.format("|cff66bbffCook|r all %s", color:WrapTextInColorCode(tostring(entry.crafts))))
  else
    row.left:SetText(string.format("|cff66bbffCook|r |cffffffff%dx|r ", entry.crafts) .. color:WrapTextInColorCode(dish))
  end
  row.right:SetText(string.format("|cffa0a0a0Cooking %d-%d|r", entry.from, entry.to))
  onHover(row, function(tooltip)
    -- The dish itself, with its vendor and auction prices, like the fish above it.
    if recipe.item then
      tooltip:SetItemByID(recipe.item)
      local each, source = Prices.Sell(recipe.item)
      if each then
        local made = recipe.count * entry.crafts
        ns.TooltipPair(tooltip, string.format("Selling all %d (%s)", made, source == "vendor" and "vendor" or "AH, after cut"),
          ns.Money(each * made))
      end
      tooltip:AddLine(" ")
    else
      tooltip:SetText(Recipes.Name(recipe))
    end
    tooltip:AddLine(string.format("Cook about %d time%s to take Cooking from %d to %d.", entry.crafts,
      entry.crafts == 1 and "" or "s", entry.from, entry.to), 1, 1, 1, true)
    tooltip:AddLine(" ")
    for _, reagent in ipairs(recipe.reagents) do
      local name, icon = ns.ItemLabel(reagent.item)
      tooltip:AddLine(string.format("|T%s:0|t %s x%d", icon or ICON_UNKNOWN, name, reagent.count * entry.crafts)
        .. Prices.BuyTag(select(2, Prices.Buy(reagent.item))), 1, 1, 1)
    end
    tooltip:AddLine(" ")
    ns.AddSkillColors(tooltip, recipe)
    tooltip:AddLine("Click to show this recipe.", 0.4, 0.8, 1)
  end)
  setClicks(row, recipe)
end

function draw.note(row, entry)
  row.icon:SetTexture(ICON_STUCK)
  row.icon:SetDesaturated(true)
  row.left:SetText("|cff909090" .. entry.text .. "|r")
  row.right:SetText("")
  onHover(row, function(tooltip)
    tooltip:SetText("Good to know")
    tooltip:AddLine(entry.text, 1, 1, 1, true)
  end)
end

-- Shopping list: a material that's cheaper to make yourself than to buy.
-- Its own materials are in the list below.
function draw.make(row, entry)
  local name, icon = ns.ItemLabel(entry.item)
  row.icon:SetTexture(icon or ICON_UNKNOWN)
  row.left:SetText(string.format("|cff66bbffMake:|r |cffffffff%dx|r %s", entry.count, name))
  row.right:SetText(string.format("|cffa0a0a0%d craft%s|r", entry.crafts, entry.crafts == 1 and "" or "s"))
  onHover(row, function(tooltip)
    tooltip:SetText(string.format("Make %d %s", entry.count, name))
    if entry.usedBy then
      tooltip:AddLine(string.format("For %s, the step below.", Recipes.Name(entry.usedBy)), 1, 1, 1, true)
    end
    tooltip:AddLine("Cheaper to make yourself than to buy. Its materials are in the shopping list.", 1, 1, 1, true)
    tooltip:AddLine(" ")
    tooltip:AddLine(Recipes.Name(entry.recipe), 0.4, 0.73, 1)
    for _, reagent in ipairs(entry.recipe.reagents) do
      local reagentName, reagentIcon = ns.ItemLabel(reagent.item)
      tooltip:AddLine(string.format("|T%s:0|t %s x%d", reagentIcon or ICON_UNKNOWN, reagentName,
        reagent.count * entry.crafts), 1, 1, 1)
    end
    local made = Prices.Buy(entry.item)
    local purchase, where = Prices.Purchase(entry.item)
    tooltip:AddLine(" ")
    if made then
      ns.TooltipPair(tooltip, "Make it yourself (each)", ns.Coins(made))
    end
    if purchase then
      tooltip:AddDoubleLine(where == "vendor" and "Vendor price" or "Auction price", ns.Coins(purchase),
        0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
    end
    tooltip:AddLine("Click to show this recipe.", 0.4, 0.8, 1)
  end)
  setClicks(row, entry.recipe)
end

-- Route: the same, right above the step that uses it. Grey text, so the
-- recipes that level you stand out.
function draw.prep(row, entry)
  draw.make(row, entry)
  row.left:SetText(string.format("|cff66bbffMake|r |cffffffff%dx|r |cffc0c0c0%s|r", entry.count, (ns.ItemLabel(entry.item))))
  if entry.crafts == entry.count then
    row.right:SetText("")
  end
end

function draw.item(row, entry)
  local name, icon = ns.ItemLabel(entry.item)
  local have = ns.HaveCount(entry.item)
  local missing = math.max(0, entry.count - have)
  row.icon:SetTexture(icon or ICON_UNKNOWN)
  -- Still needed and your other characters have some (Syndicator).
  local alts = missing > 0 and ns.AltCounts(entry.item) or 0
  local price, source = Prices.Buy(entry.item)
  local maker = ns.RecipeMaking(entry.item)
  local places = source == "vendor" and ns.Sources.VendorPlaces(entry.item) or nil
  -- How many to get goes in front, like the route's crafts: "80x Mageweave Cloth".
  row.left:SetText(string.format("|cffffffff%dx|r ", missing > 0 and missing or entry.count) .. name .. Prices.BuyTag(source)
    .. (alts > 0 and string.format(" |cff8fb8ff(alts %d)|r", alts) or ""))
  if missing == 0 then
    row.right:SetText(string.format("|cff40c040%d/%d|r", entry.count, entry.count))
  else
    row.right:SetText((have > 0 and string.format("|cffa0a0a0have %d|r  ", have) or "")
      .. (price and ns.Money(price * missing) or "|cff808080?|r"))
  end
  onHover(row, function(tooltip)
    tooltip:SetItemByID(entry.item)
    Prices.AddBuyLine(tooltip, entry.item)
    ns.AddAltLines(tooltip, entry.item)
    if places then
      ns.Sources.AddPlaceLines(tooltip, places)
    end
    if maker then
      tooltip:AddLine("Click to show its recipe.", 0.4, 0.8, 1)
    end
  end)
  setClicks(row, maker, places)
end

-- Profit list: a recipe that sells for more than it costs. Ones you don't know
-- say where to get them; click shows the recipe, shift-click sets a waypoint to
-- the trainer or vendor, right-click lists them.
local SOURCE_LABELS = { trainer = "Trainer", vendor = "Vendor", auction = "AH" }

local function recipePlaces(recipe, how)
  if how == "trainer" then
    return ns.Sources.TrainerPlaces(recipe)
  elseif recipe.recipeItem and ns.Sources.IsVendorSold(recipe.recipeItem) then
    return ns.Sources.VendorPlaces(recipe.recipeItem)
  end
end

local function sourceLabel(entry)
  local recipe = entry.recipe
  if SOURCE_LABELS[entry.how] then
    return SOURCE_LABELS[entry.how]
  end
  return recipe.recipeItem and ns.Sources.Kind(recipe.recipeItem) or "Special"
end

function draw.profit(row, entry)
  local recipe = entry.recipe
  local name, icon = ns.ItemLabel(recipe.item)
  row.icon:SetTexture(icon or Recipes.Icon(recipe) or ICON_UNKNOWN)
  row.icon:SetDesaturated(not entry.canNow)
  local tag = ""
  if not entry.known then
    tag = entry.canNow and " |cff66bbff(learn)|r" or string.format(" |cffff6060(%d)|r", recipe.learn)
  end
  row.left:SetText((name or Recipes.Name(recipe)) .. (recipe.count > 1 and string.format(" |cffa0a0a0x%d|r", recipe.count) or "")
    .. tag)
  row.right:SetText((entry.known and "" or "|cffa0a0a0" .. sourceLabel(entry) .. "|r  ")
    .. "|cff40c040+|r" .. ns.Money(entry.profit.profit))
  local places = not entry.known and recipePlaces(recipe, entry.how) or nil
  setClicks(row, recipe, places)
  onHover(row, function(tooltip)
    tooltip:SetText(Recipes.Name(recipe))
    ns.AddRecipeTooltip(tooltip, recipe)
    local cooldown = Recipes.Cooldown(recipe)
    if cooldown then
      tooltip:AddLine(string.format("Cooldown: %s between crafts.", Recipes.FormatDuration(cooldown)), 1, 0.38, 0.38, true)
    end
    for _, tool in ipairs(recipe.tools or {}) do
      tooltip:AddLine("Needs: " .. (ns.ItemLabel(tool)) .. " (not used up)", 0.7, 0.7, 0.7, true)
    end
    tooltip:AddLine(" ")
    if entry.known then
      tooltip:AddLine("You know this recipe.", 0.25, 0.75, 0.25)
    else
      if not entry.canNow then
        local level = recipe.level and (UnitLevel("player") or 0) < recipe.level
        tooltip:AddLine(level and string.format("Needs character level %d.", recipe.level)
          or string.format("Needs %s %d (you have %d).", ns.PROFESSION_NAMES[recipe.skillLine] or "skill",
            recipe.learn, entry.skill), 1, 0.38, 0.38, true)
      end
      if entry.how == "trainer" then
        tooltip:AddLine(string.format("Taught by %s trainers from skill %d.",
          ns.PROFESSION_NAMES[recipe.skillLine] or "profession", recipe.learn), 1, 1, 1, true)
        ns.Sources.AddTrainerTooltip(tooltip, recipe)
      elseif recipe.recipeItem then
        -- The recipe to get, what it costs, then where it drops or who sells it.
        local item = recipe.recipeItem
        ns.TooltipHeading(tooltip, "Recipe")
        tooltip:AddLine(string.format("|T%s:0|t %s", select(2, ns.ItemLabel(item)) or ICON_UNKNOWN, (ns.ItemLabel(item))))
        -- A vendor's price when one sells it, the auction price when it's listed.
        local vendor = recipe.recipeVendorPrice and ns.Sources.IsVendorSold(item) and recipe.recipeVendorPrice
        local auction = Prices.Auction(item)
        if vendor then
          ns.TooltipPair(tooltip, "Vendor price", ns.Coins(vendor))
        end
        if auction then
          ns.TooltipPair(tooltip, "Auction price", ns.Coins(auction))
        end
        if not vendor and not auction then
          tooltip:AddLine("No vendor sells it, and it hasn't been seen on the auction house.", 0.6, 0.6, 0.6, true)
        end
        if entry.learnCost and entry.learnCost > 0 then
          local crafts = math.ceil(entry.learnCost / entry.profit.profit)
          tooltip:AddLine(string.format("Pays for itself after %d craft%s.", crafts, crafts == 1 and "" or "s"),
            0.25, 0.75, 0.25, true)
        end
        ns.Sources.AddTooltip(tooltip, item, true, "Where to find it")
      else
        tooltip:AddLine(ns.Sources.OtherSource(recipe), 1, 1, 1, true)
      end
    end
    if places then
      ns.Sources.AddPlaceLines(tooltip, places)
    end
    tooltip:AddLine("Click to show this recipe.", 0.4, 0.8, 1)
  end)
end

--------------------------------------------------------------------------------
-- Layout: rank training is a section header (no indent, gold band, a line
-- above), learning a recipe sits one step in (blue band), crafting further in.
-- The gathering guide follows the same pattern: zones in, items further in.
--------------------------------------------------------------------------------

local ROW_STYLES = {
  train = { indent = 0, band = { 1, 0.82, 0, 0.13 }, rule = { 1, 0.82, 0, 0.45 } },
  learn = { indent = 10, band = { 0.4, 0.73, 1, 0.07 } },
  tool = { indent = 10, band = { 0.4, 0.73, 1, 0.07 } },
  make = { indent = 0, band = { 0.4, 0.73, 1, 0.07 } },
  craft = { indent = 22 },
  prep = { indent = 40 },
  catch = { indent = 22 },
  cook = { indent = 40 },
  zones = { indent = 10 },
  zone = { indent = 10 },
  gather = { indent = 22 },
}
local PLAIN_ROW = { indent = 0 }

local function showColor(texture, color)
  if color then
    texture:SetColorTexture(unpack(color))
    texture:Show()
  else
    texture:Hide()
  end
end

local function styleRow(row, kind)
  local style = ROW_STYLES[kind] or PLAIN_ROW
  row.icon:ClearAllPoints()
  row.icon:SetPoint("LEFT", 4 + style.indent, 0)
  showColor(row.band, style.band)
  showColor(row.rule, style.rule)
end

local function buildRow(row)
  row.band = row:CreateTexture(nil, "BACKGROUND")
  row.band:SetAllPoints()
  row.rule = row:CreateTexture(nil, "BORDER")
  row.rule:SetPoint("TOPLEFT")
  row.rule:SetPoint("TOPRIGHT")
  row.rule:SetHeight(1)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(18, 18)
  row.icon:SetPoint("LEFT", 4, 0)
  row.right = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  row.right:SetPoint("RIGHT", -6, 0)
  row.right:SetJustifyH("RIGHT")
  row.left = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  row.left:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
  row.left:SetJustifyH("LEFT")
  row.left:SetWordWrap(false)
  local highlight = row:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetAllPoints()
  highlight:SetColorTexture(1, 1, 1, 0.08)
  -- On press: the list can be redrawn (new prices, bags) before the button is
  -- released, which would lose the click.
  row:RegisterForClicks("LeftButtonDown", "RightButtonUp")
  row:SetScript("OnLeave", GameTooltip_Hide)
end

-- The scroll list's initializer: rows are reused, so everything is reset.
function PanelRows.Setup(row, entry)
  if not row.icon then
    buildRow(row)
  end
  row.icon:SetDesaturated(false)
  row:SetScript("OnClick", nil)
  row:SetScript("OnEnter", nil)
  styleRow(row, entry.kind)
  local drawRow = draw[entry.kind]
  if drawRow then
    drawRow(row, entry)
  end
end
