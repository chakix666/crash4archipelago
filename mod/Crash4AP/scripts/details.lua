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

-- The outline colours of these two screens: the map's, with a darker purple for "not now" (the outline is added to what
-- is behind it, and these screens are blue).
Details.colors = { todo = Panel.outline_colors.todo, done = Panel.outline_colors.done, off = { 0.22, 0.015, 0.25 } }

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

-- Was the level's tape / N. Sane relic received as an item (kind = "tape" / "nsane")? Not read from the save: there it is
-- hidden for the run while its check is still to do (level_results.lua).
function Details.received(row, kind)
  local AP, name = Diag.AP, Diag.key_to_name[row]
  local idx = name and Diag.level_index_by_norm[U.norm_name(name)]
  local collect = AP and AP.received and AP.received.collect
  return idx ~= nil and collect ~= nil and collect[D.location_base + idx * 100 + D.kind[kind]] == true
end

-- THE N. SANE RELIC (a skull). The game shows it only once it is in the save, and has no outline picture for it.
-- Here, in a seed where it is a check, it always shows: in its colours when its item was received, else dark, with an
-- outline:
--   every outline of the game is one material with a picture for its shape ("Alpha"). The skull's shadow (a second
--   skull behind it) gets that material with the skull as its shape, a little larger than the skull.
Details.OUTLINE = "/UserInterfaceArtProduction/Materials/Menu/GEM/VHS/UI_MC_GEM_VHS_256_Outline.UI_MC_GEM_VHS_256_Outline"
Details.NSANE_SCALE = 1.12
-- An image's own colour: written into its own struct, SetOpacity hands the whole colour on to the screen.
local function tint(image, v)
  local c = image.ColorAndOpacity
  c.R, c.G, c.B = v, v, v
  image:SetOpacity(1)
end
function Details.nsane(w, row, open)
  local check = Diag.check_state(row, Diag.check_kind.nsane)
  if check == "off" then return end -- (not a check in this seed: the game's own look)
  local shadow = w.Shadow
  if not tostring(shadow.Brush.ResourceObject:GetFullName()):find("^Material") then -- (once per widget)
    local outline = StaticFindObject(Details.OUTLINE)
    if not U.valid(outline) then error("no outline material") end
    shadow:SetBrushFromMaterial(outline)
    shadow:GetDynamicMaterial():SetTextureParameterValue(FName("Alpha"), w.Icon.Brush.ResourceObject)
    shadow:SetRenderTranslation({ X = 0, Y = 0 })
    tint(shadow, 1)
  end
  Panel.draw_outline({ OutlineColor = shadow }, open and check or "off", Details.NSANE_SCALE, Details.colors)
  tint(w.Icon, open and Details.received(row, "nsane") and 1 or 0.12)
  -- the part that holds it, which the game hides while the relic is not in the save
  local box = w
  for _ = 1, 6 do
    box = box:GetParent()
    if not U.valid(box) then return end
    if tostring(U.path_of(box)):lower():match("nsane[^%.]*$") then return box:SetVisibility(4) end
  end
end

-- The tape (filled = its item was received), the outlines of the tape and the relic (one for all its tiers), and the
-- N. Sane relic. owner = the widget that holds them, nsane = the name of the last one in it. Returns an error, if any.
function Details.tape_and_relic(owner, row, open, nsane)
  pcall(function() owner.UI_SP_Journal_VHS.Icon:SetVisibility(open and Details.received(row, "tape") and 4 or 1) end)
  pcall(function() Panel.draw_outline(owner.UI_SP_Journal_VHS, Details.state(row, open, "tape"), 1, Details.colors) end)
  pcall(function()
    Panel.draw_outline(owner.UI_SP_Journal_TimeTrial_Hint2.UI_SP_Journal_Relic,
      Details.state(row, open, "r1", "r2", "r3", "r4"), 1, Details.colors)
  end)
  local ok, err = pcall(function() Details.nsane(owner[nsane], row, open) end)
  return not ok and ("N. Sane relic FAILED: " .. tostring(err)) or nil
end

-- All that is drawn of a level, as one text: when it changes, the level has to be drawn again.
function Details.signature(row, open)
  local saved, out = Details.saved(row), { open and "open" or "locked", tostring(Details.received(row, "tape")),
    tostring(Details.received(row, "nsane")) }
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
