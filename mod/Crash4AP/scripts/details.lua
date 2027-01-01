-- LEVEL DETAILS: a level's gems, tape, relic and star, drawn with the checks as on the map's panel. Used by the two
-- screens that show them with the same game widgets: Level Stats (journal.lua) and the level preview (preview.lua).
--   outline: red = check still to do, green = done, dark purple = not available now / not in this seed
--   filled gem: the gem is in the save (its item was received)
--
-- Nothing here starts an animation (the game's SetValue / SetRank / setStar do): started by the mod again and again,
-- they crashed the game (docs/FINDING_HOOKS.md, "The game's animations"). Only pictures are shown or hidden.
-- The crash rule: these functions use the widget they are given and keep nothing.
local D = require("generated_data")
local Diag = require("diag")
local U = require("util")
local Kinds = require("kinds")
local Panel = require("level_panel")
local Details = {}

-- The outline colours of these two screens. The outline is ADDED to what is behind it, and these screens are blue: with
-- the map's colours red came out pink and purple nearly white. So: pure red and green, and a dark purple for "not now".
Details.colors = { todo = { 3.0, 0, 0 }, done = { 0, 1.0, 0 }, off = { 0.22, 0.015, 0.25 } }

-- The level's record in the save (nil: not readable, then every gem is drawn empty).
function Details.saved(row)
  local saved
  pcall(function() saved = Diag.save_manager():GetLevelCompletionData(row) end)
  return saved
end

-- One gem. k = 1 to 6 (the order of the check kinds g1-g6 / n1-n6), nverted = its N. Verted twin, open = the level is
-- open in the seed (a locked one: empty and purple). Returns true when it was drawn.
function Details.gem(w, row, k, nverted, saved, open)
  return (pcall(function()
    local have = false
    local field = (nverted and Kinds.save_nv_gem_field or Kinds.save_gem_field)[k]
    if open then pcall(function() have = saved[field] == true end) end
    Panel.fill_gem(w, nverted, have)
    local state = open and Diag.check_state(row, Diag.check_kind[(nverted and "n" or "g") .. k]) or "off"
    Panel.draw_outline(w, state, nil, Details.colors)
  end))
end

-- The state of several checks taken together: "todo" while any is left, else "done", else "off".
function Details.state(row, open, ...)
  if not open then return "off" end
  local all = "off"
  for _, kind in ipairs({ ... }) do
    local st = Diag.check_state(row, Diag.check_kind[kind])
    if st == "todo" then return st elseif st == "done" then all = st end
  end
  return all
end

-- Was the level's tape received as an item? (Not read from the save: there it is hidden for the run while its check is
-- still to do, level_results.lua.)
function Details.tape_received(row)
  local AP, name = Diag.AP, Diag.key_to_name[row]
  local idx = name and Diag.level_index_by_norm[U.norm_name(name)]
  local collect = AP and AP.received and AP.received.collect
  return idx ~= nil and collect ~= nil and collect[D.location_base + idx * 100 + D.kind.tape] == true
end

-- The tape (filled = its item was received) and the outlines of the tape and the relic (one for all its tiers).
-- owner = the widget that holds both.
function Details.tape_and_relic(owner, row, open)
  pcall(function() owner.UI_SP_Journal_VHS.Icon:SetVisibility(open and Details.tape_received(row) and 4 or 1) end)
  pcall(function() Panel.draw_outline(owner.UI_SP_Journal_VHS, Details.state(row, open, "tape"), 1, Details.colors) end)
  pcall(function()
    Panel.draw_outline(owner.UI_SP_Journal_TimeTrial_Hint2.UI_SP_Journal_Relic,
      Details.state(row, open, "r1", "r2", "r3", "r4"), 1, Details.colors)
  end)
end

-- All that is drawn of a level, as one text: when it changes, the level has to be drawn again.
function Details.signature(row, open)
  local saved, out = Details.saved(row), { open and "open" or "locked", tostring(Details.tape_received(row)) }
  for _, ck in ipairs(Diag.check_kinds) do out[#out + 1] = Diag.check_state(row, ck) end
  for _, f in ipairs(Kinds.save_gem_flags) do
    local ok, have = pcall(function() return saved[f[1]] == true end)
    out[#out + 1] = ok and have and "1" or "0"
  end
  return table.concat(out, " ")
end

-- The star on a level's picture (UI_SP_Level_Image_C): gold = done; shown = false hides the whole star.
function Details.star(image, done, shown)
  local star = image.UI_SP_Star
  star.Star:SetVisibility(done and 4 or 1) -- (its gold part: shown / collapsed)
  star:SetRenderOpacity(shown == false and 0 or 1)
end

return Details
