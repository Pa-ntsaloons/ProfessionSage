local _, ns = ...

--------------------------------------------------------------------------------
-- The guides window: pick the guide to follow for the open profession, make
-- one from the planned route or from scratch, change its steps, and share it
-- as a line of text.
--------------------------------------------------------------------------------

local GuidesUI = {}
ns.GuidesUI = GuidesUI

local Guides, Recipes = ns.Guides, ns.Recipes

local WIDTH, HEIGHT = 400, 470
local ROW_HEIGHT = 26
local ICON_UNKNOWN = 134400

local frame, title, views = nil, nil, {}
local skillLine, editing, textMode

local function professionName()
  return ns.PROFESSION_NAMES[skillLine] or "this profession"
end

-- "Skinning + Leatherworking" for a combined guide, else its profession.
local function guideProfessions(guide)
  local name = ns.PROFESSION_NAMES[guide.skillLine] or ""
  if guide.partner then
    return name .. " + " .. (ns.PROFESSION_NAMES[guide.partner] or "")
  end
  return name
end

-- The words for gathering in a zone, by profession.
local GATHER_VERBS = { [182] = "Herbs in", [186] = "Mine in", [393] = "Skin in", [356] = "Fish in" }
GuidesUI.GATHER_VERBS = GATHER_VERBS

local function button(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function tooltip(widget, heading, text)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(heading)
    if text then
      GameTooltip:AddLine(text, 1, 1, 1, true)
    end
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", GameTooltip_Hide)
end

-- A scrolling list area: returns the scroll frame and its content.
local function scrollArea(parent, top, bottom)
  local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 14, top)
  scroll:SetPoint("BOTTOMRIGHT", -34, bottom)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(WIDTH - 50, 1)
  scroll:SetScrollChild(content)
  return scroll, content
end

local function showView(name)
  for key, view in pairs(views) do
    view:SetShown(key == name)
  end
end

local renderList, renderEditor

--------------------------------------------------------------------------------
-- List of guides
--------------------------------------------------------------------------------

local listRows = {}

local function listRow(content, index)
  local row = listRows[index]
  if row then
    return row
  end
  row = CreateFrame("Button", nil, content)
  row:SetSize(WIDTH - 50, ROW_HEIGHT)
  row:SetPoint("TOPLEFT", 0, -(index - 1) * (ROW_HEIGHT + 2))
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.check = row:CreateTexture(nil, "ARTWORK")
  row.check:SetSize(16, 16)
  row.check:SetPoint("LEFT", 4, 0)
  row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
  row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  row.name:SetPoint("TOPLEFT", 24, -2)
  row.name:SetPoint("RIGHT", -140, 0)
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)
  row.info = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
  row.info:SetJustifyH("LEFT")
  row.delete = CreateFrame("Button", nil, row, "UIPanelCloseButton")
  row.delete:SetSize(24, 24)
  row.delete:SetPoint("RIGHT", 0, 0)
  row.share = button(row, "Share", 52)
  row.share:SetPoint("RIGHT", row.delete, "LEFT", -2, 0)
  row.edit = button(row, "Edit", 44)
  row.edit:SetPoint("RIGHT", row.share, "LEFT", -2, 0)
  listRows[index] = row
  return row
end

local function guideRange(guide)
  local text = string.format("%d step%s, %d-%d", #guide.steps, #guide.steps == 1 and "" or "s",
    guide.from or 1, Guides.LastSkill(guide, guide.skillLine))
  if guide.partner then
    text = guideProfessions(guide) .. ": " .. text
  end
  return text
end

renderList = function()
  title:SetText("Leveling guides: " .. professionName())
  local content = views.list.content
  local active = Guides.Active(skillLine)
  local entries = { false }
  for _, guide in ipairs(Guides.List(skillLine)) do
    table.insert(entries, guide)
  end
  for index, guide in ipairs(entries) do
    local row = listRow(content, index)
    row:Show()
    row.check:SetShown((guide and active == guide) or (not guide and not active))
    row.edit:SetShown(guide ~= false)
    row.share:SetShown(guide ~= false)
    row.delete:SetShown(guide ~= false)
    if guide then
      row.name:SetText(guide.name)
      row.info:SetText(guideRange(guide))
      row:SetScript("OnClick", function()
        Guides.SetActive(skillLine, guide.id)
        renderList()
      end)
      row.edit:SetScript("OnClick", function()
        editing = guide
        renderEditor()
        showView("editor")
      end)
      row.share:SetScript("OnClick", function()
        GuidesUI.ShowText("export", Guides.Export(guide))
      end)
      row.delete:SetScript("OnClick", function()
        StaticPopup_Show("PROFESSIONSAGE_DELETE_GUIDE", guide.name, nil, guide.id)
      end)
    else
      row.name:SetText("Profession Sage's route")
      row.info:SetText("Planned for you from your skill, target and route style")
      row:SetScript("OnClick", function()
        Guides.SetActive(skillLine, nil)
        renderList()
      end)
    end
  end
  for index = #entries + 1, #listRows do
    listRows[index]:Hide()
  end
  content:SetHeight(math.max(1, #entries * (ROW_HEIGHT + 2)))
end

local function saveRouteAsGuide()
  local open, info = ns.GetOpenProfession()
  if open ~= skillLine or not info then
    ns.Print("Open " .. professionName() .. " to save its route.")
    return
  end
  -- Gathering: the zones of the gathering guide.
  if ns.Panel.ShowsGathering(skillLine) then
    editing = Guides.FromGathering(skillLine, info.skillLevel or 1, professionName() .. " zones")
    renderEditor()
    showView("editor")
    return
  end
  local result, target = ns.Panel.RouteFor(skillLine, info, true)
  if not result or #result.steps == 0 then
    ns.Print("There's no route to save: you're at max skill, or nothing could be planned.")
    return
  end
  local guide = Guides.FromRoute(skillLine, result, info.skillLevel or 1,
    string.format("%s to %d", professionName(), target or result.reached))
  editing = guide
  renderEditor()
  showView("editor")
end

local function createList()
  local view = CreateFrame("Frame", nil, frame)
  view:SetAllPoints()
  views.list = view
  local help = view:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  help:SetPoint("TOPLEFT", 16, -36)
  help:SetPoint("RIGHT", -16, 0)
  help:SetJustifyH("LEFT")
  help:SetText("Click a guide to follow it on this character. The leveling guide then shows its steps from your skill, with costs and a shopping list.")
  local _, content = scrollArea(view, -72, 70)
  view.content = content

  local fromRoute = button(view, "Save route as guide", 150, saveRouteAsGuide)
  fromRoute:SetPoint("BOTTOMLEFT", 14, 40)
  tooltip(fromRoute, "Save route as guide", "Saves the route Profession Sage planned (with your target and route style), or the zones of the gathering guide, as a guide you can change.")
  local empty = button(view, "New empty guide", 130, function()
    local open, info = ns.GetOpenProfession()
    local from = (open == skillLine and info and info.skillLevel) or 1
    editing = Guides.Create(skillLine, "My " .. professionName() .. " guide", from, {})
    renderEditor()
    showView("editor")
  end)
  empty:SetPoint("LEFT", fromRoute, "RIGHT", 6, 0)
  local import = button(view, "Import", 80, function()
    GuidesUI.ShowText("import", "")
  end)
  import:SetPoint("LEFT", empty, "RIGHT", 6, 0)
  tooltip(import, "Import a guide", "Paste a guide someone shared with you.")
end

--------------------------------------------------------------------------------
-- Editor
--------------------------------------------------------------------------------

local stepRows = {}

local function numberBox(parent, width)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width, 20)
  box:SetAutoFocus(false)
  box:SetNumeric(true)
  box:SetMaxLetters(3)
  box:SetJustifyH("CENTER")
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return box
end

local function stepRow(content, index)
  local row = stepRows[index]
  if row then
    return row
  end
  row = CreateFrame("Frame", nil, content)
  row:SetSize(WIDTH - 50, ROW_HEIGHT)
  row:SetPoint("TOPLEFT", 0, -(index - 1) * (ROW_HEIGHT + 2))
  row:EnableMouse(true)
  row.number = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  row.number:SetPoint("LEFT", 0, 0)
  row.number:SetWidth(18)
  row.number:SetJustifyH("RIGHT")
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(20, 20)
  row.icon:SetPoint("LEFT", 22, 0)
  row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
  row.remove:SetSize(24, 24)
  row.remove:SetPoint("RIGHT", 0, 0)
  row.down = CreateFrame("Button", nil, row)
  row.down:SetSize(20, 20)
  row.down:SetPoint("RIGHT", row.remove, "LEFT", -2, 0)
  row.down:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
  row.down:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
  row.down:SetDisabledTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Disabled")
  row.up = CreateFrame("Button", nil, row)
  row.up:SetSize(20, 20)
  row.up:SetPoint("RIGHT", row.down, "LEFT", 0, 0)
  row.up:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up")
  row.up:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Down")
  row.up:SetDisabledTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Disabled")
  row.to = numberBox(row, 34)
  row.to:SetPoint("RIGHT", row.up, "LEFT", -6, 0)
  row.toLabel = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  row.toLabel:SetPoint("RIGHT", row.to, "LEFT", -6, 0)
  row.toLabel:SetText("to")
  -- Zone steps: the area or mobs, typed in.
  row.area = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
  row.area:SetSize(96, 20)
  row.area:SetPoint("RIGHT", row.toLabel, "LEFT", -8, 0)
  row.area:SetAutoFocus(false)
  row.area:SetMaxLetters(60)
  row.area:SetFontObject("GameFontHighlightSmall")
  row.area:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  row.area:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  row.areaHint = row.area:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  row.areaHint:SetPoint("LEFT", 2, 0)
  row.areaHint:SetText("area or mobs")
  row.area:SetScript("OnTextChanged", function(self) row.areaHint:SetShown(self:GetText() == "" and not self:HasFocus()) end)
  row.area:SetScript("OnEditFocusGained", function() row.areaHint:Hide() end)
  row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)
  stepRows[index] = row
  return row
end

local function applyTo(row)
  if editing and row.index then
    local value = tonumber(row.to:GetText())
    local step = editing.steps[row.index]
    if value and step and value ~= step.to then
      Guides.SetStepTo(editing, row.index, value)
    end
    renderEditor()
  end
end

local ICON_ZONE = "Interface\\Icons\\INV_Misc_Map_01"

renderEditor = function()
  if not editing then
    return
  end
  local view = views.editor
  title:SetText("Edit guide: " .. guideProfessions(editing))
  if not view.name:HasFocus() then
    view.name:SetText(editing.name)
  end
  if not view.from:HasFocus() then
    view.from:SetText(tostring(editing.from or 1))
  end
  view.renderPartner()
  local combined = editing.partner ~= nil
  -- Where each profession's last step ended.
  local previous = { [editing.skillLine] = editing.from or 1 }
  for index, step in ipairs(editing.steps) do
    local row = stepRow(view.content, index)
    row.index = index
    row:Show()
    local stepLine = Guides.StepSkillLine(step)
    local recipe = not step.zone and Recipes.Get(step.spell)
    local from = previous[stepLine or 0] or 1
    if stepLine then
      previous[stepLine] = math.max(from, step.to)
    end
    row.number:SetText(index .. ".")
    -- Red when the step can't take you up to its skill.
    local bad = step.to <= from or (recipe and step.to > recipe.grey)
    local label
    if step.zone then
      row.icon:SetTexture(ICON_ZONE)
      label = (GATHER_VERBS[step.skillLine] or "Gather in") .. " " .. step.zone
      row.area:Show()
      row.name:SetPoint("RIGHT", row.area, "LEFT", -6, 0)
      if not row.area:HasFocus() then
        row.area:SetText(step.area or "")
      end
      row.areaHint:SetShown((step.area or "") == "" and not row.area:HasFocus())
      row.area:SetScript("OnEditFocusLost", function(self)
        Guides.SetStepArea(editing, index, self:GetText())
        row.areaHint:SetShown(self:GetText() == "")
      end)
    else
      row.icon:SetTexture(recipe and Recipes.Icon(recipe) or ICON_UNKNOWN)
      label = recipe and Recipes.Name(recipe) or ("Unknown recipe " .. step.spell)
      row.area:Hide()
      row.name:SetPoint("RIGHT", row.toLabel, "LEFT", -6, 0)
    end
    if combined and stepLine then
      label = "|cffa0a0a0" .. (ns.PROFESSION_NAMES[stepLine] or "") .. ":|r " .. label
    end
    row.name:SetText(bad and ("|cffff6060" .. label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r") or label)
    if not row.to:HasFocus() then
      row.to:SetText(tostring(step.to))
    end
    row.to:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    row.to:SetScript("OnEditFocusLost", function() applyTo(row) end)
    row.up:SetEnabled(index > 1)
    row.down:SetEnabled(index < #editing.steps)
    row.up:SetScript("OnClick", function() Guides.MoveStep(editing, index, -1); renderEditor() end)
    row.down:SetScript("OnClick", function() Guides.MoveStep(editing, index, 1); renderEditor() end)
    row.remove:SetScript("OnClick", function() Guides.RemoveStep(editing, index); renderEditor() end)
    row:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if step.zone then
        local profession = ns.PROFESSION_NAMES[step.skillLine] or ""
        GameTooltip:SetText(step.zone)
        GameTooltip:AddLine(string.format("%s from %d to %d here.", profession, from, step.to), 1, 1, 1)
        GameTooltip:AddLine("Type an area or the mobs to go for (\"raptors near the Crossroads\") in the box. It shows in the guide.",
          0.8, 0.8, 0.8, true)
        local items = ns.GatheringZoneItems(step.skillLine, step.zone, from, math.max(step.to, from + 1))
        if #items > 0 then
          GameTooltip:AddLine(" ")
          for _, entry in ipairs(items) do
            GameTooltip:AddDoubleLine(ns.ItemName(entry.item) or ("item " .. entry.item), tostring(entry.need), 1, 1, 1, 0.7, 0.7, 0.7)
          end
        end
        if step.to <= from then
          GameTooltip:AddLine("The step before already reaches this skill, so this step is skipped.", 1, 0.38, 0.38, true)
        end
      elseif recipe then
        GameTooltip:SetText(Recipes.Name(recipe))
        GameTooltip:AddLine(string.format("Craft it from %d to %d.", from, step.to), 1, 1, 1)
        GameTooltip:AddLine(string.format("Learn at %d, yellow at %d, green at %d, grey at %d.",
          recipe.learn, recipe.yellow, recipe.green, recipe.grey), 0.8, 0.8, 0.8, true)
        if step.to > recipe.grey then
          GameTooltip:AddLine("It turns grey before this step ends, so it stops giving skill-ups.", 1, 0.38, 0.38, true)
        elseif step.to <= from then
          GameTooltip:AddLine("The step before already reaches this skill, so this step is skipped.", 1, 0.38, 0.38, true)
        end
      else
        GameTooltip:SetText("Unknown recipe")
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end
  for index = #editing.steps + 1, #stepRows do
    stepRows[index]:Hide()
    stepRows[index].index = nil
  end
  view.content:SetHeight(math.max(1, #editing.steps * (ROW_HEIGHT + 2)))
  view.empty:SetShown(#editing.steps == 0)
  -- Recipes for a profession with recipes, zones for a gathering one.
  local hasRecipes, hasZones = false, false
  for _, line in ipairs({ editing.skillLine, editing.partner }) do
    hasRecipes = hasRecipes or (ns.RECIPES[line] ~= nil and not (ns.GATHERING[line] and line ~= 186))
    hasZones = hasZones or ns.GATHERING[line] ~= nil
  end
  view.add:SetEnabled(hasRecipes)
  view.addZone:SetEnabled(hasZones)
  view.empty:SetText(hasZones and not hasRecipes and "No steps yet. Click \"Add zone\" to pick where to gather."
    or hasZones and "No steps yet. Add a recipe selected in the profession window, or a zone to gather in."
    or "No steps yet. Select a recipe in the profession window and click \"Add recipe\".")
  local following = Guides.Active(skillLine) == editing
  view.follow:SetText(following and "Following" or "Follow")
  view.follow:SetEnabled(not following)
end

local function addSelected()
  if not editing then
    return
  end
  local recipe = ns.SelectedRecipe and ns.SelectedRecipe()
  if not recipe then
    ns.Print("Select a recipe in the profession window first.")
    return
  end
  if not Guides.Covers(editing, recipe.skillLine) then
    ns.Print("That recipe isn't " .. guideProfessions(editing) .. ".")
    return
  end
  if not Guides.AddStep(editing, recipe) then
    ns.Print("A guide can't have more steps.")
  end
  renderEditor()
  local scroll = views.editor.scroll
  C_Timer.After(0, function() scroll:SetVerticalScroll(scroll:GetVerticalScrollRange()) end)
end

local function createEditor()
  local view = CreateFrame("Frame", nil, frame)
  view:SetAllPoints()
  views.editor = view

  local nameLabel = view:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  nameLabel:SetPoint("TOPLEFT", 16, -40)
  nameLabel:SetText("Name")
  view.name = CreateFrame("EditBox", nil, view, "InputBoxTemplate")
  view.name:SetSize(200, 20)
  view.name:SetPoint("LEFT", nameLabel, "RIGHT", 10, 0)
  view.name:SetAutoFocus(false)
  view.name:SetMaxLetters(60)
  view.name:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  view.name:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  view.name:SetScript("OnEditFocusLost", function(self)
    if editing then
      Guides.Rename(editing, self:GetText())
      self:SetText(editing.name)
    end
  end)

  local fromLabel = view:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  fromLabel:SetPoint("LEFT", view.name, "RIGHT", 12, 0)
  fromLabel:SetText("Starts at")
  view.from = numberBox(view, 34)
  view.from:SetPoint("LEFT", fromLabel, "RIGHT", 8, 0)
  view.from:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  view.from:SetScript("OnEditFocusLost", function(self)
    if editing and tonumber(self:GetText()) then
      Guides.SetFrom(editing, self:GetText())
      renderEditor()
    end
  end)

  -- Combined with the profession that gathers for it, or uses what it gathers.
  local partnerLabel = view:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  partnerLabel:SetPoint("TOPLEFT", 16, -68)
  partnerLabel:SetText("Together with")
  local function choices()
    local list = { { label = "Nothing else" } }
    for _, other in ipairs(Guides.PAIRS[editing and editing.skillLine] or {}) do
      table.insert(list, { label = ns.PROFESSION_NAMES[other] or tostring(other), partner = other })
    end
    return list
  end
  local function setPartner(partner)
    if editing then
      Guides.SetPartner(editing, partner)
      renderEditor()
    end
  end
  local okDropdown, partner = false, nil
  if MenuUtil then
    okDropdown, partner = pcall(CreateFrame, "DropdownButton", nil, view, "WowStyle1DropdownTemplate")
  end
  if okDropdown and partner then
    partner:SetWidth(150)
    partner:SetupMenu(function(_, root)
      for _, choice in ipairs(choices()) do
        root:CreateRadio(choice.label, function() return editing and editing.partner == choice.partner end,
          function() setPartner(choice.partner) end)
      end
    end)
  else
    partner = button(view, "", 150, function()
      local list = choices()
      for index, choice in ipairs(list) do
        if editing and choice.partner == editing.partner then
          setPartner(list[index % #list + 1].partner)
          return
        end
      end
    end)
  end
  partner:SetPoint("LEFT", partnerLabel, "RIGHT", 10, 0)
  tooltip(partner, "Combine professions", "Level a gathering profession and the one that uses what it gathers in one guide, like Skinning and Leatherworking. Each step raises its own profession.")
  view.renderPartner = function()
    local canPair = Guides.PAIRS[editing.skillLine] ~= nil
    partnerLabel:SetShown(canPair)
    partner:SetShown(canPair)
    if partner.GenerateMenu then
      partner:GenerateMenu()
    else
      partner:SetText(editing.partner and ns.PROFESSION_NAMES[editing.partner] or "Nothing else")
    end
  end

  local help = view:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  help:SetPoint("TOPLEFT", 16, -92)
  help:SetPoint("RIGHT", -16, 0)
  help:SetJustifyH("LEFT")
  help:SetText("Each step goes from where the step before ends up to the skill you type: a recipe to craft, or a zone to gather in. Red: it can't take you there.")

  view.scroll, view.content = scrollArea(view, -122, 70)
  view.empty = view:CreateFontString(nil, "ARTWORK", "GameFontDisable")
  view.empty:SetPoint("TOP", view.scroll, "TOP", 0, -30)
  view.empty:SetWidth(WIDTH - 80)
  view.empty:SetText("No steps yet. Select a recipe in the profession window and click \"Add selected recipe\".")

  local add = button(view, "Add recipe", 96, addSelected)
  add:SetPoint("BOTTOMLEFT", 14, 40)
  tooltip(add, "Add selected recipe", "Adds the recipe selected in the profession window as the last step.")
  view.add = add

  -- Zones of the gathering profession(s), by the skill range the gathering
  -- guide lists them for.
  local function addZone(line, zone)
    if editing and not Guides.AddZone(editing, line, zone.name, zone.to) then
      ns.Print("A guide can't have more steps.")
    end
    renderEditor()
    local scroll = views.editor.scroll
    C_Timer.After(0, function() scroll:SetVerticalScroll(scroll:GetVerticalScrollRange()) end)
  end
  local function zoneMenu(root)
    for _, line in ipairs({ editing.skillLine, editing.partner }) do
      if ns.GATHERING[line] then
        local parent = root
        if editing.partner then
          parent = root:CreateButton(ns.PROFESSION_NAMES[line] or "")
        end
        local ranges, order = {}, {}
        for _, zone in ipairs(ns.GatheringZones(line)) do
          local key = zone.from .. "-" .. zone.to
          if not ranges[key] then
            ranges[key] = parent:CreateButton(string.format("Skill %d - %d", zone.from, zone.to))
            table.insert(order, key)
          end
          ranges[key]:CreateButton(zone.name, function() addZone(line, zone) end)
        end
      end
    end
  end
  local okZone, zoneButton = false, nil
  if MenuUtil then
    okZone, zoneButton = pcall(CreateFrame, "DropdownButton", nil, view, "UIPanelButtonTemplate")
  end
  if okZone and zoneButton and zoneButton.SetupMenu then
    zoneButton:SetSize(90, 22)
    zoneButton:SetText("Add zone")
    zoneButton:SetupMenu(function(_, root)
      if editing then
        zoneMenu(root)
      end
    end)
  else
    -- No menus: the first zone of the next range.
    zoneButton = button(view, "Add zone", 90, function()
      if not editing then
        return
      end
      for _, line in ipairs({ editing.skillLine, editing.partner }) do
        local start = ns.GATHERING[line] and Guides.LastSkill(editing, line)
        for _, zone in ipairs(start and ns.GatheringZones(line) or {}) do
          if zone.to > start then
            addZone(line, zone)
            return
          end
        end
      end
    end)
  end
  zoneButton:SetPoint("LEFT", add, "RIGHT", 6, 0)
  tooltip(zoneButton, "Add zone", "Adds a zone to gather in as the last step: herbs, ore, skins or fish, up to the skill you type. Type the area or mobs to go for in its box.")
  view.addZone = zoneButton

  view.follow = button(view, "Follow", 80, function()
    if editing then
      Guides.SetActive(skillLine, editing.id)
      renderEditor()
    end
  end)
  view.follow:SetPoint("LEFT", zoneButton, "RIGHT", 6, 0)
  local back = button(view, "Back", 80, function()
    editing = nil
    renderList()
    showView("list")
  end)
  back:SetPoint("BOTTOMRIGHT", -14, 40)
end

--------------------------------------------------------------------------------
-- Share text (export and import)
--------------------------------------------------------------------------------

local function createText()
  local view = CreateFrame("Frame", nil, frame)
  view:SetAllPoints()
  views.text = view
  view.help = view:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  view.help:SetPoint("TOPLEFT", 16, -40)
  view.help:SetPoint("RIGHT", -16, 0)
  view.help:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", nil, view, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 18, -80)
  scroll:SetPoint("BOTTOMRIGHT", -36, 76)
  local box = CreateFrame("EditBox", nil, scroll)
  box:SetMultiLine(true)
  box:SetAutoFocus(false)
  box:SetFontObject("ChatFontNormal")
  box:SetWidth(WIDTH - 60)
  box:SetMaxLetters(0)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  scroll:SetScrollChild(box)
  scroll:EnableMouse(true)
  scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
  local backdrop = CreateFrame("Frame", nil, view, "BackdropTemplate")
  backdrop:SetPoint("TOPLEFT", scroll, -6, 6)
  backdrop:SetPoint("BOTTOMRIGHT", scroll, 26, -6)
  backdrop:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
  })
  backdrop:SetBackdropColor(0, 0, 0, 0.6)
  backdrop:SetFrameLevel(scroll:GetFrameLevel() - 1)
  view.box = box

  view.import = button(view, "Import", 90, function()
    local guide, note = Guides.Import(box:GetText())
    if not guide then
      ns.Print(note)
      return
    end
    ns.Print(string.format("Imported \"%s\".", guide.name) .. (note and (" " .. note) or ""))
    if guide.skillLine == skillLine then
      editing = guide
      renderEditor()
      showView("editor")
    else
      ns.Print(string.format("It's a %s guide: open %s to see it.",
        ns.PROFESSION_NAMES[guide.skillLine] or "", ns.PROFESSION_NAMES[guide.skillLine] or "that profession"))
      renderList()
      showView("list")
    end
  end)
  view.import:SetPoint("BOTTOMLEFT", 14, 40)
  local back = button(view, "Back", 80, function()
    renderList()
    showView("list")
  end)
  back:SetPoint("BOTTOMRIGHT", -14, 40)
end

function GuidesUI.ShowText(mode, text)
  textMode = mode
  local view = views.text
  title:SetText(mode == "import" and "Import a guide" or "Share a guide")
  view.help:SetText(mode == "import" and "Paste a guide someone shared (Ctrl+V), then click Import."
    or "Copy this text (Ctrl+C) and send it to whoever you want to share the guide with. They paste it under Guides > Import.")
  view.import:SetShown(mode == "import")
  view.box:SetText(text or "")
  showView("text")
  view.box:SetFocus()
  if mode ~= "import" then
    view.box:HighlightText()
  end
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------

local function create()
  frame = CreateFrame("Frame", "ProfessionSageGuides", UIParent, "BackdropTemplate")
  frame:SetSize(WIDTH, HEIGHT)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("DIALOG")
  frame:SetToplevel(true)
  frame:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
  })
  frame:EnableMouse(true)
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:Hide()
  table.insert(UISpecialFrames, "ProfessionSageGuides")

  title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  title:SetPoint("TOP", 0, -18)
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)
  local done = button(frame, "Close", 80, function() frame:Hide() end)
  done:SetPoint("BOTTOM", 0, 14)

  createList()
  createEditor()
  createText()

  StaticPopupDialogs["PROFESSIONSAGE_DELETE_GUIDE"] = {
    text = "Delete the guide \"%s\"?",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function(_, id)
      Guides.Delete(id)
      if frame:IsShown() then
        renderList()
      end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
  }
end

function GuidesUI.Toggle()
  if frame and frame:IsShown() then
    frame:Hide()
    return
  end
  local open = ns.GetOpenProfession()
  if not open then
    ns.Print("Open a profession to see its guides.")
    return
  end
  if not frame then
    create()
  end
  skillLine = open
  editing = nil
  renderList()
  showView("list")
  frame:Show()
end
