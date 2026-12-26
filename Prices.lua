local _, ns = ...

local Prices = {}
ns.Prices = Prices

local function api()
  return Auctionator and Auctionator.API and Auctionator.API.v1
end

function Prices.HasAuctionator()
  local v1 = api()
  return v1 ~= nil and type(v1.GetAuctionPriceByItemID) == "function"
end

--------------------------------------------------------------------------------
-- Where auction prices come from: another addon's, or our own scans
-- (LibAHPrices). Automatic uses the first one installed, our own last.
--------------------------------------------------------------------------------

local scanner = LibAHPrices

-- The cheapest listed now, else what it usually goes for.
local TSM_PRICE = "first(DBMinBuyout, DBMarket, DBRegionMarketAvg)"

Prices.SOURCES = {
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
    installed = Prices.HasAuctionator,
    price = function(item)
      return api().GetAuctionPriceByItemID(ns.CALLER, item)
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
      return (scanner:GetPrice(item))
    end,
  },
}

-- The source in use: the one chosen in the settings when it's installed, else
-- the first that is.
function Prices.Source()
  local chosen = ns.db and ns.db.priceSource
  local first
  for _, source in ipairs(Prices.SOURCES) do
    if source.installed() then
      if source.key == chosen then
        return source
      end
      first = first or source
    end
  end
  return first
end

-- Our own scanner is in use and hasn't scanned yet.
function Prices.NeedsScan()
  return Prices.Source().key == "builtin" and not scanner:GetLastScan()
end

-- One line about where prices come from.
function Prices.SourceText()
  local source = Prices.Source()
  if source.key ~= "builtin" then
    return "Prices: " .. source.label .. ", or a vendor when cheaper."
  elseif not scanner.supported then
    return "Prices: vendors only."
  elseif Prices.NeedsScan() then
    return "No full auction scan yet: click Scan prices at the auction house."
  end
  return "Prices: scanned " .. scanner:LastScanText() .. ", or a vendor when cheaper."
end

-- Applies the chosen source: the scan button is only there for our scanner.
function Prices.UpdateSource()
  scanner:SetScanButtonShown(ns.TITLE, Prices.Source().key == "builtin")
  ns.Fire("PRICES_CHANGED")
end

function Prices.SetSource(key)
  ns.db.priceSource = key
  Prices.UpdateSource()
end

local function priceFrom(source, item)
  local ok, price = pcall(source.price, item)
  if ok and type(price) == "number" and price > 0 then
    return price
  end
end

-- Lowest auction price and the source it's from, or nil. When the source in
-- use has no price (Auctionator never saw an item that our own scan did), the
-- next one that has.
function Prices.Auction(item)
  if not item then
    return nil
  end
  local main = Prices.Source()
  local price = priceFrom(main, item)
  if price then
    return price, main
  end
  for _, source in ipairs(Prices.SOURCES) do
    if source ~= main and source.installed() then
      price = priceFrom(source, item)
      if price then
        return price, source
      end
    end
  end
end

-- Price at a vendor that always sells it, or nil.
function Prices.Vendor(item)
  local price = (ns.db and ns.db.vendorPrices[item]) or ns.VENDOR_PRICES[item]
  if not price and ns.TOOL_PRICES[item] and ns.Sources.IsVendorSold(item) then
    price = ns.TOOL_PRICES[item]
  end
  return price
end

-- Cheapest place to buy one: returns copper, "vendor" / "auction"; nil if unknown.
function Prices.Purchase(item)
  local vendor, auction = Prices.Vendor(item), Prices.Auction(item)
  if vendor and (not auction or vendor <= auction) then
    return vendor, "vendor"
  end
  if auction then
    return auction, "auction"
  end
end

--------------------------------------------------------------------------------
-- Making it yourself: a material you have a recipe for (Bolt of Woolen Cloth
-- for a tailor) costs what its own materials do, when that's less than buying.
--------------------------------------------------------------------------------

local MAX_DEPTH = 4         -- bolts from cloth, bars from ore: chains are short
local CACHE_SECONDS = 30    -- auction prices can change without telling us

local cache, cachedAt = {}, 0
local visiting = {}

local function clearCache()
  wipe(cache)
end
ns.Listen("PRICES_CHANGED", clearCache)
ns.Listen("KNOWN_CHANGED", clearCache)

-- Recipes with a cooldown (transmutes, Mooncloth) can't be made on demand.
local function onCooldown(recipe)
  return ns.Recipes.Cooldown(recipe) ~= nil
end

local cheapest

-- What one item costs to make with a recipe, or nil if a material can't be priced.
local function makeCost(recipe, depth)
  local total = 0
  for _, reagent in ipairs(recipe.reagents) do
    local price = cheapest(reagent.item, depth + 1)
    if not price then
      return nil
    end
    total = total + price * reagent.count
  end
  return total / recipe.count
end

cheapest = function(item, depth)
  local entry = cache[item]
  if entry then
    return entry.price, entry.source, entry.recipe
  end
  local price, source = Prices.Purchase(item)
  local recipe
  if depth < MAX_DEPTH and not visiting[item] then
    visiting[item] = true
    for _, maker in ipairs(ns.Recipes.MakersOf(item)) do
      if ns.Recipes.IsKnown(maker) and not onCooldown(maker) then
        local cost = makeCost(maker, depth)
        if cost and (not price or cost < price) then
          price, source, recipe = cost, "craft", maker
        end
      end
    end
    visiting[item] = nil
  end
  -- Only cache answers worked out from the top, where nothing was cut short.
  if depth == 0 then
    cache[item] = { price = price, source = source, recipe = recipe }
  end
  return price, source, recipe
end

-- Cheapest way to get one: buy it (vendor or auction) or make it yourself.
-- Returns copper, "vendor" / "auction" / "craft", and the recipe when crafted;
-- nil if unknown.
function Prices.Buy(item)
  if not item then
    return nil
  end
  local now = GetTime()
  if now - cachedAt > CACHE_SECONDS then
    clearCache()
    cachedAt = now
  end
  return cheapest(item, 0)
end

-- Grey "(vendor)" or blue "(craft)" after a price, else "".
function Prices.BuyTag(source)
  if source == "vendor" then
    return " |cffa0a0a0(vendor)|r"
  elseif source == "craft" then
    return " |cff66bbff(craft)|r"
  end
  return ""
end

-- The auction price Auctionator adds to item tooltips, or nil.
local function auctionatorTooltipPrice(item)
  local config = Auctionator and Auctionator.Config
  if not Prices.HasAuctionator() or not config or type(config.Get) ~= "function" or not config.Options then
    return nil
  end
  local ok, on = pcall(config.Get, config.Options.AUCTION_TOOLTIPS)
  if not ok or on == false then
    return nil
  end
  local okPrice, price = pcall(api().GetAuctionPriceByItemID, ns.CALLER, item)
  return okPrice and price or nil
end

-- The auction price Auction Sage adds to item tooltips, or nil.
local function auctionSageTooltipPrice(item)
  local cw = AuctionSageAPI
  if not (cw and cw.ShowsTooltipPrice and cw.ShowsTooltipPrice(item)) then
    return nil
  end
  return cw.GetPrice(item)
end

-- The label for our auction price on an item tooltip, or nil when Auctionator
-- or Auction Sage already shows that price there. When its price is a different
-- one (we use another source), the label says where ours is from.
function Prices.AuctionLabel(item)
  local theirs = auctionSageTooltipPrice(item) or auctionatorTooltipPrice(item)
  local price, source = Prices.Auction(item)
  if theirs and theirs == price then
    return nil
  elseif theirs or (source and source ~= Prices.Source()) then
    return string.format("Auction price (%s)", (source or Prices.Source()).label)
  end
  return "Auction price"
end

-- Adds what getting one costs, for each way that's known: making it, a vendor
-- that always sells it, the auction house. The cheapest, which our costs use,
-- is bright and the others grey. The auction price is left out when
-- Auctionator already shows it.
function Prices.AddBuyLine(tooltip, item)
  local buy, source = Prices.Buy(item)
  if not buy then
    return
  end
  local auctionLabel = Prices.AuctionLabel(item)
  local ways = {
    { key = "craft", label = "Make it yourself", price = source == "craft" and buy },
    { key = "vendor", label = "Buy from a vendor", price = Prices.Vendor(item) },
    { key = "auction", label = auctionLabel, price = auctionLabel and Prices.Auction(item) },
  }
  local any = false
  for _, way in ipairs(ways) do
    if way.price then
      if not any then
        tooltip:AddLine(" ")
        any = true
      end
      if way.key == source then
        ns.TooltipPair(tooltip, way.label, ns.Coins(way.price))
      else
        tooltip:AddDoubleLine(way.label, ns.Coins(way.price), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
      end
    end
  end
end

-- Names of a recipe's reagents priced one way ("vendor" or "craft"), or nil.
function Prices.ReagentsFrom(recipe, wanted)
  local names
  for _, reagent in ipairs(recipe.reagents) do
    local _, source = Prices.Buy(reagent.item)
    if source == wanted then
      names = names or {}
      table.insert(names, ns.ItemName(reagent.item) or ("item " .. reagent.item))
    end
  end
  return names
end

-- What one sells for: the better of the auction price (after the AH cut) and
-- the vendor price. Returns copper, "auction" / "vendor"; nil if unknown.
function Prices.Sell(item)
  if not item then
    return nil
  end
  local auction = Prices.Auction(item)
  auction = auction and auction * (1 - (ns.db.ahCut or 5) / 100)
  local vendor = select(11, ns.GetItemInfo(item))
  vendor = vendor and vendor > 0 and vendor or nil
  if auction and (not vendor or auction >= vendor) then
    return auction, "auction"
  end
  if vendor then
    return vendor, "vendor"
  end
end

-- What one craft of a recipe sells back for (0 when nothing sellable).
function Prices.Resale(recipe)
  if not recipe.item then
    return 0
  end
  local each = Prices.Sell(recipe.item)
  return each and each * recipe.count or 0
end

-- Material cost of one craft. Returns cost (nil if any reagent is unpriced)
-- and the list of reagents with no price.
function Prices.CraftCost(recipe)
  local total, missing = 0, nil
  for _, reagent in ipairs(recipe.reagents) do
    local price = Prices.Buy(reagent.item)
    if price then
      total = total + price * reagent.count
    else
      missing = missing or {}
      table.insert(missing, reagent.item)
    end
  end
  if missing then
    return nil, missing
  end
  return total
end

-- Profit of one craft: { value, cost, profit, sellSource } or nil when the
-- recipe makes nothing sellable or a price is missing.
function Prices.Profit(recipe)
  if not recipe.item then
    return nil
  end
  local cost = Prices.CraftCost(recipe)
  local each, source = Prices.Sell(recipe.item)
  if not cost or not each then
    return nil
  end
  local value = each * recipe.count
  return { value = value, cost = cost, profit = value - cost, source = source }
end

--------------------------------------------------------------------------------
-- Learn vendor prices at merchants (only for crafting reagents)
--------------------------------------------------------------------------------

local function merchantItem(index)
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local info = C_MerchantFrame.GetItemInfo(index)
    if info then
      return info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
    end
  elseif GetMerchantItemInfo then
    local _, _, price, quantity, numAvailable, _, _, extendedCost = GetMerchantItemInfo(index)
    return price, quantity, numAvailable, extendedCost
  end
end

Prices.MerchantItem = merchantItem

local function learnMerchant()
  if not ns.db or not GetMerchantNumItems or not GetMerchantItemID then
    return
  end
  local learned = false
  for index = 1, GetMerchantNumItems() do
    local item = GetMerchantItemID(index)
    local price, stack, available, extendedCost = merchantItem(index)
    -- Unlimited supply, plain gold price.
    if item and ns.Recipes.IsReagent(item) and price and price > 0 and available == -1 and not extendedCost then
      local each = math.floor(price / math.max(1, stack or 1) + 0.5)
      if ns.db.vendorPrices[item] ~= each then
        ns.db.vendorPrices[item] = each
        learned = true
      end
    end
  end
  if learned then
    ns.Fire("PRICES_CHANGED")
  end
end

local queueMerchant = ns.Debounce(learnMerchant, 0.5)
ns.On("MERCHANT_SHOW", queueMerchant)
ns.On("MERCHANT_UPDATE", queueMerchant)

function Prices.PlayScanSound()
  PlaySound(SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3 or 12889, "Master")
end

local toldToScan = false
ns.On("AUCTION_HOUSE_SHOW", function()
  if not toldToScan and scanner.supported and Prices.NeedsScan() then
    toldToScan = true
    ns.Print("no full auction scan yet. Click Scan prices at the top of the auction house.")
  end
end)

ns.Listen("LOGIN", function()
  scanner:RegisterStorage(ns.TITLE, ns.db.auctionPrices)
  scanner:Listen(function(event, detail)
    if event == "done" then
      ns.Print(string.format("auction scan finished. Prices updated for %d items.", detail))
      if ns.db.scanSound then
        Prices.PlayScanSound()
      end
    elseif event == "failed" then
      ns.Print("auction scan didn't finish. " .. detail)
    end
    -- Our scan fills in for items the source in use has no price for.
    if event == "prices" or event == "done" then
      ns.Fire("PRICES_CHANGED")
    end
  end)
  Prices.UpdateSource()
  local v1 = api()
  if v1 and type(v1.RegisterForDBUpdate) == "function" then
    pcall(v1.RegisterForDBUpdate, ns.CALLER, ns.Debounce(function() ns.Fire("PRICES_CHANGED") end, 1))
  end
end)

--------------------------------------------------------------------------------
-- Auctionator shopping list
--------------------------------------------------------------------------------

-- Where shopping lists go: "Auction Sage" when it's installed, else
-- "Auctionator", else nil.
function Prices.ListTarget()
  if AuctionSageAPI and type(AuctionSageAPI.CreateShoppingList) == "function" then
    return "Auction Sage"
  end
  local v1 = api()
  if v1 and type(v1.CreateShoppingList) == "function" then
    return "Auctionator"
  end
end

-- items: list of { item, count }. Returns true and where it went when the
-- list was created.
function Prices.SendShoppingList(name, items)
  if Prices.ListTarget() == "Auction Sage" then
    local list = {}
    for _, entry in ipairs(items) do
      table.insert(list, { item = entry.item, count = entry.count })
    end
    if #list == 0 then
      return false, "Nothing to buy."
    end
    local ok, err = AuctionSageAPI.CreateShoppingList(name, list)
    if not ok then
      return false, tostring(err)
    end
    if AuctionSageAPI.ShowShoppingList then
      AuctionSageAPI.ShowShoppingList(name)
    end
    return true, "Auction Sage"
  end
  local v1 = api()
  if not v1 or type(v1.CreateShoppingList) ~= "function" then
    return false, "Auctionator isn't installed or doesn't support shopping lists."
  end
  local searchStrings = {}
  for _, entry in ipairs(items) do
    local itemName = ns.ItemName(entry.item)
    if itemName then
      local term = { searchString = itemName, isExact = true, quantity = entry.count }
      local ok, searchString = pcall(v1.ConvertToSearchString, ns.CALLER, term)
      table.insert(searchStrings, ok and searchString or ('"' .. itemName .. '"'))
    end
  end
  if #searchStrings == 0 then
    return false, "Nothing to buy."
  end
  local ok, err = pcall(v1.CreateShoppingList, ns.CALLER, name, searchStrings)
  if not ok then
    return false, tostring(err)
  end
  return true, "Auctionator"
end
