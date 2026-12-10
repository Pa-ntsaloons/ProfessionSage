local _, ns = ...

--------------------------------------------------------------------------------
-- Leveling guides you make, import or share: an ordered list of recipes, each
-- crafted up to a skill. Followed like a kept route (see Planner.Route): from
-- your skill, with crafts, costs, learn and train steps worked out live.
--
-- Saved account-wide in ns.db.guides = { [id] = guide }, where
-- guide = { id, name, skillLine, from, steps = { { spell, to }, ... } }.
-- The guide each character follows per profession is ns.char.activeGuides.
--------------------------------------------------------------------------------

local Guides = {}
ns.Guides = Guides

local Recipes, Planner = ns.Recipes, ns.Planner

local EXPORT_PREFIX = "PSG1"
local MAX_STEPS = 200
local MAX_NAME = 60

local function changed()
  ns.Fire("GUIDES_CHANGED")
end

local function clampSkill(value)
  return math.max(1, math.min(ns.MAX_SKILL, math.floor(tonumber(value) or 1)))
end

--------------------------------------------------------------------------------
-- Saved guides
--------------------------------------------------------------------------------

function Guides.Get(id)
  return id and ns.db.guides[id] or nil
end

-- Guides for one profession, by name.
function Guides.List(skillLine)
  local list = {}
  for _, guide in pairs(ns.db.guides) do
    if guide.skillLine == skillLine then
      table.insert(list, guide)
    end
  end
  table.sort(list, function(a, b) return (a.name or ""):lower() < (b.name or ""):lower() end)
  return list
end

-- The guide this character follows for a profession, or nil for Profession
-- Sage's own route.
function Guides.Active(skillLine)
  local id = ns.char.activeGuides[skillLine]
  local guide = Guides.Get(id)
  if id and not guide then
    ns.char.activeGuides[skillLine] = nil
  end
  return guide
end

function Guides.SetActive(skillLine, id)
  ns.char.activeGuides[skillLine] = id
  changed()
end

local function uniqueName(skillLine, name)
  local taken = {}
  for _, guide in ipairs(Guides.List(skillLine)) do
    taken[guide.name] = true
  end
  if not taken[name] then
    return name
  end
  local n = 2
  while taken[name .. " " .. n] do
    n = n + 1
  end
  return name .. " " .. n
end

function Guides.Create(skillLine, name, from, steps)
  local id = (ns.db.nextGuideId or 1)
  ns.db.nextGuideId = id + 1
  local guide = {
    id = id,
    name = uniqueName(skillLine, strtrim(name or "") ~= "" and name:sub(1, MAX_NAME) or "My guide"),
    skillLine = skillLine,
    from = clampSkill(from or 1),
    steps = steps or {},
  }
  ns.db.guides[id] = guide
  changed()
  return guide
end

function Guides.Delete(id)
  local guide = Guides.Get(id)
  if not guide then
    return
  end
  ns.db.guides[id] = nil
  for skillLine, active in pairs(ns.char.activeGuides) do
    if active == id then
      ns.char.activeGuides[skillLine] = nil
    end
  end
  changed()
end

-- A guide from a planned route: its craft steps, with a recipe's steps of
-- different colors merged into one.
function Guides.FromRoute(skillLine, result, from, name)
  local steps = {}
  for _, step in ipairs(result and result.steps or {}) do
    if step.kind == "craft" then
      local last = steps[#steps]
      if last and last.spell == step.recipe.spell then
        last.to = step.to
      else
        table.insert(steps, { spell = step.recipe.spell, to = step.to })
      end
    end
  end
  return Guides.Create(skillLine, name, from, steps)
end

--------------------------------------------------------------------------------
-- Editing (each call saves and refreshes what follows the guide)
--------------------------------------------------------------------------------

function Guides.Rename(guide, name)
  name = strtrim(name or "")
  if name ~= "" and name ~= guide.name then
    guide.name = name:sub(1, MAX_NAME)
    changed()
  end
end

function Guides.SetFrom(guide, from)
  guide.from = clampSkill(from)
  changed()
end

-- Adds a recipe at the end, crafted 10 points past the last step (or up to
-- where it turns grey, if that's sooner).
function Guides.AddStep(guide, recipe)
  if #guide.steps >= MAX_STEPS then
    return false
  end
  local last = guide.steps[#guide.steps]
  local start = last and last.to or guide.from
  local to = math.min(ns.MAX_SKILL, math.max(start + 1, math.min(recipe.grey, start + 10)))
  table.insert(guide.steps, { spell = recipe.spell, to = to })
  changed()
  return true
end

function Guides.SetStepTo(guide, index, to)
  local step = guide.steps[index]
  if step then
    step.to = clampSkill(to)
    changed()
  end
end

function Guides.MoveStep(guide, index, delta)
  local other = index + delta
  if guide.steps[index] and guide.steps[other] then
    guide.steps[index], guide.steps[other] = guide.steps[other], guide.steps[index]
    changed()
  end
end

function Guides.RemoveStep(guide, index)
  if guide.steps[index] then
    table.remove(guide.steps, index)
    changed()
  end
end

--------------------------------------------------------------------------------
-- Following a guide
--------------------------------------------------------------------------------

-- The guide's route from your skill, like Planner.Plan's result, and the skill
-- it ends at. Steps a recipe can't take you through (it turns grey first, or
-- you can't learn it yet) still show, marked unsure, with one craft per point.
function Guides.Follow(guide, skill, maxRank)
  local steps, learned = {}, {}
  local cap = math.max(maxRank or skill, skill)
  local previous = guide.from or 1
  local reached = skill
  for _, entry in ipairs(guide.steps) do
    local recipe = Recipes.Get(entry.spell)
    local from = math.max(previous, skill)
    local to = math.min(entry.to, ns.MAX_SKILL)
    previous = math.max(previous, to)
    if recipe and to > from then
      if not learned[recipe] and not Recipes.IsKnown(recipe) then
        learned[recipe] = true
        local cost, how = Planner.AcquireCost(recipe)
        table.insert(steps, { kind = "learn", recipe = recipe, cost = cost or 0, how = how })
      end
      -- Split the step wherever a rank has to be trained first.
      local at = from
      while at < to do
        if at >= cap and cap < ns.MAX_SKILL then
          table.insert(steps, { kind = "train", at = cap, rank = Planner.RankName(cap), skillLine = guide.skillLine })
          cap = Planner.NextCap(cap)
        end
        local stop = cap > at and math.min(to, cap) or to
        local crafts = Planner.ExpectedCrafts(recipe, at, stop)
        table.insert(steps, { kind = "craft", recipe = recipe, from = at, to = stop, crafts = crafts or (stop - at),
                              unsure = crafts == nil, difficulty = Recipes.Difficulty(recipe, at) })
        at = stop
      end
      reached = math.max(reached, to)
    end
  end
  return Planner.Finish(steps, reached), math.max(reached, skill + 1)
end

--------------------------------------------------------------------------------
-- Sharing: one line of text,
--   PSG1;<skill line>;<starts at>;<name>;<spell>-<to>,<spell>-<to>,...
-- with % and ; in the name written as %25 and %3B.
--------------------------------------------------------------------------------

local function escape(text)
  return (text:gsub("%%", "%%25"):gsub(";", "%%3B"):gsub("[\r\n]", " "))
end

local function unescape(text)
  return (text:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

function Guides.Export(guide)
  local parts = {}
  for _, step in ipairs(guide.steps) do
    table.insert(parts, step.spell .. "-" .. step.to)
  end
  return table.concat({ EXPORT_PREFIX, guide.skillLine, guide.from or 1, escape(guide.name or ""),
                        table.concat(parts, ",") }, ";")
end

-- Reads a shared guide and saves it. Returns the guide and a note about steps
-- left out, or nil and why it couldn't be read.
function Guides.Import(text)
  text = strtrim(((text or ""):gsub("[\r\n]", "")))
  local prefix, skillLine, from, name, body = text:match("^(%w+);(%d+);(%d+);([^;]*);(.*)$")
  if prefix ~= EXPORT_PREFIX then
    return nil, "That isn't a Profession Sage guide. It should start with \"" .. EXPORT_PREFIX .. ";\"."
  end
  skillLine = tonumber(skillLine)
  if not ns.RECIPES[skillLine] then
    return nil, "That guide is for a profession Profession Sage doesn't know."
  end
  local steps, skipped = {}, 0
  for spell, to in body:gmatch("(%d+)%-(%d+)") do
    local recipe = Recipes.Get(tonumber(spell))
    if recipe and recipe.skillLine == skillLine and #steps < MAX_STEPS then
      table.insert(steps, { spell = recipe.spell, to = clampSkill(to) })
    else
      skipped = skipped + 1
    end
  end
  if #steps == 0 then
    return nil, "That guide has no recipes Profession Sage knows."
  end
  local guide = Guides.Create(skillLine, unescape(name), from, steps)
  local note = skipped > 0 and string.format("%d step%s left out: recipes this character can't learn or that aren't in this version.",
    skipped, skipped == 1 and " was" or "s were") or nil
  return guide, note
end
