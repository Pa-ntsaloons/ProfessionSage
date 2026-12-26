local _, ns = ...

--------------------------------------------------------------------------------
-- Settings page (Options > AddOns > Profession Sage) and the minimap button.
--------------------------------------------------------------------------------

local Options = {}
ns.Options = Options

local ICON = "Interface\\Icons\\INV_Misc_Book_09"
local DEFAULT_ANGLE = 200  -- left of the minimap, a little down

local panel, category, minimapButton
local refreshers = {}  -- functions that put each control back to the saved value

local function refreshGuide()
  if ns.Panel and ns.Panel.Refresh then
    ns.Panel:Refresh()
  end
end

--------------------------------------------------------------------------------
-- Controls
--------------------------------------------------------------------------------

local function addTooltip(widget, title, text)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    GameTooltip:AddLine(text, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", GameTooltip_Hide)
end

local function heading(parent, text, anchor, gap)
  local label = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  label:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(gap or 20))
  label:SetText(text)
  return label
end

-- A checkbox for ns.db[key]; onChange runs after the value is saved.
local function checkbox(parent, anchor, key, label, tip, onChange)
  local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  check:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor.isCheck and 0 or -2, anchor.isCheck and -2 or -8)
  check.isCheck = true
  local text = check.text or check.Text
  if text then
    text:SetFontObject("GameFontHighlight")
    text:SetText(label)
  end
  addTooltip(check, label, tip)
  check:SetScript("OnClick", function(self)
    ns.db[key] = self:GetChecked() and true or false
    if onChange then
      onChange(ns.db[key])
    end
  end)
  table.insert(refreshers, function() check:SetChecked(ns.db[key] and true or false) end)
  return check
end

-- A slider with a box you can type in, for ns.db[key].
local function slider(parent, anchor, key, label, tip, low, high, onChange)
  local title = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor.isCheck and 4 or 0, -14)
  title:SetText(label)

  local bar = CreateFrame("Slider", nil, parent, "BackdropTemplate")
  bar:SetOrientation("HORIZONTAL")
  bar:SetSize(200, 17)
  bar:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
  bar:SetBackdrop({
    bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
    edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
    tile = true, tileSize = 8, edgeSize = 8,
    insets = { left = 3, right = 3, top = 6, bottom = 6 },
  })
  bar:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  bar:SetMinMaxValues(low, high)
  bar:SetValueStep(1)
  bar:SetObeyStepOnDrag(true)
  addTooltip(bar, label, tip)

  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(36, 20)
  box:SetPoint("LEFT", bar, "RIGHT", 14, 0)
  box:SetAutoFocus(false)
  box:SetNumeric(true)
  box:SetMaxLetters(2)
  box:SetJustifyH("CENTER")

  local function save(value)
    value = math.max(low, math.min(high, math.floor(value + 0.5)))
    if ns.db[key] ~= value then
      ns.db[key] = value
      if onChange then
        onChange(value)
      end
    end
    box:SetText(tostring(value))
  end
  bar:SetScript("OnValueChanged", function(_, value, byUser)
    if byUser ~= false then
      save(value)
    end
  end)
  box:SetScript("OnEnterPressed", function(self)
    local value = tonumber(self:GetText())
    if value then
      bar:SetValue(value)
      save(value)
    end
    self:ClearFocus()
  end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  table.insert(refreshers, function()
    bar:SetValue(ns.db[key] or low)
    box:SetText(tostring(ns.db[key] or low))
  end)
  bar.isCheck = false
  return bar
end

-- Where auction prices come from, with what that means right now under it.
-- Returns the text, to put the next control under.
local function priceSource(parent, anchor)
  local title = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -14)
  title:SetText("Auction prices from")

  local status = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  status:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
  status:SetWidth(520)
  status:SetJustifyH("LEFT")
  status:SetTextColor(0.7, 0.7, 0.7)
  local function showStatus()
    status:SetText("Now using: " .. ns.Prices.Source().label .. ". " .. ns.Prices.SourceText())
  end

  -- Every source there is, our own scanner first.
  local choices = { { key = "auto", label = "Automatic" } }
  for _, source in ipairs(ns.Prices.SOURCES) do
    table.insert(choices, source.key == "builtin" and 2 or #choices + 1, source)
  end
  local function label(choice)
    return choice.label .. ((not choice.installed or choice.installed()) and "" or " (not installed)")
  end
  local function choose(key)
    ns.Prices.SetSource(key)
    showStatus()
  end
  local tip = "Automatic uses Auction Sage, Auctionator or TradeSkillMaster when you have one of them (in that order), and the built-in scanner when you don't. "
    .. "For the built-in scanner, open the auction house and click Scan prices at the top."

  local ok, dropdown = false, nil
  if MenuUtil then
    ok, dropdown = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  end
  if ok and dropdown then
    dropdown:SetupMenu(function(_, root)
      for _, choice in ipairs(choices) do
        local radio = root:CreateRadio(label(choice), function() return ns.db.priceSource == choice.key end,
          function() choose(choice.key) end)
        if choice.installed and not choice.installed() and radio.SetEnabled then
          radio:SetEnabled(false)
        end
      end
    end)
    table.insert(refreshers, function() dropdown:GenerateMenu() end)
  else
    -- No dropdowns in this client: each click picks the next one installed.
    dropdown = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    dropdown:SetHeight(22)
    local function current()
      for index, choice in ipairs(choices) do
        if choice.key == ns.db.priceSource then
          return index
        end
      end
      return 1
    end
    local function showChoice() dropdown:SetText(label(choices[current()])) end
    dropdown:SetScript("OnClick", function()
      local index = current()
      repeat
        index = index % #choices + 1
      until not choices[index].installed or choices[index].installed()
      choose(choices[index].key)
      showChoice()
    end)
    table.insert(refreshers, showChoice)
  end
  dropdown:SetWidth(200)
  dropdown:SetPoint("LEFT", title, "RIGHT", 14, 0)
  dropdown:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Auction prices from")
    GameTooltip:AddLine(tip, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  dropdown:HookScript("OnLeave", GameTooltip_Hide)

  table.insert(refreshers, showStatus)
  ns.Listen("PRICES_CHANGED", function()
    if panel:IsVisible() then
      showStatus()
    end
  end)
  return status
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

local function createPanel()
  panel = CreateFrame("Frame")
  panel.name = ns.TITLE

  -- It all sits on a page that scrolls, for small windows.
  local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 0, -4)
  scroll:SetPoint("BOTTOMRIGHT", -28, 4)
  local page = CreateFrame("Frame", nil, scroll)
  page:SetSize(600, 750)
  scroll:SetScrollChild(page)

  local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText(ns.TITLE)
  local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("ProfessionSage", "Version")
    or (GetAddOnMetadata and GetAddOnMetadata("ProfessionSage", "Version"))
  local sub = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
  sub:SetText((version and ("Version " .. version .. ". ") or "") .. "These settings are shared by all your characters.")

  local general = heading(page, "General", sub)
  local last = checkbox(page, general, "minimapButton", "Show minimap button",
    "A button on the minimap: left-click opens the leveling guide, shift-click the farming tracker, right-click these settings. Drag it to move it.",
    function() Options.UpdateMinimapButton() end)
  last = checkbox(page, last, "showRowProfit", "Show profit next to recipes",
    "Each recipe in the profession window shows what one craft earns or loses.",
    function() if ns.RefreshRows then ns.RefreshRows() end end)
  last = checkbox(page, last, "nodeTooltips", "Show gathering skill in tooltips",
    "Herbs, ore veins and skinnable creatures show the skill they need and yours, colored for how likely a skill-up is.")
  last = checkbox(page, last, "planPopup", "Open the materials popup when you're short",
    "When you choose how many of a recipe to make and don't have everything, a small window at the side of your screen lists what you still need.")

  local guide = heading(page, "Leveling guide", last)
  last = checkbox(page, guide, "onlyKnown", "Only recipes I know",
    "Routes only use recipes you've already learned.", refreshGuide)
  last = checkbox(page, last, "useBags", "Count what I have",
    "The shopping list and costs leave out materials already in your bags and bank.", refreshGuide)
  last = checkbox(page, last, "panelLeft", "Attach to the left side",
    "Puts the guide on the left of the profession window instead of the right. The arrow in the guide's title bar does the same.",
    function(on) ns.Panel:SetSide(on) end)

  local prices = heading(page, "Prices", last)
  local source = priceSource(page, prices)
  local sound = checkbox(page, source, "scanSound", "Play a sound when a scan finishes",
    "For the built-in scanner, so you can look away while it runs. Turning this on plays the sound once.",
    function(on) if on then ns.Prices.PlayScanSound() end end)
  local cut = slider(page, sound, "ahCut", "Auction house cut (%)",
    "The share of a sale the auction house keeps, used when working out what selling something brings back.",
    0, 20, function() ns.Fire("PRICES_CHANGED") end)

  local farming = heading(page, "Farming tracker", cut, 24)
  local farmingNote = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  farmingNote:SetPoint("TOPLEFT", farming, "BOTTOMLEFT", 0, -6)
  farmingNote:SetWidth(520)
  farmingNote:SetJustifyH("LEFT")
  farmingNote:SetText("A small window that counts the coin and items you loot, what they're worth and your gold per hour. Also /farm, or shift-click the minimap button. "
    .. (ns.Session.IsStandalone() and "Farming Sage is installed and runs it, with its own settings." or "Its look is under Farming tracker in the list on the left."))
  local farmingButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
  farmingButton:SetSize(180, 22)
  farmingButton:SetPoint("TOPLEFT", farmingNote, "BOTTOMLEFT", 0, -8)
  farmingButton:SetText("Show farming tracker")
  farmingButton:SetScript("OnClick", function() ns.Session.Toggle() end)

  panel:SetScript("OnShow", function()
    for _, refresh in ipairs(refreshers) do
      refresh()
    end
  end)

  if Settings and Settings.RegisterCanvasLayoutCategory then
    category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    ns.Session.AddSettings(category)
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
  end
end

function Options.Open()
  if category and Settings and Settings.OpenToCategory then
    Settings.OpenToCategory(category:GetID())
  elseif InterfaceOptionsFrame_OpenToCategory and panel then
    InterfaceOptionsFrame_OpenToCategory(panel)
    InterfaceOptionsFrame_OpenToCategory(panel)  -- the first call can land on the wrong page
  end
end

--------------------------------------------------------------------------------
-- Minimap button
--------------------------------------------------------------------------------

local function placeMinimapButton()
  local angle = math.rad(ns.db.minimapAngle or DEFAULT_ANGLE)
  local radiusX = Minimap:GetWidth() / 2 + 5
  local radiusY = Minimap:GetHeight() / 2 + 5
  minimapButton:ClearAllPoints()
  minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radiusX, math.sin(angle) * radiusY)
end

local function followCursor()
  local centerX, centerY = Minimap:GetCenter()
  local scale = Minimap:GetEffectiveScale()
  local cursorX, cursorY = GetCursorPosition()
  ns.db.minimapAngle = math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX)) % 360
  placeMinimapButton()
end

local function createMinimapButton()
  local button = CreateFrame("Button", "ProfessionSageMinimapButton", Minimap)
  button:SetSize(31, 31)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local background = button:CreateTexture(nil, "BACKGROUND")
  background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  background:SetSize(20, 20)
  background:SetPoint("TOPLEFT", 7, -5)

  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(ICON)
  icon:SetSize(17, 17)
  icon:SetPoint("TOPLEFT", 7, -6)

  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")

  button:SetScript("OnClick", function(_, mouseButton)
    if mouseButton == "RightButton" then
      Options.Open()
    elseif IsShiftKeyDown() and ns.Session then
      ns.Session.Toggle()
    elseif ns.OpenGuide then
      ns.OpenGuide()
    end
  end)
  button:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", followCursor)
    GameTooltip:Hide()
  end)
  button:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
  end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(ns.TITLE)
    GameTooltip:AddLine("|cffffff00Left-click|r to open the leveling guide", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("|cffffff00Shift-click|r for the farming tracker", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("|cffffff00Right-click|r for settings", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("|cffffff00Drag|r to move this button", 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", GameTooltip_Hide)
  button:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 8, -7) end)
  button:SetScript("OnMouseUp", function() icon:SetPoint("TOPLEFT", 7, -6) end)

  minimapButton = button
  placeMinimapButton()
end

function Options.UpdateMinimapButton()
  if ns.db.minimapButton and not minimapButton then
    createMinimapButton()
  end
  if minimapButton then
    minimapButton:SetShown(ns.db.minimapButton and true or false)
  end
end

ns.Listen("LOGIN", function()
  ns.SafeCall("options", createPanel)
  ns.SafeCall("minimap button", Options.UpdateMinimapButton)
end)
