local _, ns = ...

--------------------------------------------------------------------------------
-- Leveling guides you make, import or share: an ordered list of steps, each
-- taking a profession up to a skill. A step crafts a recipe, or gathers in a
-- zone (herbs, ore, skins, fish). A guide can combine a gathering profession
-- with the one that uses what it gathers (Skinning and Leatherworking); each
-- step then raises its own profession. Followed like a kept route (see
-- Planner.Route): from your skill, with crafts, costs, learn and train steps
-- worked out live.
--
-- Saved account-wide in ns.db.guides = { [id] = guide }, where
-- guide = { id, name, skillLine, partner (the combined profession, or nil),
--           from, steps = { { spell, to } or { zone, area, skillLine, to }, ... } }.
-- The guide each character follows per profession is ns.char.activeGuides.
--------------------------------------------------------------------------------

local Guides = {}
ns.Guides = Guides

local Recipes, Planner = ns.Recipes, ns.Planner

local EXPORT_PREFIX = "PSG2"
local OLD_PREFIX = "PSG1"  -- recipes only, no combined profession
local MAX_STEPS = 200
local MAX_NAME = 60

local function changed()
  ns.Fire("GUIDES_CHANGED")
end

local function clampSkill(value)
  return math.max(1, math.min(ns.MAX_SKILL, math.floor(tonumber(value) or 1)))
end

-- Professions a guide can combine: a gathering one and what uses its haul.
Guides.PAIRS = {
  [393] = { 165 }, [165] = { 393 },           -- Skinning, Leatherworking
  [186] = { 164, 202 }, [164] = { 186 },      -- Mining, Blacksmithing, Engineering
  [202] = { 186 },
  [182] = { 171 }, [171] = { 182 },           -- Herbalism, Alchemy
  [356] = { 185 }, [185] = { 356 },           -- Fishing, Cooking
}

-- The profession a step raises.
function Guides.StepSkillLine(step)
  if step.zone then
    return step.skillLine
  end
  local recipe = Recipes.Get(step.spell)
  return recipe and recipe.skillLine
end

-- Whether a guide has steps for this profession.
local function inGuide(guide, skillLine)
  return guide.skillLine == skillLine or guide.partner == skillLine
end
Guides.Covers = inGuide

--------------------------------------------------------------------------------
-- Saved guides
--------------------------------------------------------------------------------

function Guides.Get(id)
  return id and ns.db.guides[id] or nil
end

-- Guides for one profession, combined ones included, by name.
function Guides.List(skillLine)
  local list = {}
  for _, guide in pairs(ns.db.guides) do
    if inGuide(guide, skillLine) then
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

-- Following a combined guide follows it in both its professions.
function Guides.SetActive(skillLine, id)
  ns.char.activeGuides[skillLine] = id
  local guide = Guides.Get(id)
  if guide and guide.partner then
    ns.char.activeGuides[guide.skillLine] = id
    ns.char.activeGuides[guide.partner] = id
  end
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

function Guides.Create(skillLine, name, from, steps, partner)
  local id = (ns.db.nextGuideId or 1)
  ns.db.nextGuideId = id + 1
  local guide = {
    id = id,
    name = uniqueName(skillLine, strtrim(name or "") ~= "" and name:sub(1, MAX_NAME) or "My guide"),
    skillLine = skillLine,
    partner = partner,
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

-- A guide from the gathering guide: the first zone of each skill range from
-- your skill on, gathered there up to the end of the range.
function Guides.FromGathering(skillLine, skill, name)
  local steps = {}
  for _, bracket in ipairs(ns.GatheringGuide(skillLine, skill) or {}) do
    local zone = bracket.zones[1]
    if zone and bracket.to > skill then
      table.insert(steps, { zone = zone.name, skillLine = skillLine, to = bracket.to })
    end
  end
  return Guides.Create(skillLine, name, skill, steps)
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

-- Where the last step for a profession ends: what a new step starts from.
local function lastSkill(guide, skillLine)
  for index = #guide.steps, 1, -1 do
    if Guides.StepSkillLine(guide.steps[index]) == skillLine then
      return guide.steps[index].to
    end
  end
  return skillLine == guide.skillLine and guide.from or 1
end
Guides.LastSkill = lastSkill

-- Adds a recipe at the end, crafted 10 points past the last step (or up to
-- where it turns grey, if that's sooner).
function Guides.AddStep(guide, recipe)
  if #guide.steps >= MAX_STEPS then
    return false
  end
  local start = lastSkill(guide, recipe.skillLine)
  local to = math.min(ns.MAX_SKILL, math.max(start + 1, math.min(recipe.grey, start + 10)))
  table.insert(guide.steps, { spell = recipe.spell, to = to })
  changed()
  return true
end

-- Adds a zone to gather in at the end: up to the end of the zone's skill
-- range, or 10 points past the last step if that's already further.
function Guides.AddZone(guide, skillLine, zone, rangeTo)
  if #guide.steps >= MAX_STEPS then
    return false
  end
  local start = lastSkill(guide, skillLine)
  local to = math.min(ns.MAX_SKILL, (rangeTo and rangeTo > start) and rangeTo or start + 10)
  table.insert(guide.steps, { zone = zone, skillLine = skillLine, to = to })
  changed()
  return true
end

-- The area or mobs a zone step is about ("raptors near the Crossroads").
function Guides.SetStepArea(guide, index, text)
  local step = guide.steps[index]
  text = strtrim(text or ""):sub(1, MAX_NAME)
  if step and step.zone and (step.area or "") ~= text then
    step.area = text ~= "" and text or nil
    changed()
  end
end

-- Combines the guide with another profession, or stops (nil): that
-- profession's steps are then removed.
function Guides.SetPartner(guide, partner)
  if guide.partner == partner then
    return
  end
  local old = guide.partner
  guide.partner = partner
  for index = #guide.steps, 1, -1 do
    local skillLine = Guides.StepSkillLine(guide.steps[index])
    if skillLine and skillLine == old then
      table.remove(guide.steps, index)
    end
  end
  if old then
    for skillLine, active in pairs(ns.char.activeGuides) do
      if active == guide.id and skillLine == old then
        ns.char.activeGuides[skillLine] = nil
      end
    end
  end
  changed()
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
-- it ends at in the open profession. Steps a recipe can't take you through (it
-- turns grey first, or you can't learn it yet) still show, marked unsure, with
-- one craft per point. In a combined guide each step starts where that
-- profession's last step ended, or at your skill in it.
function Guides.Follow(guide, skill, maxRank, openSkillLine)
  openSkillLine = openSkillLine or guide.skillLine
  local combined = guide.partner ~= nil
  local steps, learned, state = {}, {}, {}
  local function stateOf(skillLine)
    local s = state[skillLine]
    if not s then
      local now, max = skill, maxRank
      if skillLine ~= openSkillLine then
        now, max = ns.GetProfessionSkill(skillLine)
      end
      now = now or 1
      s = { skill = now, cap = math.max(max or now, now), reached = now,
            previous = skillLine == guide.skillLine and (guide.from or 1) or 1 }
      state[skillLine] = s
    end
    return s
  end
  -- Adds the step's rows from one skill to another, split wherever a rank
  -- has to be trained first. add(at, stop) adds one part.
  local function eachPart(s, skillLine, from, to, add)
    local at = from
    while at < to do
      if at >= s.cap and s.cap < ns.MAX_SKILL then
        table.insert(steps, { kind = "train", at = s.cap, rank = Planner.RankName(s.cap), skillLine = skillLine,
                              showProfession = combined })
        s.cap = Planner.NextCap(s.cap)
      end
      local stop = s.cap > at and math.min(to, s.cap) or to
      add(at, stop)
      at = stop
    end
  end

  for _, entry in ipairs(guide.steps) do
    local skillLine = Guides.StepSkillLine(entry)
    if skillLine then
      local s = stateOf(skillLine)
      local from = math.max(s.previous, s.skill)
      local to = math.min(entry.to, ns.MAX_SKILL)
      s.previous = math.max(s.previous, to)
      if to > from then
        if entry.zone then
          eachPart(s, skillLine, from, to, function(at, stop)
            table.insert(steps, { kind = "zone", skillLine = skillLine, zone = entry.zone, area = entry.area,
                                  from = at, to = stop, skill = s.skill, showProfession = combined,
                                  items = ns.GatheringZoneItems(skillLine, entry.zone, at, stop) })
          end)
        else
          local recipe = Recipes.Get(entry.spell)
          if not learned[recipe] and not Recipes.IsKnown(recipe) then
            learned[recipe] = true
            local cost, how = Planner.AcquireCost(recipe)
            table.insert(steps, { kind = "learn", recipe = recipe, cost = cost or 0, how = how })
          end
          eachPart(s, skillLine, from, to, function(at, stop)
            local crafts = Planner.ExpectedCrafts(recipe, at, stop)
            table.insert(steps, { kind = "craft", recipe = recipe, from = at, to = stop, crafts = crafts or (stop - at),
                                  unsure = crafts == nil, difficulty = Recipes.Difficulty(recipe, at) })
          end)
        end
        s.reached = math.max(s.reached, to)
      end
    end
  end
  local open = stateOf(openSkillLine)
  return Planner.Finish(steps, open.reached), math.max(open.reached, skill + 1)
end

--------------------------------------------------------------------------------
-- Sharing: one line of text,
--   PSG2;<skill line>;<combined profession or 0>;<starts at>;<name>;<step>,<step>,...
-- where a step is <spell>-<to> or z<skill line>~<zone>~<area>~<to>, with %
-- and the separators in names written as %25, %3B, %2C and %7E. Guides
-- shared as PSG1 (no combined profession, recipes only) still import.
--------------------------------------------------------------------------------

local function escape(text)
  return (text:gsub("%%", "%%25"):gsub(";", "%%3B"):gsub(",", "%%2C"):gsub("~", "%%7E"):gsub("[\r\n]", " "))
end

local function unescape(text)
  return (text:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

function Guides.Export(guide)
  local parts = {}
  for _, step in ipairs(guide.steps) do
    if step.zone then
      table.insert(parts, string.format("z%d~%s~%s~%d", step.skillLine, escape(step.zone), escape(step.area or ""), step.to))
    else
      table.insert(parts, step.spell .. "-" .. step.to)
    end
  end
  return table.concat({ EXPORT_PREFIX, guide.skillLine, guide.partner or 0, guide.from or 1, escape(guide.name or ""),
                        table.concat(parts, ",") }, ";")
end

local function knownProfession(skillLine)
  return skillLine and (ns.RECIPES[skillLine] or ns.GATHERING[skillLine]) and true or false
end

-- Reads a shared guide and saves it. Returns the guide and a note about steps
-- left out, or nil and why it couldn't be read.
function Guides.Import(text)
  text = strtrim(((text or ""):gsub("[\r\n]", "")))
  local skillLine, partner, from, name, body
  local prefix = text:match("^(%w+);")
  if prefix == EXPORT_PREFIX then
    skillLine, partner, from, name, body = text:match("^%w+;(%d+);(%d+);(%d+);([^;]*);(.*)$")
  elseif prefix == OLD_PREFIX then
    skillLine, from, name, body = text:match("^%w+;(%d+);(%d+);([^;]*);(.*)$")
  else
    return nil, "That isn't a Profession Sage guide. It should start with \"" .. EXPORT_PREFIX .. ";\"."
  end
  skillLine, partner = tonumber(skillLine), tonumber(partner)
  partner = partner ~= 0 and partner or nil
  if not body or not knownProfession(skillLine) or (partner and not knownProfession(partner)) then
    return nil, "That guide is for a profession Profession Sage doesn't know."
  end
  local steps, skipped = {}, 0
  for token in body:gmatch("[^,]+") do
    local step
    local zoneLine, zone, area, zoneTo = token:match("^z(%d+)~([^~]*)~([^~]*)~(%d+)$")
    if zoneLine then
      zoneLine = tonumber(zoneLine)
      if (zoneLine == skillLine or zoneLine == partner) and ns.GATHERING[zoneLine] and zone ~= "" then
        area = unescape(area)
        step = { zone = unescape(zone), area = area ~= "" and area or nil, skillLine = zoneLine, to = clampSkill(zoneTo) }
      end
    else
      local spell, to = token:match("^(%d+)%-(%d+)$")
      local recipe = spell and Recipes.Get(tonumber(spell))
      if recipe and (recipe.skillLine == skillLine or recipe.skillLine == partner) then
        step = { spell = recipe.spell, to = clampSkill(to) }
      end
    end
    if step and #steps < MAX_STEPS then
      table.insert(steps, step)
    else
      skipped = skipped + 1
    end
  end
  if #steps == 0 then
    return nil, "That guide has no steps Profession Sage knows."
  end
  local guide = Guides.Create(skillLine, unescape(name), from, steps, partner)
  local note = skipped > 0 and string.format("%d step%s left out: recipes this character can't learn or that aren't in this version.",
    skipped, skipped == 1 and " was" or "s were") or nil
  return guide, note
end
