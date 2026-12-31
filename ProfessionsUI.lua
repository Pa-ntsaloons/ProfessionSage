local _, ns = ...

local Recipes, Prices, Planner = ns.Recipes, ns.Prices, ns.Planner

--------------------------------------------------------------------------------
-- Waiting for Blizzard's profession window (it loads on demand)
--------------------------------------------------------------------------------

local professionsLoaded = {}

-- Runs fn once Blizzard's Professions UI exists.
-- Needs both Blizzard's frame and our saved settings. Another addon (such as
-- Mastercraft) may load Blizzard's frame before this addon has its settings.
local function ready()
  return ns.db ~= nil and ProfessionsFrame ~= nil and ProfessionsFrame.CraftingPage ~= nil
end

local function runPending()
  if not ready() then
    return
  end
  local pending = professionsLoaded
  professionsLoaded = {}
  for _, entry in ipairs(pending) do
    ns.SafeCall(entry.label, entry.fn)
  end
end

function ns.OnProfessionsLoaded(fn, label)
  table.insert(professionsLoaded, { fn = fn, label = label or "setup" })
  runPending()
end

ns.On("ADDON_LOADED", function(name)
  if name == "Blizzard_Professions" then
    runPending()
  end
end)
ns.Listen("DB_READY", runPending)

--------------------------------------------------------------------------------
-- Recipe tooltip lines
--------------------------------------------------------------------------------

-- The skills where a recipe is orange, yellow, green and grey, and a reminder
-- when there are no auction prices yet.
function ns.AddSkillColors(tooltip, recipe)
  local c = ns.DIFFICULTY_COLORS
  tooltip:AddLine(string.format("%s%d|r  %s%d|r  %s%d|r  %s%d|r",
    c.orange:GenerateHexColorMarkup(), recipe.learn,
    c.yellow:GenerateHexColorMarkup(), recipe.yellow,
    c.green:GenerateHexColorMarkup(), recipe.green,
    c.grey:GenerateHexColorMarkup(), recipe.grey), 1, 1, 1)
  if Prices.NeedsScan() then
    tooltip:AddLine("No full auction scan yet: click Scan prices at the auction house.", 0.6, 0.6, 0.6, true)
  end
end

-- What one craft costs, sells for and earns.
function ns.AddRecipeTooltip(tooltip, recipe)
  ns.TooltipHeading(tooltip, ns.TITLE)

  local cost, missing = Prices.CraftCost(recipe)
  local value, source = nil, nil
  if recipe.item then
    local each
    each, source = Prices.Sell(recipe.item)
    value = each and each * recipe.count
  end

  if value then
    ns.TooltipPair(tooltip, source == "vendor" and "Sells to vendor" or "Sells on AH", ns.Money(value))
  end
  if cost then
    ns.TooltipPair(tooltip, "Materials", ns.Money(cost))
    local fromVendor = Prices.ReagentsFrom(recipe, "vendor")
    if fromVendor then
      tooltip:AddLine("Vendor price for: " .. table.concat(fromVendor, ", "), 0.6, 0.6, 0.6, true)
    end
    local made = Prices.ReagentsFrom(recipe, "craft")
    if made then
      tooltip:AddLine("Cheaper to make yourself: " .. table.concat(made, ", "), 0.4, 0.73, 1, true)
    end
  end
  if value and cost then
    ns.TooltipPair(tooltip, "Profit", ns.Profit(value - cost))
  end
  if missing then
    local names = {}
    for _, item in ipairs(missing) do
      table.insert(names, ns.ItemName(item) or ("item " .. item))
    end
    tooltip:AddLine("No price for: " .. table.concat(names, ", "), 0.6, 0.6, 0.6, true)
  end

  ns.AddSkillColors(tooltip, recipe)
end

--------------------------------------------------------------------------------
-- Profit next to every recipe in the list
--------------------------------------------------------------------------------

local routeCrafts = {}  -- [recipe spell] = crafts, while the route filter is on

local function decorateRow(button, node)
  local data = node and node.GetData and node:GetData()
  local info = data and data.recipeInfo
  local text = button.ProfessionSageProfit
  local recipe = info and Recipes.Get(info.recipeID)
  button.professionSageRecipe = recipe

  -- Route filter: how many to craft, in front of the name.
  local crafts = recipe and routeCrafts[recipe.spell]
  if crafts and button.Label and button.Label:GetText() ~= button.professionSageLabel then
    button.professionSageLabel = string.format("|cffffffff%dx|r %s", crafts, button.Label:GetText() or "")
    button.Label:SetText(button.professionSageLabel)
  end

  local profit = recipe and ns.db.showRowProfit and Prices.Profit(recipe)
  if not profit then
    if text then
      text:Hide()
    end
    return
  end

  if not text then
    text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("RIGHT", button, "RIGHT", -4, 0)
    text:SetJustifyH("RIGHT")
    button.ProfessionSageProfit = text
  end
  text:SetText(ns.Profit(profit.profit))
  text:Show()

  -- Keep the recipe name from running under the profit.
  if button.Label then
    local used = text:GetStringWidth() + 14
    if button.SkillUps and button.SkillUps:IsShown() then
      used = used + button.SkillUps:GetWidth()
    end
    if button.Count and button.Count:IsShown() then
      used = used + button.Count:GetStringWidth()
    end
    local available = math.max(40, button:GetWidth() - used)
    if button.Label:GetStringWidth() > available then
      button.Label:SetWidth(available)
    end
  end
end

local function onRowEnter(button)
  local recipe = button.professionSageRecipe
  if not recipe then
    return
  end
  if GameTooltip:GetOwner() ~= button or not GameTooltip:IsShown() then
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(Recipes.Name(recipe))
  end
  ns.AddRecipeTooltip(GameTooltip, recipe)
  GameTooltip:Show()
end

local function refreshRows()
  local list = ProfessionsFrame and ProfessionsFrame.CraftingPage.RecipeList
  if list and list:IsVisible() then
    list.ScrollBox:ForEachFrame(decorateRow)
  end
  if ns.ClassicUI then
    ns.ClassicUI.RefreshRows()
  end
end
ns.RefreshRows = refreshRows

ns.OnProfessionsLoaded(function()
  local scrollBox = ProfessionsFrame.CraftingPage.RecipeList.ScrollBox
  -- Blizzard sets each row's scripts every time it fills the row, which also
  -- drops our hook, so hook again each time.
  ScrollUtil.AddInitializedFrameCallback(scrollBox, function(_, button, node)
    decorateRow(button, node)
    button:HookScript("OnEnter", onRowEnter)
  end, ns, false)
  scrollBox:ForEachFrame(function(button, node)
    decorateRow(button, node)
    button:HookScript("OnEnter", onRowEnter)
  end)
end)

local queueRefreshRows = ns.Debounce(refreshRows, 0.2)
ns.Listen("PRICES_CHANGED", queueRefreshRows)
ns.Listen("ITEM_INFO", queueRefreshRows)

--------------------------------------------------------------------------------
-- "Leveling route" filter: the recipe list shows only what the leveling guide
-- says to craft, in route order, with how many of each.
--------------------------------------------------------------------------------

local MINING = 186
local blizzardProvider  -- the list Blizzard built, to put back when the filter is off
local applying = false
-- Our list is built once per route and reused, so it can go back up the moment
-- Blizzard rebuilds its own (otherwise the unfiltered list flashes).
local routeProvider, routeKey, routeSkillLine

local function recipeList()
  return ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RecipeList
end

-- Our list for the open profession, or nil to keep Blizzard's.
local function buildRouteProvider()
  local skillLine, info = ns.GetOpenProfession()
  routeSkillLine = skillLine
  if not skillLine or not ns.Panel or not ns.Panel.RouteFor then
    return nil
  end
  if C_TradeSkillUI.IsTradeSkillLinked and C_TradeSkillUI.IsTradeSkillLinked() then
    return nil
  end
  local result, target = ns.Panel.RouteFor(skillLine, info)
  if not result then
    return nil
  end

  local order, crafts = {}, {}
  for _, step in ipairs(result.steps) do
    -- Making a tool for it (a runed rod) is part of the route too.
    if step.kind == "craft" or (step.kind == "tool" and step.how == "make" and step.recipe.skillLine == skillLine) then
      local spell = step.recipe.spell
      if not crafts[spell] then
        crafts[spell] = 0
        table.insert(order, spell)
      end
      crafts[spell] = crafts[spell] + (step.crafts or 1)
    end
  end
  if #order == 0 then
    return nil
  end

  -- Same route as last time: keep the list we have, so it doesn't redraw.
  local parts = { skillLine, target, ns.db.routeMode or "cheap" }
  for _, spell in ipairs(order) do
    local recipeInfo = C_TradeSkillUI.GetRecipeInfo(spell)
    table.insert(parts, string.format("%d:%d:%s", spell, crafts[spell], recipeInfo and tostring(recipeInfo.learned) or "-"))
  end
  local key = table.concat(parts, ",")
  if routeProvider and key == routeKey then
    return routeProvider
  end
  routeKey = key
  wipe(routeCrafts)
  for spell, count in pairs(crafts) do
    routeCrafts[spell] = count
  end

  local styleLabel = ""
  for _, option in ipairs(Planner.MODES) do
    if option.key == (ns.db.routeMode or "cheap") then
      styleLabel = " - " .. option.label
    end
  end
  local provider = CreateTreeDataProvider()
  local category = provider:Insert({ categoryInfo = {
    name = string.format("Route to %d%s", target, styleLabel),
    categoryID = -1,
  } })
  category:Insert({ topPadding = true })
  for _, spell in ipairs(order) do
    local recipeInfo = C_TradeSkillUI.GetRecipeInfo(spell)
    if recipeInfo then
      category:Insert({ recipeInfo = recipeInfo })
    end
  end
  category:Insert({ bottomPadding = true })
  return provider
end

--------------------------------------------------------------------------------
-- Sorting the recipe list by profit: a copy of Blizzard's list (so its search
-- and filters still apply) with the recipes sorted inside each category. The
-- categories keep Blizzard's order; recipes without a known profit go last.
--------------------------------------------------------------------------------

local sortedProvider, sortedFrom, sortedKey

local function categoryKey(info)
  return info.categoryID .. (info.unlearned and "u" or "")
end

-- The children of a list node in their new order: { node, data, rank, profit,
-- children, index }. Only recipes have a profit, so only they move.
local function sortedChildren(node, highFirst)
  local children = {}
  for index, child in ipairs(node:GetNodes()) do
    local data = child:GetData()
    local entry = { node = child, data = data, index = index, group = data.group or 0 }
    if data.categoryInfo then
      entry.rank = 1
      entry.children = sortedChildren(child, highFirst)
    elseif data.recipeInfo then
      entry.rank = 3
      local recipe = Recipes.Get(data.recipeInfo.recipeID)
      local profit = recipe and Prices.Profit(recipe)
      entry.profit = profit and profit.profit
    else
      entry.rank = data.topPadding and 2 or 4
    end
    table.insert(children, entry)
  end
  table.sort(children, function(a, b)
    if a.group ~= b.group then
      return a.group < b.group
    elseif a.rank ~= b.rank then
      return a.rank < b.rank
    elseif a.profit ~= b.profit then
      if not a.profit or not b.profit then
        return a.profit ~= nil
      elseif highFirst then
        return a.profit > b.profit
      end
      return a.profit < b.profit
    end
    return a.index < b.index
  end)
  return children
end

local function buildSortedProvider()
  local source = blizzardProvider
  if not source or not source.GetRootNode then
    return nil
  end
  local children = sortedChildren(source:GetRootNode(), ns.db.profitSort == "high")

  -- Same list in the same order: keep it, so it doesn't redraw.
  local parts = {}
  local function describe(list)
    for _, entry in ipairs(list) do
      local data = entry.data
      table.insert(parts, data.recipeInfo and data.recipeInfo.recipeID or data.categoryInfo and categoryKey(data.categoryInfo) or "-")
      if entry.children then
        describe(entry.children)
      end
    end
  end
  describe(children)
  local key = table.concat(parts, ",")
  if sortedProvider and sortedFrom == source and sortedKey == key then
    return sortedProvider
  end

  -- Prices changed the order: keep the categories you collapsed here.
  local collapsed
  if sortedProvider and sortedFrom == source then
    collapsed = {}
    for _, node in sortedProvider:EnumerateEntireRange() do
      local info = node:GetData().categoryInfo
      if info then
        collapsed[categoryKey(info)] = node:IsCollapsed() and true or false
      end
    end
  end

  local provider = CreateTreeDataProvider()
  local function copy(list, parent)
    for _, entry in ipairs(list) do
      local node = parent:Insert(entry.data)
      if entry.children then
        copy(entry.children, node)
        local closed = entry.node:IsCollapsed()
        if collapsed then
          closed = collapsed[categoryKey(entry.data.categoryInfo)]
        end
        if closed then
          node:SetCollapsed(true)
        end
      end
    end
  end
  copy(children, provider)
  sortedProvider, sortedFrom, sortedKey = provider, source, key
  return provider
end

-- rebuild: plan the route again (it may have changed); otherwise reuse the
-- list we have unless the profession changed.
local function applyRouteFilter(rebuild)
  local list = recipeList()
  if not list or not list.ScrollBox or not ns.db then
    return
  end
  local provider
  if ns.db.routeFilter then
    if rebuild or not routeProvider or routeSkillLine ~= ns.GetOpenProfession() then
      routeProvider = buildRouteProvider()
      if not routeProvider then
        routeKey = nil
      end
    end
    provider = routeProvider
  end
  if not provider then
    wipe(routeCrafts)
    if ns.db.profitSort ~= "" then
      provider = (rebuild or sortedFrom ~= blizzardProvider) and buildSortedProvider() or sortedProvider
    end
    provider = provider or blizzardProvider
  end
  if not provider or provider == list.ScrollBox:GetDataProvider() then
    refreshRows()
    return
  end
  applying = true
  list.ScrollBox:SetDataProvider(provider, ScrollBoxConstants.RetainScrollPosition)
  applying = false
  -- Keep the recipe you had selected.
  local previous = list.GetPreviousRecipeID and list:GetPreviousRecipeID()
  if previous and list.SelectRecipe then
    pcall(list.SelectRecipe, list, { recipeID = previous }, false)
  end
end
local queueRouteRebuild = ns.Debounce(function() applyRouteFilter(true) end, 0.2)

ns.OnProfessionsLoaded(function()
  local list = recipeList()
  -- Blizzard rebuilds the list often (filters, search, skill-ups): remember
  -- its list and swap ours in again while the filter is on.
  hooksecurefunc(list.ScrollBox, "SetDataProvider", function(_, provider)
    if applying then
      return
    end
    blizzardProvider = provider
    if ns.db.routeFilter or ns.db.profitSort ~= "" then
      -- Straight away, so Blizzard's list never shows.
      ns.SafeCall("route filter", applyRouteFilter, false)
    end
  end)
  blizzardProvider = list.ScrollBox:GetDataProvider()

  if Menu and Menu.ModifyMenu then
    Menu.ModifyMenu("MENU_PROFESSIONS_FILTER", function(_, rootDescription)
      local skillLine, info = ns.GetOpenProfession()
      if not skillLine then
        return
      end
      -- No route to show once it's maxed, or when its recipes don't level it.
      local canLevel = (info.skillLevel or 0) < ns.MAX_SKILL and (not ns.GATHERING[skillLine] or skillLine == MINING)
      rootDescription:CreateDivider()
      rootDescription:CreateTitle(ns.TITLE)
      if canLevel then
        local check = rootDescription:CreateCheckbox("Leveling route",
          function() return ns.db.routeFilter end,
          function()
            ns.db.routeFilter = not ns.db.routeFilter
            ns.db.profitSort = ""  -- the route has its own order
            applyRouteFilter(true)
          end)
        if check.SetTooltip then
          check:SetTooltip(function(tooltip)
            GameTooltip_SetTitle(tooltip, "Leveling route")
            GameTooltip_AddNormalLine(tooltip, "Show only the recipes the leveling guide uses to reach your target skill, in the order to craft them, with how many of each. Set the target and route style in the guide.")
          end)
        end
      end
      rootDescription:CreateTitle("Sort by profit")
      for _, option in ipairs({ { "high", "Highest profit first" }, { "low", "Lowest profit first" } }) do
        local value, label = option[1], option[2]
        -- Checkboxes, so clicking the one that's on turns it off again.
        rootDescription:CreateCheckbox(label, function() return ns.db.profitSort == value end, function()
          if ns.db.profitSort == value then
            ns.db.profitSort = ""
          else
            ns.db.profitSort = value
            ns.db.routeFilter = false
          end
          applyRouteFilter(true)
        end)
      end
    end)
  end
  if ns.db.routeFilter or ns.db.profitSort ~= "" then
    queueRouteRebuild()
  end
end, "route filter")

local function onRouteInputsChanged()
  if ns.db and (ns.db.routeFilter or ns.db.profitSort ~= "") then
    queueRouteRebuild()
  end
end
ns.Listen("ROUTE_CHANGED", onRouteInputsChanged)
ns.Listen("SKILL_CHANGED", onRouteInputsChanged)
ns.Listen("KNOWN_CHANGED", onRouteInputsChanged)
ns.Listen("PRICES_CHANGED", onRouteInputsChanged)
ns.Listen("ITEM_INFO", function()  -- vendor prices arrive with the item
  if ns.db and ns.db.profitSort ~= "" then
    queueRouteRebuild()
  end
end)

--------------------------------------------------------------------------------
-- Showing a recipe in the profession window, from a click in the guide.
-- C_TradeSkillUI.OpenRecipe alone isn't enough: Blizzard's window goes back to
-- the recipe it had when the list doesn't show the new one (its category is
-- collapsed, or the search, a filter or our route filter hides it).
--------------------------------------------------------------------------------

local PENDING_SECONDS = 5
local pendingRecipe, pendingUntil  -- waiting for its profession to open

-- Selects a recipe of the profession that's open. False when it isn't open.
local function showInWindow(recipe)
  local page = ProfessionsFrame and ProfessionsFrame:IsShown() and ProfessionsFrame.CraftingPage
  if not page or ns.GetOpenProfession() ~= recipe.skillLine then
    return false
  end
  local info = C_TradeSkillUI.GetRecipeInfo(recipe.spell)
  if not info then
    return false
  end
  -- Back from the professions overview to the recipes.
  if ProfessionsFrame.BookPage and ProfessionsFrame.BookPage:IsShown() then
    EventRegistry:TriggerEvent("Professions.ShowSelectedCraftingPage")
  end

  local list = page.RecipeList
  -- Opens the recipe's category and scrolls to it.
  list.ScrollBox:ScrollToElementDataByPredicate(function(node)
    local data = node:GetData()
    return data.recipeInfo and data.recipeInfo.recipeID == recipe.spell and not data.recipeInfo.favoritesInstance
  end)
  if not list:SelectRecipe({ recipeID = recipe.spell }, false) then
    -- Hidden from the list: forget the list's selection, so the window doesn't
    -- return to it, and show the recipe on its own.
    list:ClearSelectedRecipe()
  end
  local shown = page.SchematicForm:GetRecipeInfo()
  if not shown or shown.recipeID ~= recipe.spell then
    page:SelectRecipe(info, true)
  end
  return true
end

function ns.ShowRecipe(recipe)
  pendingRecipe = nil
  if ns.ClassicUI and ns.ClassicUI.Active() then
    C_TradeSkillUI.OpenRecipe(recipe.spell)
    return
  end
  local ok, shown = ns.SafeCall("show recipe", showInWindow, recipe)
  if not (ok and shown) then
    pendingRecipe, pendingUntil = recipe, GetTime() + PENDING_SECONDS
    C_TradeSkillUI.OpenRecipe(recipe.spell)
  end
end

-- The recipe that makes an item in the open profession, or nil.
function ns.RecipeMaking(item)
  local skillLine = ns.GetOpenProfession()
  for _, recipe in ipairs(ns.Recipes.MakersOf(item)) do
    if recipe.skillLine == skillLine then
      return recipe
    end
  end
end

-- The profession a click asked for has opened: make sure it shows the recipe.
local showPending = ns.Debounce(function()
  local recipe = pendingRecipe
  if not recipe then
    return
  end
  if GetTime() > pendingUntil or showInWindow(recipe) then
    pendingRecipe = nil
  end
end, 0.1)

local function onListUpdate()
  if pendingRecipe then
    showPending()
  end
end
ns.On("TRADE_SKILL_SHOW", onListUpdate)
ns.On("TRADE_SKILL_LIST_UPDATE", onListUpdate)

--------------------------------------------------------------------------------
-- "Plan" amount: how many you want to make, beyond what your bags allow.
-- Blizzard's own amount box stops at what you can craft right now.
--------------------------------------------------------------------------------

local plan = {}
ns.Plan = plan

local function selectedRecipe()
  -- ClassicUI Forever's window, when it replaces Blizzard's.
  if ns.ClassicUI and ns.ClassicUI.Active() then
    local id = ns.ClassicUI.SelectedRecipeID()
    return id and Recipes.Get(id), id and C_TradeSkillUI.GetRecipeInfo(id)
  end
  local form = ProfessionsFrame and ProfessionsFrame.CraftingPage.SchematicForm
  local info = form and form.GetRecipeInfo and form:GetRecipeInfo()
  return info and Recipes.Get(info.recipeID), info
end

ns.SelectedRecipe = selectedRecipe

local function trackerTitle(recipe, crafts)
  return string.format("%s x%d", Recipes.Name(recipe), crafts)
end

-- Materials for `crafts` of a recipe, with what you have: list of
-- { item, count, bags, bank }, plus how many items your bags are short of, how
-- many are short even counting the bank, and how many of those your other
-- characters (Syndicator) could cover.
local function materialsFor(recipe, crafts)
  local list, shortInBags, short, altsCover = {}, 0, 0, 0
  for _, entry in ipairs(Planner.Materials(recipe, crafts)) do
    local bags = ns.GetItemCount(entry.item, false) or 0
    local total = ns.GetItemCount(entry.item, true) or 0
    local alts = ns.AltCounts(entry.item)
    table.insert(list, { item = entry.item, count = entry.count, bags = bags, bank = math.max(0, total - bags) })
    if bags < entry.count then
      shortInBags = shortInBags + 1
    end
    if total < entry.count then
      short = short + 1
      if total + alts >= entry.count then
        altsCover = altsCover + 1
      end
    end
  end
  return list, shortInBags, short, altsCover
end

-- Hovering the status: each material with what's in your bags and bank.
local function materialsTooltip(owner)
  local recipe = selectedRecipe()
  if not recipe or not plan.box then
    return
  end
  local crafts = plan.box:GetValue()
  GameTooltip:SetOwner(owner, "ANCHOR_TOP")
  GameTooltip:SetText(string.format("Materials for %d", crafts))
  for index, entry in ipairs((materialsFor(recipe, crafts))) do
    if index > 1 then
      GameTooltip:AddLine(" ")
    end
    ns.AddMaterialLines(GameTooltip, entry.item, entry.count, entry.bags, entry.bank)
  end
  GameTooltip:Show()
end

function plan:Update(fromUser)
  local recipe = selectedRecipe()
  if not self.holder then
    return
  end
  self.holder:SetShown(recipe ~= nil and #recipe.reagents > 0)
  if not recipe or #recipe.reagents == 0 then
    return
  end

  local classic = ns.ClassicUI and ns.ClassicUI.ShownPanel()
  if classic then
    -- ClassicUI Forever: right of its "To Craft" / "Profit" lines, with the
    -- status under the amount.
    local detail = classic.detail
    if self.holder:GetParent() ~= detail then
      self.holder:SetParent(detail)
    end
    self.holder:SetFrameLevel(detail:GetFrameLevel() + 10)
    self.holder:SetSize(self.classicWidth, 24)
    self.holder:ClearAllPoints()
    self.holder:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -10, -42)
    self.status:ClearAllPoints()
    self.status:SetPoint("TOPRIGHT", self.holder, "BOTTOMRIGHT", -4, 0)
    self.status:SetJustifyH("RIGHT")
  else
    local form = ProfessionsFrame.CraftingPage.SchematicForm
    if self.holder:GetParent() ~= form then
      self.holder:SetParent(form)
      self.holder:SetFrameLevel(form:GetFrameLevel() + 10)
    end
    self.holder:SetSize(300, 24)
    -- Stay clear of Blizzard's quality checkbox when it's showing.
    local quality = form.AllocateBestQualityCheckbox
    self.holder:ClearAllPoints()
    self.holder:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 14, (quality and quality:IsShown()) and 46 or 10)

    -- Keep the status clear of Blizzard's "Track Recipe" checkbox.
    local track = form.TrackRecipeCheckbox
    self.status:ClearAllPoints()
    self.status:SetJustifyH("LEFT")
    self.status:SetPoint("LEFT", self.box, "RIGHT", self.statusGap, 0)
    if track and track:IsShown() then
      self.status:SetPoint("RIGHT", track, "LEFT", -4, 0)
    end
  end

  local crafts = self.box:GetValue()
  local _, shortInBags, short, altsCover = materialsFor(recipe, crafts)
  if short > 0 and altsCover == short then
    self.status:SetText("|cffffd100Some on alts|r")
  elseif short > 0 then
    self.status:SetText(string.format("|cffff6060%d item%s short|r", short, short == 1 and "" or "s"))
  elseif shortInBags > 0 then
    self.status:SetText("|cffffd100Some in bank|r")
  else
    self.status:SetText("|cff40c040All in bags|r")
  end

  local title = trackerTitle(recipe, crafts)
  if fromUser and ns.db.planPopup then
    if short > 0 then
      ns.Tracker:Track(title, (Planner.Materials(recipe, crafts)))
    elseif ns.Tracker:IsTracking() and ns.char.shopping.recipe == recipe.spell then
      ns.Tracker:Clear()
    end
    if ns.char.shopping and short > 0 then
      ns.char.shopping.recipe = recipe.spell
    end
  end
end

local function createPlanControls()
  local form = ProfessionsFrame.CraftingPage.SchematicForm

  local holder = CreateFrame("Frame", nil, form)
  holder:SetSize(300, 24)
  holder:SetFrameLevel(form:GetFrameLevel() + 10)
  plan.holder = holder

  -- Whether being short opens the materials popup.
  local popupCheck = CreateFrame("CheckButton", nil, holder, "UICheckButtonTemplate")
  popupCheck:SetSize(22, 22)
  popupCheck:SetPoint("LEFT", -4, 0)
  popupCheck:SetChecked(ns.db.planPopup)
  popupCheck:SetScript("OnClick", function(self)
    ns.db.planPopup = self:GetChecked() and true or false
    local recipe = selectedRecipe()
    if not ns.db.planPopup and recipe and ns.Tracker:IsTracking() and ns.char.shopping.recipe == recipe.spell then
      ns.Tracker:Clear()
    end
    plan:Update(true)
  end)
  popupCheck:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Materials popup")
    GameTooltip:AddLine("On: if you're short of materials for the amount you plan to make, a list of what you still need pops up at the side of your screen.", 1, 1, 1, true)
    GameTooltip:AddLine("Off: only the status next to the amount shows what you're short of.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  popupCheck:SetScript("OnLeave", GameTooltip_Hide)
  plan.popupCheck = popupCheck

  local label = holder:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  label:SetPoint("LEFT", popupCheck, "RIGHT", 0, 0)
  label:SetText("Plan")

  local ok, box = pcall(CreateFrame, "EditBox", nil, holder, "NumericInputSpinnerTemplate")
  if not ok then
    box = CreateFrame("EditBox", nil, holder, "InputBoxTemplate")
    box:SetNumeric(true)
    box:SetAutoFocus(false)
    box:SetSize(36, 20)
    box.GetValue = function(self) return math.max(1, self:GetNumber()) end
    box:SetScript("OnTextChanged", function(_, userInput)
      if userInput then
        plan:Update(true)
      end
    end)
  else
    box:SetMinMaxValues(1, 999)
    box:SetValue(1)
    box:SetOnValueChangedCallback(function()
      plan:Update(true)
    end)
  end
  box:SetPoint("LEFT", label, "RIGHT", ok and 26 or 10, 0)
  plan.box = box
  -- Just the check, label and amount (with its arrows): ClassicUI Forever's
  -- layout puts the status on the line below.
  plan.classicWidth = math.ceil(18 + label:GetStringWidth() + (ok and 26 or 10) + box:GetWidth() + (ok and 28 or 6))

  local status = holder:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  plan.statusGap = ok and 28 or 10
  status:SetPoint("LEFT", box, "RIGHT", plan.statusGap, 0)
  status:SetJustifyH("LEFT")
  status:SetWordWrap(false)
  plan.status = status

  local statusHover = CreateFrame("Frame", nil, holder)
  statusHover:SetAllPoints(status)
  statusHover:SetScript("OnEnter", materialsTooltip)
  statusHover:SetScript("OnLeave", GameTooltip_Hide)

  local help = CreateFrame("Frame", nil, holder)
  help:SetAllPoints(label)
  help:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Plan")
    GameTooltip:AddLine("Choose how many you want to make, even more than you have materials for. If you're short, a list of what you still need pops up at the side of your screen.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  help:SetScript("OnLeave", GameTooltip_Hide)

  if EventRegistry then
    EventRegistry:RegisterCallback("Professions.RecipeSelected", function()
      plan:Update(false)
    end, plan)
  end
  form:HookScript("OnShow", function() plan:Update(false) end)
  plan:Update(false)
end

ns.OnProfessionsLoaded(createPlanControls)

--------------------------------------------------------------------------------
-- "To Craft" and "Profit" under the reagents. Auctionator draws these, but it
-- leaves them out when it has no price for a Forever-only material, and with
-- several reagents stacked it can end up behind the last one. So: move its
-- lines below the lowest reagent when they're hidden behind one, and when
-- they're missing, show our own from Profession Sage's prices.
--------------------------------------------------------------------------------

local craftInfo = {}

local function lowestReagent(form)
  local reagents = form.Reagents
  if not reagents or not reagents:IsShown() then
    return nil
  end
  local lowest, bottom = reagents, reagents:GetBottom()
  for _, child in ipairs({ reagents:GetChildren() }) do
    local childBottom = child:IsShown() and child:GetBottom()
    if childBottom and (not bottom or childBottom < bottom) then
      lowest, bottom = child, childBottom
    end
  end
  return lowest, bottom
end

local function auctionatorWantsInfo()
  local auctionator = _G.Auctionator
  local config = auctionator and auctionator.Config
  if not (config and config.Get and config.Options) then
    return false
  end
  local ok, show = pcall(config.Get, config.Options.CRAFTING_INFO_SHOW)
  return ok and show and true or false
end

local function infoLine(label, value)
  return "|cffffd100" .. label .. "|r " .. value
end

function craftInfo:Update()
  local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
  if not (form and self.holder) then
    return
  end
  self.holder:Hide()
  if (ns.ClassicUI and ns.ClassicUI.Active()) or not form:IsVisible() then
    return
  end
  local lowest, bottom = lowestReagent(form)
  if not lowest then
    return
  end

  local theirs = _G.AuctionatorCraftingInfoProfessionsFrame
  local theirText = theirs and theirs:IsShown() and theirs.Total and theirs.Total:GetText()
  if theirText and theirText ~= "" then
    -- Theirs is there: only make sure no reagent covers it.
    local top = theirs:GetTop()
    if top and bottom and top > bottom + 1 then
      theirs:ClearAllPoints()
      theirs:SetPoint("LEFT", form.Reagents, "LEFT", 0, -10)
      theirs:SetPoint("TOP", lowest, "BOTTOM", 0, -5)
      theirs:SetFrameLevel(lowest:GetFrameLevel() + 5)
    end
    return
  end
  -- Auctionator is installed with its crafting info turned off: respect that.
  if theirs and not auctionatorWantsInfo() then
    return
  end

  local recipe = selectedRecipe()
  if not recipe or #recipe.reagents == 0 then
    return
  end
  local cost = Prices.CraftCost(recipe)
  local lines = { infoLine("To Craft:", cost and ns.Coins(cost) or "|cff9d9d9d?|r") }
  local profit = Prices.Profit(recipe)
  if profit then
    local amount = profit.profit >= 0 and ns.Coins(profit.profit) or ("|cffff4040-|r" .. ns.Coins(-profit.profit))
    table.insert(lines, infoLine("Profit:", amount .. (profit.source == "vendor" and " |cff9d9d9d(vendor)|r" or "")))
  end
  self.text:SetText(table.concat(lines, "\n"))
  self.holder:ClearAllPoints()
  self.holder:SetPoint("LEFT", form.Reagents, "LEFT", 0, -10)
  self.holder:SetPoint("TOP", lowest, "BOTTOM", 0, -5)
  self.holder:SetSize(220, 16 * #lines)
  self.holder:SetFrameLevel(lowest:GetFrameLevel() + 5)
  self.holder:Show()
end

local queueCraftInfo
local hookedTheirs

-- Auctionator makes its frame when the profession window loads, maybe after
-- us, so hook it the first time we look.
local function hookTheirs()
  local theirs = _G.AuctionatorCraftingInfoProfessionsFrame
  if not theirs or hookedTheirs == theirs then
    return
  end
  hookedTheirs = theirs
  for _, method in ipairs({ "ShowIfRelevant", "UpdateTotal" }) do
    if type(theirs[method]) == "function" then
      hooksecurefunc(theirs, method, queueCraftInfo)
    end
  end
end

queueCraftInfo = function()
  C_Timer.After(0, function()
    ns.SafeCall("craft info", hookTheirs)
    ns.SafeCall("craft info", craftInfo.Update, craftInfo)
  end)
end

ns.OnProfessionsLoaded(function()
  local form = ProfessionsFrame.CraftingPage.SchematicForm
  local holder = CreateFrame("Frame", nil, form)
  holder:Hide()
  local text = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("TOPLEFT")
  text:SetJustifyH("LEFT")
  text:SetSpacing(2)
  craftInfo.holder, craftInfo.text = holder, text

  if form.Init then
    hooksecurefunc(form, "Init", queueCraftInfo)
  end
  form:HookScript("OnShow", queueCraftInfo)
  if EventRegistry then
    EventRegistry:RegisterCallback("Professions.RecipeSelected", queueCraftInfo, craftInfo)
  end
end, "craft info")

ns.Listen("PRICES_CHANGED", queueCraftInfo)

local queuePlanUpdate = ns.Debounce(function() plan:Update(false) end, 0.2)
ns.On("BAG_UPDATE_DELAYED", queuePlanUpdate)
