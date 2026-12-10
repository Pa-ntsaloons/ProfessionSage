local _, ns = ...

--------------------------------------------------------------------------------
-- Farming tracker: a small window that counts what you loot (coin and items)
-- while a session runs, what it's worth, gold per hour and the skill-ups you
-- got. The session survives reloads; time logged out doesn't count.
--------------------------------------------------------------------------------

local Session = {}
ns.Session = Session

local WIDTH = 260
local ROW_HEIGHT = 17
local MAX_ROWS = 10
local LINE = 16

--------------------------------------------------------------------------------
-- Saved session: ns.char.session = { elapsed, startedAt, running, coin,
-- items = { [item] = { count, last } }, skills = { [name] = { from, to } } }
--------------------------------------------------------------------------------

local function data()
  local s = ns.char.session
  if type(s) ~= "table" then
    s = { elapsed = 0, running = false, coin = 0, items = {}, skills = {} }
    ns.char.session = s
  end
  return s
end

-- Seconds the session has been running.
function Session.Elapsed()
  local s = data()
  return s.elapsed + (s.startedAt and math.max(0, time() - s.startedAt) or 0)
end

function Session.IsRunning()
  return data().running
end

function Session.Start()
  local s = data()
  if not s.running then
    s.running = true
    s.startedAt = time()
  end
  Session.Refresh()
end

function Session.Pause()
  local s = data()
  if s.running then
    s.elapsed = Session.Elapsed()
    s.startedAt = nil
    s.running = false
  end
  Session.Refresh()
end

-- Clears everything counted; keeps running if it was.
function Session.Reset()
  local running = data().running
  ns.char.session = nil
  if running then
    Session.Start()
  end
  Session.Refresh()
end

-- Value of what was looted: coin, items, whether some items have no price.
function Session.Totals()
  local s = data()
  local value, unpriced = 0, false
  for item, entry in pairs(s.items) do
    local each = ns.Prices.Sell(item)
    if each then
      value = value + each * entry.count
    else
      unpriced = true
    end
  end
  return s.coin, value, unpriced
end

-- Copper per hour, or nil in the first minute (too jumpy to mean anything).
function Session.PerHour()
  local seconds = Session.Elapsed()
  if seconds < 60 then
    return nil
  end
  local coin, value = Session.Totals()
  return (coin + value) * 3600 / seconds
end

--------------------------------------------------------------------------------
-- Reading the loot messages. Patterns come from the game's own strings, so
-- they work in every language.
--------------------------------------------------------------------------------

local function toPattern(format)
  if type(format) ~= "string" then
    return nil
  end
  local p = format:gsub("%%%d?%$?s", "\001"):gsub("%%%d?%$?d", "\002")
  p = p:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
  p = p:gsub("\001", "(.+)"):gsub("\002", "(%%d+)")
  return "^" .. p .. "$"
end

local LOOT_MULTIPLE = toPattern(LOOT_ITEM_SELF_MULTIPLE)
local LOOT_SINGLE = toPattern(LOOT_ITEM_SELF)
local SKILL_UP = toPattern(SKILL_RANK_UP)
local COIN = {
  { toPattern(GOLD_AMOUNT), 10000 },
  { toPattern(SILVER_AMOUNT), 100 },
  { toPattern(COPPER_AMOUNT), 1 },
}
for _, unit in ipairs(COIN) do
  unit[1] = unit[1] and unit[1]:sub(2, -2)  -- found anywhere in the message
end

local refresh

local function onLoot(text)
  if not data().running or type(text) ~= "string" then
    return
  end
  local link, count
  if LOOT_MULTIPLE then
    link, count = text:match(LOOT_MULTIPLE)
  end
  if not link and LOOT_SINGLE then
    link = text:match(LOOT_SINGLE)
    count = 1
  end
  local item = link and tonumber(link:match("item:(%d+)"))
  if not item then
    return
  end
  local items = data().items
  local entry = items[item] or { count = 0 }
  entry.count = entry.count + (tonumber(count) or 1)
  entry.last = time()
  items[item] = entry
  refresh()
end

local function onMoney(text)
  if not data().running or type(text) ~= "string" then
    return
  end
  local copper = 0
  for _, unit in ipairs(COIN) do
    local amount = unit[1] and text:match(unit[1])
    if amount then
      copper = copper + tonumber(amount) * unit[2]
    end
  end
  if copper > 0 then
    data().coin = data().coin + copper
    refresh()
  end
end

local function onSkill(text)
  if not data().running or not SKILL_UP or type(text) ~= "string" then
    return
  end
  local name, level = text:match(SKILL_UP)
  level = tonumber(level)
  if not name or not level then
    return
  end
  local skills = data().skills
  local entry = skills[name] or { from = level - 1 }
  entry.to = level
  skills[name] = entry
  refresh()
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------

local frame = CreateFrame("Frame", "ProfessionSageSession", UIParent, "BackdropTemplate")
frame:SetSize(WIDTH, 140)
frame:SetFrameStrata("MEDIUM")
frame:SetToplevel(true)
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetBackdrop({
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 14,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
frame:SetBackdropColor(0.05, 0.05, 0.05, 0.88)
frame:SetBackdropBorderColor(0.6, 0.5, 0.3, 1)
frame:Hide()

frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local point, _, _, x, y = self:GetPoint(1)
  ns.db.sessionPos = { point = point, x = x, y = y }
end)
frame:SetScript("OnShow", function()
  ns.char.sessionShown = true
  Session.Refresh()
end)
frame:SetScript("OnHide", function()
  ns.char.sessionShown = false
end)

local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
title:SetPoint("TOPLEFT", 10, -9)
title:SetText("Farming session")

local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
close:SetSize(22, 22)
close:SetPoint("TOPRIGHT", -2, -2)

-- A label on the left and a value on the right, one line.
local function pair(font)
  local label = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  label:SetJustifyH("LEFT")
  local value = frame:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
  value:SetJustifyH("RIGHT")
  return { label = label, value = value }
end

local lines = {
  time = pair("GameFontHighlight"),
  perHour = pair("GameFontHighlightLarge"),
  coin = pair(),
  items = pair(),
  total = pair(),
}
lines.time.label:SetText("Time")
lines.perHour.label:SetText("Gold per hour")
lines.coin.label:SetText("Coin looted")
lines.total.label:SetText("Total")

local skillsText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
skillsText:SetJustifyH("LEFT")
skillsText:SetWidth(WIDTH - 20)

local listTitle = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
listTitle:SetText("Looted recently")

local footer = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
footer:SetJustifyH("LEFT")

local startButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
startButton:SetSize(80, 20)
startButton:SetPoint("BOTTOMLEFT", 8, 7)
startButton:SetScript("OnClick", function()
  if Session.IsRunning() then
    Session.Pause()
  else
    Session.Start()
  end
end)

local resetButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
resetButton:SetSize(80, 20)
resetButton:SetPoint("LEFT", startButton, "RIGHT", 4, 0)
resetButton:SetText("Reset")
resetButton:SetScript("OnClick", function()
  Session.Reset()
end)
resetButton:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText("Reset")
  GameTooltip:AddLine("Clears the time and everything counted, and starts again.", 1, 1, 1, true)
  GameTooltip:Show()
end)
resetButton:SetScript("OnLeave", GameTooltip_Hide)

local rows = {}

local function getRow(index)
  local row = rows[index]
  if row then
    return row
  end
  row = CreateFrame("Frame", nil, frame)
  row:SetSize(WIDTH - 20, ROW_HEIGHT)
  row:EnableMouse(true)

  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(14, 14)
  row.icon:SetPoint("LEFT")

  row.value = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  row.value:SetPoint("RIGHT")
  row.value:SetJustifyH("RIGHT")

  row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
  row.name:SetPoint("RIGHT", row.value, "LEFT", -6, 0)
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)

  row:SetScript("OnEnter", function(self)
    if not self.item then
      return
    end
    local entry = data().items[self.item]
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetItemByID(self.item)
    if entry then
      ns.TooltipHeading(GameTooltip, "This session")
      ns.TooltipPair(GameTooltip, "Looted", tostring(entry.count))
      local seconds = Session.Elapsed()
      if seconds >= 60 then
        ns.TooltipPair(GameTooltip, "Per hour", string.format("%.0f", entry.count * 3600 / seconds))
      end
      local each, source = ns.Prices.Sell(self.item)
      if each then
        ns.TooltipPair(GameTooltip, "Sells for", ns.Money(each) .. (source == "vendor" and " (vendor)" or " (auction)"))
        ns.TooltipPair(GameTooltip, "Worth", ns.Money(each * entry.count))
      else
        GameTooltip:AddLine("No price known: scan the auction house with Auctionator.", 0.6, 0.6, 0.6, true)
      end
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", GameTooltip_Hide)

  rows[index] = row
  return row
end

local function clock(seconds)
  seconds = math.floor(seconds)
  return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

local function placePair(p, y)
  p.label:ClearAllPoints()
  p.label:SetPoint("TOPLEFT", 10, y)
  p.value:ClearAllPoints()
  p.value:SetPoint("TOPRIGHT", -10, y)
  p.label:Show()
  p.value:Show()
end

local function updateTime()
  local s = data()
  local status = s.running and "" or " |cffa0a0a0(paused)|r"
  lines.time.value:SetText(clock(Session.Elapsed()) .. status)
  local perHour = Session.PerHour()
  lines.perHour.value:SetText(perHour and ns.Money(perHour) or "|cff808080-|r")
end

function Session.Refresh()
  if not frame:IsShown() or not ns.char then
    return
  end
  local s = data()
  startButton:SetText(s.running and "Pause" or (Session.Elapsed() > 0 and "Resume" or "Start"))

  local coin, value, unpriced = Session.Totals()
  local distinct, looted = 0, 0
  local list = {}
  for item, entry in pairs(s.items) do
    distinct = distinct + 1
    looted = looted + entry.count
    table.insert(list, { item = item, count = entry.count, last = entry.last or 0 })
  end
  table.sort(list, function(a, b)
    if a.last ~= b.last then
      return a.last > b.last
    end
    return a.item < b.item
  end)

  lines.coin.value:SetText(ns.Money(coin))
  lines.items.label:SetText(string.format("Items (%d)", looted))
  lines.items.value:SetText(ns.Money(value) .. (unpriced and " |cff808080+?|r" or ""))
  lines.total.value:SetText(ns.Money(coin + value))
  updateTime()

  local y = -30
  placePair(lines.time, y)
  y = y - LINE - 2
  placePair(lines.perHour, y - 2)
  y = y - LINE - 8
  placePair(lines.coin, y)
  y = y - LINE + 2
  placePair(lines.items, y)
  y = y - LINE + 2
  placePair(lines.total, y)
  y = y - LINE

  local skills = {}
  for name, entry in pairs(s.skills) do
    table.insert(skills, string.format("%s |cff40c040+%d|r (%d)", name, entry.to - entry.from, entry.to))
  end
  table.sort(skills)
  if #skills > 0 then
    skillsText:ClearAllPoints()
    skillsText:SetPoint("TOPLEFT", 10, y)
    skillsText:SetText("|cffffd100Skill-ups:|r " .. table.concat(skills, ", "))
    skillsText:Show()
    y = y - skillsText:GetStringHeight() - 4
  else
    skillsText:Hide()
  end

  for _, row in ipairs(rows) do
    row:Hide()
  end
  y = y - 4
  listTitle:ClearAllPoints()
  listTitle:SetPoint("TOPLEFT", 10, y)
  y = y - LINE
  if #list == 0 then
    listTitle:SetText(s.running and "Loot something and it shows up here." or "Press Start, then go loot something.")
    listTitle:SetTextColor(0.6, 0.6, 0.6)
  else
    listTitle:SetText("Looted recently")
    listTitle:SetTextColor(1, 0.82, 0)
    for index = 1, math.min(#list, MAX_ROWS) do
      local entry = list[index]
      local row = getRow(index)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 10, y)
      local name, icon = ns.ItemLabel(entry.item)
      local each = ns.Prices.Sell(entry.item)
      row.item = entry.item
      row.icon:SetTexture(icon or 134400)
      row.name:SetText(string.format("%dx %s", entry.count, name))
      row.value:SetText(each and ns.Money(each * entry.count) or "|cff808080?|r")
      row:Show()
      y = y - ROW_HEIGHT
    end
  end

  if distinct > MAX_ROWS then
    footer:ClearAllPoints()
    footer:SetPoint("TOPLEFT", 10, y - 2)
    footer:SetText(string.format("and %d more", distinct - MAX_ROWS))
    footer:Show()
    y = y - LINE
  else
    footer:Hide()
  end

  frame:SetHeight(-y + 36)
end

refresh = ns.Debounce(function() Session.Refresh() end, 0.2)

-- The clock ticks once a second while the window is open.
local tick = 0
frame:SetScript("OnUpdate", function(_, elapsed)
  tick = tick + elapsed
  if tick >= 1 then
    tick = 0
    updateTime()
  end
end)

function Session.Toggle()
  if frame:IsShown() then
    frame:Hide()
  else
    -- Opening it with nothing counted yet starts a session.
    local s = data()
    if not s.running and Session.Elapsed() == 0 then
      Session.Start()
    end
    frame:Show()
  end
end

--------------------------------------------------------------------------------

ns.On("CHAT_MSG_LOOT", onLoot)
ns.On("CHAT_MSG_MONEY", onMoney)
ns.On("CHAT_MSG_SKILL", onSkill)
ns.Listen("ITEM_INFO", refresh)
ns.Listen("PRICES_CHANGED", refresh)

-- Time logged out (or reloading) doesn't count.
ns.On("PLAYER_LOGOUT", function()
  if ns.char and type(ns.char.session) == "table" and ns.char.session.startedAt then
    local s = ns.char.session
    s.elapsed = Session.Elapsed()
    s.startedAt = nil
  end
end)

ns.Listen("LOGIN", function()
  local s = data()
  if s.running then
    s.startedAt = time()
  end
  local saved = ns.db.sessionPos or {}
  frame:ClearAllPoints()
  frame:SetPoint(saved.point or "RIGHT", UIParent, saved.point or "RIGHT", saved.x or -60, saved.y or -80)
  if ns.char.sessionShown then
    frame:Show()
  end
end)
