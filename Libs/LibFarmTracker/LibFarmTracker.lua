--------------------------------------------------------------------------------
-- LibFarmTracker: counts what you loot while a session runs (coin, items,
-- skill-ups), what it's worth and gold per hour, and shows it in a window.
-- When several addons include this file the newest copy runs, with one session
-- and one window for all of them. Farming Sage's copy always runs when that's
-- installed. Needs LibSageWindow and LibAHPrices. How to use it: README.md next
-- to this file.
--------------------------------------------------------------------------------

local VERSION = 4

local lib = _G.LibFarmTracker
if lib and lib.version >= VERSION then
  return
end
lib = lib or {}
_G.LibFarmTracker = lib
lib.version = VERSION

-- Tells this copy from one that replaces it later.
local COPY = {}
lib.copy = COPY

lib.frame = lib.frame or CreateFrame("Frame")
lib.charStores = lib.charStores or {}        -- the saved tables of every addon using this
lib.accountStores = lib.accountStores or {}

local DEFAULTS = {
  opacity = 75,          -- of the window's frame and background, in percent
  hoverSolid = true,     -- solid while the mouse is over it
  fadeDelay = 3,         -- seconds before it fades back
  locked = false,        -- can't be moved or resized
  pauseAway = true,      -- pauses while you're marked as away (AFK)
  sort = "recent",       -- the list: "recent" or "value" first
  priceSource = "auto",  -- a key of SOURCES, or "auto"
  ahCut = 5,             -- percent the auction house keeps
}

local ROW_HEIGHT = 18
local LINE = 17
local MIN_SECONDS = 60   -- no gold per hour before this: too jumpy to mean anything

local window
local refresh, checkAway

--------------------------------------------------------------------------------
-- Saved data. Every addon passes its own tables, and the newest is used:
--   session  = { elapsed, startedAt, running, away (paused as you're AFK), coin, shown, updated,
--                items = { [item] = { count, last, link } },
--                skills = { [name] = { from, to } } }   (per character)
--   settings = DEFAULTS plus place = { x, y, width, height }, updated
-- The addons then all hold the same table, so each saves a full copy.
--------------------------------------------------------------------------------

local function touch(t)
  t.updated = time()
end

local function validSession(s)
  s = type(s) == "table" and s or {}
  s.elapsed, s.coin = tonumber(s.elapsed) or 0, tonumber(s.coin) or 0
  s.items = type(s.items) == "table" and s.items or {}
  s.skills = type(s.skills) == "table" and s.skills or {}
  s.running = s.running and true or false
  s.away = not s.running and s.away == true or nil
  s.startedAt = s.running and time() or nil  -- the time logged out doesn't count
  return s
end

local function newer(a, b)
  local first, second = a.updated or 0, b.updated or 0
  if first ~= second then
    return first > second
  end
  return (a.elapsed or 0) >= (b.elapsed or 0)
end

local function share(stores, key, value)
  for _, store in ipairs(stores) do
    store[key] = value
  end
end

-- Call at PLAYER_LOGIN. account and character: tables in your saved variables;
-- the library keeps `farmSettings` and `session` there.
function lib:Register(account, character)
  local settings = type(account.farmSettings) == "table" and account.farmSettings or {}
  if self.settings and newer(self.settings, settings) then
    settings = self.settings
  end
  for key, default in pairs(DEFAULTS) do
    if type(settings[key]) ~= type(default) then
      settings[key] = default
    end
  end
  settings.place = type(settings.place) == "table" and settings.place or {}
  self.settings = settings
  table.insert(self.accountStores, account)
  share(self.accountStores, "farmSettings", settings)

  local session = validSession(character.session)
  if self.session and newer(self.session, session) then
    session = self.session
  end
  self.session = session
  table.insert(self.charStores, character)
  share(self.charStores, "session", session)

  if not self.ready then
    self.ready = true
    -- Wait for the other addons to register.
    C_Timer.After(0, function()
      lib:UpdateSource()
      checkAway()
      if lib.session.shown then
        lib:Show()
      end
    end)
  end
end

--------------------------------------------------------------------------------
-- The clock
--------------------------------------------------------------------------------

-- Seconds the session has been running.
function lib:Elapsed()
  local s = self.session
  return s.elapsed + (s.startedAt and math.max(0, time() - s.startedAt) or 0)
end

function lib:IsRunning()
  return self.session.running
end

function lib:Start()
  local s = self.session
  s.away = nil
  if not s.running then
    s.running = true
    s.startedAt = time()
    touch(s)
  end
  self:Refresh()
end

function lib:Pause()
  local s = self.session
  s.away = nil
  if s.running then
    s.elapsed = self:Elapsed()
    s.startedAt = nil
    s.running = false
    touch(s)
  end
  self:Refresh()
end

-- Pauses when you go AFK and carries on when you're back. A session you paused
-- yourself stays paused.
checkAway = function()
  local s = lib.session
  local away = UnitIsAFK("player")
  if issecretvalue and issecretvalue(away) then
    return
  end
  if away and s.running and lib.settings.pauseAway then
    lib:Pause()
    s.away = true
    lib:Refresh()
  elseif not away and s.away then
    lib:Start()
  end
end

-- Clears everything counted; keeps running if it was.
function lib:Reset()
  local s = self.session
  s.elapsed, s.coin = 0, 0
  s.startedAt = s.running and time() or nil
  wipe(s.items)
  wipe(s.skills)
  touch(s)
  self:Refresh()
end

StaticPopupDialogs.LIBFARMTRACKER_RESET = {
  text = "Reset the farming session?\nThis clears the time and everything counted.",
  button1 = YES, button2 = NO,
  OnAccept = function() lib:Reset() end,
  timeout = 0, whileDead = true, hideOnEscape = true,
  preferredIndex = 3,  -- keeps clear of the game's own popups
}

-- Resets after asking, unless there's nothing to lose.
function lib:AskReset()
  local s = self.session
  if self:Elapsed() == 0 and s.coin == 0 and not next(s.items) and not next(s.skills) then
    return self:Reset()
  end
  StaticPopup_Show("LIBFARMTRACKER_RESET")
end

--------------------------------------------------------------------------------
-- What items sell for
--------------------------------------------------------------------------------

local getItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local getItemIcon = C_Item and C_Item.GetItemIconByID or GetItemIcon

local CALLER = "LibFarmTracker"
-- The cheapest listed now, else what it usually goes for.
local TSM_PRICE = "first(DBMinBuyout, DBMarket, DBRegionMarketAvg)"

local function auctionator()
  return Auctionator and Auctionator.API and Auctionator.API.v1
end

lib.SOURCES = {
  {
    key = "auctionsage", label = "Auction Sage",
    installed = function()
      return AuctionSageAPI ~= nil and type(AuctionSageAPI.GetPrice) == "function"
    end,
    price = function(item)
      return AuctionSageAPI.GetPrice(item)
    end,
  },
  {
    key = "auctionator", label = "Auctionator",
    installed = function()
      local v1 = auctionator()
      return v1 ~= nil and type(v1.GetAuctionPriceByItemID) == "function"
    end,
    price = function(item, link)
      local v1 = auctionator()
      -- Gear has a price per item level, which only the link tells.
      if link and v1.GetAuctionPriceByItemLink then
        local ok, price = pcall(v1.GetAuctionPriceByItemLink, CALLER, link)
        if ok and price then
          return price
        end
      end
      return v1.GetAuctionPriceByItemID(CALLER, item)
    end,
  },
  {
    key = "tsm", label = "TradeSkillMaster",
    installed = function()
      return TSM_API ~= nil and type(TSM_API.GetCustomPriceValue) == "function"
    end,
    price = function(item)
      return (TSM_API.GetCustomPriceValue(TSM_PRICE, "i:" .. item))
    end,
  },
  {
    key = "builtin", label = "Built-in scanner",
    installed = function() return true end,
    price = function(item)
      return (LibAHPrices:GetPrice(item))
    end,
  },
}

-- The chosen source when it's installed, else the first that is.
function lib:Source()
  local first
  for _, source in ipairs(self.SOURCES) do
    if source.installed() then
      if source.key == self.settings.priceSource then
        return source
      end
      first = first or source
    end
  end
  return first
end

-- The auction house button is only there when our own scanner is used.
function lib:UpdateSource()
  LibAHPrices:SetScanButtonShown("Farming tracker", self:Source().key == "builtin")
  refresh()
end

local function priceFrom(source, item, link)
  local ok, price = pcall(source.price, item, link)
  if ok and type(price) == "number" and price > 0 then
    return price
  end
end

-- Auction price from the source in use, else the next one that has a price
-- (Auctionator may never have seen an item that a scan of our own did).
function lib:AuctionPrice(item, link)
  local main = self:Source()
  local price = priceFrom(main, item, link)
  if price then
    return price
  end
  for _, source in ipairs(self.SOURCES) do
    if source ~= main and source.installed() then
      price = priceFrom(source, item, link)
      if price then
        return price
      end
    end
  end
end

-- What one sells for: copper and "auction" (after the cut) or "vendor", the
-- better of the two. nil and "unsellable" when nobody takes it, nil when unknown.
function lib:Sell(item, link)
  local vendor, _, _, bind = select(11, getItemInfo(link or item))
  local soulbound = bind == 1 or bind == 4  -- on pickup, or a quest item
  local auction = not soulbound and self:AuctionPrice(item, link)
  if auction then
    auction = auction * (1 - self.settings.ahCut / 100)
  end
  if vendor and vendor > 0 and (not auction or vendor > auction) then
    return vendor, "vendor"
  elseif auction then
    return auction, "auction"
  end
  return nil, soulbound and "unsellable" or nil
end

-- Coin looted, value of the items, how many items that is, and how many of
-- them have no known price.
function lib:Totals()
  local value, count, unpriced = 0, 0, 0
  for item, entry in pairs(self.session.items) do
    local each, how = self:Sell(item, entry.link)
    count = count + entry.count
    if each then
      value = value + each * entry.count
    elseif how ~= "unsellable" then
      unpriced = unpriced + entry.count
    end
  end
  return self.session.coin, value, count, unpriced
end

-- Copper per hour, or nil in the first minute.
function lib:PerHour()
  local seconds = self:Elapsed()
  if seconds < MIN_SECONDS then
    return nil
  end
  local coin, value = self:Totals()
  return (coin + value) * 3600 / seconds
end

--------------------------------------------------------------------------------
-- Reading the loot messages. Patterns come from the game's own strings, so
-- they work in every language.
--------------------------------------------------------------------------------

local function toPattern(format, anywhere)
  if type(format) ~= "string" then
    return nil
  end
  local p = format:gsub("%%%d?%$?s", "\001"):gsub("%%%d?%$?d", "\002")
  p = p:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
  p = p:gsub("\001", "(.+)"):gsub("\002", "(%%d+)")
  return anywhere and p or "^" .. p .. "$"
end

local LOOT_MULTIPLE = toPattern(LOOT_ITEM_SELF_MULTIPLE)
local LOOT_SINGLE = toPattern(LOOT_ITEM_SELF)
local SKILL_UP = toPattern(SKILL_RANK_UP)
local COIN = {
  { toPattern(GOLD_AMOUNT, true), 10000 },
  { toPattern(SILVER_AMOUNT, true), 100 },
  { toPattern(COPPER_AMOUNT, true), 1 },
}

-- Each returns true when it counted something.
local readers = {}

function readers.CHAT_MSG_LOOT(text)
  local link, count
  if LOOT_MULTIPLE then
    link, count = text:match(LOOT_MULTIPLE)
  end
  if not link and LOOT_SINGLE then
    link, count = text:match(LOOT_SINGLE), 1
  end
  local item = link and tonumber(link:match("item:(%d+)"))
  if not item then
    return false
  end
  local items = lib.session.items
  local entry = items[item] or { count = 0 }
  entry.count = entry.count + (tonumber(count) or 1)
  entry.last = time()
  entry.link = link
  items[item] = entry
  return true
end

function readers.CHAT_MSG_MONEY(text)
  local copper = 0
  for _, unit in ipairs(COIN) do
    local amount = unit[1] and text:match(unit[1])
    if amount then
      copper = copper + tonumber(amount) * unit[2]
    end
  end
  lib.session.coin = lib.session.coin + copper
  return copper > 0
end

function readers.CHAT_MSG_SKILL(text)
  local name, level
  if SKILL_UP then
    name, level = text:match(SKILL_UP)
    level = tonumber(level)
  end
  if not name or not level then
    return false
  end
  local skills = lib.session.skills
  local entry = skills[name] or { from = level - 1 }
  entry.to = level
  skills[name] = entry
  return true
end

-- The professions that went up this session: { name, rank, maxRank, gained }.
function lib:Professions()
  local result = {}
  if not GetProfessions then
    return result
  end
  local indexes = { GetProfessions() }
  for slot = 1, 5 do
    local name, _, rank, maxRank
    if indexes[slot] then
      name, _, rank, maxRank = GetProfessionInfo(indexes[slot])
    end
    local entry = name and self.session.skills[name]
    if entry and rank then
      table.insert(result, {
        name = name, maxRank = maxRank,
        rank = math.max(rank, entry.to),  -- the message can come first
        gained = entry.to - entry.from,
      })
    end
  end
  return result
end

local function onEvent(_, event, first, second)
  local s = lib.session
  if not s then
    return
  elseif event == "PLAYER_LOGOUT" then
    s.elapsed = lib:Elapsed()
    s.startedAt = nil
  elseif event == "PLAYER_FLAGS_CHANGED" then  -- first: the unit
    checkAway()
  elseif event == "SKILL_LINES_CHANGED" then
    refresh()
  elseif event == "GET_ITEM_INFO_RECEIVED" then  -- first: item, second: whether it worked
    if second and s.items[first] then
      refresh()
    end
  -- What you still get while away (a roll you won) counts; only the clock stops.
  elseif (s.running or s.away) and not (issecretvalue and issecretvalue(first)) and type(first) == "string" then
    if readers[event](first) then
      touch(s)
      refresh()
    end
  end
end

lib.frame:UnregisterAllEvents()
for event in pairs(readers) do
  lib.frame:RegisterEvent(event)
end
lib.frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
lib.frame:RegisterEvent("PLAYER_LOGOUT")
lib.frame:RegisterUnitEvent("PLAYER_FLAGS_CHANGED", "player")
lib.frame:RegisterEvent("SKILL_LINES_CHANGED")
lib.frame:SetScript("OnEvent", onEvent)

--------------------------------------------------------------------------------
-- Text
--------------------------------------------------------------------------------

local GOLD, SILVER, COPPER = "|cffffd700", "|cffc7c7cf", "|cffeda55f"

-- "12g 34s", "5s 20c": the two biggest units.
function lib.Money(copper)
  copper = math.floor(copper + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  if g > 0 then
    return string.format("%d%sg|r %d%ss|r", g, GOLD, s, SILVER)
  elseif s > 0 then
    return string.format("%d%ss|r %d%sc|r", s, SILVER, c, COPPER)
  end
  return string.format("%d%sc|r", c, COPPER)
end
local money = lib.Money

local function clock(seconds)
  return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

local function pair(label, value)
  GameTooltip:AddDoubleLine(label, value, 1, 0.82, 0, 1, 1, 1)
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------

local cells, skillsText, divider, listTitle, moreText, emptyText, startButton, listArea
local professions, professionCells = {}, {}
local rows = {}
local list = {}
local visibleRows = 0
local firstRow = 1  -- the list is scrolled to here
local looted = { coin = 0, value = 0, count = 0, unpriced = 0 }

-- A label with its value at the other end, and a tooltip.
local function createCell(label, tip, labelFont, valueFont)
  local cell = CreateFrame("Frame", nil, window.content)
  cell:SetHeight(16)
  cell.label = cell:CreateFontString(nil, "ARTWORK", labelFont or "GameFontNormalSmall")
  cell.label:SetPoint("LEFT")
  cell.label:SetText(label)
  cell.value = cell:CreateFontString(nil, "ARTWORK", valueFont or "GameFontHighlightSmall")
  cell.value:SetPoint("RIGHT")
  cell:EnableMouse(true)
  cell:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.label:GetText())
    GameTooltip:AddLine(type(tip) == "function" and tip() or tip, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  cell:SetScript("OnLeave", GameTooltip_Hide)
  window:DragFrom(cell)
  return cell
end

local function itemsTip()
  local text = string.format("What the items you looted (%d) sell for: at the auction house after its %d%% cut, or to a vendor when that's more.\n\nAuction prices: %s.",
    looted.count, lib.settings.ahCut, lib:Source().label)
  if looted.unpriced > 0 then
    text = text .. string.format("\n\nNo price known yet for %d of them, so they aren't counted.", looted.unpriced)
  end
  return text
end

local function showRowTooltip(row)
  local entry = lib.session.items[row.item]
  GameTooltip:SetOwner(row, "ANCHOR_LEFT")
  if entry and entry.link then
    GameTooltip:SetHyperlink(entry.link)
  else
    GameTooltip:SetItemByID(row.item)
  end
  if entry then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("This session", unpack(LibSageWindow.BRONZE))
    pair("Looted", tostring(entry.count))
    local seconds = lib:Elapsed()
    if seconds >= MIN_SECONDS then
      pair("Per hour", string.format("%.0f", entry.count * 3600 / seconds))
    end
    local each, how = lib:Sell(row.item, entry.link)
    if each then
      pair("Sells for", money(each) .. (how == "vendor" and " (vendor)" or " (auction, after the cut)"))
      pair("Worth", money(each * entry.count))
    elseif how ~= "unsellable" then
      GameTooltip:AddLine("No price known. Scan the auction house to get one.", 0.6, 0.6, 0.6, true)
    end
  end
  GameTooltip:Show()
end

local function getRow(index)
  local row = rows[index]
  if row then
    return row
  end
  row = CreateFrame("Button", nil, listArea)
  row:SetHeight(ROW_HEIGHT)
  row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
  row:SetPoint("TOPRIGHT", 0, -(index - 1) * ROW_HEIGHT)

  local highlight = row:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetAllPoints()
  highlight:SetColorTexture(1, 0.85, 0.6, 0.08)

  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(15, 15)
  row.icon:SetPoint("LEFT")
  row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)  -- without the icon's own border

  row.value = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  row.value:SetPoint("RIGHT", -1, 0)

  row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
  row.name:SetPoint("RIGHT", row.value, "LEFT", -6, 0)
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)

  row:SetScript("OnEnter", showRowTooltip)
  row:SetScript("OnLeave", GameTooltip_Hide)
  row:SetScript("OnClick", function(self)  -- shift-click links it in chat
    local _, link = getItemInfo(self.link or self.item)
    if link and HandleModifiedItemClick then
      HandleModifiedItemClick(link)
    end
  end)
  window:DragFrom(row)
  rows[index] = row
  return row
end

local function fillRow(row, entry)
  row.item, row.link = entry.item, entry.link
  local name, _, quality = getItemInfo(entry.link or entry.item)
  local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  row.icon:SetTexture(getItemIcon(entry.item) or 134400)  -- question mark until known
  row.name:SetText(string.format("%s |cffa0a0a0x%d|r", name or "item " .. entry.item, entry.count))
  row.name:SetTextColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
  row.value:SetText(entry.value and money(entry.value) or entry.unsellable and "" or "|cff808080?|r")
  row:Show()
end

-- Shows the part of the list that fits, from firstRow.
local function showRows()
  firstRow = math.max(1, math.min(firstRow, #list - visibleRows + 1))
  for index = 1, math.max(visibleRows, #rows) do
    local entry = index <= visibleRows and list[firstRow + index - 1]
    if entry then
      fillRow(getRow(index), entry)
    elseif rows[index] then
      rows[index]:Hide()
    end
  end
  -- Made too small for a list, only the numbers are left.
  local fits = visibleRows > 0
  divider:SetShown(fits)
  listTitle:SetShown(fits)
  emptyText:SetShown(fits and #list == 0)
  local below = #list - (firstRow + visibleRows - 1)
  if not fits or #list <= visibleRows then
    moreText:SetText("")
  elseif below > 0 then
    moreText:SetText(string.format("%d more below", below))
  else
    moreText:SetText(string.format("%d more above", firstRow - 1))
  end
end

local function layout()
  if not startButton then
    return  -- still being made
  end
  local width = window:GetWidth() - LibSageWindow.LEFT - LibSageWindow.RIGHT
  local height = window:GetHeight() - LibSageWindow.TOP - LibSageWindow.BOTTOM
  local gap = 14
  local column = math.floor((width - gap) / 2)
  local function place(cell, x, y, cellWidth)
    cell:SetPoint("TOPLEFT", x, y)
    cell:SetWidth(cellWidth)
  end
  local y = 0
  place(cells.perHour, 0, y, width)
  y = y - LINE - 6
  place(cells.time, 0, y, column)
  place(cells.total, column + gap, y, column)
  y = y - LINE
  place(cells.coin, 0, y, column)
  place(cells.items, column + gap, y, column)
  y = y - LINE
  for index, cell in ipairs(professionCells) do
    local fits = professions[index] ~= nil and height + y >= LINE
    cell:SetShown(fits)
    if fits then
      place(cell, 0, y - 3, width)
      y = y - LINE
    end
  end
  if skillsText:IsShown() then
    skillsText:SetWidth(width)
    skillsText:SetPoint("TOPLEFT", 0, y - 3)
    y = y - skillsText:GetStringHeight() - 6
  end
  divider:SetPoint("TOPLEFT", 0, y - 5)
  divider:SetPoint("TOPRIGHT", 0, y - 5)
  listTitle:SetPoint("TOPLEFT", 0, y - 12)
  moreText:SetPoint("TOPRIGHT", 0, y - 12)
  y = y - 28
  listArea:SetPoint("TOPLEFT", 0, y)
  listArea:SetPoint("BOTTOMRIGHT")
  visibleRows = math.max(0, math.floor((height + y + 2) / ROW_HEIGHT))
  showRows()
end

local function updateClock()
  local seconds = lib:Elapsed()
  cells.time.value:SetText(clock(seconds))
  cells.perHour.value:SetText(seconds >= MIN_SECONDS and money((looted.coin + looted.value) * 3600 / seconds)
    or "|cff808080-|r")
end

local function inOrder(a, b)
  if lib.settings.sort == "value" and (a.value or 0) ~= (b.value or 0) then
    return (a.value or 0) > (b.value or 0)
  elseif a.last ~= b.last then
    return a.last > b.last
  end
  return a.item < b.item
end

function lib:Refresh()
  if not window or not window:IsShown() then
    return
  end
  local s = self.session
  local paused = not s.running and self:Elapsed() > 0
  window:SetTitle((self.standalone or "Farming tracker") .. (s.away and " |cffa0a0a0(away)|r" or paused and " |cffa0a0a0(paused)|r" or ""))
  startButton:SetText(s.running and "Pause" or (paused or s.away) and "Resume" or "Start")

  looted.coin, looted.value, looted.count, looted.unpriced = self:Totals()
  cells.coin.value:SetText(money(looted.coin))
  cells.items.value:SetText(money(looted.value) .. (looted.unpriced > 0 and "|cff808080+|r" or ""))
  cells.total.value:SetText(money(looted.coin + looted.value))
  updateClock()

  professions = self:Professions()
  local isProfession = {}
  for index, profession in ipairs(professions) do
    isProfession[profession.name] = true
    local cell = professionCells[index]
    if not cell then
      cell = createCell("", "Your skill, and how much it went up this session.")
      professionCells[index] = cell
    end
    cell.label:SetText(profession.name)
    local ranks = (profession.maxRank or 0) > 0 and profession.rank .. " / " .. profession.maxRank or profession.rank
    cell.value:SetText(ranks .. "  |cff40c040+" .. profession.gained .. "|r")
  end

  -- Anything else that went up, like weapon skills.
  local skills = {}
  for name, entry in pairs(s.skills) do
    if not isProfession[name] then
      table.insert(skills, string.format("%s |cff40c040+%d|r (%d)", name, entry.to - entry.from, entry.to))
    end
  end
  table.sort(skills)
  skillsText:SetText("|cffffd100Skill-ups|r  " .. table.concat(skills, ", "))
  skillsText:SetShown(#skills > 0)

  wipe(list)
  for item, entry in pairs(s.items) do
    local each, how = self:Sell(item, entry.link)
    table.insert(list, {
      item = item, link = entry.link, count = entry.count, last = entry.last or 0,
      value = each and each * entry.count, unsellable = how == "unsellable",
    })
  end
  table.sort(list, inOrder)
  listTitle:SetText(self.settings.sort == "value" and "Most valuable" or "Looted recently")
  emptyText:SetText(s.running and "Loot something and it shows up here." or "Press Start, then go loot something.")
  layout()
end

local function createWindow()
  local settings = lib.settings
  window = LibSageWindow:Create("LibFarmTrackerWindow", {
    title = lib.standalone or "Farming tracker",
    width = 260, height = 340,
    minWidth = 220, minHeight = 171, maxWidth = 500, maxHeight = 800,
    place = settings.place, settings = settings, onLayout = layout,
    onClose = function() lib.session.shown = false end,
    onSettings = function()
      if lib.openSettings then
        lib.openSettings()
      end
    end,
  })
  local content = window.content

  cells = {
    perHour = createCell("Gold per hour",
      "Coin and items together, for the time the session has been running. Shown after the first minute.",
      "GameFontNormal", "GameFontHighlightLarge"),
    time = createCell("Time", "How long you've been farming. Time paused, away (AFK) or logged out doesn't count."),
    total = createCell("Total", "Coin and items together."),
    coin = createCell("Coin", "Money you looted."),
    items = createCell("Items", itemsTip),
  }

  skillsText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  skillsText:SetJustifyH("LEFT")
  skillsText:Hide()

  divider = content:CreateTexture(nil, "ARTWORK")
  divider:SetHeight(1)
  local r, g, b = unpack(LibSageWindow.BRONZE)
  divider:SetColorTexture(r, g, b, 0.45)

  listTitle = content:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  moreText = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")

  listArea = CreateFrame("Frame", nil, content)
  listArea:EnableMouseWheel(true)
  listArea:SetScript("OnMouseWheel", function(_, delta)
    firstRow = firstRow - delta * 2
    showRows()
  end)
  emptyText = listArea:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  emptyText:SetPoint("TOPLEFT", 0, -2)
  emptyText:SetPoint("TOPRIGHT", 0, -2)
  emptyText:SetJustifyH("LEFT")

  local function startOrPause()
    if lib:IsRunning() then
      lib:Pause()
    else
      lib:Start()
    end
  end
  startButton = window:SetButtons({
    { text = "Start", onClick = startOrPause },
    {
      text = "Reset", tip = "Clears the time and everything counted, and starts again. Asks first.",
      onClick = function() lib:AskReset() end,
    },
  })[1]

  window:HookScript("OnShow", function() lib:Refresh() end)
  local sinceTick = 0
  window:HookScript("OnUpdate", function(_, elapsed)
    sinceTick = sinceTick + elapsed
    if sinceTick >= 1 then
      sinceTick = 0
      updateClock()
    end
  end)
end

-- Several changes in a row redraw once.
local queued = false
refresh = function()
  if queued then
    return
  end
  queued = true
  C_Timer.After(0.2, function()
    queued = false
    lib:Refresh()
  end)
end

function lib:IsShown()
  return window ~= nil and window:IsShown()
end

function lib:Show()
  if not window then
    createWindow()
  end
  self.session.shown = true
  window:Show()
end

function lib:Hide()
  self.session.shown = false
  if window then
    window:Hide()
  end
end

-- Opens or closes it. Opening it with nothing counted yet starts a session.
function lib:Toggle()
  if self:IsShown() then
    return self:Hide()
  end
  if not self:IsRunning() and self:Elapsed() == 0 then
    self:Start()
  end
  self:Show()
end

-- Back to the first size and place, when it got lost.
function lib:ResetPlace()
  wipe(self.settings.place)
  if window then
    window:ResetPlace()
  end
end

LibAHPrices:Listen(function(event)
  if event == "prices" and lib.copy == COPY then
    refresh()
  end
end)

--------------------------------------------------------------------------------
-- The /farm command, in every addon that includes this.
--------------------------------------------------------------------------------

local function say(text)
  print("|cffc79452" .. (lib.standalone or "Farming tracker") .. ":|r " .. text)
end

local COMMANDS = {
  [""] = function() lib:Toggle() end,
  start = function()
    lib:Start()
    say("session running.")
  end,
  pause = function()
    lib:Pause()
    say("session paused.")
  end,
  reset = function() lib:AskReset() end,
  settings = function()
    if lib.openSettings then
      lib.openSettings()
    end
  end,
  center = function()
    lib:ResetPlace()
    say("the window is back to its first size and place.")
  end,
}

SLASH_LIBFARMTRACKER1 = "/farm"
SlashCmdList.LIBFARMTRACKER = function(text)
  local command = COMMANDS[text:lower():match("^%s*(.-)%s*$")]
  if command then
    command()
  else
    say("/farm shows or hides the tracker. Also: start, pause, reset, settings, center.")
  end
end

--------------------------------------------------------------------------------
-- Settings, added to a page of the addon's own: a category made with
-- Settings.RegisterVerticalLayoutCategory or ...Subcategory.
--------------------------------------------------------------------------------

function lib:Set(key, value)
  self.settings[key] = value
  touch(self.settings)
  if key == "priceSource" then
    self:UpdateSource()
  end
  if window then
    window:ApplySettings()
  end
  self:Refresh()
end

-- prefix: something only your addon uses, as settings need unique names.
-- open: opens the page, for the window's gear. ownPrices: your addon
-- has its own price settings and passes them on with Set, so leave those out.
-- Don't call it when lib.standalone is set: Farming Sage has the settings then.
function lib:AddSettings(category, prefix, open, ownPrices)
  self.openSettings = open

  local function setting(key, name)
    return Settings.RegisterProxySetting(category, prefix .. "_" .. key, type(DEFAULTS[key]), name, DEFAULTS[key],
      function() return lib.settings[key] end,
      function(value) lib:Set(key, value) end)
  end
  local function checkbox(key, name, tip)
    Settings.CreateCheckbox(category, setting(key, name), tip)
  end
  local function slider(key, name, tip, low, high, step, unit)
    local options = Settings.CreateSliderOptions(low, high, step)
    options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
      return string.format("%d%s", math.floor(value + 0.5), unit)
    end)
    Settings.CreateSlider(category, setting(key, name), options, tip)
  end
  local function dropdown(key, name, tip, choices)
    Settings.CreateDropdown(category, setting(key, name), function()
      local container = Settings.CreateControlTextContainer()
      for _, choice in ipairs(choices()) do
        container:Add(choice[1], choice[2])
      end
      return container:GetData()
    end, tip)
  end

  slider("opacity", "Window opacity", "How solid the frame and background are. Text always stays solid.", 0, 100, 5, "%")
  checkbox("hoverSolid", "Solid on mouse-over", "The window turns solid while you point at it, then fades back.")
  slider("fadeDelay", "Fade back after", "How long it stays solid after the mouse leaves.", 0, 15, 1, " s")
  checkbox("locked", "Lock the window", "It can't be moved or resized.")
  checkbox("pauseAway", "Pause while away", "Pauses the session when you go AFK and resumes it when you're back.")
  dropdown("sort", "List order", "What the loot list shows first.", function()
    return { { "recent", "Looted recently" }, { "value", "Most valuable" } }
  end)
  if ownPrices then
    return
  end
  dropdown("priceSource", "Auction prices from",
    "Automatic uses Auction Sage, Auctionator or TradeSkillMaster when you have one, else the Scan prices button at the auction house.",
    function()
      local choices = { { "auto", "Automatic" } }
      for _, source in ipairs(lib.SOURCES) do
        if source.installed() then
          table.insert(choices, { source.key, source.label })
        end
      end
      return choices
    end)
  slider("ahCut", "Auction house cut", "Taken off auction prices, as you don't get all of it.", 0, 20, 1, "%")
end
