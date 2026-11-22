local _, ns = ...

local Recipes, Prices = ns.Recipes, ns.Prices

--------------------------------------------------------------------------------
-- ClassicUI Forever: it hides Blizzard's crafting page (parked off screen,
-- invisible) and draws its own 1.x trade skill window inside ProfessionsFrame.
-- Through its public API (ClassicUIForeverAPI) we find that window, put the
-- guide beside it, and add profit and our tooltip to its recipe rows.
--------------------------------------------------------------------------------

local Classic = {}
ns.ClassicUI = Classic

local function api()
  local classic = _G.ClassicUIForeverAPI
  return type(classic) == "table" and classic or nil
end

-- True while ClassicUI Forever's trade skill window replaces Blizzard's.
function Classic.Active()
  local classic = api()
  if not (classic and classic.IsOn) then
    return false
  end
  local ok, on = pcall(classic.IsOn, "tradeSkill")
  return ok and on and true or false
end

-- ClassicUI Forever's trade skill window, or nil.
function Classic.TradePanel()
  local classic = api()
  if not (classic and classic.GetFrame) or not Classic.Active() then
    return nil
  end
  local ok, frame = pcall(classic.GetFrame, "tradeSkill")
  return ok and frame or nil
end

-- The window the guide sits beside: ClassicUI Forever's when it's showing,
-- otherwise Blizzard's.
function ns.ProfessionHost()
  local panel = Classic.TradePanel()
  if panel and panel:IsShown() then
    return panel, true
  end
  return ProfessionsFrame, false
end

-- Its window, when it's showing a recipe, or nil.
function Classic.ShownPanel()
  local panel = Classic.TradePanel()
  if panel and panel:IsVisible() and panel.detail and panel.detail:IsShown() then
    return panel
  end
end

--------------------------------------------------------------------------------
-- The recipe ClassicUI Forever's window shows. It keeps that to itself, so
-- go by the name in its detail pane (and the row you last clicked).
--------------------------------------------------------------------------------

local lastClicked
local idByName = {}

local function recipeName(id)
  local info = C_TradeSkillUI.GetRecipeInfo(id)
  return info and info.name
end

local function findByName(name, ids)
  for _, id in ipairs(ids or {}) do
    if recipeName(id) == name then
      return id
    end
  end
end

function Classic.SelectedRecipeID()
  local panel = Classic.ShownPanel()
  local name = panel and panel.detail.name and panel.detail.name:GetText()
  if not name or name == "" then
    return nil
  end
  if lastClicked and recipeName(lastClicked) == name then
    return lastClicked
  end
  local cached = idByName[name]
  if cached and recipeName(cached) == name then
    return cached
  end
  local trade = C_TradeSkillUI
  local id = findByName(name, trade.GetFilteredRecipeIDs and trade.GetFilteredRecipeIDs())
    or findByName(name, trade.GetAllRecipeIDs and trade.GetAllRecipeIDs())
  idByName[name] = id
  return id
end

ns.On("TRADE_SKILL_SHOW", function() wipe(idByName) end)

--------------------------------------------------------------------------------
-- Profit and our tooltip on ClassicUI Forever's recipe rows
--------------------------------------------------------------------------------

local hookedRows = {}

local function decorate(row)
  local line = row.line
  local info = line and not line.header and line.info
  local recipe = info and info.recipeID and Recipes.Get(info.recipeID)
  row.professionSageRecipe = recipe

  local profit = recipe and ns.db and ns.db.showRowProfit and Prices.Profit(recipe)
  local text = row.ProfessionSageProfit
  if not profit then
    if text and text:IsShown() then
      text:Hide()
      row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    end
    return
  end

  if not text then
    text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    text:SetJustifyH("RIGHT")
    row.ProfessionSageProfit = text
  end
  text:SetText(ns.Profit(profit.profit))
  text:Show()
  -- Keep the recipe name from running under the profit.
  row.text:SetPoint("RIGHT", text, "LEFT", -4, 0)
end

local function onRowEnter(row)
  local recipe = row.professionSageRecipe
  if not recipe then
    return
  end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetText(Recipes.Name(recipe))
  ns.AddRecipeTooltip(GameTooltip, recipe)
  GameTooltip:Show()
end

local function onRowLeave(row)
  if GameTooltip:IsOwned(row) then
    GameTooltip:Hide()
  end
end

local function hookRows(panel)
  for _, row in ipairs(panel.rows or {}) do
    if not hookedRows[row] and row.text then
      hookedRows[row] = true
      -- ClassicUI Forever sets the row's text each time it draws the row.
      hooksecurefunc(row.text, "SetText", function()
        ns.SafeCall("ClassicUI row", decorate, row)
      end)
      row:HookScript("OnEnter", onRowEnter)
      row:HookScript("OnLeave", onRowLeave)
      row:HookScript("OnClick", function(self)
        local info = self.line and not self.line.header and self.line.info
        if info and info.recipeID then
          lastClicked = info.recipeID
        end
      end)
      decorate(row)
    end
  end
end

-- The Plan box (ProfessionsUI.lua) follows the recipe in the detail pane.
local hookedDetail
local function hookDetail(panel)
  local name = panel.detail and panel.detail.name
  if not name or hookedDetail == name then
    return
  end
  hookedDetail = name
  hooksecurefunc(name, "SetText", function()
    if ns.Plan and ns.Plan.Update then
      ns.SafeCall("ClassicUI plan", ns.Plan.Update, ns.Plan, false)
    end
  end)
end

function Classic.RefreshRows()
  local panel = Classic.TradePanel()
  if not (panel and panel:IsVisible()) then
    return
  end
  for _, row in ipairs(panel.rows or {}) do
    if hookedRows[row] and row:IsShown() then
      decorate(row)
    end
  end
end

--------------------------------------------------------------------------------
-- Setup: ClassicUI Forever builds its window the first time a profession opens.
--------------------------------------------------------------------------------

local hookedPanel

local function syncGuide(panel)
  if ns.AnchorGuideButton then
    ns.AnchorGuideButton()
  end
  if not ns.Panel then
    return
  end
  if panel:IsShown() then
    if ns.db.panelShown then
      ns.Panel:Show()
    end
    ns.Panel:Place()
  else
    ns.Panel:Hide()
  end
end

local function setup()
  local panel = Classic.TradePanel()
  if not panel then
    return
  end
  hookRows(panel)
  hookDetail(panel)
  if hookedPanel ~= panel then
    hookedPanel = panel
    panel:HookScript("OnShow", function(self)
      hookRows(self)  -- the two-page layout can add rows
      syncGuide(self)
    end)
    panel:HookScript("OnHide", syncGuide)
    if panel:IsShown() then
      syncGuide(panel)
    end
  end
end

local function setupSoon()
  ns.SafeCall("ClassicUI", setup)
  C_Timer.After(0, function() ns.SafeCall("ClassicUI", setup) end)
end

ns.OnProfessionsLoaded(function()
  if not api() then
    return
  end
  ProfessionsFrame:HookScript("OnShow", setupSoon)
  setupSoon()
end, "ClassicUI")

ns.On("TRADE_SKILL_SHOW", function()
  if api() then
    setupSoon()
  end
end)

local queueRefresh = ns.Debounce(Classic.RefreshRows, 0.2)
ns.Listen("PRICES_CHANGED", queueRefresh)
ns.Listen("ITEM_INFO", queueRefresh)
