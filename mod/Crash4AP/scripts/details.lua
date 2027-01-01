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
-- Here, in a seed where it is a check, it always shows, in the style of the tape: in its colours when its item was
-- received, else just its dark shape, with a thin outline.
--   Every outline of the game is one material with a picture for its shape ("Alpha"). Eight pictures with that material,
--   in the shape of the skull, lie behind it, each moved a little in another direction: what sticks out is an even line.
--   (One larger skull behind it did not do: its edge was thick in some places and missing in others.)
--   The outlines' own materials ADD their colour, so where the eight lie on each other a colour that is not full (the
--   purple) gets brighter. UI_TFB_Blue is the same material, but paints. Should it not be there, the adding one is used.
Details.PAINT = "/UserInterfaceArtProduction/Materials/Menu/UI_TFB_Blue.UI_TFB_Blue"
Details.OUTLINE = "/UserInterfaceArtProduction/Materials/Menu/GEM/VHS/UI_MC_GEM_VHS_256_Outline." ..
  "UI_MC_GEM_VHS_256_Outline"
Details.NSANE_LINE = 7.5 -- how far they are moved (the skull's picture is 256 wide, with a soft edge)
-- Painted, so as the gems' outlines look on these blue screens.
Details.nsane_colors = { todo = { 1.0, 0.01, 0.05 }, done = { 0, 1.0, 0.05 }, off = { 0.22, 0.02, 0.42 } }
-- An image's own colour: written into its own struct, SetOpacity hands the whole colour on to the screen.
local function tint(image, v)
  local c = image.ColorAndOpacity
  c.R, c.G, c.B = v, v, v
  image:SetOpacity(1)
end
local made = 0
-- Once per widget: the skull's own shadow (behind it) becomes the first of the eight, seven new ones are added, and the
-- skull is put back on top of them. They share one material, so its colour is set in one place.
local function make_outline(w)
  local outline = StaticFindObject(Details.PAINT)
  if not U.valid(outline) then -- (only there once something of the game has used it)
    pcall(function() LoadAsset(Details.PAINT) end)
    outline = StaticFindObject(Details.PAINT)
  end
  local paints = U.valid(outline)
  if not paints then outline = StaticFindObject(Details.OUTLINE) end
  if not U.valid(outline) then error("no outline material") end
  Diag.AP.log("[details] N. Sane relic: its outline " .. (paints and "paints" or "adds (UI_TFB_Blue not found)"))
  local overlay, icon, shadow = w.Icon:GetParent(), w.Icon, w.Shadow
  shadow:SetBrushFromMaterial(outline)
  local material = shadow:GetDynamicMaterial()
  material:SetTextureParameterValue(FName("Alpha"), icon.Brush.ResourceObject)
  tint(shadow, 1)
  local function add(image)
    local slot = overlay:AddChildToOverlay(image)
    slot:SetHorizontalAlignment(0) -- (both: fill)
    slot:SetVerticalAlignment(0)
  end
  for i = 0, 7 do
    local image = shadow
    if i > 0 then
      made = made + 1
      image = StaticConstructObject(StaticFindObject("/Script/UMG.Image"), w.WidgetTree, FName("Crash4AP_Nsane_" .. made))
      if not U.valid(image) then error("no picture made") end
      image:SetBrushFromMaterial(material)
      image.Brush.ImageSize.X, image.Brush.ImageSize.Y = 256, 256
      add(image)
    end
    local angle = i * math.pi / 4
    image:SetRenderTranslation({ X = Details.NSANE_LINE * math.cos(angle), Y = Details.NSANE_LINE * math.sin(angle) })
  end
  overlay:RemoveChild(icon)
  add(icon)
end
-- hiding (may be nil): { screen, animation }, with which the preview hides the skull of a relic that is not in the save.
-- It runs for seconds and hides it again in every frame, so it is stopped (once: it does not play any more then).
function Details.nsane(w, row, open, hiding)
  local check = Diag.check_state(row, Diag.check_kind.nsane)
  if check == "off" then return end -- (not a check in this seed: the game's own look)
  local shadow = w.Shadow
  if not tostring(shadow.Brush.ResourceObject:GetFullName()):find("^Material") then -- (not made yet)
    Diag.AP.log("[details] making the outline of the N. Sane relic") -- (should it ever crash)
    make_outline(w)
  end
  Panel.draw_outline({ OutlineColor = shadow }, open and check or "off", 1, Details.nsane_colors)
  tint(w.Icon, open and Details.received(row, "nsane") and 1 or 0)
  -- the game lets it bob up and down all the time; an empty tape or gem stands still, so this does too
  if U.valid(w.Loop) and w:IsAnimationPlaying(w.Loop) then w:StopAnimation(w.Loop) end
  -- the part that holds it, which the game hides while the relic is not in the save
  local box = w
  for _ = 1, 6 do
    box = box:GetParent()
    if not U.valid(box) then return end
    if tostring(U.path_of(box)):lower():match("nsane[^%.]*$") then
      if hiding and U.valid(hiding[2]) and hiding[1]:IsAnimationPlaying(hiding[2]) then
        hiding[1]:StopAnimation(hiding[2])
      end
      return box:SetVisibility(4)
    end
  end
end

-- The tape (filled = its item was received), the outlines of the tape and the relic (one for all its tiers), and the
-- N. Sane relic. owner = the widget that holds them, nsane = the name of the last one in it, hiding = the name of the
-- owner's animation that hides it, if it has one. Returns an error, if any.
function Details.tape_and_relic(owner, row, open, nsane, hiding)
  pcall(function() owner.UI_SP_Journal_VHS.Icon:SetVisibility(open and Details.received(row, "tape") and 4 or 1) end)
  pcall(function() Panel.draw_outline(owner.UI_SP_Journal_VHS, Details.state(row, open, "tape"), 1, Details.colors) end)
  pcall(function()
    Panel.draw_outline(owner.UI_SP_Journal_TimeTrial_Hint2.UI_SP_Journal_Relic,
      Details.state(row, open, "r1", "r2", "r3", "r4"), 1, Details.colors)
  end)
  local ok, err = pcall(function() Details.nsane(owner[nsane], row, open, hiding and { owner, owner[hiding] }) end)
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
