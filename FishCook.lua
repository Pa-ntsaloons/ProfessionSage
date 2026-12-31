local _, ns = ...

local Recipes, Planner = ns.Recipes, ns.Planner

--------------------------------------------------------------------------------
-- Fish + cook: one guide that levels Fishing and Cooking together. It goes
-- through the fishing ranges and, in each, says which fish to keep and what to
-- cook with them, with the ranks and recipes to learn on the way.
--------------------------------------------------------------------------------

local FishCook = {}
ns.FishCook = FishCook

local FISHING, COOKING = 356, 185
FishCook.FISHING, FishCook.COOKING = FISHING, COOKING

-- The fish to cook: skill needed where they're caught, the water they live in
-- and the recipe. Left out: fish only in season (Summer Bass, Winter Squid) or
-- mostly in pools (sagefish), and recipes that take more than a vendor sells.
local FISH = {
  { item = 6291, need = 1, water = "inland", recipe = 7751 },    -- Brilliant Smallfish
  { item = 6303, need = 1, water = "coast", recipe = 7752 },     -- Slitherskin Mackerel
  { item = 6289, need = 1, water = "inland", recipe = 7753 },    -- Longjaw Mud Snapper
  { item = 6361, need = 1, water = "coast", recipe = 7827 },     -- Rainbow Fin Albacore
  { item = 6308, need = 75, water = "inland", recipe = 7755 },   -- Bristle Whisker Catfish
  { item = 6362, need = 150, water = "coast", recipe = 7828 },   -- Rockscale Cod
  { item = 8365, need = 150, water = "inland", recipe = 20916 }, -- Mithril Head Trout
  { item = 4603, need = 150, water = "coast", recipe = 18238 },  -- Spotted Yellowtail
  { item = 13758, need = 225, water = "inland", recipe = 18241 }, -- Redgill
  { item = 13754, need = 225, water = "coast", recipe = 18239 }, -- Glossy Mightfish
  { item = 13759, need = 225, water = "inland", recipe = 18243, time = "Caught at night (6 pm to 6 am)." }, -- Nightfin Snapper
  { item = 13760, need = 225, water = "inland", recipe = 18244, time = "Caught by day (6 am to 6 pm)." },   -- Sunscale Salmon
  { item = 13889, need = 225, water = "inland", recipe = 18247 }, -- Whitescale Salmon
}
FishCook.WATER = { inland = "lakes and rivers", coast = "coast" }

local LEARN_TRIP = 8          -- buying a recipe, in crafts' worth of time

-- The cooking steps from one skill to another using only fish:
-- { recipe, fish, from, to, crafts }, in order. Stops where no fish gives
-- skill-ups. A step ends where a rank has to be trained first.
local function planCooking(from, to, maxRank)
  local steps, skill, highest = {}, from, 0
  local current, bought = nil, {}
  local capped = {}  -- [skill] = a rank you still need stops you here
  for _, step in ipairs(ns.RANK_STEPS) do
    capped[step.at] = maxRank <= step.at
  end
  while skill < to do
    local best, bestScore
    for _, fish in ipairs(FISH) do
      local recipe = Recipes.Get(fish.recipe)
      local chance = recipe and Recipes.Chance(recipe, skill) or 0
      if chance > 0 then
        local score = 1 / chance
        if not bought[recipe] and not Recipes.IsKnown(recipe) then
          score = score + LEARN_TRIP / math.max(1, math.min(recipe.grey, to) - skill)
        end
        -- Don't jump ahead to better waters while these still give points; a
        -- fish that only bites at some hours is worth a little less.
        score = score + (fish.need > highest and 0.5 or 0) + (fish.time and 0.25 or 0)
        if current and current.recipe == recipe then
          score = score - 0.1
        end
        if not bestScore or score < bestScore then
          best, bestScore = { recipe = recipe, fish = fish }, score
        end
      end
    end
    if not best then
      break
    end
    bought[best.recipe] = true
    highest = math.max(highest, best.fish.need)
    if not current or current.recipe ~= best.recipe or capped[skill] then
      current = { recipe = best.recipe, fish = best.fish, from = skill, to = skill, crafts = 0 }
      table.insert(steps, current)
    end
    current.crafts = current.crafts + 1 / Recipes.Chance(best.recipe, skill)
    skill = math.min(to, skill + Recipes.Gain(best.recipe, skill))
    current.to = skill
  end
  for _, step in ipairs(steps) do
    step.crafts = math.ceil(step.crafts - 0.05)
  end
  return steps, skill
end

-- Adds a "train" row for each rank cap of a profession, once, when the guide
-- gets to the skill where it stops you.
local function rankTrainer(entries, skillLine, skill, maxRank, target)
  local caps, nextCap = {}, 1
  for _, step in ipairs(ns.RANK_STEPS) do
    if step.at >= skill and step.at < target and maxRank <= step.at then
      table.insert(caps, step)
    end
  end
  return function(at)
    while caps[nextCap] and caps[nextCap].at <= at do
      table.insert(entries, { kind = "train", rank = caps[nextCap].name, at = caps[nextCap].at,
                              skillLine = skillLine, showProfession = true })
      nextCap = nextCap + 1
    end
  end
end

-- The rows of the guide to take both professions to `target`, and a summary:
-- { fishing, cooking, cookingReached, fish } (skills, and fish to cook).
function FishCook.Entries(target)
  local fishing, fishingMax = ns.GetProfessionSkill(FISHING)
  local cooking, cookingMax = ns.GetProfessionSkill(COOKING)
  local entries = {}
  if not fishing then
    table.insert(entries, { kind = "note", text = "You don't have Fishing yet: learn it from a fishing trainer." })
  end
  if not cooking then
    table.insert(entries, { kind = "note", text = "You don't have Cooking yet: learn it from a cooking trainer." })
  end
  fishing, fishingMax = fishing or 1, fishingMax or 75
  cooking, cookingMax = cooking or 1, cookingMax or 75

  local brackets, _, hasCounts = ns.GatheringGuide(FISHING, 1)  -- all of them
  local steps, cookingReached = planCooking(cooking, target, cookingMax)
  local trainFishing = rankTrainer(entries, FISHING, fishing, fishingMax, target)
  local trainCooking = rankTrainer(entries, COOKING, cooking, cookingMax, target)
  local learned, left = {}, {}
  for _, step in ipairs(steps) do
    if not left[step.fish.item] then
      left[step.fish.item] = ns.HaveCount(step.fish.item)
    end
  end

  local nextStep, total = 1, 0
  for index, bracket in ipairs(brackets) do
    local last = index == #brackets
    -- The cooking steps whose fish you can catch by now.
    local here = {}
    while steps[nextStep] and (last or steps[nextStep].fish.need < bracket.to) do
      table.insert(here, steps[nextStep])
      nextStep = nextStep + 1
    end
    local levelsFishing = bracket.to > fishing and bracket.from < target
    if levelsFishing or #here > 0 then
      local from, to = math.max(bracket.from, math.min(fishing, bracket.to)), math.min(bracket.to, target)
      if levelsFishing then
        trainFishing(from)
      end
      table.insert(entries, {
        kind = "bracket", from = bracket.from, to = to, skill = fishing, maxRank = fishingMax, skillLine = FISHING,
        current = levelsFishing and fishing >= bracket.from, items = {}, nextBracket = brackets[index + 1],
        title = levelsFishing and string.format("Fishing %d - %d", from, to) or string.format("For Cooking %d - %d", here[1].from, here[#here].to),
        forCooking = not levelsFishing,
      })
      table.insert(entries, { kind = "zones", from = bracket.from, to = bracket.to, zones = bracket.zones,
                              hasCounts = hasCounts, skillLine = FISHING, items = {}, skill = fishing })
      if #here == 0 then
        table.insert(entries, { kind = "note", text = "Keep fishing: nothing to cook for skill here." })
      end
      for _, step in ipairs(here) do
        local recipe, fish = step.recipe, step.fish
        trainCooking(step.from)
        if not learned[recipe] and not Recipes.IsKnown(recipe) then
          learned[recipe] = true
          local cost, how = Planner.AcquireCost(recipe)
          if not cost and recipe.recipeVendorPrice then
            cost, how = recipe.recipeVendorPrice, "vendor"  -- vendors sell all of these
          end
          table.insert(entries, { kind = "learn", recipe = recipe, cost = cost or 0, how = how, showProfession = true })
        end
        local have = math.min(left[fish.item], step.crafts)
        left[fish.item] = left[fish.item] - have
        table.insert(entries, { kind = "catch", item = fish.item, fish = fish, count = step.crafts, have = have })
        table.insert(entries, { kind = "cook", recipe = recipe, crafts = step.crafts, from = step.from, to = step.to,
                                fish = fish.item })
        trainCooking(step.to)
        total = total + step.crafts
      end
      if levelsFishing then
        trainFishing(to)
      end
    end
  end
  if cooking < target and cookingReached < target then
    table.insert(entries, { kind = "note", text = string.format(
      "Fish take Cooking to %d. Use the Cooking route for the rest.", cookingReached) })
  end
  return entries, { fishing = fishing, cooking = cooking, cookingReached = cookingReached, fish = total }
end
