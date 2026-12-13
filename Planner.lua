local _, ns = ...

local Planner = {}
ns.Planner = Planner

local Recipes, Prices = ns.Recipes, ns.Prices

-- Skill caps of each training rank (Apprentice, Journeyman, Expert, Artisan),
-- and the rank that lifts each cap.
local RANK_CAPS, RANK_NAMES = {}, {}
for _, step in ipairs(ns.RANK_STEPS) do
  table.insert(RANK_CAPS, step.at)
  RANK_NAMES[step.at] = step.name
end
table.insert(RANK_CAPS, ns.MAX_SKILL)

-- Route styles: "cheap" (lowest net cost), "fast" (fewest crafts), "balanced".
Planner.MODES = {
  { key = "cheap", label = "Most profit", tip = "Spends the least (or earns the most) once you sell what you make, even if it takes more crafts." },
  { key = "fast", label = "Fewest crafts", tip = "The fewest crafts: orange recipes, and recipes you know or can learn from a trainer, so less crafting and fewer trips to buy recipes." },
  { key = "balanced", label = "Balanced", tip = "Saves crafts where it costs little gold: each craft counts as worth a typical craft's cost on this route." },
  { key = "spend", label = "Least spent", tip = "Spends the least on materials and recipes. What you could sell the results for doesn't count, so pick this if you won't sell what you make." },
}
local LEARN_TRIP_CRAFTS = 8            -- a trip to a trainer or vendor, in crafts' worth of time
local TOOL_POINTS = 50                 -- a tool's price is spread over this many points
local BALANCED_MIN_CRAFT_VALUE = 300   -- copper; a craft's time is worth at least this

local function nextCap(skill)
  for _, cap in ipairs(RANK_CAPS) do
    if skill < cap then
      return cap
    end
  end
  return RANK_CAPS[#RANK_CAPS]
end
Planner.NextCap = nextCap

-- The rank that lifts a skill cap (75 -> "Journeyman").
function Planner.RankName(cap)
  return RANK_NAMES[cap] or "the next rank"
end

-- What it costs to start using a recipe: 0 if known or from a trainer (trainer
-- fees aren't in the data), the recipe item's auction price, or nil when the
-- recipe can't be priced (a drop or vendor recipe that isn't on the AH) or
-- you can't buy or train it ("other": a quest, or a specialization you lack).
local function acquireCost(recipe)
  if Recipes.IsKnown(recipe) then
    return 0, "known"
  end
  if ns.Sources.MissingSpec(recipe) then
    return nil, "other"
  end
  if ns.Sources.IsTrainerTaught(recipe) then
    return 0, "trainer"
  end
  if not recipe.recipeItem then
    return nil, "other"
  end
  local auction = Prices.Auction(recipe.recipeItem)
  local vendor = recipe.recipeVendorPrice and ns.Sources.IsVendorSold(recipe.recipeItem) and recipe.recipeVendorPrice
  if vendor and (not auction or vendor <= auction) then
    return vendor, "vendor"
  end
  if auction then
    return auction, "auction"
  end
  return nil, "unpriced"
end
Planner.AcquireCost = acquireCost

-- What a tool's materials cost. One without a price (a Golden Rod nobody is
-- selling) counts as what it takes someone to make it, or nothing, so a missing
-- price doesn't rule out every recipe that needs the tool.
local function toolMaterials(recipe)
  local total = 0
  for _, reagent in ipairs(recipe.reagents) do
    local price = Prices.Buy(reagent.item)
    if not price then
      for _, maker in ipairs(Recipes.MakersOf(reagent.item)) do
        local cost = Prices.CraftCost(maker)
        cost = cost and cost / maker.count
        if cost and (not price or cost < price) then
          price = cost
        end
      end
    end
    total = total + (price or 0) * reagent.count
  end
  return total
end

--[[
The cheapest way to get a tool you don't have (a runed rod, a hammer) at this
skill. Returns {
  item    = the item to get: the tool itself, or a better one that's cheaper
  how     = "make" / "vendor" / "auction", "later" (your skill is too low to
            make it) or "unpriced" (no known way to get it)
  recipe  = what makes it, learn = price of that recipe, learnHow = see acquireCost
  cost    = price, or its materials
  unsure  = it, or its recipe, has no known price
}
]]
local function toolOffer(tool, skillLine, skill)
  local best, unsure, later
  local function offer(entry)
    if not best or entry.cost + entry.learn < best.cost + best.learn then
      best = entry
    end
  end
  for _, item in ipairs(ns.TOOLS[tool] or { tool }) do
    for _, maker in ipairs(Recipes.MakersOf(item)) do
      if maker.skillLine == skillLine then
        if Recipes.Usable(maker, skill) then
          local learn, how = acquireCost(maker)
          local entry = { item = item, how = "make", recipe = maker, cost = toolMaterials(maker),
                          learn = learn or 0, learnHow = how, unsure = learn == nil }
          if learn then
            offer(entry)
          else
            unsure = unsure or entry
          end
        else
          later = later or maker
        end
      end
    end
    local price, source, maker = Prices.Buy(item)
    if price then
      offer({ item = item, how = source == "craft" and "make" or source, recipe = maker, cost = price, learn = 0,
              learnHow = "known" })
    end
  end
  return best or unsure or { item = later and later.item or tool, how = later and "later" or "unpriced", recipe = later,
                             cost = 0, learn = 0, unsure = true }
end

--[[
Plans the cheapest expected route from one skill level to another.

options: skillLine, from, to, maxRank (the cap you're trained for now),
         onlyKnown (only use recipes you already know)

Returns {
  steps = list of
    { kind = "craft", recipe, from, to, crafts, cost, each, makes (materials to make first) }
    { kind = "learn", recipe, cost, how = "trainer" / "auction" }
    { kind = "tool", item, how, recipe, cost, usedBy, unsure, makes } (see toolOffer)
    { kind = "train", at, rank, skillLine }
    { kind = "stuck", at, skillLine }
  shopping = list of { item, count } (before subtracting what you have)
  total = expected copper, reached = skill the route gets to
}

At each point it picks the recipe with the lowest expected cost per skill-up
(material cost / chance of a skill-up). A recipe that still has to be bought
has its price spread over the points it could be used for, and so does a tool
you don't have yet, like a runed rod.
]]
function Planner.Plan(options)
  local skillLine, skill, target = options.skillLine, options.from, options.to
  local cap = math.max(options.maxRank or skill, skill)

  local candidates = {}
  for _, recipe in ipairs(Recipes.For(skillLine)) do
    local known = Recipes.IsKnown(recipe)
    if recipe.grey > skill and (known or recipe.learn < target) then
      if known or not options.onlyKnown then
        local craftCost = Prices.CraftCost(recipe)
        local acquire, how = acquireCost(recipe)
        if craftCost and acquire then
          -- Net cost: materials minus what selling the result brings back.
          local resale = Prices.Resale(recipe)
          table.insert(candidates, { recipe = recipe, craft = craftCost, resale = resale,
                                     net = craftCost - resale, acquire = acquire, how = how,
                                     cooldown = Recipes.Cooldown(recipe) })
        end
      end
    end
  end

  -- Materials you already have count as paid for while choosing recipes, so a
  -- route keeps using what you bought for it instead of switching to a
  -- slightly cheaper recipe after you level up and plan again. The stock is
  -- drawn down as the route uses it. (Step costs below still show full prices.)
  local stock = {}
  local function owned(item)
    if stock[item] == nil then
      stock[item] = ns.HaveCount(item)
    end
    return stock[item]
  end
  local function craftCostNow(recipe)
    local cost = 0
    for _, reagent in ipairs(recipe.reagents) do
      local short = reagent.count - owned(reagent.item)
      if short > 0 then
        cost = cost + (Prices.Buy(reagent.item) or 0) * short
      end
    end
    return cost
  end

  local steps, acquired = {}, {}
  local made = {}  -- [item] = true: tools the route has made or bought so far
  local current
  local mode = options.mode or "cheap"

  -- Balanced: what one craft's time is worth, taken as a typical craft's net
  -- cost on this route (at least a few silver), so saving crafts can beat a
  -- slightly cheaper recipe.
  local craftValue = 0
  if mode == "balanced" then
    local costs = {}
    for _, candidate in ipairs(candidates) do
      if candidate.net > 0 then
        table.insert(costs, candidate.net)
      end
    end
    table.sort(costs)
    craftValue = math.max(BALANCED_MIN_CRAFT_VALUE, costs[math.max(1, math.floor(#costs / 2))] or 0)
  end

  while skill < target do
    if skill >= cap then
      if cap >= RANK_CAPS[#RANK_CAPS] then
        break
      end
      table.insert(steps, { kind = "train", at = skill, rank = RANK_NAMES[cap] or "the next rank", skillLine = skillLine })
      cap = nextCap(cap)
      current = nil
    end

    -- Recipes with a cooldown (Transmute: Iron to Gold, an hour each) are only
    -- used when nothing else gives a skill-up here: 16 of them is 16 hours.
    local best, bestScore
    local offers = {}
    -- The tools a recipe needs that you don't have: their cost, whether one has
    -- no known price. nil when you can't make one at this skill.
    local function toolCost(recipe)
      local cost, unsure = 0, false
      for _, tool in ipairs(recipe.tools or {}) do
        if not Recipes.HasTool(tool, made) then
          offers[tool] = offers[tool] or toolOffer(tool, skillLine, skill)
          if offers[tool].how == "later" then
            return nil
          end
          cost = cost + offers[tool].cost + offers[tool].learn
          unsure = unsure or offers[tool].unsure
        end
      end
      return cost, unsure
    end
    local function consider(candidate, allowCooldown, allowUnsure)
      local recipe = candidate.recipe
      local chance = Recipes.Chance(recipe, skill)
      local tools, unsure
      if chance > 0 and (allowCooldown or not candidate.cooldown) then
        tools, unsure = toolCost(recipe)
      end
      if tools and (allowUnsure or not unsure) then
        local gain = Recipes.Gain(recipe, skill)
        local usefulPoints = math.max(1, math.min(recipe.grey, target) - skill)
        local needsLearning = not acquired[recipe] and candidate.how ~= "known"

        -- Money per skill-up, with a recipe's price spread over its points.
        -- "Least spent" leaves out what selling the result brings back.
        local back = mode == "spend" and 0 or candidate.resale
        local money = (craftCostNow(recipe) - back) / chance / gain
        if needsLearning and candidate.acquire > 0 then
          money = money + candidate.acquire / usefulPoints
        end
        -- A tool is kept, and works for other recipes after this one.
        money = money + tools / math.max(1, math.min(TOOL_POINTS, target - skill))
        -- Crafts per skill-up, with a trip to buy a recipe counted as time.
        -- Trainer recipes don't count a trip: you're at the trainer for each
        -- rank anyway, and scoring them like known ones keeps the route the
        -- same after you've learned them.
        local crafts = 1 / (chance * gain)
        if needsLearning and candidate.how ~= "trainer" then
          crafts = crafts + LEARN_TRIP_CRAFTS / usefulPoints
        end

        local score
        if mode == "fast" then
          score = crafts + money * 1e-7  -- money only breaks ties
        elseif mode == "balanced" then
          score = money + crafts * craftValue
        else
          score = money + crafts * 1e-3  -- crafts only break ties
        end
        if not bestScore or score < bestScore then
          best, bestScore = candidate, score
        end
      end
    end
    for _, candidate in ipairs(candidates) do
      consider(candidate, false)
    end
    if not best then
      for _, candidate in ipairs(candidates) do
        consider(candidate, true)
      end
    end
    -- Still nothing: recipes whose tool has no known price.
    if not best then
      for _, candidate in ipairs(candidates) do
        consider(candidate, true, true)
      end
    end

    if not best then
      table.insert(steps, { kind = "stuck", at = skill, skillLine = skillLine })
      break
    end

    local recipe = best.recipe
    for _, tool in ipairs(recipe.tools or {}) do
      if offers[tool] then
        made[offers[tool].item] = true  -- Planner.Finish adds the step for it
      end
    end
    if recipe.item then
      made[recipe.item] = true
    end
    if not acquired[recipe] then
      acquired[recipe] = true
      if best.how ~= "known" then
        table.insert(steps, { kind = "learn", recipe = recipe, cost = best.acquire, how = best.how })
      end
    end

    local chance = Recipes.Chance(recipe, skill)
    local gain = Recipes.Gain(recipe, skill)
    -- A new step when the recipe or its color changes, so failed crafts show:
    -- orange always gives a point, yellow and green less and less often.
    local difficulty = Recipes.Difficulty(recipe, skill)
    if not (current and current.recipe == recipe and current.difficulty == difficulty) then
      current = { kind = "craft", recipe = recipe, from = skill, to = skill, crafts = 0, difficulty = difficulty }
      table.insert(steps, current)
    end
    current.crafts = current.crafts + 1 / chance
    for _, reagent in ipairs(recipe.reagents) do
      stock[reagent.item] = math.max(0, owned(reagent.item) - reagent.count / chance)
    end
    skill = math.min(target, skill + gain)
    current.to = skill
  end

  return Planner.Finish(steps, skill)
end

-- Puts getting a tool (and learning to make it) right before the first recipe
-- that needs it. Done for every route each time it's shown, from what you have
-- now, so a tool you've made is dropped and one you sold comes back.
local function addTools(steps)
  local list, made, learned = {}, {}, {}
  local function learn(step)
    if not learned[step.recipe] then
      learned[step.recipe] = true
      table.insert(list, step)
    end
  end
  local function get(recipe, skill, usedBy)
    for _, tool in ipairs(recipe.tools or {}) do
      if not Recipes.HasTool(tool, made) then
        local offer = toolOffer(tool, usedBy.skillLine, skill)
        made[tool], made[offer.item] = true, true
        if offer.how == "make" then
          get(offer.recipe, skill, usedBy)  -- a tool can need another to make
          if offer.learnHow ~= "known" then
            learn({ kind = "learn", recipe = offer.recipe, cost = offer.learn, how = offer.learnHow })
          end
        end
        table.insert(list, { kind = "tool", item = offer.item, how = offer.how, recipe = offer.recipe, cost = offer.cost,
                             unsure = offer.unsure, usedBy = usedBy })
      end
    end
  end
  for _, step in ipairs(steps) do
    if step.kind == "learn" then
      learn(step)
    else
      if step.kind == "craft" then
        get(step.recipe, step.from, step.recipe)
        if step.recipe.item then
          made[step.recipe.item] = true
        end
      end
      table.insert(list, step)
    end
  end
  return list
end

-- Whole crafts, costs and the shopping list for a list of steps (crafts may be
-- fractional, as expected counts). reached = the skill the steps get to.
function Planner.Finish(steps, reached)
  local total, materials, resale, learning, craftCount = 0, 0, 0, 0, 0
  local needs = Planner.NewMaterials()
  steps = addTools(steps)
  for _, step in ipairs(steps) do
    if step.kind == "learn" then
      total = total + step.cost
      learning = learning + step.cost
    elseif step.kind == "tool" then
      total = total + step.cost
      materials = materials + step.cost
      if step.how == "make" then
        craftCount = craftCount + 1
        step.makes = needs.Add(step.recipe, 1)
      else
        needs.AddItem(step.item, 1)
      end
    elseif step.kind == "craft" then
      step.crafts = math.max(1, math.ceil(step.crafts - 0.05))
      step.each = Prices.CraftCost(step.recipe) or 0
      step.resaleEach = Prices.Resale(step.recipe)
      step.cost = step.crafts * step.each
      step.resale = step.crafts * step.resaleEach
      step.net = step.cost - step.resale
      craftCount = craftCount + step.crafts
      materials = materials + step.cost
      resale = resale + step.resale
      total = total + step.net
      step.makes = needs.Add(step.recipe, step.crafts)
    end
  end

  -- total = recipes + materials - money back from selling what you make.
  return { steps = steps, shopping = needs.shopping, makes = needs.makes, total = total, materials = materials,
           resale = resale, learning = learning, crafts = craftCount, reached = reached }
end

--------------------------------------------------------------------------------
-- Keeping a route: once planned, a route is followed as you level instead of
-- being planned again each time your skill, bags, known recipes or prices
-- change, so what you bought for it stays what it uses. It's planned again
-- when the target, route style or "only recipes I know" changes, when it can't
-- be followed any more, or when you ask.
--------------------------------------------------------------------------------

-- 2: recipes with a cooldown are avoided; 3: tools (runed rods) are planned for
local SAVED_VERSION = 3

-- Expected crafts of a recipe to go from one skill to another, or nil when it
-- stops giving skill-ups before then.
local function expectedCrafts(recipe, from, to)
  local skill, crafts = from, 0
  while skill < to do
    local chance = Recipes.Chance(recipe, skill)
    if chance <= 0 then
      return nil
    end
    crafts = crafts + 1 / chance
    skill = math.min(to, skill + Recipes.Gain(recipe, skill))
  end
  return crafts
end
Planner.ExpectedCrafts = expectedCrafts

local function save(options, steps)
  local list = {}
  for _, step in ipairs(steps) do
    if step.kind == "craft" then
      table.insert(list, { kind = "craft", spell = step.recipe.spell, from = step.from, to = step.to,
                           difficulty = step.difficulty })
    elseif step.kind == "learn" then
      table.insert(list, { kind = "learn", spell = step.recipe.spell, cost = step.cost, how = step.how })
    elseif step.kind == "train" or step.kind == "stuck" then
      table.insert(list, { kind = step.kind, at = step.at, rank = step.rank })
    end
  end
  ns.char.routes[options.skillLine] = { version = SAVED_VERSION, target = options.to, mode = options.mode,
                                        onlyKnown = options.onlyKnown and true or false, from = options.from,
                                        steps = list }
end

-- The rest of a saved route from this skill, or nil when it can't be followed.
local function resume(saved, options)
  local skill, skillLine = options.from, options.skillLine
  if skill < saved.from then
    return nil
  end
  -- Recipes still to be crafted, so learning one you no longer need is dropped.
  local stillUsed = {}
  for _, step in ipairs(saved.steps) do
    if step.kind == "craft" and step.to > skill then
      stillUsed[step.spell] = true
    end
  end
  local steps, reached = {}, skill
  for _, step in ipairs(saved.steps) do
    if step.kind == "craft" then
      if step.to > skill then
        local recipe = Recipes.Get(step.spell)
        local from = math.max(step.from, skill)
        local crafts = recipe and expectedCrafts(recipe, from, step.to)
        if not crafts then
          return nil
        end
        table.insert(steps, { kind = "craft", recipe = recipe, from = from, to = step.to, crafts = crafts,
                              difficulty = step.difficulty })
        reached = math.max(reached, step.to)
      end
    elseif step.kind == "learn" then
      local recipe = Recipes.Get(step.spell)
      if not recipe then
        return nil
      end
      if stillUsed[step.spell] and not Recipes.IsKnown(recipe) then
        -- Planned before the addon knew you can't get this one, or from a
        -- trainer who doesn't teach it.
        local cost, how = acquireCost(recipe)
        if how == "other" or (step.how == "trainer" and how ~= "trainer") then
          return nil
        end
        table.insert(steps, { kind = "learn", recipe = recipe,
                              -- Today's price; the one it was planned with only when there's none now.
                              cost = cost or step.cost, how = cost and how or step.how })
      end
    elseif step.kind == "train" then
      -- Done once you're trained past it.
      if (options.maxRank or skill) <= step.at then
        table.insert(steps, { kind = "train", at = step.at, rank = step.rank, skillLine = skillLine })
      end
    elseif step.kind == "stuck" then
      table.insert(steps, { kind = "stuck", at = step.at, skillLine = skillLine })
    end
  end
  return Planner.Finish(steps, reached)
end

-- The route to follow: the saved one carried on from your skill when it still
-- fits these options, otherwise a new plan (which is saved).
function Planner.Route(options)
  local saved = ns.char and ns.char.routes and ns.char.routes[options.skillLine]
  if saved and saved.version == SAVED_VERSION and saved.target == options.to and saved.mode == options.mode
      and saved.onlyKnown == (options.onlyKnown and true or false) then
    local ok, result = pcall(resume, saved, options)
    if ok and result then
      return result
    end
  end
  local result = Planner.Plan(options)
  if ns.char and ns.char.routes then
    save(options, result.steps)
  end
  return result
end

-- Forget the saved route, so the next one is planned from scratch.
function Planner.Forget(skillLine)
  if ns.char and ns.char.routes then
    ns.char.routes[skillLine] = nil
  end
end

local MAX_MAKE_DEPTH = 4

-- A list of { item, recipe, count, crafts } where each item has one entry.
local function makeList()
  local list, index = {}, {}
  return list, function(item, recipe, count, crafts)
    local make = index[item]
    if not make then
      make = { item = item, recipe = recipe, count = 0, crafts = 0 }
      index[item] = make
      table.insert(list, make)
    end
    make.count = make.count + count
    make.crafts = make.crafts + crafts
  end
end

--[[
Turns what a route uses into what to get: a material that's cheaper to make
yourself (Bolt of Woolen Cloth for a tailor) is swapped for its own materials,
after using the ones you already have.

Returns an object for adding what each step uses, in order:
  shopping = list of { item, count }, before subtracting what you have
  makes    = list of { item, recipe, count, crafts }: what to make first
  Add(recipe, crafts) -> the makes for just that step
  AddItem(item, count): something to buy as it is
]]
function Planner.NewMaterials()
  local shopping, shoppingIndex = {}, {}
  local makes, addMake = makeList()
  local used = {}   -- [item] = how many of what you have are spoken for
  local extra = {}  -- [item] = left over from making more than was needed

  local function addShopping(item, count)
    local entry = shoppingIndex[item]
    if not entry then
      entry = { item = item, count = 0 }
      shoppingIndex[item] = entry
      table.insert(shopping, entry)
    end
    entry.count = entry.count + count
  end

  local function expand(item, count, depth, addStepMake)
    local _, source, recipe = Prices.Buy(item)
    if source ~= "craft" or not recipe or depth >= MAX_MAKE_DEPTH then
      addShopping(item, count)
      return
    end
    -- Use what you have first; it stays on the list (as covered).
    local spare = math.max(0, ns.HaveCount(item) - (used[item] or 0))
    local fromStock = math.min(spare, count)
    if fromStock > 0 then
      used[item] = (used[item] or 0) + fromStock
      addShopping(item, fromStock)
    end
    local short = count - fromStock
    local fromExtra = math.min(extra[item] or 0, short)
    short = short - fromExtra
    extra[item] = (extra[item] or 0) - fromExtra
    if short <= 0 then
      return
    end
    local crafts = math.ceil(short / recipe.count)
    extra[item] = extra[item] + crafts * recipe.count - short
    for _, reagent in ipairs(recipe.reagents) do
      expand(reagent.item, reagent.count * crafts, depth + 1, addStepMake)
    end
    -- After its own materials, so what to make first is first.
    addMake(item, recipe, short, crafts)
    addStepMake(item, recipe, short, crafts)
  end

  local materials = { shopping = shopping, makes = makes, AddItem = addShopping }
  function materials.Add(recipe, crafts)
    local stepMakes, addStepMake = makeList()
    for _, reagent in ipairs(recipe.reagents) do
      expand(reagent.item, reagent.count * crafts, 0, addStepMake)
    end
    return stepMakes
  end
  return materials
end

-- Materials for crafting a recipe some number of times: list of { item, count },
-- with materials that are cheaper to make swapped for their own (see
-- NewMaterials), and the list of what to make first.
function Planner.Materials(recipe, crafts)
  local materials = Planner.NewMaterials()
  materials.Add(recipe, crafts)
  return materials.shopping, materials.makes
end
