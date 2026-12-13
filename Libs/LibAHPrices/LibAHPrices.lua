--------------------------------------------------------------------------------
-- LibAHPrices: a small auction house scanner to put inside any addon.
--
-- One browse search for everything gives one row per item with its lowest
-- price, so a scan has no 15 minute limit. Searches the player makes update
-- prices too. When several addons include this file, the newest copy runs and
-- one scan fills them all. How to use it: README.md next to this file.
--------------------------------------------------------------------------------

local VERSION = 1

local lib = _G.LibAHPrices
if lib and lib.version >= VERSION then
  return
end
lib = lib or {}
_G.LibAHPrices = lib
lib.version = VERSION

lib.storages = lib.storages or {}          -- [addon] = its saved table
lib.listeners = lib.listeners or {}
lib.buttonOwners = lib.buttonOwners or {}  -- [addon] = true: wants the scan button
lib.frame = lib.frame or CreateFrame("Frame")

local AH = C_AuctionHouse
lib.supported = AH ~= nil and AH.SendBrowseQuery ~= nil and AH.GetBrowseResults ~= nil

local RESPONSE_SECONDS = 20  -- no answer for this long: ask again
local MAX_RETRIES = 3
local DAY = 86400

local scan          -- the scan that's running, if any
local ahOpen = false
local button

local function fire(event, ...)
  for _, listener in ipairs(lib.listeners) do
    local ok, problem = pcall(listener, event, ...)
    if not ok and geterrorhandler then
      geterrorhandler()(problem)
    end
  end
end

--------------------------------------------------------------------------------
-- Prices. Each auction house has its own table:
--   { prices = { [item] = copper }, days = { [item] = day seen },
--     variants = { [item] = true }: has random suffixes, so several prices,
--     lastScan = time of the last whole scan, count = items it found }
--------------------------------------------------------------------------------

local function ruleset()
  local active, rules = C_GameRules and C_GameRules.IsGameRuleActive, Enum and Enum.GameRule
  local function on(name)
    if not active or not rules or rules[name] == nil then
      return false
    end
    local ok, result = pcall(active, rules[name])
    return ok and result == true
  end
  if on("HardcoreRuleset") then
    return "HC"
  end
  return on("PvPRuleset") and (on("RPRuleset") and "RPPvP" or "PvP") or (on("RPRuleset") and "RP" or "PvE")
end

-- Which auction house this character uses. WoW Forever has no realm names: one
-- auction house per ruleset and faction.
local function houseKey()
  local place
  if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then
    place = ruleset()
  else
    local realms = GetAutoCompleteRealms and GetAutoCompleteRealms() or {}
    table.sort(realms)
    place = realms[1] or (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or "?"
  end
  return place .. " " .. (UnitFactionGroup("player") or "Neutral")
end

local function house()
  if not lib.data then
    lib.data = { prices = {}, days = {} }
  end
  return lib.data
end

-- Copies prices from another table where they're newer.
local function merge(from)
  local to = house()
  if type(from) ~= "table" or from == to or type(from.prices) ~= "table" or type(from.days) ~= "table" then
    return
  end
  for item, price in pairs(from.prices) do
    local day = from.days[item] or 0
    if not to.prices[item] or day > (to.days[item] or 0) then
      to.prices[item], to.days[item] = price, day
    end
  end
  if type(from.variants) == "table" then
    to.variants = to.variants or {}
    for item in pairs(from.variants) do
      to.variants[item] = true
    end
  end
  if (from.lastScan or 0) > (to.lastScan or 0) then
    to.lastScan, to.count = from.lastScan, from.count
  end
end

-- Keeps prices in `saved`, a table in your addon's saved variables. Call it at
-- PLAYER_LOGIN or later.
function lib:RegisterStorage(addon, saved)
  local key = houseKey()
  merge(saved[key])
  saved[key] = house()
  self.storages[addon] = saved
  fire("prices")
end

-- The lowest price seen for an item in copper, and how many days ago; or nil.
function lib:GetPrice(item)
  local data = self.data
  local price = data and data.prices[item]
  if not price then
    return nil
  end
  return price, math.max(0, math.floor(time() / DAY) - (data.days[item] or 0))
end

-- Time of the last whole scan and how many items it found; or nil.
function lib:GetLastScan()
  local data = self.data
  return data and data.lastScan, data and data.count
end

-- fn(event, ...) is called with:
--   "prices"             prices changed
--   "progress", items    a scan is running
--   "done", items        a scan finished
--   "failed", reason     a scan stopped early (what it found is kept)
function lib:Listen(fn)
  table.insert(self.listeners, fn)
end

-- What a search found: prices = { [item] = lowest }, and variants = { [item] =
-- true } for gear with random suffixes, which has a row per suffix.
local function newFound()
  return { prices = {}, variants = {}, count = 0 }
end

local function collect(rows, found)
  for _, row in ipairs(rows or {}) do
    local key, price = row.itemKey, row.minPrice
    local item = key and key.itemID
    if item and (key.itemSuffix or 0) ~= 0 then
      found.variants[item] = true
    end
    if item and price and price > 0 and (row.totalQuantity or 0) > 0 then
      local lowest = found.prices[item]
      if not lowest then
        found.count = found.count + 1
      end
      if not lowest or price < lowest then
        found.prices[item] = price
      end
    end
  end
end

-- whole: everything on the auction house was read. Otherwise items with
-- variants keep their price, as the cheapest one may not be in there.
local function store(found, whole)
  local data = house()
  data.variants = data.variants or {}
  for item in pairs(found.variants) do
    data.variants[item] = true
  end
  local today = math.floor(time() / DAY)
  for item, price in pairs(found.prices) do
    if whole or not data.variants[item] or not data.prices[item] then
      data.prices[item], data.days[item] = price, today
    end
  end
  if found.count > 0 then
    fire("prices")
  end
end

--------------------------------------------------------------------------------
-- Scanning
--------------------------------------------------------------------------------

local function finish(problem)
  local ended = scan
  if not ended then
    return
  end
  scan = nil
  store(ended.found, not problem)
  local count = ended.found.count
  if not problem and count == 0 then
    problem = "The auction house sent nothing back."
  end
  if problem then
    fire("failed", problem)
  else
    local data = house()
    data.lastScan, data.count = time(), count
    fire("done", count)
  end
  lib:UpdateButton(problem and "Scan stopped" or string.format("%d items", count))
end

-- The game only takes a request when its throttle is ready.
local function send()
  if not scan or scan.waiting or not scan.step or not AH.IsThrottledMessageSystemReady() then
    return
  end
  if scan.step == "more" and AH.HasFullBrowseResults() then
    return finish()
  end
  scan.waiting, scan.askedAt = true, GetTime()
  lib.sending = true
  local ok, problem
  if scan.step == "search" then
    ok, problem = pcall(AH.SendBrowseQuery, { searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
  else
    ok, problem = pcall(AH.RequestMoreBrowseResults)
  end
  lib.sending = false
  if not ok then
    finish(tostring(problem))
  end
end

local function retry()
  scan.retries = scan.retries + 1
  if scan.retries > MAX_RETRIES then
    return finish("The auction house isn't answering. Try again in a moment.")
  end
  scan.waiting = false
  send()
end

local function received(rows)
  collect(rows, scan.found)
  scan.retries = 0
  fire("progress", scan.found.count)
  lib:UpdateButton()
  if AH.HasFullBrowseResults() then
    return finish()
  end
  scan.step, scan.waiting = "more", false
  send()
end

function lib:CanScan()
  if not self.supported then
    return false, "This version of the game isn't supported."
  elseif not ahOpen then
    return false, "Open the auction house first."
  elseif scan then
    return false, "A scan is already running."
  end
  return true
end

function lib:IsScanning()
  return scan ~= nil
end

-- How far the running scan is, 0 to 99, and how many items it has. The game
-- doesn't tell how much there is to read, so it's measured against the last
-- whole scan: the percentage is nil when there hasn't been one.
function lib:GetProgress()
  if not scan then
    return nil
  end
  local count, last = scan.found.count, house().count
  return last and last > 0 and math.min(99, math.floor(count / last * 100)) or nil, count
end

-- Starts a scan. Returns true, or false and why not.
function lib:Scan()
  local ok, why = self:CanScan()
  if not ok then
    return false, why
  end
  scan = { found = newFound(), step = "search", waiting = false, retries = 0, askedAt = GetTime() }
  self:UpdateButton()
  fire("progress", 0)
  send()
  return true
end

function lib:Stop()
  finish("Scan stopped.")
end

-- Another search replaces the results a scan is reading.
function lib.OnBrowseQuery()
  if scan and not lib.sending then
    finish("Another auction house search took over.")
  end
end
if lib.supported and not lib.hooked then
  lib.hooked = true
  hooksecurefunc(AH, "SendBrowseQuery", function() lib.OnBrowseQuery() end)
end

-- Prices from a search someone else made, read once it settles.
local readQueued = false
local function readOtherSearch()
  if readQueued then
    return
  end
  readQueued = true
  C_Timer.After(1, function()
    readQueued = false
    if ahOpen and not scan then
      local found = newFound()
      collect(AH.GetBrowseResults(), found)
      store(found, false)
    end
  end)
end

local handlers = {}

function handlers.AUCTION_HOUSE_SHOW()
  ahOpen = true
  C_Timer.After(0, function() lib:UpdateButton() end)  -- its window may still be loading
end

function handlers.AUCTION_HOUSE_CLOSED()
  ahOpen = false
  finish("The auction house was closed.")
end

function handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
  if not scan then
    readOtherSearch()
  elseif scan.step == "search" and scan.waiting then
    received(AH.GetBrowseResults())
  end
end

function handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED(rows)
  if not scan then
    readOtherSearch()
  elseif scan.step == "more" and scan.waiting then
    received(rows)
  elseif scan.step == "more" then
    collect(rows, scan.found)  -- the window scrolled and asked for these itself
  end
end

function handlers.AUCTION_HOUSE_THROTTLED_SYSTEM_READY()
  send()
end

function handlers.AUCTION_HOUSE_BROWSE_FAILURE()
  if scan and scan.waiting then
    retry()
  end
end
handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = handlers.AUCTION_HOUSE_BROWSE_FAILURE

lib.frame:UnregisterAllEvents()
if lib.supported then
  for event in pairs(handlers) do
    pcall(lib.frame.RegisterEvent, lib.frame, event)
  end
end
lib.frame:SetScript("OnEvent", function(_, event, ...)
  handlers[event](...)
end)

-- Sends what the throttle held back, and asks again when no answer came.
local sinceCheck = 0
lib.frame:SetScript("OnUpdate", function(_, elapsed)
  if not scan then
    return
  end
  sinceCheck = sinceCheck + elapsed
  if sinceCheck < 0.5 then
    return
  end
  sinceCheck = 0
  if not scan.waiting then
    send()
  elseif GetTime() - scan.askedAt > RESPONSE_SECONDS then
    retry()
  end
end)

--------------------------------------------------------------------------------
-- The "Scan prices" button in the auction house's title bar, one for all
-- addons that ask for it.
--------------------------------------------------------------------------------

local function ago(when)
  local seconds = math.max(0, time() - when)
  if seconds < 3600 then
    return string.format("%d min ago", math.floor(seconds / 60))
  elseif seconds < DAY then
    local hours = math.floor(seconds / 3600)
    return hours == 1 and "1 hour ago" or hours .. " hours ago"
  end
  local days = math.floor(seconds / DAY)
  return days == 1 and "1 day ago" or days .. " days ago"
end

-- "3 hours ago", or nil when there was no whole scan yet.
function lib:LastScanText()
  local when = self:GetLastScan()
  return when and ago(when)
end

local function createButton()
  button = CreateFrame("Button", nil, AuctionHouseFrame, "UIPanelButtonTemplate")
  button:SetSize(120, 20)
  button:SetPoint("TOPRIGHT", AuctionHouseFrame, "TOPRIGHT", -28, -1)
  button:SetFrameLevel(AuctionHouseFrame:GetFrameLevel() + 520)  -- above the title bar
  button:SetScript("OnClick", function()
    if scan then
      lib:Stop()
    else
      lib:Scan()
    end
  end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:SetText(scan and "Click to stop scanning" or "Scan prices")
    GameTooltip:AddLine("Reads the lowest price of everything on the auction house. Searching for something else stops the scan.",
      1, 1, 1, true)
    local names = {}
    for addon in pairs(lib.buttonOwners) do
      table.insert(names, addon)
    end
    table.sort(names)
    GameTooltip:AddLine("Used by: " .. table.concat(names, ", "), 0.7, 0.7, 0.7, true)
    GameTooltip:AddLine("Last scan: " .. (lib:LastScanText() or "never"), 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", GameTooltip_Hide)
  lib.button = button
end

-- note: shown on the button for a few seconds.
function lib:UpdateButton(note)
  local wanted = self.supported and next(self.buttonOwners) ~= nil
  if not button then
    if not wanted or not AuctionHouseFrame then
      return
    end
    if self.button then
      self.button:Hide()  -- made by an older copy of this file
    end
    createButton()
  end
  button:SetShown(wanted)
  if scan then
    local percent, count = self:GetProgress()
    button:SetText(percent and string.format("Scanning %d%%", percent) or string.format("Scanning (%d)", count))
  elseif note then
    button:SetText(note)
    C_Timer.After(5, function() lib:UpdateButton() end)
  else
    button:SetText("Scan prices")
  end
end

-- Whether your addon wants the scan button in the auction house.
function lib:SetScanButtonShown(addon, shown)
  self.buttonOwners[addon] = shown and true or nil
  self:UpdateButton()
end
