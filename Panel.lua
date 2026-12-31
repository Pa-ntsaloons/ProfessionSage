local _, ns = ...

local Prices, Planner = ns.Prices, ns.Planner

--------------------------------------------------------------------------------
-- Leveling guide: a panel beside Blizzard's profession window, opened from the
-- guide button (GuideButton.lua). Rows are drawn by PanelRows.lua.
--------------------------------------------------------------------------------

local Panel = {}
ns.Panel = Panel

local PANEL_WIDTH = 350
local ROW_HEIGHT = 24
local TAB_GAP = 40  -- room for the profession side tabs between the frames
local ICON_TAB = "Interface\\Icons\\INV_Misc_Book_09"
local MINING = 186

local frame, scrollBox, routeButton, shoppingButton, profitButton, profitKnownCheck, profitNowCheck
local header, skillText, targetSlider, onlyKnownCheck, useBagsCheck, replanButton, guidesButton
local totalText, totalSub, sourceText, trackButton, auctionatorButton
local targetLabel, targetBox, modeButton, routeModeControl
local panelBg, listInset
local setListArt  -- defined with the backgrounds below
local createViewControl, setViews  -- defined with the view choice below
local gatherView = {}  -- [skill line] = "craft" when Mining shows its smelting route
local mode = "route"
local current  -- { skillLine, skill, maxRank, target, result, gathering }

local function chosenTarget(skillLine, skill, maxRank)
  local saved = ns.char.targets[skillLine]
  if saved and saved > skill then
    return math.min(saved, ns.MAX_SKILL)
  end
  if maxRank and maxRank > skill then
    return maxRank
  end
  return math.min(ns.MAX_SKILL, skill + 25)
end

-- The route the guide would show for this profession, with its target, or nil
-- when there's nothing to plan. info is C_TradeSkillUI.GetBaseProfessionInfo().
-- A guide you follow replaces the planned route, unless ownRoute is set.
function Panel.RouteFor(skillLine, info, ownRoute)
  local skill = info.skillLevel or 0
  local maxRank = info.maxSkillLevel or skill
  -- Herbalism, Fishing and Skinning recipes don't level them: no route.
  if skill >= ns.MAX_SKILL or not ns.RECIPES[skillLine] or (ns.GATHERING[skillLine] and skillLine ~= MINING) then
    return nil
  end
  local guide = not ownRoute and ns.Guides.Active(skillLine)
  if guide then
    return ns.Guides.Follow(guide, skill, maxRank, skillLine)
  end
  local target = chosenTarget(skillLine, skill, maxRank)
  return Planner.Route({
    skillLine = skillLine,
    from = skill,
    to = target,
    maxRank = maxRank,
    onlyKnown = ns.db.onlyKnown,
    mode = ns.db.routeMode or "cheap",
  }), target
end

--------------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------------

local function missingShopping(result)
  local list = {}
  for _, entry in ipairs(result.shopping) do
    local missing = entry.count - ns.HaveCount(entry.item)
    if missing > 0 then
      table.insert(list, { item = entry.item, count = missing })
    end
  end
  return list
end

-- The button of the list you're looking at stays pressed in, with white text.
local function setPressed(button, pressed)
  local texture = "Interface\\Buttons\\UI-Panel-Button-" .. (pressed and "Down" or "Up")
  for _, part in ipairs({ "Left", "Middle", "Right" }) do
    if button[part] then
      button[part]:SetTexture(texture)
    end
  end
  button:SetNormalFontObject(pressed and "GameFontHighlight" or "GameFontNormal")
  -- Only when it changes: setting the state during a click cancels the click.
  if button.pressedIn ~= pressed then
    button.pressedIn = pressed
    button:SetButtonState(pressed and "PUSHED" or "NORMAL", pressed)
  end
end

local function updateTabs()
  setPressed(routeButton, mode == "route")
  setPressed(shoppingButton, mode == "shopping")
  setPressed(profitButton, mode == "profit" or (current ~= nil and current.maxed == true))
end

function Panel:Refresh()
  ns.SafeCall("guide", self.RefreshNow, self)
end

local function setTotals(main, sub)
  totalText:SetText(main)
  totalSub:SetText(sub)
end

local function setCraftingControlsShown(shown)
  for _, control in ipairs({ targetLabel, targetSlider, targetBox, onlyKnownCheck, useBagsCheck, replanButton,
                             routeButton, shoppingButton, trackButton, auctionatorButton, routeModeControl,
                             guidesButton, profitButton }) do
    control:SetShown(shown)
  end
  profitKnownCheck:Hide()
  profitNowCheck:Hide()
end

-- Shows the target controls set to this profession's target, and returns it.
-- The slider is only reset when the profession, skill or guide kind changed.
local function syncTarget(skillLine, skill, maxRank, gathering)
  for _, control in ipairs({ targetLabel, targetSlider, targetBox }) do
    control:Show()
  end
  local target = chosenTarget(skillLine, skill, maxRank)
  if not current or current.skillLine ~= skillLine or current.skill ~= skill
    or (current.gathering and true or false) ~= gathering then
    targetSlider.updating = true
    targetSlider:Init(target, math.min(skill + 1, ns.MAX_SKILL - 1), ns.MAX_SKILL,
      math.max(1, ns.MAX_SKILL - skill - 1), targetSlider.formatters)
    targetSlider.updating = false
  end
  if not targetBox:HasFocus() then
    targetBox:SetText(tostring(target))
  end
  return target
end

-- The gathering guide as a route to your target: each skill range with where
-- to go and what to gather, and a "Train" step wherever a rank cap is in the
-- way (Apprentice stops at 75, Journeyman at 150, Expert at 225).
local function gatheringEntries(skillLine, skill, maxRank, target)
  local brackets, guide, hasCounts = ns.GatheringGuide(skillLine, skill)
  local caps = {}
  for _, step in ipairs(ns.RANK_STEPS) do
    if step.at >= skill and step.at < target and maxRank <= step.at then
      table.insert(caps, step)
    end
  end
  local entries = {}
  local nextCap = 1
  local function trainUpTo(at)
    while caps[nextCap] and caps[nextCap].at <= at do
      table.insert(entries, { kind = "train", rank = caps[nextCap].name, at = caps[nextCap].at, skillLine = skillLine })
      nextCap = nextCap + 1
    end
  end

  for index, bracket in ipairs(brackets) do
    if bracket.from >= target then
      break
    end
    local to = math.min(bracket.to, target)
    trainUpTo(math.max(bracket.from, skill))  -- a rank you need before this range starts
    table.insert(entries, { kind = "bracket", from = bracket.from, to = to, current = bracket.current,
                            skill = skill, maxRank = maxRank, skillLine = skillLine, items = bracket.items,
                            nextBracket = brackets[index + 1] })
    table.insert(entries, { kind = "zones", from = bracket.from, to = to, zones = bracket.zones,
                            hasCounts = hasCounts, skillLine = skillLine, items = bracket.items, skill = skill })
    for _, item in ipairs(bracket.items) do
      if item.need < target then
        table.insert(entries, { kind = "gather", item = item.item, need = item.need, skill = skill,
                                skillLine = skillLine, zones = bracket.zones })
      end
    end
    trainUpTo(to)  -- ranks you reach inside this range
  end
  trainUpTo(target)
  for _, note in ipairs(guide.rankNotes or {}) do
    if maxRank < note.cap then
      table.insert(entries, { kind = "note", text = note.text })
    end
  end
  if guide.note then
    table.insert(entries, { kind = "note", text = guide.note })
  end
  return entries, guide
end

function Panel:ShowGatheringGuide(skillLine, skill, maxRank, target)
  local entries, guide = gatheringEntries(skillLine, skill, maxRank, target)
  scrollBox:SetDataProvider(CreateDataProvider(entries))
  setTotals(string.format("|cffffd100%s|r from %d to %d: where to go and what to gather", guide.noun, skill, target),
    "Prices: the better of AH (after cut) and vendor")
  sourceText:SetText("Zones shown for your faction. Hover a zone line for the full list.")
end

-- Whether the guide shows the gathering guide for this profession (not the
-- smelting route, Fishing + Cooking or a guide of your own).
function Panel.ShowsGathering(skillLine)
  return ns.GATHERING[skillLine] ~= nil and not ns.Guides.Active(skillLine)
    and (skillLine ~= MINING or gatherView[skillLine] ~= "craft")
    and not ((skillLine == ns.FishCook.FISHING or skillLine == ns.FishCook.COOKING) and ns.char.fishCook)
end

-- Fishing and Cooking together (FishCook.lua).
function Panel:ShowFishCook(target)
  local entries, summary = ns.FishCook.Entries(target)
  scrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
  setTotals(string.format("|cffffd100Fishing|r %d and |cffffd100Cooking|r %d to %d", summary.fishing, summary.cooking, target),
    summary.fish > 0 and string.format("About %d fish to catch and cook", summary.fish) or "Nothing left to cook for this target")
  sourceText:SetText("Zones shown for your faction. Hover a zone line for the full list.")
end

-- Plans all route styles so they can be compared; returns the chosen one (the
-- route you're following, kept from earlier when it still fits) and all of
-- them by key.
local function planRoutes(skillLine, skill, maxRank, target)
  local chosen = ns.db.routeMode or "cheap"
  local result
  local compare = {}
  for _, option in ipairs(Planner.MODES) do
    local plan = (option.key == chosen and Planner.Route or Planner.Plan)({
      skillLine = skillLine,
      from = skill,
      to = target,
      maxRank = maxRank,
      onlyKnown = ns.db.onlyKnown,
      mode = option.key,
    })
    compare[option.key] = plan
    if option.key == chosen then
      result = plan
    end
  end
  return result or compare.cheap, compare
end

--------------------------------------------------------------------------------
-- Profit: recipes of this profession that make money, known or not, with where
-- to learn the ones you don't know. For maxed professions it's all there is.
--------------------------------------------------------------------------------

local function profitEntries(skillLine, skill)
  local Recipes = ns.Recipes
  local entries = {}
  for _, recipe in ipairs(Recipes.For(skillLine)) do
    local known = Recipes.IsKnown(recipe)
    local profit = (known or not ns.db.profitKnown) and Prices.Profit(recipe)
    -- Recipes for a specialization you don't have can't be learned.
    if profit and profit.profit > 0 and (known or not ns.Sources.MissingSpec(recipe)) then
      local learnCost, how = Planner.AcquireCost(recipe)
      local canNow = known or Recipes.Usable(recipe, skill)
      if canNow or not ns.db.profitNow then
        table.insert(entries, { kind = "profit", recipe = recipe, profit = profit, known = known, how = how,
                                learnCost = learnCost, canNow = canNow, skill = skill })
      end
    end
  end
  table.sort(entries, function(a, b)
    if a.profit.profit ~= b.profit.profit then
      return a.profit.profit > b.profit.profit
    end
    return a.recipe.spell < b.recipe.spell
  end)
  return entries
end

function Panel:ShowProfit(skillLine, skill, maxRank, maxed)
  for _, control in ipairs({ targetLabel, targetSlider, targetBox, onlyKnownCheck, useBagsCheck, replanButton,
                             routeModeControl, trackButton, auctionatorButton }) do
    control:Hide()
  end
  profitKnownCheck:Show()
  profitNowCheck:Show()
  profitButton:Show()
  routeButton:SetShown(not maxed)
  shoppingButton:SetShown(not maxed)
  current = { skillLine = skillLine, skill = skill, maxRank = maxRank, maxed = maxed }

  local entries = profitEntries(skillLine, skill)
  local known = 0
  for _, entry in ipairs(entries) do
    known = known + (entry.known and 1 or 0)
  end
  scrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
  local main
  if #entries == 0 then
    main = "|cff909090No recipe makes a profit at today's prices.|r"
  else
    main = string.format("%d recipe%s make%s a profit (%d you know)", #entries, #entries == 1 and "" or "s",
      #entries == 1 and "s" or "", known)
  end
  setTotals((maxed and "|cff40c040Maxed out.|r " or "") .. main,
    "Per craft, after the AH cut. Check how many sell before making lots.")
  sourceText:SetText(Prices.SourceText())
  updateTabs()
end

local function showRouteTotals(result, target)
  if #result.steps == 0 then
    setTotals("|cff909090Nothing to plan.|r", "")
    return
  end
  local reached = result.reached < target and string.format(" |cffff6060(stops at %d)|r", result.reached) or ""
  local toBuy = 0
  for _, entry in ipairs(missingShopping(result)) do
    toBuy = toBuy + (Prices.Buy(entry.item) or 0) * entry.count
  end
  local net = result.total >= 0 and ("Net cost " .. ns.Coins(result.total))
    or ("|cff40c040Net profit|r " .. ns.Coins(-result.total))
  setTotals(string.format("To %d: %s, ~%d crafts%s", target, net, result.crafts, reached),
    string.format("Materials %s  |  Sell back %s  |  To buy %s",
      ns.Money(result.materials), ns.Money(result.resale), ns.Money(toBuy)))
end

function Panel:RefreshNow()
  if not frame or not frame:IsShown() or not scrollBox then
    return
  end

  local skillLine, info = ns.GetOpenProfession()
  if skillLine then
    ns.char.lastGuideProfession = skillLine
  end
  if not skillLine then
    -- Nothing to show: no profession open, or the window is empty because
    -- you're dead. None of the route's controls apply.
    header:SetText(ns.TITLE)
    skillText:SetText(UnitIsDeadOrGhost("player") and "|cff909090Professions can't be used while you're dead.|r"
      or "|cff909090Open a crafting profession to plan a route.|r")
    setCraftingControlsShown(false)
    modeButton:Hide()
    if frame.SetPortraitToAsset then
      pcall(frame.SetPortraitToAsset, frame, ICON_TAB)
    end
    scrollBox:SetDataProvider(CreateDataProvider({}))
    setTotals("", "")
    sourceText:SetText("")
    current = nil
    return
  end

  local skill = info.skillLevel or 0
  local maxRank = info.maxSkillLevel or skill
  local name = ns.PROFESSION_NAMES[skillLine] or info.professionName or ""
  header:SetText(name)
  setListArt(skillLine)
  if frame.SetPortraitToAsset then
    local _, _, profession = ns.GetProfessionSkill(skillLine)
    pcall(frame.SetPortraitToAsset, frame, profession and profession.icon or ICON_TAB)
  end
  skillText:SetText(string.format("Skill |cffffffff%d|r / %d", skill, maxRank))

  -- Gathering professions get the where-to-go guide (Mining can switch to its
  -- smelting route).
  -- A guide you follow replaces the gathering guide too.
  local gathering = ns.GATHERING[skillLine] ~= nil
  local showGuide = gathering and not ns.Guides.Active(skillLine)
    and (skillLine ~= MINING or gatherView[skillLine] ~= "craft")
  local canFishCook = skill < ns.MAX_SKILL and (skillLine == ns.FishCook.FISHING or skillLine == ns.FishCook.COOKING)
  local fishCook = canFishCook and ns.char.fishCook
  if skillLine == MINING and not ns.Guides.Active(skillLine) then
    setViews({ { key = "gather", label = "Gathering guide" }, { key = "craft", label = "Smelting route" } },
      showGuide and "gather" or "craft")
  elseif canFishCook then
    local alone = skillLine == ns.FishCook.COOKING and "Cooking only" or "Fishing only"
    setViews({ { key = "alone", label = alone }, { key = "both", label = "Fishing + Cooking" } }, fishCook and "both" or "alone")
  else
    setViews(nil)
  end
  setCraftingControlsShown(not showGuide and not fishCook)
  guidesButton:SetShown(not fishCook)  -- gathering professions have guides of your own too
  if fishCook then
    local target = syncTarget(skillLine, skill, maxRank, true)
    targetLabel:SetText("Target skill")
    current = { skillLine = skillLine, skill = skill, maxRank = maxRank, target = target, gathering = true }
    self:ShowFishCook(target)
    return
  end
  if showGuide and skill < ns.MAX_SKILL then
    -- Same target as a crafting route: the gathering guide is a route to it.
    local target = syncTarget(skillLine, skill, maxRank, true)
    current = { skillLine = skillLine, skill = skill, maxRank = maxRank, target = target, gathering = true }
    self:ShowGatheringGuide(skillLine, skill, maxRank, target)
    return
  end

  if mode == "profit" or skill >= ns.MAX_SKILL then
    self:ShowProfit(skillLine, skill, maxRank, skill >= ns.MAX_SKILL)
    return
  end

  -- Following a guide: its steps replace the planned route, so the target and
  -- route style don't apply.
  local guide = ns.Guides.Active(skillLine)
  local target, result, compare
  if guide then
    for _, control in ipairs({ targetSlider, targetBox, routeModeControl, replanButton, onlyKnownCheck }) do
      control:Hide()
    end
    result, target = ns.Guides.Follow(guide, skill, maxRank, skillLine)
    targetLabel:SetText("Guide: |cffffffff" .. guide.name .. "|r")
  else
    targetLabel:SetText("Target skill")
    target = syncTarget(skillLine, skill, maxRank, false)
    result, compare = planRoutes(skillLine, skill, maxRank, target)
  end
  current = { skillLine = skillLine, skill = skill, maxRank = maxRank, target = target, result = result, name = name,
              compare = compare, guide = guide }

  local entries = {}
  if mode == "route" then
    -- Materials to make yourself go above the recipe that uses them.
    for _, step in ipairs(result.steps) do
      for _, make in ipairs(step.makes or {}) do
        table.insert(entries, { kind = "prep", item = make.item, recipe = make.recipe, count = make.count,
                                crafts = make.crafts, usedBy = step.recipe })
      end
      table.insert(entries, step)
    end
  else
    -- What to make yourself first (cheaper than buying it), then what to get.
    for _, make in ipairs(result.makes or {}) do
      table.insert(entries, { kind = "make", item = make.item, recipe = make.recipe, count = make.count,
                              crafts = make.crafts })
    end
    for _, entry in ipairs(result.shopping) do
      table.insert(entries, { kind = "item", item = entry.item, count = entry.count })
    end
  end
  scrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
  showRouteTotals(result, target)

  sourceText:SetText(Prices.SourceText())
  local listTarget = Prices.ListTarget()
  auctionatorButton:SetText("Send to " .. (listTarget or "Auctionator"))
  auctionatorButton:SetEnabled(listTarget ~= nil)
  updateTabs()
  -- Target, route style or options may have changed: the recipe list's
  -- "Leveling route" filter follows the guide.
  ns.Fire("ROUTE_CHANGED")
end

local queueRefresh = ns.Debounce(function() Panel:Refresh() end, 0.15)
ns.Listen("PRICES_CHANGED", queueRefresh)
ns.Listen("KNOWN_CHANGED", queueRefresh)
ns.Listen("GUIDES_CHANGED", queueRefresh)
ns.Listen("SKILL_CHANGED", queueRefresh)
ns.Listen("ITEM_INFO", queueRefresh)
ns.On("BAG_UPDATE_DELAYED", queueRefresh)
ns.On("TRADE_SKILL_SHOW", queueRefresh)
ns.On("PLAYER_ALIVE", queueRefresh)
ns.On("PLAYER_UNGHOST", queueRefresh)

--------------------------------------------------------------------------------
-- Building the panel
--------------------------------------------------------------------------------

local function createCheck(parent, text, tooltip, get, set)
  local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  check:SetSize(24, 24)
  local label = check:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  label:SetPoint("LEFT", check, "RIGHT", 2, 0)
  label:SetText(text)
  check:SetHitRectInsets(0, -label:GetStringWidth() - 4, 0, 0)
  check:SetChecked(get())
  check:SetScript("OnClick", function(self)
    set(self:GetChecked() and true or false)
    Panel:Refresh()
  end)
  check:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text)
    GameTooltip:AddLine(tooltip, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  check:SetScript("OnLeave", GameTooltip_Hide)
  return check
end

local function createButton(parent, text, width, onClick)
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(width, 22)
  button:SetText(text)
  button:SetScript("OnClick", onClick)
  return button
end

-- Blizzard's profession side tabs sit between the window and the guide:
-- leave room for them, measured from where they actually end.
-- classic: beside ClassicUI Forever's window, which moves and hides some of
-- Blizzard's tabs, so only count tabs you can see that sit against its edge.
local function sideTabsGap(host, classic)
  local right = host:GetRight()
  local edge
  local tabs = { ProfessionsFrame.ProfessionsOverviewTab }
  for _, professionTab in ipairs(ProfessionsFrame.rightProfessionTabs or {}) do
    table.insert(tabs, professionTab)
  end
  for _, sideTab in ipairs(tabs) do
    local tabRight = sideTab and sideTab:IsShown() and sideTab:GetRight()
    if tabRight and classic then
      local left = sideTab:GetLeft()
      if not sideTab:IsVisible() or sideTab:GetEffectiveAlpha() < 0.05
          or not (left and right and left < right + 20) then
        tabRight = nil
      end
    end
    if tabRight and (not edge or tabRight > edge) then
      edge = tabRight
    end
  end
  if right and edge and edge > right then
    return math.ceil(edge - right) + 4
  end
  return TAB_GAP + 14
end

-- Beside Blizzard's window: the same page texture behind the guide, and the
-- profession's faint artwork behind the list, as it has behind the recipe.
local PAGE_ATLAS, PAGE_WIDTH = "Profession-Background-Template2", 290 / 665  -- left page only
local ART_ATLAS = "Profession-background-card-%s"
local ART_NAMES = {
  [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering",
  [165] = "leatherworking", [197] = "Tailoring", [185] = "Cooking", [129] = "FirstAid",
  [186] = "Mining", [182] = "Herbalism", [393] = "skinning", [356] = "Fishing",
  [40] = "Poisons", [633] = "lockpicking",
}
local LIST_FRAME_ATLAS = "common-insideframe"  -- the frame around the recipe
local listArt, listFrame

-- Part of an atlas (fractions of its width and height). False when the game doesn't have it.
local function setAtlasPart(texture, atlas, left, right, top, bottom)
  local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
  local file = info and (info.file or info.filename)
  if not file then
    return false
  end
  local width = info.rightTexCoord - info.leftTexCoord
  local height = info.bottomTexCoord - info.topTexCoord
  texture:SetTexture(file)
  texture:SetTexCoord(info.leftTexCoord + left * width, info.leftTexCoord + right * width,
    info.topTexCoord + top * height, info.topTexCoord + bottom * height)
  return true
end

function setListArt(skillLine)
  if not listArt or listArt.skillLine == skillLine then
    return
  end
  listArt.skillLine = skillLine
  -- The lower part, where the drawing is, without the card's dark edges.
  local name = ART_NAMES[skillLine]
  if not (name and setAtlasPart(listArt, ART_ATLAS:format(name), 0.025, 0.975, 0.22, 0.98)) then
    listArt:SetTexCoord(0, 1, 0, 1)
    listArt:SetColorTexture(0, 0, 0, 0.3)
  end
end

-- Beside ClassicUI Forever's window: its stone background and its framed,
-- dark list box, so the two windows look like a pair.
local CLASSIC_MEDIA = "Interface\\AddOns\\ClassicUIForever\\Media\\"
local classicLook, classicListBox

local function setClassicLook(on)
  if classicLook == on or not (panelBg and listInset and scrollBox) then
    return
  end
  classicLook = on
  if on then
    panelBg:SetTexCoord(0, 1, 0, 1)
    panelBg:SetTexture(CLASSIC_MEDIA .. "UI-Background-Rock", "REPEAT", "REPEAT")
    panelBg:SetHorizTile(true)
    panelBg:SetVertTile(true)
    panelBg:SetVertexColor(1, 1, 1, 1)
  else
    panelBg:SetHorizTile(false)
    panelBg:SetVertTile(false)
    if not setAtlasPart(panelBg, PAGE_ATLAS, 0, PAGE_WIDTH, 0, 1) then
      panelBg:SetTexCoord(0, 1, 0, 1)
      panelBg:SetColorTexture(0.07, 0.06, 0.05, 0.96)
    end
  end
  listArt:SetShown(not on)

  if on and not classicListBox then
    classicListBox = CreateFrame("Frame", nil, listInset, "BackdropTemplate")
    classicListBox:SetAllPoints(listInset)
    classicListBox:SetFrameLevel(listInset:GetFrameLevel())
    classicListBox:SetBackdrop({
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      edgeSize = 16,
      insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    local floor = classicListBox:CreateTexture(nil, "BACKGROUND")
    floor:SetPoint("TOPLEFT", 4, -4)
    floor:SetPoint("BOTTOMRIGHT", -4, 4)
    floor:SetTexture(CLASSIC_MEDIA .. "UI-Background-Marble", "REPEAT", "REPEAT")
    floor:SetHorizTile(true)
    floor:SetVertTile(true)
    local shade = classicListBox:CreateTexture(nil, "BACKGROUND", nil, 1)
    shade:SetAllPoints(floor)
    shade:SetColorTexture(0, 0, 0, 0.6)
    scrollBox:SetFrameLevel(listInset:GetFrameLevel() + 3)
  end
  if classicListBox then
    classicListBox:SetShown(on)
  end
  if listFrame then
    listFrame:SetShown(not on)
  end
  if listInset.NineSlice then
    listInset.NineSlice:SetShown(not on and not listFrame)
  end
end

local detachButton, placeDetachButton

local sideButton
local LEFT_GAP = 12  -- past the window's portrait

-- Beside the profession window, on the side you chose (ns.db.panelLeft), or
-- where you dragged it once it's detached (ns.db.panelDetached, saved at
-- ns.db.panelPos).
local function placePanel()
  -- Leave it alone mid-drag: the profession window updating (new page, tabs)
  -- would snap it back to where the drag started.
  if frame.dragging then
    return
  end
  frame:ClearAllPoints()
  local host, classic = ns.ProfessionHost()
  setClassicLook(classic)
  local pos = ns.db.panelDetached and ns.db.panelPos
  -- Detached, it's a window of its own like your bags: on the profession
  -- window's layer, and whichever you click comes to the front. (Attached, it
  -- belongs to the profession window and moves with it.)
  local parent = pos and UIParent or ProfessionsFrame
  if frame:GetParent() ~= parent then
    frame:SetParent(parent)
    -- Same size on screen either way.
    frame:SetScale(pos and ProfessionsFrame:GetEffectiveScale() / UIParent:GetEffectiveScale() or 1)
  end
  local strata = ProfessionsFrame:GetFrameStrata() or "MEDIUM"
  if frame:GetFrameStrata() ~= strata then
    frame:SetFrameStrata(strata)
  end
  frame:SetToplevel(pos and true or false)
  -- Only on its own: kept on screen while attached, it would be pushed over
  -- the profession window.
  frame:SetClampedToScreen(pos and true or false)
  if detachButton then
    placeDetachButton()
  end
  if pos then
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    frame:SetHeight(host:GetHeight())
    return
  end
  if ns.db.panelLeft then
    frame:SetPoint("TOPRIGHT", host, "TOPLEFT", -LEFT_GAP, 0)
    frame:SetPoint("BOTTOMRIGHT", host, "BOTTOMLEFT", -LEFT_GAP, 0)
  else
    local gap = sideTabsGap(host, classic)  -- clear of the window's side tabs
    frame:SetPoint("TOPLEFT", host, "TOPRIGHT", gap, 0)
    frame:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", gap, 0)
  end
end

local function updateDetachButton()
  if not detachButton then
    return
  end
  -- A closed padlock while attached; an open one while you can drag it.
  local texture = "Interface\\Buttons\\LockButton-" .. (ns.db.panelDetached and "Unlocked" or "Locked") .. "-Up"
  detachButton.icon:SetTexture(texture)
  detachButton.highlight:SetTexture(texture)
  -- The arrow beside it points to the side the guide would move to.
  local arrow = "Interface\\Buttons\\UI-SpellbookIcon-" .. (ns.db.panelLeft and "NextPage" or "PrevPage")
  sideButton:SetNormalTexture(arrow .. "-Up")
  sideButton:SetPushedTexture(arrow .. "-Down")
  sideButton:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  sideButton:SetShown(not ns.db.panelDetached)
end

-- In the title bar, left of the close button and drawn above it, so the
-- title bar art (Blizzard's or ClassicUI Forever's) can't cover it.
placeDetachButton = function()
  -- In the title bar and drawn above it (Blizzard's or ClassicUI Forever's
  -- title art would cover them otherwise): the padlock at the left end, just
  -- past the portrait, the side arrow next to it, and Guides at the right, next to the close button.
  local close = frame.CloseButton
  local level = (close and close:GetFrameLevel() or frame:GetFrameLevel()) + 5
  local parent = close and close:GetParent() or frame
  local strata = close and close:GetFrameStrata() or frame:GetFrameStrata()
  -- Height of the title bar's middle: the close button's, else Blizzard's usual.
  local titleY = -11
  local _, closeY = close and close:GetCenter()
  local top = frame:GetTop()
  if closeY and top then
    titleY = closeY - top
  end
  for _, button in ipairs({ detachButton, sideButton, guidesButton }) do
    button:SetParent(parent)
    button:SetFrameStrata(strata)
    button:SetFrameLevel(level)
    button:ClearAllPoints()
  end
  detachButton:SetPoint("LEFT", frame, "TOPLEFT", 60, titleY)
  sideButton:SetPoint("LEFT", detachButton, "RIGHT", 0, 0)
  if not guidesButton then
    return
  elseif close then
    guidesButton:SetPoint("RIGHT", close, "LEFT", -2, 0)
  else
    guidesButton:SetPoint("RIGHT", frame, "TOPRIGHT", -30, titleY)
  end
end

-- Detached: drag the guide anywhere. Attached: it sits beside the window.
local function setDetached(detached)
  ns.db.panelDetached = detached and true or false
  if detached and not ns.db.panelPos then
    ns.db.panelPos = { x = frame:GetLeft() or 0, y = frame:GetTop() or 0 }
  end
  updateDetachButton()
  placePanel()
end

-- Attached: which side of the profession window the guide is on.
function Panel:SetSide(left)
  ns.db.panelLeft = left and true or false
  if frame then
    updateDetachButton()
    placePanel()
  end
end

--------------------------------------------------------------------------------
-- Attached, dragging the guide moves the profession window, and the guide with
-- it. The window stays there until it's closed, or longer when BlizzMove looks
-- after it: BlizzMove puts windows back where it last saw them dropped, so it's
-- told about the new place.
--------------------------------------------------------------------------------

local HostDrag = CreateFrame("Frame")

-- BlizzMove's saved position for the profession window, or nil.
local function blizzMovePoints()
  local aceAddon = LibStub and LibStub("AceAddon-3.0", true)
  local blizzMove = aceAddon and aceAddon:GetAddon("BlizzMove", true)
  local data = blizzMove and blizzMove.FrameData and blizzMove.FrameData[ProfessionsFrame]
  if not (data and data.storage) or data.storage.disabled or not _G.BlizzMove_FakeUIParent then
    return nil
  end
  blizzMove:SetupPointStorage(ProfessionsFrame)
  return data.storage.points
end

local function canMoveHost()
  return not (InCombatLockdown() and ProfessionsFrame:IsProtected())
end

local function applyMovedPosition()
  local pos = HostDrag.position
  if pos and not HostDrag.moving and ProfessionsFrame:IsShown() and canMoveHost() then
    ProfessionsFrame:ClearAllPoints()
    ProfessionsFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
  end
end

function HostDrag:Start()
  if self.moving or not canMoveHost() then
    return
  end
  self.moving = true
  self:RegisterEvent("GLOBAL_MOUSE_UP")
  local userPlaced = ProfessionsFrame:IsUserPlaced()
  ProfessionsFrame:SetMovable(true)
  ProfessionsFrame:StartMoving()
  ProfessionsFrame:SetUserPlaced(userPlaced)  -- the game shouldn't save its place
end

function HostDrag:Stop()
  if not self.moving then
    return
  end
  self:UnregisterEvent("GLOBAL_MOUSE_UP")
  ProfessionsFrame:StopMovingOrSizing()
  self.moving = false
  local left, top = ProfessionsFrame:GetLeft(), ProfessionsFrame:GetTop()
  if not left or not top then
    return
  end
  self.position = { x = left, y = top }
  local ok, points = pcall(blizzMovePoints)
  if ok and points then
    local scale = ProfessionsFrame:GetScale()
    points.dragPoints = { { anchorPoint = "TOPLEFT", relativeFrame = "BlizzMove_FakeUIParent",
                            relativePoint = "BOTTOMLEFT", offX = left * scale, offY = top * scale } }
    points.dragged = true
  end
  applyMovedPosition()
end

HostDrag:SetScript("OnEvent", function(self, _, button)
  if button == "LeftButton" then
    ns.SafeCall("move window", self.Stop, self)
  end
end)

-- The game lines its windows up again whenever one opens or changes size.
hooksecurefunc("UpdateUIPanelPositions", function()
  if HostDrag.position then
    ns.SafeCall("window position", applyMovedPosition)
  end
end)

ns.OnProfessionsLoaded(function()
  ProfessionsFrame:HookScript("OnHide", function()
    HostDrag:Stop()
    HostDrag.position = nil
  end)
end, "move window")

local function createDetachControls()
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self)
    if ns.db.panelDetached then
      self.dragging = true
      self:StartMoving()
    else
      HostDrag:Start()
    end
  end)
  frame:SetScript("OnDragStop", function(self)
    HostDrag:Stop()
    if not self.dragging then
      return
    end
    self:StopMovingOrSizing()
    self.dragging = false
    if ns.db.panelDetached then
      ns.db.panelPos = { x = self:GetLeft() or 0, y = self:GetTop() or 0 }
      placePanel()
    end
  end)

  detachButton = CreateFrame("Button", nil, frame)
  detachButton:SetSize(26, 26)
  detachButton.icon = detachButton:CreateTexture(nil, "ARTWORK")
  detachButton.icon:SetAllPoints()
  detachButton.highlight = detachButton:CreateTexture(nil, "HIGHLIGHT")
  detachButton.highlight:SetAllPoints()
  detachButton.highlight:SetBlendMode("ADD")
  detachButton.highlight:SetAlpha(0.5)

  sideButton = CreateFrame("Button", nil, frame)
  sideButton:SetSize(22, 22)
  sideButton:SetScript("OnClick", function()
    Panel:SetSide(not ns.db.panelLeft)
    GameTooltip:Hide()
  end)
  sideButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(ns.db.panelLeft and "Move to the right side" or "Move to the left side")
    GameTooltip:AddLine("Which side of the profession window the guide is attached to.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  sideButton:SetScript("OnLeave", GameTooltip_Hide)

  placeDetachButton()
  detachButton:SetScript("OnClick", function()
    setDetached(not ns.db.panelDetached)
    GameTooltip:Hide()
  end)
  detachButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if ns.db.panelDetached then
      GameTooltip:SetText("Attach to the profession window")
      GameTooltip:AddLine("Puts the guide back beside the profession window.", 1, 1, 1, true)
    else
      GameTooltip:SetText("Detach from the profession window")
      GameTooltip:AddLine("Lets you drag the guide on its own, anywhere on screen. While it's attached, dragging it moves the profession window too. It still opens and closes with the profession window.", 1, 1, 1, true)
    end
    GameTooltip:Show()
  end)
  detachButton:SetScript("OnLeave", GameTooltip_Hide)
  updateDetachButton()
end

-- Target skill: a slider and a box you can type a number in.
local function createTargetControls()
  targetLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  targetLabel:SetPoint("TOPLEFT", 16, -74)
  targetLabel:SetText("Target skill")

  targetSlider = CreateFrame("Frame", nil, frame, "MinimalSliderWithSteppersTemplate")
  targetSlider:SetWidth(180)
  targetSlider:SetPoint("LEFT", targetLabel, "RIGHT", 12, 0)
  targetSlider.formatters = {}  -- the number is the typeable box beside it
  targetSlider:Init(150, 1, ns.MAX_SKILL, ns.MAX_SKILL - 1, targetSlider.formatters)

  targetBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  targetBox:SetSize(36, 20)
  targetBox:SetPoint("LEFT", targetSlider, "RIGHT", 12, 0)
  targetBox:SetAutoFocus(false)
  targetBox:SetNumeric(true)
  targetBox:SetMaxLetters(3)
  targetBox:SetJustifyH("CENTER")
  local function applyTypedTarget(self)
    local value = tonumber(self:GetText())
    if current and current.skill and value then
      value = math.max(current.skill + 1, math.min(ns.MAX_SKILL, value))
      ns.char.targets[current.skillLine] = value
      targetSlider.updating = true
      targetSlider:SetValue(value)
      targetSlider.updating = false
    end
    self:ClearFocus()
    queueRefresh()
  end
  targetBox:SetScript("OnEnterPressed", applyTypedTarget)
  targetBox:SetScript("OnEditFocusLost", function(self)
    if current and ns.char.targets[current.skillLine] then
      self:SetText(tostring(ns.char.targets[current.skillLine]))
    end
  end)
  targetBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

  targetSlider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
    if targetSlider.updating or not current then
      return
    end
    value = math.floor(value + 0.5)
    ns.char.targets[current.skillLine] = value
    targetBox:SetText(tostring(value))
    queueRefresh()
  end, targetSlider)
end

-- Route style: Most profit / Fewest crafts / Balanced / Least spent. A dropdown when the
-- client has one, otherwise a button that cycles through them.
-- Which guide a profession shows, where it has more than one. Mining: the
-- gathering guide or the smelting route. Fishing and Cooking: one of them, or
-- both together. A dropdown when the client has one, else a button that
-- switches to the next.
local views, viewKey  -- what setViews was given

local function chooseView(key)
  local skillLine = current and current.skillLine
  if skillLine == MINING then
    gatherView[MINING] = key == "craft" and "craft" or nil
  elseif skillLine then
    ns.char.fishCook = key == "both"
    scrollBox:ScrollToBegin()
  end
  Panel:Refresh()
end

local function viewLabel()
  for _, view in ipairs(views or {}) do
    if view.key == viewKey then
      return view.label
    end
  end
  return ""
end

function createViewControl()
  local okDropdown, dropdown = false, nil
  if MenuUtil then
    okDropdown, dropdown = pcall(CreateFrame, "DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
  end
  if okDropdown and dropdown then
    dropdown:SetWidth(140)
    dropdown:SetupMenu(function(_, root)
      for _, view in ipairs(views or {}) do
        root:CreateRadio(view.label, function() return view.key == viewKey end, function() chooseView(view.key) end)
      end
    end)
    modeButton = dropdown
  else
    modeButton = createButton(frame, "", 140, function()
      for index, view in ipairs(views or {}) do
        if view.key == viewKey then
          chooseView(views[index % #views + 1].key)
          return
        end
      end
    end)
  end
  modeButton:SetPoint("TOPRIGHT", -14, -32)
  modeButton:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Guide")
    GameTooltip:AddLine(current and current.skillLine == MINING
      and "Where to mine as you level, or which bars to smelt."
      or "Level this profession on its own, or Fishing and Cooking together: catch the fish, then cook them.",
      1, 1, 1, true)
    GameTooltip:Show()
  end)
  modeButton:HookScript("OnLeave", GameTooltip_Hide)
  modeButton:Hide()
end

-- Shows the choices for this profession with one picked, or hides them (nil).
function setViews(list, key)
  views, viewKey = list, key
  modeButton:SetShown(list ~= nil)
  if not list then
    return
  end
  if modeButton.GenerateMenu then
    modeButton:GenerateMenu()  -- shows the picked one
  else
    modeButton:SetText(viewLabel())
  end
end

local function createRouteModeControl()
  local function modeLabel(key)
    for _, option in ipairs(Planner.MODES) do
      if option.key == key then
        return option.label
      end
    end
    return Planner.MODES[1].label
  end
  local function setRouteMode(key)
    ns.db.routeMode = key
    Panel:Refresh()
  end
  local okDropdown, dropdown = false, nil
  if MenuUtil then
    okDropdown, dropdown = pcall(CreateFrame, "DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
  end
  if okDropdown and dropdown then
    dropdown:SetWidth(100)
    dropdown:SetupMenu(function(_, root)
      for _, option in ipairs(Planner.MODES) do
        local radio = root:CreateRadio(option.label,
          function() return (ns.db.routeMode or "cheap") == option.key end,
          function() setRouteMode(option.key) end)
        if radio.SetTooltip then
          radio:SetTooltip(function(tooltip)
            GameTooltip_SetTitle(tooltip, option.label)
            GameTooltip_AddNormalLine(tooltip, option.tip)
          end)
        end
      end
    end)
    routeModeControl = dropdown
  else
    routeModeControl = createButton(frame, modeLabel(ns.db.routeMode), 100, function(self)
      local index = 1
      for i, option in ipairs(Planner.MODES) do
        if option.key == (ns.db.routeMode or "cheap") then
          index = i
        end
      end
      local nextOption = Planner.MODES[index % #Planner.MODES + 1]
      self:SetText(nextOption.label)
      setRouteMode(nextOption.key)
    end)
  end
  routeModeControl:SetPoint("TOPRIGHT", -14, -126)
  routeModeControl:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Route style")
    for _, option in ipairs(Planner.MODES) do
      GameTooltip:AddLine("|cffffd100" .. option.label .. ":|r " .. option.tip, 1, 1, 1, true)
    end
    -- Each route to your target side by side.
    if current and current.compare then
      ns.TooltipHeading(GameTooltip, string.format("To %d:", current.target))
      for _, option in ipairs(Planner.MODES) do
        local plan = current.compare[option.key]
        if plan then
          local money = plan.total >= 0 and ("cost " .. ns.Money(plan.total)) or ("|cff40c040profit|r " .. ns.Money(-plan.total))
          if option.key == "spend" then
            money = "spends " .. ns.Money(plan.materials + plan.learning)
          end
          GameTooltip:AddDoubleLine(option.label, string.format("%s, ~%d crafts", money, plan.crafts), 1, 1, 1, 1, 1, 1)
        end
      end
    end
    GameTooltip:Show()
  end)
  routeModeControl:HookScript("OnLeave", GameTooltip_Hide)
end

local function createList()
  local inset = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
  inset:SetPoint("TOPLEFT", 10, -152)
  inset:SetPoint("BOTTOMRIGHT", -10, 88)
  listInset = inset
  if inset.Bg then
    inset.Bg:Hide()  -- grey marble
  end
  listArt = inset:CreateTexture(nil, "BACKGROUND", nil, -4)
  listArt:SetPoint("TOPLEFT", 2, -2)
  listArt:SetPoint("BOTTOMRIGHT", -2, 2)
  setListArt(0)
  if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(LIST_FRAME_ATLAS) then
    -- The atlas keeps its corners' size and stretches the sides.
    listFrame = inset:CreateTexture(nil, "BORDER")
    listFrame:SetAtlas(LIST_FRAME_ATLAS)
    listFrame:SetPoint("TOPLEFT", -2, 2)
    listFrame:SetPoint("BOTTOMRIGHT", 2, -2)
  end

  scrollBox = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
  scrollBox:SetPoint("TOPLEFT", 7, -7)  -- clear of the frame's corners
  scrollBox:SetPoint("BOTTOMRIGHT", -22, 7)
  local scrollBar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, 0)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 0)

  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(ROW_HEIGHT)
  view:SetElementInitializer("Button", ns.PanelRows.Setup)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
end

local function createFooter()
  totalText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  totalText:SetPoint("BOTTOMLEFT", 16, 66)
  totalText:SetPoint("RIGHT", -16, 0)
  totalText:SetJustifyH("LEFT")
  totalText:SetWordWrap(false)
  totalSub = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  totalSub:SetPoint("BOTTOMLEFT", 16, 48)
  totalSub:SetPoint("RIGHT", -16, 0)
  totalSub:SetJustifyH("LEFT")
  totalSub:SetWordWrap(false)
  totalSub:SetTextColor(0.7, 0.7, 0.7)

  trackButton = createButton(frame, "Track materials", 130, function()
    if not current or not current.result then
      return
    end
    local items = missingShopping(current.result)
    if #items == 0 then
      ns.Print("You already have everything for this route.")
      return
    end
    -- The popup counts toward totals, so track what you have plus what's missing.
    local totals = {}
    for _, entry in ipairs(items) do
      table.insert(totals, { item = entry.item, count = entry.count + ns.GetItemCount(entry.item, true) })
    end
    ns.Tracker:Track(string.format("%s to %d", current.name, current.target), totals, "For your leveling route:")
  end)
  trackButton:SetPoint("BOTTOMLEFT", 12, 20)
  trackButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Track materials")
    GameTooltip:AddLine("Shows what you still need in a small window at the side of your screen, and ticks items off as you get them.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  trackButton:SetScript("OnLeave", GameTooltip_Hide)

  auctionatorButton = createButton(frame, "Send to Auctionator", 150, function()
    if not current or not current.result then
      return
    end
    local ok, where = Prices.SendShoppingList(ns.TITLE, missingShopping(current.result))
    ns.Print(ok and ("Shopping list \"" .. ns.TITLE .. "\" created in " .. where .. ".") or where)
  end)
  auctionatorButton:SetPoint("BOTTOMRIGHT", -12, 20)

  sourceText = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  sourceText:SetPoint("BOTTOMLEFT", 12, 6)
  sourceText:SetPoint("BOTTOMRIGHT", -12, 6)
  sourceText:SetJustifyH("CENTER")
  sourceText:SetWordWrap(false)
end

local function createPanel()
  local ok
  ok, frame = pcall(CreateFrame, "Frame", "ProfessionSagePanel", ProfessionsFrame, "PortraitFrameTemplate")
  if not ok then
    frame = CreateFrame("Frame", "ProfessionSagePanel", ProfessionsFrame, "BackdropTemplate")
    frame:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 32, edgeSize = 32,
      insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
  end
  frame:SetWidth(PANEL_WIDTH)
  placePanel()
  frame:EnableMouse(true)
  frame:Hide()
  if frame.SetTitle then
    frame:SetTitle(ns.TITLE)
  end
  if frame.CloseButton then
    frame.CloseButton:SetScript("OnClick", function() Panel:SetShown(false) end)
  end
  createDetachControls()

  -- The window's own grey stone would cover the background (see setClassicLook).
  for _, key in ipairs({ "Bg", "TopTileStreaks" }) do
    if frame[key] then
      frame[key]:Hide()
    end
  end
  panelBg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
  panelBg:SetPoint("TOPLEFT", 2, -21)
  panelBg:SetPoint("BOTTOMRIGHT", -2, 2)
  panelBg:SetColorTexture(0.07, 0.06, 0.05, 0.96)

  header = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  header:SetPoint("TOPLEFT", 64, -32)
  skillText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  skillText:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -3)

  createTargetControls()

  createViewControl()

  -- Leveling guides you make, import or share (GuidesUI.lua).
  guidesButton = createButton(frame, "Guides", 70, function()
    if ns.GuidesUI then
      ns.GuidesUI.Toggle()
    end
  end)
  guidesButton:SetSize(64, 20)
  placeDetachButton()
  guidesButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Leveling guides")
    GameTooltip:AddLine("Follow a guide of your own instead of the planned route: save the route as a guide and change its steps, or import one someone shared.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  guidesButton:SetScript("OnLeave", GameTooltip_Hide)

  onlyKnownCheck = createCheck(frame, "Only recipes I know",
    "Plan with recipes you already know. Off: also suggests recipes from trainers and recipes you can buy on the auction house.",
    function() return ns.db.onlyKnown end, function(v) ns.db.onlyKnown = v end)
  onlyKnownCheck:SetPoint("TOPLEFT", 12, -96)

  useBagsCheck = createCheck(frame, "Count what I have",
    "Subtract materials in your bags and bank from the shopping list, and keep the route using them: materials you already bought count as paid for, so the plan doesn't switch recipes after you level up.",
    function() return ns.db.useBags end, function(v) ns.db.useBags = v end)
  useBagsCheck:SetPoint("TOPLEFT", 186, -96)

  -- In place of the two above while the profit list shows.
  profitKnownCheck = createCheck(frame, "Only recipes I know",
    "List only recipes you already know. Off: also recipes from trainers, vendors, drops and the auction house, with where to get them.",
    function() return ns.db.profitKnown end, function(v) ns.db.profitKnown = v end)
  profitKnownCheck:SetPoint("TOPLEFT", 12, -96)
  profitNowCheck = createCheck(frame, "Only what I can learn now",
    "Leave out recipes that need more skill or a higher character level than you have.",
    function() return ns.db.profitNow end, function(v) ns.db.profitNow = v end)
  profitNowCheck:SetPoint("TOPLEFT", 186, -96)
  profitKnownCheck:Hide()
  profitNowCheck:Hide()

  routeButton = createButton(frame, "Route", 54, function() mode = "route"; Panel:Refresh() end)
  routeButton:SetPoint("TOPLEFT", 14, -126)
  shoppingButton = createButton(frame, "Shopping", 72, function() mode = "shopping"; Panel:Refresh() end)
  shoppingButton:SetPoint("LEFT", routeButton, "RIGHT", 4, 0)
  profitButton = createButton(frame, "Profit", 56, function() mode = "profit"; Panel:Refresh() end)
  profitButton:SetPoint("LEFT", shoppingButton, "RIGHT", 4, 0)
  profitButton:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Make gold")
    GameTooltip:AddLine("Recipes that sell for more than their materials cost, best first: the ones you know and the ones you could learn, with where to get them.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  profitButton:HookScript("OnLeave", GameTooltip_Hide)
  for _, button in ipairs({ routeButton, shoppingButton, profitButton }) do
    button:SetPushedTextOffset(1, -1)
    -- The button's own scripts draw it raised again on these. After a mouse
    -- up, wait for the click to go through first.
    button:HookScript("OnMouseUp", function() C_Timer.After(0, updateTabs) end)
    button:HookScript("OnShow", updateTabs)
  end

  createRouteModeControl()

  -- The route is kept as you level; this plans a fresh one.
  replanButton = CreateFrame("Button", nil, frame)
  replanButton:SetSize(22, 22)
  replanButton:SetPoint("RIGHT", routeModeControl, "LEFT", -4, 0)
  replanButton:SetNormalTexture("Interface\\Buttons\\UI-RefreshButton")
  replanButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  replanButton:SetScript("OnClick", function()
    if current and current.skillLine then
      Planner.Forget(current.skillLine)
      Panel:Refresh()
    end
  end)
  replanButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Plan a new route")
    GameTooltip:AddLine("Your route stays the same as you level, so the materials you bought for it are what it uses. Click to plan a new one with today's prices and what's in your bags.", 1, 1, 1, true)
    GameTooltip:AddLine("Changing the target, route style or \"Only recipes I know\" also plans a new one.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  replanButton:SetScript("OnLeave", GameTooltip_Hide)
  createList()
  createFooter()

  frame:SetScript("OnShow", function()
    placePanel()
    if detachButton then
      placeDetachButton()
      updateDetachButton()
    end
    if ns.db.panelDetached then
      frame:Raise()
    end
    ns.Fire("GUIDE_SHOWN", true)
    Panel:Refresh()
  end)
  frame:SetScript("OnHide", function()
    ns.Fire("GUIDE_SHOWN", false)
  end)
end

--------------------------------------------------------------------------------
-- Showing and hiding
--------------------------------------------------------------------------------

-- Whether the profession window is really on screen. (Its pages say they're
-- shown even while it's closed; the guide, once detached, isn't hidden with
-- it, so it has to check.)
local function professionsOnScreen()
  return ProfessionsFrame ~= nil and ProfessionsFrame:IsVisible()
end

function Panel:SetShown(shown)
  if not frame then
    return
  end
  ns.db.panelShown = shown and true or false
  frame:SetShown(shown and professionsOnScreen())
end

function Panel:Toggle()
  self:SetShown(not (frame and frame:IsShown()))
end

function Panel:IsShown()
  return frame ~= nil and frame:IsShown()
end

-- Shows or hides the guide with the window it sits beside, keeping the
-- saved choice (ClassicUI.lua).
function Panel:Show()
  if frame and ns.db.panelShown and professionsOnScreen() then
    frame:Show()
  end
end

function Panel:Hide()
  if frame then
    frame:Hide()
  end
end

-- Moves the panel clear of Blizzard's side tabs (they change with the page).
function Panel:Place()
  if frame and frame:IsShown() then
    placePanel()
  end
end

ns.OnProfessionsLoaded(function()
  createPanel()
  -- The guide sits beside the crafting page, not Blizzard's professions overview.
  local page = ProfessionsFrame.CraftingPage
  -- With ClassicUI Forever, Blizzard's page stays "shown" off screen while
  -- ClassicUI's own window is up, or covered: follow ClassicUI's window instead.
  local function wanted()
    if not (ns.db.panelShown and page:IsVisible()) then
      return false
    end
    if ns.ClassicUI and ns.ClassicUI.Active() then
      local classic = ns.ClassicUI.TradePanel()
      return classic ~= nil and classic:IsShown()
    end
    return true
  end
  page:HookScript("OnShow", function()
    if wanted() then frame:Show() end
  end)
  page:HookScript("OnHide", function()
    frame:Hide()
  end)
  -- Detached, it isn't part of the profession window: close it along with it.
  ProfessionsFrame:HookScript("OnHide", function()
    frame:Hide()
  end)
  if wanted() then
    frame:Show()
  end
end)
