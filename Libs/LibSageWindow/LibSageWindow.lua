--------------------------------------------------------------------------------
-- LibSageWindow: the window our trackers share. The game's own frame (bronze in
-- WoW Forever, metal on retail), see-through until you point at it, movable and
-- resizable. How to use it: README.md next to this file.
--------------------------------------------------------------------------------

local VERSION = 1

local lib = _G.LibSageWindow
if lib and lib.version >= VERSION then
  return
end
lib = lib or {}
_G.LibSageWindow = lib
lib.version = VERSION

lib.LEFT, lib.RIGHT, lib.TOP, lib.BOTTOM = 14, 12, 32, 38  -- room the frame and buttons take
lib.BRONZE = { 0.78, 0.58, 0.32 }

local FRAME_LAYOUT = "ButtonFrameTemplateNoPortrait"
local FADE_IN, FADE_OUT = 6, 1.5  -- opacity per second
local GEAR = "questlog-icon-setting"
local GRIP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"

-- settings (a table you own, read live):
--   opacity     0 to 100: the frame and background; text always stays solid
--   hoverSolid  solid while the mouse is over it
--   fadeDelay   seconds it stays solid after the mouse leaves
--   locked      can't be moved or resized
local function restingOpacity(settings)
  return math.max(0, math.min(100, settings.opacity or 100)) / 100
end

local methods = {}

local function setArtOpacity(window, alpha)
  window.opacity = alpha
  window.art:SetAlpha(alpha)
  -- Without the mouse-over there'd be no way to get faded buttons back.
  window.controls:SetAlpha(window.settings.hoverSolid and alpha or 1)
end

local function wantedOpacity(window)
  local settings = window.settings
  if window.busy then
    return 1
  elseif settings.hoverSolid then
    if window:IsMouseOver() then
      window.leftAt = GetTime()
      return 1
    elseif window.leftAt and GetTime() - window.leftAt < (settings.fadeDelay or 0) then
      return 1
    end
  end
  return restingOpacity(settings)
end

local function fade(window, elapsed)
  local wanted, now = wantedOpacity(window), window.opacity
  if now < wanted then
    setArtOpacity(window, math.min(wanted, now + elapsed * FADE_IN))
  elseif now > wanted then
    setArtOpacity(window, math.max(wanted, now - elapsed * FADE_OUT))
  end
end

-- Call after changing the settings.
function methods:ApplySettings()
  self.grip:SetShown(not self.settings.locked)
  setArtOpacity(self, wantedOpacity(self))
end

function methods:SetTitle(text)
  self.title:SetText(text)
end

local function savePlace(window)
  local place = window.place
  place.x, place.y = window:GetLeft(), window:GetTop()
  place.width, place.height = window:GetWidth(), window:GetHeight()
end

local function applyPlace(window)
  local place, options = window.place, window.options
  window:SetSize(
    math.max(options.minWidth, math.min(options.maxWidth, place.width or options.width)),
    math.max(options.minHeight, math.min(options.maxHeight, place.height or options.height)))
  window:ClearAllPoints()
  if place.x and place.y then
    window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", place.x, place.y)
  else
    window:SetPoint("RIGHT", UIParent, "RIGHT", -60, 0)
  end
end

-- Back to the size and position it started with.
function methods:ResetPlace()
  wipe(self.place)
  applyPlace(self)
end

local function startMoving(window)
  if not window.settings.locked then
    window.busy = true
    window:StartMoving()
  end
end

local function stopMoving(window)
  if window.busy then
    window.busy = false
    window.leftAt = GetTime()
    window:StopMovingOrSizing()
    window:SetUserPlaced(false)  -- we save the place, not the game
    savePlace(window)
  end
end

-- Lets the window be dragged by something on it that takes the mouse.
function methods:DragFrom(child)
  child:RegisterForDrag("LeftButton")
  child:SetScript("OnDragStart", function() startMoving(self) end)
  child:SetScript("OnDragStop", function() stopMoving(self) end)
end

-- A row of buttons along the bottom, sharing the width.
-- list = { { text =, tip =, onClick = }, ... }; returns the buttons.
function methods:SetButtons(list)
  local buttons = {}
  for index, info in ipairs(list) do
    local button = CreateFrame("Button", nil, self.controls, "UIPanelButtonTemplate")
    button:SetHeight(22)
    button:SetText(info.text)
    button:SetScript("OnClick", info.onClick)
    if info.tip then
      button:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:SetText(b:GetText())
        GameTooltip:AddLine(info.tip, 1, 1, 1, true)
        GameTooltip:Show()
      end)
      button:SetScript("OnLeave", GameTooltip_Hide)
    end
    buttons[index] = button
  end
  self.buttons = buttons
  self:LayoutButtons()
  return buttons
end

function methods:LayoutButtons()
  local buttons = self.buttons
  if not buttons then
    return
  end
  local gap = 3
  -- Room for the resize grip on the right, and the same on the left, where the
  -- frame's edge is 4 further in.
  local left, right = 30, 26
  local room = self:GetWidth() - left - right
  local width = (room - gap * (#buttons - 1)) / #buttons
  for index, button in ipairs(buttons) do
    button:SetWidth(width)
    button:SetPoint("BOTTOMLEFT", left + (index - 1) * (width + gap), 11)
  end
end

-- name: global frame name. options: title, width, height, minWidth, minHeight,
-- maxWidth, maxHeight, place (saved table for size and position), settings
-- (above), onLayout(window) called when its size changes, onClose(window) when
-- it's closed with its button, onSettings() for a gear next to that button.
-- Put your own things on window.content.
function lib:Create(name, options)
  local window = CreateFrame("Frame", name, UIParent)
  for key, method in pairs(methods) do
    window[key] = method
  end
  window.options, window.place, window.settings = options, options.place, options.settings
  window:Hide()
  window:SetFrameStrata("MEDIUM")
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:SetResizable(true)
  window:EnableMouse(true)
  window:SetResizeBounds(options.minWidth, options.minHeight, options.maxWidth, options.maxHeight)
  window:DragFrom(window)

  -- What fades: the background and the frame around it.
  local art = CreateFrame("Frame", nil, window)
  art:SetAllPoints()
  window.art = art
  local background = art:CreateTexture(nil, "BACKGROUND")
  background:SetPoint("TOPLEFT", 5, -3)
  background:SetPoint("BOTTOMRIGHT", -4, 3)
  background:SetColorTexture(0.055, 0.043, 0.035, 1)
  if NineSliceUtil and NineSliceUtil.GetLayout and NineSliceUtil.GetLayout(FRAME_LAYOUT) then
    local border = CreateFrame("Frame", nil, art)
    border:SetAllPoints()
    NineSliceUtil.ApplyLayoutByName(border, FRAME_LAYOUT)
  end

  local content = CreateFrame("Frame", nil, window)
  content:SetPoint("TOPLEFT", lib.LEFT, -lib.TOP)
  content:SetPoint("BOTTOMRIGHT", -lib.RIGHT, lib.BOTTOM)
  content:SetFrameLevel(art:GetFrameLevel() + 10)
  window.content = content

  -- Buttons fade along with the frame.
  local controls = CreateFrame("Frame", nil, window)
  controls:SetAllPoints()
  controls:SetFrameLevel(art:GetFrameLevel() + 20)
  window.controls = controls

  local titleHolder = CreateFrame("Frame", nil, window)
  titleHolder:SetAllPoints()
  titleHolder:SetFrameLevel(art:GetFrameLevel() + 15)
  window.title = titleHolder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  window.title:SetPoint("TOPLEFT", 50, -6)
  window.title:SetPoint("TOPRIGHT", -50, -6)
  window.title:SetWordWrap(false)
  window.title:SetText(options.title)

  local close = CreateFrame("Button", nil, controls, "UIPanelCloseButtonDefaultAnchors")
  close:SetScript("OnClick", function()
    window:Hide()
    if options.onClose then
      options.onClose(window)
    end
  end)

  if options.onSettings then
    local gear = CreateFrame("Button", nil, controls)
    gear:SetSize(16, 16)
    gear:SetPoint("TOPRIGHT", -32, -4)
    gear:SetNormalAtlas(GEAR)
    gear:SetHighlightAtlas(GEAR, "ADD")
    gear:SetScript("OnClick", options.onSettings)
    gear:SetScript("OnEnter", function(button)
      GameTooltip:SetOwner(button, "ANCHOR_TOP")
      GameTooltip:SetText("Settings")
      GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", GameTooltip_Hide)
    window.gear = gear
  end

  local grip = CreateFrame("Button", nil, controls)
  grip:SetSize(14, 14)
  grip:SetPoint("BOTTOMRIGHT", -7, 7)
  grip:SetNormalTexture(GRIP .. "Up")
  grip:SetHighlightTexture(GRIP .. "Highlight")
  grip:SetPushedTexture(GRIP .. "Down")
  grip:SetScript("OnMouseDown", function()
    if not window.settings.locked then
      window.busy = true
      window:StartSizing("BOTTOMRIGHT")
    end
  end)
  grip:SetScript("OnMouseUp", function() stopMoving(window) end)
  window.grip = grip

  window:SetScript("OnUpdate", fade)
  window:SetScript("OnSizeChanged", function()
    window:LayoutButtons()
    if options.onLayout then
      options.onLayout(window)
    end
  end)
  window:SetScript("OnShow", function()
    window.leftAt = nil
    window:ApplySettings()
  end)
  window:SetScript("OnHide", function() stopMoving(window) end)

  window.opacity = 1
  applyPlace(window)
  window:ApplySettings()
  return window
end
