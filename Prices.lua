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

-- Last scanned auction price, or nil.
function Prices.Auction(item)
  local v1 = api()
  if not item or not v1 or not v1.GetAuctionPriceByItemID then
    return nil
  end
  local ok, price = pcall(v1.GetAuctionPriceByItemID, ns.CALLER, item)
  if ok and type(price) == "number" and price > 0 then
    return price
  end
end

-- Days since the auction price was seen, or nil.
function Prices.AuctionAge(item)
  local v1 = api()
  if not item or not v1 or not v1.GetAuctionAgeByItemID then
    return nil
  end
  local ok, age = pcall(v1.GetAuctionAgeByItemID, ns.CALLER, item)
  return ok and type(age) == "number" and age or nil
end

-- Price at a vendor that always sells it, or nil.
function Prices.Vendor(item)
  return (ns.db and ns.db.vendorPrices[item]) or ns.VENDOR_PRICES[item]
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

-- Whether Auctionator already adds the auction price to item tooltips.
local function auctionatorShowsPrice()
  local config = Auctionator and Auctionator.Config
  if not config or type(config.Get) ~= "function" or not config.Options then
    return false
  end
  local ok, on = pcall(config.Get, config.Options.AUCTION_TOOLTIPS)
  return ok and on ~= false
end

-- Adds the price for buying one, when known: the merchant price when a vendor
-- sells it for less than the AH, or what it costs to make, with the AH price
-- under it for comparison. Lines Auctionator already shows on item tooltips
-- (the auction price) are left out.
function Prices.AddBuyLine(tooltip, item)
  local buy, source = Prices.Buy(item)
  if not buy then
    return
  end
  local auctionShown = auctionatorShowsPrice()
  if source == "auction" and auctionShown then
    return
  end
  tooltip:AddLine(" ")
  if source == "craft" then
    ns.TooltipPair(tooltip, "Make it yourself", ns.Coins(buy))
    local purchase, where = Prices.Purchase(item)
    if purchase and not (where == "auction" and auctionShown) then
      tooltip:AddDoubleLine(where == "vendor" and "Vendor price" or "Auction price", ns.Coins(purchase),
        0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
    end
  elseif source == "vendor" then
    ns.TooltipPair(tooltip, "Buy from a vendor", ns.Coins(buy))
    local auction = Prices.Auction(item)
    if auction and not auctionShown then
      tooltip:AddDoubleLine("Auction price", ns.Coins(auction), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
    end
  else
    ns.TooltipPair(tooltip, "Auction price", ns.Coins(buy))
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

ns.Listen("LOGIN", function()
  local v1 = api()
  if v1 and type(v1.RegisterForDBUpdate) == "function" then
    pcall(v1.RegisterForDBUpdate, ns.CALLER, ns.Debounce(function() ns.Fire("PRICES_CHANGED") end, 1))
  end
end)

--------------------------------------------------------------------------------
-- Auctionator shopping list
--------------------------------------------------------------------------------

-- items: list of { item, count }. Returns true when the list was created.
function Prices.SendShoppingList(name, items)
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
  return true
end
