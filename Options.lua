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

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

local function createPanel()
  panel = CreateFrame("Frame")
  panel.name = ns.TITLE

  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText(ns.TITLE)
  local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("ProfessionSage", "Version")
    or (GetAddOnMetadata and GetAddOnMetadata("ProfessionSage", "Version"))
  local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
  sub:SetText((version and ("Version " .. version .. ". ") or "") .. "These settings are shared by all your characters.")

  local general = heading(panel, "General", sub)
  local last = checkbox(panel, general, "minimapButton", "Show minimap button",
    "A button on the minimap: left-click opens the leveling guide, shift-click the farming tracker, right-click these settings. Drag it to move it.",
    function() Options.UpdateMinimapButton() end)
  last = checkbox(panel, last, "showRowProfit", "Show profit next to recipes",
    "Each recipe in the profession window shows what one craft earns or loses.",
    function() if ns.RefreshRows then ns.RefreshRows() end end)
  last = checkbox(panel, last, "nodeTooltips", "Show gathering skill in tooltips",
    "Herbs, ore veins and skinnable creatures show the skill they need and yours, colored for how likely a skill-up is.")
  last = checkbox(panel, last, "planPopup", "Open the materials popup when you're short",
    "When you choose how many of a recipe to make and don't have everything, a small window at the side of your screen lists what you still need.")

  local guide = heading(panel, "Leveling guide", last)
  last = checkbox(panel, guide, "onlyKnown", "Only recipes I know",
    "Routes only use recipes you've already learned.", refreshGuide)
  last = checkbox(panel, last, "useBags", "Count what I have",
    "The shopping list and costs leave out materials already in your bags and bank.", refreshGuide)

  local prices = heading(panel, "Prices", last)
  local cut = slider(panel, prices, "ahCut", "Auction house cut (%)",
    "The share of a sale the auction house keeps, used when working out what selling something brings back.",
    0, 20, function() ns.Fire("PRICES_CHANGED") end)

  local farming = heading(panel, "Farming tracker", cut, 24)
  local farmingNote = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  farmingNote:SetPoint("TOPLEFT", farming, "BOTTOMLEFT", 0, -6)
  farmingNote:SetWidth(520)
  farmingNote:SetJustifyH("LEFT")
  farmingNote:SetText("A small window that counts the coin and items you loot, what they're worth and your gold per hour. Also /sage session, or shift-click the minimap button.")
  local farmingButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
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
