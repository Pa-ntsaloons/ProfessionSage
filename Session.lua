local _, ns = ...

--------------------------------------------------------------------------------
-- Farming tracker: counts what you loot, what it's worth and gold per hour. It
-- lives in Libs/LibFarmTracker, shared with Farming Sage: when that's installed
-- too, its copy runs, with its settings, and there's one session and window.
--------------------------------------------------------------------------------

local Session = {}
ns.Session = Session

local tracker = LibFarmTracker

function Session.Toggle()
  tracker:Toggle()
end

-- Farming Sage is installed and has the tracker's settings.
function Session.IsStandalone()
  return tracker.standalone ~= nil
end

-- The tracker values loot with our price settings.
local function passOnPrices()
  if Session.IsStandalone() then
    return
  end
  for _, key in ipairs({ "priceSource", "ahCut" }) do
    if tracker.settings[key] ~= ns.db[key] then
      tracker:Set(key, ns.db[key])
    end
  end
end

-- The tracker's own page under ours in the game's settings.
function Session.AddSettings(category)
  if Session.IsStandalone() or not Settings.RegisterVerticalLayoutSubcategory then
    return
  end
  local page = Settings.RegisterVerticalLayoutSubcategory(category, "Farming tracker")
  tracker:AddSettings(page, "ProfessionSage", function() Settings.OpenToCategory(page:GetID()) end, true)
end

ns.Listen("LOGIN", function()
  -- Before 2.8.0 the window was ours.
  if type(ns.char.session) == "table" and ns.char.sessionShown then
    ns.char.session.shown = true
  end
  ns.char.sessionShown, ns.db.sessionPos = nil, nil

  tracker:Register(ns.db, ns.char)
  passOnPrices()
  ns.Listen("PRICES_CHANGED", passOnPrices)
end)
