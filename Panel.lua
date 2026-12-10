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

local frame, scrollBox, routeButton, shoppingButton
local header, skillText, targetSlider, onlyKnownCheck, useBagsCheck, replanButton, guidesButton
local totalText, totalSub, sourceText, trackButton, auctionatorButton
local targetLabel, targetBox, modeButton, routeModeControl
local panelBg, listInset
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
    return ns.Guides.Follow(guide, skill, maxRank)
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

local function updateTabs()
  routeButton:SetEnabled(mode ~= "route")
  shoppingButton:SetEnabled(mode ~= "shopping")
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
                             guidesButton }) do
    control:SetShown(shown)
  end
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
                            hasCounts = hasCounts })
    for _, item in ipairs(bracket.items) do
      if item.need < target then
        table.insert(entries, { kind = "gather", item = item.item, need = item.need, skill = skill })
      end
    end
    trainUpTo(to)  -- ranks you reach inside this range
  end
  trainUpTo(target)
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
    header:SetText(ns.TITLE)
    skillText:SetText("|cff909090Open a crafting profession to plan a route.|r")
    scrollBox:SetDataProvider(CreateDataProvider({}))
    setTotals("", "")
    current = nil
    return
  end

  local skill = info.skillLevel or 0
  local maxRank = info.maxSkillLevel or skill
  local name = ns.PROFESSION_NAMES[skillLine] or info.professionName or ""
  header:SetText(name)
  if frame.SetPortraitToAsset then
    local _, _, profession = ns.GetProfessionSkill(skillLine)
    pcall(frame.SetPortraitToAsset, frame, profession and profession.icon or ICON_TAB)
  end
  skillText:SetText(string.format("Skill |cffffffff%d|r / %d", skill, maxRank))

  -- Gathering professions get the where-to-go guide (Mining can switch to its
  -- smelting route).
  local gathering = ns.GATHERING[skillLine] ~= nil
  local showGuide = gathering and (skillLine ~= MINING or gatherView[skillLine] ~= "craft")
  modeButton:SetShown(skillLine == MINING)
  modeButton:SetText(showGuide and "Smelting route" or "Gathering guide")
  setCraftingControlsShown(not showGuide)
  if showGuide and skill < ns.MAX_SKILL then
    -- Same target as a crafting route: the gathering guide is a route to it.
    local target = syncTarget(skillLine, skill, maxRank, true)
    current = { skillLine = skillLine, skill = skill, maxRank = maxRank, target = target, gathering = true }
    self:ShowGatheringGuide(skillLine, skill, maxRank, target)
    return
  end

  if skill >= ns.MAX_SKILL then
    current = { skillLine = skillLine, skill = skill }
    scrollBox:SetDataProvider(CreateDataProvider({}))
    setTotals("|cff40c040Maxed out. Well done!|r", "")
    targetSlider:Hide()
    targetBox:Hide()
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
    result, target = ns.Guides.Follow(guide, skill, maxRank)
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
    entries = result.steps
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

  if not Prices.HasAuctionator() then
    sourceText:SetText("Auctionator not found: only vendor prices are used.")
  else
    sourceText:SetText("Prices: Auctionator, or a vendor when cheaper.")
  end
  auctionatorButton:SetEnabled(Prices.HasAuctionator())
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
    panelBg:SetTexture(CLASSIC_MEDIA .. "UI-Background-Rock", "REPEAT", "REPEAT")
    panelBg:SetHorizTile(true)
    panelBg:SetVertTile(true)
    panelBg:SetVertexColor(1, 1, 1, 1)
  else
    panelBg:SetHorizTile(false)
    panelBg:SetVertTile(false)
    panelBg:SetColorTexture(0.07, 0.06, 0.05, 0.96)
  end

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
  for _, key in ipairs({ "Bg", "NineSlice" }) do
    if listInset[key] then
      listInset[key]:SetShown(not on)
    end
  end
end

local detachButton, placeDetachButton

-- Beside the profession window, or where you dragged it once it's detached
-- (ns.db.panelDetached, saved at ns.db.panelPos).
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
  if detachButton then
    placeDetachButton()
  end
  if pos then
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    frame:SetHeight(host:GetHeight())
    return
  end
  local gap = sideTabsGap(host, classic)
  frame:SetPoint("TOPLEFT", host, "TOPRIGHT", gap, 0)
  frame:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", gap, 0)
end

local function updateDetachButton()
  if not detachButton then
    return
  end
  -- A closed padlock while attached; an open one while you can drag it.
  local texture = "Interface\\Buttons\\LockButton-" .. (ns.db.panelDetached and "Unlocked" or "Locked") .. "-Up"
  detachButton.icon:SetTexture(texture)
  detachButton.highlight:SetTexture(texture)
end

-- In the title bar, left of the close button and drawn above it, so the
-- title bar art (Blizzard's or ClassicUI Forever's) can't cover it.
placeDetachButton = function()
  -- In the title bar and drawn above it (Blizzard's or ClassicUI Forever's
  -- title art would cover them otherwise): the padlock at the left end, just
  -- past the portrait, and Guides at the right, next to the close button.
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
  for _, button in ipairs({ detachButton, guidesButton }) do
    button:SetParent(parent)
    button:SetFrameStrata(strata)
    button:SetFrameLevel(level)
    button:ClearAllPoints()
  end
  detachButton:SetPoint("LEFT", frame, "TOPLEFT", 60, titleY)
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

local function createDetachControls()
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self)
    if ns.db.panelDetached then
      self.dragging = true
      self:StartMoving()
    end
  end)
  frame:SetScript("OnDragStop", function(self)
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
      GameTooltip:AddLine("Lets you drag the guide anywhere on screen by its title bar or background. It still opens and closes with the profession window.", 1, 1, 1, true)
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
    dropdown:SetWidth(112)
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
    routeModeControl = createButton(frame, modeLabel(ns.db.routeMode), 112, function(self)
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

  scrollBox = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
  scrollBox:SetPoint("TOPLEFT", 4, -4)
  scrollBox:SetPoint("BOTTOMRIGHT", -20, 4)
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
    local ok, err = Prices.SendShoppingList(ns.TITLE, missingShopping(current.result))
    ns.Print(ok and ("Shopping list \"" .. ns.TITLE .. "\" created in Auctionator.") or err)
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

  -- Background like Blizzard's panels.
  panelBg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
  panelBg:SetPoint("TOPLEFT", 2, -21)
  panelBg:SetPoint("BOTTOMRIGHT", -2, 2)
  panelBg:SetColorTexture(0.07, 0.06, 0.05, 0.96)

  header = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  header:SetPoint("TOPLEFT", 64, -32)
  skillText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  skillText:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -3)

  createTargetControls()

  -- Mining only: switch between the gathering guide and the smelting route.
  modeButton = createButton(frame, "Smelting route", 120, function()
    if current then
      gatherView[current.skillLine] = gatherView[current.skillLine] ~= "craft" and "craft" or nil
      Panel:Refresh()
    end
  end)
  modeButton:Hide()

  -- Leveling guides you make, import or share (GuidesUI.lua).
  guidesButton = createButton(frame, "Guides", 70, function()
    if ns.GuidesUI then
      ns.GuidesUI.Toggle()
    end
  end)
  guidesButton:SetSize(64, 20)
  placeDetachButton()
  modeButton:SetPoint("TOPRIGHT", -14, -32)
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

  routeButton = createButton(frame, "Route", 76, function() mode = "route"; Panel:Refresh() end)
  routeButton:SetPoint("TOPLEFT", 14, -126)
  shoppingButton = createButton(frame, "Shopping list", 96, function() mode = "shopping"; Panel:Refresh() end)
  shoppingButton:SetPoint("LEFT", routeButton, "RIGHT", 4, 0)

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
